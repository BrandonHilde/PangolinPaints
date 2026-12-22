package pangolin

import "core:math"

// ---------------------------------------------------------------------------
// The Blend tool: ways to merge the colors already on the canvas
// ---------------------------------------------------------------------------
//
// Smudge drags the pixels under the brush along. This tool merges them instead, in one of several ways (Blend_Type),
// and mixes colors by a rule of your choice (Blend_Mixing). A stroke works on a copy of the layer in floating point,
// kept in the space the colors are mixed in: tiles are converted when the brush first reaches them, dabs change the
// copy, and the layer gets the result. So many light dabs add up without the rounding that leaves bands and mud.
// The copy only lasts for the stroke.
//
// The colors around the brush come from a coarse grid (Bl_Field): each cell the average of a square of pixels, blurred
// over the brush's Reach. It costs about the same for any brush size.

Blend_Type :: enum u8 {
	Merge, // everything under the brush melts into its surroundings
	Smear, // drags along the stroke, melting as it goes
	Edges, // only where different colors meet; texture and detail elsewhere stay
	Dry, // breaks colors into each other grain by grain, without blurring
	Tint, // merges hue and saturation, keeps light and dark
}

BLEND_TYPE_NAMES := [Blend_Type]string {
	.Merge = "Merge",
	.Smear = "Smear",
	.Edges = "Soft Edges",
	.Dry   = "Dry",
	.Tint  = "Color Only",
}

Blend_Mixing :: enum u8 {
	Smooth, // OKLab: even steps in lightness, no dark band between two colors
	Paint, // red-yellow-blue, like pigment: blue and yellow make green
	Plain, // the plain average Smudge uses
}

BLEND_MIXING_NAMES := [Blend_Mixing]string {
	.Smooth = "Smooth",
	.Paint  = "Like paint",
	.Plain  = "Plain",
}

blender_presets :: proc(add: proc(name: string, tool: Tool, b: Brush)) {
	b := brush_default(.Blender)
	add("Soft Merge", .Blender, b)
	p := b
	p.blend_type, p.mixing, p.strength, p.reach, p.hardness, p.tip, p.bristles, p.follow = .Smear, .Paint, 65, 25, 50, .Bristle, 45, true
	add("Wet Blend", .Blender, p)
	p = b
	p.blend_type, p.strength, p.reach, p.hardness = .Smear, 85, 10, 60
	add("Long Smear", .Blender, p)
	p = b
	p.blend_type, p.strength, p.reach, p.size = .Edges, 75, 35, 50
	add("Soften Edges", .Blender, p)
	p = b
	p.blend_type, p.strength, p.reach, p.size, p.hardness = .Dry, 45, 45, 60, 30
	add("Pastel Blend", .Blender, p)
	p = b
	p.blend_type, p.strength, p.reach, p.size = .Tint, 70, 70, 100
	add("Color Melt", .Blender, p)
	p = b
	p.strength, p.reach, p.size, p.hardness = 35, 90, 160, 0
	add("Big Soft Merge", .Blender, p)
	p = b
	p.blend_type, p.strength, p.reach, p.hardness, p.tip, p.tip_id, p.angle_jitter, p.spacing = .Merge, 80, 30, 100, .Image, builtin_img_id("Sponge"), 100, 25
	add("Sponge Blend", .Blender, p)
}

// ---------------------------------------------------------------------------
// Mixing spaces
// ---------------------------------------------------------------------------

@(private = "file")
LIN_N :: 16384

@(private = "file")
to_lin: [256]f32
@(private = "file")
to_srgb: [LIN_N + 1]f32 // 0..255, by linear light
@(private = "file")
tables_ready: bool

bl_tables_init :: proc() {
	if tables_ready do return
	tables_ready = true
	for &v, i in to_lin {
		c := f32(i) / 255
		v = c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4)
	}
	for &v, i in to_srgb {
		c := f32(i) / LIN_N
		v = 255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055)
	}
}

// A color in space `m`, times its alpha (which is the 4th value).
bl_from_color :: proc(c: Color, m: Blend_Mixing) -> [4]f32 {
	if c.a == 0 do return {}
	a := f32(c.a) / 255
	v: [3]f32
	switch m {
	case .Smooth:
		r, g, b := to_lin[c.r], to_lin[c.g], to_lin[c.b]
		l := math.pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1.0 / 3)
		mm := math.pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1.0 / 3)
		s := math.pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1.0 / 3)
		v = {
			0.2104542553 * l + 0.7936177850 * mm - 0.0040720468 * s,
			1.9779984951 * l - 2.4285922050 * mm + 0.4505937099 * s,
			0.0259040371 * l + 0.7827717662 * mm - 0.8086757660 * s,
		}
	case .Paint:
		// red-green-blue to red-yellow-blue: what white there is stays apart, yellow is taken out of red and green,
		// and green counts as yellow with blue
		r, g, b := f32(c.r) / 255, f32(c.g) / 255, f32(c.b) / 255
		w := min(r, g, b)
		r, g, b = r - w, g - w, b - w
		top := max(r, g, b)
		y := min(r, g)
		r, g = r - y, g - y
		y, b = y + g, b + g
		if n := max(r, y, b); n > 0 {
			k := top / n
			r, y, b = r * k, y * k, b * k
		}
		v = {r + w, y + w, b + w}
	case .Plain:
		v = {f32(c.r) / 255, f32(c.g) / 255, f32(c.b) / 255}
	}
	return {v.x * a, v.y * a, v.z * a, a}
}

// Back to a color, 0..255 per channel and alpha 0..1.
bl_to_rgb :: #force_inline proc(p: [4]f32, m: Blend_Mixing) -> (rgb: [3]f32, a: f32) {
	a = clamp(p.w, 0, 1)
	if a < 0.002 do return {}, 0
	v := p / p.w
	switch m {
	case .Smooth:
		l := v.x + 0.3963377774 * v.y + 0.2158037573 * v.z
		mm := v.x - 0.1055613458 * v.y - 0.0638541728 * v.z
		s := v.x - 0.0894841775 * v.y - 1.2914855480 * v.z
		l, mm, s = l * l * l, mm * mm * mm, s * s * s
		enc :: #force_inline proc(x: f32) -> f32 {return to_srgb[int(clamp(x, 0, 1) * LIN_N + 0.5)]}
		rgb = {
			enc(4.0767416621 * l - 3.3077115913 * mm + 0.2309699292 * s),
			enc(-1.2684380046 * l + 2.6097574011 * mm - 0.3413193965 * s),
			enc(-0.0041960863 * l - 0.7034186147 * mm + 1.7076147010 * s),
		}
	case .Paint:
		r, y, b := v.x, v.y, v.z
		w := min(r, y, b)
		r, y, b = r - w, y - w, b - w
		top := max(r, y, b)
		g := min(y, b)
		y, b = y - g, b - g
		r, g = r + y, g + y
		if n := max(r, g, b); n > 0 {
			k := top / n
			r, g, b = r * k, g * k, b * k
		}
		rgb = {clamp(r + w, 0, 1) * 255, clamp(g + w, 0, 1) * 255, clamp(b + w, 0, 1) * 255}
	case .Plain:
		rgb = {clamp(v.x, 0, 1) * 255, clamp(v.y, 0, 1) * 255, clamp(v.z, 0, 1) * 255}
	}
	return
}

// ---------------------------------------------------------------------------
// The stroke
// ---------------------------------------------------------------------------

Bl_Tile :: [TILE * TILE][4]f32

Bl_Stroke :: struct {
	work:   []^Bl_Tile, // the layer (or everything visible) in the mixing space, where the brush has been
	mixing: Blend_Mixing,
	dist:   f32, // along the stroke at the last dab
	seed:   u32,
}

bl_begin :: proc(s: ^Stroke) {
	bl_tables_init()
	d := doc
	s.wc_wrap = seamless_mode // (for wc_parts)
	s.bl.work = make([]^Bl_Tile, s.target.tw * s.target.th)
	s.bl.mixing = s.is_mask ? .Plain : s.b.mixing
	if s.b.blend_type == .Tint && !s.is_mask do s.bl.mixing = .Smooth // the space that keeps lightness apart
	if s.b.clone_merged && !s.is_mask do s.clone_src = doc_flat(d)
}

bl_end :: proc(s: ^Stroke) {
	for t in s.bl.work do free(t)
	delete(s.bl.work)
	s.bl.work = nil
}

@(private = "file")
bl_tile :: #force_inline proc(s: ^Stroke, tx, ty: int) -> ^Bl_Tile {
	t := s.bl.work[ty * s.target.tw + tx]
	return t != nil ? t : bl_tile_load(s, tx, ty)
}

@(private = "file")
bl_tile_load :: proc(s: ^Stroke, tx, ty: int) -> ^Bl_Tile {
	d := doc
	t := new(Bl_Tile)
	s.bl.work[ty * s.target.tw + tx] = t
	src := s.orig.t[ty * s.target.tw + tx]
	// neighbouring pixels are often the same color
	last: Color
	lastv := bl_from_color(last, s.bl.mixing)
	for y in 0 ..< TILE {
		for x in 0 ..< TILE {
			c: Color
			if s.clone_src != nil {
				px, py := min(tx * TILE + x, d.w - 1), min(ty * TILE + y, d.h - 1)
				c = s.clone_src[py * d.w + px]
			} else {
				c = src != nil ? src.pix[y * TILE + x] : s.empty
			}
			if c != last do last, lastv = c, bl_from_color(c, s.bl.mixing)
			t[y * TILE + x] = lastv
		}
	}
	return t
}

// The working color at a canvas pixel. Past the edges: around the other side in tiled mode, else the edge's color.
@(private = "file")
bl_at :: #force_inline proc(s: ^Stroke, x_in, y_in: int) -> [4]f32 {
	x, y := x_in, y_in
	if s.wc_wrap {
		x, y = x %% doc.w, y %% doc.h
	} else {
		x, y = clamp(x, 0, doc.w - 1), clamp(y, 0, doc.h - 1)
	}
	return bl_tile(s, x / TILE, y / TILE)[(y % TILE) * TILE + x % TILE]
}

// The colors around a dab, blurred: a grid of cells `q` canvas pixels wide.
@(private = "file")
Bl_Field :: struct {
	x0, y0: int, // canvas pixel of the first cell's corner
	q:      int,
	w, h:   int,
	v:      [][4]f32,
	edge:   []f32, // Edges: 0 where the colors around are alike, 1 where different ones meet
}

// Kept from dab to dab, so a stroke doesn't fill the frame's temporary memory.
@(private = "file")
fld_a, fld_b, scratch: [dynamic][4]f32
@(private = "file")
fld_e: [dynamic]f32

@(private = "file")
bl_field :: proc(s: ^Stroke, box: Box, reach: f32, edges: bool) -> (f: Bl_Field) {
	f.q = max(int(math.ceil(reach / 6)), 1)
	r := max(int(reach / f32(f.q) / 2 + 0.5), 1) // each of the two blur passes' radius, in cells
	pad := (2 * r + 2) * f.q
	fdiv :: proc(a, b: int) -> int {return a >= 0 ? a / b : -((-a + b - 1) / b)}
	// cells stay on one grid over the canvas, so the average doesn't jump about as the brush moves
	cx0, cy0 := fdiv(box.x0 - pad, f.q), fdiv(box.y0 - pad, f.q)
	cx1, cy1 := fdiv(box.x1 + pad, f.q) + 1, fdiv(box.y1 + pad, f.q) + 1
	f.x0, f.y0, f.w, f.h = cx0 * f.q, cy0 * f.q, cx1 - cx0, cy1 - cy0
	n := f.w * f.h
	resize(&fld_a, n)
	resize(&fld_b, n)
	// up to 4 x 4 pixels stand for a cell
	take := min(f.q, 4)
	inv := 1 / f32(take * take)
	for cy in 0 ..< f.h {
		for cx in 0 ..< f.w {
			sum: [4]f32
			for j in 0 ..< take {
				y := f.y0 + cy * f.q + (2 * j + 1) * f.q / (2 * take)
				for i in 0 ..< take do sum += bl_at(s, f.x0 + cx * f.q + (2 * i + 1) * f.q / (2 * take), y)
			}
			fld_a[cy * f.w + cx] = sum * inv
		}
	}
	blur :: proc(src, dst: [][4]f32, w, h, r: int) {
		// a running average along the rows, written turned on its side: doing it twice gives back the grid
		k := 1 / f32(2 * r + 1)
		for y in 0 ..< h {
			row := src[y * w:][:w]
			sum: [4]f32
			for i in -r ..= r do sum += row[clamp(i, 0, w - 1)]
			for x in 0 ..< w {
				dst[x * h + y] = sum * k
				sum += row[min(x + r + 1, w - 1)] - row[max(x - r, 0)]
			}
		}
	}
	for _ in 0 ..< 2 {
		blur(fld_a[:], fld_b[:], f.w, f.h, r)
		blur(fld_b[:], fld_a[:], f.h, f.w, r)
	}
	f.v = fld_a[:]
	if edges {
		resize(&fld_e, n)
		dist :: proc(a, b: [4]f32) -> f32 {
			d := a - b
			return math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z + d.w * d.w)
		}
		for cy in 0 ..< f.h {
			for cx in 0 ..< f.w {
				l, rr := max(cx - r, 0), min(cx + r, f.w - 1)
				u, dn := max(cy - r, 0), min(cy + r, f.h - 1)
				e := max(dist(f.v[cy * f.w + l], f.v[cy * f.w + rr]), dist(f.v[u * f.w + cx], f.v[dn * f.w + cx]))
				t := clamp((e - 0.03) / 0.09, 0, 1)
				fld_e[cy * f.w + cx] = t * t * (3 - 2 * t)
			}
		}
		f.edge = fld_e[:]
	}
	return
}

@(private = "file")
bl_field_at :: #force_inline proc(f: ^Bl_Field, x, y: int) -> (v: [4]f32, edge: f32) {
	q := f32(f.q)
	fx, fy := (f32(x - f.x0) + 0.5) / q - 0.5, (f32(y - f.y0) + 0.5) / q - 0.5
	ix, iy := clamp(int(fx), 0, f.w - 2), clamp(int(fy), 0, f.h - 2)
	tx, ty := fx - f32(ix), fy - f32(iy)
	i := iy * f.w + ix
	a := f.v[i] * (1 - tx) + f.v[i + 1] * tx
	b := f.v[i + f.w] * (1 - tx) + f.v[i + f.w + 1] * tx
	v = a * (1 - ty) + b * ty
	if f.edge != nil {
		ea := f.edge[i] * (1 - tx) + f.edge[i + 1] * tx
		eb := f.edge[i + f.w] * (1 - tx) + f.edge[i + f.w + 1] * tx
		edge = ea * (1 - ty) + eb * ty
	}
	return
}

@(private = "file")
bl_hash :: #force_inline proc(x, y: int, seed: u32) -> u32 {
	h := u32(x) * 0x9E3779B1 ~ u32(y) * 0x85EBCA77 ~ seed * 0xC2B2AE3D
	h = (h ~ (h >> 15)) * 0x2C1B3C6D
	h = (h ~ (h >> 12)) * 0x297A2D39
	return h ~ (h >> 15)
}

dab_blender :: proc(s: ^Stroke, dab: Dab) {
	d := doc
	b := &s.b
	r := dab.r
	alpha := dab.a
	if b.pressure != .Off {
		if b.p_size do r *= dab.press
		if b.p_opacity do alpha *= dab.press
	}
	s.bl.seed += 1
	e := tip_setup(s, dab, r)
	ext := tip_reach(&e)
	box := Box{int(math.floor(dab.x - ext)), int(math.floor(dab.y - ext)), int(math.ceil(dab.x + ext)) + 1, int(math.ceil(dab.y + ext)) + 1}
	if s.wc_wrap {
		// no more than the canvas once over
		if box.x1 - box.x0 > d.w do box.x0 = int(dab.x) - d.w / 2
		if box.y1 - box.y0 > d.h do box.y0 = int(dab.y) - d.h / 2
		box.x1, box.y1 = min(box.x1, box.x0 + d.w), min(box.y1, box.y0 + d.h)
	} else {
		box = box_clip(box, d.w, d.h)
	}
	if box_empty(box) do return
	parts, np := wc_parts(s, box)

	// one pass of the brush lays about `overlap` full dabs over each pixel near its middle (a soft one counts for less)
	overlap := max(2 * e.r / stroke_spacing(s) * (0.35 + 0.45 * e.hard), 1)
	str := f32(b.strength) / 100
	per_pass :: proc(k, overlap: f32) -> f32 {return 1 - math.pow(1 - min(k, 0.985), 1 / overlap)}
	k := per_pass(1 - (1 - str) * (1 - str), overlap) // half strength leaves a quarter of an edge after one pass
	reach := max(f32(b.reach) / 100 * e.r, 1.5)

	type := b.blend_type
	field: Bl_Field
	melt: f32 // Smear: how much of the average goes into what is dragged
	if type == .Smear {
		// what is dragged fades over a trail from a tenth of the brush's width to three times it
		trail := 2 * e.r * (0.1 + 2.9 * str * str)
		k = dab.step <= 0 ? 0 : math.exp(-dab.step / trail)
		if str <= 0 || k <= 0 do return
		melt = b.reach > 0 ? per_pass(0.25 + 0.6 * f32(b.reach) / 100, overlap) : 0
	}
	if type != .Dry && (type != .Smear || melt > 0) do field = bl_field(s, box, reach, type == .Edges)

	// Smear: what is dragged comes from one step behind, averaged along the step (from half of one to one and a half).
	// A single sample there would copy a hard edge once per dab, like the teeth of a comb.
	SMEAR_TAPS :: 8
	back := -dab.dir * dab.step
	taps := clamp(int(math.ceil(dab.step)), 1, SMEAR_TAPS)
	tap: [SMEAR_TAPS]int // each sample's place in `scratch`, from the pixel's own
	sbox: Box // what `scratch` covers
	sw: int
	if type == .Smear {
		// read from a copy: the pixels behind the brush are being changed as it goes
		far := back * 1.5
		sbox = {
			box.x0 + min(int(math.floor(far.x)), 0) - 1, box.y0 + min(int(math.floor(far.y)), 0) - 1,
			box.x1 + max(int(math.ceil(far.x)), 0) + 2, box.y1 + max(int(math.ceil(far.y)), 0) + 2,
		}
		sw = sbox.x1 - sbox.x0
		resize(&scratch, sw * (sbox.y1 - sbox.y0))
		for y in sbox.y0 ..< sbox.y1 {
			for x in sbox.x0 ..< sbox.x1 do scratch[(y - sbox.y0) * sw + x - sbox.x0] = bl_at(s, x, y)
		}
		for i in 0 ..< taps {
			o := back * (0.5 + (f32(i) + 0.5) / f32(taps))
			tap[i] = int(math.round(o.y)) * sw + int(math.round(o.x))
		}
	}
	fbx, fby := back.x - math.floor(back.x), back.y - math.floor(back.y)
	// Dry: pastel breaks up in crumbs, larger ones with a larger brush
	crumb := clamp(int(e.r / 40) + 1, 1, 3)
	crumb_at := [2]int{int(bl_hash(1, 2, s.bl.seed) % 3), int(bl_hash(3, 4, s.bl.seed) % 3)}

	opacity := f32(b.opacity) / 100
	cx, cy := e.cx, e.cy
	for part in parts[:np] {
		c := part.box
		// the tip, moved onto this part of the canvas
		e.cx, e.cy = cx - f32(part.off.x), cy - f32(part.off.y)
		s.box = box_union(s.box, c)
		for ty in c.y0 / TILE ..= (c.y1 - 1) / TILE {
			for tx in c.x0 / TILE ..= (c.x1 - 1) / TILE {
				x0, x1 := max(c.x0, tx * TILE), min(c.x1, (tx + 1) * TILE)
				y0, y1 := max(c.y0, ty * TILE), min(c.y1, (ty + 1) * TILE)
				work := bl_tile(s, tx, ty)
				out: ^Tile
				ot := s.orig.t[ty * s.target.tw + tx]
				for y in y0 ..< y1 {
					for x in x0 ..< x1 {
						sel := sel_at(d, y * d.w + x)
						if sel == 0 do continue
						a := tip_alpha(&e, s, x, y) * alpha
						if a <= 0.002 do continue
						li := (y % TILE) * TILE + x % TILE
						cur := work[li]
						ux, uy := x + part.off.x, y + part.off.y // where it is in `box`
						next: [4]f32
						switch type {
						case .Merge:
							v, _ := bl_field_at(&field, ux, uy)
							next = cur + (v - cur) * (a * k)
						case .Edges:
							v, edge := bl_field_at(&field, ux, uy)
							next = cur + (v - cur) * (a * k * edge)
						case .Tint:
							v, _ := bl_field_at(&field, ux, uy)
							next = cur
							if v.w > 0.002 {
								t := a * k
								next.y += (v.y / v.w * cur.w - cur.y) * t
								next.z += (v.z / v.w * cur.w - cur.z) * t
							}
						case .Smear:
							i := (uy - sbox.y0) * sw + ux - sbox.x0
							v: [4]f32
							if taps == 1 {
								// less than a pixel: in between the pixels
								i += int(math.floor(back.y)) * sw + int(math.floor(back.x))
								top := scratch[i] * (1 - fbx) + scratch[i + 1] * fbx
								bot := scratch[i + sw] * (1 - fbx) + scratch[i + sw + 1] * fbx
								v = top * (1 - fby) + bot * fby
							} else {
								for o in tap[:taps] do v += scratch[i + o]
								v /= f32(taps)
							}
							if melt > 0 {
								avg, _ := bl_field_at(&field, ux, uy)
								v += (avg - v) * melt
							}
							next = cur + (v - cur) * (a * k)
						case .Dry:
							// the paper's high points give way first, so the grains follow the paper
							h := bl_hash((x + crumb_at.x) / crumb, (y + crumb_at.y) / crumb, s.bl.seed)
							if f32(h & 0xffff) / 65536 * (0.6 + 0.8 * (1 - grain_at(x, y))) >= a * k {
								next = cur
							} else {
								ang := f32((h >> 16) & 0xff) / 256 * math.TAU
								far := math.sqrt(f32(h >> 24) / 256) * reach
								next = bl_at(s, ux + int(math.round(math.cos(ang) * far)), uy + int(math.round(math.sin(ang) * far)))
							}
						}
						if next == cur && s.clone_src == nil do continue
						work[li] = next
						o := ot != nil ? ot.pix[li] : s.empty
						if out == nil do out = tiles_write(s.target, tx, ty, s.empty)
						rgb, ra := bl_to_rgb(next, s.bl.mixing)
						cap := opacity * f32(sel) / 255
						if s.clone_src != nil {
							// sampling all layers: what the brush has gone over covers the layer with the merged picture
							m := &stroke_mask[y * d.w + x]
							m^ = max(m^, a)
							c := Color{u8(rgb.r + 0.5), u8(rgb.g + 0.5), u8(rgb.b + 0.5), 255}
							cov := m^ * ra * cap
							out.pix[li] = s.lock_alpha ? lock_mix(o, c, cov) : over_px(o, c, cov)
							continue
						}
						if s.lock_alpha {
							if o.a > 0 && ra > 0 {
								out.pix[li] = lock_mix(o, Color{u8(rgb.r + 0.5), u8(rgb.g + 0.5), u8(rgb.b + 0.5), 255}, cap)
							}
							continue
						}
						if cap < 1 {
							// part of the way from the layer as it was, colors weighted by their alpha
							oa := f32(o.a) / 255
							na := oa + (ra - oa) * cap
							if na > 0.002 {
								w0, w1 := oa * (1 - cap) / na, ra * cap / na
								rgb = {f32(o.r) * w0 + rgb.r * w1, f32(o.g) * w0 + rgb.g * w1, f32(o.b) * w0 + rgb.b * w1}
							}
							ra = na
						}
						out.pix[li] = ra < 0.002 ? Color{} : Color{u8(clamp(rgb.r, 0, 255) + 0.5), u8(clamp(rgb.g, 0, 255) + 0.5), u8(clamp(rgb.b, 0, 255) + 0.5), u8(ra * 255 + 0.5)}
					}
				}
			}
		}
		doc_dirty(d, c)
	}
}
