package pangolin

import "core:fmt"
import "core:math"
import "core:reflect"
import "core:strconv"
import "core:strings"

// Node macros: Paints' side. The graph, its file format and the interpreter are shared (shared_macro.odin,
// shared_macro_io.odin); here are the nodes Paints offers and the code that runs them. See PangolinShared/MacroPlan.md.
//
// Node ids: cmd.<Cmd> runs a command that needs no settings, fx.<Fx> applies an adjustment or filter with the settings
// of its window, and the rest (sel.*, image.*, layer.*, ...) are commands whose windows ask for settings.

macro_app_id :: proc() -> string {
	return "paints"
}

macro_dir :: proc() -> string {
	return fmt.tprintf("%smacros/", gfx_data_dir())
}

// A number about the open painting, for the Document Info node (MACRO_INFO order).
macro_info :: proc(what: int) -> f64 {
	d := doc
	if d == nil do return 0
	switch what {
	case 0:
		return f64(d.w)
	case 1:
		return f64(d.h)
	case 2:
		return f64(len(d.layers))
	case 3:
		return f64(d.active_layer + 1)
	case 4:
		return f64(len(d.frames))
	case 5:
		return f64(d.active_frame + 1)
	}
	return 0
}

// The painting, small, for the node editor (which hides the canvas).
macro_preview :: proc(r: Rect) {
	d := doc
	ctl_well(r)
	if d == nil do return
	if d.comp_lazy do doc_refresh_comp(d)
	render_refresh(d)
	z := min(f32(r.w - 8) / f32(d.w), f32(r.h - 8) / f32(d.h))
	w, h := f32(d.w) * z, f32(d.h) * z
	dst := FRect{math.floor(f32(r.x) + (f32(r.w) - w) / 2), math.floor(f32(r.y) + (f32(r.h) - h) / 2), w, h}
	draw_canvas_bg(dst)
	draw_canvas_tex(d, dst)
}

macro_renamed :: proc(old, new: string) {
	tool_groups_rename_macro(old, new)
	fav_rename(.Macro, {}, old, new)
}

// Values for a Text setting to pick from: "layers" lists the open painting's layer names, top first, each once.
macro_suggest :: proc(what: string) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	d := doc
	if what != "layers" || d == nil do return out[:]
	#reverse for &l in d.layers {
		name := strings.clone(name_str(&l.name), context.temp_allocator)
		seen := false
		for o in out do if strings.equal_fold(o, name) do seen = true
		if !seen && name != "" do append(&out, name)
	}
	return out[:]
}

// A copy of the painting where the Document wire splits: each branch starts from it.
Macro_Snap :: struct {
	s:            State,
	active_layer: int,
	edit_mask:    bool,
}

macro_snapshot :: proc() -> rawptr {
	if doc == nil do return nil
	sn := new(Macro_Snap)
	sn^ = {state_clone(&doc.s), doc.active_layer, doc.edit_mask}
	return sn
}

macro_restore :: proc(p: rawptr) {
	sn := (^Macro_Snap)(p)
	d := doc
	state_destroy(&d.s)
	d.s = state_clone(&sn.s)
	d.active_layer, d.edit_mask = sn.active_layer, sn.edit_mask
	doc_clamp(d)
	doc_touch_all(d)
	d.sel_dirty = true
}

macro_snapshot_free :: proc(p: rawptr) {
	sn := (^Macro_Snap)(p)
	state_destroy(&sn.s)
	free(sn)
}

Macro_Cmd :: struct {
	cmd:  Cmd,
	cat:  string,
	name: string,
}

// Commands that are nodes as they are. The tools (Tool_Brush ..= Tool_Blender) are added to these.
MACRO_CMDS := [?]Macro_Cmd {
	{.Cut, "Edit", "Cut"},
	{.Copy, "Edit", "Copy"},
	{.Copy_Merged, "Edit", "Copy Merged"},
	{.Paste, "Edit", "Paste as Layer"},
	{.Clear, "Edit", "Delete"},
	{.Fill_Fg, "Edit", "Fill with Foreground"},
	{.Fill_Bg, "Edit", "Fill with Background"},
	{.Crop_Sel, "Image", "Crop to Selection"},
	{.Trim, "Image", "Trim Transparent Edges"},
	{.Rotate_CW, "Image", "Rotate 90 CW"},
	{.Rotate_CCW, "Image", "Rotate 90 CCW"},
	{.Rotate_180, "Image", "Rotate 180"},
	{.Flip_H, "Image", "Flip Horizontal"},
	{.Flip_V, "Image", "Flip Vertical"},
	{.Flatten, "Image", "Flatten"},
	{.Auto_Contrast, "Image", "Auto Contrast"},
	{.Layer_New, "Layer", "New Layer"},
	{.Layer_Dup, "Layer", "Duplicate Layers"},
	{.Layer_Del, "Layer", "Delete Layers"},
	{.Layer_Up, "Layer", "Move Layer Up"},
	{.Layer_Down, "Layer", "Move Layer Down"},
	{.Layer_Merge, "Layer", "Merge Selected Layers / Down"},
	{.Layer_Group_New, "Layer", "New Group"},
	{.Layer_Group, "Layer", "Group Selected Layers"},
	{.Layer_Ungroup, "Layer", "Ungroup"},
	{.Layer_Text_To_Path, "Layer", "Text to Path"},
	{.Layer_Rasterize, "Layer", "Rasterize Layer"},
	{.Layer_Via_Copy, "Layer", "Layer via Copy"},
	{.Layer_Via_Cut, "Layer", "Layer via Cut"},
	{.Layer_Lock_Alpha, "Layer", "Lock Transparency"},
	{.Layer_Select_All, "Layer", "Select All Layers"},
	{.Layer_Deselect, "Layer", "Deselect All Layers"},
	{.Layer_Channels, "Layer", "Expose Color Channels"},
	{.Layer_Flip_H, "Layer", "Flip Layers Horizontal"},
	{.Layer_Flip_V, "Layer", "Flip Layers Vertical"},
	{.Layer_Rotate_CW, "Layer", "Rotate Layers 90 CW"},
	{.Layer_Rotate_CCW, "Layer", "Rotate Layers 90 CCW"},
	{.Layer_Rotate_180, "Layer", "Rotate Layers 180"},
	{.Channels_Raw, "Layer", "Raw Channel View"},
	{.Mask_Add, "Layer", "Add Layer Mask"},
	{.Mask_From_Sel, "Layer", "Mask from Selection"},
	{.Mask_Delete, "Layer", "Delete Mask"},
	{.Mask_Apply, "Layer", "Apply Mask"},
	{.Mask_Edit, "Layer", "Edit Mask"},
	{.Mask_Enable, "Layer", "Enable Mask"},
	{.Frame_New, "Frame", "New Frame"},
	{.Frame_Dup, "Frame", "Duplicate Frame"},
	{.Frame_From_Visible, "Frame", "New Frame from Visible"},
	{.Frame_Del, "Frame", "Delete Frame"},
	{.Frame_Left, "Frame", "Move Frame Left"},
	{.Frame_Right, "Frame", "Move Frame Right"},
	{.Frame_Prev, "Frame", "Previous Frame"},
	{.Frame_Next, "Frame", "Next Frame"},
	{.Frame_First, "Frame", "First Frame"},
	{.Frame_Last, "Frame", "Last Frame"},
	{.Select_All, "Select", "Select All"},
	{.Deselect, "Select", "Deselect"},
	{.Invert_Sel, "Select", "Invert Selection"},
	{.Select_Alpha, "Select", "Select Layer Opacity"},
	{.Swap_Colors, "Color", "Swap Colors"},
	{.Default_Colors, "Color", "Default Colors"},
	{.Brush_Smaller, "Brush", "Smaller Brush"},
	{.Brush_Bigger, "Brush", "Bigger Brush"},
}

// Commands whose windows ask for settings: a node with those settings stands in for them.
MACRO_CMD_NODES := [?]struct {
	cmd: Cmd,
	id:  string,
} {
	{.Feather, "sel.Feather"},
	{.Grow, "sel.Grow"},
	{.Shrink, "sel.Shrink"},
	{.Image_Size, "image.Size"},
	{.Canvas_Size, "image.Canvas_Size"},
	{.Rotate_Any, "image.Rotate"},
	{.Layer_Rotate_Any, "layer.Rotate"},
	{.Layer_Props, "layer.Opacity"},
	{.Export, "file.Export"},
	{.Save, "file.Save"},
}

// Commands that are not nodes: they ask for a file, open a window, only change the view, or would undo the macro itself.
MACRO_CMD_EXCLUDED := [?]Cmd {
	.New, .Open, .Save_As, .Place_Image, .Close_Doc, .Exit, .Swatches_Load, .Swatches_Save,
	.Undo, .Redo, .Brush_Settings, .Preferences, .Curves, .Tags, .Frame_Props, .Play, .Toggle_Onion,
	.Zoom_In, .Zoom_Out, .Zoom_Fit, .Zoom_1, .Zoom_2, .Toggle_Pixel_Grid, .Toggle_Thirds, .Toggle_Grid, .Toggle_Snap,
	.Grid_Settings, .Toggle_Mirror, .Toggle_Perspective, .Toggle_Navigator, .Toggle_Canvas_Mode, .Toggle_Seamless,
	.Cycle_Canvas_Bg, .UI_Scale, .Toggle_Timeline, .Toggle_Files, .Help_Keys, .About, .Ws_Manage, .Ws_Import, .Ws_Export,
	.Macro_Record, .Macros, .Macro_Import, .Macro_Editor, .Recent_Clear, .Layer_Effects, .Layer_Fx_Apply,
	.Favorites, .Favorite_Add, .Brush_Library, .Brush_Maker, .Brush_From_Canvas, .Texture_From_Canvas, .Brush_Paint_Tip,
	.Brush_Import, .Brush_Export,
}

FLIP_DIRS := [2]string{"horizontal", "vertical"}
SEL_MODES := [4]string{"replace", "add", "subtract", "intersect"}
SEL_UNITS := [2]string{"pixels", "percent"}
LAYER_PICKS := [7]string{"name", "above", "below", "top", "bottom", "number", "all named"}
EXPORT_WHAT := [4]string{"image", "active layer", "selected layers", "each selected layer"}

@(private = "file")
cat: [dynamic]Macro_Def

@(private = "file")
cmd_is_node: #sparse [Cmd]bool

macro_catalogue :: proc() -> []Macro_Def {
	if len(cat) == 0 do macro_catalogue_build()
	return cat[:]
}

// The id of command `c`'s node, if it has one that needs no settings.
macro_cmd_id :: proc(c: Cmd) -> (string, bool) {
	macro_catalogue()
	if !cmd_is_node[c] do return "", false
	return fmt.tprintf("cmd.%v", c), true
}

// A setting's key from its name: "Input black" -> "input_black".
macro_key :: proc(name: string) -> string {
	sb := strings.builder_make(context.temp_allocator)
	for r in strings.to_lower(name, context.temp_allocator) {
		switch r {
		case 'a' ..= 'z', '0' ..= '9':
			strings.write_rune(&sb, r)
		case ' ', '-', '_':
			if strings.builder_len(sb) > 0 do strings.write_byte(&sb, '_')
		}
	}
	return strings.trim_right(strings.to_string(sb), "_")
}

@(private = "file")
keep :: proc(s: string) -> string {
	return strings.clone(s)
}

@(private = "file")
num :: proc(key, name: string, lo, hi, def: f64, suffix, help: string, div: f64 = 0) -> Macro_Setting {
	return {key = key, name = name, type = .Number, lo = lo, hi = hi, def = {num = def}, suffix = suffix, help = help, div = div}
}

@(private = "file")
choice :: proc(key, name: string, choices: []string, def: int, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Choice, choices = choices, def = {num = f64(def)}, help = help}
}

@(private = "file")
flag :: proc(key, name: string, def: bool, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Bool, def = {num = def ? 1 : 0}, help = help}
}

@(private = "file")
color :: proc(key, name: string, def: Color, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Color, def = {col = def}, help = help}
}

@(private = "file")
text_setting :: proc(key, name, def, help: string, browse := false) -> Macro_Setting {
	return {key = key, name = name, type = .Text, def = {text = def}, help = help, browse = browse}
}

@(private = "file")
node :: proc(id, name, category, help: string, settings: ..Macro_Setting) {
	s := make([]Macro_Setting, len(settings))
	copy(s, settings)
	append(&cat, Macro_Def{id = id, name = name, category = category, help = help, settings = s})
}

// An enumerated array of names as a slice that lives as long as the program.
@(private = "file")
names_of :: proc(names: []string) -> []string {
	s := make([]string, len(names))
	copy(s, names)
	return s
}

// The painting tools, in the order the Brush Preset node lists them (tool order: new tools come last).
macro_brush_tools :: proc() -> []Tool {
	out := make([dynamic]Tool, context.temp_allocator)
	for t in Tool do if paint_tool(t) do append(&out, t)
	return out[:]
}

macro_brush_tool_names :: proc() -> []string {
	tools := macro_brush_tools()
	out := make([]string, len(tools), context.temp_allocator)
	for t, i in tools do out[i] = TOOL_NAMES[t]
	return out
}

// Picking a brush preset while a macro is being recorded.
macro_record_brush_preset :: proc(t: Tool, name: string) {
	macro_record("brush.Preset", "tool", TOOL_NAMES[t], "preset", name, "pick", "1")
}

macro_catalogue_build :: proc() {
	for c in MACRO_CMDS {
		node(keep(fmt.tprintf("cmd.%v", c.cmd)), c.name, c.cat, cmd_help(c.cmd))
		cmd_is_node[c.cmd] = true
	}
	for t in Tool {
		c := Cmd(int(Cmd.Tool_Brush) + int(t))
		node(keep(fmt.tprintf("cmd.%v", c)), keep(fmt.tprintf("Pick %s", TOOL_NAMES[t])), "Tools", TOOL_HELP[t])
		cmd_is_node[c] = true
	}

	resample := make([]string, len(Resample))
	for k, i in RESAMPLE_KEYS do resample[int(i)] = k
	formats := make([]string, len(Export_Format))
	for k, i in EXPORT_KEYS do formats[int(i)] = k
	blends := names_of(blend_names_slice())
	units := SEL_UNITS[:]
	modes := SEL_MODES[:]

	// selection
	SHAPE_X :: "The left edge of the shape, in canvas pixels or percent of the width."
	SHAPE_Y :: "The top edge of the shape, in canvas pixels or percent of the height."
	SHAPE_W :: "The width of the shape, in canvas pixels or percent of the width."
	SHAPE_H :: "The height of the shape, in canvas pixels or percent of the height."
	UNITS_TIP :: "Pixels, or percent of the canvas size, so the macro works the same on any size of painting."
	MODE_TIP :: "Replace the selection, add to it, take the shape away from it, or keep only where they overlap."
	for shape in ([2]string{"Rect", "Ellipse"}) {
		node(keep(fmt.tprintf("sel.%s", shape)), shape == "Rect" ? "Select Rectangle" : "Select Ellipse", "Select",
			shape == "Rect" ? "Select a rectangle of the canvas." : "Select an ellipse that fits the given box.",
			num("x", "Left", 0, 100000, 0, "", SHAPE_X), num("y", "Top", 0, 100000, 0, "", SHAPE_Y),
			num("w", "Width", 1, 100000, 100, "", SHAPE_W), num("h", "Height", 1, 100000, 100, "", SHAPE_H),
			choice("units", "Units", units, 1, UNITS_TIP), choice("mode", "Mode", modes, 0, MODE_TIP))
	}
	node("sel.Feather", "Feather Selection", "Select", cmd_help(.Feather), num("px", "Radius", 1, 500, 10, " px", "How wide the soft edge of the selection is, in canvas pixels."))
	node("sel.Grow", "Grow Selection", "Select", cmd_help(.Grow), num("px", "Radius", 1, 500, 5, " px", "How far the edge of the selection moves outward, in canvas pixels."))
	node("sel.Shrink", "Shrink Selection", "Select", cmd_help(.Shrink), num("px", "Radius", 1, 500, 5, " px", "How far the edge of the selection moves inward, in canvas pixels."))
	node("sel.Polygon", "Select Polygon", "Select", "Select the inside of a polygon given by its corners, like the lasso with straight sides.",
		text_setting("points", "Corners", "0,0 100,0 50,100", "The corners in order, as x,y pairs separated by spaces: \"10,10 200,40 120,180\". Three or more; the last joins back to the first."),
		choice("units", "Units", units, 0, "Canvas pixels, or percent of the canvas size."), choice("mode", "Mode", modes, 0, MODE_TIP))

	// edit and colors
	node("edit.Fill", "Fill with Color", "Edit", "Fill the selection, or the whole layer, with a color.", color("color", "Color", {0, 0, 0, 255}, "The fill color."))
	node("color.Foreground", "Set Foreground Color", "Color", "Make this the foreground color, the one the brushes paint with.", color("color", "Color", {0, 0, 0, 255}, "The new foreground color."))
	node("color.Background", "Set Background Color", "Color", "Make this the background color.", color("color", "Color", {255, 255, 255, 255}, "The new background color."))
	node("brush.Opacity", "Brush Opacity", "Brush", "Set the opacity of the current painting tool (the Brush if another tool is picked).", num("opacity", "Opacity", 1, 100, 100, "%", "How solid one stroke is at most."))
	node("brush.Preset", "Brush Preset", "Brush", "Give a painting tool one of its brush presets, built-in or your own, such as Watercolor's Wet-in-Wet, and pick that tool.",
		choice("tool", "Tool", names_of(macro_brush_tool_names()), 0, "The painting tool whose preset this is."),
		text_setting("preset", "Preset", "Hard Round", "The preset's name, as the tool's preset list shows it."),
		flag("pick", "Pick the tool", true, "Also make it the current tool, so the next strokes paint with it."))
	node("brush.Size", "Brush Size", "Brush", "Set the size of the current painting tool (the Brush if another tool is picked).", num("size", "Size", 1, BRUSH_MAX, 20, " px", "The brush diameter, in canvas pixels."))

	// image
	RESAMPLE_TIP :: "How new pixels are worked out. Bicubic is smoothest, Bilinear softer, and Nearest keeps hard pixel edges."
	node("image.Size", "Image Size", "Image", "Scale the painting to a size in pixels. Leave the width or the height at 0 to keep the proportions.",
		num("width", "Width", 0, 16000, 0, " px", "The new width. 0 follows the height, keeping the proportions."),
		num("height", "Height", 0, 16000, 0, " px", "The new height. 0 follows the width, keeping the proportions."),
		choice("resample", "Resample", resample, 0, RESAMPLE_TIP))
	node("image.Scale", "Scale Image", "Image", "Scale the painting by a percentage.",
		num("percent", "Scale", 1, 1000, 50, "%", "The new size as a percentage of the current one."), choice("resample", "Resample", resample, 0, RESAMPLE_TIP))
	node("image.Canvas_Size", "Canvas Size", "Image", "Change the canvas size without scaling the painting. Leave the width or the height at 0 to keep it.",
		num("width", "Width", 0, 16000, 0, " px", "The new canvas width. 0 keeps the current one."),
		num("height", "Height", 0, 16000, 0, " px", "The new canvas height. 0 keeps the current one."),
		choice("anchor", "Anchor", ANCHOR_KEYS[:], 4, "Where the painting sits in the new canvas. Space is added, or cut away, on the other sides."))
	node("image.Rotate", "Rotate by Angle", "Image", cmd_help(.Rotate_Any), num("angle", "Angle", -359, 359, 90, " deg", "How far to turn the painting, clockwise. Negative angles turn it counter-clockwise."))

	// layers
	pick_name := text_setting("name", "Name", "Layer 1", "The layer's name: pick it from the open painting's layers with the arrow, or type it. Capitals don't matter; if no layer has exactly this name, the first whose name contains it is picked. With \"all named\", every layer whose name contains it is picked.")
	pick_name.only = "which=name|all named"
	pick_name.suggest = "layers"
	pick_number := num("number", "Number", 1, 10000, 1, "", "The layer's number: 1 is the bottom layer.")
	pick_number.only = "which=number"
	node("layer.Pick", "Pick Layer", "Layer", "Make another layer the active one, so the steps after this work on it: by its name, next to the active one, the top or bottom one, or by its number. With Add to Selection on, the layers picked before stay selected too: effects, layer settings, Group, Merge and Export then work on all the selected layers.",
		choice("which", "Layer", LAYER_PICKS[:], 0, "How to find the layer: by its name, the one above or below the active layer, the top or bottom layer, by its number, or every layer whose name contains the text (all named)."),
		pick_name, pick_number,
		flag("add", "Add to Selection", false, "Add the layer to the layers already selected, instead of selecting it alone. Deselect All Layers starts again from one."))
	node("layer.Opacity", "Layer Opacity", "Layer", "Set how solid the active layer is.", num("opacity", "Opacity", 0, 100, 100, "%", "100 covers what is below, 0 hides it."))
	node("layer.Blend", "Layer Blend Mode", "Layer", "Set how the active layer mixes with the layers below it.", choice("blend", "Blend mode", blends, 0, BLEND_TIP))
	node("layer.Visible", "Show or Hide Layer", "Layer", "Show or hide the active layer.", flag("visible", "Visible", true, "Show the layer. A hidden layer can't be painted on and isn't exported."))
	node("layer.Lock", "Lock Layer", "Layer", "Lock or unlock the active layer.", flag("locked", "Locked", true, "Protect the layer from painting and other changes."))
	node("layer.Rename", "Rename Layer", "Layer", "Give the active layer a new name.", text_setting("name", "Name", "Layer", "The layer's name in the layer list."))

	node("layer.Offset", "Move Layer", "Layer", "Move the active layer's pixels, and its mask, by a number of canvas pixels. What moves past the edge of the canvas is cut off. A text layer moves its text.",
		num("dx", "Right", -100000, 100000, 0, " px", "How far to move it right. Negative moves it left."),
		num("dy", "Down", -100000, 100000, 0, " px", "How far to move it down. Negative moves it up."))
	node("layer.Flip", "Flip Layer", "Layer", "Mirror the active layer alone, and its mask, around a line: the middle of the canvas, or any line you give, such as a waterline for a reflection.",
		choice("direction", "Direction", FLIP_DIRS[:], 1, "horizontal swaps left and right around a vertical line; vertical swaps top and bottom around a horizontal line."),
		num("at", "Around", -1, 100000, -1, " px", "Where the line is: its x for horizontal, its y for vertical, in canvas pixels. -1 is the middle of the canvas."))

	node("layer.Rotate", "Rotate Layers by Angle", "Layer", cmd_help(.Layer_Rotate_Any), num("angle", "Angle", -359, 359, 90, " deg", "How far to turn the layers, clockwise. Negative angles turn them counter-clockwise."))

	// frames
	node("frame.Go", "Go to Frame", "Frame", "Show a frame by its number.", num("frame", "Frame", 1, 10000, 1, "", "The frame's number: 1 is the first."))

	// adjustments and filters, with the settings of their windows
	for fx in Fx {
		def := &FX_DEFS[fx]
		s := make([dynamic]Macro_Setting)
		for p in def.params {
			append(&s, num(keep(macro_key(p.name)), p.name, f64(p.lo), f64(p.hi), f64(p.def), p.suffix, p.help, f64(p.div > 1 ? p.div : 0)))
		}
		if def.flag != "" do append(&s, flag(keep(macro_key(def.flag)), def.flag, def.flag_def, def.flag_help))
		if def.choice != nil do append(&s, choice(def.choice_key, def.choice_name, def.choice, fx == .Color_Balance ? 1 : 0, def.choice_help))
		append(&cat, Macro_Def{id = keep(fmt.tprintf("fx.%v", fx)), name = def.name, category = fx < FX_FIRST_FILTER ? "Adjust" : "Filter", help = def.help, settings = s[:]})
	}

	// photo adjustments for layer effects, each with where it works: everywhere, by tone, or where the layer is painted
	append(&cat, ..dev_defs())

	// file
	node("file.Export", "Export", "File", "Save a flat copy of the visible layers, or of the active layer alone, without asking where.",
		choice("what", "What", EXPORT_WHAT[:], 0, "The whole picture (all visible layers), only the active layer, the selected layers together, or each selected layer to its own file ({layer} in the file name is the layer's name; without it the name is added at the end). Pick layers first with Pick Layer."),
		choice("format", "Format", formats, 0, "The file format. A PNG sequence and an animated GIF need more than one frame, and export the whole picture."),
		num("quality", "Quality", 1, 100, 90, "", "JPEG quality: higher looks better and makes a bigger file."),
		num("scale", "Scale", 10, 400, 100, "%", "The size of the exported image, as a percentage of the painting."),
		text_setting("path", "File", "{dir}/{name}.{ext}", "Where to write it: type it, or pick it with the ... button. {dir} is the painting's folder, {name} its file name, {layer} the layer's name, {frame} the frame number and {ext} the format's extension.", true))
	node("file.Save", "Save", "File", "Save the painting with all its layers as a .ppnt project, without asking where.",
		text_setting("path", "File", "", "Leave it empty to save to the painting's own file. Or set where to save it, typed or picked with the ... button: the painting then belongs to that file. {dir} is the painting's folder and {name} its file name.", true))
}

// Why the active layer can't be changed, or "".
// The layer called `name` (any capitals), else the first whose name contains it, or -1. The top one first, as listed.
layer_by_name :: proc(d: ^Doc, name: string) -> int {
	#reverse for &l, i in d.layers do if strings.equal_fold(name_str(&l.name), name) do return i
	low := strings.to_lower(name, context.temp_allocator)
	#reverse for &l, i in d.layers do if strings.contains(strings.to_lower(name_str(&l.name), context.temp_allocator), low) do return i
	return -1
}

@(private = "file")
layer_problem :: proc(d: ^Doc) -> string {
	l := &d.layers[d.active_layer]
	if l.is_group do return "the active layer is a group: pick a layer in it"
	if l.locked do return "the layer is locked"
	if !l.visible do return "the layer is hidden"
	return ""
}

// Runs one node. `args` are its settings in the order of `def.settings`.
macro_exec :: proc(def: ^Macro_Def, args: []Macro_Value) -> (ok: bool, msg: string) {
	d := doc
	if fx_sandbox && !fx_step_allowed(def.id) do return false, "this step can't be used in a layer effect"
	kind, _, name := strings.partition(def.id, ".")
	switch kind {
	case "cmd":
		c, cok := reflect.enum_from_name(Cmd, name)
		if !cok || !cmd_is_node[c] do return false, "unknown command"
		return macro_exec_cmd(d, c)
	case "fx":
		fx, fok := reflect.enum_from_name(Fx, name)
		if !fok do return false, "unknown effect"
		return macro_exec_fx(d, fx, args)
	case "dev":
		return dev_exec(def, args)
	}
	switch def.id {
	case "sel.Rect", "sel.Ellipse":
		x, y, w, h := args[0].num, args[1].num, args[2].num, args[3].num
		if macro_int(args, 4) == 1 {
			x, w = x * f64(d.w) / 100, w * f64(d.w) / 100
			y, h = y * f64(d.h) / 100, h * f64(d.h) / 100
		}
		sel_shape(d, def.id == "sel.Ellipse", x, y, w, h, macro_int(args, 5))
	case "sel.Feather", "sel.Grow", "sel.Shrink":
		op: Sel_Op = def.id == "sel.Feather" ? .Feather : def.id == "sel.Grow" ? .Grow : .Shrink
		if !doc_sel_modify(d, op, macro_int(args, 0)) do return false, "there is no selection"
	case "edit.Fill":
		if p := layer_problem(d); p != "" do return false, p
		edit_fill(args[0].col)
	case "color.Foreground":
		set_fg(args[0].col)
	case "color.Background":
		bg = args[0].col
	case "brush.Preset":
		tools := macro_brush_tools()
		t := tools[clamp(macro_int(args, 0), 0, len(tools) - 1)]
		name := strings.trim_space(args[1].text)
		if !brush_from_preset(t, name, &brushes[t], &brush_preset[t]) {
			sb := strings.builder_make(context.temp_allocator)
			fmt.sbprintf(&sb, "%s has no preset %q. Its presets:", TOOL_NAMES[t], name)
			for p in brush_builtins(t) do fmt.sbprintf(&sb, " %q", p.name)
			for p in user_presets do if p.kind == brush_kind(t) do fmt.sbprintf(&sb, " %q", p.name)
			return false, strings.to_string(sb)
		}
		if macro_bool(args, 2) do select_tool_in_group(t)
	case "brush.Opacity", "brush.Size":
		t := paint_tool(cur_tool) ? cur_tool : Tool.Brush
		if def.id == "brush.Opacity" {
			brushes[t].opacity = macro_int(args, 0)
		} else {
			brushes[t].size = macro_int(args, 0)
		}
	case "image.Size":
		w, h := macro_int(args, 0), macro_int(args, 1)
		if w <= 0 && h <= 0 do return false, "give it a width or a height"
		if w <= 0 do w = max(int(f64(d.w) * f64(h) / f64(d.h) + 0.5), 1)
		if h <= 0 do h = max(int(f64(d.h) * f64(w) / f64(d.w) + 0.5), 1)
		if w != d.w || h != d.h do doc_image_size(d, w, h, Resample(macro_int(args, 2)))
	case "image.Scale":
		p := macro_int(args, 0)
		w, h := max(d.w * p / 100, 1), max(d.h * p / 100, 1)
		if w > 16000 || h > 16000 do return false, "the painting would be larger than 16000 pixels"
		if w != d.w || h != d.h do doc_image_size(d, w, h, Resample(macro_int(args, 1)))
	case "image.Canvas_Size":
		w, h := macro_int(args, 0), macro_int(args, 1)
		if w <= 0 do w = d.w
		if h <= 0 do h = d.h
		if w != d.w || h != d.h do doc_canvas_size_anchored(d, w, h, macro_int(args, 2))
	case "image.Rotate":
		a := macro_int(args, 0)
		if a % 360 != 0 do doc_rotate_any(d, f32(a))
	case "layer.Rotate":
		a := macro_int(args, 0)
		if a % 360 != 0 {
			if ok, why := layer_transform(d, .Rot_Any, f32(a)); !ok do return false, why
		}
	case "layer.Pick":
		i := d.active_layer
		add := macro_bool(args, 3)
		switch LAYER_PICKS[clamp(macro_int(args, 0), 0, len(LAYER_PICKS) - 1)] {
		case "all named":
			want := strings.to_lower(strings.trim_space(args[1].text), context.temp_allocator)
			if want == "" do return false, "give the name of the layers to pick"
			found := make([dynamic]int, context.temp_allocator)
			for &l, k in d.layers do if strings.contains(strings.to_lower(name_str(&l.name), context.temp_allocator), want) do append(&found, k)
			if len(found) == 0 do return false, fmt.tprintf("no layer's name has %s in it", strings.trim_space(args[1].text))
			if !add {
				d.active_layer = found[len(found) - 1]
				layer_sel_clear(d)
			}
			for k in found do layer_sel_add(d, k)
			d.edit_mask = false
			return true, ""
		case "name":
			want := strings.trim_space(args[1].text)
			if want == "" do return false, "give the name of the layer to pick"
			i = layer_by_name(d, want)
			if i < 0 do return false, fmt.tprintf("there is no layer called %s", want)
		case "above":
			i += 1
		case "below":
			i -= 1
		case "top":
			i = len(d.layers) - 1
		case "bottom":
			i = 0
		case "number":
			i = macro_int(args, 2) - 1
		}
		if i < 0 || i >= len(d.layers) do return false, "there is no such layer"
		if add {
			layer_sel_add(d, i)
		} else {
			d.active_layer = i
			layer_sel_clear(d)
		}
		d.edit_mask = false
	case "layer.Opacity", "layer.Blend", "layer.Visible", "layer.Lock", "layer.Rename":
		history_push(d)
		// every selected layer (the name only the active one: they would all be called the same)
		for li in layers_selected(d) {
		if def.id == "layer.Rename" && li != d.active_layer do continue
		l := &d.layers[li]
		switch def.id {
		case "layer.Opacity":
			l.opacity = u8(clamp(macro_int(args, 0), 0, 100) * 255 / 100)
		case "layer.Blend":
			l.blend = Blend(macro_int(args, 0))
			l.pass_through = false // a group with a blend mode combines its layers first
		case "layer.Visible":
			l.visible = macro_bool(args, 0)
		case "layer.Lock":
			l.locked = macro_bool(args, 0)
		case "layer.Rename":
			name_set(&l.name, strings.trim_space(args[0].text))
		}
		}
		doc_touch_all(d)
	case "sel.Polygon":
		pts := make([dynamic]Vec2, context.temp_allocator)
		pct := macro_int(args, 1) == 1
		for f in strings.fields(args[0].text, context.temp_allocator) {
			xs, _, ys := strings.partition(f, ",")
			x, xok := strconv.parse_f64(xs)
			y, yok := strconv.parse_f64(ys)
			if !xok || !yok do return false, fmt.tprintf("%q isn't a corner: write them as x,y x,y ...", f)
			if pct do x, y = x * f64(d.w) / 100, y * f64(d.h) / 100
			append(&pts, Vec2{f32(x), f32(y)})
		}
		if len(pts) < 3 do return false, "a polygon needs three corners or more"
		shape := sel_polygon(d.w, d.h, pts[:])
		defer delete(shape)
		history_push(d)
		doc_sel_set(d, sel_combine(d.sel != nil ? d.sel.v : nil, shape, Sel_Mode(clamp(macro_int(args, 2), 0, len(Sel_Mode) - 1))))
	case "layer.Offset", "layer.Flip":
		l := &d.layers[d.active_layer]
		if l.is_group do return false, "the active layer is a group: pick a layer in it"
		if l.locked do return false, "the layer is locked"
		if l.shape != nil do return false, "the active layer is a vector layer: rasterize it first (cmd.Layer_Rasterize)"
		if l.text.on && def.id == "layer.Flip" do return false, "a text layer can't be mirrored: turn it into pixels first (cmd.Layer_Rasterize)"
		history_push(d)
		if l.text.on {
			l.text.x += f32(macro_int(args, 0))
			l.text.y += f32(macro_int(args, 1))
			text_render_layer(d, d.active_layer)
		} else if def.id == "layer.Offset" {
			layer_remap(d, l, macro_int(args, 0), macro_int(args, 1), -1, 0)
		} else {
			at := args[1].num
			vert := macro_int(args, 0) == 1
			if at < 0 do at = f64(vert ? d.h : d.w) / 2
			layer_remap(d, l, 0, 0, vert ? 1 : 0, at)
		}
		doc_touch_all(d)
	case "frame.Go":
		f := macro_int(args, 0) - 1
		if f < 0 || f >= len(d.frames) do return false, "there is no such frame"
		set_frame(f)
	case "file.Save":
		if t := strings.trim_space(args[0].text); t != "" {
			path, pok, pmsg := macro_export_path(d, t, "ppnt")
			if !pok do return false, pmsg
			if !file_save_to(d, path) do return false, "it could not be saved"
		} else {
			if d.path == "" do return false, "the painting has never been saved: choose a file in the Save node"
			if !file_save(d, false) do return false, "it could not be saved"
		}
	case "file.Export":
		what := EXPORT_WHAT[clamp(macro_int(args, 0), 0, len(EXPORT_WHAT) - 1)]
		f := Export_Format(macro_int(args, 1))
		if int(f) >= EXPORT_STILL_FORMATS {
			if what != "image" do return false, "layers export as one picture each: pick png, jpg, bmp, tga, qoi or tiff"
			if len(d.frames) < 2 do return false, "this format needs more than one frame"
		}
		quality, scale := macro_int(args, 2), macro_int(args, 3)
		switch what {
		case "selected layers":
			path, pok, pmsg := macro_export_path(d, args[4].text, EXPORT_EXT[f], name_str(&d.layers[d.active_layer].name))
			if !pok do return false, pmsg
			pix, w, h := export_scaled(selected_layers_pixels(d), d.w, d.h, scale)
			defer delete(pix)
			data := export_encode(pix, w, h, f, quality)
			if data == nil || !write_file(path, data) do return false, fmt.tprintf("Failed to write %s", path_basename(path))
			return true, fmt.tprintf("Exported %s", path_basename(path))
		case "each selected layer":
			n := 0
			for li in layers_selected(d) {
				lname := palette_clean_name(name_str(&d.layers[li].name))
				if lname == "" do lname = fmt.tprintf("layer %d", li + 1)
				tmpl := args[4].text
				if !strings.contains(tmpl, "{layer}") {
					// each layer needs its own file: its name goes after the file's
					ext := path_ext(tmpl)
					tmpl = fmt.tprintf("%s-{layer}%s", strings.trim_suffix(tmpl, ext), ext)
				}
				path, pok, pmsg := macro_export_path(d, tmpl, EXPORT_EXT[f], lname)
				if !pok do return false, pmsg
				pix: []Color
				w, h: int
				if d.layers[li].is_group {
					pix, w, h = export_scaled(group_pixels(d, li, d.active_frame, context.allocator), d.w, d.h, scale)
				} else {
					pix, w, h = export_layer_pixels(d, li, scale)
				}
				data := export_encode(pix, w, h, f, quality)
				delete(pix)
				if data == nil || !write_file(path, data) do return false, fmt.tprintf("Failed to write %s", path_basename(path))
				n += 1
			}
			return true, fmt.tprintf("Exported %d layers", n)
		}
		path, pok, pmsg := macro_export_path(d, args[4].text, EXPORT_EXT[f], name_str(&d.layers[d.active_layer].name))
		if !pok do return false, pmsg
		return export_to_path(d, path, f, quality, scale, what == "active layer" ? d.active_layer : -1)
	case:
		return false, "unknown node"
	}
	return true, ""
}

@(private = "file")
macro_exec_cmd :: proc(d: ^Doc, c: Cmd) -> (ok: bool, msg: string) {
	l := &d.layers[d.active_layer]
	#partial switch c {
	case .Cut, .Clear, .Fill_Fg, .Fill_Bg, .Auto_Contrast, .Layer_Via_Cut:
		if p := layer_problem(d); p != "" do return false, p
	case .Crop_Sel:
		if d.sel == nil do return false, "there is no selection"
	case .Layer_Del:
		if layer_sel_multi(d) {
			n := 0
			for r in layers_selected_roots(d) do n += r - layer_span_start(d.layers[:], r) + 1
			if n >= len(d.layers) do return false, "they are all the layers there are"
		} else {
			s := layer_span_start(d.layers[:], d.active_layer)
			if d.active_layer - s + 1 >= len(d.layers) do return false, "it is the only layer"
		}
	case .Layer_Merge:
		if !layer_sel_multi(d) && !l.is_group && layer_merge_target(d) < 0 do return false, "there is no layer below in its group to merge into (select several layers to merge them)"
	case .Layer_Ungroup:
		if !l.is_group do return false, "the active layer is not a group"
	case .Layer_Text_To_Path:
		if !l.text.on do return false, "the layer is not a text layer"
	case .Frame_Del:
		if len(d.frames) < 2 do return false, "it is the only frame"
	case .Mask_Add:
		if l.is_group do return false, "a group has no mask"
		if l.has_mask do return false, "the layer already has a mask"
	case .Mask_From_Sel:
		if l.is_group do return false, "a group has no mask"
		if d.sel == nil do return false, "there is no selection"
		if l.has_mask do return false, "the layer already has a mask"
	case .Mask_Delete, .Mask_Apply, .Mask_Edit, .Mask_Enable:
		if !l.has_mask do return false, "the layer has no mask"
	case .Paste:
		if clip.pix == nil do return false, "the clipboard is empty"
	}
	run_cmd(c)
	return true, ""
}

@(private = "file")
macro_exec_fx :: proc(d: ^Doc, fx: Fx, args: []Macro_Value) -> (ok: bool, msg: string) {
	if layer_sel_multi(d) {
		// several layers selected: the effect goes on each of them that can take it (not groups, locked or hidden ones)
		sel := layers_selected(d)
		uids := make([]int, len(sel), context.temp_allocator)
		for li, k in sel do uids[k] = d.layers[li].uid
		active_uid := d.layers[d.active_layer].uid
		done := 0
		last_msg := ""
		for uid in uids {
			li := layer_find_uid(d.layers[:], uid)
			if li < 0 do continue
			d.active_layer = li
			if p := layer_problem(d); p != "" {
				last_msg = p
				continue
			}
			if lok, lmsg := macro_exec_fx_one(d, fx, args); lok {
				done += 1
			} else {
				last_msg = lmsg
			}
		}
		layer_sel_uids(d, uids, active_uid)
		if done == 0 do return false, fmt.tprintf("none of the selected layers could take it: %s", last_msg)
		return true, ""
	}
	if p := layer_problem(d); p != "" do return false, p
	return macro_exec_fx_one(d, fx, args)
}

// The effect on the active layer.
@(private = "file")
macro_exec_fx_one :: proc(d: ^Doc, fx: Fx, args: []Macro_Value) -> (ok: bool, msg: string) {
	def := &FX_DEFS[fx]
	st := Fx_State {
		fx   = fx,
		seed = u64(ui.time * 1000) + 1,
	}
	i := 0
	for _ in def.params {
		st.v[i] = macro_int(args, i)
		i += 1
	}
	if def.flag != "" {
		st.flag = macro_bool(args, i)
		i += 1
	}
	if def.choice != nil do st.choice = macro_int(args, i)
	if !live_begin() do return false, "the layer can't be changed"
	fxs = st
	fx_apply_now()
	live_finish()
	return true, ""
}

// Selects a rectangle or an ellipse fitting the box, combined with the selection by `mode` (Sel_Mode order).
sel_shape :: proc(d: ^Doc, ellipse: bool, x, y, w, h: f64, mode: int) {
	a, b := Vec2{f32(x), f32(y)}, Vec2{f32(x + w), f32(y + h)}
	shape := ellipse ? sel_ellipse(d.w, d.h, a, b) : sel_rect(d.w, d.h, a, b)
	defer delete(shape)
	history_push(d)
	doc_sel_set(d, sel_combine(d.sel != nil ? d.sel.v : nil, shape, Sel_Mode(clamp(mode, 0, len(Sel_Mode) - 1))))
}

// The folder a path starts with, without the last slash.
@(private = "file")
path_dir :: proc(p: string) -> string {
	i := strings.last_index_any(p, "/\\")
	return i >= 0 ? p[:i] : ""
}

// An export path from its template: {dir} the painting's folder, {name} its file name, {frame} the frame number,
// {ext} the format's extension. Adds the extension if the result has none.
macro_export_path :: proc(d: ^Doc, tmpl, ext: string, layer_name := "") -> (path: string, ok: bool, msg: string) {
	dir := d.path != "" ? path_dir(d.path) : ""
	name := d.path != "" ? path_stem(d.path) : name_str(&d.title)
	if strings.contains(tmpl, "{dir}") && dir == "" {
		return "", false, "the painting has never been saved, so {dir} is not a folder yet"
	}
	p := tmpl
	p, _ = strings.replace_all(p, "{dir}", dir, context.temp_allocator)
	p, _ = strings.replace_all(p, "{name}", name, context.temp_allocator)
	p, _ = strings.replace_all(p, "{frame}", fmt.tprintf("%03d", d.active_frame + 1), context.temp_allocator)
	p, _ = strings.replace_all(p, "{layer}", palette_clean_name(layer_name), context.temp_allocator)
	p, _ = strings.replace_all(p, "{ext}", ext, context.temp_allocator)
	p = strings.trim_space(p)
	if p == "" || strings.has_suffix(p, "/") || strings.has_suffix(p, "\\") do return "", false, "the file name is empty"
	is_abs := strings.has_prefix(p, "/") || strings.has_prefix(p, "\\") || (len(p) > 2 && p[1] == ':')
	if !is_abs {
		if dir == "" do return "", false, "the painting has never been saved, so the file needs a full path"
		p = fmt.tprintf("%s/%s", dir, p)
	}
	// the file gets the format's extension, whatever was typed
	if path_ext(p) == "" {
		p = fmt.tprintf("%s.%s", p, ext)
	} else if lower_ext(p) != fmt.tprintf(".%s", ext) {
		p = fmt.tprintf("%s.%s", strings.trim_suffix(p, path_ext(p)), ext)
	}
	return p, true, ""
}

// The template a recorded export uses: the painting's folder and name become {dir} and {name}, so the macro works
// on other paintings too.
export_path_template :: proc(d: ^Doc, path: string) -> string {
	if d.path == "" do return path
	dir, file := path_dir(path), path_basename(path)
	stem, ext := path_stem(file), path_ext(file)
	if stem == path_stem(d.path) do stem = "{name}"
	if strings.equal_fold(dir, path_dir(d.path)) do dir = "{dir}"
	return fmt.tprintf("%s/%s%s", dir, stem, ext)
}

// Records an applied effect with its settings.
fx_record :: proc(st: ^Fx_State) {
	if !macro_recording() do return
	def := &FX_DEFS[st.fx]
	args := make([dynamic]string, context.temp_allocator)
	for p, i in def.params do append(&args, macro_key(p.name), fmt.tprint(st.v[i]))
	if def.flag != "" do append(&args, macro_key(def.flag), st.flag ? "1" : "0")
	if def.choice != nil do append(&args, def.choice_key, def.choice[clamp(st.choice, 0, len(def.choice) - 1)])
	macro_record(fmt.tprintf("fx.%v", st.fx), ..args[:])
}

// ---------------------------------------------------------------------------
// Running
// ---------------------------------------------------------------------------

@(private = "file")
macro_doc: ^Doc

macro_begin :: proc() -> (ok: bool, msg: string) {
	if doc == nil do return false, "there is no painting open"
	if fx_sandbox {
		// a layer's effects, on a copy of it: nothing else is touched
		history_push(doc)
		doc.history_hold += 1
		macro_doc = doc
		return true, ""
	}
	if dialog.kind != .None do return false, mcp_window_open(dialog.kind)
	tools_commit_pending()
	stop_playback()
	history_push(doc)
	doc.history_hold += 1
	macro_doc = doc
	return true, ""
}

macro_end :: proc(keep: bool) {
	d := macro_doc
	macro_doc = nil
	if d == nil do return
	d.history_hold -= 1
	if !keep {
		history_revert(d)
		doc_touch_all(d)
	}
	d.thumb_dirty = true
	d.sel_dirty = true
}

// ---------------------------------------------------------------------------
// Recording, import, export and the Macros window
// ---------------------------------------------------------------------------

FILTERS_MACRO := [?]Filter{{"Pangolin Paints macro (*.pmacro)", "*.pmacro"}, {"All files", "*.*"}}

macro_record_toggle :: proc() {
	if !macro_recording() {
		macro_record_start()
		set_status("Recording a macro: the commands you use now become its steps. Choose Macros > Stop Recording to finish.")
		return
	}
	m := macro_record_stop()
	if m == nil {
		set_status("Stopped recording. Nothing was recorded, so no macro was saved.")
		return
	}
	macro_set_name(m, "Recorded macro")
	if !macro_add(m) {
		macro_free(m)
		show_message("Macro", "Could not write the macro file.")
		return
	}
	set_statusf("Saved macro %s", m.name)
	macro_editor_open(m.name)
}

macro_import :: proc() {
	os_dir := macro_dir()
	p, ok := native_dialog(false, "Import macro", FILTERS_MACRO[:], "pmacro", "", os_dir)
	if !ok do return
	defer delete(p)
	name, iok, msg := macro_import_file(p)
	if !iok {
		show_message("Macro", msg)
		return
	}
	set_statusf("Imported macro %s", name)
}

macro_export :: proc(m: ^Macro) {
	p, ok := native_dialog(true, "Export macro", FILTERS_MACRO[:], "pmacro", fmt.tprintf("%s%s", m.name, MACRO_EXT))
	if !ok do return
	defer delete(p)
	if macro_export_file(m, p) {
		set_statusf("Exported macro to %s", path_basename(p))
	} else {
		show_message("Macro", "Could not write the macro file.")
	}
}

// A step as the Macros window lists it: the node's name and its settings.
macro_step_text :: proc(n: ^Macro_Node) -> string {
	def := macro_def_find(n.kind)
	if def == nil do return fmt.tprintf("%s (not in this version)", n.kind)
	if len(def.settings) == 0 do return def.name
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, def.name)
	vals := macro_node_own_values(n, def)
	for &s, i in def.settings {
		strings.write_string(&sb, i == 0 ? ": " : ", ")
		v := macro_value_text(&s, vals[i])
		if s.type == .Number && s.div > 0 do v = macro_num_text(vals[i].num / s.div)
		fmt.sbprintf(&sb, "%s %s%s", strings.to_lower(s.name, context.temp_allocator), v, s.type == .Number ? s.suffix : "")
	}
	return strings.to_string(sb)
}

MACRO_STEP_LINES :: 7

dlg_macros :: proc() {
	c := dialog_frame("Macros", 500, 64 + MACRO_STEP_LINES * 14 + 68)
	y := c.y
	n := len(macro_lib)
	if n == 0 {
		text(c.x, y + 3, "No macros yet. Record one: Macros > Record Macro.", C_TEXT_DIM)
	} else {
		@(static) names: [MACRO_MAX]string
		// layer effects say so, with their trigger (this frame's text: the list is rebuilt every frame)
		for m, i in macro_lib do names[i] = macro_is_layer_effect(m) ? fmt.tprintf("%s  (layer effect, %s)", m.name, macro_trigger_text(m)) : m.name
		dialog.a = clamp(dialog.a, 0, n - 1)
		PICK_TIP :: "The macro the buttons below act on."
		tip_text(c.x, y + 3, "Macro", C_TEXT, {"Macro", PICK_TIP})
		if nv, ch := combo(Rect{c.x + 60, y, c.w - 60 - 132, 14}, names[:n], dialog.a, {"Macro", PICK_TIP}); ch {
			dialog.a = nv
			dialog.flag = false
		}
		m := macro_lib[dialog.a]
		// a layer effect runs on its layers, as its trigger says, not from here
		run_tip := macro_is_layer_effect(m) ? fmt.tprintf("This macro is a layer effect (%s): it runs on the layers it's added to, in Layer > Layer Effects. To run it from here, set its Start node's Trigger to On Hotkey.", macro_trigger_text(m)) : "Run this macro on the painting. One Undo takes it all back."
		if button(Rect{c.x + c.w - 60, y - 1, 60, 16}, "Run", {"", run_tip}, !macro_is_layer_effect(m)) {
			dialog_close()
			macro_run_named(m.name)
			return
		}
		if button(Rect{c.x + c.w - 60 - 6 - 60, y - 1, 60, 16}, "Edit", {"", "Open this macro in the node editor."}) {
			dialog_close()
			macro_editor_open(m.name)
			return
		}
		if dialog.b != dialog.a {
			dialog.b = dialog.a
			name_set(&dialog.name, m.name)
		}
		y += 22
		// the steps, in the order they run
		chain, ok, msg := macro_chain(m)
		if !ok {
			text_clipped(Rect{c.x, y, c.w, 14}, fmt.tprintf("This macro can't run: %s.", msg), C_DANGER)
		} else if len(chain) == 0 {
			text(c.x, y, "This macro has no steps.", C_TEXT_DIM)
		} else {
			for s, i in chain {
				if i == MACRO_STEP_LINES - 1 && len(chain) > MACRO_STEP_LINES {
					text(c.x, y + i32(i) * 14, fmt.tprintf("... and %d more steps", len(chain) - i), C_TEXT_DIM)
					break
				}
				text_clipped(Rect{c.x, y + i32(i) * 14, c.w, 14}, fmt.tprintf("%d. %s", i + 1, macro_step_text(s)), C_TEXT)
			}
		}
		y += MACRO_STEP_LINES * 14 + 8
		NAME_TIP :: "A new name for the macro. Tool groups that hold it by its old name need it added again."
		tip_text(c.x, y + 3, "Name", C_TEXT, {"Name", NAME_TIP})
		text_field(Rect{c.x + 60, y, c.w - 60 - 66, 14}, &dialog.name, {"Name", NAME_TIP})
		if button(Rect{c.x + c.w - 60, y - 1, 60, 16}, "Rename", {"", "Give the macro the name typed here."}) {
			old := strings.clone(m.name, context.temp_allocator)
			if rok, rmsg := macro_rename(m, name_str(&dialog.name)); rok {
				tool_groups_rename_macro(old, m.name)
				for x, i in macro_lib do if x == m do dialog.a = i
				dialog.b = dialog.a
				set_statusf("Renamed the macro to %s", m.name)
			} else {
				set_status(rmsg)
			}
		}
		y += 24
		if button(Rect{c.x, y, 80, 16}, "Export...", {"", "Save this macro to a .pmacro file you can share."}) {
			macro_export(m)
		}
		if button(Rect{c.x + 86, y, 80, 16}, dialog.flag ? "Really delete?" : "Delete", {"", "Delete this macro. Click twice: it can't be undone."}) {
			if dialog.flag {
				name := strings.clone(m.name, context.temp_allocator)
				macro_delete(m)
				dialog.flag = false
				dialog.b = -1
				set_statusf("Deleted macro %s", name)
			} else {
				dialog.flag = true
			}
		}
	}
	// on the same row as Export and Delete, at the right
	y = c.y + 22 + MACRO_STEP_LINES * 14 + 8 + 24
	if button(Rect{c.x + c.w - 80, y, 80, 16}, "Import...", {"", cmd_help(.Macro_Import)}) {
		macro_import()
	}
	if button(Rect{c.x + c.w - 80 - 6 - 104 - 6 - 80, y, 80, 16}, "New...", {"", cmd_help(.Macro_Editor)}) {
		dialog_close()
		macro_editor_open()
		return
	}
	if button(Rect{c.x + c.w - 80 - 6 - 104, y, 104, 16}, macro_recording() ? "Stop Recording" : "Record New...", {"", cmd_help(.Macro_Record)}, true, macro_recording()) {
		dialog_close()
		macro_record_toggle()
		return
	}
	ok, _ := dialog_buttons(c, "Close this window (Enter).", "Close", "")
	if ok || IsKeyPressed(.ESCAPE) {
		dialog_close()
	}
}

// Moves a layer's pixels and mask by (dx, dy), or with `flip` 0 / 1 mirrors them around the vertical line x = `at` /
// the horizontal line y = `at` (canvas pixels; a pixel's middle is at +0.5). Pixels that land off the canvas are lost.
@(private = "file")
layer_remap :: proc(d: ^Doc, l: ^Layer, dx, dy, flip: int, at: f64) {
	w, h := d.w, d.h
	remap :: proc(g: ^Tiles, w, h, dx, dy, flip: int, at: f64, empty: Color) {
		src := make([]Color, w * h)
		defer delete(src)
		out := make([]Color, w * h)
		defer delete(out)
		tiles_to_buf(g, w, h, src, empty)
		for y in 0 ..< h {
			for x in 0 ..< w {
				sx, sy := x - dx, y - dy
				if flip == 0 do sx = int(math.floor(2 * at - (f64(x) + 0.5)))
				if flip == 1 do sy = int(math.floor(2 * at - (f64(y) + 0.5)))
				out[y * w + x] = sx >= 0 && sy >= 0 && sx < w && sy < h ? src[sy * w + sx] : empty
			}
		}
		tiles_from_buf(g, w, h, out, empty)
	}
	remap(&l.pix, w, h, dx, dy, flip, at, {})
	if l.has_mask do remap(&l.mask, w, h, dx, dy, flip, at, MASK_EMPTY)
}
