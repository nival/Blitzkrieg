# Full 3D objects: buildings and props as textured models (Remastered camera turn)

**2026-11-02:** hand-written models with real details and a texture per flat face supersede the review meshes as the geometry source for what they cover: see [modelling an object by hand from its picture](2026-11-02-hand-model-from-picture.md).

The maintainer (2026-10-29), after the round-5 fill of the joint families: "I see this creates a new set of
problems. We should go full 3D. What I mean is we create the buildings and objects just like vehicles as full 3D
models and paint them instead. We keep our 4 angles meaning we can precalculate, but all will be 3D. This way we can
inspect each model individually. The problem is the textures. With 3D this is easily done. 2D is too complicated."
And: build from the tracked meshes (his family review, `D:\bk-review\shapes-family-review.pdf`), keep the details
the review shows (ladders, porches, roof openings, supports, chimneys) as parts, and match its alignment (yaw,
height, width) when N is set against the 2003 picture.

So far a turned building was a 2D synthesis: `bk-views side` projected 2003 pixels onto blocks or, since round 5,
onto the tracked mesh, pixel by pixel of each turned picture, and patch-filled what no picture saw
([building views](2026-10-25-building-views-design.md), [camera turn](2026-10-26-camera-turn-design.md)). That
synthesis is what this design leaves: every object becomes a model with one texture atlas, painted once, and every
turn is that model rendered.

## Decisions (2026-10-29)

- **The vehicles' format family.** A model is a `.mod` (an engine structure file, `Formats/fmtMesh.h`: skeleton,
  meshes, no animation; written as `bk-map obj2mod` writes one) with its texture as `<state>_h.dds` (A8R8G8B8, one
  level: what GFXGPU's `TextureGpu` reads as it is; `_c` and `_l` are lossy quality levels the loader falls back
  from and are left out until a model is drawn by the Game at run time, which is not planned). Per intact state
  (`1` summer, `1w` winter) one atlas on the same UV layout, as the vehicles' `1`/`1w` textures. World units (the
  Game's visual units, 22.6 an AI tile), z up, the variant's zero cross at the origin, turned as its 2003 picture
  shows it (N).
- **Parts by name.** One mesh a group and one skeleton node a group (mesh *i* is drawn on node *i*), each node at
  its group's middle and every node a locator, so the Resource Editor's Unit editor lists the parts by name and
  shows them as locators. A group is the mesh's own part kind where the review names one (`roof`, `body`, `timber`,
  `sandbag`, ...), else what a connected piece of the mesh is (`body`, the largest; `chimney`, standing above 60% of
  the height on a foot under 8% of the ground box; `low`, under 30% of the height: steps, porches, ramps; `part`
  else), with how a face looks (`wall`, `roof`, facing up by 0.5 or more, `under`): `body.wall`, `chimney.roof`,
  `timber.wall`. The mesh is taken whole, so every detail the review modelled (ladders, porches, roof openings,
  supports, chimneys) is in the model.
- **Geometry: the tracked meshes, unchanged** (`tools/zig/fixtures/bk-views/meshes`, ids kept), placed on the
  variant's 2003 picture as the review placed them (`mesh.place`: the alignment's yaw, height and width factors,
  then the projection's box on the picture's opaque box, the lowest point on the ground). Every face is written
  twice, both windings: the engine culls one side and the review's meshes do not keep one winding; an open board
  is seen from both sides. A face's outward normal is its winding's unless a ray from its middle leaves the mesh
  through an odd number of faces.
- **UV atlas.** A chart is a set of faces of one group joined across edges in one plane (normals' cosine 0.999),
  unrolled with u along the horizontal and v up the face, so wall courses stay level and a wall stands on its
  chart's lower edge; 2 texels a world unit (the 2003 camera draws at most 0.87 pixels a unit, so no 2003 pixel is
  lost and the painter has room); 2 texels of padding round each chart, painted as the nearest point of its faces;
  charts in rows, tallest first, in the smallest atlas whose sides are powers of two.
- **Paint: baked once from the 2003 pictures, the light divided out.** A texel takes the variant's own 2003
  picture where that sees its point at least at `grazing` (0.25), so the model at N is the variant's 2003 side;
  else the picture of the colourway (a joint family's views) that sees it most squarely. Changed from "each face
  from the view that sees it most frontally" of the brief: with most-frontal-first e_wb/02's N took e_wb/01's gable
  door and its colour difference at N was 19.1; own-first it is 3.0. The pixel is stored with the 2003 light
  divided out (`shading` with the building's own wall light), so the atlas is the surface's colour under the
  ambient light and every turn is lit by the renderer. What no picture sees gets a **material paint**: a tile, the
  largest fully seen rectangle of its own chart if that is a good tile (8 texels a side or more and a quarter of
  the chart or more; a wall partly hidden by a chimney continues itself), else the largest good tile of its
  material (group and part kind: a back wall takes the front wall's plaster, windows and all), else of the faces
  that look the same way (a wall, a roof), repeated from the chart's lower left corner. Every guessed texel is
  marked (`<state>_paint.png`: green from a picture, magenta guessed) and the review shows the map and counts the
  guessed pixels of every turn. A smaller seen rectangle is mostly a strip where mesh and picture disagree by a
  pixel (e_house02_2's gable under the roof's edge, seen as roof), whose tile painted a whole wall salmon.
- **Textures generated, tracked once painted.** The bake is deterministic from tracked data (meshes, Data), so the
  atlases are build output (`zig-out/full3d/models/<id>/`), with a lossless `<state>.png` beside each `.dds` and a
  `<state>.tga` for the Resource Editor's unit sources. The first atlas the maintainer paints becomes tracked
  (`tools/zig/fixtures/bk-views/paint/<id>_<state>.png`, the model's own UV layout) and wins over the bake; the
  PNG reader that needs (deflate) comes with that first painted atlas, not before.
- **The renderer: a CPU rasterizer in Zig** (`bk_views_model.render`), not GFXGPU headless: the same bytes on every
  run and every machine (f64, one thread, no driver), offline anyway, and the same camera code the review's measure
  and the round-5 placement use (`mesh.project`, the rows of `camera-2003.json`), so a render at N lies on the 2003
  picture with no shift. 4 x 4 samples a pixel, each the nearest texel of the face in front; a pixel is opaque where
  half its samples or more meet a face (one-bit alpha, as the 2003 sprites), its colour their mean. Lighting is
  `shading` (the 2003 model fitted in M005): `_r<k>` the 2003 light fixed to the camera, `_r<k>_l<s>` the world's
  sun at camera step s (the light of turn k - s). Shadows are the mesh's (`meshShadow`, as round 5).
- **No runtime 3D for buildings.** `bk-views side` renders the intact states of a full 3D object at the turned
  2003 camera and packs them as before (compose-pack), into the same `<variant>_r<k>` and `_r<k>_l<k>` folders; the
  Game reads them unchanged. N in the Game stays the 2003 sprite; the render at N exists for the review and the
  match.
- **Siblings.** A full 3D model draws every turn, also one a 2003 sibling shows: the sibling's art is painted into
  the atlas, so the turn is the one building in one light at one place. The review sets the sibling's 2003 picture
  against that turn.
- **Damage states.** The pilot models the intact building (`1`, `1w`); the damage states stay on the blocks fitted
  to their own 2003 outlines, moved onto the mesh's zero cross (as round 5). The target: a model per damage state,
  as the vehicles have `1.mod`, `2.mod`, `3.mod`: the intact model cut by the visual hull of the damaged 2003
  picture at N (what the damaged outline no longer covers is gone), painted from the damaged picture where it sees
  and from the intact atlas elsewhere, its guessed paint marked as here (built, with fallen roofs: see "All 412
  objects" below).
- **Inspection: the Resource Editor's Unit editor**, no new viewer. The `.mod` and the summer atlas in place of a
  unit fixture's models and pictures: the preview shows the model lit from the 2003 camera and from above, and its
  parts are the skeleton's nodes, picked by name (`resource-editor-full3d`).
- **Which objects:** `tools/zig/fixtures/bk-views/full3d.json` lists the full 3D objects by number; `side` draws
  every other object as before. The list grows to all 412 and then goes away (gone: see "All 412 objects" below).

## The pilot

`bk-views model3d <out-dir> <review.pdf> <variant-dir>...` writes per object `<out-dir>/<id>/`: `1.mod`,
`<state>_h.dds`, `<state>.png`, `<state>.tga`, `<state>_paint.png` and `model.json` (groups, atlas, wall light,
paint shares), and the review: per object a page with the 2003 picture, the render at N, their difference, the mesh's
creases, the atlas and its paint map, the numbers; and a page with the four turns under the 2003 light and under the
world's sun, each with its guessed pixels. `zig build full3d-pilot` runs `side` on every pilot object into
`zig-out/remastered` and `model3d` into `zig-out/full3d/models` and `zig-out/review/full3d.pdf` (`full3d.csv`).

Objects: africa a_h01 (3, 4: a joint family, an L-shaped house with ladders and a pillared porch), europe e_wb
(111, 112: a joint family, the warehouse of Poland's village), e_house02_2 (62: a half-timbered house with a chimney
and roof windows, in Poland's village), the ussr church (124: drum, onion dome, cross, apses, porch), and the prop
villagefence/03 (384: a picket fence, thin parts).

## Pilot results (win-home, Windows x64, 2026-10-29)

`zig build full3d-pilot` (ReleaseFast bk-views; `full3d.csv` beside the review). N is the render at turn 0 under
the 2003 light on the 2003 picture's own canvas at its zero cross, no shift allowed; "mesh" is the mesh's own
outline there (what the geometry can reach); colour is the mean absolute difference of 255 where both are opaque;
holes are render samples on texels no paint reached, over N, the three turns and the three under the world's sun;
guessed pixels are those of E / S / W showing mostly material paint; "same" is a second build and render of the
model compared byte for byte (`.mod`, every atlas, every turn).

| id | object | triangles | groups | charts | atlas | seen / guessed texels | N outline (mesh) | N colour | holes | guessed E / S / W | same |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 3 | a_h01_1 | 1122 | 7 | 372 | 1024 x 2048 | 0.59 / 0.41 | 0.921 (0.921) | 2.58 | 0 | 1020 / 10331 / 9141 | yes |
| 4 | a_h01_2 | 1122 | 7 | 371 | 1024 x 1024 | 0.59 / 0.41 | 0.875 (0.870) | 2.84 | 0 | 10164 / 9095 / 741 | yes |
| 111 | e_wb/01 | 62 | 6 | 34 | 512 x 1024 | 0.72 / 0.28 | 0.960 (0.960) | 3.49 | 0 | 4073 / 4017 / 60 | yes |
| 112 | e_wb/02 | 62 | 6 | 34 | 512 x 1024 | 0.72 / 0.28 | 0.959 (0.959) | 3.01 | 0 | 57 / 4137 / 4045 | yes |
| 62 | e_house02_2 | 65 | 8 | 32 | 512 x 1024 | 0.33 / 0.67 | 0.865 (0.866) | 5.51 | 0 | 8687 / 12567 / 5198 | yes |
| 124 | church (ussr) | 509 | 12 | 262 | 1024 x 1024 | 0.35 / 0.65 | 0.960 (0.959) | 3.22 | 0 | 9877 / 19774 / 12739 | yes |
| 384 | villagefence/03 | 204 | 3 | 104 | 256 x 256 | 0.21 / 0.79 | 0.770 (0.668) | 6.03 | 0 | 468 / 163 / 446 | yes |

Seen and guessed are shares of the texels of faces that look up or sideways (floors and undersides no turn shows
are left out). The render's outline at N equals the mesh's to 0.005 everywhere (the fence's is higher: its
pickets are narrower than a pixel and the 4 x 4 samples keep them where the mesh's pixel middles miss), so the
renderer's projection is the 2003 camera's to the pixel; the rest of the outline is the mesh against the
picture, the maintainer's review's business (62's BK2 house carries a back wing the 2003 house does not show).

The 2003 siblings against the turn that shows their side (outline IoU where the footprints lay the sibling, as
round 5 laid it; at the best shift; colour at that shift): a_h01_2 against 3.E 0.781 / 0.879 (10 and 6 pixels),
a_h01_1 against 4.W 0.801 / 0.926, e_wb/02 against 111.W 0.917 / 0.957, e_wb/01 against 112.E 0.948 / 0.968.
Their colour differences are 27 to 35: per pixel, after a shift of a few pixels, textured surfaces never meet
pixel for pixel; and the faces both pictures see take the variant's own paint, not the sibling's.

Before the own-first rule (most frontal first, as the brief said) e_wb/01 and /02 measured 9.20 and 19.12 at N; a
first unwrap without the nearest-face texels left 3068 hole samples on a_h01_1 (sliver charts narrower than a
texel); a first material paint from any seen rectangle painted e_house02_2's back wing salmon.

Timing: `model3d` on all seven, each built twice for the determinism check, 199 s in Debug; `side` on e_wb/01's six
turns 38 s in Debug.

The `.mod` is read by the engine's own reader: `resource-editor-full3d` opens e_wb/01's model in the Unit editor
(the unit fixture's project with the model as its three models and the summer atlas as its pictures), whose
locator rebuild reads the skeleton (6 nodes), whose preview exports and draws it (39.9% of the frame lit; from
the side, the horizontal camera, 0.22% of the pixels differ, with the locators shown 0.009%), and picks the parts
`body.roof` and `chimney.wall` by name at their screen points. The first try read 1 node: the skeleton's nodes are
a vector of structures, held in their own chunk 1 (`DoVector` inside `Add`), which the writer had left out; the
test checks that nesting now. In the preview the model looks darker than in the Game's turns: its atlas is the
surface under the ambient light, and the editor lights it with its own sun.

The Game reads the rendered folders unchanged: `camera-turn-village-game-reads-it` turns Poland's village with
`bk-views side`, which now renders e_house02_2's turns and those of the bars test's warehouses e_wb/01 and /02 from
their models (`"full3d":true` in their sources.json), and finds every house's side and place at all four steps
in the three window sizes, and the storages' bars over their turned pictures: pass. `camera-turn-game-reads-it`
(two buildings outside the pilot, through the same `side`): pass.

Commands run here (win-home, Windows x64): `test-bk-views` (the two new tests and the quality gate's hold-out,
which now draws a_h01's held-out side from the full 3D model: pass), `full3d-pilot`, `resource-editor-full3d`,
`camera-turn-village-game-reads-it`, `camera-turn-game-reads-it` (pass). Not run: the other Resource Editor auto
tiers (the editor's code is unchanged; the new tier only adds a schedule), the full sweep (left to the
maintainer), macOS and Linux (CI).

## Left open

- The prop's turns (villagefence/03) are written into zig-out/remastered/Objects as the sand pile's are, but no
  Game tier places a prop turn yet (as in round 3).
- Damage-state models (decided above, not built); the pilot's damage states are the blocks' as before.
- Guessed paint is a tile, not a picture of the hidden side: the review's magenta is what to paint first.
- The Unit editor shows a model with the unit fixture's stats around it; a static-object project kind for models
  is not needed for inspection and not built.

## Scaling to all 412

- **The list.** Add the ids to `full3d.json` (a family's views together: a joint family's views paint one another),
  run `full3d-pilot` (it takes the list) and review `full3d.pdf`; when all 412 are in, drop the list (every object
  with a mesh is full 3D) and the blocks' drawing of intact states with it, after the parity of the batch's tiers.
  The building-views batch steps and `objects-relight` then draw every turn from the models; 278 (e_megaphone) has
  no 2003 picture and gets material paint only, so it needs a painted atlas first.
- **Geometry before paint.** The render is only as good as the mesh's outline on its picture: the 178 objects the
  review marks `needs_review`, the low outlines (antitank stakes 0.40 to 0.64, the BK2 houses at 0.79 to 0.87 such
  as e_house02's back wing) are mesh fixes in the maintainer's review, imported again with `bk-views import`.
- **Paint.** Single-picture objects guess 60 to 80% of their texels (one 2003 side sees two walls and two roof
  planes). The atlases are the place to paint: the first painted atlas becomes tracked
  (`tools/zig/fixtures/bk-views/paint/<id>_<state>.png`) with the PNG reader it needs; a generative fill, where
  used, writes into the atlas too and keeps the guessed mark. A mesh change re-unwraps the atlas, so a painted
  atlas pins its mesh (a re-import that changes a painted mesh must carry the paint over by projecting it).
- **Parts.** Named groups come from the review's part kinds; most BK2 adaptations are one `mesh` kind, so their
  groups are the connected-piece guess (e_wb's roof vents came out as `chimney`). Naming the parts in the review's
  meshes (chimney, dormer, porch, ladder, support) makes them the models' groups and locators unchanged.
- **Damage states:** the models per state of the decision above (`2`, `3`), then the blocks' fit goes.
- **Not in the 412:** Data/Fences and Data/Bridges (segments and spans that turn with the ground), flora.
- **Cost.** The unwrap's outward test is quadratic in triangles (fine to a few thousand: the church's 509 take
  under a second); a mesh of tens of thousands would want a grid. 412 objects at the pilot's pace are about 2 hours
  in Debug, a fraction in the ReleaseFast the build steps use; one `side` per object, run per family as the batch
  does.

## All 412 objects (2026-10-29, second round)

The pilot's list (`full3d.json`) is gone: every object with a tracked mesh (all 412 of shape-ids.json: 194 building
variants, 218 props) is a full 3D object in `side`, `holdout` and `model3d`, its joint family's views included. A
folder without a mesh (a modder's variant) keeps the blocks.

### Damage states: a model each

As decided above, a damage state is a model of its own (`model3d.damaged`, written as `2.mod` and `3.mod`), derived
from the intact model and the variant's own damaged 2003 picture at N. It keeps the intact model's charts and texels,
so its atlas starts from the intact one and is painted over from the damaged picture (`bake` with a base).

- **The outline cut.** In each pixel column of the damaged picture the outline's top is where the building now ends;
  between the columns' edges the line runs straight (an edge takes the higher of its two columns'), so neighbouring
  faces are cut along one line and no crack opens. A wall above the line is gone (a breach, a fallen gable); a face
  that looks up is lowered straight down onto the line's surface, so a roof the outline cuts lies over the cut walls
  as a cap; a column the damaged picture does not reach keeps nothing. A face is split only in the columns where the
  line crosses it (a run of columns where it lies wholly under the line stays one piece: e_wb/01's state 3 took 4758
  triangles split column by column, 2392 with the runs). This is the visual hull of one picture.
- **Fallen roofs.** One picture cannot tell how deep a pixel lies, so rubble seen inside the walls kept the roof over
  it: e_wb/01's state 3, turned, showed an almost whole roof. A roof group (`body.roof`, `chimney.roof`, ...) whose
  pixels at N in the damaged picture mostly differ from the intact picture's (half or more of 20 or more: clear, or a
  mean channel 48 or more off; a group N hardly sees goes as all the roofs N sees) has fallen: its faces lie flat at a
  tenth of the building's height, a floor of rubble inside the cut walls, painted from the damaged picture where it
  sees them and elsewhere tiled from the rubble it does see (the material paint's tile rule on the fallen charts),
  marked guessed.
- **Seasons.** Each season of a state is an atlas on the same model: `2` and `2w`, `3` and `3w`, each started from
  the intact atlas of its season (`1`, `1w`) and painted from its own damaged picture; the geometry is the summer
  picture's. The 2003 data has summer and winter only (`w`): 109 props with `1`, 109 with `1` and `1w`, 100
  buildings with `1`, `2`, `3`, 94 with their winters too.
- **Shadows** are each model's own (`model3d.shadow`).
- **What N does not see.** Of a face N does not see (a back wall, a far wing) the picture tells only how much of the
  building stands where it does see: the share of the walls N sees that the damaged picture still shows unchanged.
  A piece of the cut building N does not see (judged on the cut model at the render's 4 x 4 samples, so a back wall
  a fallen roof uncovers counts as seen) stands no higher than that share of the building's height, a roof among
  them lowered onto it (e_house02_2's back wing, its steep roof counted as a wall, came down in state 3). A first
  try measured the share as the outline's height per column against the intact one's: 0.87 for a_h01_1's ruin,
  whose rubble at the back stands as high on the screen as the walls did. A first try judged visibility on the
  intact model and cut the back walls the fallen roof uncovers at N (a_h01_1's state 3 at N: 0.815 to 0.778).
  Left: a wall N sees through a fallen roof keeps the height the outline gives it (a_h01_1's back walls turned).

### The render: the colour of the pixel's middle

A render pixel took the mean of its 16 samples. A 2003 pixel spans about two texels, so a turned picture was a box
filter of the 2003 pixels, softer than the 2003 sides: once every gate building was a model, the quality gate's
hold-out failed 52 of its 75 rows, almost all on sharpness. A pixel now takes the colour of its middle sample (the
mean of its covered samples where no face meets the middle; coverage stays the 16 samples'): 11 rows outside the
blocks' floors (19 with the middle 2 x 2 samples' mean), all of damage states. At N the render is the 2003 picture's
pixels again: colour difference e_wb/01 3.49 to 1.13, a_h01_1 2.58 to 0.92, e_house02_2 5.51 to 0.51,
villagefence/03 6.03 to 1.79, the church 3.22 to 1.18.

### The quality gate derived again

gate.json's floors came from the blocks' hold-out of its 23 variants by a rule its `about` states; drawn by the
models, the same rule gives (the blocks' in brackets): intact IoU 0.75 (0.64), mean IoU 0.88 (0.84), mean SSIM 0.25
(0.13), sharpness 0.42 to 1.89 (0.45 to 3.2), colour 49 (62), hue 0.56 (0.77); state 2 IoU 0.71 (0.59), mean IoU 0.83
(0.77), mean SSIM 0.04 (0.0), sharpness 0.31 to 1.93 (0.5 to 2.2), colour 77 (60), hue 0.43 (0.29); state 3 IoU 0.56
(0.6), mean IoU 0.74 (0.72), mean SSIM 0.01 (-0.02), sharpness 0.45 to 1.64 (0.7 to 1.55), colour 72 (49), hue 0.34
(0.26). Measured: intact worst / mean IoU 0.796 / 0.898 and mean SSIM 0.293, state 2 0.760 / 0.846 and 0.082,
state 3 0.607 / 0.756 and 0.053: the models hold the outline better at every state but state 3's worst; a damage
state drawn for another side paints that side's rubble from its own picture, so its sharpness, colour and hue against
the other side's 2003 rubble are looser. The hand shapes' test (blocks) keeps the blocks' mean floor, 0.84.

### Retired

- `full3d.json`, `full3d-pilot` (now `full3d-<region>`, `full3d-review`, `full3d`).
- The round-5 fill of the joint families on their mesh (`meshDrawn`: intact states drawn pixel by pixel on the mesh
  and the sibling's 2003 art as a mesh turn), `fill-families` and `bk-views fill-review`: every joint view is a model.
- The blocks' damage states of meshed objects, and the zero-cross shift between blocks and mesh.
- objects-relight's `side` of the sand pile: full3d-common draws every prop's turns.

Kept: the blocks for folders without a mesh, the hand shapes and their tests, `shape`, `models` and the shapes review
(blocks only, `intact_only`: they build no models), the relight of flora and of the four-sided props (whose turns
are their sibling variants in the Game), the building-views batch (its `side` now renders the models).

### e_megaphone (278)

The review's PDF has no 2003 picture of it, but Data holds its sprite (`e_column/e_megaphone/1.san`, 50 x 63): it is
painted from that like every other object.

### The batch and the review

- `full3d-africa`, `-common`, `-europe`, `-ussr`: per object `bk-views side` (its six turned folders into
  `zig-out/remastered`, every state rendered from its model), the engine's reader on every pack (the batch's round
  trip), and `bk-views model3d` into `zig-out/full3d/models/<number>/`: a `.mod` a state, per state `<state>_h.dds`,
  `<state>.tga` and a deflated `<state>_paint.png`, `model.json` (the numbers below; a second build and render compared
  byte for byte) and `review/` (the pictures the review lays out). One run an object, so the build spreads them over
  the cores and every output is that object's alone: the same bytes however many run at once. The `.png` beside each
  `.dds` is gone (the `.dds` and `.tga` are both lossless).
- `full3d-review`: `zig-out/review/full3d.pdf`, a contents index as shapes.pdf's (number, path, needs-review mark, N
  outline, damage states, page), then per object the pilot's two pages (the 2003 picture, the render at N and their
  difference, the mesh's creases, the atlas and its paint map, the numbers; the four turns under the 2003 light and
  under the world's sun) and, for a building with damage states, a third: each state's 2003 picture, its render at N,
  their difference and its three turns. Beside it `full3d.csv` (per object: triangles, groups, charts, atlas, seen
  and guessed shares, N outline of the render and of the mesh, N colour, holes, guessed pixels at E / S / W, the
  sibling's match, per damage state its outline at N, the intact model's there, colour and holes, the winter atlas's
  guessed share, the second build's bytes) and `full3d-ranked.csv` (every object ranked twice: needs paint by the
  summer atlas's guessed share; needs mesh fix by the lowest outline IoU at N of its mesh and its damage states' cuts).
- `full3d`: all four regions and the review (longer than one foreground command: run the regions one by one).
- **The first batch stopped on props**, two causes. The pilot's canvases kept 18 pixels of margin round a meshed
  object for its block-drawn damage states; with that margin down to the blocks' 2, a prop's zero cross (laid on the
  footprint's middle, `meshZero`) could fall off its canvas (mine_r1: 31,13 of 27 x 18), and on the Mac one left of
  the canvas reached bk-sprite as `--zero -3,...`, an option: `turnTarget` now takes the zero cross into the canvas.
  And on Windows compose-pack stopped at a debug CRT dialog: the mine renders as a post one pixel wide, and the
  icon's crop (`SaveIconFile`, MFC's box, which leaves out its last row and column) made an empty image its copy read
  out of range. A box one pixel thin now keeps that pixel; every other icon is cropped as before.

### Results (win-home, Windows x64, and macOS arm64, 2026-10-30)

`full3d` on all 412 objects (`zig-out/review/full3d.pdf`, 197 MB, copied to `D:\bk-review\full3d-all.pdf`;
`full3d.csv`, `full3d-ranked.csv`). The two CSVs are byte for byte the same on Windows x64 and macOS arm64 (the PDFs
have the same size; their bytes differ, not looked into).

- **Coverage.** 412 intact models, 194 models of state 2 and 194 of state 3 (800 `.mod`); atlases `1` 412, `1w` 203,
  `2` and `3` 194 each, `2w` and `3w` 94 each. Holes (render samples on unpainted texels) in every N, turn, sun-lit
  turn and damage state: 0. A second build and render: the same bytes for all 412.
- **N against the 2003 picture** (outline IoU of the render; colour difference of 255 where both are opaque):
  outline min 0.042, 10th percentile 0.448, median 0.829, 90th 0.939, max 0.978 (buildings' median 0.882, props'
  0.709); colour min 0.29, 10th 0.61, median 1.12, 90th 5.46, max 36.6. The render's outline is the mesh's: the low
  ones are meshes, the top of the needs-mesh-fix list: box/00 (0.04; mesh 0.11, two bars for a lattice crate),
  wirefence/03 and /04 (0.12, 0.22), wickerfence/07 (0.23), factoryfencewire/06 (0.26), railroadbarrier/01 (0.28),
  box/04 (0.28), mine (0.29, a post one pixel wide), conduitbarrel's state 3 (0.14). The highest colour differences
  are thin or open props where few pixels meet: box/03 36.6, wirefence/03 31.3, e_columnclock/04 22.3.
- **Paint.** Guessed share of the summer atlas (texels of faces that look up or sideways no 2003 picture sees):
  min 0.08, 10th 0.42, median 0.62, 90th 0.77, max 0.93 (villagefence/06 0.93, /09 0.92, wickerfence/07 0.88,
  railroadbarrier/01 0.88, debris/04 0.87 head the needs-paint list); winter atlases median 0.57.
- **Damage states** (388): outline IoU at N of the cut model min 0.14, 10th 0.62, median 0.82, 90th 0.92, max
  0.97; against the intact model on the same damaged picture it gains median 0.045, 90th percentile 0.23, at most
  0.38 (the heavy ruins: e_wb/01's state 3 0.719 to 0.856, the church's 0.661 to 0.841, a_h01_1's 0.684 to 0.815);
  7 of 388 lose, by at most 0.036. The lowest: conduitbarrel 3 (0.14), leaders/02 3 (0.32), watchtower 3 (0.32),
  e_stella/02 3 (0.37): towers and posts whose damaged picture is a heap beside the mesh.

### The batch: time and size

One `zig build` a step, outputs cleared first; the times include the step's own compiles (bk-views-fast's in
africa on Windows).

| step | win-home (36 threads) | macOS arm64 (10 cores) |
|---|---|---|
| prepare (`bk-views-side`, the tools and the engine's reader) | 66 s | 47 s |
| full3d-africa (43 objects) | 153 s | 88 s |
| full3d-common (79) | 115 s | 59 s |
| full3d-europe (116) | 229 s | 160 s |
| full3d-ussr (174) | 517 s | 232 s |
| full3d-review | 176 s | 74 s |
| all | 1256 s | 660 s |

The Mac ran in a throwaway `--shared` clone of its checkout with this branch fetched from a bundle (a fresh Zig cache
of its own, so its prepare includes fetching the dependencies), deleted after. Sizes (the same on both, KiB):

| region | models (`zig-out/full3d/models`) | turned packs (`zig-out/remastered`) | side's work and checks (`zig-out/local-test/full3d`) |
|---|---|---|---|
| africa | 498,637 | 157,847 | 1,094,987 |
| common | 606,185 | 134,394 | 739,996 |
| europe | 1,562,886 | 469,204 | 3,798,762 |
| ussr | 2,779,962 | 805,138 | 5,994,662 |
| all | 5,447,734 | 1,566,583 | 11,628,407 |

All of it is build output under `zig-out` (git ignores it). The models are mostly the uncompressed atlases
(`_h.dds` and `.tga`, each a copy, per state); the work folders keep every turn's pictures and the round trip's.

### Tiers (win-home, Windows x64, debug Game)

- `test-bk-views`: pass (with the damage-state test: e_wb/01's state 3 cut model at N 0.856 against its damaged
  picture, the intact model 0.719; its fallen roof no higher than the rubble; no holes; the same bytes; its shadow
  all but a twentieth within the intact one's. The deflated PNG round trip. The re-derived gate).
- `resource-editor-full3d`: pass. e_wb/01's intact model from the default camera and the side, its parts picked
  by name, its damage state 3 (`3.mod`, the transportable variant) lit and unlike the intact one, and the prop
  ukrainewell/01 opened as a second project, lit, `body.roof` picked by name.
- `camera-turn-full3d-game-reads-it` (new): UkraineWell01, Semaphore02 (props, turn k at step k) and E_WB_01 at
  own facing 1 with HP 0.3 (damage state 2, turn facing + step), each alone, rendered by `side` into a scratch
  mod: every rendered turn IoU 0.986 to 1.000, colour 0.00, better than every other turn there; turn 0 (the 2003
  picture) 0.931 and 0.967 for the props' soft-edged sprites and 0.986 / 2.23 for the warehouse's 2003 state 2
  over its rubble, measured as camera-turn-world measures 2003 props (IoU 0.9, colour 8). Pass.
- `camera-turn-game-reads-it`: two changes the full 3D models need. Turn 2 of e_ctownhouse01_2 was required to
  be the 2003 e_ctownhouse01_4 picture for picture; a model draws every turn (decided above), so the match is
  reported (IoU 0.560: e_ctownhouse01 is among the families the review marks for geometry). And the town house's
  turned model reaches the shed at the odd steps (its spire) and the message line and the dark band the interface
  lays over the top of the screen at step 3: each building is shot alone, as facing.xml already was, and the rows
  down to the first the band leaves black are left out of the measure. Every turn 0.994 to 1.000, colour 0.00.
  Pass.
- `camera-turn-village-game-reads-it`, `camera-turn-world-game-reads-it`, `camera-turn-tutorials-game-reads-it`:
  pass.
- Not run here: the other Resource Editor and Map Editor tiers (no editor code changed but `SaveIconFile`, which
  only the one-pixel box reaches), the full sweep (left to the maintainer), Linux (CI). macOS arm64: the `full3d`
  batch above in a throwaway clone (its Game tiers not run there).

### install-all (2026-10-30)

`zig build install-all --release=fast` makes everything the camera turn needs: it now depends on `camera-turn-mod`,
which installs the turns of all 412 objects (`full3d-mod`) and the relit flora and props from cached runs into
`zig-out/remastered/mods/remastered_views`. The maintainer's line on macOS arm64 is

`git pull && zig build install-all --release=fast && BK_MODS_ROOT="$PWD/zig-out/remastered/mods" zig-out/game/macos/arm64/release/Game -autosave -Monitor=2 -fullscreen -mod=remastered_views`

- **Cached by Zig, not by timestamps.** `bk-views side`, `relight` and `model3d` write into the run's own cache
  folder (`addOutputDirectoryArg`) and list every file they read in a make-style dep file (`--deps=<file>`): the
  object's family's Data folders, `shape-ids.json`, `props.json`, `meshes/families.json`, the family's
  `meshes/<id>.json` and shared mesh, `shapes/<family>.json` and `roof-parts/<family>.json`. With bk-views-fast
  (the run's executable) and `zig-out/bin/bk-sprite` as inputs, a run comes again only when one of those changed;
  the steps install from the cache folders, so deleted outputs come back. The engine's reader check takes the turns'
  cache paths as its arguments and comes again exactly when the turns did. A file added to a folder the run read
  (a new damage state) is not seen until another input changes.
- **Dropped from install-all:** the models (`model3d`, 5.2 GiB) and the review PDF stay in `full3d-<region>` and
  `full3d-review`. `side --no-work` keeps its pictures and source maps in a scratch folder it removes (they were
  11 GiB nothing read), and the round trip keeps a variant's scratch only where it differed (6 GiB). The
  building-views batch is not part of it: every inventory variant (194) is one of the 412 full 3D objects.
- **The artifacts' paths.** The first runs used bk-sprite's and bk-views' artifacts as inputs; Zig resolved them at
  times to the copies `install-resource-editor` puts beside ResourceEditor in the staged game, which install-game
  rewrites while the runs go, and 21 to 127 checks drew again at random on each repeat. The runs now name
  `zig-out/bin/bk-sprite` and use bk-views-fast (installed nowhere). A Debug build installs a Debug bk-sprite there,
  so the next release install-all draws everything again once.
- **`BK_MODS_ROOT` and `-mod=remastered_views` stay.** The mod is generated pictures (1.3 GiB on Windows, 1.6 GiB
  on the Mac, `du`) and the install's `mods` folder is the player's and is packaged; a Game that loaded the mod by
  itself would do so for players too.

| | Windows x64 (win-home) | macOS arm64 |
|---|---|---|
| first run | regions one at a time (the 10-minute cap): africa 126 s (with bk-views-fast's compile), common 87 s, europe 201 s, ussr 505 s, then install-all 459 s (relight, the mod) | 1031 s, a fresh `--shared` clone with its own `.zig-cache`, all compiles included |
| repeat, nothing changed | 242 s and 244 s, nothing drawn: 3 min of it is `install-language-mods` (its run has side effects, as before) | 70 s and 71 s, nothing drawn (`--summary all`: no bk-views or round trip run); 1 min is `install-language-mods` |
| `full3d-mod` alone, repeat | 3 s | not run |
| one mesh changed (`meshes/003.json`, a_h01_1) | its family's two objects drawn again, 19 s for full3d-africa | not run |

Proof the Game reads it: every installed pack passes the engine's reader (`bk-views-check` in the round trip) inside
install-all, and `camera-turn-full3d-game-reads-it` passes on Windows (release), with `side` changed as above; it did
not compile on main (its floors were `comptime_float` chosen at run time) and does now. `test-bk-views`,
`test-bk-tools-l10n`, `bk-views-roundtrip` and `bk-views-side` pass on Windows. Not run: the Mac's Game tiers, Linux
(CI), the full sweep (left to the maintainer).

### Left open


- Paint: the median atlas is 62% guessed; the needs-paint list in `full3d-ranked.csv` is the order to paint in
  (props with one small 2003 picture first).
- Meshes: the needs-mesh-fix list, led by thin and open props (boxes, wire and wicker fences, the mine's post)
  whose mesh does not cover their picture, and towers whose damaged picture is a heap beside the mesh.
- Damage: a wall N sees through a fallen roof keeps the height the outline gives it; rubble lying beyond the
  intact outline (the damaged pictures' heaps) has no geometry, its pixels lost at N.
- Size: the models are 5.2 GiB, mostly the uncompressed `_h.dds` and `.tga` of every state; a compressed TGA or
  dropping the `.tga` for states the Resource Editor does not open would halve it, not done (the RE tier reads them).
- The review PDFs of Windows and macOS have the same size and differ in bytes (their CSVs are the same bytes).

## The hand test of 2026-10-30: turning in place, shadows

The maintainer on Windows (main at 78f5fe19c): the full 3D models are a success, but (1) buildings and objects move
when the camera turns, each turn's picture not anchored to the same world point, and (2) a barn at a turned step
casts a dark slab detached from it, offset down and to the right, not its outline from that sun direction.

### Cause 1: the turns were laid on the footprint, not where the 2003 picture stands

- The Game lays every picture's zero cross at the object's place turned (`camera-turn-full3d-game-reads-it`: offset
  0,0 at every step), so a turn stands still only if its pack's zero cross is the same world point as the 2003
  picture's. bk-views laid a model's turns by round 5's `meshZero`: the mesh's ground box moved along the line of
  sight, world (1, -1), onto the footprint's middle, as `footprintZero` lays the blocks (S07). The model already lies
  on the 2003 picture (`mesh.place`), and the 2003 pictures do not stand on their footprint's middle: e_wb/01's
  footprint takes its ramps' rows in front of the barn, so the shift moved every turn of the barn 11 pixels sideways
  at the quarter turns and 5 at the half turn from where step 0 shows it (Rick 16 and 8, e_house02_2 8 and 4,
  e_jettybuilding_4 7 and 3; measured by printing both zero crosses of `side`).
- **Fix (`artAlong`, `zeroAlong`):** a full 3D object's turns are laid where its 2003 picture stands on the ground:
  in each pixel column the lowest opaque pixel is where the object meets the ground there; the median over the
  columns of the render at N against the picture is how far the model stands below the picture, which a move along
  the line of sight takes back (a mesh taller or shorter than its picture stands nearer or farther: Rick's render at
  N stood 6 pixels low). The shifts are now 0 to 2 pixels for the buildings measured and 12 and 6 for Rick. Objects
  without a model keep `footprintZero` (the blocks' fit is free along the line of sight).
- **Tier `camera-turn-full3d-anchor-game-reads-it`** (river3d, objects only): E_WB_01, A_H01_1 (L-shaped),
  E_House02_2 (back wing) and Rick, each alone, its footprint's middle 40 AI units off the screen's middle, shot at
  the four steps. A body standing still in the world ties its drawn extents across the steps: the middles of steps 0
  and 2 (the 2003 picture and the model), the edges of steps 1 and 3, and where the turned model meets the ground in
  front against where the 2003 picture does at step 0 ((R1 + L1) / 2 + B2 - B0 and -(L3 + R3) / 2 + B2 - B0 in
  step-0 pixels, front and back eaves taken alike). Held within 2 pixels.

  | object | anchor before | anchor after | rigid after |
  |---|---|---|---|
  | E_WB_01 | 4.5, 5.5 | -0.5, 0.5 | -0.5, 0.0, 0.0 |
  | A_H01_1 | -2.0, -1.0 | -2.0, -1.0 | -0.5, 0.0, 0.0 |
  | E_House02_2 | 4.5, 5.5 | 0.5, 1.5 | 0.0, 0.0, 0.0 |
  | Rick | -3.5, -2.5 | -1.5, -0.5 | -1.5, 0.0, 0.0 |

### Cause 2: a turn without pictures lit by the world's sun casts its 2003 shadow turned, and props always did

- A building stands at its own facing f (the Map Editor's Q and E) and shows turn f + s at camera step s
  (`DrawnTurn`). `camera-turn-mod` made `1,2,3,1l1,2l2,3l3`: the turns lit by the world's sun only for facing 0.
  At any other facing the Game drew `_r<d>` lit by the camera's light, or at f + s = 4 the 2003 picture itself, and
  laid the 2003 step's shadow turned with the ground, holes and all: the pack keeps a shadow only outside its
  picture (`ComposeSingleObjectPack`), and the fill (`NShadowFill`) closes the hull of the shadow and the zero
  cross, a dark slab the turned picture no longer stands on. The screenshot's barn is E_WB_02's 2003 picture at a
  turned step: the facing case.
- A prop (Rick, every SimpleObject with a model) showed its turn lit by the world's sun but kept the 2003
  artist's shadow turned with the ground (`CMOObject::ApplyCameraTurn`): another shape's shadow, with the fill's
  hull, under the model (IoU against the model's own shadow 0.11 to 0.56).
- **Decision: the shadow is baked with the picture, one pack per (turn, step).** A separate shadow pack laid turned
  cannot be right: the export cuts the shadow under the picture, and the picture lit by the camera's light would
  stay wrong too. So `bk-views side` takes `0l<s>` (turn 0 under the world's sun at step s, rendered from the model:
  the 2003 picture is lit for step 0 and its shadow cannot be laid turned; a folder without a model skips it), and
  `camera-turn-mod` (`full3d-<region>`, `all_lit_turns`) makes every building's twelve `<d>l<s>` with its three
  `_r<d>`. Props keep `1,2,3,1l1,2l2,3l3` (a prop has no facing in the Game: turn s at step s).
- **Engine (`CMOObject::ShowShadow`):** a prop shown by its turn lit by the world's sun casts that pack's shadow, drawn
  as it lies (screen turn 0, no fill); at step 0 or without the turn it casts its own 2003 shadow turned as before.
  The folder shown is saved (chunk 12 of `CMOObject`) and preloaded with the picture. Buildings needed no engine
  change: `LitModelPath` finds `_r0_l<s>` as any other turn.
- **Tier `camera-turn-full3d-shadow-game-reads-it`** (road3d at world 297, 297, away from its road, which is drawn
  over shadows; terrain on): E_WB_01, E_WB_02 at own facing 3 (at step 1 it shows turn 0, the screenshot's case)
  and Rick. A shadow is where the shot with shadows is darker than the ground alone (no objects) by 30, on the ground
  the object's picture leaves in sight (its outline filled, a pixel round it: dark timbers read as the backdrop).
  Held: the shadow equals the shadow of the pack lit by the world's sun for that turn and step laid at the zero cross
  (IoU 0.8 or more, best within a pixel), all of it joined to the picture (0.95), and from the footprint's middle it
  falls within 35 degrees of the world's sun (held where it shows a quarter of its most; a strip along a wall
  leans up to 32 degrees). The IoU against the step-0 shadow turned with the ground is reported.

  | object, step | before: IoU against the lit pack's shadow | after |
  |---|---|---|
  | E_WB_01, 1 / 2 / 3 | 1.000 / 0.986 / 0.990 | 1.000 / 0.986 / 0.990 |
  | E_WB_02 at facing 3, 1 / 2 / 3 | no pictures lit by the world's sun (`02_r0_l1`, `02_r1_l2`, `02_r2_l3`) | 1.000 / 0.998 / 0.983 |
  | Rick, 1 / 2 / 3 | 0.109 / 0.506 / 0.561 | 1.000 / 1.000 / 1.000 |

### Cost

`camera-turn-mod` draws each building's twelve lit turns and three camera-lit ones instead of three and three
(props unchanged). Measured on `full3d-africa` (43 objects, a fresh cache): 150 s, and its turned packs 308,078 KiB
against 157,847 before, about twice; the whole mod grows by about as much as its buildings' share (1.3 GiB to an
estimated 2.3 to 2.6 GiB on Windows). `install-all` draws every object again once: bk-views-fast (an input of every
run) changed, and the buildings' `side` arguments too.

### Tiers (win-home, Windows x64, debug Game)

- `camera-turn-full3d-anchor-game-reads-it` (new): fails on main (E_WB_01 4.5 / 5.5, E_House02_2 4.5 / 5.5, Rick
  -3.5 / -2.5 pixels), passes after; with `-shadow-` 8 min 50 s in one build.
- `camera-turn-full3d-shadow-game-reads-it` (new): fails on main (E_WB_02 at facing 3 has no turns lit by the world's
  sun; Rick's shadow 0.11 / 0.51 / 0.56 against its lit pack's), passes after.
- `camera-turn-full3d-game-reads-it`, `camera-turn-world-game-reads-it`, `test-bk-views`, `bk-views-side`,
  `bk-views-roundtrip`, `full3d-africa`: pass.
- `camera-turn-sun-game-reads-it`: fails, on main as after (E_FrenchShed01 at step 2: 0.283 on main, 0.280 after,
  against the floor 0.35): the shed's model casts its own shadow, the step-0 one is the artist's 2003 shadow. Not
  changed here.
- Not run: the other camera-turn and Map Editor tiers, the full sweep (left to the maintainer), macOS and Linux (CI).

## The maintainer's ruling of 2026-10-31: 78f5fe19c's pictures, 06f35a95d's places, a vehicle's shadow

The pictures the Game showed at 78f5fe19c were right; only where each turned object stood and its shadow were
wrong. 06f35a95d fixed the place but changed the pictures for the shadow (every building's twelve turns lit by the
world's sun, `0l<s>` replacing the 2003 picture), and the village's textures looked wrong.

- **Pictures: back to 78f5fe19c.** `camera-turn-mod` makes `1,2,3,1l1,2l2,3l3` again for every object; `bk-views
  side` no longer takes `0l<s>`. A building at facing f shows at step s the picture 78f5fe19c showed: `_r<f+s>`,
  `_r<s>_l<s>` at facing 0, the 2003 picture where f + s = 4. Proof (`bk-views side` of 78f5fe19c against this one,
  every pack decomposed by one bk-views, aligned on the opaque box, RGBA compared): e_wb/01, e_wb/02, e_house02_2,
  e_house01_1, a_h01_1, rick, dzot/01 and fence_sandbag/01, 48 turn folders, 300 pictures (states, shadows, ground
  pictures), 2,319,647 opaque pixels: 0 differ, every canvas the same (translation 0, 0). Only the zero cross moved,
  by 06f35a95d's `artAlong` (e_wb/01 9 pixels at the quarter turns and 4 at the half turn, Rick 4 and 2, e_house02_2
  8, a_h01_1 1).
- **Place: 06f35a95d's**, unchanged (the zero cross in the pack, not the pixels).
- **Shadow: a vehicle's, precomputed.** `bk-views side` takes `<k>s<s>`: `<variant>_r<k>_s<s>`, shadow packs alone
  (no picture, no ground picture, no icon). The shadow is the full 3D model flattened on the ground along the Game's
  own sun, as `CMeshVisObj::DrawShadow` and SceneDraw.cpp's matShadow flatten a vehicle's mesh (Data/consts.xml
  Scene.SunLight: summer and Africa (1, 1, -2), winter states (1, 1, -3); `sun_summer`, `sun_winter`,
  `model3d.shadowToward`), seen from the turn's camera and cut under the picture the Game shows with it (the turn's
  own silhouette; at turn 0 the 2003 picture's pixels of alpha 128 or more laid at the turn's zero cross). Its density
  is the shadow pass's: the shots measure ground under a sprite shadow at 0.50 of its brightness (median, E_WB_01 and
  E_WB_02 at three steps), as MESH_SHADOW_DENSITY 0.5 darkens under a vehicle. `camera-turn-mod` makes fifteen per
  building (`facing_shadows`: every turn at every step but turn 0 at step 0, the 2003 picture with its artist's
  shadow) and three per prop (`1s1,2s2,3s3`). A variant without a 2003 shadow (a pillbox) has none.
- **Engine.** `NCameraTurn::ShadowModelPath`; `CMOBuilding::GetShadowPath` takes the shadow alone first, laid as it
  lies, whatever picture the turn shows, then the sun-lit pack's, then the step-0 shadow turned with the ground as
  before; `CMOObject` (props) likewise. Preloads follow.
- **Check.** `bk-views-roundtrip` composes a shadow alone back (a one-pixel stand-in picture off the shadow) and
  compares it byte for byte; e_wb/01, e_wb/02, rick and dzot/01's 58 folders pass.
- **The screenshot** is E_WB_02 at own facing 1 at step 3 (its 2003 picture; a shadow falling down and right is the
  world's sun at step 3), not facing 3 at step 1, whose shadow falls behind the barn; `-shadow-` stands it there now.
- **Review** (`camera-turn-full3d-review-a`, `-b`, `-village`; `-Dfull3d-review-before=<checkout>` shoots another
  checkout's Game and bk-views): D:\bk-review\full3d-place-shadow.pdf, 16 objects at their facings and a European
  village at the four steps, 78f5fe19c against this.

### Tiers (win-home, Windows x64, debug Game)

- `camera-turn-full3d-shadow-game-reads-it`: the shadow at each step against the turn's shadow alone, IoU (held
  shadows only: a shadow almost all under its object is a rim sliver, 0.71 for E_WB_02's 2003 picture at a step whose
  sun falls behind it) / joined / degrees off the sun (the Game's sun at turned steps):

  | object, step 0 / 1 / 2 / 3 | IoU | joined | off the sun |
  |---|---|---|---|
  | E_WB_01 | 0.986 / 1.000 / 0.990 / 0.993 | 1.000 each | 32.8 (not held) / 3.0 (not held) / 32.4 / 14.6 |
  | E_WB_02 at facing 1 | 0.996 / 0.907 / 0.996 / 0.987 | 1.000 each | 14.6 / 9.7 (not held) / 32.1 / 18.8 |
  | Rick | 0.884 / 1.000 / 1.000 / 1.000 | 1.000 each | 12.6 / 90.0 (not held, 10 pixels) / 0.9 / 8.2 |

- `camera-turn-full3d-anchor-game-reads-it`: rigid and anchor within 2 pixels (E_WB_01 -0.5 / 0.5, A_H01_1 -2.0 /
  -1.0, E_House02_2 0.5 / 1.5, Rick -1.5 / -0.5), as at 06f35a95d.
- `camera-turn-full3d-game-reads-it`, `test-bk-views`, `bk-views-side`, `bk-views-roundtrip`: pass.
- `full3d-africa`, `-common`, `-europe` passed with the shadows alone of the first cut (nine a building, the world's
  sun of bk-views); with the final fifteen and the Game's sun they were not run again, nor `full3d-ussr`
  (`install-all` draws every object again: bk-views and the side arguments changed).

## Kit views: the buildings' rendered views in the mod (2026-11-12)

The maintainer builds each building as a kit of parts in Blender, outside the repo, and wants to see those models in the
Game before more work goes into them. What the Game takes is their rendered views, not their meshes: this changes the
plan above for the 194 buildings (the mod showed the tracked meshes' renders, a hand model's where there was one) and
leaves the props as they were.

- **Artifact.** `tools/zig/fixtures/bk-views/kit-views/` (tracked, 79 MiB): `index.json` and, per building,
  `views.json` and `<state>_<turn>.png` for three damage states and four quarter turns, 2328 pictures. The format, the
  turn sense and the light are in `tools/blender/README.md`, with how to take a new export.
- **Step.** `bk-views kit <kit-dir> <variant-dir> <turned-dir> <out-dir>` runs once a building, after its `side` run and
  on that run's cache folder, cached the same way (`--deps=`, bk-views-fast and bk-sprite as inputs). It copies what
  `side` wrote, adds the building's own folder (the 2003 one, or the hand model's turn 0) and composes each state's
  picture pack from the kit view with `bk-sprite compose-pack`: turn 0 into `<variant>`, turn j into `<variant>_r<j>`
  and `<variant>_r<j>_l<j>`. `full3d-mod` installs that folder in the mod in place of the turns; `kit-views` names the
  194 alone. `zig-out/remastered/Buildings` keeps the turns as `side` drew them.
- **One canvas a folder.** The first cut replaced only the four files of a picture pack. `bk-views decompose`, and
  with it the round trip and the Resource Editor, refused such a folder: its packs must share one zero cross, and a kit
  view reaches further left of or above its zero cross than the folder's canvas does. So `kit` composes every state of
  the folder again on a canvas grown to hold both, a kit state from its view and a winter state from its own picture,
  each with the shadow and the ground picture the folder held, which compose-pack cuts under the picture it is given.
  The shadows alone (`_r<k>_s<s>`) are copied as they are: they stay cut under the mesh's render.
- **The zero cross outside the picture.** A kit view is cut to its content and its zero cross is a ground point: it
  lies outside the picture in 319 of the 2328, by 27 pixels at most. The canvas is grown to hold it; beyond 64 pixels
  the run fails.
- **What a kit view does not bring.** No winter pictures, no camera-lit pictures and no shadows. `_r<j>` and
  `_r<j>_l<j>` hold the same picture, so a building at its own facing f shows at step s the picture of turn f + s lit
  for facing 0; in winter the Game shows what `side` made; the shadow is the mesh's, or at turn 0 and step 0 the 2003
  one.
- **The mod lays over Data per file** (`CModFileSystem::OpenStream` asks the mod first, then the base), so the
  building's own folder in the mod could hold the picture packs alone; it holds the whole folder, as a hand model's
  does, so that the pack tools and the Resource Editor can open it.
- **Maps and run steps.** `camera-turn-mod` also writes `maps/kit_views_01.xml` to `kit_views_22.xml` into the mod
  (nine buildings each on road3d, and `_damaged` at HP 0.3), and `zig build run-remastered`, `run-remastered-map-editor`
  and `run-remastered-resource-editor` start the Game and the editors with the mod.

### Proof (win-home, Windows x64, debug Game, 2026-11-12)

- **The engine reads every pack.** `bk-views-roundtrip --kit=<kit-dir>` runs inside `full3d-mod` on the seven folders
  of each building: decompose, the engine's reader against it (`bk-views-check`), compose-pack again byte for byte,
  decompose back, and each kit state's decomposed picture against the fixture PNG laid zero on zero, every pixel and
  colour. All 194 pass: 1358 folders, 4074 picture packs. A folder checked against another building's views, or a turn
  `side` drew against its own, fails (tried by hand). ussr/summer/townhouse03_1 ships `2gw.san` and `3gw.san` without
  textures; the check reads a copy of its folder without them.
- **`camera-turn-kit-game-reads-it`** (E_House01_1, which also has a hand model; A_H07_1 at facing 1; E_WB_01 at HP
  0.3): at every step the shot against the fixture picture at its zero cross, IoU 0.992 to 1.000 and colour 0.00 to
  0.35, within a pixel; the picture `side` drew for that turn (the 2003 or hand picture at turn 0) scores IoU 0.674 to
  0.974 and colour 27.8 to 66.5 there, and must fail the floors (0.95, 2.0).
- **`camera-turn-kit-editor-reads-it`**: the Map Editor, opened with a mod of the same three and two of them turned
  with E, draws each one's kit view at colour 0.00 to 0.46; another turn's kit view is 43.4 or more off, the picture
  `side` drew 41.3 or more.
- **`resource-editor-auto-bld`** (frames 439 on, `do=sides_folder`): the Sides window on the mod's E_House01_1 draws
  four cells, four different pictures, each changed against the same cell of the turns `side` drew. It does not compare
  a cell with the fixture; that the packs are the fixtures is the round trip's.
- **`camera-turn-kit-review`** (no checks): the installed mod in the Game on `kit_views_01`, `_08`, `_17` and
  `_08_damaged` at the four steps, whole scene, in `zig-out/review/kit-views`.
- `test-bk-views` (the PNG reader, the fixtures against `views.json` and `Data/Buildings`), `bk-views-roundtrip`,
  `bk-views-side`: pass.

### install-all: time and size

| run | time |
|---|---|
| `install-game install-language-mods install-map-editor install-resource-editor install-elk`, a warm cache from October | 688 s |
| `install-all` after that, bk-views changed: all 412 objects drawn again, the 194 kit runs and every check | 2433 s |
| `install-all` again with only the round trip tool changed: every check again, nothing drawn | 1277 s |

All debug, the default. The mod is 2.5 GiB (`du`): the kit folders hold the buildings' own folders too.

### Left open

- The exports hold stray pixels at the ground line of some turned views (e_house01_1 `1_1.png`: a dotted row left of
  the house); the Game shows them.
- The buildings' shadows alone are cut under the mesh's render, not under the kit view: where the two outlines differ
  a shadow may leave a gap or lie under the picture. (Closed on 2026-11-13: the kit views bring their own shadows,
  below.)
- The Blender models themselves are not in the editors: a `.mod` with a baked texture a state (`bk-map obj2mod`) would
  need the kit's parts joined, unwrapped and baked outside the repo and a place in the mod the Building editor reads.
- Not run: macOS and Linux (CI on push), the release build, the full sweep (left to the maintainer).

## Kit views under every light, with their own shadows (2026-11-13)

The Game's sun now stands at one of four turns, picked as a mission starts
([camera turn](2026-10-26-camera-turn-design.md), "One sun, picked as a mission starts"): a building shows its turn
facing + step under light index step + sun turn, so it needs every turn under every light, and a shadow that falls the
way that light casts. The export of 2026-11-13 brings both, and this replaces "What a kit view does not bring" above
for everything but the winter.

- **Artifact.** Per building `views.json` and, for three damage states, four turns and four light indices, a picture
  `<state>_<turn>_l<light>.png` and the shadow `<state>_<turn>_s<light>.png` its model casts on the ground under that
  light: 96 PNGs a building. `<state>_<turn>_l<turn>.png` is the old export's `<state>_<turn>.png` byte for byte;
  light 0 is the 2003 light. The format is in `tools/blender/README.md`.
- **What `kit` writes.** Light 0 into `<variant>` and `<variant>_r<j>`; light l into `<variant>_r<j>_l<l>`, turn 0 too
  (`_r0_l<l>`); each view's shadow into its picture's pack and alone into `<variant>_r<j>_s<l>` (all but turn 0 at
  light 0, where the Game casts the shadow of `<variant>` itself): 16 picture folders and 15 shadows alone a building.
  `side` is still asked for `1,2,3,1l1,2l2,3l3` and the fifteen shadows alone only: a lit folder it did not draw starts
  as a copy of the turn's own folder (1.xml, ground and winter pictures, icon and name) and a shadow alone it did not
  draw as the turn's 1.xml, so no mesh render is made to be thrown away. A model that shades no ground under a light
  has no shadow pack there; a state the 2003 variant had no shadow for (a pillbox) now has the kit model's.
- **One canvas a folder, the shadow on it.** A shadow reaches further from the zero cross than its picture; the
  folder's canvas is grown to hold both (`kitCanvas`), and every pack of the folder is composed again on it, the
  shadows alone too (a winter shadow from its own picture, with a stand-in pixel for the picture compose-pack wants).
  compose-pack keeps a shadow outside its picture only, so the pack holds the view's shadow cut under the view's
  picture: the picture the Game shows with it.
- **The round trip** (`bk-views-roundtrip --kit=`) runs on all 31 folders of a building: the engine's reader,
  compose-pack again byte for byte, each kit state's decomposed picture against `<state>_<turn>_l<light>.png` pixel for
  pixel, and its decomposed shadow against `<state>_<turn>_s<light>.png` outside that picture, pixel for pixel (a shadow
  that lies all under its picture keeps the one pixel keepShadow leaves).
- **Winter.** There were no kit views of a winter (changed on 2026-12-07 for the first ten buildings, "Winter kit
  views" below). The winter packs of a folder without them are what `side` made: in `_r<j>_l<j>` lit for light j,
  everywhere else for the 2003 light, with the mesh's shadows (right under every light). A winter map under a turned
  sun therefore shows such buildings lit from the screen's left at most steps.
- **Props.** `side` draws a prop's three turns under each of the three lights (`1l1` to `3l3`) and those turns' shadows
  alone under each of the four (`1s0` to `3s3`), where it drew `1l1,2l2,3l3` and `1s1,2s2,3s3`: a prop has no kit
  views, and under a turned sun it shows turn s under light s + t. Turn 0's shadows alone (`0s1` to `0s3`) are not
  made for props: `side` cannot compose ussr/summer/villagefence/09's at light 1 (the shadow falls behind the 2003
  picture and bk-sprite packs no picture of it), and the Game lays a turned shadow there instead.

## Winter kit views (2026-12-07, pilot)

The maintainer played the first USSR mission (`Data/Maps/USSR/Finland/intro_ussr.bzm`, a winter map) with Remastered
on and turned the camera: "The bunker does not look natural", "The depot doesn't look right either", "The roof is
wrong." Cause: "Winter" above. A turned building in winter was its 2003 winter picture laid on the block mesh.

- **Artifact.** A building's `views.json` may hold the states `1w`, `2w`, `3w` beside `1`, `2`, `3`, all three or
  none, each with its sixteen pictures `<n>w_<turn>_l<light>.png` and sixteen shadows `<n>w_<turn>_s<light>.png`, in
  the summer states' format. The pilot holds them for ten buildings, the kinds the maintainer named on that mission:
  `ussr/summer/house12`, `railroadlittlehouse`, `wb/01`, `wb/02`, `wt/01`, `wt/02` and the pillbox
  `common/summer/dot/01` to `04` (960 PNGs, 14 MB). No summer file changed: of the 18819 files of the kit views the
  ten `views.json` differ, by added lines only.
- **How a winter view is made** (outside the repo, the maintainer's pipeline folder `winter_20261207`; the method is in
  `tools/blender/README.md`). The building's kit model of each state, as it is, with snow, frost and the winter tone
  put on at render time, all measured off the page's own 2003 winter picture at turn 0 against its summer picture:
  per kind of face (level tops, each side's slopes, ground at the foot) the share of snow, its lean along the height
  and the size of its patches; the snow's tone; the tone of what lies bare. A side the 2003 picture does not show
  takes the mean of the sides it shows. No pixel of a picture is laid on a model. Shadows fall under the winter sun
  (1, 1, -3). The ground at the foot stays out of the Game's views, as in summer.
- **What `kit` does with them.** Nothing new but the names: a state of views.json is a number, `w` after it for its
  winter (`kitState`), and is laid into the pack of that name and its shadow pack (`1w`, `1ws`) in the same sixteen
  picture folders and fifteen shadows alone. A winter state the views do not hold is composed again from its own
  picture, as before. `build.zig` is unchanged: it hands `kit` the building's fixture folder.
- **Checks.** `test-bk-views` holds the fixtures to it: winter states only where `Data/Buildings/<path>/<n>w.san`
  exists, all three or none, every picture and shadow present at the size views.json states.
  `bk-views-roundtrip --kit=` reads every state of views.json, so a winter pack goes through the engine's reader,
  compose-pack again byte for byte, and pixel for pixel against its fixture picture and shadow, as a summer one.
- **Figures.** The pipeline's gate (`gate.py`, the summer rollout's: outline IoU at least 0.90, mean colour within 12,
  light and dark tenth within 20, fine contrast 0.80 to 1.25 of the picture's, at most 1 % of the picture uncovered)
  on the winter render at turn 0 under light 0 against the 2003 winter picture, beside the summer model against the
  summer picture:

| page | state | winter view against the 2003 winter picture | summer model against the 2003 summer picture |
|---|---|---|---|
| 147 | intact | outline 0.964, missing 2.46 %, colour 5.8, tones 12, rough 0.68 (outside: rough, missing) | outline 0.987, missing 0.00 %, colour 3.9, tones 10, rough 0.74 (outside: rough) |
| 147 | damaged | outline 0.947, missing 0.09 %, colour 3.4, tones 9, rough 0.83 | outline 0.947, missing 0.09 %, colour 6.3, tones 11, rough 0.83 |
| 147 | destroyed | outline 0.916, missing 0.12 %, colour 3.6, tones 18, rough 0.83 | outline 0.916, missing 0.12 %, colour 5.3, tones 11, rough 0.84 |
| 159 | intact | outline 0.940, missing 5.70 %, colour 21.8, tones 17, rough 0.84 (outside: colour, missing) | outline 0.988, missing 0.30 %, colour 5.7, tones 41, rough 0.85 (outside: tones) |
| 159 | damaged | outline 0.937, missing 0.13 %, colour 5.0, tones 1, rough 0.89 | outline 0.937, missing 0.13 %, colour 6.7, tones 12, rough 0.82 |
| 159 | destroyed | outline 0.948, missing 0.33 %, colour 11.4, tones 4, rough 0.91 | outline 0.948, missing 0.33 %, colour 1.1, tones 14, rough 0.88 |
| 191 | intact | outline 0.967, missing 2.97 %, colour 10.2, tones 23, rough 0.91 (outside: tones, missing) | outline 0.989, missing 0.18 %, colour 2.7, tones 6, rough 0.89 |
| 191 | damaged | outline 0.987, missing 0.30 %, colour 3.0, tones 4, rough 0.75 (outside: rough) | outline 0.987, missing 0.30 %, colour 5.3, tones 12, rough 0.74 (outside: rough) |
| 191 | destroyed | outline 0.969, missing 0.24 %, colour 4.5, tones 11, rough 0.99 | outline 0.969, missing 0.24 %, colour 5.0, tones 9, rough 0.94 |
| 192 | intact | outline 0.977, missing 0.20 %, colour 5.2, tones 24, rough 0.89 (outside: tones) | outline 0.990, missing 0.21 %, colour 2.4, tones 7, rough 0.79 (outside: rough) |
| 192 | damaged | outline 0.980, missing 0.08 %, colour 10.7, tones 15, rough 0.85 | outline 0.980, missing 0.08 %, colour 6.3, tones 15, rough 0.84 |
| 192 | destroyed | outline 0.967, missing 0.25 %, colour 8.6, tones 4, rough 0.94 | outline 0.967, missing 0.25 %, colour 3.1, tones 9, rough 0.87 |
| 193 | intact | outline 0.974, missing 0.54 %, colour 8.0, tones 36, rough 0.62 (outside: tones, rough) | outline 0.985, missing 0.16 %, colour 2.4, tones 7, rough 0.76 (outside: rough) |
| 193 | damaged | outline 0.974, missing 0.54 %, colour 8.0, tones 36, rough 0.62 (outside: tones, rough) | outline 0.985, missing 0.16 %, colour 2.4, tones 7, rough 0.76 (outside: rough) |
| 193 | destroyed | outline 0.890, missing 0.13 %, colour 15.1, tones 19, rough 0.85 (outside: outline, colour) | outline 0.890, missing 0.13 %, colour 8.1, tones 14, rough 0.81 (outside: outline) |
| 194 | intact | outline 0.954, missing 2.00 %, colour 10.5, tones 42, rough 0.57 (outside: tones, rough, missing) | outline 0.976, missing 0.08 %, colour 4.4, tones 9, rough 0.71 (outside: rough) |
| 194 | damaged | outline 0.954, missing 2.00 %, colour 10.5, tones 42, rough 0.57 (outside: tones, rough, missing) | outline 0.976, missing 0.08 %, colour 4.4, tones 9, rough 0.71 (outside: rough) |
| 194 | destroyed | outline 0.883, missing 0.59 %, colour 15.7, tones 16, rough 0.87 (outside: outline, colour) | outline 0.883, missing 0.59 %, colour 5.3, tones 8, rough 0.84 (outside: outline) |
| 23 | intact | outline 0.860, missing 6.95 %, colour 11.7, tones 19, rough 0.60 (outside: outline, rough, missing) | outline 0.909, missing 6.44 %, colour 7.5, tones 10, rough 0.66 (outside: rough, missing) |
| 23 | damaged | outline 0.813, missing 15.91 %, colour 23.4, tones 45, rough 0.71 (outside: outline, colour, tones, rough, missing) | outline 0.892, missing 9.22 %, colour 6.4, tones 9, rough 0.62 (outside: outline, rough, missing) |
| 23 | destroyed | outline 0.853, missing 10.92 %, colour 14.3, tones 12, rough 0.84 (outside: outline, colour, missing) | outline 0.892, missing 3.16 %, colour 3.0, tones 8, rough 0.61 (outside: outline, rough, missing) |
| 24 | intact | outline 0.768, missing 14.73 %, colour 3.4, tones 9, rough 0.49 (outside: outline, rough, missing) | outline 0.741, missing 15.06 %, colour 2.2, tones 5, rough 0.79 (outside: outline, rough, missing) |
| 24 | damaged | outline 0.754, missing 21.86 %, colour 15.5, tones 6, rough 0.79 (outside: outline, colour, rough, missing) | outline 0.755, missing 14.24 %, colour 7.3, tones 8, rough 0.68 (outside: outline, rough, missing) |
| 24 | destroyed | outline 0.796, missing 15.52 %, colour 11.0, tones 9, rough 0.99 (outside: outline, missing) | outline 0.772, missing 8.26 %, colour 3.3, tones 10, rough 0.72 (outside: outline, rough, missing) |
| 25 | intact | outline 0.817, missing 12.64 %, colour 2.5, tones 26, rough 0.52 (outside: outline, tones, rough, missing) | outline 0.842, missing 9.40 %, colour 3.0, tones 3, rough 0.70 (outside: outline, rough, missing) |
| 25 | damaged | outline 0.768, missing 22.07 %, colour 12.1, tones 2, rough 0.69 (outside: outline, colour, rough, missing) | outline 0.848, missing 8.13 %, colour 1.3, tones 11, rough 0.64 (outside: outline, rough, missing) |
| 25 | destroyed | outline 0.808, missing 16.44 %, colour 17.0, tones 5, rough 0.87 (outside: outline, colour, missing) | outline 0.834, missing 4.77 %, colour 1.4, tones 7, rough 0.64 (outside: outline, rough, missing) |
| 26 | intact | outline 0.838, missing 14.93 %, colour 2.6, tones 10, rough 0.62 (outside: outline, rough, missing) | outline 0.883, missing 9.53 %, colour 2.9, tones 6, rough 0.67 (outside: outline, rough, missing) |
| 26 | damaged | outline 0.751, missing 24.83 %, colour 14.3, tones 20, rough 0.76 (outside: outline, colour, rough, missing) | outline 0.876, missing 8.95 %, colour 3.3, tones 12, rough 0.62 (outside: outline, rough, missing) |
| 26 | destroyed | outline 0.845, missing 13.72 %, colour 9.8, tones 6, rough 0.85 (outside: outline, missing) | outline 0.862, missing 2.16 %, colour 2.9, tones 8, rough 0.61 (outside: outline, rough, missing) |

- **Outside the limits, and why.**
  - Uncovered ("missing") on the intact states: the winter pictures paint snow on the ground around the foot,
    outside the summer picture (2 to 6 % of the picture's pixels on the houses, 7 to 21 % on the pillbox). The models
    have no ground, and none goes into the Game's views: the snow around a building is the map's.
  - The pillbox (pages 23 to 26): one model for four pages, outside the outline limit in summer too. Its 2003 winter
    pictures are other paintings than the summer ones (a log-lined pit in a snow mound, correlation 0.09 to 0.76
    where no snow lies); the model is the summer pillbox under snow.
  - `railroadlittlehouse` intact (colour 21.8): its winter picture is another painting too (other door, window,
    grey-green plaster; correlation 0.65). The roof takes the picture's snow; the walls stay the summer's. It needs a
    winter texture of its own.
  - `wt/01`, `wt/02` (tones): the picture asks for more than twice the summer's light in blue; the lights are held
    at 2.0, above which the pillbox's concrete went white.
  - Fine contrast ("rough"): the 2003 pictures are dithered, rendered snow is smooth.
- **In the Game.** The mod with the ten laid (`zig build kit-views`), the installed Game on `intro_ussr` at WT_01,
  DOT_01, RusHouse12, RailroadLittleHouse and WB_02, camera steps 0 to 3 under sun turns 0 and 2, before and after:
  each shot without shadows and units is searched for the building's sixteen winter views and for its 2003 winter
  picture (likeness of the picture and the shot over the picture's pixels, 1 = the same but for the map's light). After,
  the best match is the view of turn = step under light = step + sun turn in 34 of 40 shots: 29 at 0.990 to 1.000, where
  nothing stands before the building, four at 0.960 to 0.975 behind a tree, one at 0.924 (the house among its firs);
  not found in six (the house in five, one pillbox shot). Before, step 0 is the 2003 picture (0.999; the house 0.92
  and 0.94) and no kit view comes above 0.984 at any step. `kit-views` alone
  installs no `mod.xml`: a mod folder made by it alone is not taken by the Game (seen: "no pictures of ..._r1", the
  2003 picture at every step), so the shots used the main checkout's mod with the ten buildings' folders laid over
  it. The Game was started with `-remastered=on`; turned on after the mission starts, the sun stays at turn 0.
- **Rollout.** 94 buildings have winter pictures (100 have states 1 to 3 only). Of the 84 not in the pilot the same
  measure finds 69 whose winter pictures are the summer ones painted over on the same grid: the pass takes those as
  they are, about ten minutes of rendering a page on win-home with three at a time. Fifteen need work of their own:
  the other pillboxes and bunkers (`dot_h/01` to `04`, `dzot/01` to `04`: winter pictures of other outlines or other
  paintings), `conduitbarrel` (other outline), `watchtower`, `watertanklittle`, `barracks_2`, `chimneystalkbig`,
  `chimneystalklittle`, `housebig` (other paintings, correlation 0.37 to 0.85). The list with its figures is
  `rollout.json` in the pipeline folder.
- **Left open.** The 109 props with a `1w` (fences, trees, stalls) have no kit views of a winter; a fir's winter
  shadow and the tents are the second agent's part of the same review. Not run: macOS and Linux (CI on push), the
  release build, the Map Editor and the Resource Editor on a winter state, the full sweep (left to the maintainer).

## Winter kit views, second round: the ground's light and the ground's snow (2026-12-07)

The maintainer judged the pilot in the Game (`intro_ussr`, Remastered on, camera turned): the bunker "now good, but
the snow cover is still differing from the patches around", "the shadows make the bunker slit too dark"; the house
"the shadows are making the colors too dark"; "The same is true for the cliffs in the shadows, they should be a
little lighter"; "The logs behind look a little unnatural."

- **Measured first** (the installed Game on that map at nine places, four camera steps, sun turn 0, on a mod that
  holds the pilot's ten winter kit buildings; shots as shown and without shadows and units). The Game lays no shadow
  of its own on these pictures: of a building's wall pixels none is darker in the shot as shown than nine tenths of
  the shot without shadows. What is dark is dark in the rendered view. The Game shows a picture at 0.56 of its
  colours on this map and the snow ground at about 0.512 of its tiles: snow that is to
  meet the ground is 211, 218, 220 in a picture (the tiles' mean without their tufts of grass, which the eye
  takes for the ground's snow; with the tufts in the mean, 202, 209, 207, the bunker's snow lay 9 under the ground
  beside it). The house of the maintainer's picture is the railway hut
  (`railroadlittlehouse`, by the bridge), not `house12`. Its 2003 winter picture has the lit wall at 138 and the
  shadowed one at 92 (sRGB value of the linear mean luminance); the kit view under the 2003 light had 181 and 82, and
  65 and 78 for the two walls under light 3.
- **The ground's light.** A face the sun does not reach had the sky (0.1) and the fill (0.51) alone. Three lamps
  without shadows now shine up from below the horizon, from opposite the sun's ground direction (straight and 45
  degrees to either side, shares 0.3, 0.35, 0.35), in the ground's tone: 0.6 of the sun's strength over snow (the
  winter buildings and the winter ravines), 0.2 over grass (the summer ravines and the coast cliffs). The light stays
  fixed in the world as the sun does. A lit face hardly changes; a shadowed one takes what the ground throws back.
  Pipeline: `ground_bounce.py` in `winter_20261207`, used by `winter_bl.py` and by the cliffs' `cliff_suns.py`
  (`CLIFF_GROUND=snow|grass|none`).
- **The snow is the ground's.** Until this round the snow's colour was fitted to each page's 2003 winter picture; in
  the Game the bunker's snow then lay 9 lighter than the ground at step 0 and 14 darker at step 3, the hut's roof 18
  to 24 lighter in the sun and 30 to 37 darker out of it. Now (a) level snow in the sun renders as 211, 218, 220 on
  every page (a level square beside the model, fitted in three rounds); (b) its grain is the Game's own snow tiles
  laid at the terrain's size, without their tufts of grass (which showed as green flecks on the first try); (c) 0.7 of
  that tone is the snow's own under any light, the lights give the rest: the Game lights its ground flat, and with
  the lights alone a mound's far side stayed 13 to 26 under the ground in the Game's shots, with a share of one
  half about ten.
- **What changed in the repository.** Pictures only: the 480 winter pictures of the ten buildings
  (`<n>w_<turn>_l<light>.png`), the 80 of the five winter ravines, the 240 of the fifteen summer ravines and the
  272 of the seventeen coast cliffs (`1_<turn>_l<light>.png`). No shadow, twin or `views.json` changed, no summer
  picture of a building, and no code of the Game or of `bk-views`.
- **Figures in the pictures** (sRGB value of the linear mean luminance of the pixels that are no snow):

| what | before | after | 2003 picture |
|---|---|---|---|
| railway hut, shadowed wall under the 2003 light | 82 | 98 | 92 |
| railway hut, the two walls under light 3 | 65, 78 | 83, 104 | |
| railway hut, lit walls (lights 0, 1, 2) | 181, 209, 150 | 182, 209, 153 | 138 |
| `wb/01` shadowed wall | 73 | 91 | 77 |
| `wb/02` shadowed wall | 63 | 80 | 79 |
| winter ravine Big 02, bare face at steps 0 to 3 | 89, 119, 88, 84 | 93, 119, 95, 91 | 113 (darkest quarter 70) |
| winter ravine Big 06, bare face at steps 0 to 3 | 90, 107, 79, 83 | 95, 109, 90, 94 | 116 (69) |
| summer ravine 12, 28, shadowed views | 69, 58 | 72, 61 | |
| coast 28, shadowed views | 66, 69 | 70, 74 | |
| coast 28, sunlit views | 122, 127 | 122, 127 | |

  The darkest light's mean colour over the lightest's, the least per building over its winter states and turns: 0.50
  to 0.65 before, 0.68 to 0.85 after. `test-bk-views` holds the winter fixtures to a floor of 0.55 ("a winter kit
  view under the light that leaves it most in the shade keeps over half of its brightness under the lightest").
- **In the Game** (same tour before and after, the changed buildings and ravines laid over the mod by `bk-views kit`
  alone; measured in the shot without shadows; a building's view is found in the shot with likeness 0.99 to 1.00 but
  for `house12`, which stands among firs, 0.90 to 0.97, whose figures are left out):

| what | step 0 | step 1 | step 2 | step 3 |
|---|---|---|---|---|
| pillbox, walls and bare parts | 49 -> 50 | 69 -> 68 | 45 -> 52 | 46 -> 47 |
| pillbox, their darkest quarter (the slit wall's shade) | 20 -> 34 | 36 -> 38 | 24 -> 32 | 24 -> 36 |
| pillbox, snow against the ground beside it (red) | +10 -> -4 | +15 -> +1 | +10 -> -6 | +3 -> -11 |
| railway hut, walls | 73 -> 75 | 87 -> 87 | 63 -> 69 | 44 -> 54 |
| railway hut, their darkest quarter | 31 -> 37 | 48 -> 48 | 34 -> 40 | 29 -> 35 |
| railway hut, roof snow against the ground | +29 -> +15 | +39 -> +25 | -38 -> -10 | -34 -> -6 |
| `wb/02`, walls | 59 -> 63 | 80 -> 82 | 71 -> 75 | 45 -> 53 |
| `wb/02`, snow against the ground | -10 -> +4 | -9 -> -4 | -9 -> -4 | -13 -> +1 |
| `wt/01`, walls and bare parts | 53 -> 55 | 58 -> 59 | 47 -> 50 | 43 -> 46 |

  The ground beside the hut at steps 0 and 1 is the trodden snow of the road (90 to 100, the open snow 112 to 121),
  which is why its roof stays above it there. `wt/01` is a heap of crates and barrels with little snow: its pale
  pixels are dusted wood, 26 to 35 under the ground before and after, and no figure of snow is given for it.

  The snow's figure is the median of the picture's pale pixels that are not warm, against the median of the snow
  ground in a ring of 8 to 40 pixels around the building.
- **The bunker's slit wall** is part of "walls and bare parts" above; its darkest quarter is the row to read.
- **The logs behind the bunker** are `Objects/SimpleObjects/Common/Summer/Debris/07`, a prop of its own placed
  beside the pillbox, no part of its picture. It has no model: turned, the Game shows the 2003 picture laid on a
  block of its outline (`bk-views side`), so the logs' round ends and the gaps between them are paint on flat sides.
  Not changed in this round; it needs a model of its own, as Debris 05 and 06 got.
- **Not looked at:** the summer ravines and the coast cliffs in the Game (their pictures were measured, no summer map
  was toured); a turned sun (tours under sun turn 0 only); the damaged and destroyed winter states in the Game (their
  pictures are rendered by the same rule and measured by the test); the remaining 84 buildings with winter pictures,
  which have no winter views yet; macOS and Linux.

## Summer kit views: the far side's light (2026-12-08)

The audit of 2026-12-07 (catalogue rows 12 and 16) measured what the maintainer had said of the winter views on the
summer ones too: the turned kit views are darker than the object's 2003 picture, mostly on their shadowed sides, some
with a third to a half of their pixels near black (CIELAB L under 12).

- **Found.** The ground's light of the second winter round is 0.2 (grass) and 0.6 (snow) as a lamp's strength, beside
  a sun of 4.3 to 7: 3 to 5 % of the sun over grass, not "0.2 of the sun's strength" as the section above words it.
  Alone it lifts a summer house by 1 to 3 L. What is dark in a summer view are the roof slopes and walls the 2003
  picture does not show: the sun does not reach them, most models carry no fill lamp, their sky is 0.09 to 0.1, and no
  light from below reaches a roof slope. The view the 2003 picture shows (turn 0 under light 0) was fitted to it,
  its shaded wall included, and is approved.
- **The summer light**, two parts, both without shadows and fixed in the world with the sun: (1) the ground's lamps,
  grass 0.2 and sand 0.45 under `africa/*` in the sand tiles' tone (1, 0.90, 0.56); the ground alone as the Game
  shows it has the linear luminance 0.168 on snow, 0.038 to 0.049 on grass, 0.127 on sand, which on the line through
  snow 0.6 and grass 0.2 gives 0.47, the tiles themselves 0.53, taken 0.45; `common/*` stands on every region's maps
  and takes grass. (2) The far side's light: one lamp 10 degrees over the horizon, 0.10 of the model's own sun, in
  the model's sky colour, from opposite the sun's ground direction, turned as far as needed that no wall the 2003
  camera sees looks to it (for the usual sun from the south-west it comes from due north).
- **Target.** Not "equal to 2003": a far wall comes to about 0.45 of the sunlit wall's value, where the 2003 pictures
  paint a shaded wall at about 0.67 of the lit one. The far side reads as shade with its tiles and stones seen; the
  wall the 2003 picture itself shows in shade keeps its fitted look and is the darkest wall a building has.
- **What changed in the repository.** Pictures only, 5920: the intact summer state of all 194 buildings, the damaged
  and destroyed states of 79 of them (the other 115 buildings' states 2 and 3 are rebuilt in the same round by
  another package and rendered there with the same light), and the 18 kit props of `kit-objects` that had no ground
  light (six market stalls, the eight African mounts, debris 05 and 06, the two scarecrows). No shadow, twin,
  `views.json` or winter picture changed, no ravine or coast cliff, and no code of the Game or of `bk-views`.
- **Figures in the pictures** (the audit's measures over the 370 changed objects and states, each the worst of its
  sixteen views against the 2003 picture):

| measure | median | worst | count past a mark |
|---|---|---|---|
| mean lightness against 2003 (L) | -12.0 -> -7.8 | -33.3 -> -31.4 | under -20: 40 -> 9 |
| shadowed part against 2003 (L) | -6.5 -> -3.1 | -27.9 -> -24.0 | under -20: 8 -> 3 |
| share of near-black pixels over 2003's | 0.08 -> 0.01 | 0.51 -> 0.33 | over 0.2: 77 -> 13 |

  The view of the 2003 picture (turn 0, light 0) moved by +0.35 L on its lit part (at most +1.2), +1.45 L on its
  shadowed part (at most +5.9, the open market stall `a_counter_01/01`, whose inside the sand lights) and +0.9 L as
  a whole. The darkest light's mean colour over the lightest's, the least of a building's intact turns: 0.23 to
  0.39 as the lowest, median 0.60 to 0.68; `test-bk-views` holds the intact views to a floor of 0.36.
  What stays dark is dark by its shape or paint: `leaders/01` is one flat wall, seen from behind it has no lit face
  (-33 -> -31 as a whole, its far face 25 -> 34 L); the stalls `a_counter_05/*` show a dark wooden back under
  their awning; the tent `a_wt/02` shows a dark block under its far side, a part of the model and no matter of
  the light. Lifted but still dark: the far roof slopes of `e_house03_2` and its like (dark tiles; near-black
  share of the two far views 0.70 and 0.72 -> 0.54), which a tenth of the sun does not take out of the dark; a
  larger share for roof slopes is the next step if the maintainer finds them too dark in the Game.
- **In the Game** (tutorial 2, Kharkov 43, Kursk and tutorial 5; ten places, four camera steps, sun turn 0;
  before on the installed mod, after on a copy with the 67 changed buildings and props in sight laid over it; the
  object's mean lightness in the shot without shadows and units, objects found with likeness 0.9 in both):

| map | step 0 | step 1 | step 2 | step 3 |
|---|---|---|---|---|
| tutorial 2 (Europe) | 22.3 -> 22.8 | 26.6 -> 26.8 | 17.3 -> 19.5 | 15.9 -> 18.3 |
| Kharkov 43 (USSR) | 25.3 -> 25.8 | 25.4 -> 25.7 | 20.2 -> 21.6 | 18.2 -> 20.3 |
| Kursk (USSR) | 20.2 -> 20.6 | 24.6 -> 24.8 | 17.7 -> 19.5 | 14.9 -> 16.9 |
| tutorial 5 (Africa) | 38.4 -> 39.2 | 46.0 -> 46.5 | 35.3 -> 38.3 | 31.7 -> 34.3 |

  Steps 0 and 1 show the sunlit sides (+0.2 to +0.8), steps 2 and 3 the far sides (+1.4 to +3.0). Single objects at
  steps 2 or 3: `E_House03_2` 3.6 -> 6.4 and 5.1 -> 7.6, `E_House03_4` 7.4 -> 12.0, `E_Stella_01` 12.1 -> 17.3,
  `Cistern01` 15.0 -> 17.6, `UkraineHouse01` 14.3 -> 17.8. The 532 objects whose pictures did not change moved by
  0.01 L between the two tours.
- **Not done, and why.** The ravines and coast cliffs keep the light of the winter round (`ravine/34` ranks dark for
  one backlit face at turn 0 under light 2; they have a sky of 0.3 of their own and are another package's work in
  this round). Winter views are not touched: winter `ravine/big/04` ranks dark by its composition (the 2003 picture
  is over half snow, the kit view a tenth to a third; its lit part matches, 81 to 93 against 89), winter
  `railroadlittlehouse` at light 3, where the camera sees only faces turned from the sun; the far side's light
  would lift both and is recommended for the next winter render.
- **Not looked at:** a turned sun in the Game (tours under sun turn 0 only); damaged and destroyed states in the
  Game; winter maps (Stalingrad was toured, but shows winter states, which this round does not change); the release
  build, the editors, the full sweep (left to the maintainer); macOS and Linux.


## Winter kit views for every building (2026-12-08 and 2026-12-09, the audit's rows 14 and 15)

The audit of 2026-12-07 listed 252 winter states of 84 buildings whose turned views were still the 2003 winter
picture projected on a block (`projected_turns.csv`, group `buildings`). All 94 buildings with a 2003 winter picture
now hold winter kit views of every state the picture exists for (282 states, 4512 pictures and their shadows): the
summer kit model as it is under the snow of its own 2003 winter picture, by the pass of the pilot. The audit's list
for buildings, taken again over the fixtures, is empty. The ten buildings of pull requests 28 and 30 are made again
with the snow of the turned sides, the far side's light and the grade below; their levels are as they were judged.

- **The snow of the turned sides** (the two leftovers of pull request 30 on `intro_ussr`: the pillbox's snow 11 under
  the ground at camera step 3, the hut's roof against the ground at steps 0 and 1). Cause: a face of snow the sun does
  not reach kept the snow's own glow alone, 0.7 of the ground's tone; the ground's lamps shine up from below the
  horizon and miss a face that looks up (a mound's far side, a roof's far slope). Such a face now gets, without
  shadow, 0.8 of level snow's lit share times what the sun's angle takes from it against a level face (a term of the
  snow's own surface, turned with the sun). In the pictures, by each view's own snow mask against 218 of the ground:
  the pillbox at step 3 202 -> 212, the hut at steps 2 and 3 199 -> 214. Over all 94 buildings: 384 views of a state
  and camera step with 300 pixels of snow and more lie at a median of +0.7 off the ground's tone (5th to 95th
  hundredth -3.2 to +6.3); two lie beyond 9 (`house01` 1w at steps 0 and 1, +11: its 2003 picture's roof is the
  lightest of the houses and the fit follows it). The hut's roof at steps 0 and 1 was the measure's ground, not the
  roof: the ring round the hut lies on the trodden road and the rails there (100, 107, 104 and 90, 93, 85 in the
  Game against 119, 123, 124 of open snow); the roof's snow, 115, 119, 124, was on the open snow's tone already.
- **Rime.** A thing that is mostly standing faces (over half of the seen model) and pale all over in its winter
  picture (0.4 of those faces and more) gets that share of a matte white coat on its standing faces: the water crane
  `conduitbarrel` alone (0.63 and 0.57). With "0.3 of the seen model" the rule also took two of the four stub tracks'
  sand heaps (0.34 and 0.37), which showed as pale flat sides in the Game on Stalingrad (found by the audit's
  `game_tone` and the `terra` package); at one half no stub track has it (0.23 to 0.37).
- **Grey pictures.** The damaged and destroyed pictures of the four concrete bunkers `dot_h` are without colour all
  over (every opaque pixel; no other winter picture is over 0.96). There want of colour tells no snow: snow is what
  is as light as snow (a grey of 185 and more), the lights take one tone (the winter picture's luminance over the
  summer picture's, at most twice), and the exported views are drained to the picture's chroma.
- **The picture's chroma.** Every state's exported views keep the share of their colour that the winter picture has
  of the summer picture's off the snow (CIELAB chroma, means; at most all of it): 0.96 at the median, 0.74 for the
  lowest tenth, 0.62 for the watchtower's bleached timber, 0.13 and 0.00 for the grey ruins. A threshold was tried
  first (drained under 0.65 only) and split a family: `dot_h/02` at 0.62 was drained and `dot_h/01` at 0.65 kept all
  its colour. Under 0.65 a line per channel no longer fits and the lights take one tone, as for the grey pictures.
- **A sliver of a slope.** A kind of slope the 2003 view shows only a sliver of (under a fifth of the pixels of the
  slope kind it shows best: a roof's far side seen at its eaves) follows the kinds it shows well; read by itself the
  church's far roof came out nearly bare.
- **The far side's light**, as the summer views have it since pull request 32: one lamp without shadow, ten degrees
  over the horizon, 0.10 of the model's sun, from where the 2003 camera never looks. Tried first on three of the
  judged buildings (pillbox, railway hut, `wb/01`): the 2003 view moves by 0.06 to 0.13 L, the views of the far
  sides rise by 0.6, 3.5 and 2.4 L at most (their darkest quarter by 1.3, 4.3 and 4.0), the snow by 0.7 at most.
  All 282 states were rendered again with it.
- **The grade** (2026-12-09; the maintainer in the Game on Stalingrad, with pull requests 28 to 33: "Models look
  good brightness is fine, but we need stonger colours. I am not sure if we need more contrast or gamma. Orient
  yourself at the railways."). Measured first, 282 states at the 2003 view and light against their 2003 winter
  pictures, where no snow lies (CIELAB, medians): the views held 0.82 of the pictures' chroma, by band of lightness
  0.57 under L 35, 0.72 from 35 to 55, 0.88 from 55 to 75 and 0.95 above; 0.81 of their spread of L and 0.76 of
  their step of L to the next pixel. The fifth hundredth of L stood at 24.6 against the pictures' 12.6, the
  twenty-fifth at 35.2 against 27.9, the median 1.9 over, the ninety-fifth 2.4 under. So it is not gamma: the light
  end and the middle sit where the pictures' do, the darks are lifted and grey. The cause is in the lights: the
  ground's lamps and the far side's light fill every shadow and cast none. They stay (the brightness was judged
  fine, and the snow's tone hangs on them); what they take is given back at export (`wgrade.py` in the maintainer's
  folder), where the render's own snow mask holds no snow: one curve of L for all views (L 20 to 14.5, 30 to 25, 50
  to 53.5, 70 to 73.4, 90 to 92), each picture's graded L moved back as a whole so that its mean where no snow lies
  is what it was; then the chroma times a gain by the graded L (1.26 at L 15, 1.6 at 25, 1.37 at 45, 1.2 at 55, 1.0
  from 75). A state takes only so much of the gain that its chroma comes to 1.10 of its own 2003 picture's
  (`wgrade_cap.py`: 87 states take less than all of it, 17 none; without the cap 68 states stood beyond 1.15 of
  their picture, with it 15). After, against the pictures: chroma 1.01 (bands 0.89, 0.95, 0.91, 0.96), spread 0.95,
  step 0.89, fifth hundredth 18.1, twenty-fifth 31.8. Tolerance held: chroma and spread within 0.11 of the
  pictures' in every band. The darks are still 5.5 L over the pictures' at the fifth hundredth: a curve that took
  them all the way made new near-black areas. What the grade leaves alone, checked picture by picture on ten
  buildings (480 pictures, `wgrade_check.py`): the mean L of all pixels moves by 0.13 at most; of the snow pixels
  84 to 96 in a hundred are unchanged to the level and their mean moves by 0.3 to 1.3 of 255; the share under L 12
  rises by more than a hundredth in 24 pictures (most: the damaged `townhouse01_1`, 0.021 to 0.078; its 2003
  picture has 0.079) and the share under L 5 by 0.003 at most; the share at 248 and more rises by 0.029 at
  most (the railway hut's sunlit plaster). All ten buildings of pull requests 28 and 30 are graded too.
  In the Game (a scratch mod laid from these fixtures, the same tours before and after the grade, the scene
  without shadows and units; only shots whose ground alone agrees between the two tours are compared: under load
  the tours before the grade missed camera jumps, and all tours of Stalingrad were stopped at their hour), the kit
  buildings' pixels where no snow lies, in the shot's own values (the Game shows 0.56 of a picture's):

| map, shots | chroma | spread of L | step of L | fifth hundredth of L | mean L |
|---|---|---|---|---|---|
| `Stalingrad`, 6 | 8.85 -> 10.65 | 9.2 -> 10.8 | 5.3 -> 6.0 | 12.1 -> 9.4 | 24.98 -> 24.71 |
| `intro_ussr`, 28 | 9.73 -> 11.09 | 8.4 -> 9.9 | 4.2 -> 4.8 | 14.5 -> 10.8 | 26.70 -> 26.42 |
| `Tula`, 5 | 7.84 -> 9.61 | 9.9 -> 11.8 | 6.1 -> 7.0 | 11.0 -> 7.8 | 23.80 -> 23.56 |

  The railways: rails are ground in this game, not objects, so the reference is the ground alone where it is no snow
  (track bed, sleepers, rails, roads, bare earth; the shot with objects off). On Stalingrad the kit buildings held
  0.81 of that ground's chroma, by band of the shot's L 0.71 under 20, 0.79 from 20 to 35, 1.04 from 35 to 50 and
  1.23 above; with the grade 0.97, by band 1.02, 1.00, 1.08 and 1.26. The mean L of the buildings moves by 0.3 at
  most on every map. The snow's tone did not get worse (the audit's `game_tone`, a building's lightest quarter
  against the ground ring's, three maps, 135 placements of a building and camera step): medians -2.3 -> -1.9,
  -1.5 -> -1.3, -3.2 -> -2.7 and -3.7 -> -3.3 at steps 0 to 3, placements under -10 L from 10 to 6. The review PDF
  has the shots side by side.
- **Summer, figures only** (no summer view is changed). The same measure over the 582 summer states of the kit
  views of 2026-12-09 (pull request 32's light) against their 2003 summer pictures: chroma 0.99 of the pictures'
  (bands 1.00, 0.94, 1.01, 1.06), spread of L 0.91, step 0.86, fifth hundredth 8.5 against 3.6, twenty-fifth 20.7
  against 18.0. So the summer views want no colour, only the darks: their gap is half the winter's. The winter
  grade applied to them in memory gives spread 1.02 and step 0.95 but chroma 1.23 (1.33 in the darks): for summer
  the curve alone would be the fix, without the gain. In the Game with the
  main checkout's mod of 2026-12-09, kit buildings against the 2003 objects in the same shots where they are no
  ground (trees, fences, wagons): on `Kursk` (84 shots) chroma 0.70 (0.61 to 0.84 by band), spread of L 1.02, step
  0.80, fifth hundredth of L 1.27; on `Kharkov43` (spring; the Game was stopped at its hour, 39 of 84 shots)
  chroma 0.97, spread 0.74, step 0.52, fifth hundredth 1.51. Trees are greener than any house, so the chroma against
  objects says less than the chroma against the buildings' own pictures above.
- **Damaged and destroyed states** are made from the summer models as the `states` package left them on 2026-12-09
  (every state it had claimed was marked done). `wbatch.py all 123` in the maintainer's folder
  `audit_fix_20261208/winter` makes again exactly the states whose model file has changed since.
- **Measures** (the audit's, `pack_measure.py`, against the 2003 winter pictures; 282 states; "before" is the mod of
  2026-12-07, the worst of a state's 16 views and lights; "same view" is the one view and light the 2003 picture
  shows):

| measure, limit | before, worst view | after, worst view | after, same view |
|---|---|---|---|
| less snow than the picture, under -0.15 | 46 | 26 | 10 |
| greener, over +0.10 | 14 | 71 | 29 |
| yellower, over +0.15 | 31 | 134 | 21 |
| smaller area, under 0.7 | 20 | 6 | 4 |
| larger area, over 1.4 | 7 | 1 | 0 |
| hidden side unlike the front, over 20 | 12 | 2 | |
| darker than the picture, under -12 L | 69 | 33 | 9 |

  These are the figures with the grade. Without it, greener and yellower stood at 59 and 108 in the worst view and at
  17 and 5 in the same view: the measures count pixels on the green and the yellow side of a limit of colour, and the
  grade's stronger colour carries more pixels of the same hue over it (below).

  Green and yellow rise in the worst view because a turned view under a moved sun shows other sides of the summer
  model than the 2003 picture does; a projected picture could not. It is the models' own: the summer kit views rise
  by as much over their 2003 view (yellow 0.122 at the median against 0.108 for the winter views, green 0.015
  against 0.017), and the 2003 winter pictures keep 0.96 of the summer pictures' chroma off the snow, which the views
  keep too (before the grade; with it the winter views' yellow is 0.141 at the median). The audit's named findings: `conduitbarrel` 3w area 0.19 -> 0.95, `watchtower` 3w 0.31 -> 0.79,
  `watertanklittle` 3w 0.53 -> 0.99; `ukrainehouse01_2` 2w and `ukrainehouse03_1` 2w hidden side 18.8 -> 7.0 and
  20.9 -> 5.0 (yellow, worst view, 0.38 -> 0.26 and 0.26 -> 0.15); `cistern/01` 1w hidden side 14.3 -> 6.0. Not gone:
  `townhouse03_2` 1w yellower in the worst view (0.25 -> 0.30, the 2003 view under light 1 with the sun full on its
  yellow front; +0.03 at the 2003 light), and `wb/01` 1w greener (0.19 -> 0.21; +0.07 at the 2003 view): its summer model's far long wall is
  olive stone where the front is yellow plaster, in the summer views too. A hidden side's material is the summer
  model's and was not changed here.
- **Beyond a limit at the same view** (less snow -0.20, greener and yellower +0.15, area 0.60 as in the audit's
  PDF), 37 figures of 36 states, each with its reason on its sheet of the review PDF. Before the grade there were
  seventeen: the damaged and destroyed log bunkers `dzot` (the picture's snow is a ring on the ground round the
  mound, and the ground at a model's foot stays out of the Game's views), the two boards `leaders` (the picture
  paints a thick cap of snow on a top edge a few pixels wide, the pass adds no shape), and six ruins without snow in
  the picture whose summer model has other colours than the picture. The grade adds twenty, all of the last kind:
  17 of the 21 yellower figures are destroyed states (0.155 to 0.28 against a limit of 0.15), heaps of rubble that
  are sand coloured where the picture's are brown. Measured where no snow lies, the destroyed winter views lie 1.2
  under their pictures on the red-green axis of CIELAB (the summer views 0.3): the cool winter lights on brown. The
  chroma of these states is at or under 1.10 of their pictures'. Not fixed in this round: a hue is the model's and
  the lights', and neither the pass nor the grade turns one.
- **The test** (`test-bk-views`): every winter picture of a 2003 folder has its winter state, 94 buildings; the floor
  of the darkest light over the lightest is 0.5 (it was 0.55 for the ten: a ruin without snow in its winter picture
  has no snow of its own to glow, `ukrainehouse03_1` 2w keeps 0.517 with the grade, 0.527 without).
