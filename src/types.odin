package pangolin


IVec :: [2]int
Vec2 :: [2]f32

// Integer rectangle in logical UI pixels.
Rect :: struct {
	x, y, w, h: i32,
}

// Integer rectangle in canvas pixels, half-open: [x0, x1) x [y0, y1).
Box :: struct {
	x0, y0, x1, y1: int,
}

box_empty :: proc(b: Box) -> bool {
	return b.x1 <= b.x0 || b.y1 <= b.y0
}

box_union :: proc(a, b: Box) -> Box {
	if box_empty(a) do return b
	if box_empty(b) do return a
	return Box{min(a.x0, b.x0), min(a.y0, b.y0), max(a.x1, b.x1), max(a.y1, b.y1)}
}

box_clip :: proc(b: Box, w, h: int) -> Box {
	return Box{max(b.x0, 0), max(b.y0, 0), min(b.x1, w), min(b.y1, h)}
}

// Small fixed-capacity string (names, text inputs). Safe to copy by value.
Name :: struct {
	b: [128]u8,
	n: int,
}

name_set :: proc(nm: ^Name, s: string) {
	n := min(len(s), len(nm.b))
	copy(nm.b[:n], s)
	nm.n = n
}

name_str :: proc(nm: ^Name) -> string {
	return string(nm.b[:nm.n])
}

make_name :: proc(s: string) -> Name {
	r: Name
	name_set(&r, s)
	return r
}

Blend :: enum u8 {
	Normal,
	Multiply,
	Screen,
	Overlay,
	Soft_Light,
	Hard_Light,
	Darken,
	Lighten,
	Color_Dodge,
	Color_Burn,
	Add,
	Subtract,
	Difference,
	Hue,
	Saturation,
	Color,
	Luminosity,
	Erase, // the layer's alpha cuts through everything below it (stays last: saved by index)
}

BLEND_NAMES := [Blend]string {
	.Normal      = "Normal",
	.Multiply    = "Multiply",
	.Screen      = "Screen",
	.Overlay     = "Overlay",
	.Soft_Light  = "Soft Light",
	.Hard_Light  = "Hard Light",
	.Darken      = "Darken",
	.Lighten     = "Lighten",
	.Color_Dodge = "Color Dodge",
	.Color_Burn  = "Color Burn",
	.Add         = "Add",
	.Subtract    = "Subtract",
	.Difference  = "Difference",
	.Hue         = "Hue",
	.Saturation  = "Saturation",
	.Color       = "Color",
	.Luminosity  = "Luminosity",
	.Erase       = "Erase",
}

// ---------------------------------------------------------------------------
// Tiled, copy-on-write pixel storage
//
// Painting documents are large, so pixels live in TILE x TILE blocks. Undo snapshots
// share tiles by reference count; writing to a shared tile clones just that tile.
// A nil tile is fully transparent (or, for masks, fully white / "reveal all").
// ---------------------------------------------------------------------------

TILE :: 64

Tile :: struct {
	refs: int,
	pix:  [TILE * TILE]Color,
}

Tiles :: struct {
	tw, th: int, // tile columns / rows
	t:      []^Tile, // tw*th, nil = empty
}

// Editable text layer. The pixels in `Layer.pix` are a rendering of this; any operation that edits
// the pixels directly turns `on` off ("rasterised") so the two can never disagree.
TEXT_MAX :: 2048
TEXT_PAL :: 32

Text_Info :: struct {
	on:        bool,
	buf:       [TEXT_MAX]u8, // UTF-8
	n:         int,
	font:      Name, // key of a font in the font list
	size:      int, // em size in canvas pixels
	color:     Color,
	align:     u8, // 0 left, 1 centre, 2 right
	line_pct:  int, // line height as a percentage of the font's natural line height
	track:     int, // extra letter spacing, 1/100 em
	x, y:      f32, // top-left corner of the text block on the canvas
	bx:        Box, // where it was last rendered
	// per-character colours: cidx[i] is 0 for `color`, k for pal[k - 1] (indexed by byte, like `buf`)
	cidx:      [TEXT_MAX]u8,
	pal:       [TEXT_PAL]Color,
	npal:      int,
}

Layer :: struct {
	name:       Name,
	visible:    bool,
	locked:     bool,
	lock_alpha: bool, // painting keeps existing transparency
	opacity:    u8,
	blend:      Blend,
	pix:        Tiles,
	has_mask:   bool,
	mask:       Tiles, // grey in .r; nil tile = 255 (fully revealed)
	mask_on:    bool, // mask applied when compositing
	text:       Text_Info, // text.on: this is a text layer
	shape:      ^Shape, // non-nil: a vector layer (shared, see vector.odin)
	cels:       [dynamic]^Cel, // the other frames' tiles (see frames.odin); pix and mask are the current frame's
	span_id:    int, // text and vector layers: compared with Frame.flat
	// layer groups (groups.odin)
	uid:          int, // unique in its document (0: not given one yet)
	parent:       int, // uid of the group it is in, or 0 at the top level
	is_group:     bool, // a group: no pixels of its own; its layers are those whose parent it is, just below it
	pass_through: bool, // a group whose layers blend straight into what is below (else they are combined first)
	collapsed:    bool, // a group shown closed in the layer list
	// live layer effects (layerfx.odin)
	fx:           [MAX_LAYER_FX]Layer_Fx,
	fx_n:         int,
	fx_shown:     bool, // (a copy for compositing) pix is its effects' result; for a group, in place of its layers
}

// A layer's tiles in a frame other than the current one. Never changed in place, and shared by undo snapshots.
Cel :: struct {
	refs:       int,
	pix, mask:  Tiles,
}

Frame :: struct {
	duration: int, // milliseconds
	flat:     int, // above 0: holds one flattened image, so the text and vector layers made before it (span_id below this) do not show on it
}

// Soft selection mask, shared between undo snapshots. Never modified in place.
Mask :: struct {
	refs: int,
	v:    []u8, // w*h, 0 = unselected, 255 = fully selected
	bbox: Box,
}

// Everything that undo/redo restores.
State :: struct {
	w, h:   int,
	layers: [dynamic]Layer,
	sel:    ^Mask, // nil = no selection
	frames: [dynamic]Frame,
	tags:   [dynamic]Tag,
	active_frame: int, // the frame whose tiles are in Layer.pix and Layer.mask
}

Doc :: struct {
	using s:      State,
	undo, redo:   [dynamic]State,
	history_hold: int, // above 0 while a macro runs: its edits share the one snapshot taken before it
	active_layer: int,
	layer_sel:    [dynamic]int, // uids of the selected layers when there are several (layersel.odin)
	edit_mask:    bool, // brushes paint on the active layer's mask
	// color channels (channels.odin)
	chan_exposed:    [dynamic]int, // uids of the layers whose channels are listed under the layers
	edit_chan:       int, // 1..4: brushes paint on this channel (red, green, blue, alpha) of layer chan_uid; 0: not
	chan_uid:        int,
	chan_raw:        bool, // the canvas shows that channel in grey, not the picture
	chan_c:          int, // the edit_chan chan_grid holds (0: not built)
	chan_grid:       Tiles, // the channel, grey in .r
	chan_shadow:     Tiles, // chan_grid's tiles as last synced
	chan_pix_shadow: Tiles, // the layer's tiles as last synced
	path:         string, // empty if never saved
	title:        Name,
	modified:     bool,

	// view
	zoom:         f32,
	ox, oy:       f32, // screen position of canvas pixel (0,0)
	rot:          f32, // reserved; view rotation is not implemented
	view_init:    bool,

	// caches
	comp:         []Color, // composite of all layers
	comp_dirty:   Box, // region of `comp` that must be recomputed
	tex_dirty:    Box, // region of the texture that must be re-uploaded
	sel_edges:    [dynamic]Sel_Edge,
	sel_dirty:    bool,
	thumb_dirty:  bool,
	comp_lazy:    bool, // a frame was just picked: `comp` is out of date and the canvas draws from the frame cache
	frame_t:      f64, // when it was picked
	fc_used:      bool, // the frame cache holds something of this document
	fx_cache:     map[Fx_Key]Fx_Cache, // what each layer's effects gave, by layer and frame (layerfx.odin)
	// watercolor (watercolor.odin): when each pixel of wc_target was last wetted, in ui.time seconds
	wc_wet:       []f32,
	wc_target:    ^Tiles, // the grid the wet map is for (nil: nothing is wet)
	wc_last:      f32, // when anything was last wetted
	wc_box:       Box, // the area anything was wetted in
}

// Run of selection outline: `n` unit edges starting at (x, y).
Sel_Edge :: struct {
	x, y: i32,
	n:    i32,
	vert: bool, // false: horizontal run along the top of row y; true: vertical run along the left of column x
}

Tool :: enum {
	Brush,
	Oil,
	Smudge,
	Eraser,
	Blur,
	Dodge,
	Clone,
	Bucket,
	Gradient,
	Picker,
	Text,
	Select_Rect,
	Select_Ellipse,
	Lasso,
	Wand,
	Move,
	Transform,
	Crop,
	Hand,
	Zoom,
	Line, // after the rest: tool groups are saved by index
	// switches rather than tools: clicking them in a group turns them on or off
	Grid,
	Mirror,
	Perspective,
	Seamless, // the view repeats the canvas and brush dabs wrap across its edges (user-visible name: Tiled Mode)
	// tools added later go here, after the switches: tool groups and workspaces save tools by index
	Smart_Select,
	Watercolor,
}

// Which tools belong together: the + menu of a tool group lists them kind by kind, and a tool added to a group goes
// in beside its relatives (group_order.odin).
TOOL_KIND := [Tool]int {
	.Brush          = 0,
	.Oil            = 0,
	.Watercolor     = 0,
	.Smudge         = 0,
	.Eraser         = 0,
	.Blur           = 0,
	.Dodge          = 0,
	.Clone          = 0,
	.Bucket         = 1,
	.Gradient       = 1,
	.Picker         = 1,
	.Text           = 1,
	.Line           = 1,
	.Select_Rect    = 2,
	.Select_Ellipse = 2,
	.Lasso          = 2,
	.Wand           = 2,
	.Smart_Select   = 2,
	.Move           = 3,
	.Transform      = 3,
	.Crop           = 3,
	.Hand           = 4,
	.Zoom           = 4,
	.Grid           = 5,
	.Mirror         = 5,
	.Perspective    = 5,
	.Seamless       = 5,
}

TOOL_NAMES := [Tool]string {
	.Brush          = "Brush",
	.Oil            = "Oil Paint",
	.Smudge         = "Smudge",
	.Eraser         = "Eraser",
	.Blur           = "Blur / Sharpen",
	.Dodge          = "Dodge / Burn",
	.Clone          = "Clone Stamp",
	.Bucket         = "Paint Bucket",
	.Gradient       = "Gradient",
	.Picker         = "Eyedropper",
	.Text           = "Text",
	.Select_Rect    = "Rectangular Marquee",
	.Select_Ellipse = "Elliptical Marquee",
	.Lasso          = "Lasso",
	.Wand           = "Magic Wand",
	.Move           = "Move",
	.Transform      = "Free Transform",
	.Crop           = "Crop",
	.Hand           = "Hand",
	.Zoom           = "Zoom",
	.Line           = "Line / Polygon",
	.Grid           = "Grid",
	.Mirror         = "Mirror",
	.Perspective    = "Perspective",
	.Seamless       = "Tiled Mode",
	.Smart_Select   = "Smart Select",
	.Watercolor     = "Watercolor",
}

Sel_Mode :: enum {
	Replace,
	Add,
	Subtract,
	Intersect,
}
