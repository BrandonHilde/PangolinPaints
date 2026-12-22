package pangolin

import "core:encoding/json"
import "core:fmt"
import "core:hash"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"

// ---------------------------------------------------------------------------
// The brush library: brushes as files that can be shared
// ---------------------------------------------------------------------------
//
// A brush file (.pbrush) is a zip holding brush.json (the settings) and the brush's pictures as PNGs, so a brush can
// also be made or taken apart with any zip and image program. A file can hold several brushes, each in a folder of
// its own. docs/BRUSH_FORMAT.md describes the format; brush_fields and brush_flags below are its list of settings.
//
// The library is the `brushes` folder next to the settings, one file per brush. Its brushes join the built-in presets
// of their tool (brush_builtins), so everything that picks a preset by name can pick them: the preset lists, tool
// groups, workspaces, macros and the MCP server.
BRUSH_EXT :: ".pbrush"
BRUSH_FORMAT :: "pangolin-brush"
BRUSH_FORMAT_VERSION :: 1
BRUSH_FILE_MAX :: 64 << 20 // bytes of one file, and of one entry in it unpacked

Lib_Brush :: struct {
	name, author, license, notes: string,
	path: string, // its file
	tool: Tool,
	b:    Brush,
	ints: [BRUSH_INTS]int, // b, as presets keep it
}

lib_brushes: [dynamic]Lib_Brush

FILTERS_BRUSH := [?]Filter{{"Pangolin brush (*.pbrush)", "*.pbrush"}, {"All files", "*.*"}}
FILTERS_BRUSH_IN := [?]Filter {
	{"Brushes and pictures", "*.pbrush;*.gbr;" + COMMON_IMAGE_PATTERN},
	{"Pangolin brush (*.pbrush)", "*.pbrush"},
	{"GIMP brush (*.gbr)", "*.gbr"},
	{"All files", "*.*"},
}
FILTERS_BRUSH_PIC := [?]Filter{{"Pictures", COMMON_IMAGE_PATTERN + ";*.gbr"}, {"All files", "*.*"}}

// The tools' names in brush files (the MCP server's too).
BRUSH_TOOL_KEYS := [?]struct {
	key:  string,
	tool: Tool,
}{{"brush", .Brush}, {"oil", .Oil}, {"watercolor", .Watercolor}, {"smudge", .Smudge}, {"blend", .Blender}, {"eraser", .Eraser}, {"blur", .Blur}, {"dodge", .Dodge}, {"clone", .Clone}, {"line", .Line}}

TIP_KEYS := [Brush_Tip]string{.Round = "round", .Bristle = "bristle", .Chalk = "chalk", .Flat = "flat", .Image = "image"}
PRESSURE_KEYS := [Pressure]string{.Off = "off", .Taper = "taper", .Speed = "speed", .Pen = "pen"}
TONE_KEYS := [3]string{"shadows", "midtones", "highlights"}
BLEND_TYPE_KEYS := [Blend_Type]string{.Merge = "merge", .Smear = "smear", .Edges = "edges", .Dry = "dry", .Tint = "tint"}
MIXING_KEYS := [Blend_Mixing]string{.Smooth = "smooth", .Paint = "paint", .Plain = "plain"}

Brush_Field :: struct {
	key:    string,
	v:      ^int,
	lo, hi: int,
}

Brush_Flag :: struct {
	key: string,
	v:   ^bool,
}

brush_fields :: proc(b: ^Brush) -> [20]Brush_Field {
	return {
		{"size", &b.size, 1, BRUSH_MAX},
		{"opacity", &b.opacity, 1, 100},
		{"flow", &b.flow, 1, 100},
		{"hardness", &b.hardness, 0, 100},
		{"spacing", &b.spacing, 1, 200},
		{"smoothing", &b.smoothing, 0, 100},
		{"scatter", &b.scatter, 0, 100},
		{"size_jitter", &b.size_jitter, 0, 100},
		{"angle", &b.angle, 0, 359},
		{"angle_jitter", &b.angle_jitter, 0, 100},
		{"roundness", &b.roundness, 5, 100},
		{"taper_length", &b.taper, 1, 100},
		{"load", &b.load, 0, 100},
		{"wet", &b.wet, 0, 100},
		{"bristles", &b.bristles, 0, 100},
		{"strength", &b.strength, 0, 100},
		{"edges", &b.edge, 0, 100},
		{"granulation", &b.granulation, 0, 100},
		{"dry_paint", &b.dry_paint, 0, 100},
		{"reach", &b.reach, 0, 100},
	}
}

brush_flags :: proc(b: ^Brush) -> [6]Brush_Flag {
	return {
		{"rotate", &b.follow},
		{"pressure_size", &b.p_size},
		{"pressure_opacity", &b.p_opacity},
		{"airbrush", &b.airbrush},
		{"alternate", &b.alt_mode},
		{"all_layers", &b.clone_merged},
	}
}

lib_dir_override: string // the self-tests use a folder of their own

brush_lib_dir :: proc() -> string {
	return lib_dir_override != "" ? lib_dir_override : fmt.tprintf("%sbrushes/", gfx_data_dir())
}

// A brush's name: it is also its file's name, and is stored in settings lines, so what neither can hold is left out.
brush_clean_name :: proc(s: string) -> string {
	return palette_clean_name(s)
}

// ---------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------

Zip_File :: struct {
	name: string,
	data: []u8,
}

// A zip archive (temp memory). Entries are deflated when that makes them smaller.
zip_make :: proc(files: []Zip_File) -> []u8 {
	out := make([dynamic]u8, context.temp_allocator)
	put16 :: proc(o: ^[dynamic]u8, v: int) {append(o, u8(v), u8(v >> 8))}
	put32 :: proc(o: ^[dynamic]u8, v: int) {append(o, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))}
	// what the local header and the central directory have in common
	common :: proc(o: ^[dynamic]u8, f: Zip_File, method, csize: int, crc: u32) {
		put16(o, 20) // version needed: 2.0
		put16(o, 0x0800) // names are UTF-8
		put16(o, method)
		put32(o, 0x00210000) // 1980-01-01: a brush saved twice makes the same file
		put32(o, int(crc))
		put32(o, csize)
		put32(o, len(f.data))
		put16(o, len(f.name))
		put16(o, 0)
	}
	Info :: struct {
		offset, method, csize: int,
		crc: u32,
	}
	infos := make([]Info, len(files), context.temp_allocator)
	for f, i in files {
		body := f.data
		n := &infos[i]
		n.offset, n.crc = len(out), hash.crc32(f.data)
		if packed, ok := deflate_raw(f.data); ok && len(packed) < len(f.data) do body, n.method = packed, 8
		n.csize = len(body)
		put32(&out, 0x04034b50)
		common(&out, f, n.method, n.csize, n.crc)
		append(&out, f.name)
		append(&out, ..body)
	}
	dir := len(out)
	for f, i in files {
		put32(&out, 0x02014b50)
		put16(&out, 20)
		common(&out, f, infos[i].method, infos[i].csize, infos[i].crc)
		for _ in 0 ..< 3 do put16(&out, 0) // comment, disk, internal attributes
		put32(&out, 0)
		put32(&out, infos[i].offset)
		append(&out, f.name)
	}
	size := len(out) - dir
	put32(&out, 0x06054b50)
	put32(&out, 0)
	put16(&out, len(files))
	put16(&out, len(files))
	put32(&out, size)
	put32(&out, dir)
	put16(&out, 0)
	return out[:]
}

// brush.json (temp memory). `tip`, `tex`: whether the file has those pictures.
@(private = "file")
brush_json :: proc(l: ^Lib_Brush, tip, tex: bool) -> string {
	sb := strings.builder_make(context.temp_allocator)
	line :: proc(sb: ^strings.Builder, key, v: string) {
		fmt.sbprintf(sb, "  \"%s\": ", key)
		json_str(sb, v)
		strings.write_string(sb, ",\n")
	}
	fmt.sbprintf(&sb, "{{\n  \"format\": \"%s\",\n  \"version\": %d,\n", BRUSH_FORMAT, BRUSH_FORMAT_VERSION)
	line(&sb, "name", l.name)
	for t in BRUSH_TOOL_KEYS do if t.tool == l.tool do line(&sb, "tool", t.key)
	if l.author != "" do line(&sb, "author", l.author)
	if l.license != "" do line(&sb, "license", l.license)
	if l.notes != "" do line(&sb, "notes", l.notes)
	b := l.b
	shape := b.tip == .Image && !tip ? Brush_Tip.Round : b.tip
	fmt.sbprintf(&sb, "  \"tip\": {{\"shape\": \"%s\"%s%s},\n", TIP_KEYS[shape], tip ? `, "image": "tip.png"` : "", tip && b.tip_color ? `, "colors": true` : "")
	fmt.sbprintf(&sb, "  \"texture\": {{%s\"strength\": %d, \"scale\": %d, \"cut\": %v},\n", tex ? `"image": "texture.png", ` : "", b.grain, b.tex_scale, b.tex_cut)
	strings.write_string(&sb, "  \"settings\": {\n")
	for f in brush_fields(&b) do fmt.sbprintf(&sb, "    \"%s\": %d,\n", f.key, f.v^)
	for f in brush_flags(&b) do fmt.sbprintf(&sb, "    \"%s\": %v,\n", f.key, f.v^)
	fmt.sbprintf(&sb, "    \"pressure\": \"%s\",\n    \"tones\": \"%s\",\n", PRESSURE_KEYS[b.pressure], TONE_KEYS[clamp(b.tone, 0, 2)])
	fmt.sbprintf(&sb, "    \"blend_type\": \"%s\",\n    \"mixing\": \"%s\"\n  }\n}\n", BLEND_TYPE_KEYS[b.blend_type], MIXING_KEYS[b.mixing])
	return strings.to_string(sb)
}

// The bytes of a brush file holding `list` (temp memory).
brush_file_make :: proc(list: []Lib_Brush) -> []u8 {
	files := make([dynamic]Zip_File, context.temp_allocator)
	for &l, i in list {
		dir := len(list) == 1 ? "" : fmt.tprintf("%02d %s/", i + 1, brush_clean_name(l.name))
		tip, tex: []u8
		if l.b.tip == .Image do if m := brush_img_get(l.b.tip_id); m != nil do tip = brush_img_png(m)
		// (the plain paper is the program's own and stays unnamed)
		if l.b.tex_id != 0 do if m := brush_img_get(l.b.tex_id); m != nil do tex = brush_img_png(m)
		append(&files, Zip_File{fmt.tprintf("%sbrush.json", dir), transmute([]u8)brush_json(&l, tip != nil, tex != nil)})
		if tip != nil do append(&files, Zip_File{fmt.tprintf("%stip.png", dir), tip})
		if tex != nil do append(&files, Zip_File{fmt.tprintf("%stexture.png", dir), tex})
	}
	return zip_make(files[:])
}

// ---------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------

// The brushes in a brush file. Their strings are the caller's (lib_brush_free); `msg` says what is wrong when there
// are none. Settings that are missing or make no sense keep the tool's defaults, and unknown ones are ignored, so
// files from newer versions still load.
brush_file_read :: proc(data: []u8) -> (list: [dynamic]Lib_Brush, msg: string) {
	if len(data) > BRUSH_FILE_MAX do return nil, "The file is too large for a brush."
	entries, ok := zip_entries(data)
	if !ok do return nil, "This is not a brush file."
	for e in entries {
		if e.name != "brush.json" && !strings.has_suffix(e.name, "/brush.json") do continue
		if e.usize > 1 << 20 do continue
		text, tok := zip_read(data, entries[:], e.name)
		if !tok do continue
		l, lmsg := brush_json_read(text, data, entries[:], e.name[:len(e.name) - len("brush.json")])
		if lmsg != "" {
			if msg == "" do msg = lmsg
			continue
		}
		append(&list, l)
	}
	if len(list) > 0 do return list, ""
	return list, msg != "" ? msg : "There is no brush in this file."
}

@(private = "file")
brush_json_read :: proc(text, zip: []u8, entries: []Zip_Entry, dir: string) -> (l: Lib_Brush, msg: string) {
	v, err := json.parse(text, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	o, ook := v.(json.Object)
	if err != nil || !ook do return {}, "The brush's settings (brush.json) can't be read."
	str :: proc(o: json.Object, key: string) -> string {
		s, _ := o[key].(json.String)
		return string(s)
	}
	number :: proc(o: json.Object, key: string, lo, hi: int, v: ^int) {
		#partial switch n in o[key] {
		case json.Integer:
			v^ = int(clamp(n, i64(lo), i64(hi)))
		case json.Float:
			if n == n do v^ = int(math.round(clamp(n, f64(lo), f64(hi))))
		}
	}
	pick :: proc(o: json.Object, key: string, keys: [$E]string, v: ^E) {
		s := str(o, key)
		for k, e in keys do if strings.equal_fold(k, s) do v^ = e
	}
	if str(o, "format") != BRUSH_FORMAT do return {}, "This is not a Pangolin brush file."
	version := 1
	number(o, "version", 0, 1 << 30, &version)
	if version > BRUSH_FORMAT_VERSION do return {}, "This brush was made for a newer version of Pangolin Paints."
	name := brush_clean_name(str(o, "name"))
	if name == "" do name = "Brush"
	found := false
	for t in BRUSH_TOOL_KEYS do if strings.equal_fold(t.key, str(o, "tool")) do l.tool, found = t.tool, true
	if !found do l.tool = .Brush

	b := brush_default(l.tool)
	set, _ := o["settings"].(json.Object)
	for f in brush_fields(&b) do number(set, f.key, f.lo, f.hi, f.v)
	for f in brush_flags(&b) do if x, xok := set[f.key].(json.Boolean); xok do f.v^ = x
	pick(set, "pressure", PRESSURE_KEYS, &b.pressure)
	pick(set, "blend_type", BLEND_TYPE_KEYS, &b.blend_type)
	pick(set, "mixing", MIXING_KEYS, &b.mixing)
	for k, i in TONE_KEYS do if strings.equal_fold(k, str(set, "tones")) do b.tone = i

	picture :: proc(o: json.Object, dir: string, zip: []u8, entries: []Zip_Entry, use: Img_Use) -> (int, bool) {
		n := str(o, "image")
		if n == "" do return 0, true
		full := strings.concatenate({dir, n}, context.temp_allocator)
		for e in entries do if e.name == full && e.usize > BRUSH_FILE_MAX do return 0, false
		png, ok := zip_read(zip, entries, full)
		if !ok do return 0, false
		return brush_img_add(use, png)
	}
	tip, _ := o["tip"].(json.Object)
	b.tip_color = tip["colors"].(json.Boolean) or_else false
	pok: bool
	b.tip_id, pok = picture(tip, dir, zip, entries, b.tip_color ? .Tip_Color : .Tip)
	if !pok do return {}, "The brush's tip picture is missing or isn't a PNG."
	b.tip = b.tip_id != 0 ? .Image : .Round
	pick(tip, "shape", TIP_KEYS, &b.tip)
	if b.tip == .Image && b.tip_id == 0 do b.tip = .Round
	tex, _ := o["texture"].(json.Object)
	b.tex_id, pok = picture(tex, dir, zip, entries, .Texture)
	if !pok do return {}, "The brush's texture picture is missing or isn't a PNG."
	b.grain = b.tex_id != 0 ? 60 : b.grain
	number(tex, "strength", 0, 100, &b.grain)
	number(tex, "scale", TEX_SCALE_MIN, TEX_SCALE_MAX, &b.tex_scale)
	b.tex_cut = tex["cut"].(json.Boolean) or_else b.tex_id != 0

	l.name = strings.clone(name)
	l.author = strings.clone(str(o, "author"))
	l.license = strings.clone(str(o, "license"))
	l.notes = strings.clone(str(o, "notes"))
	l.b = b
	l.ints = brush_to_ints(b)
	return l, ""
}

lib_brush_free :: proc(l: Lib_Brush) {
	delete(l.name)
	delete(l.author)
	delete(l.license)
	delete(l.notes)
	delete(l.path)
}

lib_brushes_free :: proc(list: ^[dynamic]Lib_Brush) {
	for l in list do lib_brush_free(l)
	delete(list^)
	list^ = nil
}

// ---------------------------------------------------------------------------
// The library folder
// ---------------------------------------------------------------------------

// Reads the library again, sorted by name. Two brushes of a tool can't share a name (files copied into the folder by
// hand could): the later one gets a number.
brush_lib_refresh :: proc() {
	for l in lib_brushes do lib_brush_free(l)
	clear(&lib_brushes)
	brush_pictures_load()
	files, err := os.read_directory_by_path(brush_lib_dir(), -1, context.temp_allocator)
	if err != nil do return
	slice.sort_by(files, proc(a, b: os.File_Info) -> bool {return a.name < b.name})
	for f in files {
		if f.type == .Directory || lower_ext(f.name) != BRUSH_EXT || f.size > BRUSH_FILE_MAX do continue
		data, ok := read_file(f.fullpath)
		if !ok do continue
		list, _ := brush_file_read(data)
		delete(data)
		for l in list {
			n := l
			n.path = strings.clone(f.fullpath)
			// (the user's presets don't count here: they are read after the library when the program starts)
			if u := brush_unique_name(n.tool, n.name, false); u != n.name {
				delete(n.name)
				n.name = strings.clone(u)
			}
			append(&lib_brushes, n)
		}
		delete(list)
	}
	slice.stable_sort_by(lib_brushes[:], proc(a, b: Lib_Brush) -> bool {
		return strings.to_lower(a.name, context.temp_allocator) < strings.to_lower(b.name, context.temp_allocator)
	})
}

lib_brush_find :: proc(t: Tool, name: string) -> int {
	for l, i in lib_brushes do if l.tool == t && l.name == name do return i
	return -1
}

// Is `name` taken by one of tool `t`'s presets: built-in, in the library, or (with `user`) the user's?
brush_name_used :: proc(t: Tool, name: string, user := true) -> bool {
	if name == ERASER_MATCH do return true
	for p in presets do if p.tool == t && p.name == name do return true
	return lib_brush_find(t, name) >= 0 || (user && preset_find(brush_kind(t), name) >= 0)
}

brush_unique_name :: proc(t: Tool, name: string, user := true) -> string {
	n := name
	for k := 2; brush_name_used(t, n, user); k += 1 do n = fmt.tprintf("%s %d", name, k)
	return n
}

// Writes a brush to the library and reads the library again. `replace`: the file of the brush it takes the place of.
// Returns the name it got.
brush_lib_save :: proc(l_in: Lib_Brush, replace := "") -> (name: string, ok: bool) {
	l := l_in
	base := brush_clean_name(l.name)
	if base == "" do return "", false
	old := strings.clone(replace, context.temp_allocator)
	// a file holding several brushes isn't replaced: the edited brush is saved beside it
	if old != "" {
		n := 0
		for x in lib_brushes do if x.path == old do n += 1
		if n > 1 do old = ""
	}
	// a brush may keep its own name when it is replaced
	same := false
	for x in lib_brushes do if old != "" && x.path == old && x.tool == l.tool && x.name == base do same = true
	l.name = same ? base : brush_unique_name(l.tool, base)
	name = strings.clone(l.name, context.temp_allocator)
	os.make_directory_all(brush_lib_dir())
	path := fmt.tprintf("%s%s%s", brush_lib_dir(), l.name, BRUSH_EXT)
	for k := 2; path != old && os.exists(path); k += 1 do path = fmt.tprintf("%s%s (%d)%s", brush_lib_dir(), l.name, k, BRUSH_EXT)
	if !write_file(path, brush_file_make({l})) do return "", false
	if old != "" && old != path do os.remove(old)
	brush_lib_refresh()
	return name, true
}

// Removes a brush from the library. Other brushes in the same file are kept, each in a file of its own.
brush_lib_delete :: proc(i: int) -> bool {
	if i < 0 || i >= len(lib_brushes) do return false
	path := strings.clone(lib_brushes[i].path, context.temp_allocator)
	for l, k in lib_brushes {
		if k == i || l.path != path do continue
		to := fmt.tprintf("%s%s%s", brush_lib_dir(), l.name, BRUSH_EXT)
		for n := 2; os.exists(to); n += 1 do to = fmt.tprintf("%s%s (%d)%s", brush_lib_dir(), l.name, n, BRUSH_EXT)
		if !write_file(to, brush_file_make({l})) do return false
	}
	ok := os.remove(path) == nil
	brush_lib_refresh()
	return ok
}

// Adds every brush in a file to the library. A brush that is in it already, settings, pictures and all, isn't added
// twice. Returns how many were added and the first brush of the file, to pick it.
brush_import_data :: proc(data: []u8) -> (added, had: int, first: Tool, first_name: string, msg: string) {
	list: [dynamic]Lib_Brush
	list, msg = brush_file_read(data)
	defer lib_brushes_free(&list)
	next: for l in list {
		note :: proc(t: Tool, name: string, first: ^Tool, first_name: ^string) {
			if first_name^ == "" do first^, first_name^ = t, strings.clone(name, context.temp_allocator)
		}
		for x in lib_brushes do if x.tool == l.tool && x.ints == l.ints && strings.has_prefix(x.name, l.name) {
			had += 1
			note(x.tool, x.name, &first, &first_name)
			continue next
		}
		name, ok := brush_lib_save(l)
		if !ok {
			msg = "The brush could not be written to the brushes folder."
			continue
		}
		added += 1
		note(l.tool, name, &first, &first_name)
	}
	return
}

// Picks a tool and one of its presets, as clicking them in the options bar does.
brush_pick :: proc(t: Tool, name: string) -> bool {
	select_tool_in_group(t) // (first: another group's own brushes may be loaded with it)
	if !brush_from_preset(t, name, &brushes[t], &brush_preset[t]) do return false
	macro_record_brush_preset(t, name)
	return true
}

// Opens a brush file: adds its brushes to the library and picks the first. Used by Import, dropping and opening one.
brush_import_path :: proc(path: string) {
	data, rok := read_file(path)
	if !rok {
		show_message("Import Brushes", fmt.tprintf("Cannot read %s", path_basename(path)))
		return
	}
	defer delete(data)
	added, had, t, name, msg := brush_import_data(data)
	if name == "" {
		show_message("Import Brushes", msg)
		return
	}
	brush_pick(t, name)
	switch {
	case added == 1:
		set_statusf("Added the brush %s (%s)", name, TOOL_NAMES[t])
	case added > 1:
		set_statusf("Added %d brushes", added)
	case had > 0:
		set_statusf(had == 1 ? "%s is in the library already" : "These brushes are in the library already", name)
	}
}

// Brushes > Import: a brush file goes into the library; a picture or a GIMP brush opens in the Brush Maker.
brush_import :: proc() {
	p, ok := native_dialog(false, "Import brushes", FILTERS_BRUSH_IN[:], "pbrush", "")
	if !ok do return
	defer delete(p)
	if lower_ext(p) == BRUSH_EXT {
		brush_import_path(p)
	} else {
		brush_maker_from_file(p)
	}
}

// Tool `t`'s brush as it is set now, ready to be saved or exported.
brush_current :: proc(t: Tool) -> (l: Lib_Brush) {
	name := name_str(&brush_preset[t])
	if i := lib_brush_find(t, name); i >= 0 do l = lib_brushes[i]
	l.path = ""
	l.tool, l.b = t, brushes[t]
	l.name = name == "" || name == ERASER_MATCH ? fmt.tprintf("My %s", TOOL_NAMES[t]) : name
	l.name = brush_clean_name(l.name)
	return
}

// Asks where and writes a brush file with `list`.
brush_export :: proc(list: []Lib_Brush, name: string) {
	if len(list) == 0 do return
	p, ok := native_dialog(true, len(list) == 1 ? "Export brush" : "Export brushes", FILTERS_BRUSH[:], "pbrush", fmt.tprintf("%s%s", brush_clean_name(name), BRUSH_EXT))
	if !ok do return
	defer delete(p)
	if write_file(p, brush_file_make(list)) {
		set_statusf(len(list) == 1 ? "Exported the brush to %s" : "Exported the brushes to %s", path_basename(p))
	} else {
		show_message("Export Brush", "Could not write the brush file.")
	}
}

// The brushes folder, in the system's file manager.
brush_folder_open :: proc() {
	os.make_directory_all(brush_lib_dir())
	open_in_file_manager(brush_lib_dir())
}

// ---------------------------------------------------------------------------
// Pictures without a brush file
// ---------------------------------------------------------------------------
//
// Settings name pictures by id, so a preset, a tool group or a favorite can go on using a picture after the brush file
// it came from is edited or deleted. Those pictures are kept in brushes/pictures, one file each, named after their use.

@(private = "file")
PICTURE_FILES := [Img_Use]string{.Tip = "tip", .Tip_Color = "colortip", .Texture = "texture"}

// Writes the pictures that the settings use and no brush file holds. Called when the settings are saved.
brush_pictures_keep :: proc() {
	used := make(map[int]bool, context.temp_allocator)
	note :: proc(used: ^map[int]bool, b: Brush) {
		if b.tip == .Image do used[b.tip_id] = true
		if b.tex_id != 0 do used[b.tex_id] = true
	}
	for b in brushes do note(&used, b)
	for &g in tool_groups do if g.has_own do for b in g.own_brushes do note(&used, b)
	for &p in user_presets do for t in Tool do if paint_tool(t) && p.kind == brush_kind(t) do note(&used, brush_from_ints(brush_default(t), p.vals[:]))
	for &f in favorites do if len(f.vals) > 0 do note(&used, brush_from_ints(brush_default(f.tool), f.vals[:]))
	for l in lib_brushes {
		delete_key(&used, l.b.tip_id)
		delete_key(&used, l.b.tex_id)
	}
	for id in used {
		m := brush_imgs[id] or_else nil
		if m == nil || m.png == nil do continue // built in, or not there
		dir := fmt.tprintf("%spictures/", brush_lib_dir())
		path := fmt.tprintf("%s%s-%x.png", dir, PICTURE_FILES[m.use], id)
		if os.exists(path) do continue
		os.make_directory_all(dir)
		write_file(path, m.png)
	}
}

@(private = "file")
brush_pictures_load :: proc() {
	files, err := os.read_directory_by_path(fmt.tprintf("%spictures/", brush_lib_dir()), -1, context.temp_allocator)
	if err != nil do return
	for f in files {
		if f.type == .Directory || lower_ext(f.name) != ".png" || f.size > BRUSH_FILE_MAX do continue
		for prefix, use in PICTURE_FILES {
			if !strings.has_prefix(f.name, fmt.tprintf("%s-", prefix)) do continue
			if data, ok := read_file(f.fullpath); ok {
				brush_img_add(use, data)
				delete(data)
			}
		}
	}
}
