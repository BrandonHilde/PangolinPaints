package pangolin

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"

// ---------------------------------------------------------------------------
// The pictures of texture brushes
// ---------------------------------------------------------------------------
//
// A brush can have a picture as its tip (what one dab looks like) and a picture as its texture (what the paint is
// broken up by, tiled across the canvas). Brush settings name them by id: a hash of the PNG file, so the same picture
// has the same id on every computer, whatever brush file it came in. The built-in pictures are drawn by the program
// (brushart.odin) and have fixed ids.
//
// What a picture means (docs/BRUSH_FORMAT.md):
//   tip       opaque: black paints, white doesn't. With any transparency: the opaque parts paint, whatever their color.
//   color tip the opaque parts paint, in their own colors.
//   texture   light is the high points that catch the paint first, dark the hollows.
BRUSH_IMG_MAX :: 1024 // longer side; larger pictures are shrunk to it
BRUSH_IMG_FILE_MAX :: 8192 // a picture file larger than this isn't read
TEX_SCALE_MIN :: 10
TEX_SCALE_MAX :: 800

Img_Use :: enum u8 {
	Tip,
	Tip_Color,
	Texture,
}

// A picture at one size: each level is half the one before, so a small brush samples a small picture.
Img_Level :: struct {
	w, h: int,
	v:    []u8, // tip: how much it paints; texture: height
	col:  []Color, // color tips
}

Brush_Img :: struct {
	id:        int,
	use:       Img_Use,
	name:      string, // built-in pictures
	art:       proc(w, h: int, out: []u8), // built-in: draws it
	art_w, art_h: int,
	png:       []u8, // the file as it came or was made: saved again byte for byte, so the id stays the same
	w, h:      int, // set once decoded
	has_color: bool,
	levels:    [dynamic]Img_Level,
	bad:       bool, // can't be decoded
}

brush_imgs: map[int]^Brush_Img

@(private = "file")
fnv :: proc(seed: u64, data: []u8) -> u64 {
	h := seed
	for b in data {
		h ~= u64(b)
		h *= 0x100000001b3
	}
	return h
}

@(private = "file")
img_id :: proc(use: Img_Use, data: []u8) -> int {
	h := fnv(0xcbf29ce484222325 ~ u64(use), data)
	id := int(h & 0x3fff_ffff_ffff_ffff) // positive, so it goes through the settings files as a plain number
	return id == 0 ? 1 : id
}

builtin_img_id :: proc(name: string) -> int {
	return img_id(.Tip, transmute([]u8)fmt.tprintf("pangolin:%s", name))
}

// Adds a picture drawn by the program.
builtin_img_add :: proc(name: string, use: Img_Use, w, h: int, art: proc(w, h: int, out: []u8)) {
	id := builtin_img_id(name)
	if id in brush_imgs do return
	m := new(Brush_Img)
	m^ = Brush_Img{id = id, use = use, name = name, art = art, art_w = w, art_h = h}
	brush_imgs[id] = m
}

// Is `data` a PNG of a sensible size? (Its header is read before anything is decoded.)
png_size_ok :: proc(data: []u8) -> bool {
	if len(data) < 33 || string(data[1:4]) != "PNG" || string(data[12:16]) != "IHDR" do return false
	be :: proc(b: []u8) -> int {return int(b[0]) << 24 | int(b[1]) << 16 | int(b[2]) << 8 | int(b[3])}
	w, h := be(data[16:20]), be(data[20:24])
	return w > 0 && h > 0 && w <= BRUSH_IMG_FILE_MAX && h <= BRUSH_IMG_FILE_MAX
}

// Adds a picture from a PNG file's bytes (copied) and returns its id. It is decoded when it is first painted with.
brush_img_add :: proc(use: Img_Use, png: []u8) -> (id: int, ok: bool) {
	if !png_size_ok(png) do return 0, false
	id = img_id(use, png)
	if id in brush_imgs do return id, true
	m := new(Brush_Img)
	m^ = Brush_Img{id = id, use = use, png = slice.clone(png)}
	brush_imgs[id] = m
	return id, true
}

// The picture `id`, ready to paint with; nil if there is none.
brush_img_get :: proc(id: int) -> ^Brush_Img {
	m, ok := brush_imgs[id]
	if !ok || m.bad do return nil
	if len(m.levels) > 0 do return m
	if m.art != nil {
		v := make([]u8, m.art_w * m.art_h)
		m.art(m.art_w, m.art_h, v)
		m.w, m.h = m.art_w, m.art_h
		append(&m.levels, Img_Level{w = m.w, h = m.h, v = v})
	} else {
		pix, w, h, dok := stb_decode(m.png)
		if !dok {
			m.bad = true
			return nil
		}
		if max(w, h) > BRUSH_IMG_MAX {
			small, sw, sh := thumb_shrink(pix, w, h, BRUSH_IMG_MAX)
			delete(pix)
			pix, w, h = small, sw, sh
		}
		m.w, m.h = w, h
		l := Img_Level{w = w, h = h, v = img_values(pix, m.use)}
		if m.use == .Tip_Color {
			l.col = pix
			m.has_color = true
		} else {
			delete(pix)
		}
		append(&m.levels, l)
	}
	img_levels_make(m)
	return m
}

// The PNG file of a picture (temp memory for a built-in one, which is encoded now).
brush_img_png :: proc(m: ^Brush_Img) -> []u8 {
	if m.png != nil do return m.png
	if brush_img_get(m.id) == nil do return nil
	l := &m.levels[0]
	pix := make([]Color, l.w * l.h, context.temp_allocator)
	for v, i in l.v do pix[i] = m.use == .Texture ? Color{v, v, v, 255} : Color{0, 0, 0, v}
	return encode_png(pix, l.w, l.h)
}

// What each pixel means for `use` (see the top of the file).
img_values :: proc(pix: []Color, use: Img_Use, allocator := context.allocator) -> []u8 {
	v := make([]u8, len(pix), allocator)
	if use == .Texture {
		for p, i in pix do v[i] = u8((int(luma(p)) * int(p.a) + 255 * (255 - int(p.a)) + 127) / 255)
		return v
	}
	clear_parts := use == .Tip_Color
	if !clear_parts do for p in pix do if p.a < 255 {
		clear_parts = true
		break
	}
	for p, i in pix do v[i] = clear_parts ? p.a : 255 - luma(p)
	return v
}

@(private = "file")
img_levels_make :: proc(m: ^Brush_Img) {
	for {
		a := m.levels[len(m.levels) - 1]
		if min(a.w, a.h) < 8 do break
		b := Img_Level{w = a.w / 2, h = a.h / 2}
		b.v = make([]u8, b.w * b.h)
		if a.col != nil do b.col = make([]Color, b.w * b.h)
		for y in 0 ..< b.h {
			for x in 0 ..< b.w {
				i := [4]int{2 * y * a.w + 2 * x, 2 * y * a.w + 2 * x + 1, (2 * y + 1) * a.w + 2 * x, (2 * y + 1) * a.w + 2 * x + 1}
				n := 0
				for k in i do n += int(a.v[k])
				b.v[y * b.w + x] = u8((n + 2) / 4)
				if a.col == nil || n == 0 do continue
				c: [3]int
				for k in i do for ch in 0 ..< 3 do c[ch] += int(a.col[k][ch]) * int(a.v[k])
				b.col[y * b.w + x] = Color{u8(c.r / n), u8(c.g / n), u8(c.b / n), 255}
			}
		}
		append(&m.levels, b)
	}
}

// The level to sample when the picture's longer side is drawn `side` canvas pixels long.
brush_img_level :: proc(m: ^Brush_Img, side: f32) -> ^Img_Level {
	for &l in m.levels do if f32(max(l.w, l.h)) <= side * 1.5 do return &l
	return &m.levels[len(m.levels) - 1]
}

// A tip's coverage `u`, `v` of its pixels from its centre; nothing outside it.
img_at :: #force_inline proc(l: ^Img_Level, u, v: f32) -> f32 {
	x := u + f32(l.w) * 0.5 - 0.5
	y := v + f32(l.h) * 0.5 - 0.5
	if x <= -1 || y <= -1 || x >= f32(l.w) || y >= f32(l.h) do return 0
	xf, yf := math.floor(x), math.floor(y)
	fx, fy := x - xf, y - yf
	x0, y0 := int(xf), int(yf)
	a, b, c, d: f32
	if x0 >= 0 && y0 >= 0 do a = f32(l.v[y0 * l.w + x0])
	if x0 + 1 < l.w && y0 >= 0 do b = f32(l.v[y0 * l.w + x0 + 1])
	if x0 >= 0 && y0 + 1 < l.h do c = f32(l.v[(y0 + 1) * l.w + x0])
	if x0 + 1 < l.w && y0 + 1 < l.h do d = f32(l.v[(y0 + 1) * l.w + x0 + 1])
	return ((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy) / 255
}

// A color tip's color there (weighted by coverage, so the edges don't pick up the color of its clear parts).
img_color_at :: proc(l: ^Img_Level, u, v: f32) -> Color {
	x := u + f32(l.w) * 0.5 - 0.5
	y := v + f32(l.h) * 0.5 - 0.5
	xf, yf := math.floor(x), math.floor(y)
	fx, fy := x - xf, y - yf
	sum: [3]f32
	n: f32
	for dy in 0 ..= 1 {
		for dx in 0 ..= 1 {
			px, py := int(xf) + dx, int(yf) + dy
			if px < 0 || py < 0 || px >= l.w || py >= l.h do continue
			i := py * l.w + px
			w := (dx == 0 ? 1 - fx : fx) * (dy == 0 ? 1 - fy : fy) * f32(l.v[i])
			c := l.col[i]
			sum += [3]f32{f32(c.r), f32(c.g), f32(c.b)} * w
			n += w
		}
	}
	if n <= 0 do return {}
	sum /= n
	return Color{u8(sum.r + 0.5), u8(sum.g + 0.5), u8(sum.b + 0.5), 255}
}

// A texture's height at `x`, `y` of its pixels; it repeats.
img_tiled :: #force_inline proc(l: ^Img_Level, x, y: f32) -> f32 {
	xf, yf := math.floor(x - 0.5), math.floor(y - 0.5)
	fx, fy := x - 0.5 - xf, y - 0.5 - yf
	x0, y0 := int(xf) %% l.w, int(yf) %% l.h
	x1, y1 := x0 + 1 == l.w ? 0 : x0 + 1, y0 + 1 == l.h ? 0 : y0 + 1
	a, b := f32(l.v[y0 * l.w + x0]), f32(l.v[y0 * l.w + x1])
	c, d := f32(l.v[y1 * l.w + x0]), f32(l.v[y1 * l.w + x1])
	return ((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy) / 255
}

PAPER_NAME :: "Paper"

// The picture to break a brush's paint up with. nil: the plain paper grain at its own size (grain_at), also when the
// brush's texture is gone.
texture_for :: proc(id, scale: int) -> ^Brush_Img {
	if id != 0 do if m := brush_img_get(id); m != nil do return m
	return scale == 100 ? nil : brush_img_get(builtin_img_id(PAPER_NAME))
}

// ---------------------------------------------------------------------------
// Making pictures for brushes
// ---------------------------------------------------------------------------

// Turns any picture into a tip's PNG: cut to what paints, no larger than BRUSH_IMG_MAX. `color` keeps its colors.
// Temp memory. ok is false when nothing in it would paint.
tip_png_make :: proc(pix: []Color, w, h: int, color, invert: bool) -> (png: []u8, ok: bool) {
	src := make([]Color, w * h, context.temp_allocator)
	if color {
		copy(src, pix)
	} else {
		v := img_values(pix, .Tip, context.temp_allocator)
		for x, i in v do src[i] = Color{0, 0, 0, invert ? 255 - x : x}
	}
	x0, y0, x1, y1 := w, h, 0, 0
	for y in 0 ..< h {
		for x in 0 ..< w {
			if src[y * w + x].a < 4 do continue
			x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + 1), max(y1, y + 1)
		}
	}
	if x1 <= x0 || y1 <= y0 do return
	cw, ch := x1 - x0, y1 - y0
	cut := make([]Color, cw * ch, context.temp_allocator)
	for y in 0 ..< ch do copy(cut[y * cw:][:cw], src[(y + y0) * w + x0:][:cw])
	if max(cw, ch) > BRUSH_IMG_MAX {
		context.allocator = context.temp_allocator
		cut, cw, ch = thumb_shrink(cut, cw, ch, BRUSH_IMG_MAX)
	}
	png = encode_png(cut, cw, ch)
	return png, png != nil
}

// Turns any picture into a texture's PNG: grays, stretched to use the whole range from hollow to high point, no larger
// than BRUSH_IMG_MAX. `seamless` blends its edges into each other so it repeats without a seam. Temp memory.
texture_png_make :: proc(pix: []Color, w, h: int, invert, seamless: bool) -> (png: []u8, ok: bool) {
	if w < 2 || h < 2 do return
	context.allocator = context.temp_allocator
	src, sw, sh := pix, w, h
	if max(w, h) > BRUSH_IMG_MAX do src, sw, sh = thumb_shrink(pix, w, h, BRUSH_IMG_MAX)
	raw := img_values(src, .Texture)
	v := make([]f32, len(raw))
	for x, i in raw do v[i] = f32(invert ? 255 - x : x)
	if seamless {
		// near each edge, fade to the picture moved by half its size, whose middle is there: it carries on across the edge
		fade :: proc(i, n: int) -> f32 {
			d := f32(min(i, n - 1 - i)) / (f32(n) * 0.25)
			t := clamp(1 - d, 0, 1)
			return t * t * (3 - 2 * t)
		}
		t := make([]f32, len(v))
		for y in 0 ..< sh do for x in 0 ..< sw {
			k := fade(x, sw)
			t[y * sw + x] = v[y * sw + x] * (1 - k) + v[y * sw + (x + sw / 2) % sw] * k
		}
		for y in 0 ..< sh do for x in 0 ..< sw {
			k := fade(y, sh)
			v[y * sw + x] = t[y * sw + x] * (1 - k) + t[((y + sh / 2) % sh) * sw + x] * k
		}
	}
	// the darkest and lightest 1% become the ends of the range
	hist: [256]int
	for x in v do hist[clamp(int(x + 0.5), 0, 255)] += 1
	lo, hi := 0, 255
	for n := 0; lo < 255; lo += 1 {
		n += hist[lo]
		if n > len(v) / 100 do break
	}
	for n := 0; hi > 0; hi -= 1 {
		n += hist[hi]
		if n > len(v) / 100 do break
	}
	out := make([]Color, len(v))
	for x, i in v {
		g := hi > lo ? u8(clamp((x - f32(lo)) / f32(hi - lo), 0, 1) * 255 + 0.5) : u8(clamp(x, 0, 255))
		out[i] = Color{g, g, g, 255}
	}
	png = encode_png(out, sw, sh)
	return png, png != nil
}

// A GIMP brush file (.gbr): its picture, with its own spacing in percent. Gray brushes come back as black with the
// coverage in alpha. Allocated with context.allocator.
gbr_decode :: proc(data: []u8) -> (pix: []Color, w, h, spacing: int, ok: bool) {
	be :: proc(b: []u8, i: int) -> int {return int(b[i]) << 24 | int(b[i + 1]) << 16 | int(b[i + 2]) << 8 | int(b[i + 3])}
	if len(data) < 28 do return
	head, version := be(data, 0), be(data, 4)
	w, h = be(data, 8), be(data, 12)
	bytes := be(data, 16)
	if version != 1 && version != 2 do return
	if version == 2 && string(data[20:24]) != "GIMP" do return
	if head < 20 || head > len(data) || w <= 0 || h <= 0 || w > BRUSH_IMG_FILE_MAX || h > BRUSH_IMG_FILE_MAX || (bytes != 1 && bytes != 4) do return
	if len(data) - head < w * h * bytes do return
	spacing = version == 2 ? clamp(be(data, 24), 1, 200) : 25
	pix = make([]Color, w * h)
	src := data[head:]
	for &p, i in pix {
		p = bytes == 1 ? Color{0, 0, 0, src[i]} : Color{src[i * 4], src[i * 4 + 1], src[i * 4 + 2], src[i * 4 + 3]}
	}
	return pix, w, h, spacing, true
}

// A picture file as pixels: any image the program opens, or a GIMP brush.
brush_picture_load :: proc(path: string) -> (pix: []Color, w, h: int, ok: bool) {
	if lower_ext(path) == ".gbr" {
		data, rok := read_file(path)
		if !rok do return
		defer delete(data)
		pix, w, h, _, ok = gbr_decode(data)
		return
	}
	return load_image_pixels(path)
}

_ :: strings
