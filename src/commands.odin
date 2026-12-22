package pangolin

import "core:fmt"

Cmd :: enum {
	None,
	// file
	New,
	Open,
	Save,
	Save_As,
	Place_Image,
	Export,
	Recent_Clear,
	Close_Doc,
	Exit,
	Swatches_Load,
	Swatches_Save,
	// edit
	Undo,
	Redo,
	Cut,
	Copy,
	Copy_Merged,
	Paste,
	Clear,
	Fill_Fg,
	Fill_Bg,
	Brush_Settings,
	Preferences,
	// image
	Image_Size,
	Canvas_Size,
	Crop_Sel,
	Trim,
	Rotate_CW,
	Rotate_CCW,
	Rotate_180,
	Rotate_Any,
	Flip_H,
	Flip_V,
	Flatten,
	Auto_Contrast,
	Curves,
	// layer
	Layer_New,
	Layer_Dup,
	Layer_Del,
	Layer_Up,
	Layer_Down,
	Layer_Merge,
	Layer_Text_To_Path,
	Layer_Rasterize,
	Layer_Props,
	Layer_Group_New,
	Layer_Group,
	Layer_Ungroup,
	Layer_Effects,
	Layer_Fx_Apply,
	Layer_Via_Copy,
	Layer_Via_Cut,
	Layer_Lock_Alpha,
	Layer_Select_All,
	Layer_Deselect,
	Layer_Channels,
	Layer_Flip_H,
	Layer_Flip_V,
	Layer_Rotate_CW,
	Layer_Rotate_CCW,
	Layer_Rotate_180,
	Layer_Rotate_Any,
	Channels_Raw,
	Mask_Add,
	Mask_From_Sel,
	Mask_Delete,
	Mask_Apply,
	Mask_Edit,
	Mask_Enable,
	// frame
	Frame_New,
	Frame_Dup,
	Frame_From_Visible,
	Frame_Del,
	Frame_Left,
	Frame_Right,
	Frame_Prev,
	Frame_Next,
	Frame_First,
	Frame_Last,
	Play,
	Tags,
	Frame_Props,
	Toggle_Onion,
	// select
	Select_All,
	Deselect,
	Invert_Sel,
	Select_Alpha,
	Feather,
	Grow,
	Shrink,
	// view
	Zoom_In,
	Zoom_Out,
	Zoom_Fit,
	Zoom_1,
	Zoom_2,
	Toggle_Pixel_Grid,
	Toggle_Thirds,
	Toggle_Grid,
	Toggle_Snap,
	Grid_Settings,
	Toggle_Mirror,
	Toggle_Perspective,
	Toggle_Navigator,
	Toggle_Canvas_Mode,
	Toggle_Seamless,
	Cycle_Canvas_Bg,
	UI_Scale,
	Toggle_Timeline,
	Toggle_Files,
	// help
	Help_Keys,
	About,
	// workspaces
	Ws_Manage,
	Ws_Import,
	Ws_Export,
	// macros
	Macro_Editor,
	Macro_Record,
	Macros,
	Macro_Import,
	// brushes
	Favorites,
	Favorite_Add,
	Brush_Library,
	Brush_Maker,
	Brush_From_Canvas,
	Texture_From_Canvas,
	Brush_Paint_Tip,
	Brush_Import,
	Brush_Export,
	// misc
	Swap_Colors,
	Default_Colors,
	Brush_Smaller,
	Brush_Bigger,
	Opacity_10,
	Opacity_20,
	Opacity_30,
	Opacity_40,
	Opacity_50,
	Opacity_60,
	Opacity_70,
	Opacity_80,
	Opacity_90,
	Opacity_100,
	// tools (must stay in the same order as `Tool`)
	Tool_Brush,
	Tool_Oil,
	Tool_Smudge,
	Tool_Eraser,
	Tool_Blur,
	Tool_Dodge,
	Tool_Clone,
	Tool_Bucket,
	Tool_Gradient,
	Tool_Picker,
	Tool_Text,
	Tool_Select_Rect,
	Tool_Select_Ellipse,
	Tool_Lasso,
	Tool_Wand,
	Tool_Move,
	Tool_Transform,
	Tool_Crop,
	Tool_Hand,
	Tool_Zoom,
	Tool_Line,
	Tool_Grid,
	Tool_Mirror,
	Tool_Perspective,
	Tool_Seamless,
	Tool_Smart_Select, // after the switches, as in `Tool`
	Tool_Watercolor,
	Tool_Blender,
	// adjustments and filters (must stay in the same order as `Fx`)
	Fx_First,
	Fx_Last = Fx_First + len(Fx) - 1,
	// saved and built-in workspaces, in the order of `ws_entries`
	Ws_First,
	Ws_Last = Ws_First + WS_MAX - 1,
	// the File menu's recent files, in the order of `recent_files`
	Recent_First,
	Recent_Last = Recent_First + RECENT_FILES_MAX - 1,
	// the macros in the Macros menu, in the order of `macro_lib`
	Macro_First,
	Macro_Last = Macro_First + MACRO_MENU_MAX - 1,
	// the favorites in the Brushes menu, in the order of `favorites`
	Fav_First,
	Fav_Last = Fav_First + FAV_MENU_MAX - 1,
}

MACRO_MENU_MAX :: 40

Shortcut :: struct {
	cmd:              Cmd,
	key:              KeyboardKey,
	ctrl, shift, alt: bool,
}

SHORTCUTS := [?]Shortcut {
	{.New, .N, true, false, false},
	{.Open, .O, true, false, false},
	{.Save, .S, true, false, false},
	{.Save_As, .S, true, true, false},
	{.Export, .E, true, true, false},
	{.Close_Doc, .W, true, false, false},
	{.Exit, .Q, true, false, false},
	{.Undo, .Z, true, false, false},
	{.Redo, .Y, true, false, false},
	{.Redo, .Z, true, true, false},
	{.Cut, .X, true, false, false},
	{.Copy, .C, true, false, false},
	{.Copy_Merged, .C, true, true, false},
	{.Paste, .V, true, false, false},
	{.Clear, .DELETE, false, false, false},
	{.Clear, .BACKSPACE, false, false, false},
	{.Fill_Fg, .BACKSPACE, false, false, true},
	{.Fill_Bg, .BACKSPACE, true, false, false},
	{.Brush_Settings, .F5, false, false, false},
	{.Brush_Library, .F6, false, false, false},
	{.Favorites, .F4, false, false, false}, // (not a letter: those can be tool groups' hotkeys, which come first)
	{.Image_Size, .I, true, false, true},
	{.Canvas_Size, .C, true, false, true},
	{.Auto_Contrast, .L, true, true, false},
	{.Curves, .M, true, false, false},
	{.Fx_First + Cmd(Fx.Levels), .L, true, false, false},
	{.Fx_First + Cmd(Fx.Hue_Saturation), .U, true, false, false},
	{.Fx_First + Cmd(Fx.Color_Balance), .B, true, false, false},
	{.Fx_First + Cmd(Fx.Desaturate), .U, true, true, false},
	{.Fx_First + Cmd(Fx.Invert), .I, true, false, false},
	{.Layer_New, .N, true, true, false},
	{.Layer_Group, .G, true, false, false},
	{.Layer_Ungroup, .G, true, true, false},
	{.Layer_Via_Copy, .J, true, false, false},
	{.Layer_Via_Cut, .J, true, true, false},
	{.Layer_Merge, .E, true, false, false},
	{.Layer_Select_All, .A, true, false, true},
	{.Layer_Lock_Alpha, .SLASH, false, false, false},
	{.Mask_Edit, .BACKSLASH, false, false, false},
	{.Frame_New, .N, false, false, true},
	{.Frame_Prev, .COMMA, false, false, false},
	{.Frame_Next, .PERIOD, false, false, false},
	{.Frame_First, .HOME, false, false, false},
	{.Frame_First, .COMMA, false, true, false},
	{.Frame_Last, .END, false, false, false},
	{.Frame_Last, .PERIOD, false, true, false},
	{.Play, .ENTER, false, false, false},
	{.Toggle_Onion, .O, false, false, true},
	{.Select_All, .A, true, false, false},
	{.Deselect, .D, true, false, false},
	{.Invert_Sel, .I, true, true, false},
	{.Feather, .F6, false, true, false},
	{.Zoom_In, .EQUAL, true, false, false},
	{.Zoom_In, .EQUAL, false, false, false},
	{.Zoom_In, .KP_ADD, false, false, false},
	{.Zoom_Out, .MINUS, true, false, false},
	{.Zoom_Out, .MINUS, false, false, false},
	{.Zoom_Out, .KP_SUBTRACT, false, false, false},
	{.Zoom_Fit, .ZERO, true, false, false},
	{.Zoom_1, .ONE, true, false, false},
	{.Zoom_2, .TWO, true, false, false},
	{.Toggle_Canvas_Mode, .TAB, false, false, false},
	{.Toggle_Pixel_Grid, .APOSTROPHE, true, true, false},
	{.Toggle_Thirds, .APOSTROPHE, true, false, false},
	{.Toggle_Grid, .SEMICOLON, true, false, false},
	{.Toggle_Snap, .SEMICOLON, true, true, false},
	{.Tool_Brush, .B, false, false, false},
	{.Tool_Oil, .N, false, false, false},
	{.Tool_Watercolor, .N, false, true, false},
	{.Tool_Smudge, .R, false, false, false},
	{.Tool_Blender, .B, false, true, false},
	{.Tool_Blur, .R, false, true, false},
	{.Tool_Eraser, .E, false, false, false},
	{.Tool_Dodge, .O, false, false, false},
	{.Tool_Clone, .S, false, false, false},
	{.Tool_Bucket, .G, false, false, false},
	{.Tool_Gradient, .G, false, true, false},
	{.Tool_Picker, .I, false, false, false},
	{.Tool_Text, .T, false, false, false},
	{.Tool_Select_Rect, .M, false, false, false},
	{.Tool_Select_Ellipse, .M, false, true, false},
	{.Tool_Lasso, .Q, false, false, false},
	{.Tool_Wand, .W, false, false, false},
	{.Tool_Smart_Select, .W, false, true, false},
	{.Tool_Move, .V, false, false, false},
	{.Tool_Transform, .T, false, true, false},
	{.Tool_Transform, .T, true, false, false},
	{.Tool_Crop, .C, false, false, false},
	{.Tool_Hand, .H, false, false, false},
	{.Tool_Zoom, .Z, false, false, false},
	{.Tool_Line, .L, false, false, false},
	{.Swap_Colors, .X, false, false, false},
	{.Default_Colors, .D, false, false, false},
	{.Brush_Smaller, .LEFT_BRACKET, false, false, false},
	{.Brush_Bigger, .RIGHT_BRACKET, false, false, false},
	{.Opacity_10, .ONE, false, true, false},
	{.Opacity_20, .TWO, false, true, false},
	{.Opacity_30, .THREE, false, true, false},
	{.Opacity_40, .FOUR, false, true, false},
	{.Opacity_50, .FIVE, false, true, false},
	{.Opacity_60, .SIX, false, true, false},
	{.Opacity_70, .SEVEN, false, true, false},
	{.Opacity_80, .EIGHT, false, true, false},
	{.Opacity_90, .NINE, false, true, false},
	{.Opacity_100, .ZERO, false, true, false},
	{.Help_Keys, .F1, false, false, false},
}

key_name :: proc(k: KeyboardKey) -> string {
	#partial switch k {
	case .A ..= .Z:
		return fmt.tprintf("%c", rune(int(k)))
	case .ZERO ..= .NINE:
		return fmt.tprintf("%c", rune(int(k)))
	case .F1 ..= .F12:
		return fmt.tprintf("F%d", int(k) - int(KeyboardKey.F1) + 1)
	case .DELETE:
		return "Del"
	case .TAB:
		return "Tab"
	case .BACKSPACE:
		return "Backspace"
	case .ESCAPE:
		return "Esc"
	case .ENTER:
		return "Enter"
	case .EQUAL:
		return "+"
	case .KP_ADD:
		return "Num+"
	case .MINUS:
		return "-"
	case .KP_SUBTRACT:
		return "Num-"
	case .APOSTROPHE:
		return "'"
	case .SEMICOLON:
		return ";"
	case .LEFT_BRACKET:
		return "["
	case .RIGHT_BRACKET:
		return "]"
	case .SLASH:
		return "/"
	case .BACKSLASH:
		return "\\"
	case .COMMA:
		return ","
	case .PERIOD:
		return "."
	case .HOME:
		return "Home"
	case .END:
		return "End"
	}
	return "?"
}

shortcut_text_for :: proc(s: Shortcut) -> string {
	return fmt.tprintf("%s%s%s%s", s.ctrl ? "Ctrl+" : "", s.shift ? "Shift+" : "", s.alt ? "Alt+" : "", key_name(s.key))
}

shortcut_text :: proc(cmd: Cmd) -> string {
	for s in SHORTCUTS {
		if s.cmd == cmd {
			return shortcut_text_for(s)
		}
	}
	return ""
}

cmd_repeats :: proc(c: Cmd) -> bool {
	#partial switch c {
	case .Brush_Smaller, .Brush_Bigger, .Undo, .Redo, .Zoom_In, .Zoom_Out, .Frame_Prev, .Frame_Next:
		return true
	}
	return false
}

shortcuts_update :: proc() {
	if macro_editor_on() do return // the node editor has the keyboard
	if ui.focus_id != 0 || dialog.kind != .None || popup.open || text_edit.active || text_end_time == ui.time {
		return
	}
	if tool_groups_key_capture() {
		return
	}
	if mirror_placing && IsKeyPressed(.ESCAPE) {
		mirror_placing = false
		return
	}
	// line in progress: Enter finishes, Esc cancels, Backspace takes back a point
	if line_active() {
		if IsKeyPressed(.ENTER) || IsKeyPressed(.KP_ENTER) {
			line_finish(false)
			return
		}
		if IsKeyPressed(.ESCAPE) {
			line_cancel()
			return
		}
		if IsKeyPressed(.BACKSPACE) {
			line_undo_point()
			return
		}
	}
	// pending transform / crop: Enter applies, Esc cancels
	if xform.active || crop.active {
		if IsKeyPressed(.ENTER) || IsKeyPressed(.KP_ENTER) {
			if xform.active do xform_commit()
			if crop.active do crop_commit()
			return
		}
		if IsKeyPressed(.ESCAPE) {
			if xform.active do xform_cancel()
			crop.active = false
			return
		}
	} else if IsKeyPressed(.ESCAPE) && doc.sel != nil {
		run_cmd(.Deselect)
		return
	}
	if drag.active || stroke.active {
		return
	}
	if tool_groups_hotkeys() {
		return
	}
	for s in SHORTCUTS {
		if !(IsKeyPressed(s.key) || (cmd_repeats(s.cmd) && IsKeyPressedRepeat(s.key))) {
			continue
		}
		if s.ctrl != ui.ctrl || s.shift != ui.shift || s.alt != ui.alt {
			continue
		}
		run_cmd(s.cmd)
		return
	}
	// nudge with arrow keys using the move tool
	if cur_tool == .Move {
		dx, dy := 0, 0
		if key_hit(.LEFT) do dx = -1
		if key_hit(.RIGHT) do dx = 1
		if key_hit(.UP) do dy = -1
		if key_hit(.DOWN) do dy = 1
		if dx != 0 || dy != 0 {
			st := ui.shift ? 10 : 1
			move_nudge(dx * st, dy * st)
		}
	}
}

select_tool :: proc(t: Tool) {
	options_show_tool() // picking a tool brings its settings back to the options bar
	if t != cur_tool {
		tools_commit_pending()
	}
	cur_tool = t
	if t == .Transform {
		xform_begin()
	}
}

run_cmd :: proc(cmd: Cmd) {
	d := doc
	if id, ok := macro_cmd_id(cmd); ok {
		macro_record(id)
	} else if cmd == .Save {
		macro_record("file.Save")
	} else if cmd >= .Opacity_10 && cmd <= .Opacity_100 {
		macro_record("brush.Opacity", "opacity", fmt.tprint((int(cmd) - int(Cmd.Opacity_10) + 1) * 10))
	}
	if cmd >= .Tool_Brush && cmd <= .Tool_Blender {
		select_tool_in_group(Tool(int(cmd) - int(Cmd.Tool_Brush)))
		return
	}
	// commands below act on the document; finish pending interactions first
	#partial switch cmd {
	case .Zoom_In, .Zoom_Out, .Zoom_Fit, .Zoom_1, .Zoom_2, .Toggle_Pixel_Grid, .Toggle_Thirds, .Toggle_Grid, .Toggle_Snap, .Grid_Settings, .Toggle_Mirror, .Toggle_Perspective, .Toggle_Navigator, .Toggle_Canvas_Mode, .Toggle_Seamless, .Cycle_Canvas_Bg, .UI_Scale, .Toggle_Timeline, .Toggle_Files, .Toggle_Onion, .Play, .Frame_Prev, .Frame_Next, .Frame_First, .Frame_Last, .Swap_Colors, .Default_Colors, .Brush_Smaller, .Brush_Bigger, .Help_Keys, .About, .Brush_Settings, .None:
	case .Opacity_10 ..= .Opacity_100, .Macro_Record, .Macros, .Macro_Import, .Macro_Editor:
	case .Favorites, .Favorite_Add, .Brush_Library, .Brush_Maker, .Brush_Import, .Brush_Export, .Fav_First ..= .Fav_Last:
	case:
		tools_commit_pending()
	}
	#partial switch cmd {
	case .Undo, .Redo:
		stop_playback()
	}
	if cmd >= .Fx_First && cmd <= .Fx_Last {
		fx_open(Fx(int(cmd) - int(Cmd.Fx_First)))
		return
	}
	if cmd >= .Ws_First && cmd <= .Ws_Last {
		workspace_apply_index(int(cmd) - int(Cmd.Ws_First))
		return
	}
	if cmd >= .Recent_First && cmd <= .Recent_Last {
		recent_open(int(cmd) - int(Cmd.Recent_First))
		return
	}
	if cmd >= .Macro_First && cmd <= .Macro_Last {
		if i := int(cmd) - int(Cmd.Macro_First); i < len(macro_lib) do macro_run_named(macro_lib[i].name)
		return
	}
	if cmd >= .Fav_First && cmd <= .Fav_Last {
		fav_run(int(cmd) - int(Cmd.Fav_First))
		return
	}
	if cmd >= .Opacity_10 && cmd <= .Opacity_100 {
		t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
		brushes[t].opacity = (int(cmd) - int(Cmd.Opacity_10) + 1) * 10
		set_statusf("Opacity %d%%", brushes[t].opacity)
		return
	}
	if (cmd == .Mask_Add || cmd == .Mask_From_Sel) && d.layers[d.active_layer].is_group {
		set_status("A group has no mask: add it to a layer in the group")
		return
	}
	switch cmd {
	case .None, .Tool_Brush ..= .Tool_Blender, .Fx_First ..= .Fx_Last, .Ws_First ..= .Ws_Last, .Opacity_10 ..= .Opacity_100, .Macro_First ..= .Macro_Last, .Recent_First ..= .Recent_Last, .Fav_First ..= .Fav_Last:
	case .New:
		dialog_open(.New_Doc)
	case .Open:
		file_open_dialog()
	case .Save:
		file_save(d, false)
	case .Save_As:
		file_save(d, true)
	case .Place_Image:
		file_place_dialog()
	case .Export:
		dialog_open(.Export)
	case .Recent_Clear:
		recent_clear()
		set_status("Cleared the recent files")
	case .Close_Doc:
		request_close(d)
	case .Exit:
		request_quit()
	case .Swatches_Load:
		file_swatches_load()
	case .Swatches_Save:
		file_swatches_save()
	case .Ws_Manage:
		dialog_open(.Workspaces)
	case .Ws_Import:
		workspace_import()
	case .Ws_Export:
		workspace_export()
	case .Macro_Editor:
		if macro_editor_on() {
			macro_editor_close()
		} else {
			macro_editor_open()
		}
	case .Macro_Record:
		macro_record_toggle()
	case .Macros:
		dialog_open(.Macros)
	case .Macro_Import:
		macro_import()

	case .Favorites:
		favorites_open()
	case .Favorite_Add:
		fav_add_current()
		prefs_save()
	case .Brush_Library:
		brush_library_open()
	case .Brush_Maker:
		brush_maker_new()
	case .Brush_From_Canvas:
		brush_maker_from_canvas(true)
	case .Texture_From_Canvas:
		brush_maker_from_canvas(false)
	case .Brush_Paint_Tip:
		brush_paint_tip()
	case .Brush_Import:
		brush_import()
	case .Brush_Export:
		l := brush_current(paint_tool(cur_tool) ? cur_tool : .Brush)
		brush_export({l}, l.name)

	case .Undo:
		if !history_undo(d) {
			set_status("Nothing to undo")
		}
	case .Redo:
		if !history_redo(d) {
			set_status("Nothing to redo")
		}
	case .Cut:
		edit_copy(true, false)
	case .Copy:
		edit_copy(false, false)
	case .Copy_Merged:
		edit_copy(false, true)
	case .Paste:
		edit_paste()
	case .Clear:
		edit_clear()
	case .Fill_Fg:
		edit_fill(fg)
	case .Fill_Bg:
		edit_fill(bg)
	case .Brush_Settings:
		preset_naming_cancel()
		dialog_open(.Brush_Settings)
	case .Preferences:
		dialog_open(.Prefs)

	case .Image_Size:
		dialog_open(.Image_Size)
	case .Canvas_Size:
		dialog_open(.Canvas_Size)
	case .Crop_Sel:
		if d.sel == nil || !doc_crop(d, d.sel.bbox) {
			set_status("Make a selection first")
		}
	case .Trim:
		if b, ok := doc_content_bounds(d); !ok || !doc_crop(d, b) {
			set_status("Nothing to trim")
		}
	case .Rotate_CW:
		doc_rotate(d, 1)
	case .Rotate_CCW:
		doc_rotate(d, 3)
	case .Rotate_180:
		doc_rotate(d, 2)
	case .Rotate_Any:
		dialog_open(.Rotate)
	case .Flip_H:
		doc_flip(d, true)
	case .Flip_V:
		doc_flip(d, false)
	case .Layer_Flip_H:
		layer_transform_cmd(d, .Flip_H)
	case .Layer_Flip_V:
		layer_transform_cmd(d, .Flip_V)
	case .Layer_Rotate_CW:
		layer_transform_cmd(d, .Rot_CW)
	case .Layer_Rotate_CCW:
		layer_transform_cmd(d, .Rot_CCW)
	case .Layer_Rotate_180:
		layer_transform_cmd(d, .Rot_180)
	case .Layer_Rotate_Any:
		dialog_open(.Rotate)
		dialog.flag = true // the selected layers, not the painting
	case .Flatten:
		if !doc_flatten(d) {
			set_status("Only one layer")
		}
	case .Auto_Contrast:
		edit_auto_contrast()
	case .Curves:
		dialog_open(.Curves)

	case .Layer_New:
		doc_add_layer(d)
	case .Layer_Dup:
		if layer_sel_multi(d) {
			doc_dup_selected(d)
		} else {
			doc_dup_layer(d)
		}
	case .Layer_Del:
		if layer_sel_multi(d) {
			if !doc_delete_selected(d) do set_status("Cannot delete every layer")
		} else if !doc_delete_layer(d) {
			set_status("Cannot delete the only layer")
		}
	case .Layer_Up:
		doc_move_layer(d, 1)
	case .Layer_Down:
		doc_move_layer(d, -1)
	case .Layer_Merge:
		if layer_sel_multi(d) {
			doc_merge_selected(d)
		} else if !doc_merge_down(d) {
			set_status("No layer below in this group to merge into (a layer can't merge into a group)")
		}
	case .Layer_Text_To_Path:
		doc_text_to_path(d)
	case .Layer_Rasterize:
		doc_rasterize_layer(d)
	case .Layer_Props:
		dialog_open(.Layer_Props)
	case .Layer_Group_New:
		doc_group_new(d)
	case .Layer_Group:
		doc_group_selected(d)
	case .Layer_Select_All:
		layer_sel_all(d)
		set_statusf("%d layers selected", len(layers_selected(d)))
	case .Layer_Deselect:
		layer_sel_clear(d)
	case .Layer_Effects:
		dialog_open(.Layer_Fx)
	case .Layer_Fx_Apply:
		if d.layers[d.active_layer].fx_n == 0 {
			set_status("The layer has no effects to apply")
		} else if layer_fx_apply(d) {
			set_status("The effects are part of the layer now")
		}
	case .Layer_Ungroup:
		if !doc_ungroup(d) {
			set_status("Pick a group to take apart")
		}
	case .Layer_Via_Copy:
		edit_layer_via(false)
	case .Layer_Via_Cut:
		edit_layer_via(true)
	case .Layer_Channels:
		chan_toggle_expose(d)
	case .Channels_Raw:
		chan_set_raw(d, !d.chan_raw)
		set_status(d.chan_raw ? "Raw: a channel you paint shows in grey" : "Image: the picture shows while you paint a channel")
	case .Layer_Lock_Alpha:
		l := &d.layers[d.active_layer]
		l.lock_alpha = !l.lock_alpha
		set_status(l.lock_alpha ? "Transparency locked" : "Transparency unlocked")
	case .Mask_Add:
		if !doc_add_mask(d, false) {
			set_status("Layer already has a mask")
		}
	case .Mask_From_Sel:
		if d.sel == nil {
			set_status("Make a selection first")
		} else if !doc_add_mask(d, true) {
			set_status("Layer already has a mask")
		}
	case .Mask_Delete:
		doc_delete_mask(d, false)
	case .Mask_Apply:
		doc_delete_mask(d, true)
	case .Mask_Edit:
		l := &d.layers[d.active_layer]
		if l.has_mask {
			d.edit_mask = !d.edit_mask
			set_status(d.edit_mask ? "Painting on the layer mask" : "Painting on the layer")
		} else {
			set_status("Layer has no mask")
		}
	case .Mask_Enable:
		l := &d.layers[d.active_layer]
		if l.has_mask {
			history_push(d)
			l.mask_on = !l.mask_on
			doc_touch_all(d)
		}

	case .Frame_New:
		doc_add_frame(d, false)
		timeline_reveal()
	case .Frame_Dup:
		doc_add_frame(d, true)
		timeline_reveal()
	case .Frame_From_Visible:
		doc_frame_from_visible(d)
		timeline_reveal()
	case .Frame_Del:
		if !doc_delete_frame(d) {
			set_status("Cannot delete the only frame")
		}
	case .Frame_Left:
		doc_move_frame(d, -1)
	case .Frame_Right:
		doc_move_frame(d, 1)
	case .Frame_Prev:
		stop_playback()
		set_frame(d.active_frame - 1 < 0 ? len(d.frames) - 1 : d.active_frame - 1)
	case .Frame_Next:
		stop_playback()
		set_frame(d.active_frame + 1 >= len(d.frames) ? 0 : d.active_frame + 1)
	case .Frame_First:
		stop_playback()
		set_frame(0)
	case .Frame_Last:
		stop_playback()
		set_frame(len(d.frames) - 1)
	case .Play:
		if playing {
			stop_playback()
		} else if len(d.frames) > 1 {
			tools_commit_pending()
			playing = true
			play_timer = 0
			play_dir = 1
		}
	case .Tags:
		dialog_open(.Tags)
	case .Frame_Props:
		dialog_open(.Frame_Props)
	case .Toggle_Onion:
		onion_on = !onion_on

	case .Select_All:
		history_push(d)
		doc_sel_all(d)
	case .Deselect:
		if d.sel != nil {
			history_push(d)
			doc_sel_clear(d)
		}
	case .Invert_Sel:
		history_push(d)
		doc_sel_invert(d)
	case .Select_Alpha:
		history_push(d)
		doc_sel_from_alpha(d)
	case .Feather:
		dialog_open(.Feather)
	case .Grow:
		dialog_open(.Grow)
	case .Shrink:
		dialog_open(.Shrink)

	case .Zoom_In:
		zoom_center(d.zoom * 1.5)
	case .Zoom_Out:
		zoom_center(d.zoom / 1.5)
	case .Zoom_Fit:
		view_fit(d)
	case .Zoom_1:
		zoom_center(1)
	case .Zoom_2:
		zoom_center(2)
	case .Toggle_Pixel_Grid:
		show_pixel_grid = !show_pixel_grid
	case .Toggle_Thirds:
		show_thirds = !show_thirds
	case .Toggle_Grid:
		show_grid = !show_grid
		switch_changed(.Grid)
		set_status(show_grid ? (snap_grid ? "Grid on, snapping" : "Grid on") : "Grid off")
	case .Toggle_Snap:
		snap_grid = !snap_grid
		if snap_grid && !show_grid {
			show_grid = true
			switch_changed(.Grid)
		}
		set_status(snap_grid ? "Snap to grid on" : "Snap to grid off")
	case .Grid_Settings:
		dialog_open(.Grid)
	case .Toggle_Mirror:
		mirror_on = !mirror_on
		if !mirror_on do mirror_placing = false
		switch_changed(.Mirror)
		set_status(mirror_on ? "Mirror painting on" : "Mirror painting off")
	case .Toggle_Perspective:
		persp_on = !persp_on
		if !persp_on do persp_grab = -1
		switch_changed(.Perspective)
		set_status(persp_on ? "Perspective on: drag the points to place them" : "Perspective guides off")
	case .Toggle_Navigator:
		show_navigator = !show_navigator
	case .Toggle_Canvas_Mode:
		canvas_mode = !canvas_mode
		if canvas_mode do macro_editor_close() // the two views take the same space: see main_ui
	case .Toggle_Seamless:
		seamless_mode = !seamless_mode
		switch_changed(.Seamless)
		set_status(seamless_mode ? "Tiled Mode on: strokes wrap around the canvas edges" : "Tiled Mode off")
	case .Cycle_Canvas_Bg:
		bg_mode = (bg_mode + 1) % 4
	case .UI_Scale:
		dialog_open(.UI_Scale)
	case .Toggle_Timeline:
		bottom_mode_set(bottom_mode == .Animation ? .Hidden : .Animation)
	case .Toggle_Files:
		bottom_mode_set(bottom_mode == .Files ? .Hidden : .Files)

	case .Help_Keys:
		dialog_open(.Shortcuts)
	case .About:
		dialog_open(.About)

	case .Swap_Colors:
		a, b := fg, bg
		set_fg(b)
		bg = a
	case .Default_Colors:
		set_fg(Color{0, 0, 0, 255})
		bg = Color{255, 255, 255, 255}
	case .Brush_Smaller:
		t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
		b := &brushes[t]
		b.size = max(b.size - max(b.size / 8, 1), 1)
	case .Brush_Bigger:
		t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
		b := &brushes[t]
		b.size = min(b.size + max(b.size / 8, 1), BRUSH_MAX)
	}
}

BRUSH_MAX :: 1000

// A frame was just added: show the timeline, unless the panel is in use for something else.
timeline_reveal :: proc() {
	if bottom_mode == .Hidden do bottom_mode_set(.Animation)
}
