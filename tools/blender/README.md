# Blitzkrieg Blender Exporter

This folder contains the open Blender-side replacement for the removed Maya 4.0
`A7ExportModel` plugin.

The exporter intentionally uses the existing open conversion path:

1. Blender writes an intermediate OBJ file.
2. Blender writes a `*.skeleton.txt` sidecar in the format accepted by
   `bk-map obj2mod`.
3. Blender optionally writes a `*.anim.txt` sidecar for selected armature
   actions.
4. The add-on optionally runs `bk-map obj2mod` to create the final `*.mod`
   (`bk-map` is in the game's `Tools/` folder on Linux and macOS, and in
   `zig-out/bin` after `zig build bk-map` on every platform).

Install `blitzkrieg_export.py` as a Blender add-on, select the mesh objects to
export, then use `File > Export > Blitzkrieg MOD (.mod)`.

For static meshes, no armature is required; the exporter writes a single `Root`
node. If an armature is selected, its bones are exported to the skeleton sidecar
and all Blender actions are exported as animation keys.

Run `tools\blender\check_blender_exporter.ps1` for fast exporter unit tests.
Run `tools\blender\check_blender_export_practical.ps1` after `zig build bk-map`
to exercise Blender headless export and conversion to `.mod`.

## Paint templates for turned views

`blitzkrieg_views.py` is a second add-on: it writes what you need to paint an object's turned views by hand. Install it the same
way; the panel is in the 3D view's sidebar (press N) under **BK1**.

1. Load a shape: **Import hand model** for `tools/zig/fixtures/bk-views/hand-models/<name>.json`, `File > Import > Wavefront (.obj)`
   for anything else (forward Y, up Z), or model one. Keep z up, the object's zero cross at the origin, 1 Blender unit a world unit.
2. **Step 0** to **Step 3** look through the Game's camera.
3. Set **2003 folder** to the object's `Data` folder (optional), **Output folder** and **Scale**, then **Write paint templates**.

It writes `step_0.ora` to `step_3.ora`, which Krita opens with their layers, and `layout.json` with each canvas's scale, size and
zero cross. A canvas is **Scale** times the Game's size (4 by default): the wire, faces, light and shadow are computed at that size,
one pixel wide lines included, and the 2003 pictures and the model's texture are enlarged by Lanczos filtering, so they look soft and
are there to paint over. Top to bottom: `zero cross`, `wire`, `faces` (a colour per flat face, to select by), `light` (Multiply), `paint here`,
the 2003 pictures that show this side in every state (another variant's picture is laid by its outline, so its place is an
estimate), `model texture` where the model has one, `ground shadow`. The light is the Game's: the sun fixed in the world at each
camera step. The camera and light are computed from the same formulas as `bk-views`, not by Blender's renderer, so a canvas lines up
with the Game's pictures to the pixel.

Run `python -I -B tools/blender/test_blitzkrieg_views.py` for its tests. Painted or rendered pictures go into the Game as kit views
(below).

## Kit views: rendered views into the Game

The buildings' Blender kit models stay outside the repo. What the Game takes of them is their rendered views, tracked in
`tools/zig/fixtures/bk-views/kit-views/` (194 buildings, export of 2026-11-15):

- `index.json`: `[{"page": 58, "path": "europe/summer/e_house01_1"}, ...]`, `path` below `Data/Buildings`.
- `<path>/views.json`: `{"page": .., "path": .., "states": {"1": {"0": {"l": {"0": {"zero": [x, y], "size": [w, h]}, "1": .., "2": ..,
  "3": ..}, "s": {"0": {"zero": .., "size": ..}, ..}}, "1": .., "2": .., "3": ..}, "2": .., "3": ..}}`: per damage state (`1` intact, `2`
  damaged, `3` destroyed) and quarter turn (`0` to `3`), under `l` the picture for each light index and under `s` the shadow for each,
  with its `size` and its `zero`, the pixel (x, y from the top left) of the object's zero cross. The zero cross is a ground point and may
  lie outside the picture or the shadow, which are cut to their content. A building with winter views holds the states `1w`, `2w`
  and `3w` too, one for each winter picture its 2003 folder has (`1w.san`, ...), laid out as the others; since 2026-12-08 every
  building with a winter picture holds every one of them.
- `<path>/<state>_<turn>_l<light>.png`: the picture, 8-bit RGBA at the Game's scale (one pixel a world unit, the 2003 camera), one-bit
  alpha. Turn j is the building turned j times by (x, y) -> (-y, x) (`bk-views` `turnPoint`), turn 0 the view the 2003 picture shows.
  Light index l is the 2003 sun as camera step l sees it: the building is lit as its facing j - l stands in the world under that sun.
  Light 0 is the 2003 light, from the screen's left whatever the turn.
- `<path>/<state>_<turn>_s<light>.png`: the shadow the model casts on the ground under that light, as that view sees it: black and
  opaque where the ground is shaded, transparent elsewhere, the part under the building included. The sun is the Game's summer sun,
  (1, 1, -2) at light 0 (`Data/consts.xml`), so a building's shadow falls as a vehicle's does; a winter state's shadow is cast by
  the winter sun, (1, 1, -3), and is shorter.

The Game draws a building's turn k = its facing + the camera's step under light index l = the step + the turn the mission's sun stands
at (`Sources/src/Main/SunTurn.h`; the sun is one of four in the world, picked as a mission starts). `bk-views kit <kit-dir>
<variant-dir> <turned-dir> <out-dir>` lays the views where the Game looks for them, over the turns `bk-views side` drew for the
building:

- light 0 into `<variant>` (turn 0; a copy of the 2003 folder, or the hand model's) and `<variant>_r<j>`;
- light l into `<variant>_r<j>_l<l>`, every turn, turn 0 too. `side` draws `_r<j>_l<j>` only; the others start as a copy of the
  turn's own folder;
- each view's shadow into the pack of its picture, cut under the picture (`bk-sprite compose-pack` keeps a shadow outside its picture),
  and alone into `<variant>_r<j>_s<l>`, which the Game takes before a picture folder's own shadow. Turn 0 at light 0 has no folder of
  its own: the Game casts the shadow of `<variant>` itself.

Each state's packs are composed by `bk-sprite compose-pack`, a kit view's with `--foot` (`intact` for state 1, `ruin` for 2
and 3): the picture takes its depth from its own foot line, where the model stands, not from the 1.xml grid, which lies up
to half a cell off the model's walls, so a fence that ends at a house is hidden where the house's wall begins. A view
should hold the object only: ground a model carries at its foot shows as a sand patch on other ground and in its own
shadow, and moves the foot line (the houses of pages 3 to 15 are exported without it since 2026-11-30, the intact
models of 142 more pages from 16 to 194 since 2026-12-03: the sand-coloured fill that closed the 2003 picture's
outline at the wall foot; ruins and their rubble keep theirs). The mud roofs of pages 3 to 17 are worn since
2026-12-03: at render time a pass bends the roofs' free edges and multiplies slow tone differences, stains and faint
cracks into the faces that look up, in the amounts measured on each page's 2003 picture (its rims wander by about a
pixel where the models' were straight); views, lights and shadows come from the same bent roof. The ground pictures, `1.xml`, the icon and the name stay what the folder
held; a kit view wins over the mesh render and over a hand model.

**Winter.** A building's winter states are laid the same way where its kit views hold them (`1w`, `2w`, `3w`, into the packs
`<n>w` and `<n>ws` of the same folders, the shadows alone too): since 2026-12-07 the kinds of the first USSR mission
(`ussr/summer/house12`, `railroadlittlehouse`, `wb/01`, `wb/02`, `wt/01`, `wt/02` and the pillbox `common/summer/dot/01` to `04`),
since 2026-12-08 all 94 buildings that have a 2003 winter picture.
A winter view is the building's kit model as it is, with snow put on at render time (the maintainer's folder
`audit_fix_20261208/winter`, a copy of `winter_20261207` with the rollout's rules; its README has the steps and the command
that makes a state again when its summer model has changed): per kind of face (level tops, each side's slopes, the ground at the foot) the
share of snow the page's own 2003 winter picture shows on it at turn 0, as soft patches on level faces (of the size the picture's
patches measure) and streaks down a slope; the snow's tone and grain are the map's snow ground's (since the second round of
2026-12-07: level snow in the sun is 211, 218, 220 in a picture, which the Game shows as its ground; the grain is the Game's snow
tiles without their grass; 0.7 of the tone is the snow's own under any light, as the Game lights its ground flat), and the lights multiplied by the winter
picture's tone over the summer picture where no snow lies (the 2003 winter pictures are paler and bluer all over, the ruins most;
at most twice the summer's light). Where the winter picture is another painting than the summer one (the railway hut, the
pillbox) only the snow and the mean tone can be read off it: the walls stay the summer model's. A side the 2003 picture does not show
takes the mean of the sides it shows. No pixel of the picture is laid on the model, and the ground at the foot stays out as in
summer: the snow around a building is the map's. Faces the sun does not reach are lit by the ground: three lamps without shadows
shine up from opposite the sun's ground direction, 0.6 of the sun's strength over snow (winter buildings, winter ravines) and 0.2
over grass (summer ravines, coast cliffs); the spec's "Winter kit views, second round" has the figures. Those lamps miss a
face of snow that looks up and away from the sun (a mound's far side, a roof's far slope): such a face gets, without shadow, 0.8
of level snow's lit share times what the sun's angle takes from it against a level face, so that snow lies on the ground's tone
at every camera step. Three more rules of the rollout of 2026-12-08, each read off the page's own winter picture: a thing of
mostly standing faces that is pale all over in it (the water crane) gets that share of a matte white coat on its standing
faces (rime); the exported views keep the share of their colour that the winter picture has of the summer picture's off the
snow (0.96 at the median, 0.62 for the watchtower's bleached timber, none for the concrete bunkers' grey ruins, where snow is
read by lightness and the lights take one tone); a kind of slope the picture shows only a sliver of (under a fifth of the best
seen kind's pixels) follows the kinds it shows well. The far side's light of the summer views (one lamp without shadow, 0.10 of
the model's sun, from where the 2003 camera never looks) lights the winter views too. Last, every winter view is graded at
export where the render's snow mask holds no snow (`wgrade.py`): the ground's lamps and the far light fill the shadows and cast
none, so the views held 0.82 of the 2003 winter pictures' chroma (0.57 in the darks) and 0.81 of their spread of lightness. One
curve of lightness for all views takes the darks down and keeps each picture's mean, then the chroma is raised by lightness
(1.6 at L 25, nothing from L 75), for a state only as far as 1.10 of its own 2003 picture's chroma. The ten buildings of 2026-12-07 keep
their colours and levels under that grade. The spec's "Winter kit views for every building" has the measures. A building's winter states that
had no kit view kept the pictures `side` made (the 2003 winter picture on the block mesh): that look was the fault of
2026-12-07 ("The bunker does not look natural", "The depot doesn't look right either", "The roof is wrong") and no building
shows it any more.

**Summer.** Since 2026-12-08 every summer view of a building and of the kit props (market stalls, the African mounts, the
debris heaps, the scarecrows) is rendered with two lights more, both without shadows and fixed in the world with the sun. The
ground's lamps as above: 0.2 over grass, 0.45 over sand (`africa/*`; the Game shows its sand ground between its grass and its
snow) in the sand's tone; these figures are lamp strengths beside a sun of 4.3 to 7, not shares of it. And the far side's light:
one lamp 10 degrees over the horizon with a tenth of the model's own sun, in the model's sky colour, from opposite the sun's
ground direction, turned as far as needed that no wall the 2003 camera sees looks to it. So the view fitted to the 2003 picture
keeps its walls, its shaded one too, and the sides that picture does not show (far walls, back roof slopes) read as shade and
not as black. The maintainer's pipeline folder `audit_fix_20261208/light` has the scripts (`light_render.py`); the spec's
"Summer kit views: the far side's light" has the figures.

`zig build install-all` (and `camera-turn-mod`, `full3d-mod`, `kit-views` alone) runs it for every building of the index after its
`side` run, checks every pack of the 31 folders it laid a view in (`bk-views-roundtrip --kit=`: the engine's reader, compose-pack again
byte for byte, the decomposed picture against the fixture pixel for pixel at its zero cross, and the decomposed shadow against the
fixture's shadow outside the picture) and installs the result in the mod `zig-out/remastered/mods/remastered_views`. A view that
cannot be composed fails the build with its path. The runs are cached per building: a new export draws again only what changed.

To see them (the mod is kept out of the installation's `Mods` folder, which is the player's):

```
zig build run-remastered -- kit_views_01.xml
zig build run-remastered -Dsun-turn=2 -- kit_views_01.xml
zig build run-remastered -- -remastered=off kit_views_01.xml
zig build run-remastered-map-editor
zig build run-remastered-resource-editor
```

or, without the build system, from PowerShell in the checkout (debug install; `release` after `--release=fast`):

```
$env:BK_MODS_ROOT = "$PWD\zig-out\remastered\mods"
& "$PWD\zig-out\game\windows\x86_64\debug\Game.exe" -mod=remastered_views -remastered=on kit_views_01.xml
$env:BK_SUN_TURN = "2"; & "$PWD\zig-out\game\windows\x86_64\debug\Game.exe" -mod=remastered_views -remastered=on kit_views_01.xml; Remove-Item Env:BK_SUN_TURN
& "$PWD\zig-out\game\windows\x86_64\debug\MapEditor.exe" -mod=remastered_views
& "$PWD\zig-out\game\windows\x86_64\debug\ResourceEditor.exe" -mod=remastered_views
```

The mod's `maps/kit_views_01.xml` to `kit_views_22.xml` stand every building of the index on a flat map, nine each in the index's
order (`kit_views_<nn>_damaged.xml`: at HP 0.3, the damaged state). `run-remastered` starts the Game with
`-remastered=on`, which plays that session with Remastered on and leaves the profile's option (Options > Settings > Gameplay) as it
is; turn the camera with `,` and `.`. With `-remastered=off` after the `--`, or with the option off and no switch, the Game shows
turn 0 under the 2003 light. A mission started with Remastered on
picks the turn of its sun at random, another one than the mission before it (also after the Game was closed: the profile remembers
the last), and keeps it through its saves; the option must be on
before the mission starts, a mission started without it keeps the 2003 sun. `-Dsun-turn=<0..3>`, or `BK_SUN_TURN` in the
environment, starts every mission under that turn instead (0 is the 2003 sun). In the Map Editor open a map of the mod (or place
buildings) and turn one with Q and E. In the Resource Editor the Building editor's Sides window shows a building folder's four sides.
The editors show the 2003 light.

To take a new export: replace the folders under `tools/zig/fixtures/bk-views/kit-views/` with the export's (`index.json` and each
building's `views.json` and PNGs; Git stores the JSON files with CRLF; a winter export adds its `<n>w_*.png` and the winter
states to the building's `views.json` and leaves the summer files as they are), then run `zig build test-bk-views` (the fixtures
agree with their `views.json` and with `Data/Buildings`, every winter picture of a 2003 folder has its winter state),
`zig build install-all` and the tiers `camera-turn-kit-game-reads-it`,
`camera-turn-kit-sun-game-reads-it`, `camera-turn-sun-state-game-reads-it`, `camera-turn-kit-editor-reads-it` and
`resource-editor-auto-bld`. `zig build camera-turn-kit-review` shoots four of the maps at the four camera steps into
`zig-out/review/kit-views` as `<map>-sun<t>-step<k>.png`: the European map `kit_views_08` under all four turns of the sun (its
`-step0` frames are one view under the four suns), the others under one turn each.

## The rocks: kit views of terra objects

The desert rocks (`Data/Objects/TerraObjects/Africa/Summer/A_Mount/01` to `17`) are terra objects: one 2003 picture each, drawn flat
on the ground, which tips over when the camera turns (review of 2026-11-30: "the rocks need its own models, they are just flipped to
the side"). A rock with tracked views in `tools/zig/fixtures/bk-views/kit-objects/` (`index.json` and, by its path under
`Data/Objects`, the files a building's kit views are, one state `1`) stands in the Game instead: `zig build kit-objects` lays the
views with `bk-views kit <kit-dir> <variant-dir> --own-turns <out-dir>` (each turn's folder starts as the rock's own, as `side` draws
no turns of a terra object), checks every pack against its view and installs the folders into the mod; the Game then draws such a
terra object as an object, with a depth and the model's shadow (`CMOObject::bStands`). A rock without views stays the 2003 picture.

The models are made outside the repo, by program, with TRELLIS.2 from the one 2003 picture (the maintainer's pipeline folder
`rocks`; its README has the steps and the scripts):

- A rock's picture cut out comes back from TRELLIS.2 as a slab, a tenth as thick as long, whatever is done to the cut-out. Shown
  standing on a round piece of ground (a circle on the Game's ground under the picture's foot, drawn as the 2003 camera sees it) it
  comes back as a rock on a disc. The disc is the model's ground plane, scale and place; the turn about the upright axis is found by
  laying the model on the 2003 picture.
- The disc, and the rim of sand TRELLIS.2 builds at the rock's foot, are cut away: a view holds the object only.
- The model keeps the texture TRELLIS.2 gave it. Its brightness and hue are set against the 2003 picture by rendering step 0 under
  the 2003 light and comparing the two where they overlap; no pixel of the picture is laid on the model. The texture's own light and
  dark is also its relief.
- The views are rendered as a building's are: four turns under the four suns of the kit's light, each with the shadow the model casts.
- A drop (`02`, `04`: a face with higher ground behind it, review of 2026-12-02) gets that ground by program (`rock_drop.py`): behind
  the crest the ground keeps the crest's height for a stretch and then comes down to the level, coloured as the rock's top, lit as
  level ground, without a shadow of its own. Its lower edge fades out, in the exported view as a pattern of four by four pixels.

A rock with views turns by quarters in the Map Editor (Q and E on a selected one, or before placing it), as a building does: its
views hold every turn under every light, so the map's `Direction` picks the side and the footprint turns with it. That holds for the
rocks a 2003 map already has: the editor gives each object the map holds without a link ID one of its own while the map is open.

To take a new export: replace the folders under `tools/zig/fixtures/bk-views/kit-objects/` (and `index.json`), run `zig build
kit-objects`, and look at a map that holds the rocks (`tutorial\tutorial5.bzm`) at the four camera steps.

The same folder holds the small simple objects that stand as models (`SimpleObjects/...`: market stalls, sand heaps, scarecrows,
and since 2026-12-08 barrels, tank traps, logs, fences, benches, crates, hedges, gravestones and more; spec: "Small props stand
as models"). Such an object has the state `1` and, where its 2003 folder has a winter picture, the state `1w`; `zig build
kit-objects` lays its views over the turns `side` drew, and the model is the picture at camera step 0 too. They are made outside
the repo by program from measures read off the 2003 picture (the maintainer's folder `audit_fix_20261208/props`; its README has
the steps).

## Repainted 2003 packs

Two faults are mended in the 2003 pictures themselves, by program (spec: "A snowed fir, a bridge without its bank, two scarecrows"):
the little winter fir gets snow (`<fir>_rm`, shown in Remastered mode), and the bridge slabs lose the river bank painted into them
(`<variant>_bare`, shown at the turned camera steps). The pictures are tracked under `tools/zig/fixtures/bk-views/repaint/` by the
pack's path under `Data`: `<pack>.png` is the pack's whole atlas painted again (its alpha must be the 2003 atlas's), `<pack>_cut.png`
a mask of the atlas's size (opaque: the pixel is made clear); `index.json` lists each folder with the suffix of its folder in the mod.
`zig build repainted-packs` (part of `camera-turn-mod` and `install-all`) lays them with
`bk-views repaint <variant-dir> <pictures-dir> <out-dir>`, which copies the `.san` and changes the three atlases only where the picture
does. The pictures are made outside the repo (the maintainer's folder `winter_20261207b`: `snow_fir.py`, `bank.py`, `fixtures.py`);
after a new export run `zig build test-bk-views`.
