package pangolin

import "core:fmt"
import "core:math"

// ---------------------------------------------------------------------------
// Layer > Transform: mirror or turn the active layer, or all the selected layers, without touching the rest of the
// painting (Image > Rotate and Flip do the whole painting and the canvas).
//
// The layers turn together around the middle of what they hold, so the picture stays where it is; a selected group
// stands for the layers in it. Masks go along. Vector layers keep their outlines (moved, then redrawn); a text layer
// becomes pixels first. Only the current frame's pixels change. Pixels that end up past the canvas edge are cut off.
// ---------------------------------------------------------------------------

Layer_Xform :: enum {
	Flip_H,
	Flip_V,
	Rot_CW,
	Rot_CCW,
	Rot_180,
	Rot_Any,
}

// The pixel layers a layer transform changes, bottom to top, and how many selected ones are locked (left alone).
@(private = "file")
layer_xform_targets :: proc(d: ^Doc) -> (out: [dynamic]int, locked: int) {
	out = make([dynamic]int, 0, len(d.layers), context.temp_allocator)
	sel := layers_selected(d)
	for &l, i in d.layers {
		if l.is_group do continue
		picked := false
		for s in sel do if s == i || d.layers[s].is_group && layer_in_group(d.layers[:], i, s) do picked = true
		if !picked do continue
		if l.locked {
			locked += 1
			continue
		}
		append(&out, i)
	}
	return
}

// Where the pixel at (x, y) goes. `b` is the box the layers' content fills; `n0` the top left corner of its turned box.
@(private = "file")
xform_px :: #force_inline proc(k: Layer_Xform, b: Box, n0: [2]int, x, y: int) -> (int, int) {
	#partial switch k {
	case .Flip_H:
		return b.x0 + b.x1 - 1 - x, y
	case .Flip_V:
		return x, b.y0 + b.y1 - 1 - y
	case .Rot_180:
		return b.x0 + b.x1 - 1 - x, b.y0 + b.y1 - 1 - y
	case .Rot_CW:
		return n0.x + (b.y1 - 1 - y), n0.y + (x - b.x0)
	case .Rot_CCW:
		return n0.x + (y - b.y0), n0.y + (b.x1 - 1 - x)
	}
	return x, y
}

// The same move for outlines (canvas coordinates, a pixel's middle at +0.5).
@(private = "file")
xform_affine :: proc(k: Layer_Xform, b: Box, n0: [2]int, deg: f32) -> Affine {
	switch k {
	case .Flip_H:
		return {-1, 0, 0, 1, f32(b.x0 + b.x1), 0}
	case .Flip_V:
		return {1, 0, 0, -1, 0, f32(b.y0 + b.y1)}
	case .Rot_180:
		return {-1, 0, 0, -1, f32(b.x0 + b.x1), f32(b.y0 + b.y1)}
	case .Rot_CW:
		return {0, -1, 1, 0, f32(n0.x + b.y1), f32(n0.y - b.x0)}
	case .Rot_CCW:
		return {0, 1, -1, 0, f32(n0.x - b.y0), f32(n0.y + b.x1)}
	case .Rot_Any:
		a := deg * math.PI / 180
		ca, sa := math.cos(a), math.sin(a)
		cx, cy := f32(b.x0 + b.x1) / 2, f32(b.y0 + b.y1) / 2
		return {ca, -sa, sa, ca, cx - ca * cx + sa * cy, cy - sa * cx - ca * cy}
	}
	return AFFINE_ID
}

@(private = "file")
Xform_Job :: struct {
	k:   Layer_Xform,
	b:   Box,
	n0:  [2]int,
	deg: f32,
}

// Moves one pixel grid (a layer's pixels or its mask); `empty` fills what is left behind.
@(private = "file")
xform_grid :: proc(d: ^Doc, g: ^Tiles, j: Xform_Job, empty: Color) {
	w, h := d.w, d.h
	src := make([]Color, w * h)
	defer delete(src)
	out := make([]Color, w * h)
	defer delete(out)
	tiles_to_buf(g, w, h, src, empty)
	for &p in out do p = empty
	if j.k == .Rot_Any {
		a := j.deg * math.PI / 180
		ca, sa := math.cos(a), math.sin(a)
		cx, cy := f32(j.b.x0 + j.b.x1) / 2, f32(j.b.y0 + j.b.y1) / 2
		for y in 0 ..< h {
			for x in 0 ..< w {
				dx, dy := f32(x) + 0.5 - cx, f32(y) + 0.5 - cy
				// the inverse turn: where this pixel's colour comes from
				sx := cx + dx * ca + dy * sa
				sy := cy - dx * sa + dy * ca
				out[y * w + x] = sample_bilinear(src, w, h, sx - 0.5, sy - 0.5, empty)
			}
		}
	} else {
		for y in 0 ..< h {
			for x in 0 ..< w {
				p := src[y * w + x]
				if p == empty do continue
				nx, ny := xform_px(j.k, j.b, j.n0, x, y)
				if nx >= 0 && ny >= 0 && nx < w && ny < h do out[ny * w + nx] = p
			}
		}
	}
	tiles_from_buf(g, w, h, out, empty)
}

LAYER_XFORM_DONE := [Layer_Xform]string {
	.Flip_H  = "flipped horizontally",
	.Flip_V  = "flipped vertically",
	.Rot_CW  = "turned 90 clockwise",
	.Rot_CCW = "turned 90 counter-clockwise",
	.Rot_180 = "turned 180",
	.Rot_Any = "turned",
}

// Mirrors or turns the selected layers (see the top of this file). `deg` (clockwise) is for .Rot_Any.
// Returns false, with the reason, when nothing changed.
layer_transform :: proc(d: ^Doc, k: Layer_Xform, deg: f32 = 0) -> (ok: bool, why: string) {
	if k == .Rot_Any && math.mod(deg, 360) == 0 do return false, "the angle turns it all the way round"
	targets, locked := layer_xform_targets(d)
	if len(targets) == 0 {
		return false, locked > 0 ? "the selected layers are locked" : "there are no pixel layers selected: a group needs layers in it"
	}
	// the box around everything they hold
	b: Box
	any := false
	for i in targets {
		if lb, lok := tiles_bounds(&d.layers[i].pix, d.w, d.h, {}); lok {
			b = any ? box_union(b, lb) : lb
			any = true
		}
	}
	if !any do return false, "the selected layers are empty"
	bw, bh := b.x1 - b.x0, b.y1 - b.y0
	// the turned box keeps the middle; when that falls between pixels, a clockwise turn rounds down and a
	// counter-clockwise one up, so turning one way and back puts every pixel where it was
	half :: proc(v: int, up: bool) -> int {return int(up ? math.ceil(f64(v) / 2) : math.floor(f64(v) / 2))}
	n0 := [2]int{half(b.x0 + b.x1 - bh, k == .Rot_CCW), half(b.y0 + b.y1 - bw, k == .Rot_CCW)}
	j := Xform_Job{k, b, n0, deg}
	history_push(d)
	m := xform_affine(k, b, n0, deg)
	for i in targets {
		l := &d.layers[i]
		if l.text.on do layer_rasterize(d, l) // text can't be mirrored or turned: it becomes pixels
		if l.shape != nil {
			ns := shape_transformed(l.shape, m)
			shape_release(l.shape)
			l.shape = ns
			shape_render_layer(d, i)
		} else {
			xform_grid(d, &l.pix, j, {})
		}
		if l.has_mask do xform_grid(d, &l.mask, j, MASK_EMPTY)
	}
	doc_touch_all(d)
	n := len(targets)
	msg := fmt.tprintf("%s %s", n == 1 ? name_str(&d.layers[targets[0]].name) : fmt.tprintf("%d layers", n), LAYER_XFORM_DONE[k])
	if k == .Rot_Any do msg = fmt.tprintf("%s %v deg", msg, deg)
	if locked > 0 do msg = fmt.tprintf("%s (%d locked left alone)", msg, locked)
	set_status(msg)
	return true, ""
}

// The menu commands: a status line says why nothing happened.
layer_transform_cmd :: proc(d: ^Doc, k: Layer_Xform, deg: f32 = 0) {
	if ok, why := layer_transform(d, k, deg); !ok do set_statusf("Nothing changed: %s", why)
}

// The menu items, in the Layer menu and the layer list's right-click menu. `plural`: several layers, or a group.
layer_xform_items :: proc(plural: bool) {
	what := plural ? "Layers" : "Layer"
	popup_item(fmt.tprintf("Flip %s Horizontal", what), cmd = .Layer_Flip_H)
	popup_item(fmt.tprintf("Flip %s Vertical", what), cmd = .Layer_Flip_V)
	popup_item(fmt.tprintf("Rotate %s 90 CW", what), cmd = .Layer_Rotate_CW)
	popup_item(fmt.tprintf("Rotate %s 90 CCW", what), cmd = .Layer_Rotate_CCW)
	popup_item(fmt.tprintf("Rotate %s 180", what), cmd = .Layer_Rotate_180)
	popup_item(fmt.tprintf("Rotate %s by Angle...", what), cmd = .Layer_Rotate_Any)
}
