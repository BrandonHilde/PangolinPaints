# Pangolin Paints: the full guide

Everything Pangolin Paints does, in detail. For a quick introduction and the downloads, see the [README](README.md);
for building it yourself, [DEVELOPING.md](DEVELOPING.md).

## Features
- **Natural brushes**: size up to 1000 px, opacity, flow, hardness, spacing, smoothing (stabiliser), scatter,
  size jitter, angle jitter, paper grain, angle and roundness; round, bristle, chalk, flat and picture tips; airbrush build-up;
  simulated pressure (tapered ends or stroke speed) driving size and/or opacity; Shift+click for straight strokes.
  Presets: hard/soft round, airbrush, pencil, ink pen, marker, chalk, charcoal, watercolor wash, bristle,
  calligraphy, splatter.
- **Oil paint**: a wet brush that carries a reservoir of paint, deposits it, picks up color from the canvas
  (wetness), runs dry over distance (paint load) and leaves bristle streaks. Presets: oil round, oil flat,
  wet blender, dry brush, palette knife, thick impasto, detail sable.
- **Watercolor** (Shift+N): transparent paint carried by water. It glazes over what is there (it darkens, like real
  pigment, rather than covering), stops at a crisp edge with pigment gathered along it (edge darkening), and settles
  into the paper's hollows (granulation). **Dry Paint** (0 to 100) decides how a stroke meets the paint already on the
  layer: at 100 it glazes over it crisply, at 0 it bleeds and feathers into it (wet-in-wet), and in between it bleeds
  part of the way. More water spreads further. Nothing dries on a timer: slide Dry Paint whenever you like and it
  applies to the next stroke. Bare paper (clear or near-white pixels) never counts as paint. The selection keeps the
  water out like masking fluid. Settings: water, edge darkening, granulation, dry paint, plus the brush's size,
  opacity, flow, hardness, tip and paper grain. A blend mode other than Normal replaces the glaze. Presets: round
  wash, flat wash, wet-in-wet, dry brush, granulating, detail round, glaze.
- **Texture brushes**: a brush can have a picture as its tip, and a picture as its texture, in every painting tool: paint
  with a sponge, erase with chalk, blend through canvas. Built in: sponge, dry bristles, charcoal side, spatter, clouds,
  leaves, grass, canvas rub, plaster scumble, wood grain, halftone and crosshatch for the Brush, oil on canvas and hog
  bristle, a rough paper wash, a sponge eraser and a sponge blend.
- **Make your own brushes** (Brushes > Make a Brush): take the tip or the texture from the selection, a picture file, the
  clipboard or the built-in ones, invert it, keep its own colors (for leaves, stones or stickers), make it seamless, and
  set the rest while a sample stroke shows the result. **Paint a New Tip** starts a white square to draw one in, and
  **Make Brush from Canvas** (or from Selection) turns it into a brush. Your brushes join their tool's presets.
- **Brush Library** (F6): every brush as a painted stroke, by tool, kind or name, with import, export, editing and
  deleting. Brushes are shared as `.pbrush` files, one or several in a file, by exporting them or dropping them on the
  window. It is an open format, a zip with the settings as text and the pictures as PNGs:
  [how it works](https://github.com/BrandonHilde/PangolinPaints/blob/main/docs/BRUSH_FORMAT.md). GIMP brushes (`.gbr`)
  and pictures can be imported as tips.
- **Favorites** (F4, or the star beside the preset list): a small window at the pointer with the brushes, tools, macros and
  effects you use most. Click one, or press its number. **Add Current Brush** keeps the brush in your hand, with its
  settings if you changed them; **Add...** has the tools, macros and effects; every brush in the library has a star. Drag
  favorites to order them, and right-click one to rename or remove it. The Brushes menu lists them too.
- **Blend tool** (Shift+B): merges the colors on the canvas, in the way you choose. **Merge** melts everything under the
  brush into its surroundings, **Smear** drags colors along and melts them as it goes, **Soft Edges** works only where
  different colors meet and leaves texture and detail alone, **Dry** breaks colors into each other grain by grain like
  pastel, and **Color Only** merges hues and keeps the light and dark. Colors mix **Smooth** (evenly, with no dark band
  between them), **Like paint** (blue and yellow make green) or **Plain**. Reach sets how far colors spread into each
  other, and Strength how much one stroke does. With All layers on, it blends what you see onto the active layer, so an
  empty layer on top leaves the painting itself alone.
- **Blending tools**: smudge (soft, hard, bristle), blur / sharpen, dodge / burn (shadows, midtones, highlights),
  clone stamp (Alt+click source, aligned, optionally sampling all layers), eraser presets. The eraser's
  **Match Last Brush** preset makes it the same as the brush you painted with last (Brush, Oil Paint or Watercolor): tip, size,
  hardness, grain and pressure. It keeps following that brush as you change it, until you pick another eraser preset.
- **Your own presets**: every brush tool, the text tool, Smart Select (curves included) and every effect dialog has a
  preset list. Its `...` menu saves the current settings as a preset of your own, and updates, reverts, renames or
  deletes one. Picking a preset again puts its settings back. The Brush Settings window (F5) has the preset list too,
  with Save as Preset and Delete Preset buttons, and the Smart Select settings window has it with a Save as Preset
  button. Your presets are kept in `paints.cfg`, and tool groups and workspaces remember each tool's preset by name.
- **Line / polygon tool** (L): drag for a line, or click points and double click / Enter to finish; click the first
  point to close the shape and optionally fill it. Shift keeps segments at 15 degree steps. Painted with its own
  brush settings (size, hardness, taper, ...).
- **Grid**: a resizable grid (View > Grid, Ctrl+;) that every tool snaps to while Snap to Grid (Ctrl+Shift+;) is on:
  brush strokes, lines, selections, gradients, crops, moves, transforms and text placement. Snapping applies once a
  tool is pressed; hovering stays free, so transform handles are always reachable. The grid can be rotated.
- **Mirror painting**: any number of mirror lines through a movable centre (Move Center, then click or drag on the
  canvas), at any angle: one mirror reflects left / right, more make kaleidoscope / snowflake symmetry. Applies to
  every brush tool and the line tool, including filled shapes.
- **Perspective guides** (View > Perspective Guides): a horizon and 1, 2 or 3 vanishing points with guide lines
  fanning out across the canvas. While their settings are shown, drag a point (or the horizon, which carries its
  points) to move it; points out of sight wait at the edge of the view. With Snap on, brush strokes and the line tool
  pick the guide closest to the way they set off and keep to it (verticals, and in 1-point horizontals, count too).
- **Animation**: a painting can have any number of frames, each layer holding its own pixels and mask per frame; text
  and vector layers span all frames. A Frame menu, a timeline (View > Timeline) with a layers-by-frames grid, playback,
  tags (named ranges that play forward, backward or back and forth) and onion skin. **New Frame from Visible** adds a
  frame holding one flat image of everything visible, looking exactly the same, on a plain layer. Duplicate frames share
  their pixels and take no extra memory until painted on. Playback draws from a cache of composited frames at the view's
  size, so even 12 MP paintings play smoothly after the first time round. Export a PNG sequence or an animated GIF of all
  frames, or of the tag picked for playback.
- **File browser** (View > File Browser): thumbnails of a folder's images and projects (PNG, JPG, WebP, BMP, TGA, GIF,
  QOI, TIFF, PSD, Krita, `.ppnt`). Drag an image onto the canvas to add it as a layer at that point, at its own size. A
  project dropped on the canvas, anything dropped on the tab bar, or a double-click opens it. Right-click a file or folder
  to open it, show it in the system's file manager or copy its path; right-click the empty space to open the folder
  being browsed in the file manager.
- **Tiled Mode** (View > Tiled Mode): the canvas repeats around itself, and strokes, selections and moves wrap across its
  edges, for textures that tile without a visible seam.
- **Grid, Mirror, Perspective and Tiled Mode switches** can be added to tool groups (the group's + button) to turn them on
  and off with a click or the group's hotkey. The options bar shows whatever was picked last: clicking a switch shows its
  settings there (clicking it again turns it off), and picking or using a tool brings that tool's settings back.
- **Tool groups** hold tools, switches, colors or brush blend modes. The default groups are Paint, Draw, Select, Transform
  and View, on the keys 1 to 5. Right-click a group's header to rename or remove it, and click its key to change it.
  Drag a group by its header to move it up or down the toolbar. The + menu lists tools kind by kind (painting, drawing,
  selection, transform, view, switches), and a tool added to a group goes in beside the group's tools of the same kind.
- **Tooltips**: rest the pointer on any control for its name and shortcut, and a moment longer for what it does and which
  modifier keys it takes. When there is no message, the left of the status bar shows the current tool, its key and a hint.
- **Image editing**
  - Adjust: auto contrast, brightness/contrast, levels, curves (per channel, with histogram), exposure,
    shadows/highlights, hue/saturation (all colors or one range, such as the blues; colorize), vibrance, color balance,
    temperature/tint, desaturate, sepia, invert, posterize, threshold.
  - Filter: Gaussian/box/motion/radial blur, unsharp mask, oil paint, painterly (Kuwahara), canvas texture, emboss,
    find edges, add noise, median, pixelate, vignette.
  - All with live preview, applied through the (soft) selection to the active layer or mask.
  - **Non-destructive develop** (Macros > Node Editor, Develop category): Exposure / Contrast (with highlights and
    shadows), Tone Curve (RGB, luminosity or one channel) and HSL Color (all colors, or one range such as the blues).
    Give a macro of them a layer Trigger on its Start node and add it to a layer: the layer keeps its pixels and shows
    the result, and changes in the node editor show on the canvas as you make them. Each node's **Apply** says where it
    works: *Everywhere*; by *Curve* (a strength for each tone, drawn on the node, to touch only the shadows, say); or
    *Layer pixels*, for local adjustments: the layer becomes a mask you paint on, and the node changes the picture
    under it wherever you paint, the paint itself not showing. Amount fades a node, Invert flips its mask, and
    **Show mask** paints where it works red, to see exactly what it picks. A Curve value node feeds one curve to several nodes.
  - In the node editor a color setting takes a typed color (`#rrggbb`, `#rgb`, `rgb()`, `hsl()` or a name such as
    `cornflowerblue`), or click its swatch for a color picker with hue and opacity.
  - Image size (bicubic / bilinear / nearest), canvas size with anchor, crop tool and crop to selection, trim,
    rotate 90/180 or any angle, flip, free transform (scale, stretch, rotate, move).
- **Selections**: rectangle, ellipse, lasso (anti-aliased), magic wand (tolerance, contiguous, all layers),
  smart select (a wand with curves for tolerance by hue and by brightness and a soft-edge falloff, plus edge bias
  that stops the area at sharp edges and/or snaps its outline onto them; its settings window updates the last
  selection live); add / subtract / intersect; feather, grow, shrink, invert, select layer opacity; selections soften every tool.
- **Text**: a text tool (T) that makes editable text layers: click the canvas and type. Pick any bundled or installed
  font (the font list writes each name in its own font), size, color, alignment, line and letter spacing. Text stays live (click it to edit, Move tool repositions it),
  is saved in `.ppnt` projects, and turns into ordinary pixels the moment you paint or filter the layer.
  Select text (drag, Shift+arrows, double click, Ctrl+A) and pick any color to color just that part.
  Layer > Convert Text to Path (or right-click the layer) makes a vector layer from the glyph outlines: moving, transforming and resizing it
  redraws the outlines, so it stays sharp at any size.
- **Pen tablets**: pressure, tilt and the eraser end work with Wacom/Huion-style tablets on Windows (Windows Ink) and
  Linux (SDL pen events). Set `PANGOLIN_PEN_DEBUG=1` on Linux to print pen events.
- **Layers**: unlimited layers with opacity and 17 blend modes (multiply, screen, overlay, soft/hard light,
  dodge/burn, hue, saturation, color, luminosity, ...) plus Erase, which cuts the layer's shape out of everything
  below it (e.g. knock text out of a painting), lock, lock transparency, layer masks (paint black to hide,
  white to reveal; from selection; apply or delete), merge down, flatten, layer via copy/cut, thumbnails.
  **Flip and rotate layers**: Layer > Flip Layer Horizontal / Vertical, Rotate Layer 90 CW / 90 CCW / 180 and Rotate
  Layer by Angle (also on a layer's right-click menu) change the active layer, or every selected layer, and leave the
  rest of the painting and the canvas alone; a selected group stands for the layers in it. They turn together around
  the middle of what they hold, so the picture stays in place, and masks go along. Vector layers stay vector; a text
  layer becomes pixels. Only the current frame changes, and what ends up past the canvas edge is cut off. Image >
  Rotate and Flip still do the whole painting.
  **Several layers at once**: Ctrl-click layers in the list to select them, Shift-click for a run of rows, or Layer >
  Select All Layers (Ctrl+Alt+A). Group (Ctrl+G), Merge (Ctrl+E), Duplicate and Delete then work on all of them, and
  right-clicking one of them offers Merge and Group. A plain click, or Layer > Deselect Layers, selects one layer again.
  In macros, **Pick Layer** has *Add to Selection* (and *all named*, for every layer whose name contains the text);
  effects and layer settings then go on every selected layer, **Export** can write the selected layers together or each
  one to its own file (`{layer}` in the file name), and Select All / Deselect All / Group Selected / Merge Selected
  Layers are nodes too.
- **Color channels**: right-click a layer > **Expose Color Channels** (also in the Layer menu) lists its red, green, blue
  and alpha channels in a Channels section under the layers. Click one to paint on it alone: every tool works on it as it
  does on a mask, putting the brightness of the color into that channel, and the eraser sets it to 0 (on alpha, that
  makes pixels clear while keeping their colors). **Raw** shows the channel being painted in grey on the canvas;
  **Image** shows the picture as usual. Click the layer itself to paint on all of it again, and the x on the layer's
  block (or the same menu item) hides its channels.
- **Color**: HSV picker, RGB sliders, hex entry, swatch sets (oil paints, skin tones, earth & sky, pastels, ...),
  recent colors, GIMP `.gpl` swatch import/export, eyedropper with averaging. The swatches' **Presets** menu pastes
  colors copied as text (web colors: `#264653`, `#f80`, `rgb(42, 157, 143)`, `hsl(...)`, names such as `teal`, in any
  list, stylesheet or JSON), copies the swatches as hex codes, and saves them as a preset of your own (kept as `.gpl`
  files in the `palettes` folder next to the settings), listed in the same menu to bring back or delete. Click a color in a toolbar color
  group, then use the color picker to change that color.
- **Files**: native `.ppnt` project (all layers, masks, frames and settings, compressed sparse tiles); open PNG / JPG (built-in
  decoder: progressive, CMYK, EXIF rotation) / WebP / BMP / TGA / GIF / QOI / TIFF; export PNG, JPG (built-in encoder, quality
  setting), BMP, TGA, QOI, TIFF, optionally scaled. Multiple documents in tabs, unsaved-change prompts.
  New paintings start with a clear layer selected above the background.
- **Photoshop and Krita files**: open `.psd` / `.psb` and `.kra` with their layers (names, opacity, blend modes,
  visibility, layer masks; 8 or 16 bit) and their groups. Krita vector, fill and filter
  layers have no pixels in the file and are left out.
- **Big canvases**: pixels live in 64x64 copy-on-write tiles, so undo (100 steps) only stores what changed and
  painting stays fast on 4000x3000 images. Navigator, rule-of-thirds guide, smooth zooming with mipmaps.

Graphics tablets (Windows Ink: Wacom, Huion, Surface, ...): real pen pressure drives size and/or opacity for every brush
out of the box (unless its Pressure setting is turned Off), and the eraser end of the pen erases with the brush / oil /
watercolor tools. The mouse paints at full pressure, or with simulated pressure (taper / speed) if a brush is set to it. If pressure doesn't register, make sure Windows Ink is
enabled in the Wacom driver's tablet properties.

## Making a brush from your own picture
1. **Draw the tip.** Brushes > Paint a New Tip opens a white 512 x 512 canvas. Draw what one dab should look like: black
   paints, white doesn't, and gray paints lightly. Empty space around the drawing is cut off.
2. **Turn it into a brush.** Brushes > Make Brush from Canvas opens the Brush Maker with your drawing as the tip.
3. **Set it up**, with the sample stroke showing the result. For separate stamps, turn Spacing up to about 100%. For a
   natural, uneven mark, turn up Angle jitter, Size jitter and Scatter. For a solid stroke, keep Spacing around 5 to 15%.
4. **Name it and Save.** The brush is picked straight away, and stays in the tool's preset list and the Brush Library (F6).

To use a picture made in another program, skip the first two steps: pick Brushes > Make a Brush, then Picture > From a File
under Tip. Black on white works, and so does a PNG with a transparent background, where whatever isn't transparent paints.
If it comes out inside out (white on black), tick Invert. Tick **Its own colors** to stamp a picture in its own colors; that
needs a transparent background and the Brush tool.

For a quick try without the Brush Maker, set Tip to **Image** in Brush Settings (F5) and pick a picture there. Use Save as
Preset to keep the result: like any other change to a brush, it is otherwise gone when the app closes.

## Shortcuts (F1 in the app shows the full list)
| | |
|-|-|
| B / N / Shift+N / Shift+B / R / Shift+R / E | brush / oil paint / watercolor / blend / smudge / blur / eraser |
| F4 / F5 / F6 | favorites / brush settings / brush library |
| O / S / G / Shift+G / I | dodge & burn / clone / bucket / gradient / eyedropper |
| M, Shift+M / Q / W, Shift+W | marquee / ellipse marquee / lasso / magic wand, smart select |
| V / Shift+T or Ctrl+T / C / H / Z | move / free transform / crop / hand / zoom |
| L | line / polygon (Enter finishes, Backspace removes a point, Esc cancels) |
| Ctrl+; / Ctrl+Shift+; | grid / snap to grid |
| Shift on a slider | move in chunks: angles by 5 degrees, sizes along 1, 2, 3, 5, 10, 15, 20, 25, 50 ..., others by about 5% |
| [ ] / Shift+1-9, Shift+0 | brush size / opacity 10%-90%, 100% |
| 1-5 | the default tool groups: press again to step through a group |
| X / D | swap colors / default colors |
| Space (hold) / Alt (hold) | pan / eyedropper |
| Ctrl+L / Ctrl+M / Ctrl+U / Ctrl+B | levels / curves / hue-saturation / color balance |
| Ctrl+Shift+N / Ctrl+J / Ctrl+E | new layer / layer via copy / merge down |
| Ctrl+Shift+E / Ctrl+D / Del | export / deselect / delete the selected pixels |
| T | text tool (Esc or Ctrl+Enter finishes typing) |
| / and \ | lock transparency / paint on the layer mask |
| Ctrl+0 / Ctrl+1 / wheel | fit / 100% / zoom |
| Enter / Esc | apply / cancel transform or crop |
| Alt+N / , / . | new frame / previous frame / next frame |
| Shift+, or Home / Shift+. or End | first frame / last frame |
| Enter | play or pause, when nothing else is using it |
| Alt+O | onion skin |

## Customising the interface
View > UI Scale sets the size of the whole interface: Auto, the default, sizes it to the screen the window is on (150% at
1080p, 200% at 1440p, 300% at 4K), or a slider from 50% to 500% stays at the size you choose. The window never limits it:
the panels have a `max-width` in the theme, so the canvas stays in view at any size. Edit > Preferences has the transparency
display, the pixel grid and the navigator.

The interface is laid out and styled with CSS through [OdinUI](https://gitlab.com/patrick.pixelshuffle/odinui). The
default theme is [assets/ui/theme.css](assets/ui/theme.css). To change it, create `theme.css` in the settings folder (next to the program when that folder can be written, otherwise your user data folder; `--version` prints which):
it is applied on top of the default theme and reloaded while the program runs, so it only needs what you change.

```css
:root   { --accent: #6aa8ff; --accent-tint: rgba(106, 168, 255, 0.22); --panel: #1f2430; }
#body   { flex-direction: row-reverse; }   /* tools on the right, color and layers on the left */
#right  { width: 300px; }
optionsbar slider-bar { width: 110px; }    /* wider sliders in the options bar */
```

The color variables in `:root` also drive the parts the program draws itself (canvas surroundings, layer list,
dialogs, menus). Icons are a font (`font-family: icons`), so `color` and `font-size` style them like text.

## AI agents
AI agents such as Claude can use Pangolin Paints as an API, through the [Model Context Protocol](https://modelcontextprotocol.io)
or plain HTTP. There are two ways to connect one.

### Local API: the app you have open
Turn on **Edit > Preferences > Local API access for AI agents**. While it's on, the app answers on
`http://127.0.0.1:7841`, an address only this computer can reach. Web pages can't use it, and it's off until you turn it on.
The agent works on the painting in front of you, so you watch each change as it happens, and Edit > Undo takes back
anything it did. The status bar says what the agent just did.

Nothing needs installing: click **Copy for agent** in Preferences and paste the sentence to your agent. It tells the
agent the address, and the agent reads the instructions from the app itself (`GET http://127.0.0.1:7841/` explains every
tool and how to call it, with `curl` examples). Agents that speak MCP can use `http://127.0.0.1:7841/mcp` instead, for
example `claude mcp add --transport http pangolin-paints http://127.0.0.1:7841/mcp`. Each Pangolin app has its own port
(Pixels 7840, Paints 7841, Scales 7842); change it in Preferences if another program already uses it.

### MCP: the agent starts its own copy
An MCP client can start the program itself with `--mcp` and talk to it over standard input and output:

- `PangolinPaints --mcp` runs with no window. The agent gets its own paintings to work on. Your settings are read,
  and nothing of yours is changed. Good for automation, such as working through a folder of files.
- `PangolinPaints --mcp --show` opens the usual window as well. The window closes when the agent's session ends, asking first
  if anything is unsaved.

To add it to Claude Code (use the full path to the program; on Windows `PangolinPaints-console.exe`, on macOS
`PangolinPaints.app/Contents/MacOS/PangolinPaints`):

```sh
claude mcp add pangolin-paints -- /path/to/PangolinPaints --mcp
```

Other MCP clients (Claude Desktop and so on) take the same command in their settings:

```json
{ "mcpServers": { "pangolin-paints": { "command": "/path/to/PangolinPaints", "args": ["--mcp"] } } }
```

### What the agent can do
Both ways offer the same tools:

| Tool | What it does |
|---|---|
| `document_info` | The painting as JSON: size, file, layers (bottom first), frames, selection, colors |
| `get_image`, `read_pixels` | See the painting (a PNG), or exact pixel colors |
| `list_operations`, `run_operations` | Every macro node: selections (rectangles, ellipses, polygons), fills, adjustments and filters with their settings, layers (including moving one, or mirroring it around any line for reflections), masks, frames, image size, export, and the brushes (picking a tool, a tool's preset with Brush Preset, its size and opacity). A list of them runs as one undo step, and if one fails the painting is put back |
| `list_macros`, `run_macro` | Your saved macros, by name, or a macro written out as `.pmacro` text |
| `paint_strokes` | Brush strokes through points, with the real brushes (brush, oil, watercolor, smudge, blend, eraser, blur, dodge), their presets, your own brushes included, and every setting. Watercolor's `dry_paint` sets whether a stroke bleeds into the paint under it; blend's `blend_type` and `mixing` set how colors merge |
| `fill_polygon`, `bucket_fill`, `gradient` | Flat shapes from their corners, the paint bucket, and gradients. Each says how many pixels it changed and where, and warns when a fill covered most of the canvas |
| `add_text`, `list_fonts` | Text layers that stay editable |
| `new_document`, `open_document`, `save_document`, `export_image` | Files: `.ppnt` and the image formats |
| `list_documents`, `switch_document`, `close_document`, `undo`, `redo`, `history` | Open paintings and history: `history` lists the agent's changes, and `undo` can go back to just after one |

Each tool call that changes the painting is one step in Edit > Undo.

## License
BSD 3-Clause. See [LICENSE](LICENSE).
