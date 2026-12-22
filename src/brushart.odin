package pangolin

import "core:math"

// ---------------------------------------------------------------------------
// The built-in brush pictures, drawn by the program, and the presets that use them
// ---------------------------------------------------------------------------

@(private = "file")
hash2 :: proc(x, y: int, seed: u32) -> f32 {
	h := u32(x) * 0x9E3779B1 ~ u32(y) * 0x85EBCA77 ~ seed * 0xC2B2AE3D
	h = (h ~ (h >> 15)) * 0x2C1B3C6D
	h = (h ~ (h >> 12)) * 0x297A2D39
	h ~= h >> 15
	return f32(h) / 4294967296.0
}

// Smooth noise 0..1 at u, v (0..1 across the picture) with nx by ny cells; it repeats at the edges.
@(private = "file")
noise :: proc(u, v: f32, nx, ny: int, seed: u32) -> f32 {
	x, y := u * f32(nx), v * f32(ny)
	xf, yf := math.floor(x), math.floor(y)
	fx, fy := x - xf, y - yf
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	x0, y0 := int(xf) %% nx, int(yf) %% ny
	x1, y1 := (x0 + 1) % nx, (y0 + 1) % ny
	return (hash2(x0, y0, seed) * (1 - fx) + hash2(x1, y0, seed) * fx) * (1 - fy) + (hash2(x0, y1, seed) * (1 - fx) + hash2(x1, y1, seed) * fx) * fy
}

@(private = "file")
fbm :: proc(u, v: f32, cells, octaves: int, seed: u32) -> f32 {
	sum, amp, total: f32 = 0, 1, 0
	n := cells
	for o in 0 ..< octaves {
		sum += noise(u, v, n, n, seed + u32(o)) * amp
		total += amp
		amp *= 0.55
		n *= 2
	}
	return sum / total
}

@(private = "file")
smooth :: proc(lo, hi, x: f32) -> f32 {
	t := clamp((x - lo) / (hi - lo), 0, 1)
	return t * t * (3 - 2 * t)
}

@(private = "file")
put :: proc(out: []u8, i: int, v: f32) {
	out[i] = u8(clamp(v, 0, 1) * 255 + 0.5)
}

// Runs `f` for every pixel, with u, v from 0 to 1 across the picture.
@(private = "file")
draw_art :: proc(w, h: int, out: []u8, f: proc(u, v: f32) -> f32) {
	for y in 0 ..< h {
		for x in 0 ..< w {
			put(out, y * w + x, f((f32(x) + 0.5) / f32(w), (f32(y) + 0.5) / f32(h)))
		}
	}
}

// Textures: light is what catches the paint. All repeat.

@(private = "file")
art_paper :: proc(w, h: int, out: []u8) {
	for y in 0 ..< h do for x in 0 ..< w do put(out, y * w + x, grain_at(x, y))
}

@(private = "file")
art_canvas :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		T :: 32 // threads across
		x, y := u * T, v * T
		over := (int(x) + int(y)) % 2 == 0 // which thread lies on top here
		along, across := x - math.floor(x), y - math.floor(y)
		if !over do along, across = across, along
		round := math.sin(across * math.PI)
		dip := 0.72 + 0.28 * math.sin(along * math.PI)
		// some crossings stand higher than others, and the cloth isn't quite flat
		high := 0.55 + 0.45 * hash2(int(x), int(y), 12)
		return round * dip * high * (0.55 + 0.9 * fbm(u, v, 5, 5, 11))
	})
}

@(private = "file")
art_rough :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		return smooth(0.3, 0.72, fbm(u, v, 56, 3, 21)) * 0.85 + noise(u, v, 128, 128, 29) * 0.15
	})
}

@(private = "file")
art_plaster :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		// ridges where the noise crosses its middle: trowel marks and cracks
		wu := u + (noise(u, v, 6, 6, 33) - 0.5) * 0.08
		wv := v + (noise(u, v, 6, 6, 34) - 0.5) * 0.08
		r := abs(2 * fbm(wu, wv, 6, 4, 31) - 1)
		return smooth(0.02, 0.32, r) * (0.7 + 0.3 * fbm(u, v, 40, 2, 35))
	})
}

@(private = "file")
art_wood :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		bend := (noise(u, v, 3, 4, 41) - 0.5) * 0.16
		line := noise(u, v + bend, 3, 40, 42) * 0.65 + noise(u, v + bend, 6, 110, 43) * 0.35
		return smooth(0.3, 0.66, line)
	})
}

@(private = "file")
art_dots :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		N :: 16
		return clamp(0.5 + 0.25 * (math.cos(u * N * math.TAU) + math.cos(v * N * math.TAU)) + 0.12, 0, 1)
	})
}

@(private = "file")
art_hatch :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		N :: 14
		wob := (noise(u, v, 8, 8, 51) - 0.5) * 0.02
		a := 0.5 + 0.5 * math.cos((u + v + wob) * N * math.TAU)
		b := 0.5 + 0.5 * math.cos((u - v + wob) * N * math.TAU)
		return max(smooth(0.55, 0.95, a), smooth(0.7, 1, b) * 0.8) * (0.75 + 0.25 * noise(u, v, 64, 64, 52))
	})
}

// Tips: how much each part paints.

// How far u, v is from the middle, 1 at the edge of the circle that fits the picture; `rag` makes its outline ragged.
@(private = "file")
disc :: proc(u, v, rag: f32, seed: u32) -> f32 {
	x, y := u * 2 - 1, v * 2 - 1
	a := math.atan2(y, x) / math.TAU + 0.5
	return math.sqrt(x * x + y * y) + (noise(a, 0.5, 11, 2, seed) - 0.5) * rag + (noise(a, 0.5, 37, 2, seed + 1) - 0.5) * rag * 0.5
}

@(private = "file")
art_sponge :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		d := disc(u, v, 0.35, 61)
		holes := fbm(u, v, 9, 4, 62)
		return smooth(0.95, 0.8, d) * smooth(0.42 + 0.12 * clamp(d, 0, 1), 0.56, holes)
	})
}

@(private = "file")
art_bristles :: proc(w, h: int, out: []u8) {
	// the ends of the hairs, in a flat bundle across the direction of the stroke
	for &p in out do p = 0
	seed: u64 = 0xB215713
	for _ in 0 ..< 110 {
		t := rand_f(&seed) * 2 - 1
		cx := 0.5 + (rand_f(&seed) - 0.5) * 0.22 * math.sqrt(1 - t * t)
		cy := 0.5 + t * 0.47
		r := (0.006 + 0.016 * rand_f(&seed) * rand_f(&seed)) * f32(w)
		k := 0.35 + 0.65 * rand_f(&seed)
		blot(w, h, out, cx * f32(w), cy * f32(h), r, k)
	}
}

// A small round spot, no darker than what is there already.
@(private = "file")
blot :: proc(w, h: int, out: []u8, cx, cy, r, k: f32) {
	for y in max(int(cy - r) - 1, 0) ..= min(int(cy + r) + 1, h - 1) {
		for x in max(int(cx - r) - 1, 0) ..= min(int(cx + r) + 1, w - 1) {
			dx, dy := f32(x) + 0.5 - cx, f32(y) + 0.5 - cy
			a := clamp(r - math.sqrt(dx * dx + dy * dy) + 0.5, 0, 1) * k
			out[y * w + x] = max(out[y * w + x], u8(a * 255))
		}
	}
}

@(private = "file")
art_spatter :: proc(w, h: int, out: []u8) {
	for &p in out do p = 0
	seed: u64 = 0x5BA77E2
	for i in 0 ..< 120 {
		ang := rand_f(&seed) * math.TAU
		far := math.pow(rand_f(&seed), 0.7) * 0.46
		big := i < 14 ? f32(0.055) : 0.02
		r := (0.006 + big * rand_f(&seed) * rand_f(&seed)) * f32(w)
		blot(w, h, out, (0.5 + math.cos(ang) * far) * f32(w), (0.5 + math.sin(ang) * far) * f32(h), r, 1)
	}
}

@(private = "file")
art_cloud :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		x, y := u * 2 - 1, v * 2 - 1
		fall := clamp(1 - math.sqrt(x * x + y * y), 0, 1)
		return smooth(0.35, 1.15, fbm(u, v, 4, 5, 71) + fall * 0.75 - 0.18) * smooth(0, 0.35, fall)
	})
}

@(private = "file")
art_charcoal :: proc(w, h: int, out: []u8) {
	// the side of a stick: a long block with crumbling edges
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		x, y := abs(u * 2 - 1), abs(v * 2 - 1)
		e := (noise(u, v, 24, 48, 81) - 0.5) * 0.22
		body := smooth(1.0, 0.72, x + e) * smooth(1.0, 0.9, y + e * 0.5)
		return body * smooth(0.28, 0.6, fbm(u, v, 20, 4, 82)) * (0.65 + 0.35 * noise(u, v, 90, 90, 83))
	})
}

@(private = "file")
art_leaf :: proc(w, h: int, out: []u8) {
	draw_art(w, h, out, proc(u, v: f32) -> f32 {
		x, y := u, v * 2 - 1 // the stem at the left, the point at the right
		if x < 0.12 do return abs(y) < 0.035 && x > 0.02 ? 1 : 0
		t := (x - 0.12) / 0.86
		half := math.pow(math.sin(math.pow(t, 0.72) * math.PI), 1.1) * 0.62
		side := abs(y) / max(half, 0.001)
		if t >= 1 || half <= 0.001 do return 0
		body := smooth(1, 0.94, side)
		vein := smooth(0.012, 0.03, abs(y)) // the middle vein, and side veins slanting off it
		slant := t * 7 - abs(y) * 5
		rib := smooth(0.05, 0.16, abs(slant - math.floor(slant) - 0.5))
		return body * (0.25 + 0.75 * vein) * (0.62 + 0.38 * rib)
	})
}

@(private = "file")
art_grass :: proc(w, h: int, out: []u8) {
	for &p in out do p = 0
	seed: u64 = 0x62A5511
	for _ in 0 ..< 15 {
		x0 := 0.5 + (rand_f(&seed) - 0.5) * 0.62
		lean := (x0 - 0.5) * 0.9 + (rand_f(&seed) - 0.5) * 0.5
		foot := 0.98 - 0.2 * rand_f(&seed)
		tall := 0.4 + 0.36 * rand_f(&seed)
		k := 0.55 + 0.45 * rand_f(&seed)
		for s in 0 ..= 160 {
			t := f32(s) / 160
			x := x0 + lean * t * t * 0.6
			y := foot - tall * t
			blot(w, h, out, x * f32(w), y * f32(h), (1 - t) * 0.011 * f32(w) + 0.5, k)
		}
	}
}

BUILTIN_TEXTURES := [?]string{PAPER_NAME, "Canvas", "Rough Paper", "Plaster", "Wood Grain", "Dots", "Crosshatch"}
BUILTIN_TIPS := [?]string{"Sponge", "Bristles", "Spatter", "Cloud", "Charcoal", "Leaf", "Grass"}

brush_art_init :: proc() {
	N :: 256
	builtin_img_add(PAPER_NAME, .Texture, GRAIN, GRAIN, art_paper)
	builtin_img_add("Canvas", .Texture, N, N, art_canvas)
	builtin_img_add("Rough Paper", .Texture, 2 * N, 2 * N, art_rough)
	builtin_img_add("Plaster", .Texture, 2 * N, 2 * N, art_plaster)
	builtin_img_add("Wood Grain", .Texture, 2 * N, 2 * N, art_wood)
	builtin_img_add("Dots", .Texture, N, N, art_dots)
	builtin_img_add("Crosshatch", .Texture, N, N, art_hatch)
	builtin_img_add("Sponge", .Tip, N, N, art_sponge)
	builtin_img_add("Bristles", .Tip, N, N, art_bristles)
	builtin_img_add("Spatter", .Tip, N, N, art_spatter)
	builtin_img_add("Cloud", .Tip, N, N, art_cloud)
	builtin_img_add("Charcoal", .Tip, N / 2, N, art_charcoal)
	builtin_img_add("Leaf", .Tip, N, N / 2, art_leaf)
	builtin_img_add("Grass", .Tip, N, N, art_grass)
}

// The built-in brushes that use these pictures (after the others: old preferences name presets by index).
texture_presets :: proc(add: proc(name: string, tool: Tool, b: Brush)) {
	pic :: proc(t: Tool, tip: string, size, spacing: int) -> Brush {
		b := brush_default(t)
		b.tip, b.tip_id = .Image, builtin_img_id(tip)
		b.size, b.spacing, b.hardness = size, spacing, 100
		return b
	}
	tex :: proc(t: Tool, name: string, size, grain, scale: int) -> Brush {
		b := brush_default(t)
		b.size, b.grain, b.tex_id, b.tex_scale, b.tex_cut = size, grain, builtin_img_id(name), scale, true
		return b
	}
	p := pic(.Brush, "Sponge", 90, 45)
	p.angle_jitter, p.scatter, p.size_jitter, p.opacity, p.flow = 100, 15, 25, 90, 70
	add("Sponge", .Brush, p)
	p = pic(.Brush, "Bristles", 60, 2)
	p.follow, p.flow = true, 45
	add("Dry Bristles", .Brush, p)
	p = pic(.Brush, "Charcoal", 60, 6)
	p.grain, p.tex_id, p.tex_cut, p.flow, p.angle = 55, builtin_img_id("Rough Paper"), true, 80, 20
	add("Charcoal Side", .Brush, p)
	p = pic(.Brush, "Spatter", 140, 60)
	p.angle_jitter, p.size_jitter, p.scatter = 100, 50, 30
	add("Fine Spatter", .Brush, p)
	p = pic(.Brush, "Cloud", 200, 18)
	p.angle_jitter, p.scatter, p.size_jitter, p.flow, p.opacity = 100, 30, 40, 30, 90
	add("Clouds", .Brush, p)
	p = pic(.Brush, "Leaf", 46, 55)
	p.angle_jitter, p.scatter, p.size_jitter = 100, 60, 50
	add("Leaves", .Brush, p)
	p = pic(.Brush, "Grass", 80, 22)
	p.angle_jitter, p.size_jitter, p.scatter = 8, 50, 14
	add("Grass", .Brush, p)
	p = tex(.Brush, "Canvas", 60, 72, 100)
	p.hardness = 60
	add("Canvas Rub", .Brush, p)
	p = tex(.Brush, "Plaster", 90, 65, 35)
	p.hardness, p.opacity = 50, 85
	add("Plaster Scumble", .Brush, p)
	p = tex(.Brush, "Wood Grain", 80, 68, 40)
	p.hardness = 70
	add("Wood Grain", .Brush, p)
	p = tex(.Brush, "Dots", 90, 85, 100)
	p.hardness = 0
	add("Halftone", .Brush, p)
	p = tex(.Brush, "Crosshatch", 70, 60, 100)
	p.hardness = 40
	add("Crosshatch", .Brush, p)
	p = tex(.Oil, "Canvas", 50, 45, 100)
	add("Oil on Canvas", .Oil, p)
	p = pic(.Oil, "Bristles", 56, 3)
	p.follow, p.load, p.wet, p.bristles = true, 60, 35, 0
	add("Hog Bristle", .Oil, p)
	p = tex(.Watercolor, "Rough Paper", 90, 45, 100)
	add("Rough Paper Wash", .Watercolor, p)
	p = pic(.Eraser, "Sponge", 80, 40)
	p.angle_jitter, p.scatter = 100, 15
	add("Sponge Eraser", .Eraser, p)
}
