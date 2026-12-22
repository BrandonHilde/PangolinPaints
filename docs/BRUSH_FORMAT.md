# The Pangolin brush format (`.pbrush`)

A `.pbrush` file holds one or more brushes for Pangolin Paints: their settings and their pictures. It is a plain zip
archive, so you can make or take apart a brush with any zip program, a text editor and an image editor. The Brush
Maker in the app (**Brushes > Make a Brush**) writes the same files.

```
My Brush.pbrush
├── brush.json      the settings
├── tip.png         the tip picture (optional)
└── texture.png     the texture picture (optional)
```

A file with several brushes has each one in a folder of its own, with its own `brush.json`:

```
Forest Set.pbrush
├── 01 Leaves/brush.json
├── 01 Leaves/tip.png
├── 02 Bark/brush.json
└── 02 Bark/texture.png
```

The smallest brush is a picture and a name:

```json
{
  "format": "pangolin-brush",
  "name": "Pebbles",
  "tip": {"image": "tip.png"}
}
```

## Pictures

Pictures are PNG files, up to 8192 pixels on a side. Anything larger than 1024 pixels is shrunk to that when it is
used, so there is nothing to gain from larger ones; 256 to 512 pixels is plenty for most tips.

- **Tip**: what one dab looks like. In a picture with no transparency, black paints and white doesn't, with grays in
  between. In a picture with any transparency, the opaque parts paint, whatever their color. The picture's longer side
  spans the brush size.
- **Color tip** (`"colors": true`): the opaque parts are stamped in their own colors rather than the paint color. This
  is for the Brush tool; the other tools use the tip's shape only.
- **Texture**: what the paint is broken up by, repeated across the canvas. Light parts are the high points that catch
  the paint first, dark parts are the hollows. Its opposite edges should meet. The Brush Maker's **Seamless** option
  does that for you.

## `brush.json`

A setting that is missing keeps the tool's default, one outside its range is moved to the nearest value allowed, and
unknown ones are ignored.

| Key | Value |
|---|---|
| `format` | always `"pangolin-brush"` (required) |
| `version` | the version of the format: `1`. A program refuses a file with a higher version than it knows |
| `name` | the brush's name. The characters `/ \ : * ? " < > \|` are left out |
| `tool` | `brush` (the default), `oil`, `watercolor`, `smudge`, `blend`, `eraser`, `blur`, `dodge`, `clone` or `line` |
| `author`, `license`, `notes` | free text (optional) |
| `tip` | `{"shape": ..., "image": ..., "colors": ...}` |
| `texture` | `{"image": ..., "strength": ..., "scale": ..., "cut": ...}` |
| `settings` | the rest, below |

**`tip`**

| Key | Value |
|---|---|
| `shape` | `round`, `bristle`, `chalk`, `flat` or `image`. With an `image` it is `image` unless you say otherwise |
| `image` | the picture's name, next to this `brush.json` |
| `colors` | `true` for a color tip |

**`texture`**

| Key | Value |
|---|---|
| `image` | the picture's name. Without one, the app's own paper grain is used |
| `strength` | 0 to 100: how much the texture breaks up the paint. 0 is off; 60 if there is an image and no strength |
| `scale` | 10 to 800, in percent: 100 is one picture pixel per canvas pixel |
| `cut` | `true`: only the high points catch paint, however often you go over them. `false`: the texture thins the paint, and fills in. `true` if there is an image and nothing is said |

**`settings`**

| Key | Range | What it does |
|---|---|---|
| `size` | 1 to 1000 | diameter in canvas pixels |
| `opacity`, `flow` | 1 to 100 | the most one stroke lays down; how much each dab adds |
| `hardness` | 0 to 100 | how crisp the edge is. Use 100 with a tip picture to stamp it as it is |
| `spacing` | 1 to 200 | distance between dabs, in percent of the size |
| `smoothing` | 0 to 100 | evens out shaky lines |
| `scatter`, `size_jitter`, `angle_jitter` | 0 to 100 | throw dabs off the line, vary their size, turn them, at random |
| `angle` | 0 to 359 | the tip's direction, in degrees |
| `roundness` | 5 to 100 | squashes the tip |
| `rotate` | true / false | turn the tip with the stroke's direction |
| `pressure` | `off`, `taper`, `speed`, `pen` | what varies the stroke. A pen's own pressure is used with a pen, unless it is `off` |
| `pressure_size`, `pressure_opacity` | true / false | what pressure changes |
| `taper_length` | 1 to 100 | how long the thin ends of a tapered stroke are |
| `airbrush` | true / false | keep adding paint while the button is held |
| `load`, `bristles` | 0 to 100 | oil: paint on the brush; how strongly bristles show (smudge and blend too) |
| `wet` | 0 to 100 | oil: color picked up from the canvas; watercolor: how much water |
| `edges`, `granulation`, `dry_paint` | 0 to 100 | watercolor: darker edges, pigment in the paper's hollows, how dry the paint below is |
| `strength` | 0 to 100 | smudge, blend, blur, dodge |
| `blend_type` | `merge`, `smear`, `edges`, `dry`, `tint` | blend: how colors are merged |
| `mixing` | `smooth`, `paint`, `plain` | blend: what two colors make |
| `reach` | 0 to 100 | blend: how far colors spread into each other, in percent of the brush's radius |
| `all_layers` | true / false | blend, clone: take the colors from all visible layers |
| `alternate` | true / false | blur: sharpen instead; dodge: burn instead |
| `tones` | `shadows`, `midtones`, `highlights` | dodge |

## Using brush files

- **Brushes > Import Brushes**, or dropping a file on the window, adds its brushes to your library. A brush you have
  already isn't added twice, and one whose name is taken gets a number.
- The library is the `brushes` folder next to the app's settings (**Open Folder** in the Brush Library). You can copy
  brush files there yourself.
- **Import Brushes** also opens a picture or a GIMP brush (`.gbr`) in the Brush Maker, as the tip of a new brush.
- Presets, tool groups, workspaces and favorites refer to a picture by what is in it. A workspace file doesn't contain
  brush pictures, so to share a workspace that uses your own brushes, share the brush files too.
