package pangolin

import "core:fmt"
import "core:slice"
import "core:strings"

// ---------------------------------------------------------------------------
// Brush thumbnails
// ---------------------------------------------------------------------------

THUMB_INK :: Color{44, 40, 44, 255}

@(private = "file")
Brush_Thumb_Key :: struct {
	ints: [BRUSH_INTS]int,
	tool: Tool,
	w, h: i32,
}

@(private = "file")
brush_thumbs: map[Brush_Thumb_Key]Texture
@(private = "file")
thumb_spent: f64 // seconds spent painting thumbnails this frame
@(private = "file")
thumb_frame: f64

// A sample stroke of a brush in `r`. Thumbnails are painted once and kept; when many are new they fill in over a few
// frames, so the window opens at once.
brush_thumb :: proc(r: Rect, t: Tool, b: Brush) {
	b := b
	w, h := phys_size(r.w), phys_size(r.h)
	key := Brush_Thumb_Key{brush_to_ints(b), t, w, h}
	tex, ok := brush_thumbs[key]
	if !ok {
		if thumb_frame != ui.time do thumb_frame, thumb_spent = ui.time, 0
		if thumb_spent < 0.008 {
			t0 := gfx_time()
			if len(brush_thumbs) > 400 {
				for _, &old in brush_thumbs do tex_destroy(&old)
				clear(&brush_thumbs)
			}
			saved := brush_blend
			brush_blend = .Normal
			tex = tex_from_pixels(brush_sample(t, b, int(w), int(h), THUMB_INK), int(w), int(h), .Linear)
			brush_blend = saved
			brush_thumbs[key] = tex
			ok = true
			thumb_spent += gfx_time() - t0
		}
	}
	if ok {
		draw_tex(tex, {0, 0, f32(w), f32(h)}, {f32(r.x), f32(r.y), f32(r.w), f32(r.h)})
	} else {
		fill_rect(r, C_PANEL_DK)
	}
}

BRUSH_TILE_W :: 118
BRUSH_TILE_H :: 62

// A brush as a tile: its stroke, its tool's icon and its name. Returns what the pointer does to it; `star` is whether
// the star in its corner was clicked (only with `starred`, which says whether it is lit). `keep`: room left after the name.
brush_tile :: proc(tile: Rect, key: string, t: Tool, b: Brush, name: string, picked: bool, tip: Tip, area: Rect, starred: ^bool = nil, keep: i32 = 0) -> (clicked, menu, star: bool) {
	hover := ui_hover(tile) && in_rect(area, ui.mx, ui.my)
	pic := Rect{tile.x + 3, tile.y + 3, tile.w - 6, tile.h - 19}
	draw_rrect(f32(tile.x), f32(tile.y), f32(tile.w), f32(tile.h), RADIUS, picked ? C_ACCENT_TINT : hover ? C_HOVER : C_PANEL_LT)
	draw_rrect_outline(f32(tile.x), f32(tile.y), f32(tile.w), f32(tile.h), RADIUS, picked ? C_ACCENT : C_RING)
	brush_thumb(pic, t, b)
	icon(TOOL_ICONS[t], tile.x + 4, tile.y + tile.h - 14, C_TEXT_DIM, 10)
	text_clipped(Rect{tile.x + 17, tile.y + tile.h - 15, tile.w - 20 - keep, 14}, name, picked || hover ? C_TEXT : C_TEXT_DIM)
	if starred != nil && (starred^ || hover) {
		sr := Rect{pic.x + pic.w - 15, pic.y + 1, 14, 14}
		on := hover && ui_hover(sr)
		draw_rrect(f32(sr.x), f32(sr.y), 14, 14, 3, Color{20, 20, 26, on ? 220 : 150})
		icon_centered(starred^ ? .Star_On : .Star, sr, starred^ ? C_ACCENT : WHITE, 10)
		if on {
			tooltip_hover(make_id({}, fmt.tprintf("star:%s", key)), {starred^ ? "Remove from Favorites" : "Add to Favorites", "Favorites are a press of F4 away while you paint."})
			if ui.pressed[0] do return false, false, true
			return
		}
	}
	if hover {
		tooltip_hover(make_id({}, key), tip)
		clicked = ui.pressed[0]
		menu = ui.released[1] && !popup.open
	}
	return
}

// ---------------------------------------------------------------------------
// The Brush Library window
// ---------------------------------------------------------------------------

Brush_Item :: struct {
	tool: Tool,
	name: string,
	b:    Brush,
	lib:  int, // index in lib_brushes, or -1
	user: bool, // a preset of the user's, kept with the settings
}

@(private = "file")
Lib_Show :: enum {
	All,
	Texture,
	Mine,
	Library,
	Favorites,
}

@(private = "file")
LIB_SHOW_NAMES := [Lib_Show]string {
	.All       = "All brushes",
	.Texture   = "Texture brushes",
	.Mine      = "My brushes",
	.Library   = "Brush files",
	.Favorites = "Favorites",
}

@(private = "file")
lw: struct {
	tool:    int, // 0: all, else 1 + index in macro_brush_tools()
	show:    Lib_Show,
	search:  Name,
	scroll:  i32,
	confirm: bool, // Delete was clicked once
	dbl:     Name, // the tile clicked last, to tell a double click on it
	opened:  f64,
}

brush_is_textured :: proc(b: Brush) -> bool {
	return b.tip == .Image || (b.tex_id != 0 && b.grain > 0)
}

// Every brush there is, tool by tool: built-in, from the library, the user's presets (temp memory).
brush_items :: proc() -> []Brush_Item {
	out := make([dynamic]Brush_Item, context.temp_allocator)
	for t in macro_brush_tools() {
		for p in presets do if p.tool == t do append(&out, Brush_Item{t, p.name, p.b, -1, false})
		for l, i in lib_brushes do if l.tool == t do append(&out, Brush_Item{t, l.name, l.b, i, false})
		kind := brush_kind(t)
		for &p in user_presets do if p.kind == kind do append(&out, Brush_Item{t, p.name, brush_from_ints(brush_default(t), p.vals[:]), -1, true})
	}
	return out[:]
}

brush_library_open :: proc() {
	brush_lib_refresh() // brush files copied into the folder show up
	lw.confirm = false
	lw.opened = ui.time
	dialog_open(.Brush_Library)
}

dlg_brush_library :: proc() {
	// in a short window the list gets shorter, so the buttons under it stay in view
	c := dialog_frame("Brush Library", 648, clamp(i32(ui.h) - 8, 260, 440), false)
	y := c.y
	// what is listed
	tools := macro_brush_tools()
	names := make([]string, len(tools) + 1, context.temp_allocator)
	names[0] = "All tools"
	for t, i in tools do names[i + 1] = TOOL_NAMES[t]
	TOOL_TIP :: Tip{"Tool", "Show the brushes of one tool, or of all of them."}
	if nv, ch := combo(Rect{c.x, y, 120, 14}, names, lw.tool, TOOL_TIP); ch do lw.tool, lw.scroll = nv, 0
	SHOW_TIP :: Tip{"Show", "Texture brushes have a picture as their tip or texture. My brushes are the ones you saved, made or imported. Brush files are those kept as files in the brushes folder."}
	if combo_enum(Rect{c.x + 126, y, 110, 14}, LIB_SHOW_NAMES, &lw.show, SHOW_TIP) do lw.scroll = 0
	tip_text(c.x + 246, y + 3, "Find", C_TEXT, {"Find", "Show the brushes whose name has this in it."})
	if ch, _ := text_field(Rect{c.x + 272, y, 130, 14}, &lw.search, {"Find", "Show the brushes whose name has this in it."}); ch do lw.scroll = 0
	if button(Rect{c.x + c.w - 174, y - 1, 84, 16}, "Make a Brush...", {"Make a Brush", cmd_help(.Brush_Maker)}) {
		brush_maker_new()
		return
	}
	if button(Rect{c.x + c.w - 86, y - 1, 86, 16}, "Import...", {"Import", cmd_help(.Brush_Import)}) {
		brush_import()
		if dialog.kind != .Brush_Library do return
	}

	find := strings.to_lower(strings.trim_space(name_str(&lw.search)), context.temp_allocator)
	shown := make([dynamic]Brush_Item, context.temp_allocator)
	for it in brush_items() {
		if lw.tool > 0 && it.tool != tools[min(lw.tool, len(tools)) - 1] do continue
		if find != "" && !strings.contains(strings.to_lower(it.name, context.temp_allocator), find) do continue
		switch lw.show {
		case .All:
		case .Texture:
			if !brush_is_textured(it.b) do continue
		case .Mine:
			if it.lib < 0 && !it.user do continue
		case .Library:
			if it.lib < 0 do continue
		case .Favorites:
			if fav_find_brush(it.tool, it.name) < 0 do continue
		}
		append(&shown, it)
	}

	// the brushes
	area := Rect{c.x, y + 22, c.w, c.h - 22 - 62}
	fill_rect(area, C_PANEL_DK)
	outline_rect(area, C_BORDER)
	GAP :: 4
	cols := max((area.w - 10) / (BRUSH_TILE_W + GAP), 1)
	rows := (i32(len(shown)) + cols - 1) / cols
	max_scroll := max(rows * (BRUSH_TILE_H + GAP) + GAP - area.h, 0)
	if ui_hover(area) do lw.scroll -= i32(wheel_for_scroll()) * (BRUSH_TILE_H + GAP) / 2
	lw.scroll = clamp(lw.scroll, 0, max_scroll)
	cur: ^Brush_Item
	close := false
	clip_begin(area)
	for &it, i in shown {
		tile := Rect{area.x + GAP + i32(i) % cols * (BRUSH_TILE_W + GAP), area.y + GAP + i32(i) / cols * (BRUSH_TILE_H + GAP) - lw.scroll, BRUSH_TILE_W, BRUSH_TILE_H}
		picked := cur_tool == it.tool && name_str(&brush_preset[it.tool]) == it.name
		if picked do cur = &it
		if tile.y + tile.h < area.y || tile.y > area.y + area.h do continue
		starred := fav_find_brush(it.tool, it.name) >= 0
		key := fmt.tprintf("lib:%v:%s", it.tool, it.name)
		clicked, _, star := brush_tile(tile, key, it.tool, it.b, it.name, picked, {fmt.tprintf("%s: %s", TOOL_NAMES[it.tool], it.name), "Click to pick this brush, double-click to pick it and close the window. The star adds it to your favorites."}, area, &starred)
		if star do fav_toggle_brush(it.tool, it.name)
		if clicked {
			again := ui.dbl_click && name_str(&lw.dbl) == key
			name_set(&lw.dbl, key)
			lw.confirm = false
			if again do close = true
			else do brush_pick(it.tool, it.name)
		}
	}
	clip_end()
	if len(shown) == 0 {
		hint := "No brush matches."
		#partial switch lw.show {
		case .Favorites: hint = "No favorites here yet: click the star on a brush to add it."
		case .Mine, .Library: if find == "" do hint = "None yet. Make a Brush makes one from a picture or your painting; Import adds one from a file."
		}
		text_centered(area, hint, C_TEXT_DIM)
	}
	if max_scroll > 0 {
		th := max(area.h * area.h / (max_scroll + area.h), 12)
		draw_rrect(f32(area.x + area.w - 4), f32(area.y + lw.scroll * (area.h - th) / max_scroll), 3, f32(th), 1, C_RING_HI)
	}

	// the picked brush
	y = area.y + area.h + 6
	lib := cur != nil ? cur.lib : -1
	if cur != nil {
		text(c.x, y + 2, cur.name, C_TEXT)
		about := cur.user ? "One of your presets, kept with the settings." : "Built in."
		if lib >= 0 {
			l := &lib_brushes[lib]
			sb := strings.builder_make(context.temp_allocator)
			if l.author != "" do fmt.sbprintf(&sb, "By %s. ", l.author)
			if l.license != "" do fmt.sbprintf(&sb, "License: %s. ", l.license)
			strings.write_string(&sb, l.notes != "" ? l.notes : strings.builder_len(sb) == 0 ? "From a brush file in the library." : "")
			about = strings.to_string(sb)
		}
		text_clipped(Rect{c.x, y + 12, c.w, 14}, about, C_TEXT_DIM)
	} else {
		text(c.x, y + 2, "Click a brush to pick it.", C_TEXT_DIM)
	}
	by := c.y + c.h - 18
	x := c.x
	put :: proc(x: ^i32, y, w: i32, label: string, tip: Tip, enabled := true, lit := false) -> bool {
		r := Rect{x^, y, w, 18}
		x^ += w + 4
		return button(r, label, tip, enabled, lit)
	}
	if put(&x, by, 50, "Edit...", {"Edit", "Open the picked brush in the Brush Maker. A brush file is changed in place; a built-in brush or a preset is saved as a new brush file."}, cur != nil) {
		brush_maker_edit(cur.tool, cur.name)
		return
	}
	if put(&x, by, 58, "Export...", {"Export", "Save the picked brush as a .pbrush file to share, pictures and all."}, cur != nil) {
		l: Lib_Brush
		if lib >= 0 do l = lib_brushes[lib]
		l.name, l.tool, l.b = cur.name, cur.tool, cur.b
		brush_export({l}, cur.name)
	}
	if put(&x, by, 86, "Export Shown...", {"Export Shown", "Save all the brushes listed above in one .pbrush file. Pick Favorites or My brushes above to share just those."}, len(shown) > 0) {
		list := make([dynamic]Lib_Brush, context.temp_allocator)
		for it in shown {
			l: Lib_Brush
			if it.lib >= 0 do l = lib_brushes[it.lib]
			l.name, l.tool, l.b = it.name, it.tool, it.b
			append(&list, l)
		}
		brush_export(list[:], "My brushes")
	}
	DEL_TIP :: "Remove the picked brush of yours (click twice): its file, or the preset. Built-in brushes can't be deleted. Export it first to keep a copy."
	can_del := cur != nil && (lib >= 0 || cur.user)
	if !can_del do lw.confirm = false
	if put(&x, by, 92, lw.confirm ? "Click to Confirm" : "Delete", {"Delete", DEL_TIP}, can_del, lw.confirm) {
		if !lw.confirm {
			lw.confirm = true
		} else {
			lw.confirm = false
			name := strings.clone(cur.name, context.temp_allocator)
			t := cur.tool
			ok := cur.user ? preset_delete(brush_kind(t), &brush_preset[t]) : brush_lib_delete(lib)
			if ok {
				fav_remove_brush(t, name)
				brush_preset[t] = {}
			}
			set_statusf(ok ? "Deleted the brush %s" : "Could not delete the brush %s", name)
		}
	}
	if put(&x, by, 78, "Open Folder", {"Open Folder", "Show the folder the brush files are kept in. Brush files copied there are in the library the next time this window opens."}) {
		brush_folder_open()
	}
	ok, _ := dialog_buttons(c, "Close this window (Enter or Esc). The brush you picked is ready to paint with.", "Close", "")
	esc := ui.focus_id == 0 && !popup.open && (IsKeyPressed(.ESCAPE) || (IsKeyPressed(.F6) && ui.time != lw.opened))
	if ok || close || esc do dialog_close()
}

// ---------------------------------------------------------------------------
// The Brush Maker
// ---------------------------------------------------------------------------

// A picture being turned into a tip or a texture, as it was picked.
@(private = "file")
Maker_Pic :: struct {
	pix:    []Color, // nil: none
	w, h:   int,
	sel:    []u8, // from a selection: how much of each pixel is in it
	invert: bool,
	seamless: bool, // textures
	thumb:  Texture,
}

@(private = "file")
bm: struct {
	tool:    Tool,
	b:       Brush,
	name, author, license, notes: Name,
	path:    Name, // the brush file being edited
	tip, tex: Maker_Pic,
	shape:   Brush_Tip, // the tip to go back to when the picture is taken away
}

@(private = "file")
pic_free :: proc(p: ^Maker_Pic) {
	delete(p.pix)
	delete(p.sel)
	tex_destroy(&p.thumb)
	p^ = {}
}

// Makes the brush's picture from the one picked, with the options as they are now.
@(private = "file")
maker_apply :: proc(tip: bool) {
	p := tip ? &bm.tip : &bm.tex
	tex_destroy(&p.thumb)
	if p.pix == nil {
		if tip {
			bm.b.tip_id = 0
			if bm.b.tip == .Image do bm.b.tip = bm.shape
		} else {
			bm.b.tex_id = 0
		}
		return
	}
	png: []u8
	ok: bool
	use := Img_Use.Texture
	if tip {
		src := p.pix
		if p.sel != nil {
			// outside the selection nothing paints
			src = slice.clone(p.pix, context.temp_allocator)
			clear_parts := bm.b.tip_color
			for c in p.pix do if c.a < 255 do clear_parts = true
			for &c, i in src {
				k := int(p.sel[i])
				if clear_parts {
					c.a = u8(int(c.a) * k / 255)
				} else {
					blank := p.invert ? 0 : 255
					for ch in 0 ..< 3 do c[ch] = u8((int(c[ch]) * k + blank * (255 - k)) / 255)
				}
			}
		}
		png, ok = tip_png_make(src, p.w, p.h, bm.b.tip_color, p.invert)
		use = bm.b.tip_color ? .Tip_Color : .Tip
	} else {
		png, ok = texture_png_make(p.pix, p.w, p.h, p.invert, p.seamless)
	}
	id: int
	if ok do id, ok = brush_img_add(use, png)
	if !ok {
		set_status(tip ? "Nothing in this picture would paint: it is all white or clear" : "This picture can't be used as a texture")
		id = 0
	}
	if tip {
		bm.b.tip_id = id
		bm.b.tip = id != 0 ? .Image : bm.shape
	} else {
		bm.b.tex_id = id
	}
}

// Takes over a picture as the tip or the texture.
@(private = "file")
maker_set :: proc(tip: bool, pix: []Color, w, h: int, sel: []u8 = nil) {
	p := tip ? &bm.tip : &bm.tex
	pic_free(p)
	p.pix, p.w, p.h, p.sel = pix, w, h, sel
	if tip {
		if bm.b.tip != .Image {
			bm.shape = bm.b.tip
			brush_picture_setup(&bm.b)
		}
	} else {
		if bm.b.grain == 0 do bm.b.grain = 70
		if bm.b.tex_id == 0 do bm.b.tex_cut = true
		// a picture whose edges don't meet would show a grid of seams
		p.seamless = !texture_repeats(pix, w, h)
	}
	maker_apply(tip)
}

// Do a picture's opposite edges already meet?
texture_repeats :: proc(pix: []Color, w, h: int) -> bool {
	if w < 4 || h < 4 do return false
	across, inside: int
	for y in 0 ..< h {
		across += abs(int(luma(pix[y * w])) - int(luma(pix[y * w + w - 1])))
		inside += abs(int(luma(pix[y * w + w / 2])) - int(luma(pix[y * w + w / 2 - 1])))
	}
	for x in 0 ..< w {
		across += abs(int(luma(pix[x])) - int(luma(pix[(h - 1) * w + x])))
		inside += abs(int(luma(pix[(h / 2) * w + x])) - int(luma(pix[(h / 2 - 1) * w + x])))
	}
	return across <= inside * 2 + (w + h) * 2
}

// The picture a brush already has, to change its options.
@(private = "file")
maker_from_img :: proc(id: int, tip: bool) {
	m := brush_img_get(id)
	if m == nil do return
	l := &m.levels[0]
	pix := make([]Color, l.w * l.h)
	for v, i in l.v do pix[i] = !tip ? Color{v, v, v, 255} : l.col != nil ? Color{l.col[i].r, l.col[i].g, l.col[i].b, v} : Color{0, 0, 0, v}
	p := tip ? &bm.tip : &bm.tex
	pic_free(p)
	p.pix, p.w, p.h = pix, l.w, l.h
}

@(private = "file")
maker_begin :: proc(t: Tool, b: Brush) {
	pic_free(&bm.tip)
	pic_free(&bm.tex)
	author, license := bm.author, bm.license // the same person usually makes the next one
	bm = {tool = t, b = b, author = author, license = license}
	if b.tip == .Image do maker_from_img(b.tip_id, true)
	if b.tex_id != 0 do maker_from_img(b.tex_id, false)
	bm.shape = b.tip == .Image ? .Round : b.tip
}

// Brushes > Make a Brush: starts from the brush in hand.
brush_maker_new :: proc() {
	t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
	maker_begin(t, brushes[t])
	name_set(&bm.name, brush_unique_name(t, "My Brush"))
	dialog_open(.Brush_Maker)
}

// Opens the maker on one of the tool's brushes; a brush of the library is changed in place.
brush_maker_edit :: proc(t: Tool, name: string) {
	b := brushes[t]
	cur: Name
	if !brush_from_preset(t, name, &b, &cur) do return
	maker_begin(t, b)
	if i := lib_brush_find(t, name); i >= 0 {
		l := &lib_brushes[i]
		name_set(&bm.name, l.name)
		name_set(&bm.author, l.author)
		name_set(&bm.license, l.license)
		name_set(&bm.notes, l.notes)
		name_set(&bm.path, l.path)
	} else {
		name_set(&bm.name, brush_unique_name(t, name))
	}
	dialog_open(.Brush_Maker)
}

// A plain brush for a picture to go on: the tool in hand if it paints, with nothing thrown about.
@(private = "file")
maker_plain :: proc(name: string) {
	t := paint_tool(cur_tool) && cur_tool != .Line ? cur_tool : Tool.Brush
	b := brush_default(t)
	b.size = max(b.size, 60)
	b.follow = false
	maker_begin(t, b)
	n := brush_clean_name(name)
	name_set(&bm.name, brush_unique_name(t, n != "" ? n : "My Brush"))
}

// The part of the painting to make a brush from: the selection, or the whole canvas; the active layer, or everything
// visible where that layer is empty.
@(private = "file")
canvas_picture :: proc() -> (pix: []Color, w, h: int, sel: []u8, ok: bool) {
	d := doc
	tools_commit_pending()
	b := d.sel != nil ? d.sel.bbox : Box{0, 0, d.w, d.h}
	if box_empty(b) do return
	w, h = b.x1 - b.x0, b.y1 - b.y0
	src := layer_flat(d, &d.layers[d.active_layer])
	any := false
	scan: for y in b.y0 ..< b.y1 do for x in b.x0 ..< b.x1 do if src[y * d.w + x].a > 0 {
		any = true
		break scan
	}
	if !any {
		doc_refresh_comp(d)
		src = d.comp
	}
	pix = make([]Color, w * h)
	if d.sel != nil do sel = make([]u8, w * h)
	for y in 0 ..< h {
		copy(pix[y * w:][:w], src[(y + b.y0) * d.w + b.x0:][:w])
		if sel != nil do copy(sel[y * w:][:w], d.sel.v[(y + b.y0) * d.w + b.x0:][:w])
	}
	return pix, w, h, sel, true
}

// Brushes > Make Brush from Canvas / Make Texture from Canvas.
brush_maker_from_canvas :: proc(tip: bool) {
	pix, w, h, sel, ok := canvas_picture()
	if !ok do return
	maker_plain("My Brush")
	if !tip {
		delete(sel)
		sel = nil
	}
	maker_set(tip, pix, w, h, sel)
	if tip && bm.b.tip != .Image {
		show_message("Make a Brush", "There is nothing to make a tip from: paint it dark on white, or on a clear layer.")
		return
	}
	dialog_open(.Brush_Maker)
}

// A picture file or a GIMP brush, as the tip of a new brush.
brush_maker_from_file :: proc(path: string) {
	pix, w, h, ok := brush_picture_load(path)
	if !ok {
		show_message("Make a Brush", fmt.tprintf("Cannot read %s", path_basename(path)))
		return
	}
	maker_plain(path_stem(path))
	maker_set(true, pix, w, h)
	dialog_open(.Brush_Maker)
}

// Brushes > Paint a New Tip: a square white painting to draw the tip in.
brush_paint_tip :: proc() {
	d := doc_new_filled(512, 512, "Brush tip", WHITE)
	d.modified = false
	add_doc(d)
	select_tool_in_group(.Brush)
	set_fg({0, 0, 0, 255})
	set_status("Paint the tip in black, then pick Brushes > Make Brush from Canvas")
}

@(private = "file")
MP_CANVAS :: 1
@(private = "file")
MP_FILE :: 2
@(private = "file")
MP_PASTE :: 3
@(private = "file")
MP_NONE :: 4
@(private = "file")
MP_MAKER :: 5
@(private = "file")
MP_BUILTIN :: 100

// The menu a brush's picture is picked from, under `r`; maker_picked acts on the choice.
@(private = "file")
picture_menu :: proc(pid: u32, r: Rect, tip, has: bool, to_maker := false) {
	popup_begin(pid, r, 160)
	popup_item(doc.sel != nil ? "From the Selection" : "From the Canvas", MP_CANVAS, tip = "Use the selected part of the painting, or all of it: the active layer, or everything visible where that is empty.")
	popup_item("From a File...", MP_FILE, tip = "Use any picture file, or a GIMP brush (.gbr).")
	popup_item("From the Clipboard", MP_PASTE, enabled = clip.pix != nil, tip = "Use what was copied last with Edit > Copy.")
	popup_item(tip ? "No Picture (Plain Tip)" : "No Picture (Plain Paper)", MP_NONE, enabled = has, tip = "Take the picture away.")
	if to_maker do popup_item("Open in the Brush Maker...", MP_MAKER, tip = "Invert the picture, keep its colors, add a texture, and save the brush to share it.")
	popup_sep()
	if tip {
		for n, i in BUILTIN_TIPS do popup_item(n, MP_BUILTIN + i, tip = "One of the built-in tips.")
	} else {
		for n, i in BUILTIN_TEXTURES do popup_item(n, MP_BUILTIN + i, tip = "One of the built-in textures.")
	}
}

// Puts the picture picked in picture_menu on the maker's brush.
@(private = "file")
maker_picked :: proc(pid: u32, tip: bool) {
	if ui.popup_result_id != pid do return
	p := tip ? &bm.tip : &bm.tex
	ui.popup_result_id = 0
	switch v := ui.popup_result_val; v {
	case MP_CANVAS:
		if pix, w, h, sel, ok := canvas_picture(); ok {
			if !tip {
				delete(sel)
				sel = nil
			}
			maker_set(tip, pix, w, h, sel)
		}
	case MP_FILE:
		if path, ok := native_dialog(false, tip ? "Tip picture" : "Texture picture", FILTERS_BRUSH_PIC[:], "png", ""); ok {
			defer delete(path)
			if pix, w, h, lok := brush_picture_load(path); lok {
				maker_set(tip, pix, w, h)
			} else {
				set_statusf("Cannot read %s", path_basename(path))
			}
		}
	case MP_PASTE:
		if clip.pix != nil do maker_set(tip, slice.clone(clip.pix), clip.w, clip.h)
	case MP_NONE:
		pic_free(p)
		maker_apply(tip)
	case:
		// (used as it is, under its own id: no file needed for it until the brush is exported)
		bid := builtin_img_id(tip ? BUILTIN_TIPS[v - MP_BUILTIN] : BUILTIN_TEXTURES[v - MP_BUILTIN])
		if m := brush_img_get(bid); m != nil {
			if tip do bm.b.tip_color = false
			maker_set(tip, make([]Color, 1), 1, 1) // sets the brush up for a picture
			maker_from_img(bid, tip)
			if tip do bm.b.tip, bm.b.tip_id = .Image, bid
			else do bm.b.tex_id = bid
		}
	}
}

// Sets a brush up to show a picture as it is: hard to the edge, and with its dabs far enough apart to tell them from a smear.
brush_picture_setup :: proc(b: ^Brush) {
	b.hardness = 100
	if b.spacing < 15 && !b.follow do b.spacing = 15
}

// Brush Settings' button for the Image tip: puts a picture on the brush in hand, with no need to save a brush first.
// `open` shows its menu right away.
brush_tip_button :: proc(r: Rect, t: Tool, open: bool) {
	pid := make_id({}, "settings-tip-menu")
	if button(r, "Picture...", {"Tip picture", "Pick the picture this brush stamps: your painting, a file, the clipboard, or a built-in one."}) || open {
		picture_menu(pid, r, true, true, to_maker = true)
	}
	if ui.popup_result_id != pid do return
	if ui.popup_result_val == MP_MAKER {
		ui.popup_result_id = 0
		brush_maker_new()
		return
	}
	none := ui.popup_result_val == MP_NONE
	maker_begin(t, brushes[t])
	maker_picked(pid, true)
	if bm.b.tip == .Image || none do brushes[t] = bm.b // (a picture with nothing in it to paint leaves the brush as it was)
	pic_free(&bm.tip)
	pic_free(&bm.tex)
}

// One picture of the maker: how it looks, where it comes from, and its options.
@(private = "file")
maker_pic_ui :: proc(r: Rect, tip: bool) {
	p := tip ? &bm.tip : &bm.tex
	id := tip ? bm.b.tip_id : bm.b.tex_id
	well := Rect{r.x, r.y, 72, 72}
	fill_rect(well, Color{250, 248, 242, 255})
	if m := brush_img_get(id); m != nil {
		if !tex_valid(p.thumb) {
			lv := brush_img_level(m, 160)
			pix := make([]Color, lv.w * lv.h, context.temp_allocator)
			for v, i in lv.v do pix[i] = !tip ? Color{v, v, v, 255} : lv.col != nil ? Color{lv.col[i].r, lv.col[i].g, lv.col[i].b, v} : Color{30, 28, 32, v}
			p.thumb = tex_from_pixels(pix, lv.w, lv.h, .Linear)
		}
		tw, th := f32(p.thumb.w), f32(p.thumb.h)
		z := f32(well.w - 4) / max(tw, th)
		draw_tex(p.thumb, {0, 0, tw, th}, {f32(well.x) + (f32(well.w) - tw * z) / 2, f32(well.y) + (f32(well.h) - th * z) / 2, tw * z, th * z})
	} else {
		text_centered(well, tip ? TIP_NAMES[bm.b.tip] : "Paper", Color{120, 116, 110, 255})
	}
	outline_rect(well, C_BORDER)
	what := tip ? Tip{"Tip", "What one dab looks like. In a picture that is all opaque, black paints and white doesn't; in one with clear parts, whatever isn't clear paints."} : Tip{"Texture", "What the paint is broken up by, repeated across the canvas. Light parts catch the paint first, dark parts are the hollows."}
	tip_area(well, tip ? "maker-tip" : "maker-tex", what)
	x := r.x + 80
	tip_text(x, r.y + 2, what.title, C_ACCENT, what)
	pid := make_id({}, tip ? "maker-tip-menu" : "maker-tex-menu")
	br := Rect{x, r.y + 13, r.w - 80, 16}
	if button(br, "Picture...", {"Picture", "Take the picture from your painting, a file, the clipboard, or the built-in ones."}) {
		picture_menu(pid, br, tip, p.pix != nil)
	}
	maker_picked(pid, tip)
	y := r.y + 34
	if p.pix != nil {
		if checkbox(x, y, "Invert", &p.invert, {"Invert", tip ? "Swap what paints and what doesn't." : "Swap the high points and the hollows."}) do maker_apply(tip)
		y += 14
		if tip {
			if checkbox(x, y, "Its own colors", &bm.b.tip_color, {"Its own colors", "Stamp the picture in its own colors rather than the paint color, for leaves, stones or stickers. The Brush tool only; the picture needs clear parts around it."}) do maker_apply(true)
		} else {
			if checkbox(x, y, "Seamless", &p.seamless, {"Seamless", "Blend the picture's edges into each other so it repeats without a seam. Leave it off for a picture that repeats already."}) do maker_apply(false)
			y += 14
			checkbox(x, y, "Cuts in", &bm.b.tex_cut, {"Cuts in", HELP_TEX_CUT})
		}
	} else if tip {
		shape := bm.b.tip
		if combo_enum(Rect{x, y, r.w - 80, 14}, TIP_NAMES, &shape, {"Brush tip", HELP_TIP}) {
			if shape == .Image do picture_menu(pid, br, true, false) // (it takes a picture: which one?)
			else do bm.b.tip = shape
		}
	}
}

dlg_brush_maker :: proc() {
	c := dialog_frame(bm.path.n > 0 ? "Brush Maker - Edit Brush" : "Brush Maker", 560, 372, false)
	LW :: 212
	L := Rect{c.x, c.y, LW, c.h}
	R := Rect{c.x + LW + 18, c.y, c.w - LW - 18, c.h}
	b := &bm.b
	y := L.y
	field :: proc(L: Rect, y: i32, label: string, v: ^Name, desc: string) {
		tip_text(L.x, y + 3, label, C_TEXT, {label, desc})
		text_field(Rect{L.x + 52, y, L.w - 52, 14}, v, {label, desc})
	}
	field(L, y, "Name", &bm.name, "The brush's name, in the preset lists and as its file.")
	y += 19
	TOOL_TIP :: Tip{"Tool", "The tool this brush is for. Every painting tool can use a picture as its tip and texture: blending through a sponge, or erasing with chalk."}
	tip_text(L.x, y + 3, "Tool", C_TEXT, TOOL_TIP)
	tools := macro_brush_tools()
	cur := 0
	for t, i in tools do if t == bm.tool do cur = i
	if nv, ch := combo(Rect{L.x + 52, y, L.w - 52, 14}, macro_brush_tool_names(), cur, TOOL_TIP); ch do bm.tool = tools[nv]
	y += 24
	maker_pic_ui(Rect{L.x, y, L.w, 72}, true)
	y += 84
	maker_pic_ui(Rect{L.x, y, L.w, 72}, false)
	y += 84
	field(L, y, "Author", &bm.author, "Who made it, for the people you share it with. Leave it empty if you like.")
	y += 19
	field(L, y, "License", &bm.license, "What others may do with it, such as CC0 or CC BY 4.0. Leave it empty if you like.")
	y += 19
	field(L, y, "Notes", &bm.notes, "Anything worth saying about the brush.")

	y = R.y
	row :: proc(R: Rect, y: ^i32, label: string, v: ^int, lo, hi: int, suffix, desc: string, curve: f32 = 1) {
		row_slider(R, y^, label, v, lo, hi, suffix, desc, curve)
		y^ += 18
	}
	row(R, &y, "Size", &b.size, 1, BRUSH_MAX, " px", HELP_SIZE, 2.5)
	row(R, &y, "Opacity", &b.opacity, 1, 100, "%", HELP_OPACITY)
	row(R, &y, "Flow", &b.flow, 1, 100, "%", HELP_FLOW)
	row(R, &y, "Hardness", &b.hardness, 0, 100, "%", b.tip == .Image ? HELP_HARDNESS_IMAGE : HELP_HARDNESS)
	row(R, &y, "Spacing", &b.spacing, 1, 200, "%", HELP_SPACING)
	row(R, &y, "Scatter", &b.scatter, 0, 100, "%", HELP_SCATTER)
	row(R, &y, "Size jitter", &b.size_jitter, 0, 100, "%", HELP_SIZE_JITTER)
	row(R, &y, "Angle", &b.angle, 0, 359, " deg", HELP_ANGLE)
	row(R, &y, "Angle jitter", &b.angle_jitter, 0, 100, "%", HELP_ANGLE_JITTER)
	row(R, &y, "Texture", &b.grain, 0, 100, "%", HELP_GRAIN)
	row(R, &y, "Texture size", &b.tex_scale, TEX_SCALE_MIN, TEX_SCALE_MAX, "%", HELP_TEX_SCALE, 2)
	checkbox(R.x, y, "Rotate with stroke direction", &b.follow, {"Rotate with stroke direction", HELP_FOLLOW})
	y += 18
	pv := Rect{R.x, y, R.w, c.y + c.h - 26 - y}
	brush_preview_of(pv, bm.tool, b^)
	tip_area(pv, "maker-preview", {"Preview", "A sample stroke with this brush, in the foreground color. A large brush is shown smaller."})

	made :: proc() -> (l: Lib_Brush) {
		l.name = brush_clean_name(name_str(&bm.name))
		l.author, l.license, l.notes = name_str(&bm.author), name_str(&bm.license), name_str(&bm.notes)
		l.tool, l.b = bm.tool, bm.b
		return
	}
	named := brush_clean_name(name_str(&bm.name)) != ""
	if button(Rect{c.x, c.y + c.h - 18, 70, 18}, "Export...", {"Export", "Save this brush as a .pbrush file somewhere else, to share it. It isn't added to your library."}, named) {
		brush_export({made()}, name_str(&bm.name))
	}
	ok, cancel := dialog_buttons(c, "Keep this brush in the library and pick it (Enter). It joins its tool's presets.", "Save")
	if ok {
		if !named {
			set_status("Type a name for the brush")
			return
		}
		old := name_str(&bm.path)
		was := ""
		for x in lib_brushes do if old != "" && x.path == old && x.tool == bm.tool do was = strings.clone(x.name, context.temp_allocator)
		if name, saved := brush_lib_save(made(), old); saved {
			if was != "" && was != name do fav_rename_brush(bm.tool, was, name)
			dialog_close()
			brush_pick(bm.tool, name)
			set_statusf("Saved the brush %s to the library", name)
		} else {
			show_message("Brush Maker", "The brush could not be written to the brushes folder.")
		}
	}
	if cancel do dialog_close()
	if dialog.kind != .Brush_Maker {
		pic_free(&bm.tip)
		pic_free(&bm.tex)
	}
}
