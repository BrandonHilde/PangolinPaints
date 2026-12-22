package pangolin

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

// Headless tests: `PangolinPaints --selftest`. Returns the number of failures.

@(private = "file")
fails: int

@(private = "file")
check :: proc(cond: bool, what: string, loc := #caller_location) {
	if !cond {
		fails += 1
		fmt.printf("FAIL %s (line %d)\n", what, loc.line)
	}
}

@(private = "file")
px :: proc(d: ^Doc, l, x, y: int) -> Color {
	return tiles_get(&d.layers[l].pix, x, y, {})
}

@(private = "file")
paint_line :: proc(t: Tool, col: Color, a, b: Vec2, steps := 40) {
	if !stroke_begin(t, a, col) do return
	for i in 1 ..= steps {
		stroke_move(a + (b - a) * (f32(i) / f32(steps)))
	}
	// let the stabiliser catch up
	for _ in 0 ..< 30 {
		stroke_move(b)
	}
	stroke_end()
}

@(private = "file")
fresh :: proc(w, h: int, fill: Color) -> ^Doc {
	d := doc_new_filled(w, h, "test", fill)
	append(&docs, d)
	doc = d
	return d
}

selftest :: proc() -> int {
	brush_init()
	fails = 0
	red := Color{220, 30, 30, 255}
	blue := Color{30, 60, 220, 255}
	white := Color{255, 255, 255, 255}

	// --- saveable presets ---------------------------------------------------
	{
		brushes0, names0 := brushes, brush_preset
		n0 := len(user_presets)
		ODD :: "Odd, name/with:seps=%"
		bp := brush_default(.Brush)
		bp.size, bp.hardness = 33, 12
		bv := brush_to_ints(bp)
		preset_store(brush_kind(.Brush), ODD, bv[:])
		preset_store("text", "Title", {72, 1, 120, 5}, "Alice")
		sb := strings.builder_make(context.temp_allocator)
		files_prefs_write(&sb)
		for len(user_presets) > n0 do preset_remove(len(user_presets) - 1)
		lines := strings.to_string(sb)
		for line in strings.split_lines_iterator(&lines) {
			k, _, v := strings.partition(line, "=")
			preset_prefs_read(k, v)
		}
		check(len(user_presets) == n0 + 2, "the user's presets are saved with the preferences and read back")
		tb: Brush
		cur: Name
		check(brush_from_preset(.Brush, ODD, &tb, &cur) && tb.size == 33 && tb.hardness == 12 && name_str(&cur) == ODD, "a saved brush preset gives back its brush")
		check(brush_from_preset(.Brush, "Pencil", &tb, &cur) && tb.size == 3 && name_str(&cur) == "Pencil", "built-in presets are found by name")
		check(!brush_from_preset(.Oil, ODD, &tb, &cur), "a brush preset belongs to its tool")
		tv, tok := preset_value("text", "Title", nil)
		check(tok && len(tv.vals) == 4 && tv.vals[0] == 72 && tv.text == "Alice", "a preset keeps its text (the font)")
		check(preset_same({vals = {72, 1}}, {72, 1, 120, 5}, "") && !preset_same({vals = {72, 2}}, {72, 1, 120, 5}, ""), "a preset with fewer values matches on the ones it has")

		// groups keep their tools' preset names; older groups kept an index into the built-in presets
		tool_groups_clear()
		g: Tool_Group
		append(&g.tools, Tool.Brush)
		g.own_brushes, g.has_own = brushes, true
		g.own_brushes[.Brush] = bp
		name_set(&g.own_preset[.Brush], ODD)
		append(&tool_groups, g)
		saved := strings.clone(tool_groups_serialize(), context.temp_allocator)
		tool_groups_parse(saved)
		check(len(tool_groups) == 1 && name_str(&tool_groups[0].own_preset[.Brush]) == ODD && tool_groups[0].own_brushes[.Brush].size == 33, "a group's preset name survives the separators in its line")
		tool_groups_parse("49:0:::0:Paint:0/2/40/100/100/80/8")
		check(len(tool_groups) == 1 && name_str(&tool_groups[0].own_preset[.Brush]) == presets[2].name, "group preferences from before saved presets still load")
		// groups saved before Watercolor and Blend existed get them, beside their relatives, and only once
		check(workspace_apply_text("ppws=1\ngroups=0:3,2:::1:Pen::;49:0,1,2,3:::0:Paint:"), "a workspace from 0.9.0-beta loads")
		check(slice.equal(tool_groups[1].tools[:], []Tool{.Brush, .Oil, .Watercolor, .Smudge, .Blender, .Eraser}), "tools newer than a saved toolbar are added beside their relatives")
		check(len(tool_groups[0].tools) == 2, "the pen eraser's group is left as it was")
		again := strings.clone(workspace_text(), context.temp_allocator)
		check(workspace_apply_text(again) && len(tool_groups[1].tools) == 6, "loading it again doesn't add them twice")
		ordered_remove(&tool_groups[1].tools, 2)
		again = strings.clone(workspace_text(), context.temp_allocator)
		check(workspace_apply_text(again) && !tool_group_has(&tool_groups[1], .Watercolor), "a new tool taken out of the toolbar stays out")
		check(workspace_apply_text("groups=49:7,8:::0:Fill:") && len(tool_groups) == 1 && len(tool_groups[0].tools) == 2, "a toolbar with none of their relatives is left alone")
		check(workspace_apply_line("preset_0", "1") && name_str(&brush_preset[.Brush]) == presets[1].name, "workspaces from before saved presets still load")
		check(workspace_apply_line("brush_preset_0", ODD) && brushes[.Brush].size == 33 && name_str(&brush_preset[.Brush]) == ODD, "workspaces pick a tool's preset by name")

		st := Fx_State{fx = .Unsharp_Mask}
		fx_preset_apply(&st, {150, 30, 4, 0, 0})
		fv := fx_preset_vals(&st)
		check(st.v[0] == 150 && len(fv) == 5 && fv[1] == 30, "an effect's settings go into a preset and back")

		// Smart Select: the numbers and the three curves
		so := SMART_DEFAULT
		so.tolerance, so.edges, so.edge_mode = 90, true, .Snap
		smart_curve_set(&so.curves[.Light], "0,40 128,200 255,90")
		sov, sot := smart_preset_vals(&so)
		preset_store("smart-select", "Fur", sov, sot)
		got := SMART_DEFAULT
		spv, spok := preset_value("smart-select", "Fur", smart_builtins())
		smart_preset_apply(&got, spv.vals, spv.text)
		check(spok && got.tolerance == 90 && got.edges && got.edge_mode == .Snap && macro_curve_text(smart_curve_of(&got, .Light)) == "0,40 128,200 255,90", "a Smart Select preset keeps its settings and curves")
		check(macro_curve_text(smart_curve_of(&got, .Falloff)) == SMART_CURVE_DEFAULTS[.Falloff], "the curves it didn't change stay as they were")
		dv, dt := smart_preset_vals(&got)
		check(preset_same(spv, dv, dt), "a picked Smart Select preset matches the settings it set")

		for len(user_presets) > n0 do preset_remove(len(user_presets) - 1)
		tool_groups_default()
		brushes, brush_preset = brushes0, names0
	}

	// --- UI scale -----------------------------------------------------------
	{
		check(ui_scale_auto(1366, 768) == 100, "auto scale on a small laptop")
		check(ui_scale_auto(1920, 1080) == 150, "a 1080p display gets 150%")
		check(ui_scale_auto(2560, 1440) == 200 && ui_scale_auto(3840, 2160) == 300, "larger displays get more")
		check(ui_scale_auto(15360, 8640) == UI_SCALE_MAX, "auto stops at the end of the slider")
		check(ui_scale_auto(1080, 1920) == 100, "auto scale on a portrait monitor goes by its width")
		check(ui_scale_auto(1920, 1080, 2) == 200, "the system's display scale is a lower limit")
		ui_scale_arg, ui_scale_pref = 350, 125
		check(ui_scale_wanted() == 350, "--scale beats the saved scale")
		ui_scale_arg = 0
		check(ui_scale_wanted() == 125, "a chosen scale beats auto, whatever the window")
		ui_scale_pref = 0
		check(ui_scale_parse(0) == 0, "stored auto")
		check(ui_scale_parse(2) == 200, "stored multiple from older versions")
		check(ui_scale_parse(125) == 125, "stored percent")
		check(ui_scale_parse(9000) == UI_SCALE_MAX, "stored scale clamped")
	}

	// --- layer groups -------------------------------------------------------------------
	{
		d := fresh(4, 1, white)
		doc_add_layer(d)
		tiles_set(&d.layers[1].pix, 0, 0, red, {})
		tiles_set(&d.layers[1].pix, 1, 0, red, {})
		doc_add_layer(d)
		for x in 0 ..< 4 do tiles_set(&d.layers[2].pix, x, 0, white, {})
		d.layers[2].blend = .Difference
		name_set(&d.layers[1].name, "Red")
		name_set(&d.layers[2].name, "Diff")
		named :: proc(d: ^Doc, i: int) -> string {return name_str(&d.layers[i].name)}

		// Group Layer, then a layer dragged into the group, then moved down within it
		doc_group_wrap(d)
		check(d.active_layer == 3 && d.layers[3].is_group && d.layers[2].parent == d.layers[3].uid && d.layers[1].parent == 0, "Group Layer puts the active layer in a new group")
		check(doc_move_to(d, 1, 3, .Into), "a layer moves into a group")
		check(named(d, 1) == "Diff" && named(d, 2) == "Red" && d.layers[2].parent == d.layers[3].uid, "a layer moved into a group goes to its top")
		d.active_layer = 2
		check(doc_move_layer(d, -1) && named(d, 1) == "Red" && named(d, 2) == "Diff", "Move Down moves a layer down within its group")
		check(layer_depth(d.layers[:], 1) == 1 && layer_span_start(d.layers[:], 3) == 1 && layer_in_group(d.layers[:], 2, 3), "what is in a group sits just below it")
		check(!doc_move_to(d, 3, 2, .Above), "a group can't go inside itself")

		// compositing
		fl := doc_flat(d, context.temp_allocator)
		check(fl[0] == Color{35, 225, 225, 255} && fl[2] == Color{0, 0, 0, 255}, "a pass-through group's layers blend straight into what is below")
		d.layers[3].pass_through = false
		doc_touch_all(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[2] != Color{0, 0, 0, 255}, "a group that isn't pass-through combines its layers first")
		d.layers[3].pass_through = true
		d.layers[3].visible = false
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] == white && fl[2] == white, "hiding a group hides what is in it")
		check(layer_hidden(d.layers[:], 1) && d.layers[1].visible, "a layer in a hidden group shows as hidden")
		d.layers[3].visible = true
		d.layers[3].opacity = 0
		fl = doc_flat(d, context.temp_allocator)
		check(fl[2] == white, "a group's opacity applies to what is in it")
		d.layers[3].opacity = 255
		gf := layer_flat(d, &d.layers[3])
		check(gf[0].a == 255 && gf[3].a > 0, "exporting a group gives what it shows")

		// a group is not painted on, and nothing merges into one
		d.active_layer = 3
		check(!can_edit(), "a group can't be painted on")
		d.active_layer = 1
		check(layer_merge_target(d) < 0, "the bottom layer of a group has nothing in its group to merge into")

		// moving out of a group at its top
		d.active_layer = 2
		check(doc_move_layer(d, 1) && named(d, 3) == "Diff" && d.layers[3].parent == 0 && d.layers[2].is_group, "Move Up at the top of a group moves the layer out, above it")
		check(doc_move_layer(d, -1) && named(d, 1) == "Diff" && d.layers[1].parent == 0, "Move Down past a group goes below all of it")

		// saved and loaded
		check(doc_move_to(d, 1, 3, .Into), "back into the group")
		d.layers[3].collapsed = true
		data := project_encode(d)
		d2, ok2 := project_decode(data)
		check(ok2 && len(d2.layers) == 4 && d2.layers[3].is_group && d2.layers[3].collapsed && d2.layers[3].pass_through && d2.layers[1].parent == d2.layers[3].uid && d2.layers[2].parent == d2.layers[3].uid, "groups are saved in the project file")
		if ok2 do doc_destroy(d2)
		d.layers[3].collapsed = false

		// copy, delete, take apart, merge
		d.active_layer = 3
		doc_dup_layer(d)
		check(len(d.layers) == 7 && d.active_layer == 6 && d.layers[6].is_group && d.layers[4].parent == d.layers[6].uid && d.layers[6].uid != d.layers[3].uid, "Duplicate copies a group with what is in it")
		check(doc_delete_layer(d) && len(d.layers) == 4, "Delete removes a group with what is in it")
		d.active_layer = 3
		check(doc_ungroup(d) && len(d.layers) == 3 && d.layers[1].parent == 0 && d.layers[2].parent == 0, "Ungroup leaves the layers where they were")
		d.active_layer = 2
		doc_group_wrap(d)
		d.active_layer = 1
		check(doc_move_to(d, 1, 3, .Into), "into the new group")
		before := doc_flat(d, context.temp_allocator)
		d.active_layer = 3
		d.layers[3].pass_through = false
		before = doc_flat(d, context.temp_allocator)
		check(doc_merge_down(d) && len(d.layers) == 2 && !d.layers[1].is_group, "Merge Group turns a group into one layer")
		after := doc_flat(d, context.temp_allocator)
		check(after[0] == before[0] && after[2] == before[2], "a merged group looks as it did")
	}

	// --- live layer effects -------------------------------------------------------------
	{
		d := fresh(4, 1, white)
		doc_add_layer(d)
		paint := Color{200, 100, 50, 255}
		for x in 0 ..< 4 do tiles_set(&d.layers[1].pix, x, 0, paint, {})
		doc_touch_all(d)
		mk :: proc(name, kind: string, args: ..string) -> ^Macro {
			m := macro_new(name)
			macro_set_arg(m, macro_node(m, macro_start(m)), "trigger", "On Paint") // a layer effect
			n := macro_add_node(m, kind, 200, 0)
			for i := 0; i + 1 < len(args); i += 2 do macro_set_arg(m, n, args[i], args[i + 1])
			macro_link(m, macro_start(m), n.id)
			return m
		}
		append(&macro_lib, mk("Fx invert", "fx.Invert"), mk("Fx soft", "layer.Blend", "blend", "Soft Light"), mk("Fx export", "file.Export", "path", "C:/nowhere/x.png"))
		uid := d.layers[1].uid
		check(layer_fx_add(d, "Fx invert") && d.layers[1].fx_n == 1, "a macro is added to a layer as an effect")
		fx_update(d)
		fl := doc_flat(d, context.temp_allocator)
		check(fl[0] == Color{55, 155, 205, 255}, "the effect shows on the canvas")
		check(px(d, 1, 0, 0) == paint, "the layer's own pixels stay as they are")
		d.layers[1].fx[0].on = false
		doc_touch_all(d)
		fx_update(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] == paint, "an effect switched off shows the layer as it is")
		d.layers[1].fx[0].on = true
		tiles_set(&d.layers[1].pix, 2, 0, red, {})
		doc_touch(d, doc_box(d))
		fx_update(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] == Color{55, 155, 205, 255} && fl[2] == Color{35, 225, 225, 255}, "the effect follows changes to the layer")
		check(layer_fx_add(d, "Fx soft"), "a second effect")
		fx_update(d)
		fc := d.fx_cache[Fx_Key{uid, d.active_frame}]
		check(fc.ok && fc.blend == .Soft_Light, "an effect can set the layer's blend mode")
		check(d.layers[1].blend == .Normal, "the layer's own blend mode stays as it is")
		check(layer_fx_add(d, "Fx export"), "a third")
		fx_update(d)
		fc = d.fx_cache[Fx_Key{uid, d.active_frame}]
		check(!fc.ok && strings.contains(name_str(&fc.err), "layer effect"), "steps that reach outside the layer are refused in an effect")
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] == paint, "effects that can't run leave the layer as it is")
		layer_fx_remove(d, 2)
		fx_update(d)
		check(d.fx_cache[Fx_Key{uid, d.active_frame}].ok, "the effects run again without it")
		// a macro longer than 255 bytes is saved whole
		long := macro_find("Fx soft")
		macro_set_arg(long, macro_node(long, macro_start(long)), "note", strings.repeat("n", 300, context.temp_allocator))
		data := project_encode(d)
		check(len(macro_to_text(long)) > 300 && strings.contains(string(data), macro_to_text(long)), "an effect's macro is saved whole, however long")
		d2, ok2 := project_decode(data)
		check(ok2 && d2.layers[1].fx_n == 2 && name_str(&d2.layers[1].fx[0].name) == "Fx invert" && d2.layers[1].fx[0].on, "effects are saved with the painting")
		if ok2 do doc_destroy(d2)
		d.active_layer = 1
		check(layer_fx_apply(d) && d.layers[1].fx_n == 0 && px(d, 1, 0, 0) == Color{55, 155, 205, 255} && d.layers[1].blend == .Soft_Light, "Apply Effects makes them part of the layer")
		fx_update(d)
		check(len(d.fx_cache) == 0, "a layer with no effects keeps nothing for them")
		check(!fx_step_allowed("file.Export") && !fx_step_allowed("cmd.Tool_Brush") && fx_step_allowed("fx.Gaussian_Blur") && fx_step_allowed("layer.Blend"), "which steps an effect may use")
		macros_clear()
	}

	// --- layers have ids, so their effects' results are kept (not worked out again every frame) ----------
	{
		d := doc_new_painting(8, 4, "ids", Color{255, 255, 255, 255})
		append(&docs, d)
		doc = d
		check(len(d.layers) == 2 && d.layers[0].uid != 0 && d.layers[1].uid != 0 && d.layers[0].uid != d.layers[1].uid, "a new painting's layers each have their own id")
		m := macro_new("Ids invert")
		macro_set_arg(m, macro_node(m, macro_start(m)), "trigger", "On Paint")
		n := macro_add_node(m, "fx.Invert", 200, 0)
		macro_link(m, macro_start(m), n.id)
		append(&macro_lib, m)
		d.layers[1].uid = 0 // as a layer from somewhere that gives none
		tiles_set(&d.layers[1].pix, 0, 0, Color{200, 100, 50, 255}, {})
		d.active_layer = 1
		layer_fx_add(d, "Ids invert")
		fx_update(d)
		uid := d.layers[1].uid
		c, has := d.fx_cache[Fx_Key{uid, d.active_frame}]
		check(uid != 0 && has && c.ok, "a layer with an effect but no id gets one, and keeps its effect's result")
		ran := c.ran_at
		for _ in 0 ..< 3 do fx_update(d)
		c2, has2 := d.fx_cache[Fx_Key{uid, d.active_frame}]
		check(has2 && c2.ran_at == ran, "and its effect isn't worked out again while nothing changes")
		macros_clear()
	}

	// --- Develop nodes: curves, exposure, tone curve, HSL, and where each applies ------------------
	{
		// curves: read and written as text, and the line drawn is the line applied
		cs := Macro_Setting{key = "c", name = "C", type = .Curve, def = {text = MACRO_CURVE_DEFAULT}}
		cv, cok := macro_value_parse(&cs, " 255,255  0,0 128,200 ")
		check(cok && cv.text == "0,0 128,200 255,255", "a curve's points are read left to right")
		check(macro_value_text(&cs, cv) == "0,0 128,200 255,255", "a curve is written as it was read")
		_, bad1 := macro_value_parse(&cs, "0,0")
		_, bad2 := macro_value_parse(&cs, "0,0 x,4")
		check(!bad1 && !bad2, "a curve needs two points or more, each x,y")
		ident := macro_curve_value_lut({text = "0,0 255,255"})
		check(abs(ident[0]) < 0.01 && abs(ident[128] - 128) < 0.01 && abs(ident[255] - 255) < 0.01, "a straight diagonal changes nothing")
		up := macro_curve_value_lut(cv)
		check(abs(up[128] - 200) < 0.5 && up[64] > 64 && up[200] < 255, "a curve passes through its points")
		steep := macro_curve_value_lut({text = "0,0 100,255 255,255"})
		mono := true
		for i in 1 ..< 256 do if steep[i] < steep[i - 1] - 0.001 || steep[i] > 255 do mono = false
		check(mono, "a curve never bulges past its points")
		check(abs(dev_band_weight(0, 0) - 1) < 0.001 && abs(dev_band_weight(45, 1) + dev_band_weight(45, 2) - 1) < 0.001 && dev_band_weight(200, 0) == 0, "color ranges fade into their neighbours and add up to 1")

		io := macro_new("Dev io")
		tn := macro_add_node(io, "dev.Tone_Curve", 200, 0)
		macro_set_arg(io, tn, "curve", "0,0 90,140 255,255")
		t1 := strings.clone(macro_to_text(io), context.temp_allocator)
		io2, iok := macro_from_text(t1)
		check(iok && macro_to_text(io2) == t1, "a curve setting reads back from the macro file as it was written")
		if iok do macro_free(io2)
		macro_free(io)

		mk :: proc(name, kind: string, args: ..string) -> ^Macro {
			m := macro_new(name)
			macro_set_arg(m, macro_node(m, macro_start(m)), "trigger", "On Paint")
			n := macro_add_node(m, kind, 200, 0)
			for i := 0; i + 1 < len(args); i += 2 do macro_set_arg(m, n, args[i], args[i + 1])
			macro_link(m, macro_start(m), n.id)
			append(&macro_lib, m)
			return m
		}
		gray := Color{100, 100, 100, 255}
		dark := Color{30, 30, 30, 255}
		light := Color{220, 220, 220, 255}
		// a painting with gray, dark, light, red and blue on layer 1, and that layer's effect `name`
		effect_on :: proc(name: string, cols: []Color) -> (^Doc, []Color) {
			d := fresh(len(cols), 1, Color{255, 255, 255, 255})
			doc_add_layer(d)
			for c, x in cols do tiles_set(&d.layers[1].pix, x, 0, c, {})
			doc_touch_all(d)
			d.active_layer = 1
			layer_fx_add(d, name)
			fx_update(d)
			return d, doc_flat(d, context.temp_allocator)
		}
		cols := []Color{gray, dark, light, red, blue}

		mk("Dev bright", "dev.Exposure", "exposure", "1")
		d, fl := effect_on("Dev bright", cols)
		check(fl[0].r > 125 && fl[0].r < 150 && fl[0].r == fl[0].g && fl[1].r > dark.r && fl[2].r > light.r, "Exposure +1 stop brightens every tone, keeping grays gray")
		check(px(d, 1, 0, 0) == gray, "a Develop effect leaves the layer's own pixels as they are")
		check(d.fx_cache[Fx_Key{d.layers[1].uid, 0}].below == false, "an effect on the layer itself doesn't read under it")

		mk("Dev contrast", "dev.Exposure", "contrast", "60")
		_, fl = effect_on("Dev contrast", cols)
		check(fl[1].r < dark.r && fl[2].r > light.r, "Contrast makes darks darker and lights lighter")

		mk("Dev shadows", "dev.Exposure", "shadows", "100")
		_, fl = effect_on("Dev shadows", cols)
		check(fl[1].r > dark.r + 10 && abs(int(fl[2].r) - int(light.r)) < 12, "Shadows lifts the darks and barely touches the lights")

		mk("Dev darks only", "dev.Exposure", "exposure", "1", "apply", "Curve", "where", "0,255 100,255 110,0 255,0")
		_, fl = effect_on("Dev darks only", cols)
		check(fl[1].r > dark.r && fl[2] == light, "Apply by Curve: only the tones the curve picks change")
		mk("Dev lights only", "dev.Exposure", "exposure", "1", "apply", "Curve", "where", "0,255 100,255 110,0 255,0", "invert", "1")
		_, fl = effect_on("Dev lights only", cols)
		check(fl[1] == dark && fl[2].r > light.r, "Invert swaps the tones a curve picks")
		mk("Dev half", "dev.Exposure", "exposure", "1", "amount", "50")
		_, fl = effect_on("Dev half", cols)
		check(fl[0].r > gray.r && fl[0].r < 125, "Amount fades the change")
		mk("Dev show", "dev.Exposure", "exposure", "1", "show_mask", "1")
		_, fl = effect_on("Dev show", cols)
		check(int(fl[0].r) > int(fl[0].g) + 60 && fl[0].g < gray.g, "Show mask paints where the node works red, instead of changing it")

		mk("Dev invert curve", "dev.Tone_Curve", "curve", "0,255 255,0")
		_, fl = effect_on("Dev invert curve", cols)
		check(fl[0] == Color{155, 155, 155, 255}, "a Tone Curve from white down to black inverts the tones")
		mk("Dev red curve", "dev.Tone_Curve", "channel", "Red", "curve", "0,0 128,200 255,255")
		_, fl = effect_on("Dev red curve", cols)
		check(fl[0].r > gray.r && fl[0].g == gray.g && fl[0].b == gray.b, "a Tone Curve on Red changes only red")
		mk("Dev lum curve", "dev.Tone_Curve", "channel", "Luminosity", "curve", "0,0 128,200 255,255")
		_, fl = effect_on("Dev lum curve", cols)
		check(fl[3].r > red.r && fl[3].g < fl[3].r / 3, "a Tone Curve on Luminosity brightens and keeps the color")

		mk("Dev no blue", "dev.HSL", "colors", "Blues", "saturation", "-100")
		_, fl = effect_on("Dev no blue", cols)
		check(int(fl[4].b) - int(fl[4].r) < (int(blue.b) - int(blue.r)) / 8 && fl[3] == red && fl[0] == gray, "HSL on Blues takes (nearly all) the color out of blue, and leaves red and gray alone")
		mk("Dev turn", "dev.HSL", "hue", "180")
		_, fl = effect_on("Dev turn", cols)
		check(fl[3].g > fl[3].r && fl[3].b > fl[3].r, "HSL on All turns red around to cyan")

		// the same color ranges and tone moves in the Adjust menu
		mk("Hue no blue", "fx.Hue_Saturation", "colors", "Blues", "saturation", "-100")
		_, fl = effect_on("Hue no blue", cols)
		check(int(fl[4].b) - int(fl[4].r) < (int(blue.b) - int(blue.r)) / 8 && fl[3] == red && fl[0] == gray, "Hue / Saturation on Blues takes the color out of blue, and leaves red and gray alone")
		{
			out := make([]Color, len(cols), context.temp_allocator)
			st := Fx_State{fx = .Hue_Saturation}
			st.v[0] = 180
			fx_run(.Hue_Saturation, &st, cols, out, len(cols), 1)
			check(out[3].g > out[3].r && out[4].r > out[4].b, "Hue / Saturation on All still turns every color")
			st = Fx_State{fx = .Shadows_Highlights}
			st.v[0] = 100
			fx_run(.Shadows_Highlights, &st, cols, out, len(cols), 1)
			check(out[1].r > dark.r + 10 && abs(int(out[2].r) - int(light.r)) < 12 && out[1].r == out[1].g, "Shadows lifts the darks, barely touches the lights, and keeps grays gray")
			st.v[0], st.v[1] = 0, -100
			fx_run(.Shadows_Highlights, &st, cols, out, len(cols), 1)
			check(out[2].r < light.r - 10 && abs(int(out[1].r) - int(dark.r)) < 8, "Highlights darkens the lights and leaves the darks alone")
		}

		// Layer pixels: the layer is a mask, and the picture under it is what changes
		mk("Dev paint bright", "dev.Exposure", "exposure", "1", "apply", "Layer pixels")
		check(macro_reads_below(macro_find("Dev paint bright")) && !macro_reads_below(macro_find("Dev bright")), "which effects read the picture under their layer")
		d = fresh(3, 1, gray)
		doc_add_layer(d)
		tiles_set(&d.layers[1].pix, 0, 0, blue, {})
		tiles_set(&d.layers[1].pix, 1, 0, Color{30, 60, 220, 128}, {})
		doc_touch_all(d)
		d.active_layer = 1
		layer_fx_add(d, "Dev paint bright")
		fx_update(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0].r > 125 && fl[0].r == fl[0].b, "Layer pixels: where the layer is painted, the picture under it changes, and the paint doesn't show")
		check(fl[1].r > gray.r && fl[1].r < fl[0].r, "Layer pixels: half-opaque paint changes it half way")
		check(fl[2] == gray, "Layer pixels: where the layer is empty, the picture under it shows as it is")
		check(d.fx_cache[Fx_Key{d.layers[1].uid, 0}].below, "an effect on Layer pixels reads under its layer")
		before := fl[0]
		d.active_layer = 0
		tiles_set(&d.layers[0].pix, 0, 0, dark, {})
		doc_touch(d, doc_box(d))
		fx_update(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] != before && fl[0].r > dark.r && fl[0].r < before.r, "Layer pixels follows changes to the layers under it")
		adjusted := fl[0]
		stroke_begin(.Brush, {0, 0}, red)
		stroke_move({1, 0})
		mid := doc_flat(d, context.temp_allocator)
		check(mid[0] == px(d, 0, 0, 0) && mid[0] != adjusted, "painting under a Layer pixels layer shows the paint as it goes down")
		stroke_end()
		fx_update(d)
		fl = doc_flat(d, context.temp_allocator)
		check(fl[0] != px(d, 0, 0, 0) && fl[0].r > px(d, 0, 0, 0).r, "and the adjustment catches up when the stroke ends")
		d.active_layer = 1
		check(layer_fx_apply(d) && px(d, 1, 0, 0) == fl[0] && px(d, 1, 2, 0).a == 0, "Apply Effects keeps the adjusted picture where it was painted, and nothing elsewhere")
		fx_update(d)
		after := doc_flat(d, context.temp_allocator)
		check(after[0] == fl[0] && after[2] == px(d, 0, 2, 0), "the painting looks the same once the effect is applied")

		// outside a layer effect there is no layer to paint the mask on
		direct := macro_find("Dev paint bright")
		rok, rmsg, _ := macro_run(direct)
		check(!rok && strings.contains(rmsg, "layer effect"), "Layer pixels says why it can't run outside a layer effect")
		macros_clear()
	}

	// --- macros in the blend list; effects on every frame and on groups; out of a group --------
	{
		d := fresh(4, 1, white)
		doc_add_layer(d)
		paint := Color{200, 100, 50, 255}
		inv_paint := Color{55, 155, 205, 255}
		for x in 0 ..< 4 do tiles_set(&d.layers[1].pix, x, 0, paint, {})
		doc_touch_all(d)
		m := macro_new("Fx invert")
		macro_set_arg(m, macro_node(m, macro_start(m)), "trigger", "On Paint")
		n := macro_add_node(m, "fx.Invert", 200, 0)
		macro_link(m, macro_start(m), n.id)
		append(&macro_lib, m)
		names := layer_mode_names(&d.layers[1])
		check(len(names) == len(Blend) + 1 && names[len(names) - 1] == "Macro: Fx invert", "the blend list offers the macros after the blend modes")
		layer_mode_set(&d.layers[1], len(Blend))
		check(d.layers[1].fx_n == 1 && name_str(&d.layers[1].fx[0].name) == "Fx invert" && layer_mode_current(&d.layers[1]) == len(Blend), "picking a macro in the blend list makes it the layer's effect")
		check(layer_mode_text(&d.layers[1]) == "Fx invert", "the layer shows the macro as its mode")
		doc_touch_all(d)
		fx_update(d)
		// a second frame, painted differently
		doc_add_frame(d, true)
		tiles_set(&d.layers[1].pix, 0, 0, red, {})
		doc_touch_all(d)
		set_frame(0)
		out := make([]Color, 4, context.temp_allocator)
		frame_composite(d, 1, out)
		check(out[0] == Color{35, 225, 225, 255} && out[1] == inv_paint, "a frame that isn't shown gets its own effects too (exports, playback)")
		frame_composite(d, 0, out)
		check(out[0] == inv_paint, "and the shown frame")
		layer_mode_set(&d.layers[1], int(Blend.Multiply))
		check(d.layers[1].fx_n == 0 && d.layers[1].blend == .Multiply, "picking a blend mode takes the macro off")
		d.layers[1].blend = .Normal
		// a group's effect works on its layers combined
		d.active_layer = 1
		doc_group_wrap(d)
		layer_mode_set(&d.layers[2], len(Blend) + 1)
		check(d.layers[2].fx_n == 1 && layer_mode_current(&d.layers[2]) == len(Blend) + 1, "a group can have a macro as its mode")
		doc_touch_all(d)
		fx_update(d)
		fl := doc_flat(d, context.temp_allocator)
		check(fl[1] == inv_paint, "a group's effect works on its layers combined")
		// dropped below every row: out of the group, to the bottom
		check(doc_move_to(d, 1, 0, .Bottom) && d.layers[0].parent == 0 && !d.layers[0].is_group && name_str(&d.layers[0].name) == "Layer 1", "a layer dropped below the list leaves its group, to the bottom")
		check(!doc_move_to(d, 0, 0, .Bottom), "the bottom layer is at the bottom already")
		macros_clear()
	}

	// --- macro triggers: where a macro is offered, and how often a layer effect runs --------
	{
		d := fresh(4, 1, white)
		doc_add_layer(d)
		paint := Color{200, 100, 50, 255}
		inv_paint := Color{55, 155, 205, 255}
		inv_red := Color{255 - red.r, 255 - red.g, 255 - red.b, 255}
		for x in 0 ..< 4 do tiles_set(&d.layers[1].pix, x, 0, paint, {})
		doc_touch_all(d)
		mk :: proc(name, trigger: string, seconds := "") -> ^Macro {
			m := macro_new(name)
			s := macro_node(m, macro_start(m))
			if trigger != "" do macro_set_arg(m, s, "trigger", trigger)
			if seconds != "" do macro_set_arg(m, s, "seconds", seconds)
			n := macro_add_node(m, "fx.Invert", 200, 0)
			macro_link(m, macro_start(m), n.id)
			return m
		}
		hot := mk("Hot", "")
		check(!macro_is_layer_effect(hot) && macro_trigger_text(hot) == "On Hotkey", "a macro saved without a trigger runs On Hotkey")
		pause := mk("Pause", "After a Pause", "3")
		t, secs := macro_trigger(pause)
		check(t == .Pause && secs == 3 && macro_trigger_text(pause) == "After a 3 s pause", "a Start node's trigger and its seconds")
		back, bok := macro_from_text(macro_to_text(pause))
		t2, s2 := macro_trigger(back)
		check(bok && t2 == .Pause && s2 == 3, "the trigger is saved with the macro")
		if bok do macro_free(back)
		zero := mk("Zero", "Every N Seconds", "0")
		_, zs := macro_trigger(zero)
		check(zs == MACRO_TRIGGER_MIN_SECONDS, "Seconds is never 0: a file saying 0 waits the shortest time, 0.2 s")
		macro_free(zero)
		append(&macro_lib, hot, pause, mk("Demand", "On Demand"), mk("Timer", "Every N Seconds", "5"), mk("Paint", "On Paint"))

		// where each is offered
		has_name :: proc(list: []string, s: string) -> bool {
			for x in list do if x == s do return true
			return false
		}
		names := layer_mode_names(&d.layers[1])
		check(!has_name(names, "Macro: Hot") && has_name(names, "Macro: Pause") && has_name(names, "Macro: Demand") && len(fx_macros()) == 4, "the blend list offers only the macros with a layer trigger")
		check(!macro_run_named("Pause"), "a layer effect doesn't run from a hotkey or the Macros menu")
		check(layer_fx_add(d, "Hot"), "an On Hotkey macro on a layer (from before it had a trigger)")
		fx_update(d)
		fc := d.fx_cache[Fx_Key{d.layers[1].uid, d.active_frame}]
		check(!fc.ok && strings.contains(name_str(&fc.err), "On Hotkey"), "doesn't run there, and says why")
		layer_fx_remove(d, 0)
		fx_update(d)

		key := Fx_Key{d.layers[1].uid, d.active_frame}
		repaint :: proc(d: ^Doc, c: Color) {
			tiles_set(&d.layers[1].pix, 0, 0, c, {})
			doc_touch(d, doc_box(d))
		}
		shown :: proc(d: ^Doc) -> Color {
			return doc_flat(d, context.temp_allocator)[0]
		}
		// On Demand: runs when added, then only on Refresh
		layer_fx_add(d, "Demand")
		fx_update(d)
		check(shown(d) == inv_paint, "an On Demand effect runs when it's added")
		repaint(d, red)
		fx_update(d)
		check(shown(d) == inv_paint, "and not when the layer changes")
		fx_refresh(d, d.layers[1].uid)
		fx_update(d)
		check(shown(d) == inv_red, "Refresh runs it")
		d.active_layer = 1
		repaint(d, paint)
		fx_update(d)
		check(shown(d) == inv_red, "still not on a change that isn't a brush stroke")
		stroke_begin(.Brush, {0, 0}, blue)
		stroke_move({3, 0})
		check(shown(d) == px(d, 1, 0, 0) && shown(d) != inv_red, "the paint shows as it goes down, without the effect running")
		stroke_end()
		fx_update(d)
		check(shown(d) == px(d, 1, 0, 0), "not the moment the pen lifts (that may be a gap between strokes): the paint shows as it is")
		check(d.fx_cache[key].stale, "the layer shows its effects are behind (the refresh arrow is lit)")
		paint_line(.Brush, red, {1, 0}, {2, 0})
		fx_update(d)
		check(doc_flat(d, context.temp_allocator)[1] == px(d, 1, 1, 0), "nor after the next stroke")
		fx_paint_end -= FX_PAINT_SETTLE + 0.1 // the pen has stayed up a while: painting has stopped
		fx_update(d)
		p := px(d, 1, 1, 0)
		got := doc_flat(d, context.temp_allocator)[1]
		check(p != paint && got == Color{255 - p.r, 255 - p.g, 255 - p.b, 255} && !d.fx_cache[key].stale, "once painting stops it runs, with all the strokes")
		ran := d.fx_cache[key].ran_at
		fx_update(d)
		fx_update(d)
		check(d.fx_cache[key].ran_at == ran, "and only once")
		repaint(d, red)
		d.layers[1].fx[0].on = false
		doc_touch_all(d)
		fx_update(d)
		check(shown(d) == red, "switching it off shows at once, without a Refresh")
		layer_fx_remove(d, 0)

		// After a Pause: waits until the layer has been left alone that long
		repaint(d, paint)
		layer_fx_add(d, "Pause")
		fx_update(d)
		check(shown(d) == inv_paint, "an After a Pause effect runs when it's added")
		repaint(d, red)
		fx_update(d)
		check(shown(d) == inv_paint, "it waits after a change")
		(&d.fx_cache[key]).changed_at -= 3.5
		fx_update(d)
		check(shown(d) == inv_red, "and runs once the layer has been left alone long enough")
		repaint(d, paint)
		fx_update(d, true)
		check(shown(d) == inv_paint, "an export doesn't wait for it")
		layer_fx_remove(d, 0)

		// Every N Seconds: at most that often
		layer_fx_add(d, "Timer")
		fx_update(d)
		repaint(d, red)
		fx_update(d)
		check(shown(d) == inv_paint, "an Every N Seconds effect doesn't run again too soon")
		(&d.fx_cache[key]).ran_at -= 5.5
		fx_update(d)
		check(shown(d) == inv_red, "it runs once its seconds have passed")

		// several effects follow the most careful trigger among them
		layer_fx_add(d, "Paint")
		lt, ls := layer_fx_trigger(&d.layers[1])
		check(lt == .Timer && ls == 5, "On Paint with Every 5 s runs every 5 s")
		layer_fx_add(d, "Demand")
		lt, _ = layer_fx_trigger(&d.layers[1])
		check(lt == .Demand, "and with On Demand, On Demand")
		macros_clear()
	}

	// --- recent files (File menu) ----------------------------------------------------
	{
		recent_clear()
		recent_add("C:/art/one.ppnt")
		recent_add("C:/art/two.png")
		recent_add(`c:\ART\ONE.ppnt`)
		check(len(recent_files) == 2 && recent_files[0] == `c:\ART\ONE.ppnt` &&recent_files[1] == "C:/art/two.png", "opening a file again moves it to the top, whatever its slashes and capitals")
		for i in 0 ..< 20 do recent_add(fmt.tprintf("C:/art/f%d.png", i))
		check(len(recent_files) == RECENT_FILES_MAX && recent_files[0] == "C:/art/f19.png", "the recent files keep the newest ones")
		sb := strings.builder_make(context.temp_allocator)
		recent_prefs_write(&sb)
		recent_clear()
		text := strings.to_string(sb)
		for line in strings.split_lines_iterator(&text) {
			k, _, v := strings.partition(line, "=")
			check(recent_prefs_read(k, v), "a recent_file line is the recent list's")
		}
		check(len(recent_files) == RECENT_FILES_MAX && recent_files[0] == "C:/art/f19.png" && recent_files[1] == "C:/art/f18.png", "the recent files are saved with the preferences, newest first")
		recent_remove("C:/ART/F19.PNG")
		check(len(recent_files) == RECENT_FILES_MAX - 1 && recent_files[0] == "C:/art/f18.png", "a file can come off the list")
		recent_clear()
	}

	// --- typing a slider's value (right-click) ---------------------------------------
	{
		v, ok := slider_type_parse("70", 1, 1, 1000)
		check(ok && v == 70, "a typed slider value")
		v, ok = slider_type_parse(" 70px ", 1, 1, 1000)
		check(ok && v == 70, "a typed value may keep its suffix")
		v, ok = slider_type_parse("50 %", 1, 0, 100)
		check(ok && v == 50, "a typed percentage")
		v, ok = slider_type_parse("1.25", 100, 1, 300)
		check(ok && v == 125, "a slider shown in hundredths takes 1.25")
		v, ok = slider_type_parse("5000", 1, 1, 1000)
		check(ok && v == 1000, "a typed value is kept in range")
		_, ok = slider_type_parse("big", 1, 1, 1000)
		check(!ok, "text that is no number changes nothing")
		check(slider_value_text(125, 100) == "1.25" && slider_value_text(70, 1) == "70", "a slider's value as it is typed")
	}

	// --- commands and shortcuts ------------------------------------------------------
	{
		has :: proc(c: Cmd, key: KeyboardKey, ctrl, shift: bool) -> bool {
			for s in SHORTCUTS do if s.cmd == c && s.key == key && s.ctrl == ctrl && s.shift == shift && !s.alt do return true
			return false
		}
		check(has(.Tool_Line, .L, false, false), "L picks the line tool")
		check(has(.Tool_Lasso, .Q, false, false), "Q picks the lasso")
		check(has(.Tool_Text, .T, false, false), "T picks the text tool")
		check(has(.Tool_Transform, .T, false, true) && has(.Tool_Transform, .T, true, false), "Shift+T and Ctrl+T pick free transform")
		for a, i in SHORTCUTS {
			for b in SHORTCUTS[i + 1:] {
				check(a.key != b.key || a.ctrl != b.ctrl || a.shift != b.shift || a.alt != b.alt, fmt.tprintf("%s is bound to one command", shortcut_text_for(a)))
			}
		}
		// every command says what it does, except for the ones that are not commands
		for c in Cmd.None ..= Cmd.Tool_Seamless {
			if c == .None do continue
			check(cmd_help(c) != "", fmt.tprintf("%v has tooltip text", c))
		}
		for fx in Fx {
			def := &FX_DEFS[fx]
			check(def.help != "", fmt.tprintf("%s says what it does", def.name))
			for p in def.params do check(p.help != "", fmt.tprintf("%s: %s has tooltip text", def.name, p.name))
			if def.flag != "" do check(def.flag_help != "", fmt.tprintf("%s: its checkbox has tooltip text", def.name))
			if def.choice != nil do check(def.choice_help != "", fmt.tprintf("%s: its combo has tooltip text", def.name))
		}
		for t in Tool {
			check(TOOL_HELP[t] != "", fmt.tprintf("%v has tooltip text", t))
			check(tool_is_toggle(t) || TOOL_HINT[t] != "", fmt.tprintf("%v has a status bar hint", t))
			check(fmt.tprintf("%v", Cmd(int(Cmd.Tool_Brush) + int(t))) == fmt.tprintf("Tool_%v", t), fmt.tprintf("the command for %v picks it", t))
		}
		tool_groups_default()
		WANT := [?]string{"Paint", "Draw", "Select", "Transform", "View"}
		check(len(tool_groups) == len(WANT), "five default tool groups")
		for &g, i in tool_groups do check(group_title(&g) == WANT[i], fmt.tprintf("default group %d is %s", i, WANT[i]))
	}

	// --- frames ---------------------------------------------------------------------------
	{
		same_look :: proc(a, b: []Color) -> bool {
			if len(a) != len(b) do return false
			for p, i in a {
				q := b[i]
				if p.a == 0 && q.a == 0 do continue // the color of a fully clear pixel shows nowhere
				if abs(int(p.r) - int(q.r)) > 1 || abs(int(p.g) - int(q.g)) > 1 || abs(int(p.b) - int(q.b)) > 1 || abs(int(p.a) - int(q.a)) > 1 do return false
			}
			return true
		}
		frame_flat :: proc(d: ^Doc, f: int) -> []Color {
			out := make([]Color, d.w * d.h, context.temp_allocator)
			frame_composite(d, f, out)
			return out
		}
		b := &brushes[.Brush]
		b^ = brush_default(.Brush)
		b.size, b.hardness, b.opacity, b.flow = 12, 100, 100, 100

		d := fresh(200, 120, {})
		check(len(d.frames) == 1 && d.active_frame == 0, "a new painting has one frame")
		paint_line(.Brush, red, {20, 60}, {100, 60})
		doc_add_frame(d, false)
		check(len(d.frames) == 2 && d.active_frame == 1, "a new frame comes after the current one, and is shown")
		check(px(d, 0, 60, 60).a == 0, "a new frame's cels are empty")
		paint_line(.Brush, blue, {60, 20}, {60, 100})
		set_frame(0)
		check(px(d, 0, 60, 60) == red && px(d, 0, 60, 30).a == 0, "frame 1 keeps its own pixels")
		check(frame_flat(d, 1)[30 * d.w + 60] == blue, "a frame other than the current one can be composited")
		set_frame(1)
		check(px(d, 0, 60, 30) == blue && px(d, 0, 30, 60).a == 0, "frame 2 keeps its own pixels")

		// undo snapshots cover all frames, and bring back the frame they were taken on
		undo_n := len(d.undo)
		paint_line(.Brush, red, {150, 20}, {150, 100})
		set_frame(0)
		history_undo(d)
		check(d.active_frame == 1 && px(d, 0, 150, 60).a == 0 && px(d, 0, 60, 30) == blue, "undo goes back to the frame it changes")
		check(frame_flat(d, 0)[60 * d.w + 60] == red, "undo leaves the other frames alone")
		history_redo(d)
		set_frame(1)
		check(px(d, 0, 150, 60) == red, "redo brings the stroke back")
		_ = undo_n

		// a duplicate shares its tiles until it is painted on
		set_frame(0)
		src_tile := d.layers[0].pix.t[60 / TILE * d.layers[0].pix.tw + 60 / TILE]
		refs_before := src_tile.refs
		doc_add_frame(d, true)
		check(d.active_frame == 1 && len(d.frames) == 3, "a duplicate comes after the current frame")
		dup_tile := d.layers[0].pix.t[60 / TILE * d.layers[0].pix.tw + 60 / TILE]
		check(dup_tile == src_tile && src_tile.refs > refs_before, "a duplicate frame shares its tiles")
		paint_line(.Brush, blue, {30, 60}, {90, 60})
		check(px(d, 0, 60, 60) == blue && frame_flat(d, 0)[60 * d.w + 60] == red, "painting on a duplicate leaves its source alone")
		check(frame_flat(d, 2)[30 * d.w + 60] == blue, "the frame after the duplicate moved along")

		// move and delete, with a tag following the frames
		name: Tag
		name.from, name.to = 1, 2
		append(&d.tags, name)
		doc_move_frame(d, 1)
		check(d.active_frame == 2 && px(d, 0, 60, 60) == blue && frame_flat(d, 1)[30 * d.w + 60] == blue, "moving a frame moves its cels")
		doc_delete_frame(d)
		check(len(d.frames) == 2 && d.active_frame == 1 && d.tags[0].to == 1, "deleting a frame fixes the tags")
		history_undo(d)
		check(len(d.frames) == 3 && d.active_frame == 2 && d.tags[0].to == 2 && px(d, 0, 60, 60) == blue, "undo brings a deleted frame back")
		for len(d.frames) > 1 do doc_delete_frame(d)
		check(!doc_delete_frame(d), "the last frame can't be deleted")
		clear(&d.tags)

		// everything that works on whole layers works on every frame
		d = fresh(200, 120, {})
		paint_line(.Brush, red, {20, 60}, {100, 60})
		doc_add_layer(d)
		paint_line(.Brush, blue, {20, 30}, {100, 30})
		doc_add_frame(d, false)
		paint_line(.Brush, blue, {20, 90}, {100, 90})
		d.active_layer = 0
		paint_line(.Brush, red, {20, 40}, {100, 40})
		f0, f1 := frame_flat(d, 0), frame_flat(d, 1)
		d.active_layer = 1
		doc_merge_down(d)
		check(len(d.layers) == 1 && same_look(frame_flat(d, 0), f0) && same_look(frame_flat(d, 1), f1), "merge down merges on every frame")
		history_undo(d)
		check(len(d.layers) == 2 && same_look(frame_flat(d, 0), f0), "undo brings the merged layer back on every frame")
		doc_flatten(d)
		check(len(d.layers) == 1 && same_look(frame_flat(d, 0), f0) && same_look(frame_flat(d, 1), f1), "flatten keeps every frame's look")
		history_undo(d)
		doc_flip(d, true)
		check(frame_flat(d, 0)[60 * d.w + (d.w - 1 - 60)] == red, "a flip reaches the other frames")
		history_undo(d)
		doc_canvas_size(d, 300, 200, 50, 40)
		check(d.w == 300 && frame_flat(d, 0)[100 * d.w + 110] == red, "a canvas size change reaches the other frames")
		check(frame_flat(d, 1)[130 * d.w + 110] == blue, "and the current one")
		history_undo(d)
		check(d.w == 200 && same_look(frame_flat(d, 0), f0) && same_look(frame_flat(d, 1), f1), "undo restores every frame's size")
		if bx, ok := doc_content_bounds(d); ok {
			check(bx.y0 < 30 - 3, "trim looks at every frame")
		}
		d.active_layer = 0
		set_frame(1)
		doc_add_mask(d, false)
		tiles_fill(&d.layers[0].mask, Color{0, 0, 0, 255}, MASK_EMPTY)
		doc_touch_all(d)
		check(frame_flat(d, 0)[60 * d.w + 60] == red, "a mask painted on one frame leaves the others")
		doc_delete_mask(d, true)
		check(!d.layers[0].has_mask && frame_flat(d, 0)[60 * d.w + 60] == red, "applying a mask keeps the other frames' pixels")

		// a text layer spans the frames until it is painted on
		d = fresh(200, 120, white)
		tl := layer_make("Words", d.w, d.h)
		tiles_fill(&tl.pix, Color{0, 200, 0, 255}, {})
		tl.opacity = 128
		tl.text.on = true
		append(&d.layers, tl)
		d.active_layer = 0
		doc_add_frame(d, false)
		check(frame_flat(d, 1)[10] != white, "a text layer shows on a new frame")
		d.active_layer = 1
		can_edit()
		check(!d.layers[1].text.on && tiles_count(&d.layers[1].pix) > 0, "painting on a text layer makes it pixels")
		check(frame_flat(d, 0)[10] != white && frame_flat(d, 1)[10].g == 200, "both frames keep showing it")
		set_frame(0)
		check(tiles_count(&d.layers[1].pix) > 0, "as their own copies")

		// new frame from visible: the same look from one plain image, whatever the layers do
		d = fresh(200, 120, Color{200, 180, 150, 255})
		paint_line(.Brush, red, {20, 60}, {180, 60})
		doc_add_layer(d)
		paint_line(.Brush, blue, {60, 20}, {60, 100})
		d.layers[1].blend = .Multiply
		d.layers[1].opacity = 180
		d.active_layer = 1
		doc_add_mask(d, false)
		for x in 0 ..< 200 do tiles_set(&d.layers[1].mask, x, 50, Color{90, 90, 90, 255}, MASK_EMPTY)
		d.edit_mask = false
		tv := layer_make("Words", d.w, d.h)
		for x in 10 ..< 150 do tiles_set(&tv.pix, x, 80, Color{0, 200, 0, 200}, {})
		tv.text.on = true
		tv.blend = .Screen
		append(&d.layers, tv)
		hidden := layer_make("Hidden", d.w, d.h)
		tiles_fill(&hidden.pix, Color{9, 9, 9, 255}, {})
		hidden.visible = false
		append(&d.layers, hidden)
		d.active_layer = 3
		source := frame_flat(d, 0)
		undo_before := len(d.undo)
		doc_frame_from_visible(d)
		check(len(d.frames) == 2 && d.active_frame == 1, "from visible adds a frame after the current one")
		check(same_look(frame_flat(d, 1), source), "from visible looks just like its source")
		check(same_look(doc_flat(d, context.temp_allocator), source), "and so does the composite of the current frame")
		check(d.frames[1].flat > 0 && d.frames[0].flat == 0, "only the new frame is flat")
		tgt := &d.layers[d.active_layer]
		check(tgt.blend == .Normal && tgt.opacity == 255 && tgt.visible && !layer_spans(tgt), "its image is on a plain layer")
		painted := 0
		for &l in d.layers {
			if !layer_spans(&l) && tiles_count(&l.pix) > 0 do painted += 1
		}
		check(painted == 1, "every other layer's cel is empty on that frame")
		check(same_look(frame_flat(d, 0), source), "the source frame is unchanged")
		history_undo(d)
		check(len(d.frames) == 1 && len(d.undo) == undo_before && same_look(frame_flat(d, 0), source), "from visible can be undone")
		history_redo(d)
		check(len(d.frames) == 2 && same_look(frame_flat(d, 1), source), "and redone")
		// text typed on that frame afterwards is the frame's own: it shows
		typed := layer_make("Typed", d.w, d.h)
		tiles_fill(&typed.pix, Color{9, 200, 9, 255}, {})
		typed.text.on = true
		typed.span_id = span_next_id(d)
		append(&d.layers, typed)
		doc_touch_all(d)
		check(frame_flat(d, 1)[10].g == 200, "a text layer made on a flat frame shows on it")
		layer_destroy(&d.layers[len(d.layers) - 1])
		pop(&d.layers)
		doc_touch_all(d)
		// no plain layer to use: it makes one
		for &l in d.layers do l.blend = .Multiply
		set_frame(0)
		pre := frame_flat(d, 0)
		n_layers := len(d.layers)
		doc_frame_from_visible(d)
		check(len(d.layers) == n_layers + 1 && same_look(frame_flat(d, d.active_frame), pre), "with no plain layer, it adds one")
		for &l in d.layers do l.blend = .Normal
		history_undo(d)
		for &l in d.layers do l.blend = .Normal
		doc_touch_all(d)

		// .ppnt version 5: everything comes back, and shared tiles stay shared
		set_frame(1)
		d.frames[1].duration = 250
		tg: Tag
		name_set(&tg.name, "Walk")
		tg.from, tg.to, tg.dir, tg.color = 0, 1, .Ping_Pong, Color{1, 2, 3, 255}
		append(&d.tags, tg)
		doc_add_frame(d, true)
		saved := [3][]Color{frame_flat(d, 0), frame_flat(d, 1), frame_flat(d, 2)}
		data := project_encode(d)
		nd, ok := project_decode(data)
		check(ok, "a project with frames loads")
		if ok {
			check(len(nd.frames) == 3 && nd.active_frame == d.active_frame && nd.frames[1].duration == 250, "frames round trip")
			check(nd.frames[1].flat > 0 && nd.frames[2].flat > 0 && nd.frames[0].flat == 0, "the flat flag round trips")
			check(len(nd.tags) == 1 && name_str(&nd.tags[0].name) == "Walk" && nd.tags[0].to == 1 && nd.tags[0].dir == .Ping_Pong, "tags round trip")
			for f in 0 ..< 3 do check(same_look(frame_flat(nd, f), saved[f]), fmt.tprintf("frame %d looks the same after loading", f + 1))
			lp := nd.layers[0].pix
			shared_tiles := false
			for t in lp.t do if t != nil && t.refs > 1 do shared_tiles = true
			// the duplicate is the current frame; its cel on frame 2 holds the same tiles
			for &l in nd.layers {
				for t in l.pix.t do if t != nil && t.refs > 1 do shared_tiles = true
			}
			check(shared_tiles, "tiles frames share stay shared after loading")
			doc_destroy(nd)
		}
		// older files: one frame
		old := Writer{}
		old.b = make([dynamic]u8, context.temp_allocator)
		append(&old.b, 'P', 'P', 'N', 'T')
		w8(&old, 4)
		w32(&old, 64)
		w32(&old, 64)
		w32(&old, 0)
		w32(&old, 1)
		wstr(&old, "Old")
		w8(&old, LF_VISIBLE)
		w8(&old, 255)
		w8(&old, 0)
		w32(&old, 0)
		od, ook := project_decode(old.b[:])
		check(ook && len(od.frames) == 1 && od.active_frame == 0 && len(od.tags) == 0, "a version 4 project loads as one frame")
		if ook do doc_destroy(od)

		// GIF export honors the playback range
		d = fresh(32, 32, red)
		doc_add_frame(d, false)
		paint_line(.Brush, blue, {0, 16}, {31, 16})
		doc_add_frame(d, true)
		gif_all := export_gif_bytes(d, 100)
		check(len(gif_all) > 6 && string(gif_all[:6]) == "GIF89a", "a GIF comes out")
		gp, gw, gh, gok := decode_image(gif_all, ".gif")
		check(gok && gw == 32 && gh == 32, "and reads back")
		if gok do delete(gp)
		tg2: Tag
		tg2.from, tg2.to = 1, 1
		append(&d.tags, tg2)
		play_tag = 0
		lo, hi, _ := play_range()
		check(lo == 1 && hi == 1, "a tag limits the playback range")
		one := export_gif_bytes(d, 100)
		check(len(one) < len(gif_all), "and what a GIF holds")
		check(export_png_sequence(d, "selftest_seq.png", 100) == 1, "and a PNG sequence")
		sp, sw, sh, sok := load_image_pixels("selftest_seq_001.png")
		check(sok && sw == 32 && sh == 32, "whose files read back")
		if sok do delete(sp)
		os.remove("selftest_seq_001.png")
		play_tag = -1
	}

	// --- file browser ---------------------------------------------------------------------
	{
		for name in ([?]string{"a.png", "b.JPG", "c.jpeg", "d.webp", "e.bmp", "f.tga", "g.gif", "h.qoi", "i.tif", "j.tiff", "k.psd", "l.psb", "m.kra", "n.ppnt"}) {
			check(files_listed(name), fmt.tprintf("the file browser lists %s", name))
		}
		check(!files_listed("o.txt") && !files_listed("p.gpl"), "and not other files")
		// webp reaches the shared decoder: a small lossless image
		WEBP := [?]u8{'R', 'I', 'F', 'F', 0x1a, 0, 0, 0, 'W', 'E', 'B', 'P', 'V', 'P', '8', 'L', 0x0d, 0, 0, 0, 0x2f, 0, 0, 0, 0x10, 0x07, 0x10, 0x11, 0x11, 0x88, 0x88, 0xfe, 0x07, 0}
		wp, ww, wh, wok := decode_image(WEBP[:], ".webp")
		check(wok && ww == 1 && wh == 1, "WebP files open")
		if wok do delete(wp)
		// a project's preview, made the way the thumbnail thread makes it
		d := fresh(32, 32, red)
		doc_add_frame(d, false)
		preview_path := "selftest_preview.ppnt"
		if write_file(preview_path, project_encode(d)) {
			pv, pw, ph, pok := files_preview(preview_path)
			check(pok && pw == 32 && ph == 32, "a project has a preview")
			if pok do delete(pv)
			os.remove(preview_path)
		}
		// a drop lands at the point, at the image's own size
		ix, iy := image_place(10, 10, IVec{16, 16})
		check(ix == 11 && iy == 11, "a dropped image is centered on the pointer")
		ix, iy = image_place(10, 10, IVec{-500, 500})
		check(ix == -9 && iy == 31, "and always keeps a pixel on the canvas")
	}

	// --- tiles --------------------------------------------------------------
	{
		g := tiles_make(150, 70)
		buf := make([]Color, 150 * 70, context.temp_allocator)
		for &p, i in buf do p = Color{u8(i), u8(i >> 8), 7, 255}
		tiles_from_buf(&g, 150, 70, buf, {})
		out := make([]Color, 150 * 70, context.temp_allocator)
		tiles_to_buf(&g, 150, 70, out, {})
		same := true
		for p, i in out do if p != buf[i] do same = false
		check(same, "tiles round trip")
		sh := tiles_share(&g)
		tiles_set(&g, 5, 5, red, {})
		check(tiles_get(&sh, 5, 5, {}) == buf[5 * 150 + 5], "copy-on-write keeps the snapshot")
		check(tiles_get(&g, 5, 5, {}) == red, "copy-on-write writes the copy")
		check(g.t[0] != sh.t[0] && g.t[1] == sh.t[1], "only the touched tile is cloned")
		tiles_destroy(&sh)
		clr := make([]Color, 150 * 70, context.temp_allocator)
		tiles_from_buf(&g, 150, 70, clr, {})
		check(tiles_count(&g) == 0, "empty tiles are released")
		tiles_destroy(&g)
	}

	// --- brush, undo/redo -------------------------------------------------------
	{
		d := fresh(200, 120, white)
		b := &brushes[.Brush]
		b^ = brush_default(.Brush)
		b.size, b.hardness, b.opacity, b.flow = 12, 100, 100, 100
		paint_line(.Brush, red, {20, 60}, {180, 60})
		check(px(d, 0, 100, 60) == red, "hard brush paints solid color")
		check(px(d, 0, 100, 20) == white, "brush leaves other pixels alone")
		check(len(d.undo) == 1, "one undo step per stroke")
		history_undo(d)
		check(px(d, 0, 100, 60) == white, "undo restores the stroke area")
		history_redo(d)
		check(px(d, 0, 100, 60) == red, "redo repaints")

		// opacity caps a stroke, even where dabs overlap
		b.opacity = 50
		paint_line(.Brush, blue, {20, 30}, {180, 30})
		c := px(d, 0, 100, 30)
		check(abs(int(c.r) - 142) <= 3 && abs(int(c.g) - 157) <= 3, fmt.tprintf("50%% opacity stroke mixes halfway (got %v)", c))
		b.opacity = 100

		// soft brush: centre stronger than the edge
		b.hardness = 0
		b.size = 30
		paint_line(.Brush, blue, {100, 95}, {101, 95}, 2)
		cc, ce := px(d, 0, 100, 95), px(d, 0, 100, 108)
		check(cc.r < ce.r && cc.r < 120 && ce.r > 150, fmt.tprintf("soft brush falls off (%v / %v)", cc, ce))

		// selection limits painting
		b.hardness = 100
		b.size = 40
		doc_sel_set(d, sel_rect(d.w, d.h, {0, 0}, {100, 120}))
		paint_line(.Brush, blue, {60, 10}, {140, 10})
		check(px(d, 0, 80, 10) == blue && px(d, 0, 120, 10) == white, "selection masks the brush")
		doc_sel_clear(d)

		// eraser
		layer := 0
		paint_line(.Eraser, white, {20, 60}, {180, 60})
		check(px(d, layer, 100, 60).a == 0, "eraser clears alpha")

		// lock transparency: painting keeps alpha
		d.layers[0].lock_alpha = true
		paint_line(.Brush, blue, {20, 60}, {180, 60})
		check(px(d, 0, 100, 60).a == 0, "lock transparency protects clear pixels")
		d.layers[0].lock_alpha = false
	}

	// --- oil and smudge ------------------------------------------------------------
	{
		d := fresh(200, 100, white)
		// left half red, right half blue
		for y in 0 ..< 100 {
			for x in 0 ..< 200 {
				tiles_set(&d.layers[0].pix, x, y, x < 100 ? red : blue, {})
			}
		}
		s := &brushes[.Smudge]
		s^ = brush_default(.Smudge)
		s.size, s.strength = 30, 90
		paint_line(.Smudge, white, {60, 50}, {150, 50})
		c := px(d, 0, 120, 50)
		check(c.r > 60 && c.b < 210, fmt.tprintf("smudge drags red into blue (got %v)", c))

		o := &brushes[.Oil]
		o^ = brush_default(.Oil)
		o.size, o.load, o.wet, o.bristles, o.tip = 30, 100, 0, 0, .Round
		paint_line(.Oil, Color{240, 220, 40, 255}, {20, 20}, {180, 20})
		y := px(d, 0, 100, 20)
		check(y.r > 200 && y.g > 180, fmt.tprintf("dry loaded oil covers (got %v)", y))
		o.wet, o.load = 90, 10
		paint_line(.Oil, Color{240, 220, 40, 255}, {20, 80}, {180, 80})
		m := px(d, 0, 170, 80)
		check(m.b > 60, fmt.tprintf("wet oil picks up canvas color (got %v)", m))
	}

	// --- watercolor -------------------------------------------------------------
	{
		d := fresh(240, 160, white)
		wc := &brushes[.Watercolor]
		wc^ = brush_default(.Watercolor)
		wc.size, wc.hardness, wc.grain, wc.granulation, wc.edge, wc.opacity, wc.flow, wc.wet = 40, 100, 0, 0, 100, 100, 100, 0
		blue := Color{40, 90, 170, 255}
		paint_line(.Watercolor, blue, {40, 40}, {200, 40})
		mid := px(d, 0, 120, 40)
		rim := mid // the darkest pixel along the top edge
		for y in 14 ..< 26 do if c := px(d, 0, 120, y); c.a > 0 && c != white && c.r < rim.r do rim = c
		check(mid.b > mid.r + 40 && mid.r > blue.r, fmt.tprintf("watercolor paints see-through color (got %v)", mid))
		check(int(rim.r) + 10 < int(mid.r), fmt.tprintf("pigment gathers at the edge of a watercolor stroke (rim %v, middle %v)", rim, mid))
		check(px(d, 0, 120, 40 + 26) == white, "a watercolor stroke on dry paper stops at its edge")
		// glazing: a second wash over the first (Dry Paint 100, the default) darkens it
		check(wc.dry_paint == 100, "a watercolor brush glazes over the paint underneath unless told otherwise")
		paint_line(.Watercolor, blue, {40, 40}, {200, 40})
		twice := px(d, 0, 120, 40)
		check(int(twice.r) + 10 < int(mid.r), fmt.tprintf("watercolor glazes over dry paint (one wash %v, two %v)", mid, twice))
		history_undo(d)
		check(px(d, 0, 120, 40) == mid, "undoing a watercolor stroke puts the paint back")

		// Dry Paint: at 0 a stroke bleeds into the paint underneath, at 100 it doesn't, halfway part of the way
		bleed :: proc(d: ^Doc, dry_paint: int) -> (into, onto_paper: int) {
			wc := &brushes[.Watercolor]
			wc.wet, wc.edge = 80, 30
			tiles_fill(&d.layers[0].pix, Color{255, 255, 255, 255}, {})
			wc.dry_paint = 100
			paint_line(.Watercolor, Color{235, 190, 40, 255}, {20, 110}, {220, 110}) // yellow: 90..130
			wc.dry_paint = dry_paint
			paint_line(.Watercolor, Color{40, 90, 170, 255}, {120, 75}, {120, 75.5}) // blue over its top edge (55..95)
			into = 0 // how far down the blue reaches into the yellow: where it is darker than the yellow alone
			for y in 60 ..< 140 {
				if int(px(d, 0, 120, y).g) + 25 < int(px(d, 0, 30, y).g) do into = y
			}
			onto_paper = 1000 // how far up it reaches over bare paper
			for y := 60; y >= 0; y -= 1 {
				if px(d, 0, 120, y).g < 250 do onto_paper = y
			}
			return
		}
		dry_reach, dry_up := bleed(d, 100)
		wet_reach, wet_up := bleed(d, 0)
		half_reach, _ := bleed(d, 50)
		check(wet_reach > dry_reach + 8, fmt.tprintf("with Dry Paint at 0 watercolor bleeds into the paint underneath (reaches y %d, at 100 y %d)", wet_reach, dry_reach))
		check(half_reach > dry_reach && half_reach < wet_reach, fmt.tprintf("with Dry Paint at 50 it bleeds part of the way (y %d, between %d and %d)", half_reach, dry_reach, wet_reach))
		check(abs(wet_up - dry_up) <= 2, fmt.tprintf("bare paper isn't paint: over it a stroke stops the same either way (y %d and %d)", wet_up, dry_up))
		// the edge of the paint underneath, inside the new stroke: kept crisp over dry paint, dissolved into wet
		old_edge :: proc(d: ^Doc, dry_paint: int) -> int {
			wc := &brushes[.Watercolor]
			wc.wet, wc.edge = 45, 100
			tiles_fill(&d.layers[0].pix, Color{255, 255, 255, 255}, {})
			wc.dry_paint = 100
			paint_line(.Watercolor, Color{220, 40, 40, 255}, {20, 60}, {220, 60}) // 40..80: its edge at y 80
			wc.dry_paint = dry_paint
			paint_line(.Watercolor, Color{220, 40, 40, 255}, {20, 92}, {220, 92}) // 72..112: over that edge
			step := 0 // the sharpest step down the column across the old edge
			for y in 74 ..< 90 do step = max(step, abs(int(px(d, 0, 120, y + 1).g) - int(px(d, 0, 120, y).g)))
			return step
		}
		crisp, soft := old_edge(d, 100), old_edge(d, 0)
		check(soft * 2 < crisp, fmt.tprintf("with Dry Paint at 0 the new water dissolves the edge of the paint underneath (steepest step %d, over dry paint %d)", soft, crisp))
		wc.dry_paint = 100

		// tiled mode: the paint carries on across the canvas edges
		{
			seamless_mode = true
			defer seamless_mode = false
			tiles_fill(&d.layers[0].pix, Color{255, 255, 255, 255}, {})
			wc.wet, wc.edge = 0, 100
			paint_line(.Watercolor, blue, {170, 60}, {290, 60}) // ends 50 px past the right edge
			l, r, inner := px(d, 0, 0, 60), px(d, 0, d.w - 1, 60), px(d, 0, 30, 60)
			check(inner != Color{255, 255, 255, 255} && abs(int(l.r) - int(r.r)) < 8 && abs(int(l.r) - int(inner.r)) < 8, fmt.tprintf("a watercolor stroke crosses the tiled edge without a seam (%v | %v, inside %v)", r, l, inner))
			// wet-in-wet across the edge: a dab just short of the right edge bleeds over it into the paint at the left
			seam_bleed :: proc(d: ^Doc, dry_paint: int) -> int {
				wc := &brushes[.Watercolor]
				wc.wet, wc.edge = 80, 30
				tiles_fill(&d.layers[0].pix, Color{255, 255, 255, 255}, {})
				wc.dry_paint = 100
				paint_line(.Watercolor, Color{235, 190, 40, 255}, {5, 10}, {5, 150}) // yellow across the edge: x w-15..w, 0..25
				wc.dry_paint = dry_paint
				paint_line(.Watercolor, Color{40, 90, 170, 255}, {f32(d.w) - 26, 75}, {f32(d.w) - 25.5, 75}) // blue: up to x w-5
				n := -1 // how far past the edge the blue reaches
				for x in 0 ..< 20 {
					if int(px(d, 0, x, 75).g) + 25 < int(px(d, 0, x, 125).g) do n = x
				}
				return n
			}
			dry_x := seam_bleed(d, 100)
			wet_x := seam_bleed(d, 0)
			wc.dry_paint = 100
			check(dry_x < 4 && wet_x >= dry_x + 8, fmt.tprintf("in tiled mode watercolor bleeds across the edge into the paint there (Dry Paint 0 reaches x %d, 100 x %d)", wet_x, dry_x))
		}

		// lock transparency and the selection hold
		d2 := fresh(80, 80, {})
		wc.wet = 0
		paint_line(.Watercolor, blue, {10, 40}, {70, 40})
		check(px(d2, 0, 40, 40).a > 100, "watercolor paints on a clear layer")
		d2.layers[0].lock_alpha = true
		tiles_fill(&d2.layers[0].pix, {}, {})
		paint_line(.Watercolor, blue, {10, 40}, {70, 40})
		check(px(d2, 0, 40, 40).a == 0, "watercolor keeps locked transparency")

		// the settings are saved: a list from before watercolor keeps pressure turned off
		b := brush_default(.Watercolor)
		b.edge, b.granulation, b.dry_paint, b.pressure = 11, 22, 44, .Off
		v := brush_to_ints(b)
		r := brush_from_ints(brush_default(.Watercolor), v[:])
		check(r.edge == 11 && r.granulation == 22 && r.dry_paint == 44 && r.pressure == .Off, "watercolor settings are saved and read back")
		old := brush_from_ints(brush_default(.Brush), v[:BRUSH_INTS_V1])
		check(old.pressure == .Off && old.edge == brush_default(.Brush).edge, "brush lists saved before watercolor read as before")
		wc^ = brush_default(.Watercolor)
	}

	// --- layers, blend modes, masks -------------------------------------------------
	{
		d := fresh(64, 64, Color{100, 100, 100, 255})
		doc_add_layer(d)
		tiles_fill(&d.layers[1].pix, Color{200, 200, 200, 255}, {})
		d.layers[1].blend = .Multiply
		doc_dirty_all(d)
		doc_refresh_comp(d)
		check(abs(int(d.comp[0].r) - 78) <= 1, fmt.tprintf("multiply blend (got %v)", d.comp[0]))
		d.layers[1].blend = .Normal
		doc_add_mask(d, false)
		check(d.edit_mask, "new mask is selected for editing")
		b := &brushes[.Brush]
		b.size, b.hardness, b.opacity, b.flow = 20, 100, 100, 100
		paint_line(.Brush, Color{0, 0, 0, 255}, {0, 10}, {63, 10})
		doc_dirty_all(d)
		doc_refresh_comp(d)
		check(d.comp[10 * 64 + 30].r == 100, "black on the mask hides the layer")
		check(d.comp[50 * 64 + 30].r == 200, "white mask shows the layer")
		check(px(d, 1, 30, 10).r == 200, "mask painting leaves pixels untouched")
		doc_merge_down(d)
		check(len(d.layers) == 1 && px(d, 0, 30, 10).r == 100 && px(d, 0, 30, 50).r == 200, "merge down applies the mask")
	}

	// --- color channels -------------------------------------------------------------
	{
		grey := Color{100, 100, 100, 255}
		d := fresh(64, 64, grey)
		run_cmd(.Layer_Channels)
		check(chan_exposed(d, d.layers[0].uid), "Expose Color Channels lists the layer's channels")
		chan_select(d, 0, 0)
		_, _, is_ch := doc_target(d)
		check(d.edit_chan == 1 && is_ch, "clicking the red channel makes it what tools paint")
		b := &brushes[.Brush]
		b.size, b.hardness, b.opacity, b.flow = 20, 100, 100, 100
		paint_line(.Brush, white, {0, 10}, {63, 10})
		doc_refresh_comp(d)
		check(px(d, 0, 30, 10) == Color{255, 100, 100, 255}, fmt.tprintf("painting the red channel changes only red (got %v)", px(d, 0, 30, 10)))
		check(px(d, 0, 30, 50) == grey, "away from the stroke the layer is untouched")
		check(d.comp[10 * 64 + 30] == Color{255, 100, 100, 255}, "Image view shows the picture")
		chan_set_raw(d, true)
		doc_refresh_comp(d)
		check(d.comp[10 * 64 + 30] == white && d.comp[50 * 64 + 30] == grey, "Raw view shows the channel in grey")
		chan_select(d, 0, 3)
		doc_refresh_comp(d)
		check(d.comp[50 * 64 + 30] == white, "Raw view of the alpha channel")
		e := &brushes[.Eraser]
		e.size, e.hardness, e.opacity, e.flow = 20, 100, 100, 100
		paint_line(.Eraser, white, {0, 50}, {63, 50})
		doc_refresh_comp(d)
		check(px(d, 0, 30, 50) == Color{100, 100, 100, 0}, fmt.tprintf("erasing the alpha channel clears it, keeping the colors (got %v)", px(d, 0, 30, 50)))
		history_undo(d)
		doc_refresh_comp(d)
		check(px(d, 0, 30, 50) == grey && tiles_get(&d.chan_grid, 30, 50, CHAN_EMPTY).r == 255, "undo comes back into the channel")
		chan_set_raw(d, false)
		chan_select(d, 0, 1)
		edit_fill(Color{0, 0, 0, 255})
		doc_refresh_comp(d)
		check(px(d, 0, 5, 60) == Color{100, 0, 100, 255} && px(d, 0, 30, 10) == Color{255, 0, 100, 255}, "filling the green channel")
		chan_end(d)
		_, _, is_ch = doc_target(d)
		check(d.edit_chan == 0 && !is_ch, "back to painting the layer")
		run_cmd(.Layer_Channels)
		check(!chan_exposed(d, d.layers[0].uid), "Hide Color Channels")
	}

	// --- transforms -------------------------------------------------------------
	{
		d := fresh(100, 50, white)
		tiles_set(&d.layers[0].pix, 0, 0, red, {})
		doc_rotate(d, 1)
		check(d.w == 50 && d.h == 100 && px(d, 0, 49, 0) == red, "rotate 90 CW")
		doc_image_size(d, 25, 50, .Bicubic)
		check(d.w == 25 && d.h == 50, "image size")
		doc_canvas_size(d, 40, 60, 5, 5)
		check(d.w == 40 && d.h == 60 && px(d, 0, 0, 0).a == 0 && px(d, 0, 10, 10) == white, "canvas size adds transparent margin")
		doc_crop(d, Box{5, 5, 30, 55})
		check(d.w == 25 && d.h == 50, "crop")
		doc_rotate_any(d, 45)
		check(d.w > 40 && d.h > 40, "free rotate enlarges canvas")
		check(len(d.undo) == 5, "each transform is one undo step")
	}

	// --- adjustments through the live preview path -----------------------------------
	{
		d := fresh(64, 32, Color{100, 150, 200, 255})
		doc_sel_set(d, sel_rect(d.w, d.h, {0, 0}, {32, 32}))
		fx_open(.Invert)
		check(px(d, 0, 10, 10) == Color{155, 105, 55, 255}, "invert inside selection")
		check(px(d, 0, 50, 10) == Color{100, 150, 200, 255}, "invert leaves outside alone")
		history_undo(d)
		check(px(d, 0, 10, 10) == Color{100, 150, 200, 255}, "adjustment undo")
		doc_sel_clear(d)
		live_begin()
		fxs.fx = .Gaussian_Blur
		fxs.v[0] = 30
		fx_apply_now()
		live_cancel()
		check(px(d, 0, 10, 10) == Color{100, 150, 200, 255} && len(d.undo) == 0, "cancelled preview restores pixels")
	}

	// --- project file round trip --------------------------------------------------
	{
		d := fresh(130, 70, Color{10, 20, 30, 255})
		doc_add_layer(d)
		tiles_set(&d.layers[1].pix, 129, 69, red, {})
		d.layers[1].opacity = 128
		d.layers[1].blend = .Screen
		doc_add_mask(d, false)
		tiles_set(&d.layers[1].mask, 3, 3, Color{50, 50, 50, 255}, MASK_EMPTY)
		data := project_encode(d)
		nd, ok := project_decode(data)
		check(ok, "project decodes")
		if ok {
			check(nd.w == 130 && nd.h == 70 && len(nd.layers) == 2, "project size and layers")
			check(tiles_get(&nd.layers[1].pix, 129, 69, {}) == red, "project pixels")
			check(tiles_get(&nd.layers[0].pix, 64, 64, {}) == Color{10, 20, 30, 255}, "project background")
			check(nd.layers[1].opacity == 128 && nd.layers[1].blend == .Screen, "project layer settings")
			check(nd.layers[1].has_mask && tiles_get(&nd.layers[1].mask, 3, 3, MASK_EMPTY).r == 50 && tiles_get(&nd.layers[1].mask, 60, 3, MASK_EMPTY).r == 255, "project mask")
			doc_destroy(nd)
		}
		_, bad := project_decode(data[:len(data) / 2])
		check(!bad, "truncated project is rejected")
	}

	// --- text layers ----------------------------------------------------------------
	{
		d := fresh(300, 120, Color{255, 255, 255, 255})
		doc = d
		l := layer_make("Text", 300, 120)
		l.text = Text_Info{on = true, size = 40, color = Color{200, 30, 30, 255}, line_pct = 100, x = 10, y = 10}
		name_set(&l.text.font, DEFAULT_FONT)
		msg := "Hello\nWorld"
		copy(l.text.buf[:], msg)
		l.text.n = len(msg)
		append(&d.layers, l)
		text_render_layer(d, 1)
		tl := &d.layers[1]
		check(!box_empty(tl.text.bx), "text renders a block")
		inked := 0
		for y in tl.text.bx.y0 ..< tl.text.bx.y1 {
			for x in tl.text.bx.x0 ..< tl.text.bx.x1 {
				if tiles_get(&tl.pix, x, y, {}).a > 0 do inked += 1
			}
		}
		check(inked > 200, fmt.tprintf("text paints pixels (%d)", inked))
		check(tl.text.bx.y1 - tl.text.bx.y0 > 70, "two lines are taller than one")
		cx, cy, _ := text_caret_xy(&tl.text, 6)
		check(cx == tl.text.x && cy > tl.text.y + 30, "caret on the second line")
		data := project_encode(d)
		nd, ok := project_decode(data)
		check(ok, "text project decodes")
		if ok {
			nt := &nd.layers[1].text
			check(nt.on && text_str(nt) == msg && nt.size == 40 && nt.color == Color{200, 30, 30, 255}, "text settings survive saving")
			check(tiles_get(&nd.layers[1].pix, tl.text.bx.x0 + 20, tl.text.bx.y0 + 25, {}) == tiles_get(&tl.pix, tl.text.bx.x0 + 20, tl.text.bx.y0 + 25, {}), "text pixels survive saving")
			doc_destroy(nd)
		}
		doc = nil
	}

	// --- image codecs -----------------------------------------------------------
	{
		w, h := 97, 61
		pix := make([]Color, w * h, context.temp_allocator)
		for y in 0 ..< h {
			for x in 0 ..< w {
				pix[y * w + x] = Color{u8(x * 255 / w), u8(y * 255 / h), 128, 255}
			}
		}
		jpg := export_encode(pix, w, h, .JPG, 95)
		back, bw, bh, ok := jpeg_decode(jpg)
		check(ok && bw == w && bh == h, "jpeg round trip size")
		if ok {
			err := 0
			for p, i in back {
				err += abs(int(p.r) - int(pix[i].r)) + abs(int(p.g) - int(pix[i].g)) + abs(int(p.b) - int(pix[i].b))
			}
			check(f32(err) / f32(w * h * 3) < 2.5, "jpeg quality")
			delete(back)
		}
		png := export_encode(pix, w, h, .PNG, 0)
		pb, pw, ph, pok := decode_image(png, ".png")
		check(pok && pw == w && ph == h && pb[500] == pix[500], "png round trip")
		if pok do delete(pb)
		for f in ([?]Export_Format{.BMP, .TGA, .QOI}) {
			check(len(export_encode(pix, w, h, f, 0)) > 0, fmt.tprintf("%v export", f))
		}		// alpha that varies, so the predictor and the alpha channel both get exercised
		tp := make([]Color, w * h, context.temp_allocator)
		for &c, i in tp do c = Color{pix[i].r, pix[i].g, pix[i].b, u8(i * 7)}
		tif := export_encode(tp, w, h, .TIFF, 0)
		tb, tw, th, tok := decode_image(tif, ".tif")
		same := tok && tw == w && th == h
		if same {
			for c, i in tb do if c != tp[i] {same = false; break}
		}
		check(same, "tiff round trip")
		if tok do delete(tb)
	}

	// --- erase blend mode ------------------------------------------------------------
	{
		d := fresh(64, 64, white)
		doc_add_layer(d)
		tiles_fill(&d.layers[1].pix, red, {})
		doc_add_layer(d)
		tiles_set(&d.layers[2].pix, 10, 10, blue, {})
		tiles_set(&d.layers[2].pix, 11, 10, Color{0, 0, 0, 128}, {})
		d.layers[2].blend = .Erase
		doc_dirty_all(d)
		doc_refresh_comp(d)
		check(d.comp[10 * 64 + 10].a == 0 && d.comp[10 * 64 + 20] == red, "erase layer cuts through the layers below")
		check(abs(int(d.comp[10 * 64 + 11].a) - 127) <= 1, "erase strength follows the eraser layer's alpha")
		doc_merge_down(d)
		check(px(d, 1, 10, 10).a == 0 && px(d, 1, 20, 10) == red, "merging an erase layer erases the layer below")
	}

	// --- grid snapping --------------------------------------------------------------
	{
		d := fresh(95, 60, white)
		show_grid, snap_grid, grid_w, grid_h = true, true, 10, 20
		check(snap_pt({13, 7}) == Vec2{10, 0} && snap_pt({16, 11}) == Vec2{20, 20}, "points snap to grid intersections")
		check(snap_pt({93.5, 59}) == Vec2{95, 60}, "canvas edges snap like grid lines")
		snap_grid = false
		check(snap_pt({13, 7}) == Vec2{13, 7}, "no snapping when snap is off")
		snap_grid, show_grid = true, false
		check(snap_pt({13, 7}) == Vec2{13, 7}, "no snapping while the grid is hidden")
		show_grid = true
		// a freehand stroke snapped point by point paints along the grid lines
		paint_line(.Brush, red, snap_pt({12, 31}), snap_pt({48, 38}))
		check(px(d, 0, 30, 40) == red && px(d, 0, 30, 25) == white, "snapped stroke follows the grid line")
		// rotated 45 degrees about the centre: snapped points sit on the rotated lattice
		grid_w, grid_h, grid_angle = 10, 10, 45
		q := snap_pt({60, 33})
		c, ca, sa := grid_frame(d)
		u := Vec2{(q - c).x * ca + (q - c).y * sa, -(q - c).x * sa + (q - c).y * ca} + c
		frac :: proc(v: f32) -> f32 {return abs(v / 10 - math.round(v / 10))}
		check(frac(u.x) < 0.01 && frac(u.y) < 0.01 && vlen(q - Vec2{60, 33}) < 8, "rotated grid snapping")
		show_grid, grid_w, grid_h, grid_angle = false, 64, 64, 0
	}

	// --- shift-stepped sliders ---------------------------------------------------------
	{
		check(slider_chunk(37, 0, 359, " deg", 1) == 35 && slider_chunk(-12, -90, 90, "deg", 1) == -10, "angles snap to 5 degrees")
		check(slider_chunk(37, 0, 359, " deg", 1, 1) == 40 && slider_chunk(35, 0, 359, " deg", 1, -1) == 30, "shift+wheel steps 5 degrees")
		check(slider_chunk(47, 1, 100, "%", 1) == 45 && slider_chunk(1, 1, 100, "%", 1, 1) == 5, "percentages step by 5")
		check(slider_chunk(130, 0, 255, "", 1) == 130 && slider_chunk(134, 0, 255, "", 1) == 130, "0..255 steps by 10")
		check(slider_chunk(37, 1, 1000, "px", 2.5) == 40 && slider_chunk(140, 1, 1000, "px", 2.5) == 150, "sizes stair-step")
		check(slider_chunk(40, 1, 1000, "px", 2.5, 1) == 50 && slider_chunk(40, 1, 1000, "px", 2.5, -1) == 30, "sizes step to the next stair")
		check(slider_chunk(7, 1, 16, "", 1) == 7, "short ranges keep single steps")
	}

	// --- switches share the options bar ---------------------------------------------------
	{
		fresh(32, 32, white)
		show_grid, mirror_on = false, false
		tool_toggle(.Grid)
		check(show_grid && options_switch_on && options_switch == .Grid, "clicking Grid turns it on and shows its settings")
		select_tool(.Brush)
		check(show_grid && !options_switch_on, "picking a tool brings its settings back")
		tool_toggle(.Grid)
		check(show_grid && options_switch_on, "clicking Grid while it is on shows its settings")
		tool_toggle(.Grid)
		check(!show_grid && !options_switch_on, "clicking Grid again turns it off")
		tool_toggle(.Mirror)
		tool_toggle(.Mirror)
		check(!mirror_on && !options_switch_on, "Mirror switches the same way")
		tool_toggle(.Seamless)
		check(seamless_mode && options_switch_on && options_switch == .Seamless, "Tiled Mode is a switch too")
		run_cmd(.Tool_Seamless)
		check(!seamless_mode && !options_switch_on, "its command turns it off again")

		// a group of switches: its hotkey cycles Grid -> Mirror -> off
		append(&tool_groups, Tool_Group{last = .Grid})
		gi := len(tool_groups) - 1
		append(&tool_groups[gi].tools, Tool.Grid, Tool.Mirror)
		tool_group_activate(gi)
		check(show_grid && !mirror_on && options_switch == .Grid, "switch group hotkey turns on its first switch")
		tool_group_activate(gi)
		check(!show_grid && mirror_on && options_switch_on && options_switch == .Mirror, "pressing again moves on to the next switch")
		tool_group_activate(gi)
		check(!show_grid && !mirror_on, "after the last switch, the group turns off")
		tool_group_activate(gi)
		select_tool(.Brush)
		tool_group_activate(gi)
		check(!show_grid && !mirror_on, "pressed while using a tool, the hotkey turns the switch off")
		tool_group_activate(gi)
		check(show_grid && options_switch_on, "and the next press turns it back on")
		delete(tool_groups[gi].tools)
		pop(&tool_groups)
		show_grid, mirror_on = false, false
		options_show_tool()
	}

	// --- mirror painting ---------------------------------------------------------------
	{
		d := fresh(200, 100, white)
		mirror_on, mirror_count, mirror_angle, mirror_cx, mirror_cy = true, 1, 90, 0.5, 0.5
		paint_line(.Brush, red, {20, 30}, {60, 30})
		check(px(d, 0, 40, 30) == red && px(d, 0, 159, 30) == red && px(d, 0, 100, 30) == white, "one mirror paints the reflection")
		check(len(d.undo) == 1, "a mirrored stroke is one undo step")
		history_undo(d)
		// four mirrors: 8 copies around the centre
		mirror_count, mirror_angle = 4, 0
		paint_line(.Brush, red, {130, 50}, {140, 50}, 4)
		check(px(d, 0, 65, 50) == red && px(d, 0, 100, 15) == red && px(d, 0, 100, 85) == red, "four mirrors paint around the centre")
		history_undo(d)
		// wet oil: each copy keeps its own paint
		mirror_count, mirror_angle = 1, 90
		paint_line(.Oil, blue, {20, 60}, {60, 60})
		c0, c1 := px(d, 0, 40, 60), px(d, 0, 159, 60)
		check(c0.b > 150 && c1.b > 150, fmt.tprintf("mirrored oil paints both sides (%v / %v)", c0, c1))
		history_undo(d)
		// a filled polygon is filled on both sides
		set_fg(red)
		line_outline, line_fill = false, true
		append(&line_tool.pts, Vec2{10, 10}, Vec2{40, 10}, Vec2{25, 40})
		line_finish(true)
		check(px(d, 0, 25, 20) == red && px(d, 0, 174, 20) == red, "mirrored polygon fill")
		line_outline, line_fill = true, false
		mirror_on, mirror_count, mirror_angle = false, 1, 90
	}

	// --- perspective guides --------------------------------------------------------------
	{
		d := fresh(200, 100, white)
		d.zoom = 1
		saved := persp_vp
		persp_on, persp_snap, persp_points = true, true, 2
		persp_vp[0], persp_vp[1] = {-0.5, 0.5}, {1.5, 0.5} // (-100, 50) and (300, 50)
		on_line :: proc(a, b, q: Vec2) -> bool {
			u, v := b - a, q - a
			return abs(u.x * v.y - u.y * v.x) / max(vlen(u), 0.001) < 0.01
		}
		from := Vec2{100, 80}
		q := persp_project(d, from, {150, 73})
		check(on_line(from, persp_point(d, 1), q) && q.x > 140, "a stroke heading for a point follows its guide")
		q = persp_project(d, from, {102, 40})
		check(abs(q.x - 100) < 0.01 && abs(q.y - 40) < 0.1, "2-point: upright strokes stay upright")
		lock := -1
		q = persp_project(d, from, from + {2, 0}, &lock)
		check(q == from && lock == -1, "a stroke waits a few pixels before picking its guide")
		persp_project(d, from, from + {-40, -2}, &lock)
		q = persp_project(d, from, from + {0, -50}, &lock)
		check(lock == 0 && on_line(from, persp_point(d, 0), q), "a stroke keeps to the guide it picked")
		persp_snap = false
		check(persp_project(d, from, {102, 40}) == Vec2{102, 40}, "no snapping when snap is off")
		persp_snap, persp_points = true, 1
		persp_vp[0] = {0.5, 0.4}
		q = persp_project(d, {150, 80}, {190, 81})
		check(abs(q.y - 80) < 0.01, "1-point: level strokes stay level")
		q = persp_project(d, {150, 80}, {128, 66})
		check(on_line({150, 80}, {100, 40}, q), "1-point: strokes towards the point follow it")
		persp_points = 2
		persp_layout(2, 0.3)
		check(abs(persp_horizon_y(d) - 0.3) < 0.001 && persp_vp[0].x < 0 && persp_vp[1].x > 1, "default 2-point layout keeps the horizon height")
		persp_on = false
		tool_toggle(.Perspective)
		check(persp_on && persp_editing(), "clicking Perspective turns it on and shows its settings")
		tool_toggle(.Perspective)
		check(!persp_on && !options_switch_on, "clicking it again turns it off")
		persp_vp, persp_points, persp_snap = saved, 2, true
	}

	// --- line / polygon tool ---------------------------------------------------------
	{
		d := fresh(100, 100, white)
		set_fg(red)
		line_outline, line_fill = true, false
		append(&line_tool.pts, Vec2{10, 10}, Vec2{90, 10}, Vec2{90, 90})
		line_finish(false)
		check(!line_active() && len(d.undo) == 1, "a finished polyline is one undo step")
		check(px(d, 0, 50, 10) == red && px(d, 0, 90, 50) == red && px(d, 0, 50, 50) == white, "polyline paints straight segments")
		history_undo(d)
		line_fill = true
		append(&line_tool.pts, Vec2{20, 20}, Vec2{80, 20}, Vec2{80, 80}, Vec2{20, 80})
		line_finish(true)
		check(len(d.undo) == 1 && px(d, 0, 50, 50) == red && px(d, 0, 20, 50) == red && px(d, 0, 5, 50) == white, "closed polygon is filled and outlined in one step")
		history_undo(d)
		line_outline = false
		append(&line_tool.pts, Vec2{20, 20}, Vec2{80, 20}, Vec2{50, 80})
		line_finish(true)
		check(len(d.undo) == 1 && px(d, 0, 50, 40) == red && px(d, 0, 50, 19) == white, "fill without outline")
		line_outline, line_fill = true, false
	}

	// --- text character colors -------------------------------------------------------
	{
		d := fresh(400, 120, white)
		text_defaults_init()
		l := layer_make("Text", d.w, d.h)
		l.text = text_defaults
		l.text.on = true
		l.text.size = 40
		l.text.x, l.text.y = 10, 10
		text_color_all(&l.text, blue)
		append(&d.layers, l)
		d.active_layer = 1
		ti := &d.layers[1].text
		s := "MMMM MMMM"
		text_insert_bytes(ti, 0, transmute([]u8)s, 0)
		text_color_range(ti, 5, 9, red)
		check(ti.npal == 1 && text_char_color(ti, 0) == blue && text_char_color(ti, 6) == red, "color a range of text")
		text_render_layer(d, 1)
		count :: proc(d: ^Doc, x0, x1: int, c: Color) -> int {
			n := 0
			for y in 0 ..< d.h do for x in x0 ..< x1 {
				p := tiles_get(&d.layers[1].pix, x, y, {})
				if p.a == 255 && p.r == c.r && p.g == c.g && p.b == c.b do n += 1
			}
			return n
		}
		mx, _, _ := text_caret_xy(ti, 5) // where the red part starts
		mid := int(mx) - 1
		check(count(d, 0, mid, blue) > 100 && count(d, 0, mid, red) == 0 && count(d, mid, d.w, red) > 100 && count(d, mid, d.w, blue) == 0, "colored text renders in its colors")
		// inserting and deleting keeps each character's color
		text_insert_bytes(ti, 0, transmute([]u8)string("x"), 0)
		text_delete_range(ti, 0, 1)
		check(text_char_color(ti, 5) == red && text_char_color(ti, 4) == blue, "colors move with the text")
		text_delete_range(ti, 5, 9)
		check(ti.npal == 0, "unused text colors are dropped")
		text_color_range(ti, 0, 2, red)
		data := project_encode(d)
		nd, ok := project_decode(data)
		check(ok && nd.layers[1].text.npal == 1 && text_char_color(&nd.layers[1].text, 1) == red && text_char_color(&nd.layers[1].text, 3) == blue, "text colors are saved in projects")
		if ok do doc_destroy(nd)
	}

	// --- text to path ---------------------------------------------------------------
	{
		d := fresh(300, 120, white)
		text_defaults_init()
		mk :: proc(d: ^Doc, size: int, x, y: f32) -> int {
			l := layer_make("Text", d.w, d.h)
			l.text = text_defaults
			l.text.on = true
			l.text.size = size
			l.text.x, l.text.y = x, y
			text_color_all(&l.text, Color{30, 60, 220, 255})
			s := "Path"
			text_insert_bytes(&l.text, 0, transmute([]u8)s, 0)
			append(&d.layers, l)
			text_render_layer(d, len(d.layers) - 1)
			return len(d.layers) - 1
		}
		alpha_sum :: proc(d: ^Doc, li: int) -> (sum: int, partial: int) {
			for y in 0 ..< d.h do for x in 0 ..< d.w {
				a := int(tiles_get(&d.layers[li].pix, x, y, {}).a)
				sum += a
				if a > 0 && a < 255 do partial += 1
			}
			return
		}
		li := mk(d, 50, 20, 20)
		d.active_layer = li
		text_sum, _ := alpha_sum(d, li)
		check(doc_text_to_path(d) && d.layers[li].shape != nil && !d.layers[li].text.on, "text converts to a vector layer")
		path_sum, _ := alpha_sum(d, li)
		check(abs(path_sum - text_sum) * 100 < text_sum * 3, fmt.tprintf("the path looks like the text (%d vs %d)", path_sum, text_sum))
		// doubling the image redraws the outlines: ink scales by 4 and edges stay one pixel wide
		_, partial1 := alpha_sum(d, li)
		doc_image_size(d, 600, 240, .Bicubic)
		big_sum, partial2 := alpha_sum(d, li)
		check(d.layers[li].shape != nil && abs(big_sum - path_sum * 4) * 100 < path_sum * 4 * 3, "image size scales vector layers")
		check(partial2 < partial1 * 3, fmt.tprintf("scaled outlines stay sharp (%d edge pixels, was %d)", partial2, partial1))
		data := project_encode(d)
		nd, ok := project_decode(data)
		check(ok && nd.layers[li].shape != nil && len(nd.layers[li].shape.cmds) == len(d.layers[li].shape.cmds), "vector layers are saved in projects")
		if ok do doc_destroy(nd)
		history_undo(d)
		history_undo(d)
		check(d.w == 300 && d.layers[li].text.on && d.layers[li].shape == nil, "undo brings the text layer back")
		history_redo(d)
		// free transform at 2x scales the outlines, not the pixels
		before, _ := shape_bounds(d.layers[li].shape)
		check(xform_begin() && d.layers[li].shape != nil, "free transform keeps a vector layer")
		xform.sx, xform.sy = 2, 2
		xform_commit()
		after, _ := shape_bounds(d.layers[li].shape)
		check(d.layers[li].shape != nil && abs((after.x1 - after.x0) - 2 * (before.x1 - before.x0)) <= 4, "free transform scales vector outlines")
		history_undo(d)
		check(can_edit() && d.layers[li].shape == nil, "painting rasterises a vector layer")
	}

	// --- defaults ------------------------------------------------------------------
	{
		check(brush_default(.Brush).pressure == .Pen && brush_default(.Eraser).pressure == .Pen, "pen pressure is on by default")
		old := brush_to_ints(brush_default(.Brush))
		old[13] = int(Pressure.Off)
		check(brush_from_ints(brush_default(.Brush), old[:25]).pressure == .Pen, "old saved brushes get pen pressure")
		check(brush_from_ints(brush_default(.Brush), old[:]).pressure == .Off, "pressure turned off by the user stays off")
		d := doc_new_painting(40, 30, "two", white)
		check(len(d.layers) == 2 && d.active_layer == 1 && px(d, 1, 5, 5).a == 0 && px(d, 0, 5, 5) == white, "new painting has a clear layer over the background")
		doc_destroy(d)
	}

	// --- selections -----------------------------------------------------------------
	{
		d := fresh(80, 80, white)
		e := sel_ellipse(80, 80, {10, 10}, {70, 70})
		check(e[40 * 80 + 40] == 255 && e[0] == 0, "ellipse selection")
		edge := e[40 * 80 + 10]
		check(edge > 0 && edge < 255, "ellipse selection is anti-aliased")
		doc_sel_set(d, e)
		check(d.sel != nil && d.sel.bbox.x0 >= 9 && d.sel.bbox.x1 <= 71, "selection bounds")
		v := make([]u8, 80 * 80)
		copy(v, d.sel.v)
		mask_grow(v, 80, 80, 5)
		check(v[40 * 80 + 6] == 255, "grow selection")
		mask_grow(v, 80, 80, -10)
		check(v[40 * 80 + 12] == 0, "shrink selection")
		delete(v)
		poly := [?]Vec2{{10, 10}, {70, 10}, {40, 70}}
		pm := sel_polygon(80, 80, poly[:])
		check(pm[30 * 80 + 40] == 255 && pm[60 * 80 + 10] == 0, "lasso polygon")
		delete(pm)
	}

	// --- flipping and turning layers ------------------------------------------------
	{
		d := fresh(100, 60, {})
		tiles_set(&d.layers[0].pix, 50, 50, blue, {})
		doc_add_layer(d)
		check(d.active_layer == 1, "a new layer is active")
		// an L on layer 1: the box around it is x 10..11, y 10..12
		tiles_set(&d.layers[1].pix, 10, 10, red, {})
		tiles_set(&d.layers[1].pix, 11, 10, red, {})
		tiles_set(&d.layers[1].pix, 10, 12, blue, {})
		ok, _ := layer_transform(d, .Flip_H)
		check(ok && px(d, 1, 10, 10) == red && px(d, 1, 11, 10) == red && px(d, 1, 11, 12) == blue && px(d, 1, 10, 12).a == 0, "a layer flips around the middle of what it holds")
		check(px(d, 0, 50, 50) == blue, "flipping a layer leaves the others")
		history_undo(d)
		check(px(d, 1, 10, 12) == blue && px(d, 1, 11, 12).a == 0, "undo puts the flipped layer back")
		layer_transform(d, .Flip_V)
		check(px(d, 1, 10, 12) == red && px(d, 1, 11, 12) == red && px(d, 1, 10, 10) == blue, "a vertical layer flip")
		history_undo(d)
		// 2 wide and 3 tall turns into 3 wide and 2 tall around the same middle: the top left goes top right
		layer_transform(d, .Rot_CW)
		check(px(d, 1, 11, 10) == red && px(d, 1, 11, 11) == red && px(d, 1, 9, 10) == blue && px(d, 1, 10, 12).a == 0, "a layer turns a quarter clockwise")
		layer_transform(d, .Rot_CCW)
		check(px(d, 1, 10, 10) == red && px(d, 1, 11, 10) == red && px(d, 1, 10, 12) == blue && px(d, 1, 9, 10).a == 0, "and back counter-clockwise")
		layer_transform(d, .Rot_180)
		check(px(d, 1, 11, 12) == red && px(d, 1, 10, 12) == red && px(d, 1, 11, 10) == blue, "a layer turns upside down")
		layer_transform(d, .Rot_Any, 180)
		check(px(d, 1, 10, 10) == red && px(d, 1, 10, 12) == blue, "a turn by 180 degrees matches the quarter turns")
		for _ in 0 ..< 4 do history_undo(d)
		// with both selected they flip as one, around the middle of everything they hold
		layer_sel_add(d, 0)
		check(len(layers_selected(d)) == 2, "two layers selected")
		layer_transform(d, .Flip_H)
		check(px(d, 0, 10, 50) == blue && px(d, 1, 50, 10) == red && px(d, 1, 50, 12) == blue, "selected layers flip together")
		history_undo(d)
		d.layers[0].locked = true
		layer_transform(d, .Flip_H)
		check(px(d, 0, 50, 50) == blue && px(d, 1, 11, 12) == blue && px(d, 1, 10, 12).a == 0, "a locked layer is left alone, the others flip")
		history_undo(d)
		d.layers[1].locked = true
		ok, _ = layer_transform(d, .Flip_H)
		check(!ok, "nothing flips when every selected layer is locked")
		d.layers[0].locked, d.layers[1].locked = false, false
		// a mask goes along
		layer_sel_clear(d)
		d.active_layer = 1
		doc_add_mask(d, false)
		tiles_set(&d.layers[1].mask, 10, 12, Color{0, 0, 0, 255}, MASK_EMPTY)
		layer_transform(d, .Flip_H)
		check(tiles_get(&d.layers[1].mask, 11, 12, MASK_EMPTY).r == 0 && tiles_get(&d.layers[1].mask, 10, 12, MASK_EMPTY).r == 255, "a layer's mask flips with it")
		check(macro_def_find("layer.Rotate") != nil, "Rotate Layers by Angle is a macro node")
	}

	// --- the eraser's Match Last Brush ----------------------------------------------
	{
		brushes0, names0, tool0, last0 := brushes, brush_preset, cur_tool, last_brush_tool
		b := brush_builtins(.Eraser)
		check(len(b) > 1 && b[0].name == ERASER_MATCH, "the eraser's first preset is Match Last Brush")
		brushes[.Brush].size, brushes[.Brush].tip, brushes[.Brush].grain = 77, .Chalk, 40
		brushes[.Oil].size = 55
		cur_tool = .Brush
		name_set(&brush_preset[.Eraser], ERASER_MATCH)
		eraser_match_update()
		e := brushes[.Eraser]
		check(e.size == 77 && e.tip == .Chalk && e.grain == 40, "Match Last Brush gives the eraser the brush's settings")
		brushes[.Eraser].size = 12
		eraser_match_update()
		check(brushes[.Eraser].size == 12, "the eraser's own changes last while the brush stays the same")
		brushes[.Brush].size = 90
		eraser_match_update()
		check(brushes[.Eraser].size == 90, "the eraser follows the brush when it changes")
		cur_tool = .Oil
		eraser_match_update()
		check(brushes[.Eraser].size == 55 && last_brush_tool == .Oil, "picking the oil brush makes the eraser match it")
		cur_tool = .Smudge
		eraser_match_update()
		check(last_brush_tool == .Oil, "other tools aren't the last brush")
		name_set(&brush_preset[.Eraser], "Soft Eraser")
		brushes[.Oil].size = 33
		eraser_match_update()
		check(brushes[.Eraser].size == 55, "another eraser preset stops following the brush")
		eb: Brush
		cur: Name
		check(brush_from_preset(.Eraser, ERASER_MATCH, &eb, &cur) && eb.size == 33, "Match Last Brush is a preset by name too (workspaces, agents)")
		brushes, brush_preset, cur_tool, last_brush_tool = brushes0, names0, tool0, last0
	}

	// --- macros ---------------------------------------------------------------------
	{
		// every command is a node, is stood in for by a node with settings, or is left out on purpose
		for c in Cmd.None ..= Cmd.Tool_Seamless {
			if c == .None do continue
			_, covered := macro_cmd_id(c)
			for x in MACRO_CMD_NODES {
				if x.cmd != c do continue
				covered = true
				check(macro_def_find(x.id) != nil, fmt.tprintf("%s is a node", x.id))
			}
			for x in MACRO_CMD_EXCLUDED do if x == c do covered = true
			if c >= .Opacity_10 && c <= .Opacity_100 do covered = macro_def_find("brush.Opacity") != nil // one node with the opacity as its setting
			check(covered, fmt.tprintf("%v is a macro node, or left out on purpose", c))
		}
		ids := make(map[string]bool, context.temp_allocator)
		for &def in macro_catalogue() {
			check(!(def.id in ids), fmt.tprintf("one node is called %s", def.id))
			ids[def.id] = true
			check(def.name != "" && def.help != "" && def.category != "", fmt.tprintf("%s has a name, a category and tooltip text", def.id))
			for &st, i in def.settings {
				check(st.key != "" && st.name != "" && st.help != "", fmt.tprintf("%s: %s has a key, a name and tooltip text", def.id, st.name))
				for o in def.settings[i + 1:] do check(o.key != st.key, fmt.tprintf("%s: one setting is called %s", def.id, st.key))
				back, ok := macro_value_parse(&st, macro_value_text(&st, st.def))
				check(ok && back.num == st.def.num && back.col == st.def.col, fmt.tprintf("%s: the default of %s reads back", def.id, st.key))
			}
		}
		check(len(macro_def_find("fx.Gaussian_Blur").settings) == 1 && len(macro_def_find("fx.Levels").settings) == 6, "effect nodes take the settings of their windows")

		// setting values
		grow := macro_def_find("sel.Grow")
		v, ok := macro_value_parse(&grow.settings[0], "9999")
		check(ok && v.num == 500, "numbers are kept in range")
		v, ok = macro_value_parse(&grow.settings[0], "lots")
		check(!ok && v.num == 5, "text that is not a number gives the default")
		v, ok = macro_value_parse(&macro_def_find("file.Export").settings[1], "JPG")
		check(ok && Export_Format(int(v.num)) == .JPG, "choices are stored by name")
		v, ok = macro_value_parse(&macro_def_find("edit.Fill").settings[0], "#ff000080")
		check(ok && v.col == Color{255, 0, 0, 128}, "colors with alpha")

		// the file format
		m := macro_new("Round trip")
		a := macro_add_node(m, "sel.Grow", 200, 0)
		macro_set_arg(m, a, "px", "4")
		b := macro_add_node(m, "file.Export", 400, -50.5)
		macro_set_arg(m, b, "path", `{dir}/my "best" = pic.{ext}`)
		macro_link(m, macro_start(m), a.id)
		macro_link(m, a.id, b.id)
		t1 := strings.clone(macro_to_text(m), context.temp_allocator)
		m2, ok2 := macro_from_text(t1)
		check(ok2 && macro_to_text(m2) == t1, "a macro file reads back as it was written")
		pv, _ := macro_arg(macro_node(m2, b.id), "path")
		check(pv == `{dir}/my "best" = pic.{ext}`, "values with spaces, quotes and = survive the file")
		macro_free(m)
		macro_free(m2)
		_, bad_ok := macro_from_text("not a macro")
		check(!bad_ok, "other files are not read as macros")

		// running: one undo step
		d := fresh(40, 30, white)
		undo0 := len(d.undo)
		m = macro_new("Fill box")
		n1 := macro_add_node(m, "sel.Rect", 200, 0)
		for kv in ([?][2]string{{"x", "10"}, {"y", "5"}, {"w", "10"}, {"h", "10"}, {"units", "pixels"}}) do macro_set_arg(m, n1, kv[0], kv[1])
		n2 := macro_add_node(m, "edit.Fill", 400, 0)
		macro_set_arg(m, n2, "color", "#dc1e1e")
		n3 := macro_add_node(m, "cmd.Deselect", 600, 0)
		macro_link(m, macro_start(m), n1.id)
		macro_link(m, n1.id, n2.id)
		macro_link(m, n2.id, n3.id)
		rok, rmsg, _ := macro_run(m)
		check(rok, fmt.tprintf("a macro runs (%s)", rmsg))
		check(px(d, 0, 12, 7) == red && px(d, 0, 2, 2) == white && d.sel == nil, "the macro selected a box, filled it and deselected")
		check(len(d.undo) == undo0 + 1 && d.history_hold == 0, "a macro is one undo step")
		history_undo(d)
		check(px(d, 0, 12, 7) == white, "one undo takes the whole macro back")
		history_redo(d)
		check(px(d, 0, 12, 7) == red, "redo brings it back")

		// Brush Preset: a tool's preset, by the tool's name, and the tool picked
		{
			saved_b, saved_p, saved_t := brushes, brush_preset, cur_tool
			pm := macro_new("Wash")
			pn := macro_add_node(pm, "brush.Preset", 200, 0)
			macro_set_arg(pm, pn, "tool", "Watercolor")
			macro_set_arg(pm, pn, "preset", "Wet-in-Wet")
			macro_link(pm, macro_start(pm), pn.id)
			pok, pmsg, _ := macro_run(pm)
			want := brush_default(.Watercolor)
			for p in presets do if p.tool == .Watercolor && p.name == "Wet-in-Wet" do want = p.b
			check(pok && brushes[.Watercolor] == want && name_str(&brush_preset[.Watercolor]) == "Wet-in-Wet" && cur_tool == .Watercolor, fmt.tprintf("the Brush Preset node gives the tool its preset and picks it (%s)", pmsg))
			macro_set_arg(pm, pn, "preset", "No Such Brush")
			pok, pmsg, _ = macro_run(pm)
			check(!pok && strings.contains(pmsg, "Round Wash"), "a preset the tool doesn't have stops the macro and lists the ones it has")
			brushes, brush_preset, cur_tool = saved_b, saved_p, saved_t
		}

		// a failing step puts everything back and says where it stopped
		undo1 := len(d.undo)
		bad := macro_new("Fails")
		f1 := macro_add_node(bad, "edit.Fill", 200, 0)
		macro_set_arg(bad, f1, "color", "#1e3cdc")
		f2 := macro_add_node(bad, "sel.Grow", 400, 0)
		macro_link(bad, macro_start(bad), f1.id)
		macro_link(bad, f1.id, f2.id)
		fok, fmsg, fat := macro_run(bad)
		check(!fok && fat == f2.id && strings.contains(fmsg, "no selection"), "a failing step stops the macro and names the step")
		check(px(d, 0, 2, 2) == white && len(d.undo) == undo1 && d.history_hold == 0, "a failed macro leaves the painting as it was")

		// macros that can't run don't touch the painting
		unk := macro_new("Unknown")
		u := macro_add_node(unk, "cmd.Nonsense", 200, 0)
		macro_link(unk, macro_start(unk), u.id)
		uok, umsg, _ := macro_run(unk)
		check(!uok && strings.contains(umsg, "cmd.Nonsense") && len(d.undo) == undo1, "a node this version doesn't know stops the macro before it starts")
		loop := macro_new("Loop")
		l1 := macro_add_node(loop, "cmd.Select_All", 200, 0)
		l2 := macro_add_node(loop, "cmd.Deselect", 400, 0)
		macro_link(loop, macro_start(loop), l1.id)
		macro_link(loop, l1.id, l2.id)
		macro_link(loop, l2.id, l1.id)
		lchain, lok, _ := macro_chain(loop)
		check(lok && len(lchain) == 0 && macro_prev(loop, l1.id) == l2.id, "a node takes one Document wire in: wiring into it replaces the old one, so the wire can't loop")

		// value wires: value nodes feed settings, and are worked out once per run
		vm := macro_new("Values")
		vn := macro_add_node(vm, "value.Number", 0, 100)
		macro_set_arg(vm, vn, "value", "3")
		vmath := macro_add_node(vm, "value.Math", 0, 200)
		macro_set_arg(vm, vmath, "op", "multiply")
		macro_set_arg(vm, vmath, "b", "4")
		macro_wire(vm, vn.id, vmath.id, "a")
		grow2 := macro_add_node(vm, "sel.Grow", 200, 0)
		macro_wire(vm, vmath.id, grow2.id, "px")
		rnd := macro_add_node(vm, "value.Random", 0, 300)
		macro_set_arg(vm, rnd, "min", "5")
		macro_set_arg(vm, rnd, "max", "7")
		run := macro_run_state(vm)
		gv, gok, _ := macro_node_values(&run, macro_node(vm, grow2.id), macro_def_find("sel.Grow"))
		check(gok && gv[0].num == 12, "a setting takes the value wired into it (3 x 4)")
		r1, _, _ := macro_eval(&run, rnd.id)
		r2, _, _ := macro_eval(&run, rnd.id)
		check(r1.num == r2.num && r1.num >= 5 && r1.num <= 7 && r1.num == math.floor(r1.num), "a value node gives one result per run, in its range")
		macro_wire(vm, vmath.id, vn.id, "value")
		macro_wire(vm, vn.id, vmath.id, "a")
		run2 := macro_run_state(vm)
		_, cok, cmsg := macro_eval(&run2, vmath.id)
		check(!cok && strings.contains(cmsg, "loop"), "values wired round in a loop are refused")
		macro_unwire(vm, vn.id, "value")
		wt := strings.clone(macro_to_text(vm), context.temp_allocator)
		vm2, _ := macro_from_text(wt)
		check(len(vm2.wires) == 2 && macro_wire_from(vm2, grow2.id, "px") == vmath.id, "value wires are saved in the file")
		check(macro_can_feed(.Number, .Choice) && macro_can_feed(.Number, .Bool) && !macro_can_feed(.Color, .Number) && !macro_can_feed(.Text, .Number), "which values can feed which settings")
		iv := macro_new("Info")
		info := macro_add_node(iv, "value.Info", 0, 100)
		macro_set_arg(iv, info, "what", "height")
		run3 := macro_run_state(iv)
		ih, _, _ := macro_eval(&run3, info.id)
		check(ih.num == f64(doc.h), "Document Info reads the open painting")
		vchain, _, vcmsg := macro_chain(vm)
		check(len(vchain) == 0 && vcmsg == "", "value nodes are not steps")
		macro_link(vm, macro_start(vm), vn.id)
		_, vbad, vbmsg := macro_chain(vm)
		check(!vbad && strings.contains(vbmsg, "Document wire"), "a value node on the Document wire is refused")
		for x in ([?]^Macro{vm, vm2, iv}) do macro_free(x)

		// effects take their settings from the node
		inv := macro_new("Invert")
		i1 := macro_add_node(inv, "fx.Invert", 200, 0)
		macro_link(inv, macro_start(inv), i1.id)
		before := px(d, 0, 2, 2)
		iok, _, _ := macro_run(inv)
		after := px(d, 0, 2, 2)
		check(iok && after.r == 255 - before.r && after.b == 255 - before.b, "an effect node applies its effect")

		// recording keeps the commands used, not view changes or a running macro's own steps
		macro_record_start()
		run_cmd(.Select_All)
		run_cmd(.Toggle_Onion)
		run_cmd(.Toggle_Onion)
		macro_run(inv)
		rec := macro_record_stop()
		rchain, rcok, _ := macro_chain(rec)
		check(rec != nil && rcok && len(rchain) == 1 && rchain[0].kind == "cmd.Select_All", "recording keeps only the commands that are steps")
		macro_free(rec)
		macro_record_start()
		check(macro_record_stop() == nil, "a recording with no steps makes no macro")

		// macro groups: the hotkey runs the selected macro, then selects the next
		fg0 := fg
		ma := macro_new("Mark A")
		x := macro_add_node(ma, "color.Foreground", 200, 0)
		macro_set_arg(ma, x, "color", "#010203")
		macro_link(ma, macro_start(ma), x.id)
		mb := macro_new("Mark B")
		y := macro_add_node(mb, "color.Foreground", 200, 0)
		macro_set_arg(mb, y, "color", "#040506")
		macro_link(mb, macro_start(mb), y.id)
		append(&macro_lib, ma, mb)
		tool_groups_default()
		grp: Tool_Group
		for nm in ([2]string{"Mark A", "Mark B"}) {
			n: Name
			name_set(&n, nm)
			append(&grp.macros, n)
		}
		append(&tool_groups, grp)
		gi := len(tool_groups) - 1
		tool_group_activate(gi)
		check(fg == Color{1, 2, 3, 255} && tool_groups[gi].next_macro == 1, "a macro group's hotkey runs the selected macro and selects the next")
		tool_group_activate(gi)
		check(fg == Color{4, 5, 6, 255} && tool_groups[gi].next_macro == 0, "pressing it again runs the next macro, then starts over")
		tool_groups[gi].next_macro = 1
		saved := strings.clone(tool_groups_serialize(), context.temp_allocator)
		tool_groups_parse(saved)
		lg := &tool_groups[len(tool_groups) - 1]
		check(len(lg.macros) == 2 && name_str(&lg.macros[1]) == "Mark B" && lg.next_macro == 1, "macro groups are saved with the preferences")
		name_set(&lg.macros[1], "Missing")
		tool_group_activate(len(tool_groups) - 1)
		check(lg.next_macro == 1, "a macro that can't run stays selected")
		tool_groups_parse("49:0,1:::0:Paint:")
		check(len(tool_groups) == 1 && len(tool_groups[0].tools) == 2 && len(tool_groups[0].macros) == 0, "group preferences from before macros still load")
		tool_groups_default()
		set_fg(fg0)
		macros_clear()
		for mm in ([?]^Macro{m, bad, unk, loop, inv}) do macro_free(mm)

		// export paths
		d.path = strings.clone("C:/art/pic.ppnt")
		ep, epok, _ := macro_export_path(d, "{dir}/{name}_{frame}.{ext}", "png")
		check(epok && ep == "C:/art/pic_001.png", "export path templates")
		ep, epok, _ = macro_export_path(d, "out/{name}", "jpg")
		check(epok && ep == "C:/art/out/pic.jpg", "a relative export path goes next to the painting and gets its extension")
		check(export_path_template(d, "C:/art/pic.png") == "{dir}/{name}.png" && export_path_template(d, "D:/x/thing.png") == "D:/x/thing.png", "a recorded export works on other paintings")
		delete(d.path)
		d.path = ""
		_, epok, _ = macro_export_path(d, "{dir}/x.png", "png")
		check(!epok, "an unsaved painting has no {dir}")
		ep, epok, _ = macro_export_path(d, "C:/out/pic.png", "jpg")
		check(epok && ep == "C:/out/pic.jpg", "an export gets its format's extension")
		sv := macro_new("Save")
		s1 := macro_add_node(sv, "file.Save", 200, 0)
		macro_link(sv, macro_start(sv), s1.id)
		sok, smsg, _ := macro_run(sv)
		check(!sok && strings.contains(smsg, "never been saved"), "Save on a painting with no file and no file set says so")
		macro_free(sv)

		// branches: each starts from the document where the wire splits; branch 1 keeps its changes
		bm := macro_new("Branches")
		b1 := macro_add_node(bm, "cmd.Layer_New", 200, 0)
		b2 := macro_add_node(bm, "cmd.Layer_Del", 200, 100)
		bs := macro_start(bm)
		macro_link(bm, bs, b1.id)
		macro_link(bm, bs, b2.id)
		check(len(macro_nexts(bm, bs)) == 2 && macro_nexts(bm, bs)[0] == b1.id, "a node can send the Document wire to several, the top one first")
		layers0 := len(d.layers)
		doc_sel_clear(d) // the recording above selected everything
		_, bmsg, bat := macro_run(bm)
		check(bat == b2.id && strings.contains(bmsg, "only layer"), "each branch starts from the document as it was where the wire split")
		check(len(d.layers) == layers0, "a failed branch puts everything back")
		b2.kind = "cmd.Select_All"
		bok, bmsg2, _ := macro_run(bm)
		check(bok && len(d.layers) == layers0 + 1 && d.sel == nil, fmt.tprintf("branch 1 keeps its changes and the others are put back (%s)", bmsg2))
		check(macro_link_loops(bm, b1.id, b1.id) && !macro_link_loops(bm, b1.id, b2.id), "a wire back into its own branch is a loop")
		macro_free(bm)

		// picking layers by name, and settings that only show for one choice
		name_set(&d.layers[0].name, "Background")
		name_set(&d.layers[len(d.layers) - 1].name, "Hills")
		d.active_layer = 0
		check(layer_by_name(d, "hills") == len(d.layers) - 1 && layer_by_name(d, "back") == 0 && layer_by_name(d, "nope") < 0, "layers by name, any capitals, or part of it")
		pk := macro_new("Pick")
		p1 := macro_add_node(pk, "layer.Pick", 200, 0)
		macro_set_arg(pk, p1, "name", "Hills")
		macro_link(pk, macro_start(pk), p1.id)
		pok2, pmsg2, _ := macro_run(pk)
		check(pok2 && d.active_layer == len(d.layers) - 1, fmt.tprintf("Pick Layer by name (%s)", pmsg2))
		pdef := macro_def_find("layer.Pick")
		sugg := macro_suggest("layers")
		check(len(sugg) == len(d.layers) && sugg[0] == "Hills" && sugg[len(sugg) - 1] == "Background", "Pick Layer offers the painting's layers, top first")
		check(pdef.settings[1].suggest == "layers", "Pick Layer's Name has the list of layers")
		pvals := macro_node_own_values(p1, pdef)
		check(macro_setting_shown(pdef, &pdef.settings[1], pvals) && !macro_setting_shown(pdef, &pdef.settings[2], pvals), "Pick Layer shows Name, not Number, while it picks by name")
		macro_free(pk)

		// exporting one layer: its own pixels, not the picture
		lp, lw, lh := export_layer_pixels(d, len(d.layers) - 1, 100)
		fp, _, _ := export_frame_pixels(d, d.active_frame, 100)
		check(lw == d.w && lh == d.h && lp[0].a == 0 && fp[0].a == 255, "a layer exports alone, without the layers under it")
		delete(lp)
		delete(fp)

		// the node search: names, then choices picked in advance
		hits := macro_search("soft light")
		check(len(hits) > 0 && hits[0].def.id == "layer.Blend" && hits[0].def.settings[hits[0].setting].choices[hits[0].choice] == "Soft Light", "typing a blend mode finds Layer Blend Mode with it picked")
		hits = macro_search("png")
		check(len(hits) > 0 && hits[0].def.id == "file.Export" && hits[0].def.settings[hits[0].setting].choices[hits[0].choice] == "png", "typing a format finds Export set to it")
		hits = macro_search("gaussian")
		check(len(hits) > 0 && hits[0].def.id == "fx.Gaussian_Blur" && hits[0].setting < 0, "typing a node's name finds the node first")
		hits = macro_search("")
		check(len(hits) == len(macro_shared_defs()) - 1 + len(macro_catalogue()), "with nothing typed, every node but Start is offered")
		check(len(macro_search("zzzz")) == 0, "nothing matches nonsense")
	}

	// --- Smart Select ---------------------------------------------------------
	{
		saved := smart
		defer smart = saved
		W, H :: 20, 6
		pix := make([]Color, W * H, context.temp_allocator)
		// columns of gray: a step of 30 at x = 10, which a tolerance of 40 spreads across
		g :: proc(v: u8) -> Color {return {v, v, v, 255}}
		for y in 0 ..< H do for x in 0 ..< W do pix[y * W + x] = g(x < 10 ? 100 : 130)
		smart = Smart_Opts{tolerance = 40, contiguous = true, edge_strength = 90, snap_px = 6}
		m := smart_region(pix, W, H, 2, 2, &smart)
		check(m[2 * W + 18] == 255 && m[2 * W + 2] == 255, "with no edge bias it spreads like the wand")
		delete(m)
		smart.edges, smart.edge_mode = true, .Stop
		m = smart_region(pix, W, H, 2, 2, &smart)
		check(m[2 * W + 2] == 255 && m[2 * W + 9] > 0 && m[2 * W + 12] == 0 && m[2 * W + 18] == 0, "Stop at edges: it reaches the edge and doesn't spread past it")
		delete(m)

		// the curves, on separate pixels (not contiguous): gray clicked, then reddish, bluish, dark, light, near
		cols := []Color{g(128), {168, 128, 128, 255}, {128, 128, 168, 255}, g(28), g(228), g(162)}
		smart = Smart_Opts{tolerance = 30, contiguous = false}
		m = smart_region(cols, len(cols), 1, 0, 0, &smart)
		check(m[0] == 255 && m[1] == 0 && m[2] == 0, "a difference of 40 is beyond a tolerance of 30")
		delete(m)
		smart.curve_on[.Hue] = true
		smart_curve_set(&smart.curves[.Hue], "0,255 40,255 80,128 255,128")
		m = smart_region(cols, len(cols), 1, 0, 0, &smart)
		check(m[1] == 255 && m[2] == 0, "Tolerance by hue: raised for reds, the reddish pixel joins and the bluish one doesn't")
		delete(m)
		smart = Smart_Opts{tolerance = 60, contiguous = false}
		smart.curve_on[.Light] = true
		smart_curve_set(&smart.curves[.Light], "0,0 255,255")
		cols[0] = g(128)
		cols[3], cols[4] = g(28), g(228) // both 100 away
		smart.tolerance = 60
		m = smart_region(cols, len(cols), 1, 0, 0, &smart)
		check(m[3] == 0 && m[4] == 255, "Tolerance by brightness: less for the dark pixel, more for the light one")
		delete(m)
		smart = Smart_Opts{tolerance = 40, contiguous = false}
		smart.curve_on[.Falloff] = true
		smart_curve_set(&smart.curves[.Falloff], "0,255 128,255 255,0")
		m = smart_region(cols, len(cols), 1, 0, 0, &smart)
		check(m[0] == 255 && m[5] > 0 && m[5] < 200, "Falloff: the clicked color fully, a color near the tolerance only partly")
		delete(m)

		// snapping: 100 up to x = 5, 140 up to x = 9 (beyond the tolerance), then a strong edge to 230
		for y in 0 ..< H do for x in 0 ..< W do pix[y * W + x] = g(x <= 5 ? 100 : x <= 9 ? 140 : 230)
		smart = Smart_Opts{tolerance = 30, contiguous = true, edge_strength = 50, snap_px = 6}
		m = smart_region(pix, W, H, 1, 2, &smart)
		check(m[2 * W + 5] == 255 && m[2 * W + 7] == 0, "without snapping the area stops where the color changes")
		delete(m)
		smart.edges, smart.edge_mode = true, .Snap
		m = smart_region(pix, W, H, 1, 2, &smart)
		check(m[2 * W + 7] > 0 && m[2 * W + 8] > 0 && m[2 * W + 11] == 0 && m[2 * W + 15] == 0, "Snap to edges: the outline moves out onto the strong edge nearby")
		delete(m)
		smart.snap_px = 1
		m = smart_region(pix, W, H, 1, 2, &smart)
		check(m[2 * W + 8] == 0, "an edge farther than the snap distance is left alone")
		delete(m)

		// a click with the tool, and redoing it with new settings
		d := fresh(W, H, g(100))
		for y in 0 ..< H do for x in 10 ..< W do tiles_set(&d.layers[0].pix, x, y, g(200), {})
		doc_touch_all(d)
		smart = Smart_Opts{tolerance = 30, contiguous = true}
		smart_click({2.5, 2.5}, .Replace)
		check(d.sel != nil && d.sel.v[2 * W + 5] == 255 && d.sel.v[2 * W + 15] == 0, "a click selects the area around it")
		smart.tolerance = 120
		check(smart_apply() && d.sel.v[2 * W + 15] == 255, "changing a setting redoes the last click")
		smart_doc_closed(d)
		check(!smart_apply(), "a closed painting's click isn't redone")
	}

	check(icons_ok(), "the app icon is there at every size")

	// --- several layers selected ----------------------------------------------------
	{
		d := fresh(40, 30, white)
		for nm in ([3]string{"A", "B", "C"}) {
			doc_add_layer(d)
			name_set(&d.layers[d.active_layer].name, nm)
		}
		lname :: proc(d: ^Doc, i: int) -> string {return name_str(&d.layers[i].name)}
		tiles_set(&d.layers[1].pix, 1, 1, red, {})
		tiles_set(&d.layers[3].pix, 2, 2, blue, {})
		check(len(d.layers) == 4 && lname(d, 1) == "A" && lname(d, 3) == "C", "four layers to select from")
		d.active_layer = 1
		layer_sel_clear(d)
		check(!layer_sel_multi(d), "one layer selected at first")
		layer_sel_toggle(d, 3)
		check(layer_sel_multi(d) && d.active_layer == 3 && len(layers_selected(d)) == 2, "Ctrl-click adds a layer, which becomes the active one")
		layer_sel_toggle(d, 3)
		check(!layer_sel_multi(d) && d.active_layer == 1, "Ctrl-click again takes it out")
		layer_sel_toggle(d, 3)
		d.active_layer = 2
		check(!layer_sel_multi(d), "another layer made active some other way ends the selection")
		d.active_layer = 3
		layer_sel_range(d, layer_rows(d), 1)
		check(len(layers_selected(d)) == 3 && d.active_layer == 1, "Shift-click selects the run of rows")

		// Group: the selected layers, in their order, in one group where the top one was
		run_cmd(.Layer_Group)
		g := d.active_layer
		check(len(d.layers) == 5 && d.layers[g].is_group && g == 4 && !layer_sel_multi(d), "Group makes one group of the selected layers")
		check(d.layers[1].parent == d.layers[g].uid && d.layers[3].parent == d.layers[g].uid && lname(d, 1) == "A" && lname(d, 3) == "C", "they keep their order inside it")
		history_undo(d)
		check(len(d.layers) == 4 && d.layers[3].parent == 0, "one undo takes the group away")

		// Merge: two layers that aren't next to each other become one, where the top one was
		d.active_layer = 1
		layer_sel_clear(d)
		layer_sel_toggle(d, 3)
		run_cmd(.Layer_Merge)
		check(len(d.layers) == 3 && lname(d, 2) == "C" && lname(d, 1) == "B", fmt.tprintf("Merge makes one layer of the selected ones (%d layers)", len(d.layers)))
		check(px(d, 2, 1, 1) == red && px(d, 2, 2, 2) == blue, "the merged layer has both layers' pixels")
		history_undo(d)
		check(len(d.layers) == 4 && px(d, 1, 1, 1) == red, "one undo brings both back")

		// Duplicate and Delete
		d.active_layer = 1
		layer_sel_clear(d)
		layer_sel_toggle(d, 2)
		run_cmd(.Layer_Dup)
		check(len(d.layers) == 6 && len(layers_selected(d)) == 2, "Duplicate copies each selected layer, and selects the copies")
		run_cmd(.Layer_Del)
		check(len(d.layers) == 4 && lname(d, 1) == "A" && lname(d, 2) == "B", "Delete removes the selected layers")
		run_cmd(.Layer_Select_All)
		check(len(layers_selected(d)) == 4, "Select All Layers")
		run_cmd(.Layer_Del)
		check(len(d.layers) == 4, "deleting every layer is refused")
		run_cmd(.Layer_Deselect)
		check(!layer_sel_multi(d), "Deselect Layers")

		// a macro: pick layers by name, adding to the selection, then work on all of them
		mm := macro_new("Sel")
		n1 := macro_add_node(mm, "layer.Pick", 200, 0)
		macro_set_arg(mm, n1, "name", "A")
		n2 := macro_add_node(mm, "layer.Pick", 400, 0)
		macro_set_arg(mm, n2, "name", "C")
		macro_set_arg(mm, n2, "add", "1")
		n3 := macro_add_node(mm, "layer.Opacity", 600, 0)
		macro_set_arg(mm, n3, "opacity", "50")
		macro_link(mm, macro_start(mm), n1.id)
		macro_link(mm, n1.id, n2.id)
		macro_link(mm, n2.id, n3.id)
		mok, mmsg, _ := macro_run(mm)
		check(mok && len(layers_selected(d)) == 2 && d.active_layer == 3, fmt.tprintf("Pick Layer with Add to Selection (%s)", mmsg))
		check(d.layers[1].opacity == 127 && d.layers[3].opacity == 127 && d.layers[2].opacity == 255, "a layer setting goes on every selected layer")
		macro_free(mm)
		mm2 := macro_new("Named")
		q1 := macro_add_node(mm2, "layer.Pick", 200, 0)
		macro_set_arg(mm2, q1, "which", "all named")
		macro_set_arg(mm2, q1, "name", "a") // "A", "Background"
		macro_link(mm2, macro_start(mm2), q1.id)
		qok, qmsg, _ := macro_run(mm2)
		check(qok && len(layers_selected(d)) == 2 && layer_is_selected(d, 0) && layer_is_selected(d, 1), fmt.tprintf("Pick Layer: all named (%s)", qmsg))
		macro_free(mm2)
		sp := selected_layers_pixels(d)
		// A (red, at half opacity since the macro above) over the white Background; C's blue is left out
		check(sp[1 * d.w + 1].r > 200 && sp[1 * d.w + 1].g < 200 && sp[2 * d.w + 2] == white, "the selected layers export together, without the others")
		delete(sp)
	}

	// --- colors written as text, tool kinds, group order ------------------------
	{
		c, ok := css_color_parse("#f80")
		check(ok && c == Color{255, 136, 0, 255}, "#rgb")
		c, ok = css_color_parse("  rgba(255, 0, 0, 50%) ")
		check(ok && c == Color{255, 0, 0, 128}, "rgba() with a percentage")
		c, ok = css_color_parse("hsl(120 100% 25%)")
		check(ok && c == Color{0, 128, 0, 255}, "hsl() with spaces")
		c, ok = css_color_parse("CornflowerBlue")
		check(ok && c == Color{100, 149, 237, 255}, "a CSS color name, any capitals")
		c, ok = css_color_parse("0x336699")
		check(ok && c == Color{0x33, 0x66, 0x99, 255}, "0x hex")
		_, ok = css_color_parse("bad")
		check(!ok, "a short word is not a bare hex color")
		list := css_color_list("--accent: #264653; [\"2a9d8f\", 'e9c46a'], rgb(244, 162, 97) and tomato; dark-red")
		check(len(list) == 5 && list[0] == Color{0x26, 0x46, 0x53, 255} && list[3] == Color{244, 162, 97, 255} && list[4] == Color{255, 99, 71, 255}, fmt.tprintf("a pasted list of colors (%d)", len(list)))
		check(len(gpl_parse(gpl_text("x", list))) == 5, "a palette survives its .gpl file")
		check(palette_clean_name(" a/b:c? ") == "abc", "palette names are file names")

		tools := make([dynamic]Tool, context.temp_allocator)
		append(&tools, Tool.Select_Rect, Tool.Lasso, Tool.Move)
		tool_list_insert(&tools, .Smart_Select)
		tool_list_insert(&tools, .Select_Ellipse)
		tool_list_insert(&tools, .Hand)
		check(len(tools) == 6 && tools[0] == .Select_Rect && tools[1] == .Select_Ellipse && tools[2] == .Lasso && tools[3] == .Smart_Select && tools[4] == .Move && tools[5] == .Hand, fmt.tprintf("a tool added to a group goes beside its kind (%v)", tools[:]))
		check(group_index_moved(0, 0, 2) == 2 && group_index_moved(1, 0, 2) == 0 && group_index_moved(2, 0, 2) == 1 && group_index_moved(3, 0, 2) == 3, "group indices follow a move down")
		check(group_index_moved(2, 2, 0) == 0 && group_index_moved(0, 2, 0) == 1 && group_index_moved(-1, 2, 0) == -1, "group indices follow a move up")
	}

	selftest_brushes()
	selftest_blend()

	if fails == 0 {
		fmt.println("selftest: all passed")
	} else {
		fmt.printf("selftest: %d failure(s)\n", fails)
	}
	return fails
}

// Texture brushes: pictures, brush files, the library, favorites.
@(private = "file")
selftest_brushes :: proc() {
	white, ink := Color{255, 255, 255, 255}, Color{20, 40, 120, 255}
	brushes0, names0, tool0 := brushes, brush_preset, cur_tool
	defer brushes, brush_preset, cur_tool = brushes0, names0, tool0
	DIR :: "selftest-brushes/"
	lib_dir_override = fmt.aprintf("%s%s", gfx_data_dir(), DIR)
	defer {
		// only what this test wrote
		for sub in ([?]string{"pictures/", ""}) {
			dir := fmt.tprintf("%s%s", lib_dir_override, sub)
			files, _ := os.read_directory_by_path(dir, -1, context.temp_allocator)
			for f in files do if f.type != .Directory do os.remove(f.fullpath)
			os.remove(strings.trim_suffix(dir, "/"))
		}
		delete(lib_dir_override)
		lib_dir_override = ""
		brush_lib_refresh()
	}
	brush_lib_refresh()
	check(len(lib_brushes) == 0, "the library is empty without a folder")

	// a picture with an L in it: black on white, and in color on clear
	L :: proc(w, h: int, on, off: Color) -> []Color {
		p := make([]Color, w * h, context.temp_allocator)
		for &c, i in p {
			x, y := i % w, i / w
			c = x < w / 4 || y >= h * 3 / 4 ? on : off
		}
		return p
	}
	bw := L(64, 64, BLACK, white)
	png, ok := tip_png_make(bw, 64, 64, false, false)
	tip, iok := brush_img_add(.Tip, png)
	check(ok && iok && tip > 0, "a picture becomes a tip")
	again, _ := brush_img_add(.Tip, png)
	check(again == tip, "the same picture has the same id")
	as_tex, _ := brush_img_add(.Texture, png)
	check(as_tex != tip, "a picture used another way has another id")
	m := brush_img_get(tip)
	check(m != nil && m.w == 64 && img_at(&m.levels[0], -28, 0) > 0.99 && img_at(&m.levels[0], 20, -20) < 0.01, "black paints and white doesn't")
	check(img_at(&m.levels[0], -40, 0) == 0 && img_at(&m.levels[0], 0, 1000) == 0, "there is nothing outside a tip")
	_, blank := tip_png_make(L(8, 8, white, white), 8, 8, false, false)
	check(!blank, "an all white picture is no tip")
	cpng, _ := tip_png_make(L(64, 64, {200, 30, 30, 255}, {}), 64, 64, true, false)
	ctip, _ := brush_img_add(.Tip_Color, cpng)
	for id in brush_imgs do check(id > 0, "picture ids are positive numbers")
	for n in BUILTIN_TIPS do check(brush_img_get(builtin_img_id(n)) != nil, fmt.tprintf("the built-in tip %s is there", n))
	for n in BUILTIN_TEXTURES do check(brush_img_get(builtin_img_id(n)) != nil, fmt.tprintf("the built-in texture %s is there", n))

	// painting with it
	b := &brushes[.Brush]
	b^ = brush_default(.Brush)
	b.tip, b.tip_id, b.size, b.hardness, b.spacing, b.pressure = .Image, tip, 40, 100, 100, .Off
	d := fresh(200, 100, white)
	stroke_begin(.Brush, {50, 50}, ink)
	stroke_end()
	check(px(d, 0, 33, 40) == ink && px(d, 0, 60, 66) == ink && px(d, 0, 60, 40) == white, "a dab is the tip's picture")
	mirror0, count0, angle0, cx0 := mirror_on, mirror_count, mirror_angle, mirror_cx
	d = fresh(200, 100, white)
	mirror_on, mirror_count, mirror_angle, mirror_cx = true, 1, 0, 0.5
	stroke_begin(.Brush, {50, 50}, ink)
	stroke_end()
	mirror_on, mirror_count, mirror_angle, mirror_cx = mirror0, count0, angle0, cx0
	same_h, same_v := true, true // whichever way that mirror runs
	for y in 0 ..< 100 do for x in 0 ..< 200 {
		c := int(px(d, 0, x, y).r)
		if abs(c - int(px(d, 0, 199 - x, y).r)) > 40 do same_h = false
		if abs(c - int(px(d, 0, x, 99 - y).r)) > 40 do same_v = false
	}
	check(same_h || same_v, "a mirrored dab is the mirror image of its picture")
	d = fresh(200, 100, white)
	b.tip_id, b.tip_color = ctip, true
	stroke_begin(.Brush, {50, 50}, ink)
	stroke_end()
	check(px(d, 0, 33, 40) == Color{200, 30, 30, 255} && px(d, 0, 60, 40) == white, "a color tip stamps its own colors")
	b.tip_id = 12345
	stroke_begin(.Brush, {150, 50}, ink)
	stroke_end()
	check(px(d, 0, 150, 50) == ink, "a brush whose picture is gone paints with a round tip")

	// a texture: half high points, half hollows, 32 px each
	stripes := make([]Color, 64 * 64, context.temp_allocator)
	for &c, i in stripes do c = i % 64 < 32 ? white : BLACK
	tpng, _ := texture_png_make(stripes, 64, 64, false, false)
	tex, _ := brush_img_add(.Texture, tpng)
	b^ = brush_default(.Brush)
	b.size, b.hardness, b.grain, b.tex_id, b.tex_cut, b.pressure = 30, 100, 100, tex, true, .Off
	d = fresh(256, 100, white)
	paint_line(.Brush, ink, {10, 50}, {240, 50})
	check(px(d, 0, 80, 50) == ink && px(d, 0, 48, 50) == white && px(d, 0, 112, 50) == white, "a texture's hollows stay bare")
	b.tex_scale = 50
	d = fresh(256, 100, white)
	paint_line(.Brush, ink, {10, 50}, {240, 50})
	check(px(d, 0, 72, 50) == ink && px(d, 0, 88, 50) == white && px(d, 0, 104, 50) == ink, "a texture's size can be changed")
	ramp := make([]Color, 64 * 64, context.temp_allocator)
	for &c, i in ramp do c = {u8(i % 64 * 4), u8(i % 64 * 4), u8(i % 64 * 4), 255}
	check(!texture_repeats(ramp, 64, 64) && texture_repeats(L(64, 64, white, white), 64, 64), "a picture with a seam is told from one that repeats")
	spng, _ := texture_png_make(ramp, 64, 64, false, true)
	spix, sw, sh, sok := stb_decode(spng)
	check(sok && texture_repeats(spix, sw, sh), "Seamless takes the seam away")
	delete(spix)

	// settings as a list of numbers, also one from before texture brushes
	b.angle_jitter, b.tip_id, b.tip, b.tip_color, b.blend_type, b.mixing, b.reach = 33, tip, .Image, true, .Dry, .Paint, 77
	v := brush_to_ints(b^)
	check(brush_from_ints(brush_default(.Brush), v[:]) == b^, "texture settings are saved and read back")
	old := brush_from_ints(brush_default(.Brush), v[:30])
	check(old.tex_scale == 100 && old.tip_id == 0 && old.reach == 40, "brush lists saved before texture brushes read as before")

	// a brush file, there and back
	l := Lib_Brush{name = "Test Brush", author = "Zoë \"Z\" O'Neil", license = "CC0", notes = "a\\b", tool = .Brush, b = b^}
	l.b.tex_id = tex
	file := brush_file_make({l})
	list, msg := brush_file_read(file)
	check(len(list) == 1 && msg == "", fmt.tprintf("a brush file reads back (%s)", msg))
	if len(list) == 1 {
		r := list[0]
		want := l.b
		// (the picture was saved as a plain tip, and is asked for as a color one)
		check(r.name == l.name && r.author == l.author && r.license == l.license && r.notes == l.notes && r.tool == .Brush, "with its name, author, license and notes")
		want.tip_id = r.b.tip_id
		check(r.b == want && brush_img_get(r.b.tip_id) != nil && r.b.tex_id == tex, "with its settings and pictures")
	}
	lib_brushes_free(&list)
	pencil: Brush
	cur: Name
	brush_from_preset(.Brush, "Pencil", &pencil, &cur)
	two := brush_file_make({{name = "A", tool = .Brush, b = pencil}, {name = "B", tool = .Blender, b = brush_default(.Blender)}})
	list, msg = brush_file_read(two)
	check(len(list) == 2 && list[0].b == pencil && list[1].tool == .Blender && list[1].b == brush_default(.Blender), "one file can hold several brushes")
	lib_brushes_free(&list)

	// files made by hand, and broken ones
	read_json :: proc(text: string, extra: ..Zip_File) -> (Lib_Brush, bool, string) {
		files := make([dynamic]Zip_File, context.temp_allocator)
		append(&files, Zip_File{"brush.json", transmute([]u8)text})
		append(&files, ..extra)
		list, msg := brush_file_read(zip_make(files[:]))
		if len(list) == 0 do return {}, false, msg
		return list[0], true, msg
	}
	r, rok, rmsg := read_json(`{"format":"pangolin-brush","name":"a/b|c","tool":"smudge","what":{"x":[1]},"settings":{"size":99999,"opacity":-5,"flow":"no","hardness":33.6,"new_thing":1}}`)
	check(rok && r.name == "abc" && r.tool == .Smudge && r.b.size == BRUSH_MAX && r.b.opacity == 1 && r.b.flow == brush_default(.Smudge).flow && r.b.hardness == 34, fmt.tprintf("a brush file made by hand: unknown settings are ignored, wrong ones kept in range (%s)", rmsg))
	r, rok, rmsg = read_json(`{"format":"pangolin-brush","name":"P","tip":{"image":"tip.png"}}`, Zip_File{"tip.png", png})
	check(rok && r.b.tip == .Image && r.b.tip_id == tip && r.tool == .Brush, "a name and a tip are enough")
	_, rok, rmsg = read_json(`{"format":"pangolin-brush","tip":{"image":"tip.png"}}`)
	check(!rok && rmsg != "", "a missing picture is reported")
	_, rok, rmsg = read_json(`{"format":"pangolin-brush","version":2}`)
	check(!rok && strings.contains(rmsg, "newer"), "a file from a newer version is refused, saying so")
	_, rok, _ = read_json(`{"format":"something else"}`)
	check(!rok, "another kind of file is refused")
	_, rok, _ = read_json(`{"format":`)
	check(!rok, "broken settings are refused")
	hurt := slice.clone(file, context.temp_allocator)
	seed: u64 = 77
	for i in 0 ..< 400 {
		// cut short, or with bytes changed: refused or read, never a crash
		copy(hurt, file)
		n := len(hurt)
		if i % 2 == 0 {
			n = int(rand_f(&seed) * f32(n))
		} else {
			for _ in 0 ..< 3 do hurt[int(rand_f(&seed) * f32(n - 1))] = u8(rand_f(&seed) * 255)
		}
		bad, _ := brush_file_read(hurt[:n])
		for x in bad do if x.b.tip == .Image do brush_img_get(x.b.tip_id)
		lib_brushes_free(&bad)
	}

	// GIMP brushes
	gbr := make([dynamic]u8, context.temp_allocator)
	for x in ([?]u8{29, 2, 4, 2, 1}) do append(&gbr, 0, 0, 0, x)
	append(&gbr, "GIMP")
	append(&gbr, 0, 0, 0, 12, 0)
	append(&gbr, 0, 50, 100, 255, 1, 2, 3, 4)
	gp, gw, gh, gs, gok := gbr_decode(gbr[:])
	check(gok && gw == 4 && gh == 2 && gs == 12 && gp[3].a == 255 && gp[4].a == 1, "a GIMP brush is read")
	delete(gp)
	_, _, _, _, gok = gbr_decode(gbr[:len(gbr) - 1])
	check(!gok, "a GIMP brush cut short is refused")

	// the library
	name, saved := brush_lib_save(l)
	check(saved && name == "Test Brush" && len(lib_brushes) == 1 && lib_brush_find(.Brush, name) == 0, "a brush is saved to the library")
	eb: Brush
	check(brush_from_preset(.Brush, name, &eb, &cur) && eb.size == l.b.size && eb.tip == .Image, "library brushes are presets of their tool")
	tb := l
	tb.b.size = 71
	name, saved = brush_lib_save(tb)
	check(saved && name == "Test Brush 2" && len(lib_brushes) == 2, "a second brush of the same name gets a number")
	tb.name = "Pencil"
	name, _ = brush_lib_save(tb)
	check(name == "Pencil 2", "a library brush can't take a built-in one's name")
	added, had, _, first, _ := brush_import_data(brush_file_make({l}))
	check(added == 0 && had == 1 && first == "Test Brush" && len(lib_brushes) == 3, "importing a brush twice adds it once")
	os.make_directory_all(brush_lib_dir())
	write_file(fmt.tprintf("%spair.pbrush", brush_lib_dir()), two)
	brush_lib_refresh()
	check(len(lib_brushes) == 5, "a file with several brushes can be put in the folder")
	check(brush_lib_delete(lib_brush_find(.Brush, "A")) && lib_brush_find(.Brush, "A") < 0 && lib_brush_find(.Blender, "B") >= 0, "deleting one of them keeps the others")
	// edited: the same file, under a new name
	i := lib_brush_find(.Brush, "Test Brush 2")
	path := strings.clone(lib_brushes[i].path, context.temp_allocator)
	eb = brush_default(.Brush)
	eb.size = 5
	name, saved = brush_lib_save({name = "Renamed", tool = .Brush, b = eb}, path)
	check(saved && name == "Renamed" && lib_brush_find(.Brush, "Test Brush 2") < 0 && !os.exists(path) && len(lib_brushes) == 4, "an edited brush replaces its file")
	path = strings.clone(lib_brushes[lib_brush_find(.Brush, "Renamed")].path, context.temp_allocator)
	eb.size = 6
	name, saved = brush_lib_save({name = "Renamed", tool = .Brush, b = eb}, path)
	check(saved && name == "Renamed" && lib_brushes[lib_brush_find(.Brush, "Renamed")].b.size == 6, "and keeps its name when that stays the same")

	// a picture still in use outlives its brush file
	for x in 0 ..< len(lib_brushes) do if lib_brushes[x].b.tex_id == tex {
		brush_lib_delete(x)
		break
	}
	for lib_brush_find(.Brush, "Pencil 2") >= 0 do brush_lib_delete(lib_brush_find(.Brush, "Pencil 2"))
	brushes[.Brush] = brush_default(.Brush)
	brushes[.Brush].tex_id = tex
	brush_pictures_keep()
	delete_key(&brush_imgs, tex)
	brush_lib_refresh()
	check(brush_img_get(tex) != nil, "a picture in use is kept when its brush is deleted")

	// favorites
	fav_clear()
	defer fav_clear()
	brush_from_preset(.Brush, "Sponge", &brushes[.Brush], &brush_preset[.Brush])
	cur_tool = .Brush
	fav_add_current()
	fav_add_current()
	check(len(favorites) == 1 && len(favorites[0].vals) == 0 && fav_find_brush(.Brush, "Sponge") == 0, "a preset is a favorite once, by its name")
	brushes[.Brush].size = 123
	fav_add_current()
	fav_add_current()
	check(len(favorites) == 3 && len(favorites[1].vals) == BRUSH_INTS && fav_label(&favorites[1]) != fav_label(&favorites[2]), "a changed brush is kept with its settings, under a name of its own")
	fav_add(.Tool, .Eraser, "")
	fav_add(.Effect, {}, FX_DEFS[Fx.Gaussian_Blur].name)
	fav_add(.Macro, {}, "No such macro")
	sb := strings.builder_make(context.temp_allocator)
	fav_prefs_write(&sb)
	n := len(favorites)
	fav_clear()
	lines := strings.to_string(sb)
	for line in strings.split_lines_iterator(&lines) {
		k, _, val := strings.partition(line, "=")
		fav_prefs_read(k, val)
	}
	for bad in ([?]string{"", "x", "9|0|a||", "0|999|a||", "0|7|a||", "0|0|||", "0|0|a|b|c|d|e"}) do fav_prefs_read("favorite", bad)
	check(len(favorites) == n && fav_label(&favorites[3]) == "Eraser" && fav_ok(&favorites[4]) && !fav_ok(&favorites[5]), "favorites are saved and read back, and broken lines ignored")
	brushes[.Brush] = brush_default(.Brush)
	fav_run(1)
	check(brushes[.Brush].size == 123 && name_str(&brush_preset[.Brush]) == "Sponge", "a favorite brings back its settings")
	fav_run(3)
	check(cur_tool == .Eraser, "a favorite tool is picked")
	fav_rename_brush(.Brush, "Sponge", "Renamed")
	check(fav_find_brush(.Brush, "Renamed") == 0 && fav_ok(&favorites[0]), "favorites follow a renamed brush")
}

// The Blend tool.
@(private = "file")
selftest_blend :: proc() {
	blue, yellow, red := Color{40, 90, 190, 255}, Color{240, 200, 50, 255}, Color{200, 40, 40, 255}
	brushes0 := brushes
	defer brushes = brushes0
	b := &brushes[.Blender]

	// the mixing spaces give back the colors they are given
	worst: [Blend_Mixing]int
	bl_tables_init()
	for m in Blend_Mixing do for r := 0; r < 256; r += 15 do for g := 0; g < 256; g += 15 do for bb := 0; bb < 256; bb += 15 {
		c := Color{u8(r), u8(g), u8(bb), 255}
		rgb, _ := bl_to_rgb(bl_from_color(c, m), m)
		for ch in 0 ..< 3 do worst[m] = max(worst[m], abs(int(rgb[ch] + 0.5) - int(c[ch])))
	}
	for w, m in worst do check(w == 0, fmt.tprintf("%v mixing gives back a color unchanged (off by up to %d)", m, w))

	halves :: proc(a, c: Color) -> ^Doc { // a on the left, c on the right, from x 100
		d := fresh(200, 100, a)
		for y in 0 ..< 100 do for x in 100 ..< 200 do tiles_set(&d.layers[0].pix, x, y, c, {})
		return d
	}
	for type in Blend_Type do for mix in Blend_Mixing {
		b^ = brush_default(.Blender)
		b.blend_type, b.mixing, b.size, b.strength = type, mix, 40, 80
		d := halves(blue, yellow)
		paint_line(.Blender, {}, {60, 50}, {140, 50})
		check(px(d, 0, 30, 50) == blue && px(d, 0, 100, 10) == yellow && px(d, 0, 99, 90) == blue, fmt.tprintf("%v, %v: blending stays under the brush", type, mix))
		check(px(d, 0, 60, 50) == blue && (type == .Smear || px(d, 0, 145, 50) == yellow), fmt.tprintf("%v, %v: an even color stays exactly the same", type, mix))
		n := 0
		for x in 80 ..< 120 do if c := px(d, 0, x, 50); c != blue && c != yellow do n += 1
		if type == .Dry {
			moved := 0
			for x in 80 ..< 100 do for y in 45 ..< 55 do if px(d, 0, x, y) == yellow do moved += 1
			check(n == 0 && moved > 5, fmt.tprintf("Dry moves grains without mixing them (%d mixed, %d moved)", n, moved))
		} else {
			check(n > 8, fmt.tprintf("%v, %v: the colors meet gradually (%d in between)", type, mix, n))
		}
	}
	mid :: proc(d: ^Doc) -> Color {return px(d, 0, 99, 50)}
	b^ = brush_default(.Blender)
	b.size, b.mixing = 40, .Paint
	d := halves(blue, yellow)
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	c := mid(d)
	check(c.g > c.r + 20 && c.g > c.b + 20, fmt.tprintf("mixed like paint, blue and yellow make green (got %v)", c))
	b.mixing = .Smooth
	d = halves(blue, yellow)
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	c = mid(d)
	check(int(luma(c)) > int(luma(blue)) + 15 && int(luma(c)) < int(luma(yellow)) - 15, fmt.tprintf("mixed smoothly, the middle is between the two in lightness (got %v)", c))

	// Color Only keeps light and dark; Soft Edges leaves faint detail alone
	b.blend_type, b.strength = .Tint, 100
	d = halves(blue, red)
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	c = px(d, 0, 95, 50)
	check(c != blue && abs(int(luma(c)) - int(luma(blue))) < 22, fmt.tprintf("Color Only keeps lightness (got %v)", c))
	b.blend_type, b.reach = .Edges, 30
	d = halves(blue, yellow)
	for y in 0 ..< 100 do for x in 0 ..< 100 do if (x + y) % 2 == 0 do tiles_set(&d.layers[0].pix, x, y, {44, 95, 196, 255}, {})
	paint_line(.Blender, {}, {30, 50}, {170, 50})
	check(px(d, 0, 50, 50) == Color{44, 95, 196, 255} && px(d, 0, 51, 50) == blue && mid(d) != blue, "Soft Edges softens an edge and leaves faint detail")

	// Smear drags along
	b^ = brush_default(.Blender)
	b.blend_type, b.size, b.strength, b.reach = .Smear, 30, 90, 0
	d = halves(red, blue)
	paint_line(.Blender, {}, {60, 50}, {150, 50})
	check(px(d, 0, 118, 50).r > 90, fmt.tprintf("Smear drags red into blue (got %v)", px(d, 0, 118, 50)))

	// next to clear pixels: thinner, not darker
	b^ = brush_default(.Blender)
	b.size = 40
	d = halves(red, {})
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	c = px(d, 0, 102, 50)
	check(c.a > 40 && c.a < 220 && abs(int(c.r) - 200) < 8 && c.g < 52, fmt.tprintf("blending into clear pixels keeps the color (got %v)", c))
	d = halves(red, {})
	d.layers[0].lock_alpha = true
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	check(px(d, 0, 102, 50).a == 0 && px(d, 0, 98, 50).a == 255, "Blend keeps locked transparency")

	// the selection, opacity and undo
	d = halves(blue, yellow)
	doc_sel_set(d, sel_rect(d.w, d.h, {0, 0}, {100, 100}))
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	check(px(d, 0, 101, 50) == yellow && px(d, 0, 98, 50) != blue, "Blend stays in the selection")
	history_undo(d)
	check(px(d, 0, 98, 50) == blue, "a blended stroke is undone")
	full, half: Color
	for o in ([?]int{100, 50}) {
		b.opacity = o
		d = halves(blue, yellow)
		paint_line(.Blender, {}, {100, 20}, {100, 80})
		if o == 100 do full = mid(d)
		else do half = mid(d)
	}
	b.opacity = 100
	check(abs(int(half.r) - (int(blue.r) + int(full.r)) / 2) <= 3, fmt.tprintf("half the opacity changes the color half as much (%v, %v)", half, full))

	// all layers: what is seen goes onto the empty layer above
	d = halves(blue, yellow)
	doc_add_layer(d)
	b.clone_merged = true
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	c = px(d, 1, 99, 50)
	check(px(d, 0, 99, 50) == blue && c.a > 150 && c != blue && px(d, 1, 20, 50).a == 0, fmt.tprintf("All layers blends onto the layer above (got %v)", c))
	b.clone_merged = false

	// tiled mode: the canvas edges meet
	seamless0 := seamless_mode
	seamless_mode = true
	d = halves(blue, yellow)
	paint_line(.Blender, {}, {0, 20}, {0, 80})
	check(px(d, 0, 0, 50) != blue && px(d, 0, 199, 50) != yellow, "in Tiled Mode it blends across the canvas edge")
	seamless_mode = seamless0

	// a mask
	d = halves(blue, yellow)
	doc_add_mask(d, false)
	d.edit_mask = true
	paint_line(.Blender, {}, {100, 20}, {100, 80})
	check(px(d, 0, 99, 50) == blue, "on a mask, the layer's colors are left alone")
}

// Opens any supported file and exports it flattened (`--convert in out.png`), listing its layers;
// a headless check of the file readers.
convert_file :: proc(src, dst: string) -> int {
	brush_init()
	d, err := doc_load(src)
	if err != "" {
		fmt.eprintln(err)
		return 1
	}
	fmt.printf("%s: %dx%d, %d layer(s)\n", path_basename(src), d.w, d.h, len(d.layers))
	for &l, i in d.layers {
		fmt.printf("  %d %q opacity %d %v%s%s%s\n", i, name_str(&l.name), l.opacity, l.blend, l.visible ? "" : " hidden", l.has_mask ? " mask" : "", l.text.on ? " text" : (l.shape != nil ? " vector" : ""))
	}
	f := Export_Format.PNG
	for e, k in EXPORT_EXT {
		if int(k) < EXPORT_STILL_FORMATS && lower_ext(dst) == fmt.tprintf(".%s", e) do f = k
	}
	data := lower_ext(dst) == ".ppnt" ? project_encode(d) : export_encode(doc_flat(d, context.temp_allocator), d.w, d.h, f, 90)
	if data == nil || !write_file(dst, data) {
		fmt.eprintln("cannot write", dst)
		return 1
	}
	return 0
}

// Paints one sample stroke per brush preset onto a sheet (`--brush-sheet out.png`),
// for eyeballing brush quality at 100%.
brush_sheet :: proc(path: string) -> int {
	brush_init()
	row_h := 90
	w, h := 900, row_h * len(presets)
	d := doc_new_filled(w, h, "sheet", Color{244, 240, 230, 255})
	append(&docs, d)
	doc = d
	bands := [?]Color{{196, 58, 46, 255}, {236, 196, 60, 255}, {52, 100, 180, 255}, {30, 30, 34, 255}}
	cols := [?]Color{{30, 30, 34, 255}, {178, 52, 40, 255}, {40, 92, 170, 255}, {60, 130, 70, 255}}
	for p, i in presets {
		y0 := i * row_h
		// blending tools get color bands to work on
		if p.tool != .Brush && p.tool != .Oil && p.tool != .Watercolor {
			for y in y0 + 8 ..< y0 + row_h - 8 {
				for x in 160 ..< w {
					tiles_set(&d.layers[0].pix, x, y, bands[((x - 160) * len(bands)) / (w - 160)], {})
				}
			}
		} else {
			// a half-dark stripe to show coverage and mixing
			for y in y0 + 8 ..< y0 + row_h - 8 {
				for x in 520 ..< w {
					tiles_set(&d.layers[0].pix, x, y, Color{70, 60, 110, 255}, {})
				}
			}
		}
		brushes[p.tool] = p.b
		brushes[p.tool].size = min(p.b.size, row_h - 30)
		if p.tool == .Clone {
			clone_src_pt = Vec2{170, f32(y0 + row_h / 2)}
			clone_src_set, clone_realign = true, true
		}
		pts := 120
		for k in 0 ..= pts {
			u := f32(k) / f32(pts)
			pt := Vec2{170 + u * f32(w - 200), f32(y0 + row_h / 2) + 22 * f32(math.sin(u * 9))}
			if p.tool == .Clone do pt.x = 320 + u * f32(w - 360)
			if k == 0 {
				stroke_begin(p.tool, pt, cols[i % len(cols)])
			} else {
				stroke_move(pt)
			}
		}
		stroke_end()
	}
	doc_dirty_all(d)
	doc_refresh_comp(d)
	// labels are rasterised straight into the image
	cp := make([]Color, w * h)
	defer delete(cp)
	copy(cp, d.comp)
	for p, i in presets {
		image_draw_text(cp, w, h, 8, i * row_h + row_h / 2 - 5, fmt.tprintf("%v: %s", p.tool, p.name), 14, BLACK)
	}
	return write_file(path, encode_png(cp, w, h)) ? 0 : 1
}

// Every icon at the sizes the UI draws it (1x, 2x and 3x) plus a large proof, and the logo (`--icon-sheet`).
icon_sheet :: proc(path: string) -> int {
	SIZES :: [?]int{12, 16, 24, 32, 36, 48, 96}
	COL :: 300
	PER_ROW :: 4
	row_h := 0
	for s in SIZES do row_h = max(row_h, s)
	row_h += 34
	rows := (len(Icon) + PER_ROW - 1) / PER_ROW
	w := PER_ROW * COL + 20
	logo_h := 280
	h := rows * row_h + logo_h + 20
	pix := make([]Color, w * h)
	defer delete(pix)
	for &p in pix do p = C_PANEL
	put :: proc(pix: []Color, w, h: int, src: []Color, sw, sh, x, y: int, tint: Color) {
		for yy in 0 ..< sh {
			for xx in 0 ..< sw {
				s := src[yy * sw + xx]
				px, py := x + xx, y + yy
				if s.a == 0 || px < 0 || py < 0 || px >= w || py >= h do continue
				d := &pix[py * w + px]
				k := f32(s.a) / 255 * f32(tint.a) / 255
				for ch in 0 ..< 3 {
					d[ch] = u8(f32(d[ch]) * (1 - k) + f32(s[ch]) * f32(tint[ch]) / 255 * k + 0.5)
				}
			}
		}
	}
	for ic in Icon {
		i := int(ic)
		ox := 10 + (i % PER_ROW) * COL
		oy := 10 + (i / PER_ROW) * row_h
		x := ox
		for s, k in SIZES {
			icon_px := svg_render(ICON_SVG[ic], s, s, context.temp_allocator)
			put(pix, w, h, icon_px, s, s, x, oy + 16 + (row_h - 34 - s) / 2, k == 1 ? C_ACCENT : C_TEXT)
			x += s + 4
		}
		image_draw_text(pix, w, h, ox, oy, fmt.tprintf("%v", ic), 14, C_TEXT_DIM)
	}
	ly := 10 + rows * row_h
	x := 10
	for s in ([?]int{16, 32, 48, 64, 128, 256}) {
		lp := logo_pixels_at(i32(s))
		put(pix, w, h, lp, s, s, x, ly, WHITE)
		x += s + 12
	}
	return write_file(path, encode_png(pix, w, h)) ? 0 : 1
}

// Rough timings for big canvases (`--bench`).
bench :: proc() -> int {
	brush_init()
	d := doc_new_filled(4000, 3000, "bench", Color{240, 234, 220, 255})
	append(&docs, d)
	doc = d
	run :: proc(name: string, t: Tool, size: int, n: int) {
		brushes[t].size = size
		t0 := now_s()
		if !stroke_begin(t, {200, 1500}, Color{120, 60, 30, 255}) do return
		for i in 1 ..= n {
			stroke_move(Vec2{200 + f32(i) * 3000 / f32(n), 1500 + 600 * f32(math.sin(f32(i) * 0.05))})
			doc_refresh_comp(doc)
		}
		stroke_end()
		dt := now_s() - t0
		fmt.printf("%s (%d px): %.2f ms/frame\n", name, size, dt * 1000 / f64(n))
	}
	// 120 frames covering 3000 px: ~25 px of mouse travel per frame
	run("Brush hard", .Brush, 40, 120)
	run("Brush soft", .Brush, 300, 120)
	run("Oil", .Oil, 80, 120)
	run("Oil big", .Oil, 250, 120)
	run("Smudge", .Smudge, 150, 120)
	for type in Blend_Type {
		brushes[.Blender] = brush_default(.Blender)
		brushes[.Blender].blend_type = type
		run(fmt.tprintf("Blend, %s", BLEND_TYPE_NAMES[type]), .Blender, 150, 120)
	}
	run("Blend big, Color Only", .Blender, 400, 120)
	for name in ([?]string{"Sponge", "Dry Bristles", "Canvas Rub"}) {
		brush_from_preset(.Brush, name, &brushes[.Brush], &brush_preset[.Brush])
		run(name, .Brush, 100, 120)
	}
	run("Watercolor", .Watercolor, 80, 120)
	run("Watercolor big", .Watercolor, 250, 120)
	brushes[.Watercolor].dry_paint = 0
	run("Watercolor into paint", .Watercolor, 80, 120)
	run("Watercolor big, into paint", .Watercolor, 250, 120) // over the strokes before, wet-in-wet
	brushes[.Watercolor].wet = 100
	run("Watercolor big, very wet", .Watercolor, 250, 120)
	t0 := now_s()
	doc_dirty_all(d)
	doc_refresh_comp(d)
	fmt.printf("full composite 12 MP: %.1f ms\n", (now_s() - t0) * 1000)
	t0 = now_s()
	data := project_encode(d)
	fmt.printf("save project: %.1f ms, %d KB\n", (now_s() - t0) * 1000, len(data) / 1024)
	return bench_animation(d)
}

// 12 frames of the 12 MP painting above, as an animation over a background usually is: every frame a
// copy of the last with a new stroke, over the opaque background and a full Multiply layer.
@(private = "file")
bench_animation :: proc(d: ^Doc) -> int {
	FRAMES :: 12
	doc_add_layer(d)
	tiles_fill(&d.layers[d.active_layer].pix, Color{200, 180, 150, 128}, {})
	d.layers[d.active_layer].blend = .Multiply
	doc_add_layer(d)
	t0 := now_s()
	for i in 0 ..< FRAMES {
		if i > 0 do doc_add_frame(d, true)
		paint_line(.Brush, Color{u8(40 + i * 15), 90, 200, 255}, {f32(200 + i * 250), 300}, {f32(600 + i * 250), 2700}, 60)
	}
	fmt.printf("make %d frames with a stroke each: %.1f ms\n", FRAMES, (now_s() - t0) * 1000)
	t0 = now_s()
	for _ in 0 ..< 100 {
		history_push(d)
		history_discard(d)
	}
	fmt.printf("undo snapshot of 12 frames: %.3f ms\n", (now_s() - t0) * 1000 / 100)
	t0 = now_s()
	for i in 0 ..< 120 do frame_switch(d, i % FRAMES)
	fmt.printf("swap frames: %.3f ms\n", (now_s() - t0) * 1000 / 120)
	buf := make([]Color, d.w * d.h)
	defer delete(buf)
	t0 = now_s()
	for f in 0 ..< FRAMES do frame_composite(d, f, buf)
	t1 := now_s()
	fmt.printf("composite one frame: %.1f ms\n", (t1 - t0) * 1000 / FRAMES)
	small := make([]Color, (d.w / 4 + 1) * (d.h / 4 + 1))
	defer delete(small)
	t0 = now_s()
	shrink_level(buf, d.w, d.h, 2, small)
	fmt.printf("shrink to a quarter: %.1f ms\n", (now_s() - t0) * 1000)

	if !gfx_init(APP_NAME, true, 1600, 1000) do return 1
	defer gfx_shutdown()
	gfx_set_scale(1)
	ui.scale = 1
	draw_frame :: proc(d: ^Doc, f, k: int, tex: Texture) {
		gfx_poll()
		gfx_begin(C_BG)
		dst := FRect{0, 0, f32(d.w) * d.zoom, f32(d.h) * d.zoom}
		draw_tex(tex, frame_cache_src(d, k), dst)
		gfx_present()
	}
	d.zoom = 0.25 // a 12 MP painting fit to a 1000 px high window
	k := frame_cache_level(d)
	// what playback would cost without the cache: the whole composite, uploaded every frame
	tc := tex_create(d.w, d.h, .Linear)
	defer tex_destroy(&tc)
	t0 = now_s()
	for f in 0 ..< FRAMES {
		frame_composite(d, f, buf)
		tex_update(tc, buf)
		gfx_poll()
		gfx_begin(C_BG)
		draw_tex(tc, {0, 0, f32(d.w), f32(d.h)}, {0, 0, f32(d.w) * d.zoom, f32(d.h) * d.zoom})
		gfx_present()
	}
	fmt.printf("playback frame, no cache: %.1f ms\n", (now_s() - t0) * 1000 / FRAMES)
	for pass in 0 ..< 3 {
		t0 = now_s()
		for f in 0 ..< FRAMES {
			frame_switch(d, f)
			draw_frame(d, f, k, frame_cache_tex(d, f, k))
		}
		fmt.printf("playback frame, cache pass %d: %.1f ms\n", pass + 1, (now_s() - t0) * 1000 / FRAMES)
	}
	return 0
}

now_s :: proc() -> f64 {
	return f64(time.now()._nsec) / 1e9
}
