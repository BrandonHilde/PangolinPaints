package pangolin

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"

// The MCP server's Paints side (see shared_mcp.odin): the document tools, and painting that the macro nodes don't
// cover: brush strokes along points, bucket fill, gradients and text layers.

mcp_app_instructions :: proc() -> string {
	return `Pangolin Paints is a layered painting program: brushes (round, oil, smudge, blur, dodge), selections, adjustments and filters, layer masks and groups, text layers, and frames for animation. Its own format is .ppnt; it opens and exports PNG, JPEG, WebP, PSD, KRA, TIFF and more.
- Paint with paint_strokes (points along each stroke, with color and size), fill shapes with fill_polygon (or bucket_fill, or a selection plus edit.Fill), shade with gradient, write with add_text.
- Watercolor (paint_strokes with tool watercolor) is transparent: washes darken what they cross. Its dry_paint setting decides how a stroke meets the paint already on the layer: 100 glazes over it crisply, 0 bleeds into it (wet-in-wet).
- Layers are listed bottom first: index 0 is the bottom layer. Painting goes on the active layer; pick another with the layer.Pick operation. A new painting has a white background layer with an empty Layer 1 above it, which is active.
- Operations that work on a selection (fill, clear, filters) work on the whole layer when nothing is selected.`
}

// --mcp without --show: the app with no window, answering requests until stdin closes. The user's settings, brushes
// and macros are read; nothing of theirs is written.
mcp_headless :: proc(open: []string) -> int {
	brush_init()
	brush_lib_refresh()
	swatches_set_preset(.Oil_Paints)
	set_fg(fg)
	tool_groups_default()
	prefs_load()
	macros_refresh()
	d := doc_new_painting(new_w, new_h, "Untitled", new_bg_color(new_bg))
	d.modified = false
	add_doc(d)
	for p in open {
		if ok, msg := mcp_app_open(p); !ok do fmt.eprintln(msg)
	}
	mcp_start()
	mcp_serve()
	return 0
}

// ---------------------------------------------------------------------------
// Document
// ---------------------------------------------------------------------------

mcp_app_doc_info :: proc(sb: ^strings.Builder) {
	d := doc
	strings.write_string(sb, `{"name":`)
	json_str(sb, name_str(&d.title))
	strings.write_string(sb, `,"path":`)
	json_str(sb, d.path)
	fmt.sbprintf(sb, `,"modified":%v,"width":%d,"height":%d,"active_layer":%d,"layers":[`, d.modified, d.w, d.h, d.active_layer)
	blends := blend_names_slice()
	for &l, i in d.layers {
		if i > 0 do strings.write_byte(sb, ',')
		kind := "raster"
		if l.is_group {
			kind = "group"
		} else if l.text.on {
			kind = "text"
		} else if l.shape != nil {
			kind = "vector"
		}
		fmt.sbprintf(sb, `{{"index":%d,"name":`, i)
		json_str(sb, name_str(&l.name))
		fmt.sbprintf(sb, `,"kind":"%s","visible":%v,"locked":%v,"opacity":%d,"blend":`, kind, l.visible, l.locked, int(math.round(f32(l.opacity) * 100 / 255)))
		json_str(sb, int(l.blend) < len(blends) ? blends[int(l.blend)] : "")
		if l.parent != 0 {
			for &g, gi in d.layers do if g.uid == l.parent do fmt.sbprintf(sb, `,"in_group":%d`, gi)
		}
		if l.has_mask do fmt.sbprintf(sb, `,"mask":%v`, l.mask_on ? "on" : "off")
		if l.lock_alpha do strings.write_string(sb, `,"lock_transparency":true`)
		if layer_is_selected(d, i) && (len(d.layer_sel) > 1) do strings.write_string(sb, `,"selected":true`)
		if l.text.on {
			strings.write_string(sb, `,"text":`)
			json_str(sb, text_str(&l.text))
		}
		strings.write_byte(sb, '}')
	}
	fmt.sbprintf(sb, `],"frames":%d,"active_frame":%d,"selection":`, len(d.frames), d.active_frame)
	if d.sel != nil {
		b := d.sel.bbox
		fmt.sbprintf(sb, `{{"x":%d,"y":%d,"width":%d,"height":%d}}`, b.x0, b.y0, b.x1 - b.x0, b.y1 - b.y0)
	} else {
		strings.write_string(sb, "null")
	}
	strings.write_string(sb, `,"foreground":`)
	json_color(sb, fg)
	strings.write_string(sb, `,"background":`)
	json_color(sb, bg)
	if d.edit_mask do strings.write_string(sb, `,"painting_on":"mask"`)
	fmt.sbprintf(sb, `,"undo_steps":%d,"redo_steps":%d}}`, len(d.undo), len(d.redo))
}

mcp_app_pixels :: proc(layer: int) -> (pix: []Color, w, h: int, msg: string) {
	d := doc
	if layer >= len(d.layers) do return nil, 0, 0, fmt.tprintf("there are %d layers (0..%d)", len(d.layers), len(d.layers) - 1)
	if layer >= 0 {
		if d.layers[layer].is_group do return nil, 0, 0, "that layer is a group: it has no pixels of its own"
		pix, w, h = export_layer_pixels(d, layer, 100)
	} else {
		pix, w, h = export_frame_pixels(d, d.active_frame, 100)
	}
	return
}

mcp_app_new :: proc(w, h: int, bg: Color, args: json.Object) -> (ok: bool, msg: string) {
	d := doc_new_painting(w, h, "Untitled", bg)
	d.modified = false
	add_doc(d)
	return true, ""
}

mcp_app_open :: proc(path: string) -> (ok: bool, msg: string) {
	if !os.exists(path) do return false, fmt.tprintf("there is no file %s", path)
	for d, i in docs {
		if d.path == path {
			switch_doc(i)
			return true, ""
		}
	}
	d, err := doc_load(path)
	if err != "" do return false, err
	add_doc(d)
	recent_add(path)
	return true, ""
}

mcp_app_save :: proc(path: string) -> (ok: bool, msg: string) {
	d := doc
	p := path
	if p == "" {
		if d.path == "" do return false, "the painting has no file yet: give a path"
		p = d.path
	}
	if lower_ext(p) != ".ppnt" do p = fmt.tprintf("%s.ppnt", p)
	tools_commit_pending()
	data := project_encode(d)
	if !write_file(p, data) do return false, fmt.tprintf("could not write %s", p)
	if p != d.path {
		if d.path != "" do delete(d.path)
		d.path = strings.clone(p)
		name_set(&d.title, path_stem(p))
	}
	d.modified = false
	recent_add(p)
	return true, fmt.tprintf("Saved %s (%d KB)", p, len(data) / 1024)
}

mcp_app_export :: proc(path: string, scale_pct: int) -> (ok: bool, msg: string) {
	f: Export_Format
	switch lower_ext(path) {
	case ".png":
		f = .PNG
	case ".jpg", ".jpeg":
		f = .JPG
	case ".bmp":
		f = .BMP
	case ".tga":
		f = .TGA
	case ".qoi":
		f = .QOI
	case ".tif", ".tiff":
		f = .TIFF
	case ".gif":
		f = .GIF
	case:
		return false, "the extension must be one of .png .jpg .bmp .tga .qoi .tif .gif"
	}
	tools_commit_pending()
	return export_to_path(doc, path, f, export_quality, clamp(scale_pct, 1, 10000))
}

mcp_app_docs :: proc() -> (names: []string, active: int) {
	out := make([]string, len(docs), context.temp_allocator)
	for d, i in docs {
		out[i] = fmt.tprintf("%s (%dx%d)%s", doc_display_name(d), d.w, d.h, d.path != "" ? fmt.tprintf(" %s", d.path) : "")
		if d == doc do active = i
	}
	return out, active
}

mcp_app_switch :: proc(i: int) -> bool {
	if i < 0 || i >= len(docs) do return false
	switch_doc(i)
	return true
}

mcp_app_close :: proc(discard: bool) -> (ok: bool, msg: string) {
	if doc.modified && !discard do return false, "the painting has unsaved changes: save it, or pass discard: true"
	close_doc(doc)
	return true, ""
}

mcp_app_undo :: proc(redo: bool) -> bool {
	d := doc
	tools_commit_pending()
	stop_playback()
	if !(redo ? history_redo(d) : history_undo(d)) do return false
	doc_touch_all(d)
	d.sel_dirty, d.thumb_dirty = true, true
	return true
}

// ---------------------------------------------------------------------------
// Painting
// ---------------------------------------------------------------------------

MCP_STROKE_TOOLS := [?]struct {
	key:  string,
	tool: Tool,
} {{"brush", .Brush}, {"oil", .Oil}, {"watercolor", .Watercolor}, {"smudge", .Smudge}, {"blend", .Blender}, {"eraser", .Eraser}, {"blur", .Blur}, {"dodge", .Dodge}}

// What stops painting on the active layer, or "".
@(private = "file")
paint_problem :: proc() -> string {
	l := &doc.layers[doc.active_layer]
	if l.is_group do return "the active layer is a group: pick a layer in it (layer.Pick)"
	if l.locked do return "the active layer is locked"
	if !l.visible do return "the active layer is hidden"
	return ""
}

// Runs `body` as one undo step; a failure puts the painting back.
@(private = "file")
mcp_edit :: proc(r: ^Mcp_Result, body: proc(args: json.Object, r: ^Mcp_Result) -> bool, args: json.Object) {
	if p := paint_problem(); p != "" {
		mcp_fail(r, p)
		return
	}
	if ok, msg := macro_begin(); !ok {
		mcp_fail(r, msg)
		return
	}
	ok := body(args, r)
	macro_end(ok)
	if ok do mcp_doc_summary(r)
}

@(private = "file")
paint_strokes :: proc(args: json.Object, r: ^Mcp_Result) -> bool {
	strokes, sok := args["strokes"].(json.Array)
	if !sok || len(strokes) == 0 {
		mcp_fail(r, "strokes must be a list of {points, ...}")
		return false
	}
	before := target_pixels()
	saved := brushes
	mirror := mirror_on
	blend := brush_blend
	mirror_on = false // the points are where the agent wants paint, once
	defer {
		brushes = saved
		mirror_on = mirror
		brush_blend = blend
	}
	// settings at the top apply to every stroke; a stroke's own override them
	get :: proc(o, top: json.Object, key: string) -> (json.Value, bool) {
		if v, ok := o[key]; ok do return v, true
		v, ok := top[key]
		return v, ok
	}
	for sv, si in strokes {
		o, ook := sv.(json.Object)
		if !ook {
			mcp_failf(r, "stroke %d: must be an object", si + 1)
			return false
		}
		pv, has := o["points"]
		pts, pok := mcp_points(pv)
		if !has || !pok || len(pts) == 0 {
			mcp_failf(r, "stroke %d: points must be [[x, y], ...]", si + 1)
			return false
		}
		t := Tool.Brush
		if tv, ok := get(o, args, "tool"); ok {
			name, _ := tv.(json.String)
			found := false
			for st in MCP_STROKE_TOOLS do if strings.equal_fold(st.key, string(name)) {
				t, found = st.tool, true
			}
			if !found {
				mcp_failf(r, "stroke %d: tool must be brush, oil, watercolor, smudge, blend, eraser, blur or dodge", si + 1)
				return false
			}
		}
		b := saved[t]
		if pv, ok := get(o, args, "preset"); ok {
			name, _ := pv.(json.String)
			cur: Name
			if !brush_from_preset(t, string(name), &b, &cur) {
				sb := strings.builder_make(context.temp_allocator)
				fmt.sbprintf(&sb, "stroke %d: %s has no preset %q. Presets:", si + 1, TOOL_NAMES[t], name)
				for p in brush_builtins(t) do fmt.sbprintf(&sb, " %q", p.name)
				for p in user_presets do if p.kind == brush_kind(t) do fmt.sbprintf(&sb, " %q", p.name)
				mcp_fail(r, strings.to_string(sb))
				return false
			}
		}
		num :: proc(o, top: json.Object, key: string, lo, hi: int, v: ^int) {
			x, ok := get(o, top, key)
			if !ok do return
			#partial switch n in x {
			case json.Integer:
				v^ = clamp(int(n), lo, hi)
			case json.Float:
				v^ = clamp(int(math.round(n)), lo, hi)
			}
		}
		num(o, args, "size", 1, BRUSH_MAX, &b.size)
		num(o, args, "opacity", 1, 100, &b.opacity)
		num(o, args, "flow", 1, 100, &b.flow)
		num(o, args, "hardness", 0, 100, &b.hardness)
		num(o, args, "strength", 0, 100, &b.strength)
		num(o, args, "spacing", 1, 200, &b.spacing)
		num(o, args, "scatter", 0, 100, &b.scatter)
		num(o, args, "size_jitter", 0, 100, &b.size_jitter)
		num(o, args, "grain", 0, 100, &b.grain)
		num(o, args, "angle", 0, 359, &b.angle)
		num(o, args, "roundness", 5, 100, &b.roundness)
		num(o, args, "taper_length", 1, 100, &b.taper)
		num(o, args, "load", 0, 100, &b.load)
		num(o, args, "bristles", 0, 100, &b.bristles)
		if t == .Watercolor {
			num(o, args, "water", 0, 100, &b.wet)
		} else {
			num(o, args, "wet", 0, 100, &b.wet)
		}
		num(o, args, "edges", 0, 100, &b.edge)
		num(o, args, "granulation", 0, 100, &b.granulation)
		num(o, args, "dry_paint", 0, 100, &b.dry_paint)
		num(o, args, "angle_jitter", 0, 100, &b.angle_jitter)
		num(o, args, "texture_scale", TEX_SCALE_MIN, TEX_SCALE_MAX, &b.tex_scale)
		num(o, args, "reach", 0, 100, &b.reach)
		flag :: proc(o, top: json.Object, key: string, v: ^bool) {
			if x, ok := get(o, top, key); ok do v^ = x.(json.Boolean) or_else v^
		}
		flag(o, args, "rotate", &b.follow)
		#partial switch t {
		case .Blur:
			flag(o, args, "sharpen", &b.alt_mode)
		case .Dodge:
			flag(o, args, "burn", &b.alt_mode)
		case .Blender:
			flag(o, args, "all_layers", &b.clone_merged)
		}
		if tv, ok := get(o, args, "tip"); ok {
			name, _ := tv.(json.String)
			found := false
			for n, k in TIP_NAMES do if k != .Image && strings.equal_fold(n, string(name)) { // (a picture comes with its preset)
				b.tip, found = k, true
			}
			if !found {
				mcp_failf(r, "stroke %d: tip must be round, bristle, chalk or flat", si + 1)
				return false
			}
		}
		if tv, ok := get(o, args, "blend_type"); ok {
			name, _ := tv.(json.String)
			found := false
			for n, k in BLEND_TYPE_KEYS do if strings.equal_fold(n, string(name)) {
				b.blend_type, found = k, true
			}
			if !found {
				mcp_failf(r, "stroke %d: blend_type must be merge, smear, edges, dry or tint", si + 1)
				return false
			}
		}
		if tv, ok := get(o, args, "mixing"); ok {
			name, _ := tv.(json.String)
			found := false
			for n, k in MIXING_KEYS do if strings.equal_fold(n, string(name)) {
				b.mixing, found = k, true
			}
			if !found {
				mcp_failf(r, "stroke %d: mixing must be smooth, paint or plain", si + 1)
				return false
			}
		}
		if tv, ok := get(o, args, "tones"); ok {
			name, _ := tv.(json.String)
			TONES :: [3]string{"shadows", "midtones", "highlights"}
			found := false
			for n, k in TONES do if strings.equal_fold(n, string(name)) {
				b.tone, found = k, true
			}
			if !found {
				mcp_failf(r, "stroke %d: tones must be shadows, midtones or highlights", si + 1)
				return false
			}
		}
		brush_blend = blend
		if bv, ok := get(o, args, "blend"); ok {
			name, _ := bv.(json.String)
			found := false
			for n, k in BLEND_NAMES do if k != .Erase && strings.equal_fold(n, string(name)) {
				brush_blend, found = k, true
			}
			if !found {
				mcp_failf(r, "stroke %d: blend must be a blend mode such as Normal, Multiply or Screen", si + 1)
				return false
			}
		}
		b.smoothing = 0 // the stroke goes through the points as given
		b.airbrush = false // there is no time between the points for it to build up
		b.pressure = .Off
		if tv, ok := get(o, args, "taper"); ok {
			if on, _ := tv.(json.Boolean); on do b.pressure = .Taper
		}
		brushes[t] = b
		col := fg
		if cv, ok := get(o, args, "color"); ok {
			c, cok := mcp_color(cv)
			if !cok {
				mcp_failf(r, "stroke %d: color must be like \"#ff8800\" or [r, g, b]", si + 1)
				return false
			}
			col = c
		}
		// the brush engine curves between the midpoints of the points, which rounds corners off: unless asked for that,
		// points every few pixels along each segment keep the stroke on the lines between the given points
		smooth := false
		if sv, ok := get(o, args, "smooth"); ok do smooth = sv.(json.Boolean) or_else false
		if !smooth && len(pts) > 2 {
			dense := make([dynamic]Vec2, context.temp_allocator)
			for i in 0 ..< len(pts) - 1 {
				a, b := pts[i], pts[i + 1]
				n := max(int(vlen(b - a) / 3), 1)
				for k in 0 ..< n do append(&dense, a + (b - a) * (f32(k) / f32(n)))
			}
			append(&dense, pts[len(pts) - 1])
			pts = dense[:]
		}
		if !stroke_begin(t, pts[0], col) {
			mcp_failf(r, "stroke %d: %s", si + 1, name_str(&status_msg))
			return false
		}
		if len(pts) == 1 {
			stroke_move(pts[0] + {0.01, 0})
		}
		for p in pts[1:] do stroke_move(p)
		stroke_end()
	}
	report_change(r, before, fmt.tprintf("Painted %d stroke%s", len(strokes), len(strokes) == 1 ? "" : "s"))
	return true
}

// The pixels painting goes to (the active layer, its mask or a color channel), to compare before and after (temp memory).
@(private = "file")
target_pixels :: proc() -> []Color {
	d := doc
	g, empty, _ := doc_target(d)
	buf := make([]Color, d.w * d.h, context.temp_allocator)
	tiles_to_buf(g, d.w, d.h, buf, empty)
	return buf
}

// Says what a drawing call changed: how many pixels, where, and on which layer. A fill that covered most of the canvas
// is often a mistake (the point was outside the outline meant, or the outline has a gap), so it says so.
@(private = "file")
report_change :: proc(r: ^Mcp_Result, before: []Color, what: string, fill := false) {
	d := doc
	after := target_pixels()
	n := 0
	x0, y0, x1, y1 := d.w, d.h, -1, -1
	for i in 0 ..< len(after) {
		if after[i] == before[i] do continue
		n += 1
		x, y := i % d.w, i / d.w
		x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
	}
	l := &d.layers[d.active_layer]
	on := fmt.tprintf("layer %d %q%s", d.active_layer, name_str(&l.name), d.edit_mask ? " (its mask)" : "")
	if n == 0 {
		mcp_textf(r, "%s: nothing changed on %s. The selection, locked transparency or paint the color already there can be why.", what, on)
		return
	}
	pct := f64(n) * 100 / f64(d.w * d.h)
	msg := fmt.tprintf("%s: changed %d pixels (%.3g%% of the canvas) in x=%d..%d, y=%d..%d on %s.", what, n, pct, x0, x1, y0, y1, on)
	if fill && pct > 50 {
		msg = fmt.tprintf("%s That's most of the canvas: if you meant to fill inside an outline, the point may be outside it or the outline may have a gap. undo takes it back.", msg)
	}
	mcp_text(r, msg)
}

@(private = "file")
fill_polygon :: proc(args: json.Object, r: ^Mcp_Result) -> bool {
	pts, ok := mcp_points(args["points"])
	if !ok || len(pts) < 3 {
		mcp_fail(r, "points must be [[x, y], ...]: three corners or more")
		return false
	}
	col, cok := mcp_arg_color(args, "color", fg)
	if !cok {
		mcp_fail(r, "color must be like \"#ff8800\" or [r, g, b]")
		return false
	}
	op := f32(clamp(mcp_arg_int(args, "opacity", 100), 1, 100)) / 100
	d := doc
	before := target_pixels()
	shape := sel_polygon(d.w, d.h, pts) // the lasso's own edges, smoothed
	defer delete(shape)
	g, empty, is_mask := doc_target(d)
	cur := make([]Color, d.w * d.h, context.temp_allocator)
	copy(cur, before)
	c := col
	if is_mask {
		v := luma(col)
		c = Color{v, v, v, 255}
	}
	lock := !is_mask && d.layers[d.active_layer].lock_alpha
	history_push(d)
	for i in 0 ..< len(cur) {
		if shape[i] == 0 do continue
		a := f32(shape[i]) / 255 * op * f32(sel_at(d, i)) / 255
		if a <= 0 do continue
		cur[i] = lock ? lock_mix(cur[i], c, a) : over_px(cur[i], c, a)
	}
	tiles_from_buf(g, d.w, d.h, cur, empty)
	doc_touch_all(d)
	report_change(r, before, fmt.tprintf("Filled a %d-corner polygon", len(pts)))
	return true
}

@(private = "file")
fill_at :: proc(args: json.Object, r: ^Mcp_Result) -> bool {
	x, xok := mcp_arg_num(args, "x")
	y, yok := mcp_arg_num(args, "y")
	d := doc
	if !xok || !yok || x < 0 || y < 0 || int(x) >= d.w || int(y) >= d.h {
		mcp_failf(r, "x, y must be a point in the %dx%d canvas", d.w, d.h)
		return false
	}
	col, cok := mcp_arg_color(args, "color", fg)
	if !cok {
		mcp_fail(r, "color must be like \"#ff8800\" or [r, g, b]")
		return false
	}
	before := target_pixels()
	saved := topts
	defer topts = saved
	topts.tolerance = clamp(mcp_arg_int(args, "tolerance", topts.tolerance), 0, 255)
	topts.contiguous = mcp_arg_bool(args, "contiguous", true)
	topts.sample_merged = mcp_arg_bool(args, "sample_all_layers", false)
	topts.antialias = true
	topts.fill_opacity = clamp(mcp_arg_int(args, "opacity", 100), 1, 100)
	bucket_fill({f32(x), f32(y)}, col)
	report_change(r, before, fmt.tprintf("Filled from %d,%d", int(x), int(y)), fill = true)
	return true
}

@(private = "file")
gradient_fill :: proc(args: json.Object, r: ^Mcp_Result) -> bool {
	pts, ok := mcp_points(args["points"])
	if !ok || len(pts) != 2 {
		mcp_fail(r, "points must be [[x0, y0], [x1, y1]]: where the gradient starts and ends")
		return false
	}
	c0, ok0 := mcp_arg_color(args, "from", fg)
	c1, ok1 := mcp_arg_color(args, "to", bg)
	if !ok0 || !ok1 {
		mcp_fail(r, "from and to must be colors, like \"#ff8800\" or \"transparent\"")
		return false
	}
	kind := Grad_Kind.Linear
	if k, has := mcp_arg_str(args, "kind"); has {
		found := false
		for name, gk in GRAD_NAMES do if strings.equal_fold(name, k) {
			kind, found = gk, true
		}
		if !found {
			mcp_fail(r, "kind must be linear, radial, reflected or diamond")
			return false
		}
	}
	before := target_pixels()
	saved_t, saved_fg, saved_bg := topts, fg, bg
	defer {
		topts = saved_t
		fg, bg = saved_fg, saved_bg
	}
	topts.grad_kind, topts.grad_reverse, topts.grad_to_clear = kind, false, false
	topts.fill_opacity = clamp(mcp_arg_int(args, "opacity", 100), 1, 100)
	fg, bg = c0, c1
	d := doc
	g, empty, _ := doc_target(d)
	drag.orig = make([]Color, d.w * d.h)
	defer {
		delete(drag.orig)
		drag.orig = nil
	}
	tiles_to_buf(g, d.w, d.h, drag.orig, empty)
	gradient_render(pts[0], pts[1])
	report_change(r, before, "Drew the gradient")
	return true
}

@(private = "file")
add_text :: proc(args: json.Object, r: ^Mcp_Result) -> bool {
	s, _ := mcp_arg_str(args, "text")
	if s == "" {
		mcp_fail(r, "text is required")
		return false
	}
	x, _ := mcp_arg_num(args, "x")
	y, _ := mcp_arg_num(args, "y")
	col, cok := mcp_arg_color(args, "color", fg)
	if !cok {
		mcp_fail(r, "color must be like \"#ff8800\" or [r, g, b]")
		return false
	}
	text_defaults_init()
	ti := text_defaults
	if f, has := mcp_arg_str(args, "font"); has {
		fonts_ensure()
		found := ""
		for uf in ufonts do if strings.equal_fold(uf.name, f) do found = uf.name
		if found == "" do for uf in ufonts do if found == "" && strings.contains(strings.to_lower(uf.name, context.temp_allocator), strings.to_lower(f, context.temp_allocator)) do found = uf.name
		if found == "" {
			mcp_failf(r, "no font matches %q: see list_fonts", f)
			return false
		}
		name_set(&ti.font, found)
	}
	ti.on = true
	ti.n = 0
	ti.npal = 0
	ti.size = clamp(mcp_arg_int(args, "size", ti.size), 4, 2000)
	if a, has := mcp_arg_str(args, "align"); has {
		switch strings.to_lower(a, context.temp_allocator) {
		case "left":
			ti.align = 0
		case "center", "centre":
			ti.align = 1
		case "right":
			ti.align = 2
		}
	}
	ti.x, ti.y = f32(x), f32(y)
	ti.color = col
	for c in s {
		if c == '\r' || (c < 32 && c != '\n') do continue
		buf, n := encode_rune(c)
		if ti.n + n > TEXT_MAX do break
		text_insert_bytes(&ti, ti.n, buf[:n], 0)
	}
	text_color_all(&ti, col)
	d := doc
	name := s
	if i := strings.index_byte(name, '\n'); i >= 0 do name = name[:i]
	if len(name) > 30 do name = name[:30]
	l := layer_make(name, d.w, d.h)
	l.text = ti
	l.span_id = span_next_id(d)
	li := layer_insert_above(d, l, d.active_layer)
	d.active_layer = li
	d.edit_mask = false
	text_render_layer(d, li)
	doc_touch_all(d)
	b := d.layers[li].text.bx
	mcp_textf(r, "Added text layer %d; the text covers x=%d..%d, y=%d..%d.", li, b.x0, b.x1, b.y0, b.y1)
	return true
}

@(private = "file")
encode_rune :: proc(c: rune) -> ([4]u8, int) {
	buf: [4]u8
	n := 0
	switch {
	case c < 0x80:
		buf[0] = u8(c)
		n = 1
	case c < 0x800:
		buf[0], buf[1] = u8(0xc0 | (c >> 6)), u8(0x80 | (c & 0x3f))
		n = 2
	case c < 0x10000:
		buf[0], buf[1], buf[2] = u8(0xe0 | (c >> 12)), u8(0x80 | ((c >> 6) & 0x3f)), u8(0x80 | (c & 0x3f))
		n = 3
	case:
		buf[0], buf[1], buf[2], buf[3] = u8(0xf0 | (c >> 18)), u8(0x80 | ((c >> 12) & 0x3f)), u8(0x80 | ((c >> 6) & 0x3f)), u8(0x80 | (c & 0x3f))
		n = 4
	}
	return buf, n
}

STROKE_SCHEMA :: `{"type":"object","properties":{
"strokes":{"type":"array","minItems":1,"description":"Each stroke: its points and, optionally, its own settings (which override the ones given at the top).","items":{"type":"object","properties":{
 "points":{"type":"array","description":"[[x, y], ...] in canvas pixels. The stroke follows straight lines between them, corners included (see smooth); one point paints a dab.","items":{"type":"array","items":{"type":"number"},"minItems":2,"maxItems":2}},
 "color":{"type":["string","array"]},"size":{"type":"number"},"opacity":{"type":"number"},"flow":{"type":"number"},"hardness":{"type":"number"},"strength":{"type":"number"},"tool":{"type":"string"},"preset":{"type":"string"},"taper":{"type":"boolean"},"taper_length":{"type":"number"},"smooth":{"type":"boolean"},
 "spacing":{"type":"number"},"scatter":{"type":"number"},"size_jitter":{"type":"number"},"grain":{"type":"number"},"angle":{"type":"number"},"roundness":{"type":"number"},"tip":{"type":"string"},"rotate":{"type":"boolean"},"blend":{"type":"string"},
 "load":{"type":"number"},"wet":{"type":"number"},"bristles":{"type":"number"},"water":{"type":"number"},"edges":{"type":"number"},"granulation":{"type":"number"},"dry_paint":{"type":"number"},"sharpen":{"type":"boolean"},"burn":{"type":"boolean"},"tones":{"type":"string"},
 "blend_type":{"type":"string"},"mixing":{"type":"string"},"reach":{"type":"number"},"all_layers":{"type":"boolean"},"angle_jitter":{"type":"number"},"texture_scale":{"type":"number"}},"required":["points"]}},
"tool":{"type":"string","enum":["brush","oil","watercolor","smudge","blend","eraser","blur","dodge"],"description":"Default brush."},
"color":{"type":["string","array"],"description":"\"#rrggbb\", \"#rrggbbaa\", a CSS name or [r, g, b(, a)]. Default: the foreground color."},
"size":{"type":"number","description":"Diameter in canvas pixels."},
"opacity":{"type":"number","description":"1..100: how solid one stroke is at most."},
"flow":{"type":"number","description":"1..100: how much each dab adds."},
"hardness":{"type":"number","description":"0..100: soft to hard edge."},
"strength":{"type":"number","description":"0..100, for smudge, blend, blur and dodge."},
"preset":{"type":"string","description":"Start from this brush preset of the tool (e.g. Pencil); size etc. still override it."},
"taper":{"type":"boolean","description":"Thin the ends of each stroke, like a lifted pen."},
"taper_length":{"type":"number","description":"1..100: how long the thin ends of a tapered stroke are."},
"spacing":{"type":"number","description":"1..200: distance between dabs, in percent of the size. High values give a row of dots."},
"scatter":{"type":"number","description":"0..100: throw dabs off the line by up to this percent of the size."},
"size_jitter":{"type":"number","description":"0..100: vary each dab's size at random by up to this percent."},
"grain":{"type":"number","description":"0..100: how much a paper texture breaks up the paint."},
"angle":{"type":"number","description":"0..359: the direction a tip that isn't round points in, in degrees."},
"roundness":{"type":"number","description":"5..100: squash the tip; 100 is round, low values a thin ellipse."},
"tip":{"type":"string","enum":["round","bristle","chalk","flat"],"description":"The dab's shape: round, bristle (streaky), chalk (grainy) or flat (calligraphy, knives)."},
"rotate":{"type":"boolean","description":"Turn the tip with the stroke's direction, like a flat brush."},
"blend":{"type":"string","description":"For brush, oil and watercolor: how the paint mixes with the layer, a blend mode such as Multiply, Screen or Overlay. Default Normal (for watercolor: its transparent glaze)."},
"load":{"type":"number","description":"Oil, 0..100: paint on the brush; it runs dry sooner at low values, never at 100."},
"wet":{"type":"number","description":"Oil, 0..100: how much color the brush picks up from the canvas and mixes in."},
"bristles":{"type":"number","description":"Oil and smudge (or a bristle tip), 0..100: how strongly bristle streaks show."},
"water":{"type":"number","description":"Watercolor, 0..100: how much water the brush carries. More spreads further: a little on dry paper, a long way into wet paint (wet-in-wet)."},
"edges":{"type":"number","description":"Watercolor, 0..100: how much pigment gathers along the edge where the water dries (darker rims)."},
"granulation":{"type":"number","description":"Watercolor, 0..100: how much pigment settles into the paper's hollows (speckle)."},
"dry_paint":{"type":"number","description":"Watercolor, 0..100: how dry the paint already on the layer is to this stroke. 100 (the default) glazes over it crisply; 0 bleeds and blends into it (wet-in-wet); in between, part of the way."},
"sharpen":{"type":"boolean","description":"Blur: sharpen instead."},
"burn":{"type":"boolean","description":"Dodge: burn (darken) instead of dodge."},
"tones":{"type":"string","enum":["shadows","midtones","highlights"],"description":"Dodge / burn: which tones change most."},
"blend_type":{"type":"string","enum":["merge","smear","edges","dry","tint"],"description":"Blend tool: merge melts everything into its surroundings; smear drags along the stroke; edges softens only where different colors meet; dry breaks colors up like pastel, without blurring; tint merges hue only and keeps light and dark."},
"mixing":{"type":"string","enum":["smooth","paint","plain"],"description":"Blend tool: smooth (perceptually even), paint (pigment: blue and yellow make green) or plain (simple average)."},
"reach":{"type":"number","description":"Blend tool, 0..100: how far colors spread into each other, in percent of the brush's radius."},
"all_layers":{"type":"boolean","description":"Blend tool: take the colors from all visible layers; the result goes on the active layer."},
"angle_jitter":{"type":"number","description":"0..100: turn each dab at random by up to this percent of a full turn."},
"texture_scale":{"type":"number","description":"10..800: size of the brush's texture, in percent."},
"smooth":{"type":"boolean","description":"Round the stroke into a flowing curve near the points instead of following straight lines between them (default false). Good for organic strokes from few points; corners are cut."}},"required":["strokes"]}`

mcp_app_tools :: proc(out: ^[dynamic]Mcp_Tool) {
	append(out, ..[]Mcp_Tool {
		{
			name = "paint_strokes",
			title = "Paint strokes",
			help = "Paints brush strokes on the active layer, as one undo step: each stroke through a list of points. Uses the app's real brushes (brush, oil, watercolor, smudge, blend, eraser, blur, dodge), each with all its settings, and respects the selection. Watercolor's dry_paint decides whether a stroke bleeds into the paint under it. Your own brush settings in the app aren't changed.",
			schema = STROKE_SCHEMA,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, paint_strokes, args)},
		},
		{
			name = "fill_polygon",
			title = "Fill a polygon",
			help = "Fills a shape given by its corners on the active layer (inside the selection, if there is one), with smooth edges, as one undo step. For mountains, shores, buildings and any flat shape: one call, no outline to close.",
			schema = `{"type":"object","properties":{"points":{"type":"array","description":"The corners in order, [[x, y], ...] in canvas pixels; the last joins back to the first. Use many points for a curved edge.","items":{"type":"array","items":{"type":"number"}}},"color":{"type":["string","array"],"description":"Default: the foreground color."},"opacity":{"type":"integer","minimum":1,"maximum":100}},"required":["points"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, fill_polygon, args)},
		},
		{
			name = "bucket_fill",
			title = "Bucket fill",
			help = "Fills the area of similar color around a point on the active layer, like the paint bucket (inside the selection, if there is one).",
			schema = `{"type":"object","properties":{"x":{"type":"number"},"y":{"type":"number"},"color":{"type":["string","array"],"description":"Default: the foreground color."},"tolerance":{"type":"integer","minimum":0,"maximum":255,"description":"How different a color may be and still be filled (default 32)."},"contiguous":{"type":"boolean","description":"Only the connected area (default true); false fills every matching pixel."},"sample_all_layers":{"type":"boolean","description":"Find the area from all visible layers, not just the active one."},"opacity":{"type":"integer","minimum":1,"maximum":100}},"required":["x","y"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, fill_at, args)},
		},
		{
			name = "gradient",
			title = "Gradient",
			help = "Draws a gradient on the active layer (inside the selection, if there is one) from one point to another.",
			schema = `{"type":"object","properties":{"points":{"type":"array","description":"[[x0, y0], [x1, y1]]: the start and end of the gradient.","items":{"type":"array","items":{"type":"number"}}},"from":{"type":["string","array"],"description":"Start color (default foreground)."},"to":{"type":["string","array"],"description":"End color (default background); \"transparent\" fades out."},"kind":{"type":"string","enum":["linear","radial","reflected","diamond"]},"opacity":{"type":"integer","minimum":1,"maximum":100}},"required":["points"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, gradient_fill, args)},
		},
		{
			name = "add_text",
			title = "Add text",
			help = "Adds a text layer above the active layer and makes it active. The text stays editable in the app.",
			schema = `{"type":"object","properties":{"text":{"type":"string","description":"The text; \n starts a new line."},"x":{"type":"number","description":"Left edge of the text block."},"y":{"type":"number","description":"Top edge of the text block."},"size":{"type":"integer","description":"Font size (em) in canvas pixels (default 48)."},"color":{"type":["string","array"]},"font":{"type":"string","description":"A font name from list_fonts (default Alice)."},"align":{"type":"string","enum":["left","center","right"]}},"required":["text","x","y"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {
				// a text layer can go above a group or a locked layer: only a document is needed
				if ok, msg := macro_begin(); !ok {
					mcp_fail(r, msg)
					return
				}
				ok := add_text(args, r)
				macro_end(ok)
				if ok do mcp_doc_summary(r)
			},
		},
		{
			name = "list_fonts",
			title = "List fonts",
			help = "The fonts add_text can use: the two that come with the app and those installed on this computer.",
			schema = `{"type":"object","properties":{"search":{"type":"string"}}}`,
			read_only = true,
			call = proc(args: json.Object, r: ^Mcp_Result) {
				fonts_ensure()
				q, _ := mcp_arg_str(args, "search")
				low := strings.to_lower(q, context.temp_allocator)
				sb := strings.builder_make(context.temp_allocator)
				n := 0
				for f in ufonts {
					if low != "" && !strings.contains(strings.to_lower(f.name, context.temp_allocator), low) do continue
					if n > 0 do strings.write_string(&sb, ", ")
					strings.write_string(&sb, f.name)
					n += 1
				}
				mcp_text(r, n > 0 ? strings.to_string(sb) : "No font matches.")
			},
		},
	})
}
