package pangolin

import "core:fmt"
import "core:strconv"
import "core:strings"

// ---------------------------------------------------------------------------
// Favorites: a small window of the brushes, tools, macros and effects you use most
// ---------------------------------------------------------------------------
//
// It opens at the pointer (F4) or from the star in the options bar; a click, or a number key, uses a favorite and closes
// it. A brush is kept by its tool and preset name, or, when its settings were changed from the preset's, with all its
// settings. Favorites belong to the program, not to a workspace: they are kept with the preferences.

Fav_Kind :: enum u8 {
	Brush,
	Tool,
	Macro,
	Effect,
}

Favorite :: struct {
	kind:  Fav_Kind,
	tool:  Tool, // Brush, Tool
	name:  string, // the preset's, macro's or effect's name
	label: string, // shown instead, if not ""
	vals:  [dynamic]int, // Brush: its settings, if they aren't just the preset's
}

favorites: [dynamic]Favorite

FAV_MENU_MAX :: 20 // in the Brushes menu

fav_free :: proc(f: Favorite) {
	delete(f.name)
	delete(f.label)
	delete(f.vals)
}

fav_clear :: proc() {
	for f in favorites do fav_free(f)
	clear(&favorites)
}

fav_add :: proc(kind: Fav_Kind, tool: Tool, name: string, label := "", vals: []int = nil) {
	f := Favorite{kind = kind, tool = tool, name = strings.clone(name), label = strings.clone(label)}
	append(&f.vals, ..vals)
	append(&favorites, f)
}

fav_remove :: proc(i: int) {
	if i < 0 || i >= len(favorites) do return
	fav_free(favorites[i])
	ordered_remove(&favorites, i)
}

fav_find :: proc(kind: Fav_Kind, tool: Tool, name: string) -> int {
	for f, i in favorites do if f.kind == kind && f.tool == tool && f.name == name && len(f.vals) == 0 do return i
	return -1
}

fav_find_brush :: proc(t: Tool, name: string) -> int {
	return fav_find(.Brush, t, name)
}

// Adds a favorite, or takes it away if it is one.
fav_toggle :: proc(kind: Fav_Kind, tool: Tool, name: string) {
	if i := fav_find(kind, tool, name); i >= 0 {
		fav_remove(i)
		set_statusf("Removed %s from the favorites", name)
	} else {
		fav_add(kind, tool, name)
		set_statusf("Added %s to the favorites", name)
	}
	prefs_save()
}

fav_toggle_brush :: proc(t: Tool, name: string) {
	fav_toggle(.Brush, t, name)
}

// A brush was deleted.
fav_remove_brush :: proc(t: Tool, name: string) {
	for i := len(favorites) - 1; i >= 0; i -= 1 {
		f := &favorites[i]
		if f.kind == .Brush && f.tool == t && f.name == name && len(f.vals) == 0 do fav_remove(i)
	}
}

// A brush or a macro has a new name: its favorites follow.
fav_rename :: proc(kind: Fav_Kind, t: Tool, old, new: string) {
	new := strings.clone(new, context.temp_allocator)
	for &f in favorites {
		if f.kind != kind || f.tool != t || !strings.equal_fold(f.name, old) do continue
		delete(f.name)
		f.name = strings.clone(new)
	}
}

fav_rename_brush :: proc(t: Tool, old, new: string) {
	fav_rename(.Brush, t, old, new)
}

brush_exists :: proc(t: Tool, name: string) -> bool {
	_, ok := preset_value(brush_kind(t), name, brush_builtins(t))
	return ok
}

// After tool `t`'s preset list ran: if its picked preset, called `was` before, has a new name now, favorites follow.
fav_follow_preset :: proc(t: Tool, was: Name, picked: bool) {
	was := was
	old, now := name_str(&was), name_str(&brush_preset[t])
	if picked || old == now || old == "" || now == "" || brush_exists(t, old) do return
	fav_rename_brush(t, old, now)
}

// The brush in hand becomes a favorite: by its preset's name, or with its settings if they were changed.
fav_add_current :: proc() {
	t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
	name := name_str(&brush_preset[t])
	if name == ERASER_MATCH do name = "" // (that one changes with the brush: keep what it is now)
	now := brush_to_ints(brushes[t])
	b: Brush = brushes[t]
	cur: Name
	if name != "" && brush_from_preset(t, name, &b, &cur) {
		if brush_to_ints(b) == now {
			if fav_find_brush(t, name) >= 0 {
				set_statusf("%s is a favorite already", name)
				return
			}
			fav_add(.Brush, t, name)
			set_statusf("Added %s to the favorites", name)
			return
		}
	} else {
		name = ""
	}
	base := fmt.tprintf("%s %d px", name != "" ? name : TOOL_NAMES[t], brushes[t].size)
	label := base
	next: for k := 2;; k += 1 {
		for &f in favorites do if fav_label(&f) == label {
			label = fmt.tprintf("%s (%d)", base, k)
			continue next
		}
		break
	}
	fav_add(.Brush, t, name, label, now[:])
	set_statusf("Added %s to the favorites, with its settings", label)
}

fav_label :: proc(f: ^Favorite) -> string {
	if f.label != "" do return f.label
	return f.kind == .Tool ? TOOL_NAMES[f.tool] : f.name
}

fav_fx :: proc(name: string) -> (Fx, bool) {
	for def, fx in FX_DEFS do if def.name == name do return fx, true
	return {}, false
}

// A brush favorite's settings.
fav_brush :: proc(f: ^Favorite) -> (b: Brush, ok: bool) {
	if len(f.vals) > 0 do return brush_from_ints(brush_default(f.tool), f.vals[:]), true
	cur: Name
	ok = brush_from_preset(f.tool, f.name, &b, &cur)
	return
}

// Can it be used? A brush file or macro may be gone.
fav_ok :: proc(f: ^Favorite) -> bool {
	switch f.kind {
	case .Brush:
		return len(f.vals) > 0 || brush_exists(f.tool, f.name)
	case .Tool:
		return true
	case .Macro:
		return macro_find(f.name) != nil
	case .Effect:
		_, ok := fav_fx(f.name)
		return ok
	}
	return false
}

fav_run :: proc(i: int) {
	if i < 0 || i >= len(favorites) do return
	f := &favorites[i]
	if !fav_ok(f) {
		set_statusf("%s isn't there any more. Right-click it in Favorites to remove it", fav_label(f))
		return
	}
	switch f.kind {
	case .Brush:
		if len(f.vals) == 0 {
			brush_pick(f.tool, f.name)
		} else {
			if f.name != "" && brush_exists(f.tool, f.name) do macro_record_brush_preset(f.tool, f.name)
			select_tool_in_group(f.tool)
			brushes[f.tool], _ = fav_brush(f)
			name_set(&brush_preset[f.tool], f.name)
			macro_record("brush.Size", "size", fmt.tprint(brushes[f.tool].size))
			macro_record("brush.Opacity", "opacity", fmt.tprint(brushes[f.tool].opacity))
		}
		set_statusf("%s: %s", TOOL_NAMES[f.tool], fav_label(f))
	case .Tool:
		run_cmd(Cmd(int(Cmd.Tool_Brush) + int(f.tool)))
	case .Macro:
		macro_run_named(f.name)
	case .Effect:
		fx, _ := fav_fx(f.name)
		run_cmd(Cmd(int(Cmd.Fx_First) + int(fx)))
	}
}

// Prefs: favorite=kind|tool|name|label|settings --------------------------------------------------------------------

fav_prefs_write :: proc(sb: ^strings.Builder) {
	for f in favorites {
		fmt.sbprintf(sb, "favorite=%d|%d|%s|%s|", int(f.kind), int(f.tool), f.name, f.label)
		for v, i in f.vals do fmt.sbprintf(sb, "%s%d", i > 0 ? "," : "", v)
		fmt.sbprintf(sb, "\n")
	}
}

fav_prefs_read :: proc(key, val: string) -> bool {
	if key != "favorite" do return false
	p := strings.split(val, "|", context.temp_allocator)
	if len(p) != 5 do return true
	k, kok := strconv.parse_int(p[0])
	t, tok := strconv.parse_int(p[1])
	if !kok || !tok || k < 0 || k >= len(Fav_Kind) || t < 0 || t >= len(Tool) do return true
	vals := make([dynamic]int, context.temp_allocator)
	if p[4] != "" do for s in strings.split(p[4], ",", context.temp_allocator) {
		v, _ := strconv.parse_int(strings.trim_space(s))
		append(&vals, v)
	}
	kind, tool := Fav_Kind(k), Tool(t)
	if kind == .Brush && !paint_tool(tool) do return true
	if kind != .Tool && p[2] == "" && len(vals) == 0 do return true
	fav_add(kind, tool, p[2], p[3], vals[:])
	return true
}

// The window ---------------------------------------------------------------------------------------------------

@(private = "file")
FAV_COLS :: 4
@(private = "file")
FAV_ROWS :: 5
@(private = "file")
FAV_GAP :: 4

@(private = "file")
fw: struct {
	at:     [2]i32, // the top middle of the window
	opened: f64,
	scroll: i32,
	press:  int, // the tile pressed on, or -1
	from:   [2]i32,
	drag:   bool,
	menu:   int, // the tile whose menu is open
	rename: int, // the tile whose name is being typed, or -1
	buf:    Name,
	focus:  bool,
}

// Opens the window at the pointer, or under `under` (the star in the options bar).
favorites_open :: proc(under := Rect{}) {
	dialog_open(.Favorites)
	fw = {opened = ui.time, press = -1, menu = -1, rename = -1}
	fw.at = under.w > 0 ? {under.x + under.w / 2, under.y + under.h + 4} : {ui.mx, ui.my - 30}
}

@(private = "file")
FM_RENAME :: 1
@(private = "file")
FM_REMOVE :: 2
@(private = "file")
FM_FIRST :: 3

@(private = "file")
ADD_MACRO :: 1000
@(private = "file")
ADD_FX :: 2000

dlg_favorites :: proc() {
	ui.layer = 2
	n := i32(len(favorites))
	cols := clamp(n, 3, FAV_COLS)
	rows := max((n + cols - 1) / cols, 1)
	tw, th := i32(BRUSH_TILE_W + FAV_GAP), i32(BRUSH_TILE_H + FAV_GAP)
	fit := clamp((i32(ui.h) - 70) / th, 1, FAV_ROWS)
	seen := min(rows, fit)
	w := cols * tw + FAV_GAP + 8
	h := seen * th + FAV_GAP + 20 + 26
	x := clamp(fw.at.x - w / 2, 4, max(i32(ui.w) - w - 4, 4))
	y := clamp(fw.at.y, 4, max(i32(ui.h) - h - 4, 4))
	box := Rect{x, y, w, h}
	draw_shadow(f32(x), f32(y + 4), f32(w), f32(h), 7, 16, Color{0, 0, 0, 170})
	draw_rrect(f32(x), f32(y), f32(w), f32(h), 7, C_PANEL)
	draw_rrect_outline(f32(x), f32(y), f32(w), f32(h), 7, C_RING_HI)
	icon(.Star_On, x + 8, y + 5, C_ACCENT, 10)
	text(x + 22, y + 6, "Favorites", C_TEXT)
	if n > 0 do text(x + w - 8 - text_w("click or 1-9"), y + 6, "click or 1-9", C_TEXT_DIM)

	area := Rect{x + 4, y + 20, w - 8, seen * th + FAV_GAP}
	max_scroll := max((rows - seen) * th, 0)
	if ui_hover(box) do fw.scroll -= i32(wheel_for_scroll()) * th
	fw.scroll = clamp(fw.scroll, 0, max_scroll)
	run := -1
	over := -1 // the tile under the pointer
	clip_begin(area)
	for &f, i in favorites {
		tile := Rect{area.x + FAV_GAP + i32(i) % cols * tw, area.y + FAV_GAP + i32(i) / cols * th - fw.scroll, BRUSH_TILE_W, BRUSH_TILE_H}
		if tile.y + tile.h < area.y || tile.y > area.y + area.h do continue
		hover := ui_hover(tile) && in_rect(area, ui.mx, ui.my)
		if hover do over = i
		fav_tile(tile, &f, i, hover, area)
		if fw.drag && fw.press >= 0 && hover && i != fw.press {
			// where it would land
			vline(i > fw.press ? tile.x + tile.w + 1 : tile.x - 3, tile.y, tile.h, C_ACCENT)
		}
		if i < 10 && fw.rename != i do text(tile.x + tile.w - 9, tile.y + tile.h - 13, i == 9 ? "0" : fmt.tprintf("%d", i + 1), C_TEXT_OFF)
	}
	clip_end()
	if n == 0 {
		text_centered(Rect{area.x, area.y, area.w, area.h / 2 + 4}, "Nothing here yet.", C_TEXT_DIM)
		text_centered(Rect{area.x, area.y + area.h / 2 - 8, area.w, area.h / 2}, "Add the brush in your hand, or pick other things to add below.", C_TEXT_DIM)
	}
	if max_scroll > 0 {
		full := max_scroll + area.h
		bh := max(area.h * area.h / full, 12)
		draw_rrect(f32(x + w - 5), f32(area.y + fw.scroll * (area.h - bh) / max_scroll), 3, f32(bh), 1, C_RING_HI)
	}

	// click to use, drag to another place, right-click for the menu
	if over >= 0 && ui.pressed[0] && fw.rename < 0 {
		fw.press, fw.from, fw.drag = over, {ui.mx, ui.my}, false
	}
	if fw.press >= 0 {
		if abs(ui.mx - fw.from.x) + abs(ui.my - fw.from.y) > 6 do fw.drag = true
		if fw.drag do ui.cursor = .RESIZE_ALL
		if !ui.down[0] {
			if !fw.drag {
				if over == fw.press do run = over
			} else if over >= 0 && over != fw.press {
				f := favorites[fw.press]
				ordered_remove(&favorites, fw.press)
				inject_at(&favorites, over, f)
				prefs_save()
			}
			fw.press, fw.drag = -1, false
		}
	}
	mid := make_id({}, "fav-menu")
	if over >= 0 && ui.released[1] && !popup.open {
		fw.menu = over
		popup_begin(mid, Rect{ui.mx, ui.my, 1, 1}, 120)
		popup_item("Rename...", FM_RENAME, tip = "Show it under another name here. The brush, tool or macro keeps its own.")
		popup_item("Move to the Front", FM_FIRST, enabled = over > 0, tip = "Make it the first favorite, on the 1 key. You can also drag favorites to where you want them.")
		popup_sep()
		popup_item("Remove from Favorites", FM_REMOVE, tip = "Take it out of this list. Nothing is deleted.")
	}
	if ui.popup_result_id == mid {
		ui.popup_result_id = 0
		if fw.menu >= 0 && fw.menu < len(favorites) {
			switch ui.popup_result_val {
			case FM_RENAME:
				fw.rename, fw.focus = fw.menu, true
				name_set(&fw.buf, fav_label(&favorites[fw.menu]))
			case FM_REMOVE:
				fav_remove(fw.menu)
				prefs_save()
			case FM_FIRST:
				f := favorites[fw.menu]
				ordered_remove(&favorites, fw.menu)
				inject_at(&favorites, 0, f)
				prefs_save()
			}
		}
	}

	// adding
	by := y + h - 22
	t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
	if button(Rect{x + 6, by, 110, 16}, "Add Current Brush", {"Add Current Brush", "Add the brush in your hand: its preset, or if you changed its settings, all of them as they are now."}) {
		fav_add_current()
		prefs_save()
	}
	add_r := Rect{x + 120, by, 42, 16}
	aid := make_id({}, "fav-add")
	if button(add_r, "Add...", {"Add", "Add a tool, a macro or an effect. Other brushes are added from the Brush Library, with the star on each."}) {
		popup_begin(aid, add_r)
		popup_grid(5)
		popup_column("Tools")
		popup_tools_by_kind(proc(t: Tool, _: rawptr) -> bool {return fav_find(.Tool, t, "") < 0}, nil)
		any := false
		for m in macro_lib do if !macro_is_layer_effect(m) && fav_find(.Macro, {}, m.name) < 0 do any = true
		if any {
			popup_column("Macros")
			for m, i in macro_lib do if !macro_is_layer_effect(m) && fav_find(.Macro, {}, m.name) < 0 do popup_item_half(m.name, ADD_MACRO + i)
		}
		popup_column("Adjustments and filters")
		for def, fx in FX_DEFS do if fav_find(.Effect, {}, def.name) < 0 do popup_item_half(def.name, ADD_FX + int(fx))
	}
	if ui.popup_result_id == aid {
		ui.popup_result_id = 0
		switch v := ui.popup_result_val; {
		case v >= ADD_FX:
			fav_add(.Effect, {}, FX_DEFS[Fx(v - ADD_FX)].name)
		case v >= ADD_MACRO:
			if v - ADD_MACRO < len(macro_lib) do fav_add(.Macro, {}, macro_lib[v - ADD_MACRO].name)
		case:
			fav_add(.Tool, Tool(v), "")
		}
		prefs_save()
	}
	if button(Rect{x + 166, by, 60, 16}, "Library...", cmd_tip("Brush Library", .Brush_Library)) {
		run_cmd(.Brush_Library)
		return
	}

	// a number key uses a favorite; F4 or Esc, or a click outside, closes the window
	if popup.open || ui.time == fw.opened do return
	if fw.rename < 0 && ui.focus_id == 0 {
		for k in 0 ..< 10 do if IsKeyPressed(KeyboardKey(int(KeyboardKey.ZERO) + k)) do run = k == 0 ? 9 : k - 1
		if IsKeyPressed(.ESCAPE) || IsKeyPressed(.F4) {
			dialog_close()
			return
		}
	}
	if run >= 0 && run < len(favorites) {
		dialog_close() // (first: an effect opens its own window)
		fav_run(run)
		return
	}
	if (ui.pressed[0] || ui.pressed[1]) && !in_rect(box, ui.mx, ui.my) && ui.layer == ui.input_layer do dialog_close()
	_ = t
}

@(private = "file")
fav_tile :: proc(tile: Rect, f: ^Favorite, i: int, hover: bool, area: Rect) {
	label := fav_label(f)
	ok := fav_ok(f)
	USE :: "Click to use it. Drag it to another place, or right-click to rename or remove it."
	key := fmt.tprintf("fav:%d", i)
	b: Brush
	if f.kind == .Brush && ok do b, ok = fav_brush(f)
	if f.kind == .Brush && ok {
		picked := cur_tool == f.tool && brush_to_ints(brushes[f.tool]) == brush_to_ints(b)
		brush_tile(tile, key, f.tool, b, fw.rename == i ? "" : label, picked, {fmt.tprintf("%s: %s", TOOL_NAMES[f.tool], label), USE}, area, keep = 9)
	} else {
		draw_rrect(f32(tile.x), f32(tile.y), f32(tile.w), f32(tile.h), RADIUS, hover ? C_HOVER : C_PANEL_LT)
		draw_rrect_outline(f32(tile.x), f32(tile.y), f32(tile.w), f32(tile.h), RADIUS, C_RING)
		pic := Rect{tile.x + 3, tile.y + 3, tile.w - 6, tile.h - 19}
		ic: Icon
		what: string
		switch f.kind {
		case .Brush:
			ic, what = TOOL_ICONS[f.tool], "This brush isn't there any more: its preset or its brush file was removed."
		case .Tool:
			ic, what = TOOL_ICONS[f.tool], TOOL_HELP[f.tool]
		case .Macro:
			ic, what = .Node_Graph, ok ? "Runs this macro on the painting." : "This macro isn't there any more."
		case .Effect:
			fx, _ := fav_fx(f.name)
			ic, what = .Onion, ok ? FX_DEFS[fx].help : "This effect isn't there any more."
		}
		icon_centered(ic, pic, ok ? (hover ? WHITE : C_TEXT) : C_TEXT_OFF, 24)
		if fw.rename != i do text_clipped(Rect{tile.x + 5, tile.y + tile.h - 15, tile.w - 16, 14}, label, !ok ? C_TEXT_OFF : hover ? C_TEXT : C_TEXT_DIM)
		if hover do tooltip_hover(make_id({}, key), {label, fmt.tprintf("%s %s", what, USE)})
	}
	if fw.rename == i {
		r := Rect{tile.x + 3, tile.y + tile.h - 16, tile.w - 6, 14}
		id := make_id({}, "fav-rename")
		if fw.focus {
			fw.focus = false
			ui.focus_id, ui.sel_all, ui.caret = id, true, fw.buf.n
			caret_show()
		}
		sub, blur, cancel := edit_core(&fw.buf, r, id)
		if sub || cancel do slider_type_eat_keys()
		if sub || blur {
			name := palette_clean_name(name_str(&fw.buf))
			plain := f.kind == .Tool ? TOOL_NAMES[f.tool] : f.name
			delete(f.label)
			// (a brush with its own settings always has a label: its preset's name would say too little)
			f.label = strings.clone(name == plain && len(f.vals) == 0 ? "" : name)
			prefs_save()
		}
		if sub || blur || cancel {
			fw.rename = -1
			ui.focus_id = 0
		}
		draw_edit_box(r, &fw.buf, fw.rename == i)
	}
}
