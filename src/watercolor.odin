package pangolin

import "core:math"

// ---------------------------------------------------------------------------
// Watercolor
// ---------------------------------------------------------------------------
//
// A stroke lays down water that carries pigment. Its dabs build up `stroke_mask`, as the Brush's do: where the water
// went and how much pigment it holds. Once a frame the area the new dabs can reach is worked out again from the
// pixels as they were before the stroke:
//   - the paint spreads along a noisy front: a little on bare paper, a long way into the paint already on the layer
//     when the brush's Dry Paint is low, so it bleeds and feathers there (wet-in-wet);
//   - elsewhere the water stops at a crisp edge and pigment gathers along it as it dries (edge darkening);
//   - pigment settles into the paper's hollows (granulation);
//   - the paint is transparent: it glazes over what is there (multiply), unless a blend mode is picked.
// Nothing is kept between strokes: how wet the paint underneath is comes from the brush's Dry Paint setting alone
// (0: all of it wet, 100: all of it dry), so it can be changed at any time.
WC_MAX_REACH :: 100 // the farthest paint spreads, in canvas pixels
WC_CHUNK :: 768
// Paint carried further than this many spread lengths is too faint to matter (about 1%, allowing for the noise).
WC_REACH_PER_L :: 5.75 // the area is worked out in squares of this size, so big strokes don't need huge buffers

// How far paint spreads in one pixel step on dry and on fully wet paper (the length over which it fades to a third).
wc_spread :: proc(b: ^Brush) -> (dry, wet: f32) {
	water := f32(b.wet) / 100
	size := f32(b.size)
	dry = 0.35 + water * (0.6 + size * 0.03)
	wet = 1.5 + water * (2 + size * 0.45)
	return dry, min(wet, f32(WC_MAX_REACH - 1) / WC_REACH_PER_L)
}

// The edge-darkening band's half width.
@(private = "file")
wc_edge_r :: proc(b: ^Brush) -> int {
	return clamp(int(math.round(f32(b.size) * 0.05)), 1, 10)
}

// How far pigment evens out within the water.
@(private = "file")
wc_pool_r :: proc(b: ^Brush) -> int {
	return clamp(int(math.round(f32(b.size) * 0.25)), 3, 30)
}

// How far the new water moves the paint underneath when it counts as wet (2/3 of the blur's radius).
@(private = "file")
wc_mix_r :: proc(b: ^Brush) -> int {
	return clamp(int(math.round(f32(b.size) * (0.04 + 0.12 * f32(b.wet) / 100))), 2, 20)
}

// Fine noise for granulation: specks a few pixels across, tileable like grain_tex.
@(private = "file")
wc_gran_tex: []f32

@(private = "file")
wc_gran_at :: #force_inline proc(x, y: int) -> f32 {
	if wc_gran_tex == nil {
		wc_gran_tex = make([]f32, GRAIN * GRAIN)
		s: u64 = 0xC0FFEE1234
		for cells in ([?]int{64, 128, 256}) {
			g := make([]f32, cells * cells, context.temp_allocator)
			for &v in g do v = rand_f(&s)
			step := GRAIN / cells
			for yy in 0 ..< GRAIN {
				for xx in 0 ..< GRAIN {
					gx, gy := xx / step, yy / step
					fx := f32(xx % step) / f32(step)
					fy := f32(yy % step) / f32(step)
					fx = fx * fx * (3 - 2 * fx)
					fy = fy * fy * (3 - 2 * fy)
					a := g[gy * cells + gx]
					b := g[gy * cells + (gx + 1) % cells]
					c := g[((gy + 1) % cells) * cells + gx]
					d := g[((gy + 1) % cells) * cells + (gx + 1) % cells]
					wc_gran_tex[yy * GRAIN + xx] += ((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy) / 3
				}
			}
		}
		for &v in wc_gran_tex do v = clamp((v - 0.5) * 2.6 + 0.5, 0, 1)
	}
	return wc_gran_tex[(y & (GRAIN - 1)) * GRAIN + (x & (GRAIN - 1))]
}

// How much paint a pixel of the layer holds, 0..1: none where it is clear or bare paper (white or nearly), all of it
// where the color is strong.
wc_paint_at :: #force_inline proc(c: Color) -> f32 {
	if c.a == 0 do return 0
	m := f32(min(c.r, c.g, c.b)) / 255
	return clamp((1 - m - 0.12) * 2.5, 0, 1) * f32(c.a) / 255
}

// Stroke start.
wc_begin :: proc(s: ^Stroke) {
	s.wc_dirty = {}
	s.wc_wrap = seamless_mode
	s.wc_noise_x = int(rand_u32(&s.rng) & (GRAIN - 1))
	s.wc_noise_y = int(rand_u32(&s.rng) & (GRAIN - 1))
}

// One dab adds water and pigment to the stroke's coverage, as the Brush's coverage builds up.
dab_watercolor :: proc(s: ^Stroke, e: ^Tip_Eval, box: Box, flow: f32) {
	d := doc
	textured := tip_textured(e)
	for y in box.y0 ..< box.y1 {
		row := stroke_mask[y * d.w:]
		for x in box.x0 ..< box.x1 {
			a := tip_alpha(e, s, x, y) * flow
			if a <= 0.0005 do continue
			m := row[x]
			row[x] = textured ? max(m, a) : m + (1 - m) * a
		}
	}
	// (in tiled mode the dab is stamped on each copy: wc_dirty_dab records it once, where it was painted)
	if !s.wc_wrap do s.wc_dirty = box_union(s.wc_dirty, box)
}

// Tiled mode: the area of a dab before it is wrapped onto the canvas, so a stroke across an edge stays one
// compact area instead of touching both sides.
wc_dirty_dab :: proc(s: ^Stroke, dab: Dab) {
	r := max(dab.r, 0.7) * (s.tip_img != nil ? math.SQRT_TWO : 1) * 100 / f32(clamp(s.b.roundness, 5, 100)) + 2
	s.wc_dirty = box_union(s.wc_dirty, Box{int(math.floor(dab.x - r)), int(math.floor(dab.y - r)), int(math.ceil(dab.x + r)) + 1, int(math.ceil(dab.y + r)) + 1})
}

wrapi :: #force_inline proc(v, n: int) -> int {
	r := v % n
	return r < 0 ? r + n : r
}

// The parts of `b` on the canvas, and for each how far it is from where it lies in `b` (b's pixel = canvas pixel +
// off). Tiled mode wraps `b` around the edges (up to 4 parts); otherwise it is just clipped.
Wc_Part :: struct {
	box: Box,
	off: [2]int,
}

wc_parts :: proc(s: ^Stroke, b: Box) -> (parts: [4]Wc_Part, n: int) {
	d := doc
	if !s.wc_wrap {
		c := box_clip(b, d.w, d.h)
		if box_empty(c) do return
		parts[0] = {c, {0, 0}}
		return parts, 1
	}
	if box_empty(b) do return
	// a run [a0, a1) along one axis of length n, as at most two runs on [0, n) with their offsets
	runs :: proc(a0, a1, n: int) -> (r: [2][3]int, k: int) {
		// longer than the canvas: all of it (only used to look for paint, so the offset doesn't matter)
		if a1 - a0 > n do return {{0, n, 0}, {}}, 1
		s := wrapi(a0, n)
		off := a0 - s
		e := s + (a1 - a0)
		if e <= n do return {{s, e, off}, {}}, 1
		return {{s, n, off}, {0, e - n, off + n}}, 2
	}
	xr, xk := runs(b.x0, b.x1, d.w)
	yr, yk := runs(b.y0, b.y1, d.h)
	for j in 0 ..< yk {
		for i in 0 ..< xk {
			parts[n] = {Box{xr[i][0], yr[j][0], xr[i][1], yr[j][1]}, {xr[i][2], yr[j][2]}}
			n += 1
		}
	}
	return
}

// Works out the paint in the area the dabs since the last call can reach.
wc_flush :: proc(s: ^Stroke) {
	d := doc
	b := &s.b
	if box_empty(s.wc_dirty) do return
	ldry, lwet := wc_spread(b)
	reach_of :: proc(l: f32) -> int {return int(math.ceil(l * WC_REACH_PER_L)) + 1}
	extra := max(wc_edge_r(b), wc_pool_r(b), 2 * wc_mix_r(b)) + 2
	// the long reach only matters when the paint underneath counts as wet and there is some near the new dabs
	wet_on := false
	if b.dry_paint < 100 {
		r := 2 * (reach_of(lwet) + extra)
		near := Box{s.wc_dirty.x0 - r, s.wc_dirty.y0 - r, s.wc_dirty.x1 + r, s.wc_dirty.y1 + r}
		parts, np := wc_parts(s, near)
		g := &s.orig
		find: for p in parts[:np] {
			c := p.box
			for ty in c.y0 / TILE ..= (c.y1 - 1) / TILE {
				for tx in c.x0 / TILE ..= (c.x1 - 1) / TILE {
					if g.t[ty * g.tw + tx] != nil || s.empty.a > 0 {
						wet_on = true
						break find
					}
				}
			}
		}
	}
	m := reach_of(wet_on ? lwet : ldry) + extra
	out := Box{s.wc_dirty.x0 - m, s.wc_dirty.y0 - m, s.wc_dirty.x1 + m, s.wc_dirty.y1 + m}
	if s.wc_wrap {
		// past the edges it wraps around: no more than the canvas once over
		out.x1, out.y1 = min(out.x1, out.x0 + d.w), min(out.y1, out.y0 + d.h)
	} else {
		out = box_clip(out, d.w, d.h)
	}
	for cy := out.y0; cy < out.y1; cy += WC_CHUNK {
		for cx := out.x0; cx < out.x1; cx += WC_CHUNK {
			wc_develop(s, Box{cx, cy, min(cx + WC_CHUNK, out.x1), min(cy + WC_CHUNK, out.y1)}, m, ldry, lwet, wet_on)
		}
	}
	parts, np := wc_parts(s, out)
	for p in parts[:np] {
		s.box = box_union(s.box, p.box)
		doc_dirty(d, p.box)
	}
	s.wc_dirty = {}
}

// One sweep of the spread down the rows (or, `back`, up them): every pixel takes the most paint its neighbours in the
// row before and the pixel before it in its own row can pass it, `k` across a side and `kd` across a corner.
@(private = "file")
wc_sweep :: proc(S, K, KD: []f32, w, h: int, back: bool) #no_bounds_check {
	for yy in 0 ..< h {
		y := back ? h - 1 - yy : yy
		row := S[y * w:][:w]
		k := K[y * w:][:w]
		kd := KD[y * w:][:w]
		if yy > 0 {
			prev := S[(back ? y + 1 : y - 1) * w:][:w]
			// from the row before: straight down and the two corners (no dependency along the row)
			row[0] = max(row[0], prev[0] * k[0], w > 1 ? prev[1] * kd[0] : 0)
			for x in 1 ..< w - 1 {
				row[x] = max(row[x], prev[x] * k[x], max(prev[x - 1], prev[x + 1]) * kd[x])
			}
			if w > 1 do row[w - 1] = max(row[w - 1], prev[w - 1] * k[w - 1], prev[w - 2] * kd[w - 1])
		}
		// then along the row
		if back {
			for x := w - 2; x >= 0; x -= 1 do row[x] = max(row[x], row[x + 1] * k[x])
		} else {
			for x in 1 ..< w do row[x] = max(row[x], row[x - 1] * k[x])
		}
	}
}

// Scratch for wc_develop, kept between calls.
@(private = "file")
wc_scratch: [dynamic]f32

// Separable box blur of `src` (w x h) into `dst`, radius r, edges clamped.
@(private = "file")
wc_box_blur :: proc(src, dst, tmp: []f32, w, h, r: int) #no_bounds_check {
	inv := 1 / f32(2 * r + 1)
	for y in 0 ..< h {
		row := src[y * w:][:w]
		out := tmp[y * w:][:w]
		acc: f32 = 0
		for k in -r ..= r do acc += row[clamp(k, 0, w - 1)]
		for x in 0 ..< w {
			out[x] = acc * inv
			acc += row[min(x + r + 1, w - 1)] - row[max(x - r, 0)]
		}
	}
	// down the columns, a row at a time (kinder to the cache): `acc` holds each column's running sum
	acc := make([]f32, w, context.temp_allocator)
	for k in -r ..= r {
		row := tmp[clamp(k, 0, h - 1) * w:][:w]
		for x in 0 ..< w do acc[x] += row[x]
	}
	for y in 0 ..< h {
		out := dst[y * w:][:w]
		add := tmp[min(y + r + 1, h - 1) * w:][:w]
		sub := tmp[max(y - r, 0) * w:][:w]
		for x in 0 ..< w {
			out[x] = acc[x] * inv
			acc[x] += add[x] - sub[x]
		}
	}
}

// Paints the pixels of `out` from the pre-stroke pixels and the stroke's coverage within `m` of it.
@(private = "file")
wc_develop :: proc(s: ^Stroke, out: Box, m: int, ldry, lwet: f32, wet_on: bool) {
	d := doc
	b := &s.b
	// the area read: in tiled mode it reaches across the canvas edges and wraps around
	q := Box{out.x0 - m, out.y0 - m, out.x1 + m, out.y1 + m}
	if !s.wc_wrap do q = box_clip(q, d.w, d.h)
	qw, qh := q.x1 - q.x0, q.y1 - q.y0
	n := qw * qh
	if n <= 0 do return
	// each column and row of it on the canvas
	cxs := make([]int, qw, context.temp_allocator)
	cys := make([]int, qh, context.temp_allocator)
	for x in 0 ..< qw do cxs[x] = s.wc_wrap ? wrapi(q.x0 + x, d.w) : q.x0 + x
	for y in 0 ..< qh do cys[y] = s.wc_wrap ? wrapi(q.y0 + y, d.h) : q.y0 + y
	if len(wc_scratch) < n * 16 do resize(&wc_scratch, n * 16)
	S := wc_scratch[0 * n:][:n] // pigment, once spread
	K := wc_scratch[1 * n:][:n] // how much survives a straight step (then: the blurred water front)
	KD := wc_scratch[2 * n:][:n] // ... a diagonal step (then: the blurred water)
	FH := wc_scratch[3 * n:][:n] // the water front on dry paper
	W := wc_scratch[4 * n:][:n] // how wet the paint underneath is
	TMP := wc_scratch[5 * n:][:n]
	F := wc_scratch[6 * n:][:n] // where the water is
	SF := wc_scratch[7 * n:][:n] // pigment in the water (then: blurred)
	// the paint underneath, premultiplied, and once the new water has loosened it (blurred)
	PU := [4][]f32{wc_scratch[8 * n:][:n], wc_scratch[9 * n:][:n], wc_scratch[10 * n:][:n], wc_scratch[11 * n:][:n]}
	// how much paint survives a step, by wetness and noise (a table: exp per pixel is slow)
	WQ :: 32
	NQ :: 64
	ktab, kdtab: [WQ + 1][NQ + 1]f32
	for wi in 0 ..= WQ {
		for ni in 0 ..= NQ {
			w := f32(wi) / WQ
			l := (ldry + (lwet - ldry) * w) * (0.4 + 1.2 * f32(ni) / NQ)
			k := math.exp(-1 / l)
			ktab[wi][ni] = k
			kdtab[wi][ni] = k * math.sqrt(k) // close enough to k^1.414
		}
	}
	spread_any := ktab[wet_on ? WQ : 0][NQ] > 0.02
	// Dry Paint: how wet the paint already on the layer counts as, for this stroke
	wet_paint := 1 - f32(b.dry_paint) / 100
	// wet paint underneath runs into the new water: its edges soften and its color mixes in
	remix := wet_on && wet_paint > 0
	for y in 0 ..< qh {
		gy := cys[y]
		for x in 0 ..< qw {
			gx := cxs[x]
			gi := gy * d.w + gx
			i := y * qw + x
			S[i] = stroke_mask[gi]
			w: f32 = 0
			if wet_on {
				c := tiles_get(&s.orig, gx, gy, s.empty)
				w = wc_paint_at(c) * wet_paint
				if remix {
					ca := f32(c.a) / 255
					PU[0][i], PU[1][i], PU[2][i], PU[3][i] = f32(c.r) / 255 * ca, f32(c.g) / 255 * ca, f32(c.b) / 255 * ca, ca
				}
			}
			W[i] = w
			wi := int(w * WQ + 0.5)
			ni := int(grain_at(gx + s.wc_noise_x, gy + s.wc_noise_y) * NQ + 0.5)
			K[i] = ktab[wi][ni]
			KD[i] = kdtab[wi][ni]
		}
	}
	// spread: each pixel takes the most paint any neighbour can pass it, two sweeps each way
	if spread_any {
		for _ in 0 ..< 2 {
			wc_sweep(S, K, KD, qw, qh, false)
			wc_sweep(S, K, KD, qw, qh, true)
		}
	}
	// the water: on dry paper it stops at a crisp line; on wet paper it fades out
	for i in 0 ..< n {
		v := S[i]
		// the paper's texture makes the line a little ragged
		lo := 0.018 + 0.03 * grain_at(cxs[i % qw], cys[i / qw])
		t := clamp((v - lo) / 0.03, 0, 1)
		fh := t * t * (3 - 2 * t)
		FH[i] = fh
		f := fh + (min(v * 3, 1) - fh) * W[i]
		F[i] = f
		SF[i] = v * f
	}
	// pigment evens out within the water (an average over the water only, so it doesn't fade towards the edge)
	BF := K
	BW := KD
	wc_box_blur(SF, SF, TMP, qw, qh, wc_pool_r(b))
	wc_box_blur(F, BW, TMP, qw, qh, wc_pool_r(b))
	wc_box_blur(FH, BF, TMP, qw, qh, wc_edge_r(b))
	BLUR: [4][]f32
	if remix {
		// the loosened paint: a box blur, kept apart from the paint as it was
		mr := wc_mix_r(b) * 3 / 2
		for ch in 0 ..< 4 {
			BLUR[ch] = wc_scratch[(12 + ch) * n:][:n]
			wc_box_blur(PU[ch], BLUR[ch], TMP, qw, qh, mr)
		}
	}

	edge := f32(b.edge) / 100
	gran := f32(b.granulation) / 100
	opacity := f32(b.opacity) / 100
	blend := s.blend == .Normal ? Blend.Multiply : s.blend
	g := s.target
	parts, np := wc_parts(s, out)
	for part in parts[:np] {
	pb := part.box
	ox, oy := part.off[0] - q.x0, part.off[1] - q.y0 // canvas pixel -> position in q
	for ty in pb.y0 / TILE ..= (pb.y1 - 1) / TILE {
		for tx in pb.x0 / TILE ..= (pb.x1 - 1) / TILE {
			x0, x1 := max(pb.x0, tx * TILE), min(pb.x1, (tx + 1) * TILE)
			y0, y1 := max(pb.y0, ty * TILE), min(pb.y1, (ty + 1) * TILE)
			ot := s.orig.t[ty * g.tw + tx]
			t := g.t[ty * g.tw + tx]
			for y in y0 ..< y1 {
				for x in x0 ..< x1 {
					i := (y + oy) * qw + (x + ox)
					li := (y % TILE) * TILE + x % TILE
					f := F[i]
					a: f32 = 0
					if f > 0.002 {
						w := W[i]
						pool := SF[i] / max(BW[i], 0.05)
						pig := S[i] * 0.15 + min(pool, 1) * 0.85
						dv := f * pig
						// pigment gathers just inside the line where the water dried, leaving the middle lighter
						rim := max(FH[i] - BF[i], 0) * (1 - w)
						dv = dv * (1 - 0.25 * edge) + edge * rim * 4 * pig
						if gran > 0 {
							// it settles in the hollows of the paper
							dv *= max(1 + gran * (0.5 - wc_gran_at(x, y)) * 1.8, 0)
						}
						// thin paint is see-through; heaped pigment nears full strength
						a = (1 - math.exp(-1.6 * dv)) * opacity * f32(sel_at(d, y * d.w + x)) / 255
					}
					o := ot != nil ? ot.pix[li] : s.empty
					if remix && f > 0.002 {
						// where the new water is, the wet paint underneath loosens and runs
						k := min(f, 1) * wet_paint * 0.9 * f32(sel_at(d, y * d.w + x)) / 255
						if k > 0.002 {
							pm: [4]f32
							for ch in 0 ..< 4 do pm[ch] = PU[ch][i] + (BLUR[ch][i] - PU[ch][i]) * k
							pa := clamp(pm[3], 0, 1)
							moved := Color{}
							if pa >= 0.002 {
								moved = Color{u8(clamp(pm[0] / pa, 0, 1) * 255 + 0.5), u8(clamp(pm[1] / pa, 0, 1) * 255 + 0.5), u8(clamp(pm[2] / pa, 0, 1) * 255 + 0.5), u8(pa * 255 + 0.5)}
							}
							if s.lock_alpha do moved.a = o.a
							if moved != o {
								if a <= 0.0005 {
									if t == nil || t.refs > 1 do t = tiles_write(g, tx, ty, s.empty)
									t.pix[li] = moved
									continue
								}
								o = moved
							}
						}
					}
					if a <= 0.0005 {
						// nothing here (any more): put the old pixel back if this stroke had changed it
						if t != nil && t.pix[li] != o {
							tiles_write(g, tx, ty, s.empty).pix[li] = o
							t = g.t[ty * g.tw + tx]
						}
						continue
					}
					res: Color
					if s.lock_alpha {
						res = blend_px(o, s.color, a, blend)
						res.a = o.a
					} else {
						res = blend_px(o, s.color, a, blend)
					}
					if t == nil || t.refs > 1 {
						t = tiles_write(g, tx, ty, s.empty)
					}
					t.pix[li] = res
				}
			}
		}
	}
	}
}
