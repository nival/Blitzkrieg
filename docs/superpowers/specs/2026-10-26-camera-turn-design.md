# The Game camera turns in four steps (Remastered)

## How to try it

You need the Game, the Map Editor and the turned building and prop pictures. From the repository root (one
`zig build` at a time):

1. Build and install everything, the turned pictures included: `zig build install-all --release=fast`. It installs
   the Game, the language mods and the editors, and makes the mod `zig-out/remastered/mods/remastered_views`
   (camera-turn-mod: every object's turns from its full 3D model, the full3d-<region> runs, and the relit flora and
   props), outside the install's own `mods` folder. The first run draws all 412 objects (1031 s on macOS arm64
   from a fresh clone; longer than one ten-minute command on Windows: run `full3d-africa`, `-common`, `-europe`,
   `-ussr` first there); every run after it is cached and draws again only the objects whose Data folders, meshes or
   shape fixtures, or bk-views and bk-sprite, changed (see the full 3D objects spec, "install-all").
2. Start the Game with that mod. On macOS arm64 the whole line is
   `git pull && zig build install-all --release=fast && BK_MODS_ROOT="$PWD/zig-out/remastered/mods" zig-out/game/macos/arm64/release/Game -autosave -Monitor=2 -fullscreen -mod=remastered_views`;
   on Windows `$env:BK_MODS_ROOT = "$PWD\zig-out\remastered\mods"; & zig-out\game\windows\x86_64\release\Game.exe -mod=remastered_views`,
   on Linux `BK_MODS_ROOT=$PWD/zig-out/remastered/mods zig-out/game/linux/x86_64/release/Game -mod=remastered_views`.
   `BK_MODS_ROOT` and `-mod=` stay: the mod is 1.3 GiB of generated pictures and the install's `mods` folder is the
   player's and is packaged, so it does not go there, and a Game that loaded it by itself would do so for players.
3. In the main menu: Options > Settings > Gameplay > **Remastered: On**, or add `-remastered=on` to the Game's
   command line, which holds for that session and leaves the option as it is (`-remastered=off` for the 2003
   look; `zig build run-remastered` passes `-remastered=on`). Start any mission or custom map.
4. Press `.` (period) to turn the view a quarter turn one way and `,` (comma) to turn it back. Four presses come back
   to the 2003 view. Buildings show the side that faces the camera, the ground, units, props, bridges and the minimap
   turn with the view; picking, orders and scrolling follow it. With Remastered off the keys do nothing.
   The world has one sun, at one of four places: a mission started with Remastered on picks another one than the
   mission before it and keeps it, through its saves too, so looking another way is looking with or against that
   light ("One sun, picked as a mission starts", below). To see a chosen one, set `BK_SUN_TURN` to `0` (the 2003 sun)
   to `3` before starting the Game, or `zig build run-remastered -Dsun-turn=2 -- kit_views_08.xml`.
5. The Map Editor turns buildings too: start `zig-out\game\windows\x86_64\debug\MapEditor.exe -mod=remastered_views`
   with the same `BK_MODS_ROOT`, open a map, select a building with the Select tool and press `Q` or `E`: it turns by a
   quarter, shows that side and stands on its turned footprint. Save the map; the Game (Remastered on) draws and plays
   the building turned. The four-sided props (benches, the France fence, the wooden columns) turn the same way, and so
   does a rock that has model views (the desert rocks A_Mount_01 to 08; place one with the Place tool). A building
   without turned pictures does not turn (the status line says so).

M006 puts M005's building views ([building views](2026-10-25-building-views-design.md)) on the screen: with the
Remastered option on ([Remastered option](2026-10-25-remastered-option-design.md)) the player turns the Game camera
by quarter turns. Four steps, not eight (decided 2026-10-26, Johannes): a quarter turn maps the diamond grid of
tiles onto itself. With Remastered off nothing changes. Each slice appends what it built and measured.

## What exists (found in S01, 2026-10-26)

- **The camera.** `CCamera` (`Sources/src/Scene/Camera.cpp`) holds an anchor (the ground point under the screen
  centre), distance, pitch and yaw. `SetMissionCameraPlacement` (`GameTT/iMissionInternal.cpp`) places it at pitch
  -120 degrees and yaw 45 for every mission (the Map Editor's `SetSessionCamera` likewise, plus its unused
  `BkEditorSetYaw` offset, D-12). `Update` moves the anchor along the yaw's ground axes (keys and screen edges) and
  snaps it to whole screen steps; `GetPlacement` builds the view matrix from yaw and pitch. The 2003 camera fitted
  in M005 is exactly this one: world x one pixel right and half a pixel down, world y one right and half up
  (`tools/zig/fixtures/bk-views/camera-2003.json`).
- **Fixed-yaw assumptions.** Everything drawn through the view matrix turns with the yaw: sprite positions and
  depths (`CDrawVisitor::AddSingleSprite`, `matTransform`), meshes (vehicles, guns, planes), roads and rivers
  (`CTerrain::DrawVectorObjects`, world space). What does not:
  - the terrain: `CTerrain::MovePatches` (`Scene/TerrainInternal.cpp`) projects only the map's corner and lays every
    patch and tile out from it with the 45 degree offsets `(j - i) * 32, (j + i) * 16` (the `MAKE_COORD` macros of
    `Scene/MeshBuilders.cpp`, shared by tiles, crosses, noise, war fog and markers) as screen-space vertices; a tile's
    texture is a picture of the ground as the 45 degree camera sees it;
  - `AddVertices` culls a tile by the box of its corners taken as top, right, left, bottom (vertices 0, 1, 2, 3);
  - the patch selection for the terrain (`CTerrain::ExtractVisiblePatches`, `TerraDraw.cpp`) and for the scene's
    objects (`CScene::SelectPatches`, `SceneDraw.cpp`): rectangles built from the screen's corners at yaw 45;
  - the sprite depth bias `fZBias2` (`CScene::Draw`): the ground step (-sqrt 2, sqrt 2) that goes up the screen at 45;
  - sprites: a building, fence, bridge, tree or object is a picture from the 45 degree camera; infantry has 8
    facings drawn for it.
  The 03-06 measurement of `BkEditorSetYaw` (terrain clipped away at any other yaw, sprites standing on nothing) is
  these assumptions at work.
- **Buildings.** `CMOBuilding::UpdateModelWithHP` (`Common/MOBuilding.cpp`) builds or changes its sprite, shadow
  and ground picture from `<objects.xml path>\<damage state + 1>` plus the season's `w` and `s`/`g`
  (`IVisObjBuilder::ChangeObject` swaps the animation in place, so the scene keeps the object).
- **The option.** `NRemastered::Enabled()` (`Main/Remastered.h`, commit dd25a28fa): the option var
  `Options.GamePlay.Remastered`, off in multiplayer, a replay's own mode. The option takes `ON`/`OFF`.
- **M005's turns.** `building-views-batch-<region>` writes every variant's turns to
  `zig-out/remastered/Buildings/<region>/summer/<variant>_r<k>/` (582 folders, 26 298 files, 597 MB), the folder
  layout a shipped variant has, side k + 1 being side k turned by (x, y) -> (-y, x). They are not in `Data/` and
  must not be written there.

## Decisions (S01)

- **The shortest path: turn the camera's yaw, fix what assumes 45 degrees.** Camera step k adds -90 k degrees to
  the yaw (`NCameraTurn::YawOffset`): a camera turned by -90 degrees about its anchor sees the world turned by
  +90, which is the turn (x, y) -> (-y, x) that takes side s to side s + 1. Everything drawn through the view matrix
  is then right without change.
- **The step** is the global var `GFX.World.CameraTurn` (0..3, `Main/CameraTurn.h`), session-local like the zoom
  steps: a GFX.* var no save carries, set to 0 when a mission starts (`CInterfaceMission::Init`). With it 0 every
  changed code path takes its 2003 branch, so Remastered off draws as before.
- **The key** is `.` (period), the command `camera_turn` in the `game_mission` section of `Data/Configs/defconf.cfg`
  (no command used it; `,` is left free for a turn the other way if one is wanted). Each press is one more quarter
  turn (step + 1 mod 4) about the point at the screen centre, only while `NRemastered::Enabled()` and the game is
  not paused for control (`MC_CAMERA_TURN`, handled beside the zoom keys).
- **The ground** is laid out with the turned view's steps: `UpdateGroundTurn` projects one tile along the map's
  columns and rows through the view (rounded to whole pixels, as they are at 45) into `groundTurn`, and the patch
  origins and the `MAKE_COORD` macros use them when turned. A tile's texture goes with its corners, so each tile is
  its 45 degree picture laid on the turned diamond (S03 decides whether tiles need turned art). Turned, a tile is
  culled by the box of all four corners, and both patch selections take the square around the anchor that holds
  the screen at every step (`(w / 2 + h) / sqrt 2` world units each way) and leave the rest to the view volume or
  the sprite's screen test. `CScene::Draw` resets the terrain's layout when the step changes; `fZBias2` turns with
  the camera.
- **Buildings** draw `<objects.xml path>_r<k>` at step k where that folder exists in the data (`IsStreamExist` of
  its `1.san`), else their own picture. For now a building's own side counts as side 1 of its variant (S02 adds the
  building's facing). `CWorldClient::Update` tells every map object when the step changed
  (`SMapObject::SetCameraTurn`, a no-op but for `CMOBuilding`), and a building created later reads the step itself.
  A building's drawn turn is saved as chunk 6 only when it is not 0, so saves at the 2003 view are written as
  before.
- **Where the Game finds the turns: a mod**, as `building-views-game-reads-it` does, with each turn at its 2003
  variant's Data path (`data/buildings/<region>/summer/<variant>_r<k>`); the mod storage lies over Data, so no engine
  path changes and nothing in `Data/`. `zig build camera-turn-mod` copies the batch's output into
  `zig-out/remastered/mods/remastered_views` (with its `mod.xml`), outside the install's `mods` folder, which is
  the player's and is packaged.

## Trying it by hand (S01)

1. `zig build building-views-batch-africa`, `-common`, `-europe`, `-ussr` (one at a time; about 6 minutes in all on
   win-home) if `zig-out/remastered/Buildings` is not there yet, then `zig build install-game camera-turn-mod`.
2. Start the Game with the mods folder pointing at the copy and the mod loaded, for example on Windows from the
   repository root in PowerShell:
   `$env:BK_MODS_ROOT = "$PWD\zig-out\remastered\mods"; & zig-out\game\windows\x86_64\debug\Game.exe -mod=remastered_views`
   (`release` instead of `debug` for an optimized install; on Linux `BK_MODS_ROOT=$PWD/zig-out/remastered/mods
   zig-out/game/linux/x86_64/release/Game -mod=remastered_views`). BK_MODS_ROOT makes that folder the only mods
   folder for the run, so the language mods are not offered then.
3. Options > Settings > Gameplay > Remastered: On, or `-remastered=on` on the command line. Start any mission or
   custom map and press `.` to turn by a quarter; four presses come back to the 2003 view.

## The tier (S01)

`zig build camera-turn-game-reads-it` (`tools/zig/camera_turn_game_reads_it.zig`): `bk-views side` makes the turns
of the 2003 e_ctownhouse01_2 and e_frenchshed01 into a scratch mod at their Data paths; a map written from
`Data/Maps/river3d.xml` holds both by their objects.xml names. The Game runs it three times, the turn key pressed
between shots (`key=.` was added to the BK_AUTO_UI keys):

- **Objects only, Remastered on, four steps.** Each building is scored like building-views-game-reads-it (outline
  IoU and colour against the decomposed sprite, best offset within 4 pixels) where the turn puts it: the screen
  offset (dx, dy) from the centre (511, 383) becomes (2 dy, -dx / 2) per step, predicted from the 2003 camera and
  the side convention, not from the engine. Measured: IoU 0.994 to 1.000, colour 0.00 (1.29 for the town house at
  step 3, near the top band), offset 0,0 at every step; the best other side of the building there 0.173 to 0.257.
  Floors as building-views-game-reads-it: IoU 0.95, colour 2, the own side best.
- **Terrain only, Remastered on, four steps.** The ground in a 400 x 200 region around the centre against the
  step-0 frame turned: mean RGB difference 6.63, 0.91, 6.74 for steps 1 to 3, against 18.2 to 18.4 not turned and
  18.2 to 18.3 turned the wrong way (step 2's other way is itself). The odd steps differ more because every
  tile's 45 degree picture is stretched onto the turned diamond. Ceiling 12 and a margin of 2. Steps k and k + 2
  over the whole screen but the interface (a half turn keeps the screen on the screen): 1.46 and 1.82; before
  `AddVertices` culled by all four corners the tiles along the top and right edges were missing and the same
  measure read 9.55 and 11.74. Ceiling 3.
- **Objects only, Remastered off.** The key changes no pixel (0 changed) and both 2003 sides stay at their places
  (IoU 0.999 and 0.994, colour 0.00, offset 0,0).

## Rough edges seen in S01 (for S02 to S06)

- **Minimap:** its picture does not turn and the view frame drawn on it keeps its unturned shape (seen in the
  shots); a click on it is not checked. (S05)
- **Flora, fences, bridges, objects:** drawn at the right place but with their 2003 pictures, so seen from the wrong
  side. (S03)
- **Ground art:** each tile's 45 degree picture is laid on the turned diamond, stretched 2:1 the other way at odd
  steps; the grass reads well, sharp features (field edges, tracks) will not. Tile height offsets stay vertical
  (right, the pitch is the same). Roads are drawn through the view matrix and should turn; river3d has none, so
  they are not measured. The river is drawn turned (inside the measured region). (S03)
- **Not turned at all:** the AI passability marker (`CreateAIMarker`), the terrain grid (`CreateGrid`), the map's
  border (`DrawBorder`); war fog and the visibility marker use the turned macros but are not measured.
- **Units:** infantry keeps its 8 facings unshifted; vehicles and guns turn as 3D through the view matrix but are
  not measured; unit and building shadows are not measured. (S04)
- **Buildings:** a building's own facing is taken as side 1 of its variant, so a family's 2003 variants of other
  sides (e_ctownhouse01_1/_2/_4) are not used for the turned steps; a variant without a turn made keeps its own
  picture; the frame index of animated building packs and the passenger icons' heights (from the sprite's depth)
  are not re-applied after a swap. (S02)
- **Draw order:** `fZBias2` turns, but overlapping sprites at a turned step are not measured. (S05)
- **Picking, scrolling, saves, replays:** the cursor's ground point and sprite picking go through the turned view
  but are not measured; scrolling follows the turned axes (keys and screen edges move the view the way the screen
  faces) but is not measured; the step is not in a save (every mission starts at step 0), a building saved turned
  remembers its side; a replay does not record the step. (S05)
- **Map Editor:** unchanged (the step var is never set there). (S06)

## Sides by facing plus camera (S02, 2026-10-26)

- **The rule** (`Main/CameraTurn.h`, for the Game now and the Map Editor in S06): a building is drawn with turn
  `NCameraTurn::DrawnTurn(facing, step)` = (own facing + camera step) mod 4 of its objects.xml variant, so a variant
  that shows side s is drawn as side (s - 1 + facing + step) mod 4 + 1. `NCameraTurn::ModelPath(variant, turn)` is
  the folder: the variant at turn 0, else `<variant>_r<turn>` where the data holds its `1.san`, else the variant.
  Every picture the building loads comes from that folder (`<damage state>`, `s`, `g`, the season's `w`), so the rule
  holds for every damage state, winter and shadow alike. `CMOBuilding::GetDrawnTurn` applies it, with the facing
  counted only while `NRemastered::Enabled()`.
- **Own facing of a 2003 map object** (decided): its map `Direction` (0..65535, the AI's convention: 0 faces +y,
  16384 faces -x, the same as a variant's 1.xml `Direction` 0 and 90) to the nearest quarter turn,
  `NCameraTurn::Facing(dir) = ((dir + 0x2000) >> 14) & 3`. One quarter of Direction is one side turn
  (x, y) -> (-y, x). The 2003 game ignored it: `CStaticObjects::AddNewBuilding` takes no direction,
  `CGivenPassabilityStObject::GetDir` is 0, so the client always got 0. Measured: all 4415 buildings and
  fortifications in the 57 shipped maps (`bk-map to-xml Data/Maps`, names matched to objects.xml's
  building/fortification entries) have `Direction="0"`, so every 2003 map draws as before at step 0.
  The AI now keeps the map Direction for buildings (`CBuilding::SetMapDirection`, chunk 41 of its save only when
  not 0) and passes it on in the new-object info's `dir`; `CMOBuilding::SetPlacement` turns it into the facing
  (chunk 7 of its save only when not 0) and keeps its sprites at direction 0, as 2003 had them. The building's
  footprint, entrances, armour sides and `GetDir` do not turn: a building at a facing other than 0 stands on its
  variant's own footprint (S06 decides how the Map Editor's turned buildings get a turned footprint).
- **Option changes.** `CWorldClient::Update` redraws every building when the step or the option changes (the
  option decides whether the facing counts); a building redraws only if its drawn turn changed. With the option
  off the drawn turn is always 0: the 2003 picture, whatever the map's Direction.
- **The family's 2003 sides** (M005's inventory): `bk-views side` now makes turn k of a variant from the family's
  2003 variant that shows that side (the inventory's measured side, eye turn k), in the same colourway
  (`sameColourway`) and holding every picture the variant holds (every damage state, shadow, ground and winter
  picture); otherwise it draws the turn with the blocks as before. The sibling's pictures are packed unmoved, with
  the zero cross moved to the variant's turned zero cross (the sibling's own plus the projection of the family's
  measured shift, rounded to a pixel). So the engine only ever looks for `<variant>_r<k>`, and the Resource
  Editor's Sides window, the Game and the Map Editor all see the 2003 art where it exists. `sources.json` names the
  sibling (`"sibling"`), the batch report lists such turns as `r<k> = <sibling>`. Example: e_ctownhouse01_2's
  turn 2 (side 4) is e_ctownhouse01_4; its turn 3 (side 1) stays drawn, because e_ctownhouse01_1 is another
  colourway (hue distance 0.163). The sibling's zero cross lies 10, 122 pixels from the turned one (shift
  -179.2, 165.3 world units): the 2003 variants of one building do not share a zero cross.
- **A variant without a turn** (no `_r<k>` folder in the data, e.g. a mod's building nobody ran Generate sides on)
  keeps its own picture at that turn (`ModelPath`'s last case). M005's batch makes turns for all 194 variants, so
  in the Remastered data every shipped building has all four.
- **Frame index.** All 2048 `.san` files under `Data/Buildings` are one-sprite packs (counted with
  `bk_views_pack.decodePack`), so a 2003 building has no frames to lose; `ChangeObject` carries the frame index over
  anyway. For a mod's multi-sprite pack, whose turn bk-views packs from sprite 0 (the turned pack has one sprite and
  clamps the index), the building keeps its own frame index (`Create`'s, saved as chunk 8 only while drawn turned)
  and sets it again after every redraw.
- **Passengers' HP bars** stand on the sprite's nearest depth (`CalcPassangerHPAdd`), taken when a unit enters; a
  redraw now places every passenger's bar again from the new picture's depth (`GetPassangerIconPlacement`, shared
  with `Load`) and repositions the icons. Not measured in a capture.

### The tier (S02)

`camera-turn-game-reads-it` gains a second map, `facing.xml`: E_CTownHouse01_2 at own facing 3 (Direction 49152)
and E_FrenchShed01 damaged (HP 0.3, its second damage state) at own facing 2, at the places of `turn.xml`. With
Remastered on each runs alone (turned, the tall town house stands over the shed at some steps) and must show turn
(facing + step) mod 4 of its state where the turn puts it, better than any other turn there; with the option off
both run together and must show their 2003 pictures at offset 0,0 and the key must change no pixel. A damaged state
is measured over its rubble picture (`2g`), which the Game draws with the objects. Before the scores, the town
house's turn 2 is compared with the decomposed 2003 e_ctownhouse01_4: IoU 1.000, colour 0.00.

Measured (win-home, debug install):
- facing 3 town house, steps 0..3 (turns 3, 0, 1, 2): IoU 1.000 / 0.999 / 1.000 / 0.998, colour 0.00..0.18,
  offset 0,0; best other turn 0.200..0.245.
- facing 2 damaged shed, steps 0..3 (turns 2, 3, 0, 1): IoU 0.999 / 0.999 / 0.993 / 0.999, colour 0.00..0.29,
  offset 0,0; best other turn 0.196..0.211.
- off: town house 0.999 / 0.00, damaged shed 0.993 / 0.18, both at 0,0; 0 pixels changed by the key.
- The S01 parts unchanged: objects IoU 0.994..1.000 (turn 2 now the sibling picture, 0.999), terrain 6.63 / 0.91 /
  6.74, half turns 1.48 and 1.82.

Before the shed ran alone and before the rubble was composited, the run failed honestly: the town house over the
shed's rubble at step 1 (IoU 0.858), the "Game saved" line over the town house at the top band (0.939), and
the damaged shed without its rubble (0.82). With the AI's map Direction taken only while Remastered was on at
mission start, the facing never arrived (the tier sets the option after the map loads): the facing is therefore
kept always and counted at draw time.

### Rough edges left (S02)

- A building at a facing other than 0 keeps its variant's own footprint, entrances and armour sides (only its
  picture turns). Shipped maps have none; S06 places them and must decide (turn the passability with the facing,
  or keep facings for square footprints).
- Shadows and winter are covered by the rule (same folder) but not measured in a capture: the objects-only shots
  disable shadows and river3d is a summer map.
- Passenger bar heights after a redraw are not measured.
- The batch output in `zig-out/remastered/Buildings` (and so `camera-turn-mod`) holds siblings only after the
  `building-views-batch-<region>` steps run again.

### Map Editor tiers (S02 step 0)

S01 changed Scene code the Map Editor shares and left `test-editor-bridge` and `test-map-editor-engine` unfinished.
Run on win-home (Windows x64, debug), one at a time, all exit 0: `test-editor-bridge` in its five CI shards
(`-Deditor-bridge-shard=1..5`: 13.9, 22.4, 11.3, 8.2 and 21.9 minutes; shards 1 and 2 on the S01 code, 3 to 5 with
S02's changes), `test-map-editor-engine` (11.0 minutes, with S02), and `map-editor-host-check map-editor-smoke
map-editor-game-reads-it-m3` (19.8 minutes in one call, with S02). No regression was found, so nothing was fixed.
The whole editor-bridge list is longer than one foreground command on this host: run it by shards.

## Ground, roads, rivers, flora and objects turned (S03, 2026-10-27)

### What the rest of the world is made of (found in S03)

- **Terrain tiles** (`CreateTiles`, `Scene/MeshBuilders.cpp`): each tile is four screen-space vertices with the
  tileset's four mapping points, the top, right, left and bottom corners of a 64 x 32 pixel diamond in
  `tileset_c.dds` (256 x 512; `tileset.xml`'s `maps0..3`). A picture holds twice the detail along the screen's x as
  along its y. **Field edges** are crosses: the overlying terrain's tile picture through a crosset mask (another
  diamond, `crosset.xml`), stored per patch in the map (`BaseCrosses`, `LayerCrosses`). The **noise** layer maps a
  square texture by world position (isotropic in the world).
- **Roads and rivers** (`CTerrain::DrawVectorObjects`): world-space meshes through the view matrix. The **border**
  (`DrawBorder`) and the **grid** (`CreateGrid`) are world-space too. The **war fog** (`CreateWarFog`) and the
  visibility marker are screen-space meshes on the turned `MAKE_COORD` layout (S01); the **AI passability marker**
  (`CreateAIMarker`) had its own 45 degree layout.
- **Objects** (`CMOObject`, `Common/MOObject.cpp`): `Data/Objects` holds sprite folders (`1`, `1s` shadow,
  `1w`/`1ws` winter): Flora 65, SimpleObjects 248 (game type `object`), TerraObjects 272 (`terraobj`, drawn with the
  terrain's depth, flat decals: dirt, garbage, ravines, dunes, mounts, coast lines, shell holes). Footprints
  (`passability` of 1.xml): SimpleObjects 141 square, 97 a longer rectangle, 10 none; Flora 60 square, 5 rectangles.
- **Fences** (`Data/Fences`, 16 kinds): one sprite-animation pack (`1.san`, not a sprite pack bk-views reads) whose
  frames are the segments; 1.xml lists four directions, North-east, North-west, South-west and South-east (the
  Resource Editor's names), each with centre, left-, right- and centre-damaged segments. World +y is the screen's
  north-east, -x its north-west, so the four directions are quarter turns (x, y) -> (-y, x), M005's side
  convention. A map stores a fence's direction packed in its FrameIndex (0x10000 + the direction's bit).
- **Bridges** (`Data/Bridges`, 10 kinds, `01` along x and `02` along y): per span three sprites (back girder, slab,
  front girder) from begin, line and end segment lists, intact, damaged and destroyed.
- **Shipped maps** (all 57, `bk-map to-xml`): every static object has map Direction 0 (bridges 200, fences 34 724,
  flora 52 176, simple objects 6 373, terra objects 27 952, mines 803, flags 79), as the buildings (S02).

### Decisions per kind (S03)

The shortest path per kind, no new pictures; the rule is S02's `NCameraTurn::DrawnTurn(facing, step)` with a static
object's own facing 0 (the AI drops its map Direction, as for 2003 buildings; all shipped maps have 0) and a fence's
own facing its direction.

- **Terrain tiles: turn the mapping, not the art.** At an odd step each tile (and each cross's tile picture) is laid
  with its picture's top on the tile's top corner (`groundTurn.nMaps`, `TILE_MAP`), so the picture keeps the
  detail it was drawn with; going with the ground it was stretched 2:1 the other way (S01's rough edge). The
  crosset's masks (the shapes of field edges) and the noise still go with the ground, so fields, roads and their
  edges turn exactly. At a half turn the 2003 mapping is kept (a half turn of the ground is a half turn of the
  screen, pixel for pixel). Turned art for tiles was not made: a tile picture is grain, and the random choice among
  a terrain type's tiles (and their flipped variants) already puts any two side by side.
- **Roads, rivers, border, grid:** no change; they are world space and turn with the view (measured below; the grid
  is a key-toggled overlay no scene switch shows, not captured).
- **War fog (fixed):** `CWorldBase::GetVisibilityRectBounds` built the rectangle (in x + y and x - y) the AI returns
  visibilities for from the screen's left top and right bottom ground points as at 45 degrees; turned, those are
  other corners and the rectangle missed the screen, so the turned view was all fog (dessau: block difference 16
  against 2.0 now). Turned, it bounds all four screen corners (with the 2003 margin of 3 cells), and the fog is
  asked again when the step changes. The AI marker uses the same rectangle and is laid out with the turned tile
  steps (`AI_MARK_X/Y`); a debug overlay, not captured.
- **Flora: its own picture at every step** (M005's 2003 sprite fallback for thin objects: a crown looks alike from
  every side; its shadow stays as drawn, like M005's light that turns with the camera). A tree on a rectangular
  footprint (5 of 65) is mirrored at odd steps, as the props.
- **SimpleObjects: own picture, mirrored at odd steps on a longer rectangle.** On a square footprint or none (151)
  the own picture, as above. On a longer rectangle (97: benches, boxes, counters, piers, sandbag and fence pieces)
  the picture mirrored about the zero cross at an odd step, which lays it on the turned footprint (world (x, y) to
  (-y, -x), M005's mirrored 2003 sprite), its shadow kept as M005 keeps a mirrored sprite's. Done in the sprite
  pass (`SBasicSpriteInfo::bMirror`), so no data. Not relit (M005 relit its mirrors by the blocks' faces).
- **TerraObjects: the picture turned as the ground turns** (`SBasicSpriteInfo::nFlatTurn`): every square of the
  sprite and its shadow is laid on the screen by the quarter turn of the ground about the zero cross,
  (dx, dy) -> (2 dy, -dx / 2), exactly what the step-0 frame turned shows of a flat decal (a coast line stays on its
  river).
- **Fences: the existing directional variants.** A segment draws the segment at the same place in the same list
  (centre, left, right or centre damaged) of direction `DrawnTurn(direction, step)` (`TurnedFenceFrame`); kept
  across damage (the AI's frame changes) and saves (chunk 6 only while turned).
- **Bridges: left for later.** A quarter turn of a bridge along x would be the kind's `02` variant along y, but the
  two hold different span lists (woodenlittle: spans of 5, 2 and 7 cells against 7, 2 and 7), so the segments do
  not map one to one, and each span is three sprites whose back and front girders trade places at a half turn. A
  bridge now draws its 2003 pictures at their turned places. It needs a segment map by span kind and length, or
  turned art from M005's pipeline.
- **The mirror and the half turn in the sprite pass** keep the 2003 pixels: along an axis the turn reverses, point
  sampling picked the texel one further for every pixel (a foreign column at one edge of each square, one dropped
  at the other: measured on the bench). The mapping goes back one texel there; at an odd step, where a square is
  stretched 2:1, it is pulled half a texel inside the square. Measured: the mirrored bench is the 2003 picture
  mirrored with 0 pixels different, the half-turned ravine the 2003 picture turned with 0 of 4 678.

### The tier (S03)

`zig build camera-turn-world-game-reads-it` (`tools/zig/camera_turn_world_game_reads_it.zig`, about 6.5 minutes on
win-home): the real Game, Remastered on, the turn key between four shots, each measured against the step-0 frame
turned:

- **Ground** (objects, units, shadows, effects off): the shipped `dessau.bzm` at a spot with a road, field edges,
  the river with a bridge, trees, fences and objects (found by scanning the 57 maps), and `road3d.xml`, whose whole
  map and border are on the screen. Mean RGB difference of 9 x 9 pixel blocks (the shapes of the ground without
  the grain of its pictures) against the step-0 frame turned, not turned, and turned the other way; the camera turns
  about its anchor at height 0, so raised ground moves by its height on a turn and the measure finds that lift
  (here 0 to 2 pixels). Ceiling 6, margin 2; steps k and k + 2 over the whole screen, ceiling 6. The grain:
  ln of the ratio of horizontal to vertical brightness steps against step 0, at most 0.05 on road3d's grass.
- **Scene:** dessau with everything drawn: turned must be closer than not turned and the other way, ceiling 24 (no
  margin: its buildings have no turned sides in tracked data and its trees are their own pictures).
- **Objects** alone on a ring around the centre of a map written from road3d.xml (a quarter turn takes the ring onto
  itself): `_Lime` and `ShellBox01` (own picture), `Bench01` (1 x 2: mirrored at odd steps), `DirtRavine01` (flat
  turn), four `VillageFence` segments of the four directions (one segment of each kind per direction). Each is cut
  from the step-0 frame around its zero cross and scored where the turn puts it: outline IoU and colour at the best
  offset within 4 pixels, against the wrong picture (not mirrored, not turned, its own direction). Floors IoU 0.9
  (0.8 flat), colour 8 (16 flat; a soft edge blends with the backdrop, whose shade changes with height).
- **Remastered off:** the key changes no pixel of any object.

Measured (win-home, Windows x64, debug install):

| Ground | step 1 | step 2 | step 3 | half turns 0-2 / 1-3 |
|---|---|---|---|---|
| dessau turned / not / other way | 2.00 / 23.53 / 25.23 | 2.23 / 24.74 / 2.23 | 2.49 / 23.24 / 23.29 | 1.52 / 3.17 |
| road3d turned / not / other way | 1.47 / 22.55 / 28.43 | 0.20 / 27.86 / 0.20 | 1.43 / 22.72 / 25.38 | 0.18 / 1.54 |
| grain ln (dessau reported, road3d gated) | -0.075 / -0.006 | 0.015 / -0.001 | -0.090 / -0.004 | |
| scene turned / not / other way | 20.38 / 23.31 / 33.61 | 19.40 / 36.99 / 19.40 | 17.93 / 28.13 / 34.81 | |

- Before the war fog fix, dessau's turned difference was 16.1 to 16.4 (all fog). The grain of S01's river3d shots
  (tiles going with the ground) was ln -0.149 at odd steps; S03's river3d shots -0.005 and -0.004.
- Objects: the four fence segments IoU 1.000, colour 0.00, offset 0,0 at every step, their own direction's picture
  0.061 to 0.065 at odd steps; the bench 1.000 (mirrored at odd steps; not mirrored 0.251); the box 1.000; the tree
  1.000 (0.933 at step 1, where its crown reaches the message line, which is left out); the ravine 0.895 / 1.000 /
  0.894 (colour 9.2, 0.0, 9.3; not turned 0.033 to 0.040).
- Off: 0 pixels changed by the key.

`camera-turn-game-reads-it` measures its ground the same way now (a tile's grain no longer turns with the ground at
an odd step, so S01's per-pixel ground fell to a margin of 2.02): blocks 2.91 / 0.13 / 2.83 against 9.67 to 11.40,
half turns 0.25 and 2.84 (ceiling 4); its buildings unchanged (IoU 0.994 to 1.000).

### Rough edges left (S03)

- **Bridges** draw their 2003 pictures at their turned places (above).
- **Light:** mirrored props are not relit (the lit side flips at odd steps); own-picture trees and props keep the
  2003 lit side and shadow, as M005's camera-fixed light; the ground's vertex shade follows the world sun, which
  only shows on hills. A terra object's painted relief (ravines, dunes, mounts, coasts) turns with it, lit from the
  turned side, and is stretched 2:1 at an odd step like the ground it lies on.
- **Tiles at an odd step** show their grain upright, so the grain does not continue across tiles as the ground
  turns (as at step 0, where neighbouring tiles are random); a feature painted inside one tile picture would turn
  in place (the tilesets were not searched for one).
- **2003 sibling variants of props** (box, bench, columns, francefence 01..04 show four sides) are not used yet: the
  mirror stands in at odd steps and the own picture at the half turn. Turned art for props (bk-views side reads
  only building 1.xml and sprite packs) is left for later.
- **Picking** of mirrored and flat-turned sprites still uses the 2003 rectangle (S05).
- **The turn pivot** is the camera's anchor at height 0: on raised ground the point under the screen centre moves by
  its height on a turn (1 to 2 pixels at the dessau spot; more on hills). S05 may pivot about the ground point.
- **A static object's map Direction** is not kept by the AI (only buildings', S02); every shipped map has 0. S06
  needs it if the Map Editor turns objects.
- The tier's dessau scene check has no margin (no turned buildings in tracked data).

### Other tiers (S03)

Run on win-home (Windows x64, debug), one at a time, after the last engine change: `camera-turn-world-game-reads-it`
and `camera-turn-game-reads-it` pass (about 6.5 minutes each); `building-views-game-reads-it` passes (IoU 0.994 to
1.000, colour 0.00); `remastered-game-reads-it`: the tier's own tests pass, its 4 failures are the `l10n_measure`
hb-view tests (hb-view is not installed on Windows; as in S01 and S02). The Scene and Common code the Map Editor
shares changed (its step stays 0, so it takes the 2003 paths): `test-map-editor-engine map-editor-smoke` in one call,
exit 0 (5.7 minutes). The editor bridge's own code is untouched, so `test-editor-bridge` was not run. Step 0: the four
`building-views-batch-<region>` steps (44 s, 55 s, 2 min 2 s, 3 min 18 s) and `building-views-batch-report` ran again
on S02's bk-views, so `zig-out/remastered/Buildings` and `batch.md` hold the 2003 sibling sides (43 variants take one
or more turns from a sibling); `camera-turn-mod` copies them when it runs next.

## Units at every step, bridges and four-sided props (S04, 2026-10-27)

### What units are made of (found in S04)

- **Infantry** (`Data/Units/Humans`): a sprite animation (`CSpriteAnimation`, `Formats/fmtAnimation.h`) of eight
  directions per animation; `GetRect` picks the direction from the unit's world direction (0..65535, the AI's
  convention: 0 faces +y, 16384 faces -x). The pictures were drawn for the 45 degree camera.
- **Vehicles and guns** (`.mod` meshes, `CMeshVisObj`): drawn through the view matrix, so they turn with it; lit by
  the scene's sun (`CScene::sunlight`, world space) and shadowed by projecting the mesh along the sun
  (`DrawShadow`). A gun's crew are infantry sprites.
- **Effects** (`CEffectVisObj`): sprite sub-effects are `CSpriteVisObj`s set to the effect's direction (facing
  pictures as infantry's where a sprite has directions); particles and smoke are world-space billboards; tank tracks
  (`SMechTrace`) and gun traces are world-space quads. All of these turn with the view.
- **Icons** (HP bars, status icons, passengers' bars, `Scene/Icon*.cpp`): world points at the object's position plus
  an offset laid out along the 45 degree view's axes (`RepositionIconsLocal`: a row goes along world (1, 1), which
  is screen right only at 45 degrees; a passenger's bar stands out towards the viewer by (sqrt 2, -sqrt 2) times
  its depth, `CalcPassangerHPAdd`). Selection only changes the icons' alpha.
- Two more 45 degree offsets: the ground point a falling plane is followed by (`MOUnitMechanical`, harness only) and
  a raised sound's 2D point (`CSoundScene::To2DSoundPos`), both "up the screen by the height".

### Decisions (S04)

- **Infantry and directional effects: the facing a quarter turn on.** At step k a unit facing d is seen as the 2003
  camera sees one facing d + 16384 k (the view shows the world turned by k quarters), so `CSpriteVisObj` asks its
  animation for `NCameraTurn::ViewDirection(d, k)`: two of infantry's eight pictures per step. The sprite keeps the
  step it drew (`nViewTurn`, not saved) and takes its picture again when the step changes, also while the game is
  paused. The unit's own direction (AI, saves, picking) does not change.
- **Vehicles and guns: the sun turns with the camera.** Meshes already turn with the view; the sun is turned by the
  camera's yaw offset for the frame (`CScene::Draw`, a local `sun` for mesh light and mesh shadows), so a tank is
  lit and casts its shadow to the same side of the screen at every step, as the 2003 pictures of infantry, trees
  and props and M005's turned building sides are (camera-fixed light). The ground's vertex shade still follows the
  world sun (S03's rough edge). *Reversed in round 2: the sun stays in the world ("The sun fixed in the world",
  below).*
- **Icons, the plane camera and sound: `NCameraTurn::ViewOffset`.** An offset laid out along the 45 degree view's
  axes is turned by the camera's yaw offset, so an icon row stays a row on the screen and a passenger's bar stays in
  front of its building; each icon applies it when it is placed beside its object every frame (`Reposition`).
- **Bridges: the 2003 span that shows the span turned** (`CMOBridgeSpan::ApplyCameraTurn`). At an odd step the
  kind's variant along the other axis (`_01` runs along x, `_02` along y), at the half turn its own; of that
  variant's spans of the same damage state, the one whose slab footprint best covers the span's own footprint
  turned by the step (rectangle IoU above 0.5). A line span turns onto the other variant's line (footprint and
  zero cross line up exactly in the wooden and asphalt kinds; the railway bridge's 8 x 5 line against 6 x 8 is a
  tile narrower); a begin or end span onto the other variant's begin or end (or, at
  the half turn, its own other end), which in the shipped kinds is up to a tile longer or narrower (woodenlittle
  `_01`'s begin is 5 tiles long, `_02`'s 7). The span's three parts (back girder, slab, front girder) take that
  span's segments and stand at its parts' places turned back by the step (`ViewOffset` of their `RelPos`), so the
  girder that is far now is the back one and is drawn behind the slab: the half turn trades the girders by place.
  A part is placed before its picture is taken: a sprite pack keeps the position of its last `Update` and the scene
  does not update static objects (placed after, the girders stood a turn behind and the line spans scored 0.86 to
  0.89). Where the target variant has no shadow pack the part's shadow is hidden. A span with no match (a kind
  without a `_02`, a mod's bridge) keeps its 2003 pictures at its turned place. A bridge object's map FrameIndex is
  its span type (1 begin, 2 line, 4 end). Saved (chunks 3 to 6 of the span) only while turned. No turned art was
  made: every shipped span finds a 2003 picture. Changed on 2026-12-05 ("The first mission's bridge" below): a span
  is shown by a span of its own class without the floor of 0.5, a begin or an end span is moved up to the line span
  beside it, the shadows are half dark, and a span read from a save of the 2003 view recalls its place.
- **Props of four sides: their 2003 variants** (`IsFourSided`, `CMOObject::ApplyCameraTurn`). The bench
  (`ussr\summer\bench`), the France fence (`europe\summer\e_francefence`) and the wooden columns
  (`bigcolumnwithleg`, `biglightcolumn`, `littlecolumnwithleg`, `littlelightcolumn`) hold variants `01` to `04`,
  each the one before turned by (x, y) -> (-y, x), the side convention (read from the pictures: the bench's seat
  faces +x, +y, -x, -y; the columns' leg and lamp turn the same way; the France fence's wall is taken to follow the
  same naming). Such a prop draws variant (own - 1 + step) mod 4 + 1, in its season, with its shadow, instead of the
  mirror. The box's `01` to `04` are four different things (lines and zigzags), not sides: left on the mirror.
  Bench `02` is brown where `01`, `03` and `04` are green; it is drawn anyway (the 2003 side, another colourway).
- **Relighting mirrored props: not done.** M005 relit a mirrored sprite by per-class gains from the blocks' shading
  classes (bk-views); the engine has no classes for a prop's pixels, so it is not short. Mirrored props keep their
  lit side flipped at odd steps (S03's rough edge).

### The tiers (S04)

`zig build camera-turn-units-game-reads-it` (`tools/zig/camera_turn_units_game_reads_it.zig`, about 4 minutes on
win-home): a map written from road3d.xml with units of player 0 on rings a quarter turn takes onto themselves, each
facing along its ring (map Direction = its eighth times 8192): German snipers (one soldier, half health so the bar
shows) at seven of the eight eighths of an inner ring, T-34s at the even and 5 cm Pak 38s at the odd eighths of an
outer ring. A quarter turn takes the unit at eighth e to eighth e + 2 and shows it as the 2003 camera shows a unit a
quarter turn on, which is the unit standing there at step 0: each unit is scored against the step-0 frame at the
place it moves to. The game is paused (SPACE, `runGameWith`) before the shots: unpaused, idling soldiers scored IoU
0.5 to 0.73 against any facing. Measured (win-home, Windows x64, debug install):

- snipers: IoU 1.000, colour 0.00 at every step; their facing not shifted 0.518 to 0.668; the inner ring's gap
  moved with the turn (0 pixels drawn where it went);
- T-34s: IoU 0.999 to 1.000, colour 0.01 to 0.15 (lit as the step-0 tank of that facing: the sun turns);
- Pak 38s: IoU 0.875 to 0.996, colour 1.2 to 14.1 over three runs (the gun and its ammunition box match; its
  crew stand in animations whose phases differ from gun to gun); floors 0.85 and 16;
- tank shadows (the frame with shadows darker than one without, terrain on): IoU 1.000 against the step-0 shadow
  at the turned place, 566 to 743 pixels; guns' shadows 0.50 to 0.99, reported only (the crews' poses differ
  between the two runs);
- Remastered off: the key changed 0 unit pixels.

`camera-turn-world-game-reads-it` gains one run (now about 7.5 minutes of Game runs plus its compile): benches and
wooden columns with legs, variants 01 to 04 two eighths apart on the ring, and line spans of the wooden little
bridge along x and y alternating on an inner ring with eighth 6 empty. Measured: every bench and column IoU 1.000,
colour 0.00 at every step, its own picture 0.020 to 0.447; bridge spans 1.000 (`_02` turned onto `_01`'s line),
0.958 (`_01` onto `_02`'s, colour 2.7) and 0.950 at the half turn (colour 2.9: the girders' places round to other
pixels), against 0.49 for the 2003 picture at the turned place (S03's behaviour); the gap moved with the turn. The
mirrored prop is now Swing01 (1.000, not mirrored 0.145). The dessau scene's blocks went from 20.4 / 19.4 / 17.9 to
15.5 / 19.8 / 11.7 (its bridge and its units now turn). Remastered off, fences, props and bridge spans: 0 pixels
changed.

### Rough edges left (S04)

- Bridge begin and end spans are measured only through the dessau scene: a lone span's turned picture is another
  variant's or the other end's, a tile longer or narrower in the shipped kinds, of which a ring of lone spans holds
  no step-0 picture.
- The guns' crews and their shadows are not held to their pixels (animation phases); passengers' bars, unit status
  icon rows, directional effect sprites, tracks and gun traces turn by construction but are not captured.
- Mirrored props are not relit; the France fence's side order is assumed from the other families'.
- A tier's Game run that asserts waits for its 240 s timeout (an assert dialog), which can push a tier past 10
  minutes; it then fails, as it should.

## Draw order, picking, scrolling, the minimap, saves and replays (S05, 2026-10-27)

### What was found (S05)

- **Draw order** needed no change: a sprite's depth comes from the turned view matrix (`relpos.z`) and S01's turned
  `fZBias2`, and the z-buffer sorts the rest. Measured below.
- **Scrolling** needed no change: the arrow keys and the screen's edges move the anchor along the turned yaw's axes
  (S01), and the trackpad pan goes through `GetPos3`, which projects through the turned view. Measured below.
- **Picking a sprite** (`CSpriteVisObj::IsHit`) tested the 2003 picture's rectangle at the zero cross, so a mirrored
  prop (S03) was picked by its unmirrored outline. A flat-turned terra object has the same test, but the game never
  picks terra objects (`CWorldClient::UpdatePick` stops at fences).
- **A frame selection** (`CScene::Pick` by rectangle) chose the cells to look in with `SelectPatches2`, whose
  rectangle is built from the 45 degree view's screen axes: turned, it looked in the wrong cells.
- **The minimap** drew the 2003 picture with the view frame of the turned view on it (the screen's corners on the
  ground, a turned shape); its frame clipping (`GetVerticalClippedScreenEdge` and the horizontal one) assumes which map
  edge each screen edge can cross at 45 degrees.
- **Ground under the screen's centre.** `CScene::GetPos3` asks the AI for the line of sight's meeting with the
  terrain, through `IGFX::GetViewVolumeCrosses`, which the GPU backend leaves empty (`GraphicsEngineGpu.cpp`); so
  every screen point is taken on the plane at height 0 (orders, the minimap frame), at every step including step 0.
  Not changed here (the 2003 behaviour on hills needs that stub filled; outside this slice).
- **Saves.** The step is a `GFX.*` var, which no save carries. A load reads the mission interface back and then
  runs its `Init`, which puts every mission at step 0.
- **Replays.** `-sh<file>` records the commands, `-lh<file>` plays them (a file name ending in `.xml` is taken for
  the map). Every `-lh` play stopped with a UBSan panic before its first segment: the XML reader takes each field's
  present value first (`CTreeAccessor::AddIntData`), and `CGroupCommand::bPlaceInQueue` was indeterminate (fixed,
  with `CShowAreasCommand::bShow`). The history holds commands only; nothing of the view.
- **Multiplayer.** `NRemastered::Enabled()` is false in multiplayer (gameplay rules must match on every machine),
  so the turn key did nothing there. `playersCameraAnchors` are world units (a tile is 32 sqrt 2), and the shipped
  multiplayer maps put each player's anchor near the player's own corner or edge.
- **The controls screen** lists no keys (no text names the zoom or turn keys), so only `defconf.cfg` changes.

### Decisions (S05)

- **Turning back: `,`**, the command `camera_turn_back` in `game_mission` (`MC_CAMERA_TURN_BACK`), a quarter turn
  the other way (step - 1 mod 4). BK_AUTO_UI names it `COMMA` (a comma separates the schedule's entries).
- **Who may turn: the player's own Remastered option** (`NCameraTurn::Allowed`, the option var itself), also in
  multiplayer and in a replay of either mode: the step is local view state. Gameplay rules stay behind
  `NRemastered::Enabled()`.
- **The pivot is the ground under the screen's centre** (`NCameraTurn::GroundUnderCentre`): walking the centre's line
  of sight down from the eye against `ITerrain::GetHeight` (the heights units stand on), the first ground it meets.
  `CInterfaceMission::TurnCamera` turns the anchor's offset from that point with the view, so the point stays under
  the centre; on flat ground it is the anchor, as before. It does not use `GetPos3` (above). Where a hill hides the
  point from the turned eye, the point under the centre is the hill: a turn shows what is in front.
- **Picking what is drawn:** `SBasicSpriteInfo::UnturnOffset` takes a screen offset from the zero cross back into the
  2003 picture (the flat turn undone, then the mirror), for the point pick and the rectangle pick of a sprite. A
  frame selection turned looks in every cell of the box around its rectangle's ground corners (as wide as
  `SelectPatches2`'s), and `IsHit` decides.
- **The minimap turns with the view** (chosen over a fixed picture with a turned frame: the minimap then shows the
  map as the view does, the frame keeps the screen's upright shape, and a player's own corner is at the bottom of
  both). `CUIMiniMap::PointToTextureMiniMap` turns every map point about the map's middle by the step before the
  2003 layout (`ProjectMiniMap`), and `TextureMiniMapToPoint` turns a click back, so the picture, the war fog, the
  units, the markers, fire ranges, circles, the frame and the clicks all follow one rule. A turned map keeps the
  diamond's bounding box (its width is x + y cells either way), so it fits the frame. Radii of circles are measured on
  the 2003 layout (a circle is the same turned); a plane's altitude still lifts it up the picture; turned, the frame's
  edges are clipped to the map as segments (`GetClippedEdge`, Liang-Barsky); the resampled picture is made again when
  the step changes (`Draw`).
- **Saves:** the mission interface writes the step as chunk 15 only when it is not 0, so a save at the 2003 view is
  written as before; a load keeps the chunk's step (0 without it) and sets it on `CMD_LOAD_FINISHED`, once (the
  settings screen sends that command too and must keep the step).
- **The multiplayer start step** (`NCameraTurn::StartStep`): with the option on, a multiplayer game starts each
  player's view at the step that puts the player's corner, its camera anchor's offset from the map's middle, at the
  bottom of the screen. Screen down is world (1, -1) at step 0 and step k shows an offset where step 0 shows it turned
  k times by (x, y) -> (-y, x); the step that points the corner most nearly down wins, step 0 on a tie (no anchor,
  or one on the middle). A replay of a multiplayer game loads as one (`MultiplayerGame` from the history), so it
  starts at the step of the player it shows; turns made while playing are not recorded (view state). A single player
  mission starts at step 0, as in S01 (its anchor is where the designer put the opening view). `BK_MAP_TRACE` prints
  the rule's step for every mission (`start turn <k> (applied | single player: 0)`).
- **The step stays out of the game state:** nothing the AI runs reads it (the AI's war fog rectangle and the
  visibility queries the client makes read, S03). The proof is a replay played at two steps (below).
  `BK_AI_STATE_TRACE` prints the multiplayer checksum's terms of every unit (centre, direction, HP, morale) as a CRC
  once a second of game time.
- **Harness:** BK_AUTO_UI gains `pick=<x>x<y>[x<step>x<n>]` (`TracePick`: what the cursor picks there, or on a grid),
  `drag=<x1>x<y1>x<x2>x<y2>` (a frame selection), `anchor` (the anchor, the ground under the centre and the step),
  `key=<name>*<frames>` (a key held) and `COMMA`; `TraceSelection` lists each selected unit or building by name and
  place (`BK_SELECTED:`).

### The tiers (S05)

`zig build camera-turn-control-game-reads-it` (`tools/zig/camera_turn_control_game_reads_it.zig`, about 5 minutes on
win-home):

- **control** (road3d, objects only; snipers of player 0 at eighths 0, 2, 4 of a ring, Swing01, E_House01_1): at every
  step, every point of a grid well inside each drawn picture must pick it; a click where sniper 0 is drawn must select
  it alone; a frame drawn around where snipers 0 and 2 are drawn must select exactly those; the arrow key, the right
  screen edge and a trackpad swipe must move the view along the screen's right as the turn lays it on the ground; at
  step 3 sniper 0 is ordered to a point clicked where the turn draws it.
- **minimap** (the shipped coldwinter, large enough that the frame lies inside the map): with the view on the map's
  middle the frame must keep its step-0 shape, the picture must be the step-0 picture turned about the minimap's
  middle, and a minimap click must bring the frame to the clicked point.
- **hill** (road3d with a hill of height 120): the ground under the centre through three turns and one back.
- **draw order**: four clusters (a shed, four snipers in front of and behind it, four trees); the middle one at steps 0
  to 3 against the others, the middle one turned 1, 2, 3 times (places, unit facings, the shed's own facing) at step
  0, paused, the pause line left out.

Measured (win-home, Windows x64, debug install):

| | step 0 | step 1 | step 2 | step 3 |
|---|---|---|---|---|
| picks inside Swing01 / E_House01_1 / sniper (recall) | 17/17, 339/341, 15/15 | 17/17, 341/342, 21/21 | 17/17, 339/341, 19/19 | 17/17, 246/248, 18/18 |
| of the swing's, off its 2003 outline | 0 | 9 | 0 | 9 |
| click / frame selection | sniper 0 / 0 and 2 | same | same | same |
| key, edge, swipe: cos to the screen's right | 1.000, 1.000, 1.000 | 1.000, 1.000, 0.999 | 1.000 each | 1.000, 1.000, 0.999 |
| minimap frame IoU on the middle; picture turned / not | 1.000 | 1.000; 12.4 / 29.3 | 1.000; 14.4 / 40.8 | 1.000; 12.8 / 30.5 |
| minimap click -> frame's middle | 173,686 -> 172,685 | 149,658 -> 148,657 | 93,670 -> 92,669 | 117,698 -> 116,697 |
| hill: ground under the centre, from step 0's | 0.0 | 1.2 | 1.0 | 1.7 (2.0 back at 2) |
| draw order: pixels differing / drawn (against step 0's shot) | | 0 / 28 667 (0.52) | 0 / 22 681 (0.47) | 0 / 27 861 (0.52) |

The order at step 3, clicked at 776,441: the sniper walked to 1.7 world units from the clicked ground. The house's
two or three missed points of three hundred lie on its picture's ragged edge (a complex sprite is picked by its
squares). On the hill (37.7 high under the centre) the 2003 pivot would move the point 92 world units a turn. The house
at step 3 stands partly under the message line, where no point is counted. A minimap click lands 140 to 200 world
units from step 0's click at the other steps: the click is a whole pixel and the minimap's middle is known to a
pixel, and the turn doubles an error along x; the frame lands on the clicked pixel at every step.

`zig build camera-turn-state-game-reads-it` (`tools/zig/camera_turn_state_game_reads_it.zig`, about 7 minutes with a
Game rebuild):

- **save and load:** a mission saved at step 2 and again at step 0; the first loads at step 2 at the saved anchor with
  0.0046 of the view's pixels differing from the shot before the save; turned once more (step 3), the second loads at
  step 0.
- **replay:** recorded at step 1 (the sniper clicked and ordered where the turn draws them; it walked to 2.2 world
  units from the clicked ground) under a T-34's fire; played at step 0 and turned back and forth with the view moved
  away: 17 of 17 seconds the same units' state (17 distinct states, units 12 down to 7), while the recording run itself
  (another random seed) matched for 1 second only.
- **multiplayer start step:** the player's anchor in each corner of road3d: (+, -) step 0, (-, -) 1, (-, +) 2, (+, +) 3,
  each as expected; every single player mission started at step 0.

### Other tiers (S05)

Run on win-home (Windows x64, debug), one at a time, after the last engine change: `camera-turn-game-reads-it` (buildings
IoU 0.993 to 1.000, terrain blocks 2.91 / 0.13 / 2.84), `camera-turn-world-game-reads-it` (dessau ground 1.99 / 2.23 /
2.44, lifts 1, 1, 2; scene 15.5 / 19.8 / 11.6), `camera-turn-units-game-reads-it` and `building-views-game-reads-it` pass;
`remastered-game-reads-it`, `mod-compat-game-reads-it` and `mod-language-game-reads-it`: 13 of 17, the 4 failures the
known hb-view `l10n_measure` tests (`mod-language-game-reads-it` takes about 18 minutes with its language mods, so it was
run in the background and waited for). Scene and UI code the Map Editor shares changed (its step stays 0):
`test-map-editor-engine map-editor-smoke` in one call, exit 0 (6.5 minutes). `camera-turn-control-game-reads-it` ran again
after the load fix with the same numbers. The editor bridge's own code is untouched, so `test-editor-bridge` was not run.

### Rough edges left (S05)

- **The multiplayer start step is applied by code only:** no tier runs a multiplayer game (no harness for two Games);
  the rule is measured through `BK_MAP_TRACE` on single player maps, and a multiplayer replay's view of each player is
  not run either. That the step never reaches the network rests on the replay proof (the step is in no command, and
  the multiplayer stream carries commands and checksums only).
- **Ground on hills** is the plane at height 0 for every screen point (`GetViewVolumeCrosses` is empty on the GPU
  backend): orders and the minimap frame on raised ground land off the clicked ground at every step, step 0 included.
- **Draw order** is measured with infantry, trees and a building; bridges are not in the clusters (their spans are other
  variants' pictures, S04).
- The minimap's resampled picture is made again on each turn (not timed); a turned frame is clipped by the new segment
  clipping, the 2003 one still at step 0.
- A replay records no turns made while it was recorded; a single player replay starts at step 0.

## The Map Editor turns buildings by the same rule (S06, 2026-10-27)

### What was found (S06)

- **The Map Editor draws with the Game's own objects.** Its bridge runs the AI (`CAIEditor`) and a `CWorldBase`, so a
  placed building is a `CMOBuilding` and a prop a `CMOObject`, drawn by the same code as in the Game. Its camera step
  stays 0. Before S06 its Q and E turned a selected object by a sixteenth (`rotate_step`); on a building or a prop the
  turn was refused ("the engine would not take that placement"), because the AI's `CGivenPassabilityStObject::GetDir`
  is 0 whatever it is told.
- **The AI's stats belong to the database's module.** The stats are polymorphic and their virtual functions live in
  `Main` (`RPGStats.cpp`), so another module cannot copy them (the copy's vtable is missing at link time).
- **Static placements** reach the client through `AIUpdatePlacement`, not `SetPlacement`, and carried `GetDir()`.
- **Every click in the Game landed on the plane at height 0** (S05): `GFXGPU`'s `GetViewVolumeCrosses` was empty.

### Decisions (S06)

- **One rule, shared.** `NCameraTurn` (`Main/CameraTurn.h`) gains `FacingCounts()` (Remastered on, or the Map Editor:
  the `editor` var its bridge sets), `IsFourSided` and `FourSidedPath` (moved from `MOObject.cpp`), and
  `StandingTurn(path, building, direction)`: the quarter turns an object stands turned by, its facing where facings
  count and its picture turns with it. The Game's drawing, the AI and the editor bridge all call these.
- **Where turned art must exist:** a building turns only to a side its variant has pictures for (`<variant>_r<k>\1.san`,
  `ModelPath`'s own test); the editor refuses any other turn with `"<name>" has no pictures of that side (the Resource
  Editor's Generate sides makes them)`, so it never shows a footprint its picture does not match. Facing 0 always
  exists. A map that holds such a facing anyway (written by hand) draws and lays the building as in 2003 (its picture
  falls back, and `StandingTurn` is 0). A prop of four sides always has its four variants.
- **The map stores the facing as the object's `Direction`**, a multiple of 16384 (0 faces +y, a quarter is
  `(x, y) -> (-y, x)`, the side convention). Q and E step by a quarter on a building or a prop of four sides
  (`BkEditorTurnStep`, asked by the Selector and the Placer), a sixteenth on everything else; the bridge takes the
  nearest quarter of any turn of such an object (the direction wheel, the Properties angle). The Place tool's ghost
  shows the side the placer's direction gives (`SetGhostInSession`). An object placed with a direction between
  quarters keeps that number in the map and is drawn and laid at the nearest quarter (`Facing`).
- **The footprint and points turn with the picture (S02's rough edge): turned at load, by bk-views' rule.** Rather
  than reading the `_r<k>` folder's turned `1.xml` (a second stats object per variant that the database does not
  know), `SObjectBaseRPGStats::GetTurned(k)` (overridden for buildings and props in `RPGStats.cpp`, where the stats'
  vtables live) makes a copy turned k times: the passability and visibility grids with their origins (`turnGrid`'s
  formula: cell (x, y) is cell (y, h - 1 - x), origin (h * TILE - oy, ox)), each entrance's and fire slot's position
  turned, each slot's direction plus 16384. The copies are owned by the stats they come from (`SStandingTurns`), so
  they live and die with the database. `CAILogic::AddObject` builds a building or a prop with
  `NStatsTurn::Turned(stats, NStatsTurn::TurnOf(desc, Direction))`; `CGivenPassabilityStObject::Init` turns the
  armour's front (`boundRect`'s axis) with it and `GetDir` answers the turn (16384 k), so a hit's side is taken from
  the turned front. Fire points, smoke points and direction explosions are the client's (effects) and are not turned.
- **When the AI turns:** when the map loads with Remastered on (the option is on the main menu only, so a mission runs
  in one mode), never in multiplayer (`NRemastered::Enabled()` is off there), a replay in its recorded mode. The
  drawing follows the option live (S02); a change of the option during a mission (the game's menus offer none) would
  change the picture and not the footprint.
- **Saves:** a building or prop standing turned writes the database's stats by name and its turn (chunk 41 of
  `CBuilding`, 5 of `CSimpleStaticObject`, only when not 0) and turns them again when read; the map Direction is chunk
  9 of `CGivenPassabilityStObject` (only when not 0). S02's chunk 41 of `CBuilding` (the map Direction) moved there.
- **The AI keeps a prop's map Direction (S03's rough edge)** for `SGVOGT_OBJECT` props, as for buildings; the client
  hears it through `GetPlacement` (new objects and placement updates alike) and a prop of four sides draws variant
  (own - 1 + facing + step) mod 4 + 1. Every prop's and building's sprite stays at direction 0, as 2003 had them.
  Fences keep their direction in their FrameIndex (the Fence tool sets it), as before.
- **The Map Editor's turn** (`CAIEditor::TurnObject` -> `CGivenPassabilityStObject::TurnForEditor`) unlocks the old
  tiles, swaps the stats for the turned ones, lays them again and tells the client (`ACTION_NOTIFY_ST_OBJ_PLACEMENT`;
  `CMOBuilding` and `CMOObject::AIUpdatePlacement` now redraw the side from the Direction). A turned footprint that
  would leave the map is refused, as a move is.
- **Clicks on hills (S05's rough edge):** `GraphicsEngineGpu::GetViewVolumeCrosses` is `CGraphicsEngine`'s: the
  inverse of viewport * projection * view at the time of the call, so `CScene::GetPos3` meets the terrain through
  `IAILogic::GetIntersectionWithTerrain` as in 2003, at every step, step 0 included. The Map Editor keeps its picks on
  the plane at height 0 (`ScreenToWorld` asks `GetPos3` with `bOnZero`), as it always did: its brush outline and
  `WorldToScreen` are drawn at z = 0.
- **Harness:** BK_AUTO_UI `ground=<x>x<y>` (`TraceGround`, the ground point a click there finds); the editor's
  `do=camera_at:<x>:<y>` (the view centred on a world point).

### The tiers (S06)

`zig build camera-turn-editor-game-reads-it` (`tools/zig/camera_turn_editor_game_reads_it.zig`, about 7 minutes on
win-home): bk-views makes the turns of e_ctownhouse01_2 and e_frenchshed01 into a scratch mod; a map from road3d.xml
holds two town houses, the shed and Bench01 at facing 0, each 300 AI units along both axes from the middle (no picture
comes near another at any step). The installed Map Editor (hidden, BK_EDITOR_AUTO, the mod loaded) selects each
(`band_select`), turns it with Q and E (the town houses to facings 2 and 3, the shed and the bench to 1, `expect=angle`
after each), places E_House01_1 (no turned pictures), presses E and must refuse ("pictures" on the status line, angle
0), deletes it, takes the frame around each object and saves the map as XML (Check Map clean: the objects belong to
the neutral player 2). The Game then plays the saved map:

- **editor:** each object's side is found in the editor's frame (the window with its panels and the ground) by its
  colours: mean colour difference 0.00, 0.14, 0.00, 0.00 for the two town houses, the shed and the bench; any other
  side at the same place 34 to 58. The saved map holds Direction 32768, 49152, 16384 and 16384.
- **on** (Remastered on, the camera on each object, steps 0 to 3): every object shows turn (facing + step) mod 4: the
  town houses IoU 0.998 to 1.000, colour 0.00 to 0.18; the shed 0.994 to 1.000, 0.00; the bench (its family's variant
  of that turn) 0.946 to 0.995, 0.00 (floor 0.9 for a prop, whose outline is a few pixels of edge); the best other turn
  0.16 to 0.47.
- **off** (Remastered off): every object shows its 2003 picture (IoU 0.954 to 0.998, offset within a pixel) and the
  turn key changes 0 pixels between the message line and the panels.
- **ai** (a sniper added to a copy of the saved map; the option set before the map loads, by the drawing run of that
  mode in the same profile): ordered along a line 50 AI units in front of the shed, which crosses the shed's 2003
  footprint and misses its turned one, then into the shed:

  | | largest distance from the line | samples in the 2003 / turned footprint | entered at, from the nearest turned / 2003 entrance |
  |---|---|---|---|
  | on | 10.2 | 15 to 17 / 0 | 0.9 to 30.5 / 72.8 to 93.4 |
  | off | 71.0 to 72.4 (it walks around) | 0 / 9 to 10 | 93.0 to 116.7 / 0.8 to 31.4 |

  The footprints are the AI tiles the shed locks (its 1.xml origin in AI units on 32-unit tiles: 2003 x -224..0,
  y -8..120 from its place; turned x -128..0, y -232..-8). A soldier goes in within a tile of the entrance it walked
  to (floors: 40 to its own side's, 60 from the other side's). The values are the spread over five runs; the last,
with another checkout's Game tiers running on the same machine, took 17 minutes instead of 7.

`camera-turn-control-game-reads-it`'s hill run gains clicks: with each anchor trace, the ground at the screen's centre
and at a point on the slope (611, 333). Measured: the centre's ground 1.9 to 2.7 world units from S05's
`GroundUnderCentre` (the AI meets the terrain in its own height steps); the slope's ground drawn by the turned 2003
camera within 1.1 to 1.8 pixels of the click, at height 63.6, 55.6, 12.1 and 3.6 at steps 0 to 3 (the plane answered
0 at every point). At step 0 a sniper ordered to the slope point walked to 3.6 to 6.8 world units from the clicked
ground, 103 to 105 from the point at height 0 the port answered before.

### Other tiers (S06)

Run on win-home (Windows x64, debug), one at a time, after the last engine change but the save fix (which only skips
re-turning stats saved at turn 0): `camera-turn-game-reads-it` (391 s), `camera-turn-world-game-reads-it` (448 s),
`camera-turn-units-game-reads-it` (320 s), `camera-turn-state-game-reads-it` (454 s) and `building-views-game-reads-it`
(295 s) pass. `remastered-game-reads-it`: 13 of 17, the 4 failures the known hb-view `l10n_measure` tests; its first
run (before the save fix) hung in the `save-off` Game, whose game time stood at 50 ms from the mission's start (the
main thread drawing, no load and no assert), and was killed after 25 minutes; the run after the fix passed in 7 minutes.
Map Editor: `test-editor-core`, `test-map-editor-view`, `-panels`, `-auto`, `test-map-editor-engine` (351 s),
`map-editor-host-check` (219 s), `map-editor-smoke` (109 s), `map-editor-auto` (158 s), `map-editor-m3-auto` (1436 s,
with the M1 and M2 scenarios it waits for) and `map-editor-game-reads-it-m3` (1303 s, with its siblings) all exit 0.
RPGStats.h changed for every module: `install-resource-editor` builds, `resource-editor-smoke` passes (64 s).
`resource-editor-auto-bdg` passes (95 s). `test-editor-bridge` in its five CI shards (the bridge changed): 841, 1421,
1046, 501 and 1456 s, all exit 0 (each longer than one 10-minute foreground command, so run in the background and
waited for, one at a time).
The editor's UI text did not change (the refusal is the bridge's message, which the lang files do not hold), so the
ten lang files and the l10n tiers were not touched.

### Rough edges left (S06)

- **Armour sides and fire slots** turn by construction (`boundRect`'s axis, the slots' positions and directions) and
  are not measured in a capture; the observation places a building computes from its slots follow them.
- **A building's client-side points** (fire, smoke and direction explosions, a slot's gun flash, drawn from the
  database's stats) stay where the variant's own 1.xml puts them, at every camera step (as in S01 to S05).
- **The Map Editor's turned buildings in the editor itself:** the AI's turrets and observation places of a building the
  editor turns are not rebuilt (nobody fires in the editor; the Game builds them turned when it loads the map).
- **Mid-mission option changes** (no game menu offers one) would turn a building's picture and not its footprint.
- **The editor's picks stay at height 0** (its own convention); only the Game's clicks meet the terrain.
- A soldier enters a building within a tile of its entrance (0.8 to 31.4 AI units measured), so the tier's entrance
  floors are a tile wide.
- `remastered-game-reads-it` hung once (above), not seen again; nothing in S06 is known to cause it.

## The maintainer's first hand test (S07, 2026-10-27)

Branch `fix/camera-turn-hand-test`, made from main right after `feat/building-views` was merged (94a6b6d70). The
maintainer played the build (Remastered on, the camera-turn mod) and reported four problems with screenshots, plus six
known rough edges. Brief item 4 (the barn's ramps, bk-views' generator and its gate) went to another agent in its own
worktree; it is not in this section.

### Step 0: the merged tree (S07)

On win-home (Windows x64, debug install), one at a time: `install-game install-map-editor install-resource-editor` and
`l10n-check` build. `test-l10n-check`: 81 of 82; `fit_font_missing` expects `no-fonts/SHA256SUMS` and bk_text names
it with Windows' separator (`std.fs.path.join`). The test and `BkText` are byte for byte main's (the merge took them
unchanged; CI runs this tier on Linux only), so it is not merge breakage; left as found. `camera-turn-game-reads-it`
(389 s), `building-views-game-reads-it` (290 s) and `replay-game-reads-it` (455 s) pass. `remastered-game-reads-it`
with hb-view on PATH: the first run 16 of 17 (the `load-on` Game's click on the truck after loading an OFF save
selected nothing), the rerun 17 of 17, the four `l10n_measure` tests passing for the first time on this machine. No
`fix(merge)` commit was needed.

### Item 1: "buildings do not turn" (S07)

- **Where the screenshots come from.** The village (a church with a clock and a tower, red half-timbered houses on a
  bending road) is Poland's (the first German mission; tutorial1 has the same map) at the half turn: Poland's village
  at step 2 is that picture, house for house. The camp with barbed wire, watch towers and tents is the multiplayer map
  deathzone. Found with `bk-map to-xml Data/Maps` and the objects.xml names of the buildings on the contact sheet.
- **What the Game does.** Every one of the village's buildings draws its `_r<k>` pictures at every step on Windows:
  `camera-turn-village-game-reads-it` turns four of them (e_jettybuilding_4, the church; e_house02_2, e_house01_2,
  e_house09_1) with `bk-views side` into a scratch mod and finds each one's own turn at every step, better than any
  other turn of it, at its turned place (below). The lookup is case-safe: the mod storage is a common file system
  that lowercases every name it enumerates and every name it is asked for, so `buildings\Europe\Summer\E_House02_2_r2`
  finds `buildings/europe/summer/e_house02_2_r2` and any other spelling. `test-map-files` now proves it under an exact
  comparison: a fixture mod (`tools/zig/fixtures/camera-turn-paths`) holds `Buildings/Europe/Summer/E_Test_1_r1` and
  `.../e_test_1_r2`, and `NCameraTurn::ModelPath` finds turns 1 and 2 and falls back at turn 3 (CI's Linux file system
  compares names exactly).
- **What remains is the pictures.** What reads as "the same side at every step" is how M005's generated sides look:
  a wall or roof plane no 2003 picture sees borrows the seen opposite one, so the back of a house shows its front's
  chimney, dormers and gable again, and e_jettybuilding_4's half turn shows the clock gable where its cross wing should
  come towards the viewer. Their outlines do differ (another turn's IoU at the same place 0.19 to 0.40), so the engine
  is not showing one picture. That is bk-views' generator, the other agent's scope (with item 4).
- **Fixed in the engine:** a turn the data holds no pictures of was drawn as the building's own side without a word,
  which looks exactly like a mod not loaded or a batch not run. `CMOBuilding::GetModelPath` now writes
  `camera turn: no pictures of <variant>_r<k> (its turn k); drawn as its own side` to the log, once per variant and
  turn.

### Item 2: "positions off, differently per resolution" (S07)

- **The buildings are exact.** `camera-turn-village-game-reads-it` measures each house's zero cross against the turn
  of the 2003 camera (an offset (dx, dy) from the centre (w / 2 - 1, h / 2 - 1) goes to (2 dy, -dx / 2) per step) in
  windows of 1024 x 768, 1280 x 1024 and 1920 x 1080: the best place within 6 pixels is the predicted one, offset 0,0,
  for all four houses at all four steps at all three sizes (IoU 0.993 to 1.000, colour 0.00 to 2.08).
- **The ground was not.** Its patches are laid from the map corner's projection cut to a pixel (`int`), and with the
  camera snapped that place is a whole pixel plus a float error either side (traced in 1024 x 768: 812.0003, -128.0001
  at step 0; 211.9998, 896.0002 at step 2; the two add up to the screen's size, a half turn being the reflection about
  (w / 2, h / 2)). At the half turn the cut fell on the other side of the pixel at some sizes: the ground stood a pixel
  low in 1024 x 768 and right in 1280 x 1024 and 1920 x 1080 (9 x 9 block difference to step 0 reflected 0.97 at no
  offset, 0.11 one pixel down; 0.08 at no offset in the other sizes). So houses stood a pixel off their ground, at some
  window sizes only.
- **Fix:** at the half turn the corner is laid on the 2003 cut's pixel reflected, `nScreen - 1 - int( nScreen - place )`
  (`GroundPixel`, `Scene/TerrainInternal.cpp`, for the patches and the war fog), which reproduces the 2003 cut's error
  instead of making its own. Rounding to the nearest pixel was tried first and measured worse (a pixel off at every
  size), and so was `ceil( place - 0.001 ) - 1` (1920 x 1080 a pixel high): the error is real float error up to a few
  thousandths at these magnitudes, and only the reflected cut agrees with it everywhere.
- **Tier:** `camera-turn-ground-game-reads-it` (new step, same file) shoots river3d's ground alone at the three sizes:
  step 2 against step 0 reflected, best offset 0,0 with 0.08 to 0.09 at all three. The odd steps are reported only:
  their tiles show pictures drawn upright for the screen, so a reflection between steps 1 and 3 does not reflect the
  grain and no offset stands out (2.5 to 2.8 everywhere, within 0.15 of each other).

### Item 3: "fences hang over in the opposite view" (S07)

- **Cause.** A 2003 fence segment's zero cross is at one end of its footprint, not its middle: every shipped fence's
  centre segments are 1 x 3 cells with origin 16, 16 (directions 0 and 2) or 3 x 1 with origin 80, 16 (1 and 3), AI
  units, so the footprint's middle is (0, 32) or (-32, 0) from the zero cross (the two hedges and the metal net are
  half a cell off that). S03 drew the segment of direction d + k at the own segment's zero cross; at steps where the
  turned own middle and the drawn segment's middle differ (the half turn for every direction, and one odd step) the
  picture ran from the zero cross the other way from the footprint: a whole segment off its line.
- **Fix:** the drawn picture moves by R^-k of (R^k m(d) - m(d + k)) (`CMOObject::ShiftPicture`, the footprint middles
  from the segment's passability and origin), so its footprint's middle lies on the own one's turned; placement,
  `GetPlacement` and a damaged segment's new frame keep the shift (saved as chunk 10 while turned).
- **Tier:** `camera-turn-world-game-reads-it` now expects each VillageFence segment's picture on its own footprint
  turned (the shift from the fence's 1.xml, `fenceShift`, unit-tested): IoU 1.000, colour 0.00, offset 0,0 at every
  step; the S03 placement, where the shift is not 0, scores 0.061 to 0.097. The ends of a segment are on the turned
  line because its footprint, which is the line, is laid on the turned footprint.

### Items 5 to 10 (S07)

- **5, fire, smoke and flashes.** A building's points (1.xml `WorldPosition`) are 3D places on the building, so the
  camera step needs nothing: the turned view draws them where the turned picture shows that part. What was wrong is a
  building standing turned by its own facing (the Map Editor's Q and E): its points stood at the variant's unturned
  places. They are now turned by its standing turn (`NCameraTurn::StandingTurn`, as the AI turns its footprint and
  slots), their directions with them, and a slot's flash-or-sound choice reads the slot's direction as the view sees
  it. Not captured (an effect's particles are not placed by a tier yet).
- **8, bridge begin and end spans.** Tried: lay the drawn span's footprint middle on the own span's turned, as for
  fences. Dropped: a shipped bridge is a begin and an end span at the same point (dessau's AsphaltBridge_01 and _02:
  frame 1 and frame 4 at one place), so the spans meet at that point in the river, and S04's choice (the drawn span
  from the shared point) keeps that junction exact and leaves the length difference of the 2003 variants (up to a
  tile) at the outer end, on the bank. Centring splits that difference between the junction and the bank, and in
  the dessau scene at the half turn the near railing of the bridge across the river then lost half its run; with
  S04's placement back it is whole (`camera-turn-world-game-reads-it`'s line spans unchanged either way: 0.950 to
  1.000). Open: only spans of the right length (generated ones) make both ends fit.
- **6, armour sides and firing positions:** not measured in this slice (open). The measure planned: a trace of a
  turned building's turned slots, entrances and armour axis as the AI builds them, compared with `bk-views`' `turnXml`
  of the variant's 1.xml (an independent implementation of the same turn).
- **7, relighting mirrored props and terra objects:** open. The engine has no light information for a sprite to
  relight it with, and bk-views makes sides from building 1.xml and packs only; either is a slice of its own.
- **9, the Map Editor's Q and E on fences:** open. A fence's direction is its FrameIndex, which the bridge has no call
  to change in place (the Fence tool deletes and lays fences); it needs a bridge call and the Selector's key.
- **10, multiplayer:** open. The Game has `-host` and `-connect` (GameSpy staging room), but a two-Game harness would
  have to drive the staging room's screens through BK_AUTO_UI; not done here. The proof stays the replay one (S05):
  the step is in no command and the network stream carries only commands and checksums, so two players at different
  steps run the same commands.

### Item 2, second report: the turned village crowds (S07)

The maintainer's second screenshot (current main, one turn of Poland's village with `.`) shows the church over the
barn and houses crowding, while trees, fences, wells and the road look right.

- **The engine places every picture right.** `camera-turn-poland-game-reads-it` lays seven of the village's buildings
  (the church e_jettybuilding_4, the barn e_wb/01, e_house09_1, e_house03_4, e_house02_1, e_house02_2 and the
  wayside cross e_stella/02) on road3d as Poland holds them, turns each with `bk-views side`, and turns the camera
  with `.` and with `,` in 1024 x 768 and 1920 x 1080: every picture's best place within 8 pixels is its map place
  turned (results below). Poland's three houses 470 to 560 units further north are left out (the village would not
  fit on road3d with room for its footprints).
- **The pictures stood off their footprints.** The 2003 camera cannot tell a building moved along its line of sight
  on the ground (world (1, -1)) and lifted by as much: both draw the same picture. bk-views' fit (and the hand shapes
  made from it) leaves the blocks anywhere on that line; turned, that error is no longer along the line of sight. The
  church's blocks stand (-20, +16) world units off its footprint's middle, 18.2 along that line: invisible at step 0
  (2.5 pixels across, the rest reads as height), 25 pixels sideways after a quarter turn, into the barn.
- **Fix (bk-views):** a turn drawn by the blocks gets its zero cross where the blocks would stand moved along that
  line by what puts their ground box's middle nearest the footprint's middle (`footprintZero`); the rest of the
  offset is the 2003 picture's own and kept. 2003 sprites, mirrored sprites and 2003 siblings keep their zero cross.
  Measured on the europe batch: the church's zero cross moves 26 pixels at odd turns and 13 at the half turn, the
  barn's 12 and 6, the houses' 0 to 8; in the Game the church at step 1 now stands clear of the barn.
- **Keys:** `.` turns the view so the world turns counter-clockwise on the screen (a step k shows (x, y) -> (-y, x)
  k times: the camera goes round clockwise); `,` turns it the other way. The Poland tier presses each and finds every
  building where that direction puts it.
- Seen on the way: E_WB_01 (a storage) placed for no player (Player -1) traps the debug Game at load (illegal
  instruction, a UBSan trap) on a map of its own; Poland's are player 0 or 1. Not chased (not the camera turn).

### The minimap's north mark (S07)

The frame's `S -> N` on its upper left bar (painted in `ui\missionpanels`) points at the map's north, world +y (up and
right at step 0). The minimap turns with the view, so north on the screen is +y turned k times: up and left at step
1, down and left at 2, down and right at 3. `CUIMiniMap::DrawNorthMark` draws the mark's band from the texture (Remastered
steps only; step 0 draws nothing, the 2003 frame):

| Step | North on the screen | The mark |
|---|---|---|
| 0 | up, right | the 2003 frame |
| 1 | up, left | on the upper right bar, mirrored (N <- S); the left plate's letters painted over in its yellow |
| 2 | down, left | on the upper left bar, turned half round |
| 3 | down, right | on the upper right bar, upside down; the left plate painted over |

The band runs between (52, 26)-(52, 35) and (86, 9)-(86, 18) of the texture; the right bar is the left one mirrored
about x = 135 (the minimap window stands at (6, 3) of the panel, whose top left is the texture's). Measured by
`camera-turn-ground-game-reads-it` in its 1024 x 768 shots (the interface is scaled in the larger windows): the band
where the turn puts it differs from step 0's by 14.1, 14.9 and 15.0 (mean RGB, the texels resampled) against 36.3 to
42.3 left where it was, and at odd steps none of the 77 dark letter pixels stays on the left plate.

### Tiers run (S07)

On win-home (Windows x64, debug install), one at a time, after the last engine change but the north mark (UI only),
another worktree's bk-views tiers sharing the machine at times:

| Tier | Result |
|---|---|
| `camera-turn-world-game-reads-it` | pass (450 s; fences at their footprints, bridges as in S04) |
| `camera-turn-village-game-reads-it` (new) | pass (250 s) |
| `camera-turn-ground-game-reads-it` (new) | pass (195 to 227 s, with the north mark) |
| `camera-turn-game-reads-it` | pass (391 s) |
| `camera-turn-units-game-reads-it` | pass (246 s) |
| `camera-turn-control-game-reads-it` | pass (311 s) |
| `camera-turn-state-game-reads-it` | pass (442 s) |
| `camera-turn-editor-game-reads-it` | pass (473 s) |
| `building-views-game-reads-it` | pass (438 s) |
| `remastered-game-reads-it` | pass, 17 of 17 (485 s) |
| `test-map-editor-engine map-editor-smoke` | pass (299 s) |
| `test-map-files` | pass (with the case test) |
| after the bk-views zero cross: `test-bk-views bk-views-side` | pass (338 s) |
| after it: `building-views-game-reads-it`, `camera-turn-village-game-reads-it`, `camera-turn-game-reads-it` | pass (297, 257, 394 s) |

`camera-turn-poland-game-reads-it` (new, 1118 s with the machine shared): pass. Of 112 pictures (seven buildings,
four shots, `.` and `,`, 1024 x 768 and 1920 x 1080) 108 are found: 84 at the turned place to the pixel, 24 a pixel
off (12 at step 0 too, where the Game draws 2003's: the map place lands between pixels and the prediction rounds it
the other way), colour difference 0.0 to 19.4 (neighbours in front); the wayside cross is hidden behind the church
at the half turn (4 shots). `.` and `,` give the same picture for the same step.

The full sweep is left to the maintainer; Linux and macOS to CI. The batch output in `zig-out/remastered/Buildings`
was regenerated for europe only (`building-views-batch-europe`, then `camera-turn-mod`); run the other three regions'
batches and `camera-turn-mod` again before playing.

## What the first hand test left open (S08, 2026-10-28)

Branch `fix/camera-turn-open`, made from main at f98294c83 (S07 merged). Each item: the cause, the fix and the tier that
measures it. The bk-views generator (`tools/zig/bk_views.zig`'s side, fit and gate code) belongs to another agent and is
not touched here.

### 1. A storage placed for no player (S08)

- **Seen in S07:** E_WB_01 (a barn, `BuildingType` 1, a storage) with `Player="-1"` trapped the debug Game at load.
- **Reproduced** on road3d with the barn alone: player -1 exits 0xC000001D (a UBSan trap), player 0 loads. The option was
  off at load, so it is pre-existing (the 2003 code path).
- **Cause** (caught in cdb): `CAILogic::AddObject` hands the map's player to `CStaticObjects::AddNewStorage`;
  `CStoragesContainer::AddStorage` asks `CDiplomacy::GetNParty( BYTE )` for player 255 and indexes `playerParty` (players
  0..n) past its end. `IsPlayerExist( -1 )` would read before it.
- **Fix:** a storage of a player outside the diplomacy's table is the neutral player's (`GetNeutralPlayer()`), whose party
  2 `AddStorage` already leaves out of the supply lists.
- **Tier:** `camera-turn-storage-game-reads-it` (`tools/zig/camera_turn_open_game_reads_it.zig`): the barn of Player -1
  on road3d, Remastered off; the Game must exit 0 without a leak and draw it (19 271 pixels drawn around the middle).

### 2. Armour sides, fire slots and flashes of a building standing turned (S08)

- **The trace:** `BK_FIRE_TRACE=1` prints where the AI puts a soldier to fire (`CBuilding::SetFiringUnitProperties`: slot,
  building, its standing turn, the soldier's place, the slot's direction), the side every shot hits
  (`CExistingObject::GetRandArmorByDir`: attack direction and `SRect::GetSide`) and where the client draws a slot's flash
  (`CMOBuilding::AIUpdateShot`).
- **The AI was right.** `SBuildingRPGStats::GetTurned` turns the slots' places and directions and
  `CGivenPassabilityStObject::Init` the armour's front; the tier finds every soldier on its slot turned and every hit on
  the turned side.
- **The client was not:**
  - **Flash, fire and smoke points.** A 1.xml point has two places: `Position`, its ground place, and `WorldPosition`, the
    picture point taken back to some depth on the 2003 camera's line of sight. Over the 5 710 points of all shipped
    buildings the two lie a median 43 world units apart, 153 at the 90th percentile, 405 at most; both give the same
    picture point (screen x to 0.001 px for 5 709 of them). The 2003 view draws `WorldPosition` at the window, so S07's
    "the points are 3D, the camera step needs nothing" was wrong: turned, a flash or a fire is drawn off the wall.
  - **Fix:** `CMOBuilding::PointOf`. With the Remastered option, the point is the one on the same line of sight above
    the ground place: the 2003 camera puts world (x, y, z) at picture y (x - y) / (2 sqrt 2) - z sqrt 3 / 2, checked to
    0.001 px on all 5 710 points, so the point at `Position`'s x, y is raised by the change of x - y over sqrt 6. The
    solved heights are sane: median 1.2, 95th percentile 94.7, 216 for the city hall's tower, -16.7 at the lowest. It is
    then turned by the standing turn. Without the option it is the 2003 point, as before.
  - **Radians:** S07 added the standing turn to the fire and smoke points' directions as 90 degrees a turn, but
    `ToAIUnits` has made them radians: now pi / 2 a turn.
  - **Direction explosions** (`AIUpdateHit`) chose and placed the 2003 explosion point of the unturned building. They
    now choose by the direction turned with it and draw at `PointOf` with the direction turned.
- **A leak found on the way** (pre-existing): `PlayEffect` and `SetFlashEffect` (`Common/PlayEffect.h`) built an effect
  and lost it when the scene refused it. `CScene::AddEffectObject` refuses every effect while effects are off: a
  player's own switch, or the tiers' `BK_SCENE_DISABLE=effects`. A building under fire leaked 1 310 to 1 953 blocks at
  exit, Remastered on or off. The objects are now held in a `CPtr` while they are added: 0 leaked blocks.
- **Tier:** `camera-turn-fire-game-reads-it` (same file). E_FrenchShed01 at its own facing f = 0..3 (Direction 16384 f,
  Remastered on before the map loads, its turns made by `bk-views side` into the scratch mod), a German squad linked into
  it. Around it, placed turned with it: a T-34 in front of its own front (+x), one at its left (+y) and a Soviet squad at
  its right (-y). 24 s of game time each.

  | facing | soldiers put to fire (worst off the slot turned, direction off) | hits on the expected side (front, left, right) | what the unturned front would give | flashes: ground from the soldier, picture point from 1.xml's |
  |---|---|---|---|---|
  | 0 | 19 (1.34 AI units, 0) | 57 of 57 (23, 20, 14) | the same | 9: 0.01 AI units, 0.90 px |
  | 1 | 23 (1.34, 0) | 39 of 39 (17, 1, 21) | sides 1, 2, 0 | 4: 0.01, 0.90 |
  | 2 | 19 (1.34, 0) | 27 of 27 (4, 3, 20) | sides 2, 3, 1 | 14: 0.01, 0.90 |
  | 3 | 24 (1.34, 0) | 18 of 18 (3, 13, 2) | sides 3, 0, 2 | 9: 0.01, 0.90 |

  The 1.34 AI units and 0.90 px are the same at facing 0: the AI holds a slot's place in whole units against the 1.xml
  float. The floors are 1.5 units and 1 px. Each flash's ground point is the firing soldier's, and its picture point,
  unturned and drawn by the 2003 camera, is the slot's 1.xml `PicturePosition`. The 2003 `WorldPosition` of the slots
  that fired lies up to 108.6 AI units from the soldier.

### 3. Relighting mirrored props and painted terra objects (S08): planned, not built

- **Mirrored props** (97 SimpleObjects and 5 trees on a longer rectangle, S03) draw their 2003 picture mirrored at odd
  steps, so the lit side flips. **Painted terra objects** (ravines, dunes, mounts, coasts) turn flat with the ground and
  keep their relief lit from the turned side. Nothing in the data says which pixel is a lit face.
- **Considered:**
  - *A lit/shaded mask from the sprite's own shading against its mirror.* At an odd step the mirror would take the
    brightness of the unmirrored picture at the same screen pixel. The sprite pass draws a picture as squares of an
    atlas, mirrored square by square (`SBasicSpriteInfo::bMirror`), so the unmirrored texel at a screen pixel can lie in
    another square. That needs a second sampled texture per sprite in the GPU sprite shader, or a relit texture made at
    load, for every mirrored prop: not short.
  - *Generated sides by bk-views*, as M005 relights a mirrored building by the blocks' shading classes: bk-views' `side`
    reads building 1.xml and sprite packs only, and S07c's `props.json` lists building variants drawn as their own
    sprites. A prop needs the object's 1.xml (passability as the footprint, a box fit), its turns
    `<object>_r<k>` in the mod, and `CMOObject` drawing `ModelPath` as buildings do instead of the mirror.
- **Decision:** generated sides through bk-views, the same path as buildings and one look across the game. The side
  command's input reader is the generator agent's file, so it is planned here, not done:
  1. `bk-views side` takes a `Data/Objects/SimpleObjects/<...>` folder (its 1.xml `passability` and `origin`, a box fit to
     the 2003 outline);
  2. `camera-turn-mod` copies the turns;
  3. `CMOObject::ApplyCameraTurn` draws `<object>_r<k>` where the data holds it, the mirror only as the fallback;
  4. a tier measures the lit side's position: the brightest face's centroid against the step-0 frame turned.

  Painted terra objects then follow with a relief shade turned with the step (a later slice).

### 4. Bridge begin and end spans (S08): no 2003 pair fits

S07 found that centring a span moves the length error into the river junction. A shipped bridge is a begin and an end
span at one point. The 1.xml `Spans` (`Length`, tiles) of every kind with both variants give no choice: each variant
holds exactly one begin and one end span (intact state, `Begins` and `Ends` one entry each).

| kind | `_01` begin + end | `_02` begin + end |
|---|---|---|
| woodenlittle (and w_) | 5 + 7 = 12 | 7 + 7 = 14 |
| asphaltbridge (and _special, w_) | 8 + 11 = 19 | 10 + 10 = 20 |
| railwaybridge_little (and w_) | 12 + 13 = 25 | 12 + 11 = 23 |
| woodenbig_heavy (and w_) | 10 + 10 = 20 | 11 + 10 = 21 |

- At an odd step the other variant's pair is 1 to 2 tiles longer or shorter than the own pair turned. So no choice of
  spans and no shift of the junction lays both banks right: the error can only be moved, to the bank (S04's
  placement, kept) or into the river (S07's centring).
- At the half turn the own pair is drawn with its ends traded, and begin and end differ by 0 to 3 tiles.
- **Decision:** spans of the right length need pictures that do not exist in 2003. A begin or end span of the other
  variant's length, made by bk-views from the span's blocks (M005's pipeline taught to read bridge segment packs), is
  the fix. It is left to a slice that may change the generator. S04's placement stays: the junction is exact and the
  bank end is off by up to two tiles.

### 5. The Map Editor's Q and E on fences (S08)

- **Cause:** a fence's direction is its packed frame type `(1 << dir) | 0x10000`, which the engine reads when it builds
  the fence. Q and E changed the map Direction, which a fence ignores, and the bridge had no call to change the type.
- **Fix:** `BkEditorTurnFence( session, link_id, quarters, out_token )` (`TurnFenceInSession`, `session_groups.cpp`):
  - the fence goes out and comes back as the centre segment of its direction `quarters` on, one logged edit (an
    `SGroupEdit`, as a fence run);
  - it keeps its link ID, owner, HP and script ID;
  - it is laid so its footprint's middle stays where it was: the Game's rule for a fence it draws turned
    (`CMOObject::ShiftPicture`, S07), so the turned fence stands on the line the Game showed turned;
  - a fence the engine will not place there is refused, changing nothing.
- The Selector's Q and E call it for an object whose type is one of the database's fence types (`Editor.isFenceType`,
  through `BkEditorFenceDescriptors`); everything else turns as before. The fake bridge turns the packed type and keeps
  the place.
- **Tests:**
  - `test-editor-core`: Q and E on a fence step its packed type 1 -> 2 -> 1 -> 8, Direction 0 throughout, and undo
    brings it back.
  - `test-editor-bridge`: a single W_FactoryFence turned E, E, Q, E, E, E. Each turn keeps the link ID, takes its
    direction's packed type, and the engine's world agrees with the map. Four quarters on it is back at its place, a
    missing link ID is refused, and undoing every turn and the fence saves the unedited bytes.

### 6. Multiplayer: two players at different camera steps (S08)

- **Feasible from the command line.** `-host` opens the create screen. BK_AUTO_UI `msg=10004` presses its Create
  button (the first multiplayer map, the screen's own choice), and `msg=10005` later presses the room's Launch. On the
  other Game, `-connect127.0.0.1` joins the room and `msg=10004` presses Ready.
- **What stood in the way** (found by running the pair):
  1. **The port.** Every player's in-game driver takes UDP port 8889, so two Games on one machine collide. The net
     layer answers the sender's own address, so `BK_NET_CLIENT_PORT` (a harness seam) gives the joining client
     another port.
  2. **Creating a room threw.** `NWin32Helper::CCriticalSection` stands for a Win32 critical section, which is
     recursive, but the port backed it with `std::mutex`. `CNetDriver::StartGameInfoSend( SGameInfo )` locks and calls
     its stream overload, which locks again: `resource_deadlock_would_occur`, so the host ended (0xC0000409). It is a
     `std::recursive_mutex` now.
  3. **A UBSan trap on both players' net thread** once connected: `CStreamTracker::WriteMsg` read
     `SChannelBlock::GetHeaderSize()` through a null pointer (2003's `pMSVCSuck`). It is static now.
  4. **Leaks at exit:**
     - `CStatistics::SetFlagPoints` and `SetCapturedFlags` left their scenario iterators (raw pointers) every call;
     - `CGameSpyMultiplayer::InitJoinToServer` left its servers list and address.

     They are held in `CPtr` now. Over a minute of play each Game leaked about 2 600 blocks; now 0.
  5. **A mod** (`-mod=`) makes the room's Create switch the Game's mode instead of opening the room. The pair runs
     without one.
- **Tier:** `camera-turn-multiplayer-game-reads-it` runs the host, then the client 35 s later, on two threads, each in
  its own user folder with `BK_AI_STATE_TRACE`.
  - Each player starts at the step its corner gives (S05's start step): the host at 1, the client at 2.
  - The client turns with `.` and `,` while they play.
  - Every second of game time both logs hold (the multiplayer checksum's terms of every unit) must be the same for at
    least a minute, with at least 10 distinct states.
  - Both must exit 0 without a leak.
- **Measured before the tier's last schedule change** (by hand and by the tier, win-home, debug):
  - host steps 1, 1, 1; client steps 2, 3, 2;
  - 64 of 64 common seconds the same state, 28 distinct states;
  - 0 leaked blocks in both.

  An earlier pair (client turning 2 -> 3 -> 2) gave 55 of 55 the same, 55 distinct. The tier's run after the change:
  see "Tiers run (S08)": 90 of 90 seconds the same, 35 distinct states, host 1, 1, 1 and client 2, 2, 3, 0, 3, no leak.
- One tier run of the pair saw the client trap (0xC000001D) at its connect and was not seen again. A rerun under cdb
  and two more runs were clean (open, below).

### 7. `test-l10n-check` on Windows (S08)

`fit_font_missing` expected `no-fonts/SHA256SUMS`, and bk_text joins it with the host's separator (`\` on Windows). The
test now accepts either separator: 82 of 82 on win-home.

### Tiers run (S08)

On win-home (Windows x64, debug install), one `zig build` at a time and one job at a time within it (`-j1`), after the
last engine change, with another worktree's bk-views batch sharing the machine:

| Call | Result |
|---|---|
| `camera-turn-multiplayer-game-reads-it camera-turn-storage-game-reads-it camera-turn-fire-game-reads-it` | pass (1473 s) |
| `camera-turn-game-reads-it camera-turn-world-game-reads-it camera-turn-units-game-reads-it camera-turn-control-game-reads-it camera-turn-state-game-reads-it` | pass (2503 s) |
| `camera-turn-editor-game-reads-it camera-turn-village-game-reads-it camera-turn-ground-game-reads-it building-views-game-reads-it remastered-game-reads-it` | pass (2229 s; remastered with hb-view on PATH) |
| `camera-turn-poland-game-reads-it` | pass (884 s) |
| `test-editor-core test-map-editor-engine map-editor-smoke map-editor-auto test-l10n-check` | pass (799 s; the first try ran out of disk on C:, freed by deleting the earlier slices' by-hand scratch under `zig-out/local-test`) |
| `test-editor-bridge` shards 1 to 5 (`-Deditor-bridge-shard=k`) | pass: 857, 1279, 676, 501 and 1685 s |

The fire tier's last run: soldiers put to fire 21 / 14 / 16 / 22 at facings 0 to 3, hits 42 / 13 / 33 / 29 all on the
expected side, flashes 4 / 2 / 15 / 9 at 0.00 to 0.01 AI units from the soldier and 0.90 px from the 1.xml picture point.
The Map Editor's UI did not change (no new text: the Selector routes the same keys), so the lang files and the l10n tiers
were not touched. The full sweep is left to the maintainer; Linux and macOS to CI.

### Rough edges left (S08)

- Item 3 (relighting) and item 4 (bridge spans of the right length) need bk-views changes (planned above).
- One multiplayer tier run saw the client trap (0xC000001D) at its connect while another tier's Games shared the machine;
  three later runs (one under cdb) were clean, so the cause is unknown.
- The multiplayer pair runs on one machine at fixed waits (the host launches 80 s after creating the room); a slower
  machine may need longer waits. It plays the create screen's first map without a mod.
- No Game-reads-it tier places a fence turned in the Map Editor (the bridge test proves the map and the engine).

## The focus pause (round 2 of the hand test, 2026-10-28)

The maintainer's report (macOS arm64): the Game pauses when its window loses the focus, but artillery fire goes on and
is caught up after the focus comes back, and the frame rate measurement is not halted.

Causes:

- The macOS and Linux frame (`GameMain.cpp`'s `NWinFrame` over `GameFrame`) only cleared its active flag on a focus
  loss. `NMain::SwitchGame`, which holds `PAUSE_TYPE_INACTIVE` on the game timer and pauses the sound, was called only by
  `WinFrame.cpp`, which only the Windows build compiles (d71d2f5ba put the macOS fix there). So off Windows the game
  clock ran on and the AI fired its segments while nothing was drawn; the world caught up on the first frame back.
- The absolute clock (`IGameTimer::GetAbsTime`: chat lines, minimap marks, acknowledgements, the camera's slider, the
  harness's `t` keys) was never paused on any platform: it jumped by the time away.
- The mission's frame rate measurement (`CInterfaceMission::StepLocal`, the one that lowers the game speed under
  `Options.GFX.MinFPS`) counted the whole time away as one frame on the first frame back, on every platform: after a long
  enough pause the game speed went down a step with a "game speed lowered" chat line. The statistics overlay's frame
  rate (`CInterfaceScreenBase::AddStatistics`) did the same for one second.

Fix (Remastered on and off: this is 2003 behaviour in the port):

- Both frames call `SwitchGame` on SDL's focus lost and gained events.
- `CMainLoop::Pause` pauses the absolute timer with `PAUSE_TYPE_INACTIVE`, in single player only. Decision: in a
  multiplayer game the other players play on, and the lag and network timeouts are counted on this clock in real time.
- The mission's measurement re-anchors its last frame time on every unfocused step, and the statistics' timer is reset
  on every frame not drawn, so neither counts the time away.
- A Game driven by `BK_AUTO_UI` keeps ignoring the desktop's focus (decision: tiers run several Games and the desktop
  moves the focus between them); only the focus events the harness pushes itself pause it. The new action
  `blur=<ms>` pushes an SDL focus-lost event (`SDLApplication::PushFocusEventForTests`, `data1` = 1 marks it), holds
  the window inactive for ms of wall time and pushes focus-gained, so the frame's own focus code is what runs.
- New traces: `BK_SHOT_TRACE` (each `CGun::Fire` with its game time), `BK_FPS_TRACE` (each frame rate period of the
  mission with the game speed).

Tier `focus-pause-game-reads-it` (`tools/zig/focus_pause_game_reads_it.zig`): road3d with a Pz IV, a sniper and two
rifle squads against a T-34, `Options.GFX.MinFPS` at 10, the window unfocused for 8 s five seconds into the fight,
Remastered on and off. It holds game time and absolute time to move at most 100 ms across the pause, no shot fired
while unfocused (and shots before and after), and the frame rate period across the pause at least half the one before
and not lowering the game speed. Decision: MinFPS 10, not its highest 20 - a first run with other worktrees' builds on
the machine drew 14 to 18 fps from the mission's start and lowered the speed every period, pause or not.

Measured on win-home (Windows x64, debug install), 8 s unfocused: game time moved 42 / 31 ms and the absolute clock 42 /
31 ms (Remastered on / off), shots 3 / 11 before, 0 / 0 unfocused, 46 / 43 after, frame rate periods 47.4, 39.1, 48.0 /
46.1, 39.6, 35.4 at speed 0. The same tier with the absolute clock and frame rate fixes taken out: the absolute clock
jumped 8007 / 7982 ms, the period across the pause read 5.2 / 6.6 fps and lowered the speed to -1. The frame fix itself
(macOS, Linux) is not exercised on Windows, where WinFrame already paused; CI runs the tier there only if a workflow
names it. Also run: `test-game-frame test-game-loop test-game-bootstrap camera-turn-storage-game-reads-it` pass. Not
seen: macOS, Linux.

## The sun fixed in the world (M006 round 2, 2026-10-28)

(Since 2026-11-13 the sun stands at one of four turns, picked as a mission starts: "One sun, picked as a mission
starts" below. Where this section lights a pack for "camera step s", read the light index, the step plus the sun's
turn; with the sun where 2003 had it the two are one.)

The maintainer's second hand test: "Shadows are not moving. Light always comes from the left side. If we switch the
camera angle the shadows need to move, too."

### Decision (reverses S01/S04's light that turns with the camera)

- **The sun stays in the world.** S04 turned the sun with the camera so that meshes matched the 2003 pictures, which
  are all lit from the screen's left; M005's turned building sides were lit the same way. Now at camera step k the
  light and every shadow come from the world's sun as the turned camera sees it: from the screen's left at step 0, as
  in 2003, from the other side at step 2. Remastered off (step always 0) draws as before.
- **Vehicles and guns:** `CScene::Draw` hands the world's `sunlight` to mesh light and to `DrawShadow`; the turned
  local `sun` is gone. Measured: the T-34's colour against the step-0 tank at the turned place stays 0.01 to 0.15
  under either sun, so the GPU renderer does not shade meshes by the light's direction at all (`effectiveDrawColor`
  folds the material in, no Lambert term); their light is the texture's. Only their shadows show the sun.
- **Buildings: pictures per (side, step).** `bk-views side` takes `<k>l<s>`: turn k lit by the sun as camera step s
  shows it, `<variant>_r<k>_l<s>`, whose light is the building's facing k - s in its own frame (`Turned.light`, passed
  to `projectPicture`, `shadeClass` and the shadow). A face keeps the light the world gives it: a face the 2003 picture
  shows lit stays lit. Pictures a turn copies whole (a sibling's 2003 side, a thin object's own picture, a mirror) are
  relit pixel by pixel in place (`sunLit`: the blocks give each pixel's face, the light model gives the gain), so their
  2003 detail is kept; heaps are not relit, as before. The shadow is cast from the fitted blocks along the world's sun
  (`castShadow`). The batch makes `1l1`, `2l2` and `3l3` for every variant (the turns a building of facing 0 shows) and
  `bk-views report` lists them as `r<k>l<k>`. The Game (`NCameraTurn::LitModelPath`) draws `<variant>_r<d>_l<s>` at
  camera step s where the data holds it, its shadow with it; else `_r<d>` (the light fixed to the camera) and the
  shadow of step 0 laid turned with the ground (`GetShadowPath`). Step 0 of side 0 stays the 2003 picture.
- **Objects, fences, bridges: their own shadow turned with the ground.** A shadow on flat ground seen by the camera
  turned k quarters is the step-0 shadow turned with the ground about the object's zero cross: S03's flat turn
  (`SetScreenTurn`), no new data. Flora and props lay their own 2003 shadow so (a prop of four sides its own facing's
  variant's, not the shown side's), a fence segment its own segment's at its own footprint (no fence shift), a bridge
  part its own span's at its own place.
- **Flora and props lit by the world's sun** (the maintainer's follow-up: "relight them too"). `bk-views relight
  <objects-dir> <out-dir>` writes `<pack>_l<k>` beside each object's 2003 packs (every one-sprite pack but shadows;
  `1` and `1w`): each pixel's normal guessed from the outline as an upright body of revolution (across a row from the
  screen's left through the viewer to its right, the upper half of each column leaning up to 0.7; `spriteNormals`), the
  object's own lit against shaded side per channel (`objectLight`, held within the 13 houses' median), and each pixel
  relit by the 2003 light model to the light of turn -k (`relightSprite`), mirrored where the Game mirrors the prop.
  `CMOObject::ShowPicture` takes `<pack>_l<step>` where the data holds it (a prop of four sides its side's), else the
  2003 picture. `zig build objects-relight` makes them for Flora and SimpleObjects into
  `zig-out/remastered/Objects` (about 1 minute and 8 minutes on win-home: 195 and 1125 packs; the two mines are
  animation packs and keep their pictures); `camera-turn-mod` copies them into the mod.
- **Infantry: left as drawn.** A soldier's small shadow is drawn into its 2003 animation pictures (dark pixels at its
  feet), not by the shadow pass: the sniper shows 0 to 7 shadow-pass pixels. Turning it needs the shadow pixels split
  from the animation packs (`fmtAnimation`, not the sprite packs bk-views reads) and drawn flat-turned; its lit side
  likewise. Not done (below).
- **The minimap and fog** are not touched.

### The tiers (round 2)

`zig build camera-turn-sun-game-reads-it` (`tools/zig/camera_turn_sun_game_reads_it.zig`): a map from road3d.xml with
a T-34, the lime tree `_Lime` and a German sniper on a ring (eighths 0, 2, 4) and `E_FrenchShed01` on a smaller ring
(eighth 6, clear of the pause label), the shed's turns made with `1,2,3,1l1,2l2,3l3` and the tree relit into a scratch
mod. A shadow is where the frame with shadows is darker than the one without (by 30 over three channels); each
object's shadow at step k is scored against its own step-0 shadow mapped by the ground's turn about it, on the ground
neither picture of the object covers (`sunShadow`): IoU at the best offset within 4 pixels, against the same not turned
(the sun turning with the camera), and the angle between the two shadows' centroids on the ground (screen y doubled).
Held where the shadow shows 100 pixels or more: IoU 0.35 or more, above the not-turned IoU, centroids within 30 degrees,
and at one step at least per object. Measured (win-home, Windows x64, debug install):

| step | shed | T-34 | lime |
|---|---|---|---|
| 1 | hidden behind it (0 px) | 0.650 / 0.232, 3.2 deg | 0.749 / 0.239, 7.7 deg |
| 2 | 0.380 / 0.000, 15.7 deg | 0.461 / 0.169, 9.8 deg | 0.991 / 0.218, 0.2 deg |
| 3 | 0.647 / 0.000, 7.4 deg | 0.810 / 0.205, 13.2 deg | 0.861 / 0.239, 0.4 deg |

(IoU turned / not turned, centroids apart.) The shed's shadow is cast by its blocks, the 2003 one by the artist, so it
matches less; the T-34's at step 2 falls on the road where step 0's lay on grass, and the threshold cuts the two
differently. The shed at step k is its `_r<k>_l<k>` sprite (IoU 1.000, colour 0.00 to 0.01) and not its `_r<k>`
(colour 27.2, 33.4, 14.0). The tree is its `1_l<k>` picture (IoU 0.976, colour 0.00 to 2.93; the 2003 picture 16.5 to
18.7), and the crown's left half against its right goes from 1.449 at step 0 to 0.705 at step 2 (0.851 and 1.041 at
the quarter turns). Remastered off: 0 pixels changed by the key.

`camera-turn-units-game-reads-it` holds the tanks the same way (it held them to the step-0 shadow at the turned place
before): turned / not turned 0.10 to 0.73 / 0.00 to 0.23 at step 1 (cast behind the tank: 59 to 149 pixels), 0.40 to
0.46 / 0.14 to 0.17 at step 2, 0.80 to 0.90 / 0.12 to 0.21 at step 3, centroids 0.6 to 16.9 degrees where held; a
tank's colour is reported only (0.01 to 0.15, above). `test-bk-views` gains a box drawn at the half turn under either
light (each pixel the grey lit as its face is under that light; the +y wall twice as bright under the camera's light,
the -x wall brighter under the world's sun) and a round crown relit for step 2 (its lit half moves from left to right).

### Other tiers (round 2)

Run on win-home (Windows x64, debug install), one `zig build` at a time, after the last engine change:
`camera-turn-sun-game-reads-it camera-turn-units-game-reads-it test-bk-views` pass;
`test-map-editor-engine map-editor-smoke camera-turn-world-game-reads-it camera-turn-game-reads-it` pass (628 s; the
shared `CameraTurn.h`, `MOBuilding` and `MOObject`, the Map Editor's step stays 0).
After the objects' relighting: `camera-turn-sun-game-reads-it camera-turn-world-game-reads-it objects-relight` pass
(1345 s; `objects-relight` notes the two mines on stderr and exits 0), then
`test-map-editor-engine map-editor-smoke` again (pass, 1100 s with other worktrees building).
The building batch (`building-views-batch-<region>`, now twice the turns) and the full sweep are left to the
maintainer; Linux and macOS to CI.

### Left open (round 2)

- **Infantry** keep their 2003 shadow and lit side at every step (above).
- **Mesh light:** the GPU renderer has no directional term, so a tank's lit side does not follow any sun; adding a
  Lambert term to the lit effect would light every mesh anew (2003's D3D fixed function did), a renderer change of its
  own.
- **Buildings turned in the Map Editor:** only `_r<k>_l<k>` (facing 0) is made; a building of facing f at step s
  needs `_r<f+s>_l<s>` and falls back to the light fixed to the camera with its step-0 shadow turned. `bk-views side`
  makes any `<k>l<s>`; the batch would grow from 6 to 15 turns a variant. The Resource Editor's Four sides still makes
  `1,2,3` only.
- **Objects' shadows** are the 2003 shadow sprites turned, which hold the shadow outside the 2003 picture only: where
  the object hid part of its shadow at step 0, that part is missing at the other steps (small under a tree or a box).
  Terra objects keep their painted relief as before (S03).
- **Relit objects are not gated by a style measure** (`bk-views style` compares buildings with their family's
  pictures); a crown seen at step 2 is the shaded side, about 0.6 of the 2003 brightness, as a building's back is.

### The minimap's north mark, round 3 (replaces the S07 table)

The maintainer's hand test (macOS, a scaled interface) showed a yellow bar outside the frame and the mark mirrored
and upside down. Causes: `DrawNorthMark` placed the band at the minimap window's corner minus (6, 3) in unscaled
texels, while the panel (the minimap's parent) draws the texture at its layout scale and the minimap window is fitted
apart from it, so in any scaled window the patch landed off the bar; and the S07 mark was the band mirrored or turned
as a whole. Now:

| Step | North on the screen | Upper left bar | Upper right bar |
|---|---|---|---|
| 0 | up, right | `S -> N` (2003, nothing drawn) | empty |
| 1 | up, left | empty (letters painted over in the plate's yellow) | `N <- S` |
| 2 | down, left | `N <- S` | empty |
| 3 | down, right | `S -> N` | empty |

Decision: the brief counts the maintainer's quarter turns counter-clockwise; the arrow must point at the map's north,
which puts his first counter-clockwise turn at step 3 (the `,` key; `.` visits 0, 1, 2, 3, the table read upwards),
the arrow directions S07 measured. The glyphs are cut out of the 2003 band (under the line y = 52 - x / 2 of
`ui\missionpanels`, rows 2 to 8 widened by 0.4 texel each way for the scaled panel's blur: S in columns 53 to 61,
the arrow 61 to 76, N 76 to 84) and laid in the new order, the arrow mirrored for `N <- S`, every column upright and
sheared along its bar. The right plate is narrower than the left one's widened stretch (46 to 92), and is the left
one mirrored about x = 135 a texel lower; the mark takes the widened stretch along, laid unmirrored from x = 178
with its glyphs from 185. Everything is placed from the panel's screen rect and layout scale.

`camera-turn-ground-game-reads-it` measures it in all three window sizes at every step: the panel is found in the
step-0 shot (origin 0,613 / 0,831 / -1,863, scale 1 / 1.25 / 1.406), each glyph place is compared with every glyph
as the step-0 shot shows it (S, N, arrow, each as drawn or mirrored) and the best must be the one laid there;
the letter pixels left on the left plate at odd steps must be 0, and no pixel on the panel or 40 texels above it,
off the two labels and the map, may turn yellow. A run with Remastered off presses the key and the bars must not
change. Measured on win-home (Windows x64, debug install):

| Size | step 1 right: N, arrow mirrored, S | step 2 left | step 3 right: S, arrow, N | dark left at 1/3 (step 0) | yellow added |
|---|---|---|---|---|---|
| 1024 x 768 | 15.3, 12.1, 15.5 | 16.7, 11.9, 13.8 | 13.8, 12.1, 17.0 | 0, 0 (75) | 0 |
| 1280 x 1024 | 19.5, 11.5, 17.9 | 19.2, 14.1, 12.2 | 10.9, 10.8, 15.2 | 0, 0 (74) | 0 |
| 1920 x 1080 | 20.9, 18.9, 12.8 | 19.6, 18.0, 19.3 | 12.7, 9.6, 13.6 | 0, 0 (79) | 0 |

(mean RGB difference to step 0's glyph, floor 30; every place's best glyph is the one laid there.) Remastered off:
0 pixels of the bars changed by the key at shots 1 to 3. At 1024 x 768 the drawn glyphs equal the texture's texels
(0.0 against the texture at step 3); the 2003 panel itself differs from its texels by 12 to 16 there (its own
sampling), which is the 11 to 17 above. A half-pixel shift like `DrawRects`' made it worse (16 to 28) and was left
out. The mark is drawn only at a turned step, so Remastered off and step 0 are the 2003 frame.

Tiers run: `camera-turn-ground-game-reads-it` (pass, 341 s). The Map Editor has no minimap frame; the other tiers do
not draw it differently (UI only). Linux and macOS are left to CI.
### The minimap's north mark, round 4

The maintainer on round 3 (macOS): the left bar should be plain again when the mark has left it, and N and S on the
right bar must be turned 90 degrees clockwise. The 2003 letters lie flat on their plate: a letter's up is the
ground's other axis (up and left on the screen). Round 3 laid them on the right bar with the same screen columns,
so they lay along that bar. Now the right bar's mark is the left one turned a quarter turn on the ground, the screen
map (dx, dy) -> (-2 dy, dx / 2): row r of band column c goes to column c + 132 of the right band, on its line and
2 r to the left. Every piece on the right bar (the widened plate, S, the arrow, N) is turned that way, so they still
tile the label; the arrow's direction is as before.

A plain bar cannot be painted over the panel: above the plate the texture is transparent (the view shows through),
and a quad drawn after the panel cannot give that back. So while the mark is on the right bar the panel (the
minimap's parent) draws a copy of `ui\missionpanels` whose left label (columns 44 to 94, from 4 rows above the band's
line to 9 under it) is the right plate's stretch mirrored about x = 135 a texel lower, alpha included
(`CUIMiniMap::ShowPlainLeftPlate`). The copy is made on the first odd step from the DDS the texture manager loaded and
carries that texture's name, so a save that catches it on the panel loads the 2003 texture back. Nothing is touched
before the first odd step (Remastered off keeps the panel as it was); the panel takes the change from the next frame.

`camera-turn-ground-game-reads-it` adds: on the right bar each letter must match the 2003 one turned along the bar
better than the same letter with upright columns, and at odd steps the left bar's widened stretch (rows 4 to 9 of
the plain plate, the best of the reference moved by up to a pixel) must match the right bar's plain plate at step 0
mirrored, mean RGB difference at most 20, its yellow pixels within 10 % of the plain plate's. Measured on win-home
(Windows x64, debug install):

| Size | right bar, turned [upright]: step 1 N, S; step 3 S, N | left bar against the plain plate: steps 1, 3 (step 0, 2) | yellow left / plain |
|---|---|---|---|
| 1024 x 768 | 17.1 [39.7], 12.5 [56.6]; 14.8 [44.2], 17.8 [49.4] | 1.3, 3.6 (32.0, 35.6) | 156 / 156 |
| 1280 x 1024 | 20.1 [44.0], 19.5 [55.8]; 14.8 [47.4], 18.8 [46.5] | 14.9, 15.4 (34.5, 35.4) | 173 / 173 |
| 1920 x 1080 | 18.9 [37.7], 17.3 [53.6]; 14.3 [47.4], 14.5 [56.1] | 16.2, 16.2 (35.4, 38.5) | 170 / 173 |

Every glyph place still holds its own glyph (best of S, N and the arrow, drawn or mirrored), no pixel turns yellow
off the labels, and with Remastered off the key changes 0 pixels of the bars. The round 3 check that no letter pixel
stays on the left plate is dropped: the plain plate leaves the label's upper rows transparent, dark where the view
behind is. Tiers run: `camera-turn-ground-game-reads-it` (pass, 507 s). Linux and macOS are left to CI.

## The turn keys swapped (2026-10-28)

The maintainer: `.` (`>`) turns clockwise, `,` (`<`) counter-clockwise. `Data/Configs/defconf.cfg` now binds `,` to
`camera_turn` (step + 1) and `.` to `camera_turn_back` (step - 1); the step numbers, saves, multiplayer start steps and the
minimap mark keep their meaning. The tiers that press the keys swap `key=.` and `key=COMMA` the same way. Where this
spec says `.` turns the camera on (step + 1), read `,`.


## Shadows reach their feet, bars over the middle (M006 round 4, 2026-10-28)

The maintainer's hand test (macOS) on main with the world sun: "Shadows point in the right direction but have a lit
gap which need to be filled with dark", and "the bar over the warehouse in the village also should stay over the
middle of the warehouse".

### The lit gap

- **Cause.** The 2003 shadow sprites hold only the shadow the object leaves in sight at step 0: where its own picture
  covers the ground the sprite is empty (the lime's shadow is cut by its trunk and lower crown, the hay rick's by its
  whole lower half). Round 2 lays that sprite turned with the ground, so at steps 1 to 3 the hole lies between the
  object's foot and its shadow as lit ground.
- **Fix (Scene/SpriteVisObj.cpp, `NShadowFill`).** A shadow sprite drawn turned (`SetScreenTurn` with a step, so
  flora, props, fences, bridges, terra objects and a building's fallback shadow alike) is drawn with a fill made from
  the 2003 pictures alone, once per pack and frame: the object's pack is the shadow pack's name without its last `s`
  (`1s` -> `1`, `1ws` -> `1w`) at the shadow's frame; both are rasterized from their `.san` squares and `_h.dds`
  atlases (`_c`, `_l` if not) around the zero cross, and the fill is every pixel of the convex hull of the shadow's
  pixels and the zero cross that the picture or the shadow covers. It is drawn as squares mapped onto one opaque
  texel of the shadow's own atlas, at the shadow's place, colour and turn, in the shadow pass, whose stencil darkens a
  pixel once: so it is exactly as dark as the shadow, and overlapping the shadow it leaves no seam (the first version
  left the shadow's own pixels out and showed one-pixel seams where the sprite and the fill meet). Nothing is drawn at
  step 0 (the picture covers the fill there) or with Remastered off. Decision: the hull is the completion of the
  hidden part; a guess of the ground the object hid, it reaches back to the foot and never beyond the 2003 shadow's
  outline and the zero cross.
- **Tier.** `camera-turn-sun-game-reads-it` gains "a turned shadow reaches its object's foot": road3d with the lime, a
  hay rick (`Rick`, a prop on 2 x 2 cells), a VillageFence segment and E_House09_1 drawn by its `_r<k>` turns (no
  `_l`, so its shadow is its 2003 one turned), on the odd eighths of a ring of 480 (off road3d's road, which is drawn
  over shadows). For each object at steps 1 to 3: the lit ground on the ray from its zero cross towards its shadow's
  centroid before the ray meets the shadow (at most step 0's + 2), the share of the ground its picture hid at step 0
  inside its step-0 shadow's hull that shows lit, turned to step k, pixels within a pixel of a picture left out (at
  most 0.3), and the shadow's darkness against step 0's (within 0.05). Measured on win-home (Windows x64, debug
  install); the unfixed Game's frames scored with the same measure:

| step | lime hidden lit (unfixed) | rick hidden lit (unfixed) | fence | house hidden lit (unfixed) | rick ray gap (unfixed) |
|---|---|---|---|---|---|
| 1 | 22 / 170 (156 / 173) | 5 / 298 (283 / 310) | 0 / 6 | 20 / 20, 58 px of shadow, not held (21 / 21) | 1 (29) |
| 2 | 12 / 178 (177 / 178) | 13 / 538 (524 / 538) | 0 / 4 | 70 / 386 (386 / 386) | 0 (29) |
| 3 | 16 / 176 (156 / 176) | 3 / 447 (430 / 451) | 0 / 0 | 139 / 610 (628 / 628) | 2 (28) |

  Darkness 0.497 to 0.506 against 0.497 to 0.515 at step 0 (the shadowed frame over the frame without). The lime's
  ray meets its shadow at once at every step either way (its hole lies beside the ray, under the trunk), the fence's
  6 pixels are its 2003 sprite's own gap at step 0 too, the house's 21 at step 0 run under its eaves. The house's
  remaining lit share at step 3 is a band two pixels wide along the edge of its turned picture, where the turned
  picture leaves little of that ground in sight.

### The bar over the warehouse

- **Cause.** A building's HP bar (and its passengers' bars) stands over its zero cross, the 2003 view's offset kept
  on the screen at every step. A long building's zero cross lies far from the middle of its turned picture: the
  bar of E_WB_01, Poland's warehouse, stood 103.5, -39.0 and -122.5 pixels across from the middle of its picture at
  steps 1 to 3 (18.0 at step 0), europe's other storages' 65.5 to 98.0, 9.5 to 14.5 and -93.5 to -115.5.
- **Fix (Common/MOBuilding.cpp, `GetIconShift`, `GetBarPlacement`).** At a turned step the bar is centred
  (`ICON_ALIGNMENT_HCENTER`) over the middle of the picture drawn (its pack's bound box, `GetRect`), given as the
  AI offset (d, d), which is d pixels across the screen and none up or down at every step; the passengers' bars
  move with it; the height stays the picture's top. Set again on every redraw (each step). Decision: step 0 keeps the
  2003 bar (over the zero cross, a little left), with Remastered on as off, so the 2003 view is unchanged; the bar
  moves to the middle once the view turns. Units' bars already stand over their middle (their zero cross).
- **Tier.** `camera-turn-village-game-reads-it` gains "the buildings' bars stand over their middles at every step":
  E_WB_01, E_WB_02, E_WT_01 and E_WT_02 (the storages, whose bars show unselected) as player 1's on the village
  ring, their turns made by `bk-views side`, 1024 x 768, objects only. Each bar is the longest run of bar green above
  its building; its middle against the middle of the building's turned picture (the decomposed `_r<k>` placed at
  its turned place): within 3 pixels at steps 1 to 3. Measured: -1.0 to -0.5 at every turned step for all four (step
  0, the 2003 bar: 18.0, -35.5, -4.5, -22.5).

### Tiers run (round 4)

On win-home (Windows x64, debug install), one `zig build` at a time, other worktrees building alongside:
`camera-turn-sun-game-reads-it camera-turn-village-game-reads-it camera-turn-world-game-reads-it
camera-turn-units-game-reads-it` pass (1456 s, after the last engine change). In the round-2 sun scores the T-34 and the shed
are unchanged; the lime's turned shadow against its step-0 shadow turned falls from 0.749, 0.991, 0.861 to 0.688,
0.773, 0.762 (not turned 0.265, 0.225, 0.284; centroids 15.6, 7.3, 5.6 degrees): the fill darkens ground that
step 0's sprite leaves out, which that measure counts as a difference. Remastered off: 0 pixels changed. Then `test-map-editor-engine map-editor-smoke` pass (909 s; shared `MOBuilding` and
`SpriteVisObj`, the Map Editor's step stays 0). The building batch, the full
sweep and Linux and macOS (CI) are left to the maintainer.

### Left open (round 4)

- Infantry's shadows are drawn in their animation pictures (round 2), so they get no fill.
- The fill is a guess of the hidden ground; a building lit by the world's sun (`_r<k>_l<s>`) casts its own complete
  shadow and needs none.
- Selection markers and names: buildings show none over them; units' stand over their zero cross, which is their
  middle.


## The repair truck and the bridge (round 2 of the hand test, 2026-10-29)

The maintainer's report (macOS): "Using the repair truck when the map is rotated does not let him find the bridge for
repair."

What was measured (win-home, Windows x64, debug install, before the fix): a map from road3d.xml with four bridges laid
as the Map Editor lays them (begin, line and end spans listed in `<Bridges>`): wooden little `_01`, asphalt `_02`,
railway little `_01` and wooden heavy `_02`, damaged in play to 0.4 by the map's script (`DamageObject` on the begin
span), an Opel Blitz engineering truck selected. At each step a 41 x 41 grid of cursor points (10 pixels apart) over
each bridge: the cursor's order there (`pick=` now prints `DetermineBestAutoAction` for the selection). Of the points
on the drawn bridge that pick it, the share offering no repair (the cursor shows a move):

| bridge | step 0 | step 1 | step 2 | step 3 |
|---|---|---|---|---|
| wooden little `_01` | (not measured) | 4.1 % | 2.4 % | 14.4 % |
| asphalt `_02` | 6.5 % | 7.0 % | 7.8 % | 8.1 % |
| railway little `_01` | 11.0 % | 17.1 % | 11.5 % | 16.3 % |
| wooden heavy `_02` | 1.5 % | 0.3 % | 1.2 % | 0 % |

Every such point picked a girder first. A right click on a bridge's deck ordered the repair at every step, and the
truck repaired the bridge (its HP rose) at every step: picking, the order's target, the AI's repair and the truck's
path are right turned. No turned-only failure was found.

- **Cause:** a span's back and front girders are map objects of the bridge too (each picks as the span), but
  `CMOBridgeSpan::UpdateModelWithHP` gave only the slab the new HP. A bridge damaged in play kept girders at the HP
  they were made with (1), and the cursor offers what the first picked part allows (`CMOObject::GetActions`: the
  repair below 1). Where a girder lies over the deck the cursor offers a move. It is 2003 behaviour at step 0 too;
  at a turned step the girders are another variant's (the railway's trusses, the wooden little bridge's rails at
  step 3) and stand where the turn puts them, so they cover more of what the player clicks.
- **Fix:** the girders take the span's HP with the slab. **Decision:** made at every step and with Remastered off,
  although the brief asks that Remastered off be unchanged: the cause is the same at step 0, the change touches only
  the client's copy of a span's HP (the AI, its repair and saves are unchanged), and a gate on the option would keep a
  known wrong cursor in the 2003 game. Remastered off now offers the repair on a damaged bridge's girders.
- **Harness:** the world command `TraceSpans` (BK_AUTO_UI `world=TraceSpans(0)`) prints every span's name, place and
  HP (`BK_SPAN_TRACE`); `pick=` lines carry `action <n>`, the order the cursor offers there.

Tier `camera-turn-bridge-game-reads-it` (`tools/zig/camera_turn_bridge_game_reads_it.zig`): the four bridges above,
each with its own truck. Remastered on, bridge k at step k: the truck framed, the grid over the bridge, a right click
on its middle, then the bridges' HP 30 s on; Remastered off the same at step 0 with the turn key pressed. Held: every
grid point on the drawn bridge that picks it offers the repair (100 points or more), the order is the repair, the HP
rises by 0.1 or more. Measured after the fix:

| | wooden little | asphalt | railway little | wooden heavy |
|---|---|---|---|---|
| on (steps 0, 1, 2, 3): repair offered / picking | 113 / 113 | 441 / 441 | 544 / 544 | 313 / 313 |
| on: HP | 0.400 -> 0.560 | 0.400 -> 0.548 | 0.400 -> 0.622 | 0.400 -> 0.844 |
| off (step 0): repair offered / picking | 113 / 113 | 489 / 489 | 539 / 539 | 307 / 307 |
| off: HP | 0.400 -> 0.560 | 0.400 -> 0.548 | 0.400 -> 0.622 | 0.400 -> 0.844 |

The tier takes about 3 minutes of Game runs; its `zig build` took 15 to 18 minutes on win-home with other worktrees
building (staging the install). The other bridge commands share the path measured here: build bridge (`fHP < 0`) and
attack object take the first pick's type and AI object, which every part shares; units crossing and the engineers'
work are AI, which the step does not reach (S05). A truck's resources run out at about 0.7 of a wooden little
bridge's HP (seen in a first run), as in 2003. Not seen: macOS, Linux (CI); the maintainer's own map.
Left open: in one exploratory run (lone begin and end spans placed at HP 0.3 in the map, not damaged in play) one
bridge's HP fell from 0.586 to 0 while its truck repaired it, ordered at step 1; it did not recur in the later runs and
was not traced. The step-0 cell of the wooden little bridge in the table above was taken before the selection's orders
were ready and is not counted.

## The turn preload (round 2 of the hand test, 2026-10-29)

The maintainer (macOS arm64, release, the remastered_views mod): "The second tutorial contains a rather complex map.
Rotating takes about 3 to 4 seconds. Can we preload the calculated objects into memory and speed up the loading so it
is almost instant? Some kind of quadruple buffering?"

### Measured first (win-home, Windows x64, release, the batch's mod, `Data/Maps/Tutorial/tutorial2.bzm`)

`BK_TURN_TRACE=1` (new, `Main/TurnTrace.h`) prints the frame the camera step changed on and the two after it by phase,
the mission's load and first frames, resident memory and the textures the GPU cache holds; `BK_TURN_TRACE=2` adds the
fine phases (sprite pack and texture loads, storage probes), which cost some time of their own. Before any change, the
turn's frame in ms:

| press | 1 (step 1) | 2 | 3 | 4 (step 0) | 5 to 8 (back) |
|---|---|---|---|---|---|
| frame | 4113 | 3274 | 3077 | 753 | 1084, 1188, 1174, 830 |
| world (objects redrawn) | 4060 | 3233 | 3044 | 721 | 1052 to 1150, 794 |
| of it: pack loads / textures / storage probes | 990 / 1388 / 1528 | 873 / 1204 / 1028 | 914 / 1130 / 882 | 630 / 16 / 1 | 464 to 693 / 16 / 466 to 510 |
| minimap / fog / terrain / draw | 25 / 8 / 3 / 35 | 23 / 8 / 3 / 28 | 18 / 6 / 2 / 23 | 16 / 6 / 2 / 20 | 16 to 27 / 6 / 2 / 20 to 32 |

The ground (terrain re-layout 2 to 3 ms), the fog (6 to 8 ms) and the minimap (16 to 27 ms) were small. The seconds
were the map objects (2 291 of them, 1 267 pictures changed a turn): on a step's first visit loading its packs and
textures, and on every visit asking the data storage whether `<variant>_r<k>`, `_r<k>_l<s>` and `<pack>_l<s>` exist
(each a walk of the file system through the mod and Data) and reloading every one-sprite pack from disk, because
`IAnimationManager::GetSpriteAnimation` asked the animation share first, which records no name it failed on.
Textures grew from 25 to 37 MB over all four steps; resident memory 459 to 522 MB.

### Decisions

- **The packs' share first** (`Anim/AnimationManager.cpp`): a sprite pack already loaded is taken from its share
  before the animation share is asked; same result, no reread. For Remastered off as well (2003 code; nothing drawn
  changes).
- **The quadruple buffer is the shared caches, filled ahead** (`Common/TurnPreload.h`). With Remastered on the world
  (`CWorldClient::PreloadCameraTurns`) asks every map object for the pictures it shows at each step
  (`SMapObject::PreloadCameraTurn`: a building its damage state's picture, shadow and ground picture by
  `GetModelPath`/`IsSunLit`/`GetShadowPath`, the season's first as `UpdateVisObj` takes them; a flora or prop its
  `ShowPicture` pack, relit or its own) and loads each pack and texture once into the animation and texture managers,
  which keep them until the mission's resources are cleared. The work is spread over the frames after the option
  holds, an object's step at a time within 8 ms a frame (steps next to the view first), so the first frame is not
  delayed; a turn before it is done loads the rest itself, as before. The storage's answers and the packs found
  missing are kept for the mission (`NTurnPreload::Exists`, `Missing`), so a turn asks the storage nothing; outside a
  Game mission (the Map Editor) they are asked as before. The objects keep one picture each, swapped in place: a
  second set of scene objects per step would have to carry selection, icons and passengers along, and the swap costs
  microseconds once the pictures are in memory. Remastered off: nothing is preloaded and the memo is not started.
- **A turn draws what is seen** (`CWorldClient::TurnObjects`): the objects within the distance of the screen's
  farthest corner from the anchor plus a screen's height (a turn is a rotation about the anchor; tall pictures reach
  in from below) are drawn on the turn's frame, the others over the next frames, 4 ms a frame (about 25 frames on
  the tutorial). With every picture in memory the whole map still took 100 to 170 ms.
- **The minimap keeps each step's picture** (`CUIMiniMap::sharpBackgrounds`), made one a frame for the steps not seen
  yet while the option allows turning, dropped when its frame or image changes.
- The fog (5 to 8 ms, the AI's visibilities asked for the new rectangle) and the terrain re-layout (2 ms) are left as
  they are.

### The tier

`zig build camera-turn-preload-game-reads-it` (`tools/zig/camera_turn_preload_game_reads_it.zig`, about 6 minutes on
win-home): the 27 building variants of tutorial2 (`bk-views side ... 1,2,3,1l1,2l2,3l3`) and the relit flora into a
scratch mod, the real Game paused on the map with Remastered on, four presses of `.` and four of `,`, a shot after
each, once as built and once with `BK_TURN_PRELOAD=0` (preload and staging off). Held: every turn draws the same
pictures in both runs (a count and an order-free sum of the names' hashes, printed when every object is drawn), the
preload is done before the first press, each turn's frame takes at most half the mean of the other run's, no leak.
Measured (release; preloaded / without):

| press | 1 `.` | 2 | 3 | 4 | 5 `,` | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| turn's frame, ms | 41.2 / 808 | 29.1 / 781 | 29.1 / 821 | 26.4 / 158 | 29.8 / 653 | 29.3 / 552 | 28.4 / 543 | 24.9 / 136 |
| next two frames, ms | 10.9, 9.7 | 9.8, 9.9 | 13.6, 12.6 | 11.1, 9.9 | 10.2, 10.7 | 10.0, 9.4 | 9.2, 9.3 | 9.7, 9.6 |
| pictures drawn (both runs) | 1202 | 1202 | 1202 | 1202 | 1202 | 1202 | 1202 | 1202 |

(the run without the preload already has the packs' share fix and the minimap's pictures, hence 136 to 821 ms
against 753 to 4113 before.) Mission load 1724 / 1739 ms, its first frame 1560 / 1547 ms: unchanged. The preload took
991 ms of frames. After the last turn resident 469 / 488 MB and textures 36 / 36 MB: every step's pictures are what
four turns load anyway; with the preload they are there from the start (textures 25 MB before, 37 MB after it).

The shots are compared and reported, not held. Two runs of the same build differ (up to about 2 000 pixels at the
same step) where the map animates by the clock that runs while paused (the river's water, some ground decals), and
where two sprites overlap the renderer orders them by their textures' addresses (`CSpritesSortFunctional`), which
moves with what was allocated first: the preload, or the staging alone, swaps a few overlapping crowns. Measured on
objects-only shots without shadows (units, effects, ground and fog off), outside the pixels in which two runs without
the preload differ from each other: the preloaded run differs by 0 pixels at step 0, 17 at step 1, 51 at the half
turn and 142 at step 3, each where two crowns overlap and the other one is drawn on top. The tier's own shots (whole
scene) differ by 0 to 7 pixels at steps 0 and 1, about 960 at step 2 and 3 500 at step 3, mostly two big crowns under
the bottom panel. The pictures drawn are the same, as held above.

**The largest shipped map**, `Data/Maps/Multiplayer/normandie.bzm` (1.6 MB), launched as a custom map with the batch's
mod, Remastered on, release: the preload took 1967 ms over 193 frames; the turn's frame 36 to 46 ms (the objects on
the screen alone take 19 to 25 ms: it is dense) against 1 634 to 2 129 ms without the preload (441 to 458 at step
0). Resident 789 to 815 MB with it against 762 to 796 without after the same turns, textures 70 MB in both (40 MB
at load). Mission load 3657 / 3759 ms. 0 leaked blocks in every run.

### Tiers run (turn preload)

On win-home (Windows x64), one `zig build` at a time: `camera-turn-preload-game-reads-it` (release, pass, 350 s);
`camera-turn-game-reads-it camera-turn-sun-game-reads-it camera-turn-ground-game-reads-it` (debug, pass, 750 s);
`test-map-editor-engine map-editor-smoke camera-turn-world-game-reads-it` (debug, pass, 444 s; the Map Editor shares
`CameraTurn.h`, `MOBuilding`, `MOObject` and the animation manager). The full sweep is left to the maintainer, macOS
and Linux to CI. Not seen: macOS (the maintainer's machine), Linux.

### Left open (turn preload)

- The fog (5 to 8 ms) is asked of the AI anew on a turn; the turn's frame on the densest map (normandie) is 36 to
  46 ms, around the 40 ms aimed at, most of it the objects on the screen.
- Objects made after the preload (reinforcements, a building's other damage state) load their turned pictures on
  the turn, as before.
- Sprites that overlap are ordered by texture address (2003's batching), so which of two overlapping crowns is on
  top can change with what was loaded first; not changed here.

## Keys of an older config (round 2 of the hand test, 2026-10-29)

The maintainer, on macOS arm64 at main 836bbff31 with `-mod=remastered_views` and Remastered switched on in Options:
the turn keys did nothing. His profile's `config.cfg` (`zig-out/game/macos/arm64/release/profiles/Johannes/config.cfg`,
read only) binds, in the mission's section, `camera_turn` to `.` and `camera_turn_back` to `,` (written before the keys
were swapped) and after them `camera_turn` to `,` and `camera_turn_back` to `.` (today's defaults). `CInputBinder::Repair`
merges every default bind a config lacks into it at each start, matched by name, type and controls, so the swap left
both commands on both keys: a press turned a quarter one way and back in the same frame, and no frame showed a step
other than 0. Nothing in the turn code changed; every tier starts from a fresh profile, so none saw it.

### Decision

`Repair` drops a saved bind the defaults do not hold when the defaults give its controls (same bind type) to another
command of the same section: a key moved to another command is a stale default, and with the merge it would fire both.
The defaults' bind then has the key, the dropped one leaves the live binder and the config written at exit (a debug
line names it). A bind the player added on a key no default uses stays, as does every default bind. It holds with
Remastered off as well: the binder knows no option, and a key that fires two commands is wrong in either mode.

### The tier

`zig build camera-turn-keys-game-reads-it` (`tools/zig/camera_turn_keys_game_reads_it.zig`, about 1 minute on
win-home): a profile seeded with a config holding only the two older binds; the real Game's settings screen, Gameplay
tab, a click on the Remastered row's value, OK, exit (the config written must hold Remastered ON); then the second
tutorial with `-mod=remastered_views` (an empty scratch mod), `.`, `,`, `,` through the bind chain (`key=`). The steps
BK_TURN_TRACE shows must be 3, 0, 1 and the config written at exit must bind `camera_turn` to `,` and
`camera_turn_back` to `.` only. Before the fix (release, win-home): no step shown after the three presses, the config
kept both binds of each command. After it: 3, 0, 1, both older binds dropped, 0 leaked blocks in both runs.

### No languages in the same run

The maintainer's run also offered no language in Options. The language mods are in the install's `mods/` (nine
`lang-*`, checked in his install), but the run sets `BK_MODS_ROOT=zig-out/remastered/mods`, which `camera-turn-mod`
writes and the comment on that step names for the hand run, and with `BK_MODS_ROOT` that folder is the only mods
folder (`NMods::Roots`, so that tests never see the player's mods): it held `remastered_views` alone. A separate cause
from the turn keys; the two met in one run. `camera-turn-mod` now also copies the install's nine language mods into
`zig-out/remastered/mods` (after `install-language-mods`), so the hand run offers them. `BK_MODS_ROOT` keeps its
meaning: the tiers rely on it being the only folder.

`camera-turn-keys-game-reads-it` lays its mods folder out the same way (`remastered_views` and copies of the installed
language mods) and in the options run clicks the Language row's value first: the config written must hold a `lang-*`
language. Measured on win-home: the settings screen listed Default and the nine languages (`BK_L10N_TRACE`), the
config held `lang-de`, and the keys run (in German) showed steps 3, 0, 1.

### Seen on macOS arm64 (the maintainer's machine, a throwaway clone)

The maintainer's command line (`-autosave -mod=remastered_views`, `BK_MODS_ROOT` the run's `zig-out/remastered/mods`;
windowed 1024x768 instead of `-Monitor=2 -fullscreen`), a scratch profile holding a copy of his `config.cfg`, the
second tutorial's map, `.`, `,`, `,` through `key=`. At 836bbff31 with his own `zig-out/remastered/mods`: Options >
Language listed Default alone, and no turn's frame was traced. On this branch after `install-all` and `camera-turn-mod`
(his batch outputs copied into the clone): Default and the nine languages; steps 3, 0, 1, each drawing 1202 pictures; the
config written at exit binds `camera_turn` to `,` and `camera_turn_back` to `.` only. `camera-turn-keys-game-reads-it`
fails at 836bbff31 (no step shown) and passes on this branch, 0 leaked blocks in both runs.

### Tiers run (keys of an older config)

win-home, release, one `zig build` at a time: `camera-turn-keys-game-reads-it` (fails before the fix, passes after),
`camera-turn-control-game-reads-it` (pass, 177 s), `remastered-game-reads-it camera-turn-state-game-reads-it` (pass,
224 s). macOS arm64: `camera-turn-keys-game-reads-it` (pass), `install-all`, `camera-turn-mod`. The full sweep is left
to the maintainer, Linux to CI.

For the maintainer: nothing in his profile needs editing; the next start drops the two older binds from his config.

## Tutorial 6 crashes in the preload (round 2 of the hand test, 2026-10-29)

The maintainer (macOS arm64, release, main 61b2bf3b7, Remastered on, `-mod=remastered_views` with `BK_MODS_ROOT`
his `zig-out/remastered/mods`; Russian chosen, then Default as well): loading the sixth tutorial ended in SIGSEGV,
`KERN_INVALID_ADDRESS at 0x3c` in `CMOObject::PreloadCameraTurn` (`MOObject.cpp:345`, `pDesc->eGameType`) called from
`CWorldClient::PreloadCameraTurns`.

### Cause

The preload lists every map object of its first frame, four times (one per camera step), as `CPtr<SMapObject>`, and
works the list off 8 ms a frame. `CPtr` is the engine's weak reference: the world holds its objects by `CObj`, and when
the last `CObj` goes, `CTRefCount::Release` empties the object in place (`DestroyContents`: destructor, then a default
constructor) and marks it invalid while the `CPtr`s keep the memory. A deleted object in the list is therefore a
default `CMOObject` with a null `pDesc`. The sixth tutorial's `Init` runs `DestroyBridges` at two seconds of game time
(`DamageObject(502, 0)`); the demolition deletes two birches (`_Birch`, `_Birch01`, at 5578,3218 and 5946,3260;
`ACTION_NOTIFY_DELETED_ST_OBJ` at 2076 ms, `CWorldBase::AIUpdateRemoveObjects`), while the preload, a second or more of
slices, is still under way. With `DamageObject` taken out of a copy of the script nothing is deleted;
`LandReinforcement(1234)` taken out instead, the birches still go. The language is not involved: the same crash with
Default and with lang-ru (the maintainer saw both). Measured with the deletions traced (a temporary diagnostic, not
kept), win-home, debug: 6 list entries gone (3 steps of each birch still to do). The third tutorial loses 16 entries
the same way when the preload starts on its first frame.

Reproduced at 61b2bf3b7 before the fix: win-home debug Game, `scenarios\tutorials\tutorial6\1.xml` on the command
line, Remastered on in the profile, `-mod=remastered_views`: `panic: member access within null pointer of type 'const
SGDBObjectDesc'` at `MOObject.cpp:345` from `WorldClient.cpp:621`, exit 3. The same on the Mac (a throwaway clone,
debug): the same panic, abort. A release Game reads the null desc at offset 0x3c, the maintainer's report.

### Fix

`CWorldClient::PreloadCameraTurns` skips an entry whose object is no longer valid or has no desc and counts it; the
trace's line reads `preload done in N ms over F frames, G gone from the world`. Keeping the objects alive by `CObj`
instead would preload pictures nobody draws again. The staged turn (`turnPending`) already skipped such an object
(its `pAIObj` is null after `DestroyContents`, and `FindByAI` must give the same object back); `TurnObjects` and
`SetSpansCameraTurn` walk the world's own containers, which hold only live objects, so `CMOObject::SetCameraTurn`,
`ApplyCameraTurn` and `CMOBuilding::PreloadCameraTurn`/`SetCameraTurn` are only reached with a live object and are
unchanged.

### The tiers

`camera-turn-tutorials-game-reads-it`, `camera-turn-tutorials-ru-game-reads-it` and
`camera-turn-campaign-game-reads-it` (`tools/zig/camera_turn_missions_game_reads_it.zig`, one test, the set named by
`BK_TURN_MISSIONS`): the real Game plays each tutorial mission (Default; lang-ru) and the first mission of a German,
an Allied and a Soviet campaign (poland, normandy, moscow's Tula), given on the command line as the mission XML so its
script runs, unpaused, with `-mod=remastered_views` (an empty scratch mod). Remastered is set on at 1.6 s of game time,
so that the preload is under way when the birches go at 2.08 s. The window is narrow at both ends and was measured:
with Remastered on from the first frame a release Game on the M1 Pro was done with the preload before then (0 gone, also
with his mods folder copied; there the old code would not have crashed, and his run (fullscreen on a
second monitor) did: how far the preload gets by 2.08 s depends on the first frames); set on at 1.5 s it
had 3 or 4 of the birches' 8 entries left there; set on at 1.9 s a debug Game on win-home listed the objects only after
the birches had gone (0 gone, the tier failed as it should). At 1.6 s: 8 gone on win-home (debug, three runs), 6 on the
Mac with the maintainer's mod (release, three runs). Then the four turn keys, Remastered off again (the option is kept in the profile), exit. Held:
a clean exit, the preload done, four turns drawn, 0 leaked blocks, and on the sixth tutorial at least one entry gone
from the world (else the run did not cover the crash). Only the lang-ru set waits for `language-mods` (about 12
minutes on win-home, run anew each time as for the keys tier).

### Measured

Preload in ms of its slices, entries gone from the world; every run drew four turns, exited cleanly and leaked 0
blocks.

| mission | win-home debug, Default | lang-ru | M1 Pro release, Default | lang-ru |
|---|---|---|---|---|
| tutorial 1 | 423, 0 | 427, 0 | 446, 0 | 358, 0 |
| tutorial 2 | 1056, 0 | 1090, 0 | 635, 0 | 556, 0 |
| tutorial 3 | 1247, 0 | 1257, 0 | 717, 0 | 746, 0 |
| tutorial 4 | 413, 0 | 414, 0 | 361, 0 | 366, 0 |
| tutorial 5 | 449, 0 | 448, 0 | 283, 0 | 284, 0 |
| tutorial 6 | 1049, 8 | 1070, 8 | 519, 5 | 502, 4 |
| poland 1 | 406, 0 | | 508, 0 | |
| normandy 1 | 1063, 4 | | 618, 0 | |
| moscow 1 (Tula) | 1787, 0 | | 829, 0 | |

`camera-turn-tutorials-game-reads-it` with the skip taken out again (win-home, debug): the sixth tutorial's run ends in
the same panic at `MOObject.cpp:345`, exit 3; the tier fails. With the skip it passes. The Mac's release Game, the
maintainer's mods folder copied into the clone, the sixth tutorial with Remastered set on at 1.6 s: 6 entries gone,
four turns, 0 leaked blocks, Default and lang-ru.

### Tiers run (tutorial 6)

win-home, one `zig build` at a time: `camera-turn-tutorials-game-reads-it camera-turn-campaign-game-reads-it` (debug,
pass, 497 s), `camera-turn-tutorials-ru-game-reads-it` (debug, pass, 841 s, of it about 12 minutes of `language-mods`).
macOS arm64 (a throwaway clone of the maintainer's checkout, deleted after): the same three steps with
`-Doptimize=ReleaseFast` (pass). `camera-turn-preload-game-reads-it` reads the "preload done" line by its first number
and was not run again. The full sweep is left to the maintainer, Linux to CI.

### Left open (tutorial 6)

- The tier's window (Remastered set on at 1.6 s, the birches at 2.08 s) is measured on two machines; a much slower
  Game could list the objects after the birches went, and the tier then fails on "0 gone" rather than passing
  without covering the crash.
- Other objects the world lets go of while the preload runs (normandy loses 4 entries the same way) are skipped
  alike; the staged turn's list (`turnPending`), the only other one the turn keeps across frames, was
  already guarded.

## Dark videos at startup (maintainer report, 2026-10-31)

"Videos are dark when I start", with the release Game started as
`Game.exe -autosave -Monitor=2 -fullscreen -mod=remastered_views` and `BK_MODS_ROOT` at `zig-out\remastered\mods`,
Remastered on, lang-ru.

### What "dark" was

Not the videos' brightness. Monitor 2 was captured from the desktop twice a second while the cdv, nival and intro
movies played, and each capture's mean luminance compared with ffmpeg's decode of the same `.ogv` frame, scaled for
the pillarbox: 1.00 to 1.02 of the source in every combination (the maintainer's command, Remastered off, no mods
folder, no `-mod`, launched from a console, started unfocused). It was the start: 17 to 19 s from launch to the cdv
logo's first frame, of them about 8 s with a black window Windows marked Not Responding, then the logo's own dark
first seconds (by design, mean 6 to 26 of 255). Without the mods folder the logo came after 9 s.

### Cause

Measured with the main thread's stack sampled by cdb during the hang: `CICChangeMOD::Exec` (the `-mod=`),
`CFilesInspector::InspectStorage`, `DataStorage::CreateEnumerator`, `collectFiles`. The files inspector collects the
tutorials, the custom missions, chapters and campaigns and the multiplayer maps, and to find them it listed every
file of the storage: the game's data (65,879 files, 3 to 5 s at startup, before the window shows) and, once the mod
was mounted, the game's data and remastered_views' 154,483 loose files (the 8 s). The language mount itself
(`NMain::ApplyLanguage`, now traced with its phases) takes 96 ms: mount 18, texts 0, textures 0, fonts 78.

### Fix

- The enumerator of the Zig StreamIO lists the folder part of `Reset`'s mask, as the original file systems' masks
  did, and only when the enumeration starts (`bk_storage_enumerator_create_in`); `*.*`, which every other caller
  passes, is everything as before.
- Each inspector entry names its folder (`IFilesInspectorEntry::GetFolder`, the collector's prefix), and the
  inspector enumerates each folder once. The collectors only ever wanted names starting with their folder (the
  multiplayer list cuts the prefix off by length); the ELK's copies under `elk\game_data_base\` and
  `americanelk\game_data_base\`, which the old substring match also took, are no longer collected.
- `files inspector: <ms> ms, <folder> <streams>, ...` in the BK_DEBUG_LOG trace.

### Measured (win-home, release, the maintainer's command, lang-ru profile copy, cloud off)

| | launch to the cdv's first frame | window Not Responding |
|---|---|---|
| before (06f35a95d), 4 runs | 19.30, 19.05, 18.95, 19.15 s | 8.6, 8.2, 8.7, 8.2 s |
| after, 4 runs | 3.10, 3.40, 3.15, 3.50 s | 0, 0, 0, 0 |

The inspections: 5,338 ms at startup and about 8 s after the mod before; 36 ms and 110 ms after. The videos'
brightness is unchanged (1.004 to 1.016 of the source).

### The tier

`mod-scan-game-reads-it` (`tools/zig/mod_scan_game_reads_it.zig`) starts the real Game to its main menu without and
with a mod of 20,000 loose files under `objects\` and one custom mission. Every inspection must take under 1.5 s,
and with the mod the custom missions must be one more and every other folder the same. With the inspector set back
to the whole storage it fails: 7,240 ms without the mod, 9,190 and 11,599 ms with it. With the fix: 41, 39 and 44 ms,
custom missions 75 and 76.

### Tiers run (dark videos)

win-home, release (`-Doptimize=ReleaseFast -Dbuild-variant=release`), one `zig build` at a time:
`mod-scan-game-reads-it` (fails before, passes after), `test-streamio` (with a new test: an enumeration in
`Scenarios/Tutorials` lists that folder only), `test-bk-tools-l10n`, `list-lines-game-reads-it-ru` and `-de` (6 of 6
tutorials, 3 of 3 custom missions), `mod-language-game-reads-it`, `mod-compat-game-reads-it`, and
`install-game install-language-mods install-map-editor install-resource-editor install-elk verify-install-l10n`: all
pass. macOS and Linux are left to CI, the full sweep to the maintainer.

## One sun, picked as a mission starts (2026-11-13)

The maintainer, after the kit views: "The light source is the only issue. We want a single light source, this means if
we look to the north and the light comes from the left then if we look to the west we are looking against the light and
so on. We want the light source to be different each time the game loads but stays fixed during the game."

Round 2 ("The sun fixed in the world", above) already fixed the sun in the world, where 2003 had it. This round lets it
stand at any of four places and makes every picture follow it.

### Decision

- **The sun turn.** The sun stands at one of four quarter positions: sun turn t is the 2003 sun turned t times by
  (x, y) -> (-y, x) about the vertical, 0 where 2003 had it. It is the global var `GFX.World.SunTurn`
  (`NCameraTurn::SunTurn()`, `Sources/src/Main/SunTurn.h`), view state like the camera step: it never enters the game
  state, the commands or the network stream, so two players of one multiplayer game may each have their own.
- **The light index.** What camera step c shows of a world under sun turn t is what step c + t shows of the same world
  turned back by t quarters under the 2003 sun. A building at facing f then stands at facing f - t and shows turn
  (f - t) + (c + t) = f + c, so the picture's turn stays facing + step, and every pack made for "the sun as camera step l
  sees it" is the one for **light index l = (c + t) mod 4** (`NCameraTurn::LightIndex`). Round 2's `_r<k>_l<s>` was lit
  as the building's facing k - s stands in the world: with s read as the light index that is the same sentence, so the
  packs keep their names and their meaning, and under the 2003 sun the index is the step, as before. Light index 0 is
  the 2003 light: the variant's own pictures and `_r<k>`.
- **The pick.** `CInterfaceMission::NewMission` picks the turn before the terrain and the first object are made
  (`NewSunTurn`, `NCameraTurn::PickSunTurn`): where the player's Remastered option holds (`NCameraTurn::Allowed`, as for
  the turn keys: also in multiplayer and replays), a profile's first mission any of the four, a later one any of
  the other three, so two games in a row never have the same sun; else 0. The turn of the mission before is the
  player's profile's (`IUserProfile`'s var `Remastered.SunTurn.Last` in its `config.cfg`, set at every pick), so the
  rule holds through closing the Game and starting it again; a profile that never had the option never gets the var.
  The number comes from `std::random_device`, never from the game's synchronised generator (`Random()`, which every
  player and a replay must draw alike); `BK_SUN_RANDOM=<number>` stands in for it (the tier below). A
  restart of a mission is a new mission and picks again. The option must hold as the mission starts: switched on in a
  running mission it turns the camera but leaves that mission the 2003 sun.
- **Fixed during the game.** Nothing changes the var while a mission runs. The mission's save carries it in the
  mission's own chunk (16, beside the camera step's 15; written only where it is not 0, so saves under the 2003 sun and
  every older save read and write as before) and the load sets it when it finishes (`CMD_LOAD_FINISHED`), whatever the
  running process had picked or was forced to. `SunTurn()` answers 0 while the player's option is off, whatever the var
  holds: with Remastered off the Game is the 2003 game.
- **Forcing it.** `BK_SUN_TURN=0..3` in the environment replaces the random pick (not the option's rule: without the
  option the sun is the 2003 sun). The tiers use it, and `zig build run-remastered -Dsun-turn=<0..3>`. The existing
  Game tiers' harnesses set `BK_SUN_TURN=0`: their measures are of the 2003 sun.
- **The editors** never set the var: the Map Editor and the Resource Editor show the 2003 light.

### What follows the sun

- **Buildings** (`CMOBuilding`): pictures `LitModelPath( variant, turn, light )`, the shadow
  `ShadowModelPath( variant, turn, light )`, both by the light index where they went by the step. A building keeps the
  light index it is drawn for (`nDrawnLight`, saved where it is not the step) and draws again when the index changes
  though its turn does not: a load, or the option switched while a mission under a turned sun runs. Where the data
  holds neither a shadow alone nor a lit pack, the shadow is the step-0 shadow of turn `turn - light` (the building as
  it stands in the world turned back by the sun's turn, `NCameraTurn::LaidShadowTurn`) laid on the ground turned by the
  light index; under the 2003 sun that is round 2's own shadow turned by the step.
- **Kit views.** `bk-views kit` lays a picture for every turn under every light and a shadow of the kit model's own
  for each (`tools/blender/README.md`, the full 3D objects spec): all sixteen (turn, light) pairs of the 194 buildings
  are exact.
- **Props whose turns bk-views drew** (`CMOObject`): `side` now draws their three turns under each of the three lights
  (`1l1` to `3l3`, nine where there were three) and those turns' shadows alone under each of the four (twelve where
  there were three), so at a turned step a prop shows its turn's picture lit for the light index with that light's
  shadow under every sun. At step 0 under a turned sun it shows its 2003 picture relit (`<pack>_l<light>`,
  `objects-relight`) over a laid shadow: the step-0 shadow of its turn `-light` (`_r<4 - light>`'s own), turned with the
  ground by the light index. `side` does not make turn 0's shadows alone for props: for some it cannot compose them
  (ussr/summer/villagefence/09 at light 1, where the shadow falls behind the 2003 picture).
- **Flora, props without turns, props of four sides**: the relit picture `<pack>_l<light>`, and the 2003 shadow laid on
  the ground turned by the light index (a prop of four sides: the shadow of the side `turn - light`). A tree is a body
  of revolution to `relight`, so its light and its shadow's way are right and its shadow's shape is the 2003 one.
- **Fences**: the picture stays the segment of direction + step; the shadow is the 2003 shadow of the segment of
  direction - sun turn, laid turned by the light index and moved to the own segment's footprint (`FenceShift`, as the
  picture is; `vShadowShift`, saved).
- **Bridges** (`CMOBridgeSpan`): each part's shadow is the 2003 shadow of the span that shows the own one turned back
  by the sun's turn (`TurnedSpan`, the rule the pictures use for the step), at that span's place, laid turned by the
  light index. Where the 2003 data holds no such span (the begin and end spans S08 found no pair for), the shadow stays
  the 2003 sun's.
- **Vehicles, guns, aircraft**: `CScene::Draw` turns the season's `sunlight` by the sun's turn for the mesh light and
  the shadow matrices (the saved `sunlight` stays the season's own). **Infantry**: the world sun a soldier keeps for
  the shadow he casts from the air (a parachutist) is turned the same way where it is used.
- **The ground.** A map holds a shade for every terrain vertex, baked by the Map Editor for the 2003 sun
  (`CVertexAltitudeInfo::UpdateShades`) and read again from the map by every load. `CTerrain::ShadeForSun` (first line
  of `CTerrain::Draw`) gives every vertex the shade of the sun's turn when it is another than the one the altitudes hold,
  and builds the patches anew: `NCameraTurn::TurnedShade` moves the map's shade by what the turn changes in the light
  model's own answer for the vertex's normal (the Map Editor's normal, the season's sun), held to the model's range. So
  turn 0 and flat ground keep the map's shade exactly, a hand-set shade keeps its look, and a map baked as the model
  bakes it shows the model's shade for the turned sun. The map file and the editors are not touched.
- **Rivers and roads** shade their vertices by the ground's normal as they are built (`RiverBuilder.cpp`); the sun there
  is turned too. They are built as the mission starts and saved built, so they keep that light.

### Still the wrong light under a turned sun

- **Infantry**: a soldier's lit side and the small shadow at his feet are painted into his 2003 animation pictures
  (round 2, "left as drawn"). They show the 2003 light under every sun, as they do at every camera step.
- **Vehicles' lit side**: the GPU renderer has no directional term (round 2); a tank's shading is its texture's. Its
  shadow follows the sun.
- **Winter maps, buildings**: there are no kit views of a winter. A winter map shows the turns `side` drew: lit for the
  light index in `_r<k>_l<k>` only, for the 2003 light in every other folder (kit copies them from the turn's own),
  with the mesh's shadows, which are right under every light. (Changed 2026-12-07 and 2026-12-08: all 94 buildings
  with a 2003 winter picture have winter kit views under every light, see "Winter kit views for every building" in
  the full 3D objects spec; what is said here holds for a mod's own building without them.)
- **Buildings without a tracked mesh** (none of the 194; a mod's own) and any object without turns: the 2003 picture,
  and its 2003 shadow laid turned by the light index.
- **Terra objects** (craters, painted ground): the painted relief is the 2003 light's (S03); a shadow sprite of one is
  laid turned by the light index.
- **Bridge spans without a turned pair**: the 2003 sun's shadow (above).
- **Effects, particles, the minimap and the fog** do not show the sun.

### The tiers (one sun)

`zig build test-sun-turn` (`tools/zig/sun_turn_test.cpp`, a header-only test as `test-remastered`): the pick is 0
without the option whatever the number and the mission before; the first pick covers the four turns evenly, a later one
the other three evenly and never the one before it, over a chain of 200 picks too; `BK_SUN_TURN` forces `0` to `3` and
nothing else; the light index is (step + sun) mod 4 and the step under the 2003 sun; `SunTurn()` is 0 while the option
is off, the var's turn with it, also in multiplayer and a replay; the laid shadow's turn is facing - sun for every step;
the sun's direction turned t times; and the ground's shade: turn 0 and flat ground keep the map's shade, the half turn
swaps a lit slope's shade with the shaded one's, a hand-set shade moves by the turn's change within the model's range.

The Game tiers are tests of `tools/zig/camera_turn_full3d_game_reads_it.zig`. Each starts the Game with Remastered
already on in its scratch profile (a run of the main menu sets the option first: the pick is made as a mission starts)
and `BK_SUN_TURN` forced. A run shoots each camera step twice, the scene and then the objects alone with the terrain
and shadow passes taken off by the mission's own toggle messages, so both shots of a step are one view.

- **`camera-turn-kit-sun-game-reads-it`**: E_House01_1 by its kit views (`side` then `kit` into a scratch mod) at own
  facing 2 on road3d, the sun forced to each of 0 to 3, all four steps: 16 views, in which the turn is step + 2 and the
  light step + sun. Held: the shot against the fixture `1_<turn>_l<light>.png` at its zero cross (IoU 0.95, colour 2.0,
  within a pixel); the turn's fixture under any other light at least 4.0 off in colour; where 100 shadow pixels show,
  the shadow against the fixture `1_<turn>_s<light>.png` (IoU 0.8 on the ground the house leaves in sight), better than
  any other light's, joined to the house (0.95); and where 1000 show, its mean within 35 degrees of the way the turned
  sun casts. Measured (win-home, Windows x64, debug Game, 2026-11-13):

  | sun | picture IoU / colour | nearest other light's colour | shadow IoU (best other light's) | joined | off the turned sun's way |
  |---|---|---|---|---|---|
  | 0 | 0.999 to 1.000 / 0.00 to 0.34 | 17.67 to 39.74 | 0.980 to 1.000 (0.134 to 0.318) | 1.000 | 9.3 to 32.7 deg (576 px: not held) |
  | 1 | 1.000 / 0.00 to 0.36 | 37.01 to 39.49 | 0.902 to 0.999 (0.050 to 0.315) | 1.000 | 2.4 to 13.8 deg (255 px: not held) |
  | 2 | 1.000 / 0.00 to 0.34 | 30.45 to 37.82 | 0.956 to 1.000 (0.073 to 0.214) | 1.000 | 4.9 to 12.3 deg (320 px: not held) |
  | 3 | 1.000 / 0.00 to 0.32 | 17.54 to 39.74 | 0.983 to 1.000 (0.063 to 0.223) | 0.992 to 1.000 | 1.2 to 26.1 deg (250 px: not held) |

  Every view at its zero cross (0, 0), at step 3 (0, 1) as in the tiers before. The light from the viewer's back (light
  index 1) leaves 250 to 576 shadow pixels in sight at the house's sides, whose mean says nothing of the way.

  **2026-12-03: the house's own picture is part of the mask.** With the house's views of the model of 2026-11-19 (in
  the repository since `a861e3b3a`) the tier failed at sun 2, step 3 (turn 1, light 1): shadow IoU 0.73 on 390 pixels.
  The shadow was right (640 pixels drawn, all of them the picture's); 207 more pixels counted as shadow lie on the
  house's boarded wall under its lean-to roof, which is near black there (24 and under), joined to the backdrop
  through the gap beside it, so `solidShot`'s flood took it for ground, and the ground shot is lighter than the wall.
  With the house's views as on `main` the same code passed. The test now paints the pixels of the kit view laid at its
  zero cross into the solid shot too (`coverWith`); the Game is unchanged. Measured again (win-home, Windows x64,
  debug Game): shadow IoU 1.000 in all sixteen views (before the fix 0.728 to 1.000), picture IoU 1.000, colour 0.00
  to 0.37, the nearest other light's colour 18.23 to 38.42, joined 1.000, 224 to 5521 shadow pixels.
- **`camera-turn-sun-state-game-reads-it`**, the house at facing 0:
  - *A mesh's shadow.* The house and a T-34, each alone on the same spot under sun turn 1, paused, at the four steps.
    A shadow's way is the mean of its pixels from the footprint's middle (the tank: its place) on the world's ground.
    One step's mean leans towards the viewer, because the object hides the far part of its shadow (a tank's is a rim
    round its hull): the house 0.4, 16.0 and 27.5 degrees off the turned sun's way at steps 1 to 3, the T-34 34.4, 7.1
    and 42.5 (at step 0 the light comes from the viewer's back and 250 and 294 pixels show). Under one sun the shadow
    is one shape on the ground, so what is held is the mean of what the four steps show together (`worldCastWay`:
    every step's pixels brought back to the ground in cells of 2 world units, their union): within 35 degrees of the
    turned sun's way, and of each other. Measured: the house 16.6 degrees off the turned sun's way (73.4 off the 2003
    sun's), the T-34 9.1 (80.9), the two 7.5 apart.
  - *A save keeps the sun.* The mission is started under sun turn 2 (the log: `BK_MAP_TRACE: sun turn 2`), turned to
    step 1, shot (turn 1 under light 3: IoU 1.000, colour 0.00, at 0, 0; another light 20.20 off) and saved; then the
    option is taken off in the running mission: the same turn under light 1, the step's (1.000 / 0.00; 37.82), the
    redraw on a light that changes while the turn stays. A Game started with `BK_SUN_TURN=1` loads the save from the
    main menu: `sun turn 2 (loaded)`, the same view under light 3 (1.000 / 0.00; 20.20), and a turn on shows turn 2
    under light 0 (1.000 / 0.37; 39.93).
  - *Started again, another sun.* The last mission that profile started was the saved one's, under sun turn 2. Two
    more Games are started on the house's map with nothing forced and `BK_SUN_RANDOM=1` in place of the machine's
    number: the logs say sun turn 0, then 2 (after turn 2 the number 1 picks 0, after 0 it picks 2; a Game that did
    not know the mission before would say 1 both times), and the profile's `config.cfg` holds
    `Remastered.SunTurn.Last` 2.
  - *Without Remastered.* A profile that never had the option, `BK_SUN_TURN=2`: the log says sun turn 0, the house is
    its view of turn 0 under light 0 (1.000 / 0.00; light 2's is 41.77 off) with that view's shadow (IoU 0.904 to
    1.000 over the runs; light 2's 0.007), the turn key changes nothing, and its `config.cfg` holds no
    `Remastered.SunTurn` var.
- **`camera-turn-sun-terrain-game-reads-it`**: road3d without its road, raised to a cosine hill (120 high, 14 cells'
  radius) with the shades the Map Editor's rule bakes for the 2003 sun; the ground alone, the sun forced to each turn.
  The mean brightness of a 41 pixel box half way up each of the four slopes (facing -x-y, +x-y, +x+y, -x+y), each over
  its own mean of the four suns: the slope facing sun t's light 1.196 to 1.210, the one across 0.790 to 0.804, the two
  beside 0.999 to 1.001; the lit slope 1.31 to 1.79 times the one across in raw brightness (floor 1.25). Without
  Remastered and `BK_SUN_TURN=2` the four boxes are the 2003 sun's to 0.00.

What the tiers do not hold: flora, props, fences and bridges under a turned sun are drawn by the rules above and were
not shot; the kit shadows of the other 193 buildings are held by the round trip (each pack against its fixture), not by
a shot.

## Three older Game tiers that failed on Windows (2026-11-14)

`camera-turn-game-reads-it`, `camera-turn-sun-game-reads-it` and `camera-turn-world-game-reads-it` failed on the
Windows machine, with the same numbers on a Game installed on 2026-10-31. The Game drew what it should in all three;
each tier measured something that is not the object's picture, or held a shadow to a shape it no longer has.

- **`camera-turn-game-reads-it`** (E_CTownHouse01_2 at facing 3, step 3: IoU 0.945 under the floor 0.95). At that step
  the town house shows turn 2 at its highest place on the screen (411, 258), its spire in the message line and the
  dark band over the top of the screen. The runs at facing 0 have left those rows out since 89617eac7; the runs of
  facing.xml did not. They do now: 1.000 / 0.00.
- **`camera-turn-sun-game-reads-it`** (the shed's shadow at step 2: IoU 0.280 under the floor 0.35). Known since
  2026-10-30 (the full 3D objects' spec, "The hand test of 2026-10-30"): the shed's turned shadow is its model's own,
  the step-0 one the 2003 artist's, so the one is not the other turned. The shed is now held to the rest of the rule
  (closer to the shadow turned than not turned, the centroids within 30 degrees: 11.8 and 4.5); its IoU is reported.
  The tank and the tree keep the floor.
- **`camera-turn-world-game-reads-it`** (ShellBox01 at step 1: 0.342; Swing01 at step 3: 0.456). Both stand then at the
  ring's right (879, 384), and the window of 300 pixels a prop is measured in reaches the cursor the schedule parks at
  1000, 400. On Windows the shot shows the cursor's picture (24 x 23 pixels): 101 box pixels of 295 drawn in the
  window is the 0.342. The measure leaves the cursor's box out (`underCursor`): 1.000 for both. Whether the Linux shots
  show the cursor was not looked at; the tier passed there on 2026-10-30.

Run 2026-11-14 on Windows x64 (debug Game of `main` at 8f372bb6a, each tier's test program started as `build.zig`
starts it): the three tiers pass. Not run: the other tiers that share `runGameWith` (units, state, village, missions,
full3d, kit), which the change of `camera_turn_game_reads_it.zig` only names the parked cursor's place for; macOS and
Linux.

## Tutorial 5 by hand: wall shadows and walls over houses (2026-11-30)

The maintainer's hand test of the aircraft tutorial (`tutorial\tutorial5.bzm`, a desert town of kit houses, 453 segments of
`A_Fence` and the `A_Mount` rocks) with Remastered on, the first on a mission map: "The sand patches inside the shadows
should not be there", "The shadow should be a single shadow", "the rocks need its own models, they are just flipped to the
side", "Overlapping of the walls must be handled. There are multiple examples of this."

### A wall's shadow

- **Cause.** Under a turned light a fence segment laid the 2003 shadow of the segment its direction turned back by the
  sun's turn has, turned with the ground (round 2). A wall along world y throws its 2003 shadow towards the camera, and its
  sprite holds the whole band. A wall along world x throws it behind itself: the 2003 sprite of such a segment is a sliver
  beside its end and a line under its foot (`A_Fence` frames 4 to 7), and the fill of round 4 closes it to a small hull.
  Laid turned, a row of such segments was a row of blobs beside the wall.
- **Fix (`ISpriteVisObj::SetGroundCast`, `SBasicSpriteInfo::bCast`).** Under a light index other than 0 a fence segment's
  shadow sprite holds the segment's picture (the pack `1`, the frame drawn), at the picture's place, and is laid as the
  shadow that picture casts: every pixel is taken to stand on the upright plane through the middle line of the segment's
  own footprint (`CMOObject::ApplyCameraTurn`), and `CDrawVisitor::AddSingleSprite` maps a screen offset from that line's
  point, so much of the line and so much of the upright, to as much of the line and as much of the sun's throw on the
  ground (the frame's view matrix and the scene's sun, the one mesh shadows use). `CastSquare` moves the square's corners
  and draws it black; the shadow pass darkens a pixel once, so the segments of a wall make one band. The shadow's outline
  is the wall's own (its ragged top, a broken segment's stump), under every sun at every step. Saved as chunk 14 of
  `CMOObject`.
- **Not changed:** light index 0 (the 2003 view under the 2003 sun, and every step whose turn the sun's turn undoes) keeps
  the 2003 shadow of the segment drawn, which is right there: a wall that hides its shadow shows the sliver. Those shadows
  are the 2003 artist's, about half as long as the sun of `consts.xml` throws them, so a wall's shadow grows when the
  light index leaves 0. Flora, props and bridges keep their laid 2003 shadows.
- **Seen** (`zig-out/local-test/feedback-1130/walls-all.png`, tutorial 5 at world 1309, 6450 under the four turns of the
  sun at the four steps, debug Game on Windows x64): one band along every wall, on the side the houses' shadows fall to.
  No tier measures the band yet.
- **Tier.** `camera-turn-sun-game-reads-it`, "a turned shadow reaches its object's foot", held its VillageFence segment
  to the hull of its 2003 shadow turned; the cast shadow is not that shape (at steps 1 and 2 it lies behind the fence
  and shows between the pickets: 36 and 103 pixels), so the segment (`cast`) is now held to its foot (6, 6 and 3 pixels
  of lit ground against 6 at step 0) and its darkness (0.527 and 0.542 against 0.503) only. The tier passes, as do
  `camera-turn-world-game-reads-it` and `camera-turn-kit-game-reads-it` (Windows x64, debug Game, 2026-11-30).

### Walls over houses

- **Cause.** A building's picture takes its depth from the front edge of its 1.xml grid (`CSpritesPackBuilder::Pack`: the
  2003 code also finds the picture's lowest pixel in a square's side columns, and overrides it with the locked tiles'
  wherever these reach). A kit model stands up to half a cell inside that grid (A_H08, A_H07: 7 to 16 AI units on most
  sides), and the map's fences run along the grid's edges and into its tiles. A segment that ends inside the grid but
  before the model's wall lay behind the house's depth and was cut where the house's picture covers it, as if it came out
  of the wall; where a model stands out over its grid the segment was drawn over the wall. At step 0 a 2003 map hides most
  of this behind the houses; the other steps show the far sides.
- **Fix (`SPackParameter::nFootDepth`, `bk-sprite compose-pack --foot intact|ruin`, `bk_views.kitFoot`).** A kit view is
  a model's render, so it stands on the ground exactly where its lowest pixels are. `bk-views kit` composes a kit view's
  picture with `--foot`: the depth of a column is the picture's own foot line there. No column lies further up than a
  neighbour's foot and half the way to it (a wall's base recedes a row in two columns; an eave that hangs over has no
  foot), and the line goes on so past the picture's sides, so a pack does not depend on its canvas. `intact` (state 1)
  takes the line as it is; `ruin` (states 2 and 3), whose rubble lies on the ground before the walls, no nearer than half
  a cell in front of the grid's edge. Every other pack (2003 pictures, mesh renders, winter) keeps the grid.
- **Held by** `bk-views-roundtrip --kit=`, which composes a kit state again with the same `--foot` and compares the pack
  byte for byte (all 194 buildings, `zig build camera-turn-mod`, 2026-11-30).
- **Seen** (`zig-out/local-test/feedback-1130/overlap-before-after.png` and `h07-after.png`, the same spots before and
  after): a wall that ran half hidden through a house's face now stands whole before it or ends in it, at all four steps.
  No tier measures it yet.

### Not done

- **The rocks.** `Data/Objects/TerraObjects/Africa/Summer/A_Mount/01` to `17` are terra objects: their pictures turn flat
  with the ground (S03), right for a dune's edge and wrong for a rock 100 pixels high. Taken up on 2026-12-01, below.
- **The sand at the foot** of the other 179 buildings' kit views (`tools/blender/README.md`).

## The rocks stand (2026-12-01)

The maintainer on the fourth point of the review above: "We need models, I agree ... Please create the models to the best
ability you have."

- **Models.** TRELLIS.2 from each rock's one 2003 picture, by program, outside the repo (`tools/blender/README.md`, "The
  rocks"). A rock's picture cut out comes back as a slab a tenth as thick as long; shown standing on a round piece of the
  Game's ground it comes back as a rock, and the disc gives the model its ground plane, scale and place. The model keeps
  the texture TRELLIS.2 gave it; brightness and hue are set against the 2003 picture, nothing of the picture is laid on it.
- **Views.** `tools/zig/fixtures/bk-views/kit-objects/` (tracked): `index.json` and per rock, by its path under
  `Data/Objects`, the same files a building's kit views are: `1_<turn>_l<light>.png`, `1_<turn>_s<light>.png`,
  `views.json`. A rock has one state and no 2003 shadow.
- **Step.** `bk-views kit <kit-dir> <variant-dir> --own-turns <out-dir>`: `side` draws no turns of a terra object, so each
  turn's folder starts as a copy of the rock's own; the views are then laid as for a building, the picture's depth from
  its own foot line (`--foot intact`), and the model's shadow in every folder, turn 0 at light 0 too. `zig build
  kit-objects` runs it for every rock of the index, makes the round trip of every pack against its kit view
  (`bk-views-roundtrip --kit=`), and installs the folders into the mod under `data/objects`; `kit-views`, `full3d-mod`,
  `camera-turn-mod` and `install-all` depend on it.
- **Game (`CMOObject::bStands`, `DrawnType`).** A terra object whose data holds its turns (`<folder>_r1\1.san`) is made
  with a shadow sprite and stands in the scene as an object: it goes to the sprite objects' area and not the terra
  objects', so it is drawn with a depth, among units and houses, and no longer under everything; `ApplyCameraTurn` and
  `PreloadCameraTurn` take a prop's path for it (the turn of the camera's step, lit by the light index, the model's
  shadow as it lies), at step 0 too, where under a turned sun it shows `<folder>_r0_l<l>`. Saved as chunk 15. A rock
  without turns in the data (no mod, or one of those not modelled) is the 2003 terra object, drawn flat.
- **Not changed:** the rock's 1.xml (its passability and its place are the 2003 ones; the model's foot does not follow the
  grid, which lies off the 2003 picture as well), the AI, the Map Editor's view of a rock, the other terra objects. The low
  mounds and scarps `09` to `17` have no views and stay flat: two modelled as a trial came out as the same flat patches.
- **Found on the way (`CSpriteVisObj::SetPosition`).** Under a turned sun a mission began without its trees, market stalls
  and (now) rocks at step 0; they appeared with the first turn of the camera. A sprite keeps its place with its picture's
  data, a pack's in `info2`, and `SetPosition` moved `info` alone. An object whose picture is changed as it is made (the
  light index is not 0: `CMOObject::ShowPicture`) reads that data in `Create`, before the world places it, and the scene's
  own `Update` at the same game time reads nothing again, so it was drawn at the map's origin. `SetPosition` now moves
  both. Seen in `zig-out/local-test/rocks/back-sun1-both.png` (before: the start of tutorial 5 under sun turn 1 against
  the same view after a full turn of the camera) and `fixed-sun1-both.png` (after: the two alike); the capture of
  2026-11-30 under that sun (`feedback-1130/walls-sun1-step0.png`) shows the village without its palms.
- **Which rocks.** The eight tall ones, `01` to `08`: 105 of tutorial 5's 108 rocks. Their outlines lie on the 2003
  pictures at step 0 by 76 to 91 percent (with the sand TRELLIS.2 builds at the foot; it is cut from the views). Three
  needed another draw of TRELLIS.2 (`02`, `04`, `05`: the first was a ball or a thin piece). Review sheets:
  `rocks_20261201.pdf` in the maintainer's reviews folder.
- **Seen** (`zig-out/local-test/rocks/eight-a-all.png` and `eight-b-all.png`, tutorial 5 at world 522, 4273 and 8464,
  5425, the four steps under the 2003 sun; `eight-a-sun2-all.png` under sun turn 2; debug Game on Windows x64): every
  rock of the eight kinds stands at every step, lit by the turned sun where it is turned. Rock 03's mean colour at step 0
  is within 4 percent of its 2003 picture's in a capture made before it was modelled (`try08-step0.png` against
  `five-step0.png`, 87/69/32 against 84/67/31). No tier measures it: no tier's map holds a rock.
- **Known weak points.** Rock 05 is more yellow than the others. Rocks 02 and 04 are thin ridges seen from the side
  (steps 1 and 3). Rock 06 keeps orange patches from TRELLIS.2's texture. A rock's far sides are in shade at steps 2
  and 3, as a house's are, and darker than any 2003 picture of a rock.

## Rocks turn in the Map Editor, and the drops (2026-12-02)

The maintainer on the report above: "The thin ridges are tricky. They are not meant to be ridges but drops, so the ground
should be higher on the upper side than on the lower. Can this be done?", "The low mounds, do they look bad as flat
patches, or normal?" and "We definitely need the map editor to support the models."

- **What the Map Editor already did** (looked at on 2026-12-02; the report of 2026-12-01 said it laid the rocks flat, which
  nobody had looked at): started with the mod (`zig build run-remastered-map-editor`) it draws with the Game's own objects,
  so a rock stands there as in the Game, with its shadow; the Place tool lays a new one and the Select tool takes it. Without
  the mod it shows the 2003 pictures.
- **A rock turns by quarters, as a building does.** Q and E did nothing on a rock ("the engine would not take that
  placement"). Now a terra object whose model's views the data holds turns by a quarter a press, the map keeps the turn as
  its `Direction`, and the Game with Remastered on draws and lays it turned: `NCameraTurn::StandingTurn` takes a terra
  object by its pictures as it takes a building (`bByPictures`; `NStatsTurn::TurnOf` and the AI's `AddObject` for a terra
  object, whose stats are `SObjectRPGStats` and turn by `GetTurned`, the footprint with the picture; the AI keeps the map
  Direction for the client), `CMOObject` draws turn `DrawnTurn( facing, step )` of a standing rock under the light index
  (the views hold every turn under every light) and hears the facing as a prop of four sides does, and the bridge's
  `TurnsByQuarters` and the Place tool's ghost know such a rock. A rock drawn flat (no views) does not turn, as before.
  With Remastered off, without the mod, and in multiplayer a turned rock is the 2003 one at its 2003 place
  (`FacingCounts`). One model so gives a map four rocks.
- **Measured** (`camera-turn-kit-editor-reads-it`, which now holds the rock A_Mount_03 beside the three buildings: laid
  with `kit --own-turns` into the scratch mod, selected and turned with E to facing 1 in the installed Map Editor): what
  the editor draws is the fixture's view of turn 1, mean colour difference 0.00; the best other turn 42.52, the 2003
  picture 38.01 (ceiling 2, margin 10). Seen: a rock placed on tutorial 5 and turned to 0, 90, 180 and 270 degrees
  (`zig-out/local-test/rocks2/ed-turn3-all.png`), and the saved map at facing 1 in the Game at the four steps
  (`gturn-all.png`).
- **Was not done in the editor, see the next section:** a rock that a 2003 map holds could not be selected, with or
  without the mod. Such a map's terra objects carry link ID 0 (tutorial 5: 1,844 of its 2,645 objects, the 108 rocks
  among them), and the bridge names an object by its link ID (`TilePickable`, `PickableLink`; M3's decision, `CountIn`'s
  note). It was the editor's rule for every such object and older than the models; a rock placed in the editor has a
  link ID and is selected, moved, turned and deleted as anything else.
- **The low mounds `09` to `17`** stay flat. Looked at in the Game (tutorial 5 holds one each of 14, 16 and 17 at world
  1790, 8330; `mounds-all.png`, the four steps): a patch of red earth on the sand that turns with the ground, as the
  dunes' and the dry soil's patches around it do; nothing of it stands, so nothing tips over.
- **The drops (`02`, `04`).** Their 2003 pictures show a face and above it the sand of higher ground, fading out; on the
  Game's level ground a picture can end high and a model cannot, and TRELLIS.2 made the face with a thin cap, a ridge from
  the side. The ground behind the crest is now built by program (the pipeline's `rock_drop.py`; `tools/blender/README.md`):
  seen from above, every point behind the rock takes the height of the rock's top where it left it, stays level for the
  first part of its reach and comes down to the ground; to the sides the reach shortens to nothing. It is coloured as the
  rock's own top, lit mostly as level ground (the Game lights its terrain alike on every side of a rise; lit as a slope
  it stood grey beside the sand where the sun was behind it), casts no shadow of its own, and fades out at its lower
  edge, thinned out in a pattern of four by four pixels, as the 2003 pictures fade their sand (a Game picture has no
  half-clear pixels). The ridge views of 2026-12-01 are kept in the pipeline (`export_ridge_20261201`).
- **The drops as seen in the Game** (`zig-out/local-test/rocks2/drop-a-all.png`, tutorial 5 at world 750, 3100 under the
  2003 sun, and `drop-b-all.png` at 7270, 3040 under sun turn 2; the four steps each): at step 0 the face has its ground
  behind it, as the 2003 picture has. At the other steps the raised ground is a smooth mound of its own tint on the
  terrain: it is a picture of sand laid over terrain that has another texture and the mission's own shade, and under sun
  turn 2 it is darker than the sand around it; one view of rock 02 shows the terrain through a gap between the cap and
  the raised ground. A trial for the maintainer to judge, not an approved look. What would make the higher ground look
  like ground is the terrain itself raised behind the face (its own texture and shade): not done, as it changes the
  ground of a 2003 map, and that is the maintainer's decision.
- **Tiers run** (debug, Windows x64, one at a time, after the last engine change): `camera-turn-kit-editor-reads-it`,
  `camera-turn-kit-game-reads-it`, `camera-turn-editor-game-reads-it`, `camera-turn-world-game-reads-it`,
  `map-editor-smoke`, `map-editor-auto` and `test-editor-bridge` (107 minutes, in the background and waited for) exit 0.
  `zig build kit-objects` lays all eight rocks, every pack through the round trip. Not run: the other camera-turn and
  Map Editor tiers, the Resource Editor's, macOS and Linux.

## The drops are kept, and a 2003 map's own objects get an ID in the Map Editor (2026-12-02)

The maintainer on the report above: "This version looks good keep it. Give it an id, please. We are in remastered waters
so we can make massive changes to improve the game."

- **The drops `02` and `04` are approved as they stand** (the third version of `rock_drop.py`, in the kit-objects
  fixtures and the mod). The ridge views of 2026-12-01 stay in the pipeline only as a record.
- **Every object a map holds under link ID 0 gets an ID of its own when the Map Editor opens the map**
  (`NMapOverlay::LendLinkIDs`, called by `InstallMapInSession` on the snapshot before the working copy and the engine are
  built from it; counted up from 65,536 above the map's next free ID, plain objects first, then scenario objects, each
  list in its own order). The snapshot, the working copy, the engine's link table and the records the editor reads all
  hold it, so such an object is picked by a click and by both rubber bands, moved, turned, deleted and restored as any
  other. On tutorial 5 that is 1,844 of 2,645 objects, the 108 rocks among them.
- **A new object is numbered as before.** The lent IDs lie far above the map's own and do not count for the ID an added
  object, span, fence piece or trench piece takes (`NextSessionLinkID`, `NMapOverlay::NextLinkID` with the lent ones; the
  session's floor passes them over, `RaiseLinkIDFloor`). The first version lent from one above the map's highest ID,
  and an added object then took an ID above the lent ones: slice 1 of `test-editor-bridge` failed five checks
  (`TestObjectEdits` "the two paths agree on the link ID" and three saves that differed from the overlay's own map). A
  saved map now holds the IDs the editor wrote before the change.
- **A save takes the lent IDs back** (`NMapOverlay::TakeBackLinkIDs` on a copy of the snapshot in `SaveSessionMap`; the
  session keeps its names): a record still holding a lent ID that nothing in the map names is written under 0 again, at
  whatever place and facing it has now. So a map opened and saved without a change is still the same bytes, and a turned
  rock changes one field of one record. A lent ID something names by then (another object's `nLinkWith`, a start
  command's unit or target, a reserve position's gun or truck, a bridge, a trench) stays the object's own and is written.
  The file needs no ID for a rock: its place and `Direction` are in its own record, and scripts name objects by script
  ID. This is less than the report offered ("changes those records when the map is saved"), chosen because nothing is
  lost by it and the editor's oldest promise, the unchanged save, holds.
- **Not changed:** a link ID above 0 that several records share. No ID is lent (a reference to it could mean any of
  them), an edit is refused as before (`RefuseSharedLinkID`), and the engine asserts on the second of them in a debug
  build ("Repeated link"). Whether a shipped map holds one outside a bridge's spans was not looked at.
- **A click on the ground selected the ground patch that lies there** (as built on 2026-12-02; changed the day after,
  see the next section). Sand, snow, grass and dirt patches are terra
  objects too and answer a click as the rocks do, and as a patch laid with the Place tool always did (it has a link ID).
  Seen on coldwinter: a click 40 pixels left of and 120 above the view's centre takes the snow patch `W_Snow02`
  (`zig-out/local-test/rocks2/ids3c-click.png`, link ID 65,795), where it took nothing before. The scene's pick lists units, then
  buildings and props, then terra objects (`CScene::Pick`, read in the source, not measured), so a patch answers only
  where nothing else is under the cursor. The Map Editor's smoke script (`smoke.zig`), which four tiers start with,
  clicked that very spot as bare ground; its spots were measured again on a 20-pixel grid and moved (`place_at`,
  `placed_pick`, `drag_via`, `drag_to`, `empty_ground`).
- **Proved:** `test-map-files` (`TestLentLinkIDs`: every 0 lent, in order, others kept; all taken back gives the map as
  it was; one of each kind of reference keeps its ID and a moved one goes back to 0) and `test-editor-bridge`
  (`TestLentLinkIDs`, in place of `TestSharedLinkIDIsReadOnly`, whose shared ID was 0: no record of open arnheim is under
  0, the engine holds each under its ID, one moves, deletes, comes back, the save equals the file with that one
  record moved, and an object added beside them takes the map's own next ID; `TestObjectsReadBack` expects the lent IDs
  in file order). Seen: tutorial 5's own A_Mount_07 selected with the Ctrl band in the installed Map Editor with the mod
  (link ID 66,432 in the Properties panel), turned to 90 and 180 degrees with E
  (`zig-out/local-test/rocks2/ids3-all.png`); the save differs from an unchanged save of the same map in one byte,
  that rock's `Direction` (0 to 0x8000), and both saves are the same bytes the first version's numbering wrote.
- **Run on Windows x64 (debug) after the last change, all passed:** `test-map-files`, `test-editor-bridge` in its five
  slices (`-Deditor-bridge-shard=1` to `5`), `install-game install-map-editor`, `test-editor-core`,
  `test-map-editor-view`, `-panels`, `-testlaunch`, `-auto`, `test-map-editor-engine`, `map-editor-host-check`,
  `map-editor-smoke`, `map-editor-auto`, `map-editor-auto-m2`, `map-editor-m3-auto`, `map-editor-game-reads-it-m3` and
  `camera-turn-kit-editor-reads-it`. **Not run:** the bridge test's other steps (`test-editor-bridge-m2-sweep` among
  them), the other camera-turn tiers, the Resource Editor's tiers, macOS and Linux.

## Ground patches answer Alt only (2026-12-03)

The maintainer on the report above, asked whether the patches should stay clickable: "what about single click but with a
key pressed, so single click selects nothing but <modifier> + click selects?", and then: "What about a band, can we
choose to select the patches or not?"

- **The rule: Alt means "ground patches too".** In the Select tool a plain click passes a ground patch over (the click
  clears the selection, a drag from there opens the rubber band and moves nothing), and Alt + click takes it. A rubber
  band leaves the patches out of what it selects and takes them too when Alt is held as the button is let go; the Ctrl
  band, by tiles, the same with Ctrl + Alt. Alt counts at the release because Alt at the press, on a patch, takes that
  patch and starts moving it.
- **Why Alt:** Ctrl toggles a member and starts the tile band; the Select tool reads no Shift (the first answer to the
  maintainer said Shift extends the selection, after a comment in `view.zig`; the tool has no such path, and the answer
  was corrected); the Heights and Damage tools use Alt + left as the middle button, which stays.
- **What a ground patch is:** a terra object that blocks no tile, by its stats' passability (`IsGroundPatch`,
  `IsGroundPatchLink` in `EditorBridge/session.cpp`). Counted over the 273 stats files under
  `Data/Objects/TerraObjects`: the sand, snow, grass, dirt, soil, flower, water and shell-hole families block nothing;
  the rocks (`Mount`, 17 of 17), stones, banks, coasts, dunes and jetties all block; `Ravine` (40 block, 7 do not),
  `Big`, `Little`, `Garbage`, `Lightgrass` and `Planking` hold both kinds. So a rock answers a plain click with the mod
  and without it.
- **How:** the pick answers twice (`BkEditorObjectAndSolidAt`: the first object under the point as `BkEditorObjectAt`
  answers it, and the first that is not a patch, so a rock a patch lies over still answers), the pointer carries both
  (`tools.Pointer.object`, `.solid`, `.alt`, `selectable()`), and the bands' answers and the right click's cycle are
  filtered in the tool (`Selector.withoutGround`, `BkEditorIsGroundPatch`). No other tool reads the difference.
- **Changed with it:** a patch laid with the Place tool, which a plain click took until now, needs Alt as the map's
  own do.
- **Proved:** `test-editor-core` ("a plain click passes a ground patch over, and Alt takes it": click, drag, both
  bands, a tank under a patch); `test-editor-bridge` (`TestGroundPatchesArePassedOver` on coldwinter: no snow record
  is ever the solid answer, only a terra object is passed over, `BkEditorIsGroundPatch` says patch exactly of the
  answers passed over and of every snow record); and the smoke script on the real engine, four more steps on
  coldwinter's snow patch `W_Snow02`: a plain click on it clears the selection, Alt + click selects it, a rubber band
  over trees and patches selects the ones that stand and no patch, and the same band let go with Alt held selects
  those and the patches.
- **Seen:** the click of 2026-12-02 again, 40 pixels left of and 120 above the centre on coldwinter: nothing is
  selected (`zig-out/local-test/rocks2/ids5c-click.png`), where the day before it took `W_Snow02`
  (`ids3c-click.png`). The scripted run has no Alt for a click, so the Alt side is the smoke script's and the tests'.
- **Run on Windows x64 (debug) with both changes, all passed:** `test-editor-bridge` in its five slices,
  `install-game install-map-editor`, `test-editor-core`, `test-map-editor-view`, `-panels`, `-testlaunch`, `-auto`,
  `test-map-editor-engine`, `map-editor-host-check`, `map-editor-smoke`, `map-editor-auto`, `map-editor-auto-m2`,
  `map-editor-m3-auto`, `map-editor-game-reads-it-m3` and `camera-turn-kit-editor-reads-it` (a comment in
  `commands.zig` changed after the first ten of them). **Not run again:** `test-map-files` (the map file code is as
  it passed on 2026-12-02). **Not run:** the bridge test's other steps, the other camera-turn tiers, the Resource
  Editor's tiers, macOS and Linux.

## The market stalls are models (2026-12-03)

The maintainer on tutorial 5 with Remastered on, at a turned camera step: "And the tents have some lying textures". The
market stalls (`Objects/SimpleObjects/africa/summer/a_counter_NN/MM`, on the map as `A_Counter01_01` and so on) stood as
tables on stilts with the cloth's stripes smeared along their tops.

- **Cause.** A stall is a prop of `shape-ids.json`: `bk-views side` fits blocks to its outline and projects the 2003
  picture onto them. A stall is cloth on a frame, so the stripes of the canopy and of the hanging cloths land on a block's
  level top and are stretched along it; the cloths' own shape, the table and the jars are gone. Nothing in `side` can
  turn such a picture. The turns' packs are fully opaque: the "see-through" stalls beside the solid ones are the pale
  yellow `a_counter_01/01`.
- **Models.** Six stalls stand on tutorial 5 (`a_counter_01/01`, `02`, `05`, `a_counter_05/01`, `02`, `03`). Each is
  built by program outside the repo (`D:/bk-v2/stalls`, `README.md` there): posts and poles, a sagging canvas, hanging
  cloths, a plank table on trestles, a rack, turned jars and bowls, all from one table of numbers per stall read off its
  2003 picture. The stripes are colours of the cloth's own faces, in the picture's colours; no pixel of the picture is
  laid on a model. Outline against the 2003 picture at step 0 (IoU): 0.87, 0.77, 0.85, 0.79, 0.72, 0.72.
- **Views.** `tools/zig/fixtures/bk-views/kit-objects/SimpleObjects/africa/summer/a_counter_NN/MM/`, the same files as a
  rock's, and the six paths in `kit-objects/index.json`.
- **Step.** A stall keeps its place in `shape-ids.json` and its `side` run; `addFull3d` lays its kit views over the turns
  as it does a building's (`bk-views kit <kit-dir> <variant-dir> <turned-dir> <out-dir>`, round trip with `--kit=`), and
  the mod takes that folder, so the projected turns reach the Game nowhere and the model is the picture at step 0 too.
  `kit-objects` depends on it; the loop after the regions lays the rocks alone.
- **Game.** At step 0 under a turned sun a prop showed its 2003 picture relit (the pack `1_l<l>` of its own folder); a
  prop that has `<folder>_r0_l<l>` (only a kit model has) now shows that (`CMOObject::ApplyCameraTurn`, `LitModelPath`),
  so a stall is one object at every step under every sun.
- **Seen** (installed Game, tutorial 5, scratch profile, a scratch mods root that is the installed one with the six
  stalls' packs laid by the built `bk-views kit`): the row of stalls at the four steps before and after,
  `zig-out/local-test/tents/before-after-sun0.png`; under a turned sun step 0 still showed the relit 2003 picture, which
  is what the Game change is for. **Not built, not run:** the `build.zig` change (`zig ast-check` only), the
  `MOObject.cpp` change, the round trips, every tier.
- **Not done.** The family's other twelve stalls (`a_counter_01/03`, `04`, `a_counter_02/01` to `05`, `a_counter_03/01`,
  `05`, `a_counter_04/01`, `05`, `a_counter_05/04`) keep their projected turns: none stands on tutorial 5.

## The heaps of sand are models (2026-12-04)

The maintainer on 2026-12-04, with a screenshot of `SimpleObjects/common/summer/debris/05` at a turned step: "This
model needs to improve." Its turns were the 2003 picture that `bk-views side` projects on a body of revolution: a
striped, partly checkered dome.

- **Models.** `debris/05` and the smaller `debris/06` are built by program outside the repo (`D:/bk-v2/heaps`,
  `README.md` there): sand poured along a line, every point of the line the top of a cone at the slope the 2003 outline
  gives (37.5 and 42.9 degrees), with a few seeded slumps, a wandering ridge and a ragged foot. The paint is mottle,
  grain, faint layers and a few pale runs in colours read off the picture as numbers; light and shade are the sun's. No
  pixel of the picture is laid on a model. Outline against the 2003 picture at step 0 (IoU): 0.905 and 0.86.
- **Views.** `tools/zig/fixtures/bk-views/kit-objects/SimpleObjects/common/summer/debris/05` and `06`, the same files
  as a stall's, and the two paths in `kit-objects/index.json`. `build.zig` needed no change: a heap is a prop of
  `shape-ids.json`, and `addFull3d` lays its kit views over its `side` turns as it does a stall's.
- **Seen** (installed Game after `zig build kit-objects`, tutorial 1, scratch profile): the heap beside the camp's
  fence at camera steps 0, 2 and 3, `zig-out/local-test/heaps/heap05-game-steps.png`. Step 1 and `debris/06` were not
  seen in the Game.
- **Not done.** The winter picture (`1w`) keeps its projected turns, as kit views hold no winter state. The model is
  the picture at step 0 too and is plainer than the 2003 painting. The family's other debris (01 rubble, 04 broken
  frames, 07 to 09 logs) and the haystack `rick` keep their projected turns.

## A bush casts its own shadow (2026-12-04)

The maintainer on 2026-12-04, tutorial 1, with a screenshot of a bush and a dark slab with straight sides running from
its foot: "This bush shadow does not seem to be right. It seems all bushes have this problem."

- **Cause.** A bush's 2003 shadow sprite is the sliver its picture leaves in sight beside it (`_Bush03`: 1,094 pixels
  shown, 2,069 hidden by the picture inside the hull of the shadow and the zero cross). Under a turned light the sprite
  is laid turned with the ground and the fill of round 4 closes the hull where the picture stood: for a tree that is
  the trunk's gap, for a bush it is most of the shadow, a convex slab. `_Bush01` and `_Bush04` have no five by five
  opaque texels in their shadow atlas, so they got no fill and showed the bare sliver turned.
- **Rule.** Counted on the 2003 pictures of all 65 flora objects with a shadow (a Python copy of the Game's rule, so a
  ratio next to 1 may fall the other way in the Game): the picture hides at least as much as
  the sprite shows for every bush (ratios 1.00 to 4.81), the firs whose boughs reach the ground (`_FurLittle` and the
  winter firs but `FurDouble`, 1.12 to 2.67), the stump and winter's `DryTree2`; for every other tree it hides less
  (0.95 for the winter birch, 0.93 for spring's fir, 0.78 and less for the rest, 0.18 for the lime).
- **Fix (`ISpriteVisObj::SetRoundCast`, `NShadowFill`'s `bCast`, `CSpriteVisObj::VisitRoundCast`).** `CMOObject` marks
  the shadow sprite of flora (`NCameraTurn::IsFlora`, the folder under `objects\flora\`) as a round object's. Where
  such a shadow is laid turned (light index other than 0) and its picture hides at least as much as it shows, the
  scene draws neither the sprite nor its fill but the object's 2003 picture (the shadow pack's name without its last
  `s`, its own squares and atlas) as the shadow it casts, as a fence segment's is (`SBasicSpriteInfo::bCast`). A bush
  has no ground line, so the cast has none (`vCastAlong` null): the draw visitor reads the picture on the upright
  plane through the zero cross that faces the camera (the ground direction the screen shows level) and lays it on the
  plane that faces the sun (square to the throw), length for length, height along the throw. That is right for a
  body round about its upright, whose outline the sun sees as the camera does. Nothing is saved: the mark is set
  with the screen turn on every `ApplyCameraTurn`.
- **Not changed:** light index 0 keeps the 2003 sliver beside the bush, which is right there. Trees whose picture
  hides less than their shadow shows keep the 2003 shadow turned and filled. Props, bridges and a building's fallback
  shadow are not marked round.
- **Tier.** `camera-turn-sun-game-reads-it` gains "a bush's shadow under a turned light is cast from its picture":
  road3d with `_Bush01` to `_Bush04` on the odd eighths of the ring of 480. At steps 1 to 3 each shadow must show 100
  pixels or more, at most 0.7 of them inside the hull of the step-0 shadow and the zero cross turned with the ground
  (the old shadow is that hull's inside), at most 8 pixels of lit ground on the ray from the zero cross before the
  shadow, and where it shows 500 pixels or more a darkness within 0.05 of step 0's. Measured on win-home (Windows x64,
  debug install), the same test run on a Game built with the mark off in brackets:

| bush | inside the turned hull, steps 1 to 3 | shadow pixels | lit ground on the ray |
|---|---|---|---|
| `_Bush01` | 0.33, 0.26, 0.22 (0.84, 1.00, 0.87) | 236, 278, 327 (92, 95, 89) | 7, 2, 6 (3, 3, 5) |
| `_Bush02` | 0.34, 0.65, 0.36 (0.77, 0.90, 0.88) | 340, 1087, 1604 (412, 991, 850) | 4, 0, 0 (0, 0, 0) |
| `_Bush03` | 0.28, 0.47, 0.53 (0.89, 0.94, 0.94) | 1085, 2199, 3149 (2025, 3384, 3076) | 4, 3, 2 (7, 7, 10) |
| `_Bush04` | 0.10, 0.49, 0.47 (0.91, 0.96, 0.99) | 849, 1243, 1269 (43, 177, 161) | 7, 7, 5 (27, 61, 51) |

  Darkness of the dense shadows 0.507 to 0.538 against 0.502 to 0.507 at step 0; `_Bush01`'s twigs 0.558 to 0.572 (most
  of their pixels are edges of the sheared picture), not held. The tier's other tests pass unchanged.
- **Seen** (installed Game, tutorial 1 at world 2673, 3643, sun turn 0, steps 2 and 3):
  `zig-out/local-test/t1-1204/bush-before-after.png`, the slab on the left, the bush's outline on the right.
- **Not looked at:** the firs and the stump this rule also reaches, in the Game; winter and spring maps; the Map Editor.

## The coast cliffs stand (2026-12-04)

The maintainer on 2026-12-04, tutorial 2, with three screenshots of river cliffs at turned camera steps: "The cliffs are
not correct."

- **Cause.** The cliffs are the terra objects `Objects/TerraObjects/Common/Summer/Coast/01` to `28`, 2003 pictures laid
  flat and turned with the ground: a cliff's painted face was smeared along the ground or lay on the land side.
- **Models.** As the rocks ("The rocks stand" above): TRELLIS.2 from each cliff's one 2003 picture on a ground disc, its
  own texture, by program, outside the repo. Two things a cliff needs that a rock does not: land raised behind the crest
  (the mean colour of the 2003 grass, as a number, thinning out at twice the cliff's height), and the cliff's reflection.
  The half-clear streaks under a 2003 picture are its reflection and are cut from the entry; where half or more of the
  2003 foot stands in water the views carry the model's own reflection, mirrored under the ground, on the water before
  the face only.
- **Views.** Kit objects under `tools/zig/fixtures/bk-views/kit-objects/TerraObjects/Common/Summer/Coast/`: 01, 02, 03,
  10, 11, 12, 27, 28 (sand cliffs), 14, 18, 19, 25 (grassy banks) and the low banks 05, 15, 16, 23, 24. No engine change:
  the Game stands them as it does the rocks (`CMOObject::bStands`), and `zig build kit-objects` packs and checks them.
- **Left flat, with the reason.** 04 and 06: TRELLIS.2 built no solid of them in two draws (1 to 3.5 units above the
  disc). 07: its model is a straight dark wall 30 units high whose face and reflection lay on the land side at tutorial
  2's places; seen in the Game and taken out again, the flat 2003 bank is the better picture there. 13: 108 units
  high, its land would cover what stands behind it. 08, 09, 17, 20, 21, 22, 26: not in tutorial 2, not drawn.
- **Seen** (installed Game, Windows x64, tutorial 2, sun turn 0, four camera steps): the bridge at camera 1550, 1960
  and the eastern bend at 4300, 3300 with the twelve; 900, 1440, 5050, 2500, 4650, 3450 and 4650, 1850 with the low
  banks. The maintainer on the twelve: "Looks good, so we only need to deal with the remaining eight."
- **Known weak points, not changed:** cliff 18 is near black at steps 2 and 3 (its texture was saved with TRELLIS.2's
  alpha, which the renderer multiplies into the colour; 28's cap and 11 carry the same to a lesser degree). The raised
  land is a smooth green lobe behind a crest and a dome from behind. 24's low end lies in pieces.
- **Not looked at:** the low banks at other sun turns; winter and spring maps; the Map Editor; macOS and Linux.

## The cliffs' land takes the terrain's grass (2026-12-05)

The maintainer on the seventeen standing cliffs: the grass on the raised land too smooth and one colour, not like the
grass patches of the terrain; the black too black; the cliffs could be lighter.

- **Grass.** The land raised behind a crest carries the Game's own Dark Grass tiles (the kind that lies around most
  cliffs of tutorial 2), laid from three sides so the slope does not draw them into streaks down the land, and scaled
  channel by channel until the tiles lit as level ground under the cliffs' light have the terrain grass's mean; dry
  grass is toned with them, the scale coming in over a tenth of (green - red) / (green + red), or grass and stone met
  in a seam (the cliffs' `cliff_drop.py`, outside the repo; `cap=own` and `grass=none` leave a texture as it is).
- **Light.** The cliffs take three times the sky light; on cliff 28 a shaded step's share of near-black pixels went
  from 11 % to under 1 %.
- **Grain.** The views render without the denoiser and with 64 samples: the denoiser smoothed the grass tiles on the
  land, as it had smeared the bunkers' grass in round 7.
- **Gone with the rebuilt views:** the texture's alpha fault (18 near black at steps 2 and 3, 28's cap and 11 to a
  lesser degree: the corrected texture is saved opaque) and the smooth green lobe of the land. Still weak: 24's low
  end lies in pieces; 05, 15, 23 as noted above.
- **Seen** (the port's Game, Windows x64, tutorial 2, sun turn 0, four camera steps, the eight places of 2026-12-04:
  1550, 1960 and 300, 1750 and 4300, 2300 and 4300, 3300 and 900, 1440 and 5050, 2500 and 4650, 3450 and 4650, 1850):
  where the 2026-12-04 views were near black the rebuilt ones show the lit face and the grass-grained land; the
  frames and the change pairs stand in `zig-out/local-test/t2-1205/`.
- **Not looked at:** winter and spring maps; the Map Editor; macOS and Linux.

## The cliffs' land is the ground the Game has drawn (2026-12-05)

The maintainer on the rebuilt cliffs in the Game, with screenshots of tutorial 2: "The shape is great, but the colour is
still different. Is it possible to just take the texture of the patches so we do not see a difference."; to a 2003
ravine, the terrain's grass running to the crest above a rock face: "The slope should be a little like this"; and to a
close-up: "the upper right corner is what we want" (the map's own lighter, grainy grass).

- **Cause.** The land raised behind a crest was part of the cliff's picture: rendered grass under the cliff's light, on
  a slope. The terrain's tiles differ from place to place and are blended into each other, so no rendered grass is the
  ground's at every place a cliff stands.
- **Fix.** The Game shows the land as the ground it has drawn at the land's own pixels, so the terrain runs on to the
  cliff's crest and the cliff is its rock alone.
  - *Twin.* A view of a standing cliff has a twin: `<state>_<turn>_t.png` beside the fixture's pictures, `t` in
    views.json (placed as the pictures), one for the four lights of a turn (which cover the same pixels since this
    change: the 272 pictures came out byte for byte as they were). Red in five bits: under 16 the cliff's own pixel,
    16 land, 24 land with the cliff's wall behind it. `bk-views kit` composes it into the pack `<state>t` (`1t_h.dds`
    and `1t.san` beside `1_h.dds`; no shadow pack, no `_c`/`_l`) and fails where the twin covers other pixels than the
    picture (`TwinCoversOtherPixels`) or the two packs lay their squares differently (`TwinLaidOutDifferently`);
    `bk-views-roundtrip --kit=` checks the decomposed twin against the fixture's.
  - *The ground kept.* `IGFX::CopyGround` (`gfxgpu_copy_ground`, `Renderer.copyGround`) keeps the frame as it stands
    after the terrain's tiles and roads and before its rivers. `CScene::Draw` asks for it only once a picture with a
    twin has been loaded (`g_bLandTwinSeen`): the 2003 data has none, and nothing is copied for it.
  - *Two passes* (`CScene::Draw`, `g_nLandPass`; `Sources/src/GFXGPU/shaders/land.hlsl`). The ground pass (effect 307,
    no depth), right after the visibility lists and before terra objects, marks and shadows: the land pixels alone, as
    the kept ground at the pixel's own place. It covers the river behind a cliff, and shadows, marks and units lie on
    the land as on ground. The objects' pass (effect 306, in the place of 3): the cliff's own pixels as effect 3 draws
    them, and the land with the wall behind it once more as the kept ground at the picture's depth, which hides what
    stands beyond the wall; the other land is left out and hides nothing.
  - *Depth.* A picture's depth card is its foot line. With the land in the picture the foot was the land's near rim
    seen from behind. `bk-sprite compose-pack --foot-picture` (`bk_views.landFoot`: the picture without the land that
    hides nothing) takes the foot from the wall.
  - With the terrain off (`BK_SCENE_DISABLE=terrain`, `MC_SHOW_TERRAIN`) no ground is kept and a cliff shows its whole
    picture, the rendered grass too.
- **Tried and dropped.** The ground straight below the land point, by the land's height on the screen (the twin held
  it in sixteenths of a pixel): a slope facing the camera drew the ground out by 1 + 1.73 tan of its angle into
  streaks, a shadow on the land was lost, and units did not stand on what was drawn.
- **Tier.** `zig build camera-turn-land-game-reads-it` (`tools/zig/camera_turn_full3d_game_reads_it.zig`): Coast 28
  alone on road3d, Remastered on, three shots a camera step (the scene; the objects off; the terrain off). At steps 0
  to 3 the picture with the terrain off is the fixture's at its zero cross (IoU 1.000, colour 0.00), and of 11196,
  7311, 16095 and 18715 land pixels every one is the ground's pixel to the bit, none the rendered grass; the cliff's
  own 6374, 14677, 1686 and 1186 pixels are the same with the terrain on and off. With a mod laid by a `bk-views`
  from before the twin the same test fails with none of the land pixels the ground's.
- **Seen and counted** (the port's Game, Windows x64, tutorial 2, sun turn 0, four camera steps, the eight places of
  2026-12-04): beside the morning's shots the dark lobes and domes are gone and the terrain's grass runs to each
  crest; from behind a bank reads as grass ending at a rock rim over the water. In shots without rivers, shadows and
  units (`BK_NO_RIVERS`, a harness seam of `CScene::Draw`: the ground alone is then the kept ground) the cliffs were
  found by their rock in 56 views, with 283991 land pixels: 228168 the ground's pixel exactly, 55823 other, of which
  382 within two steps of the rendered grass. The other pixels lie under what stands or lies on the land: trees and
  bushes (cliff 28 at 4300, 3300 and 4650, 3450: 0.375 of its land is the ground's, the rest under two trees; cliff 12
  at 4300, 2300, step 3: bushes), a fallen log and a flat 2003 bank piece at the bridge. That is seen in the marked
  shots, not separated by code. Shots, marks and the counting script: `zig-out/local-test/land-1205/`.
- **Tiers run** (Windows x64, debug): `camera-turn-land-game-reads-it` pass (117 s), `camera-turn-kit-game-reads-it` pass (468 s), `test-bk-views` and
  `bk-views-roundtrip` pass (505 s), `gfxgpu-shaders`, `test-gfxgpu-core`, `test-gfxgpu-shaders`, `gfxgpu-abi-test` and
  `test-bk-sprite` pass. `test-editor-bridge`, `test-map-editor-engine` and `map-editor-smoke` in one build of 6977 s
  (four agents loaded the machine beside it): 145 of 147 steps succeeded, the one failure the engine test, which
  exited 66 and whose output the build did not keep; run again alone with the leak report it passes (189 passed, 2
  skipped, 303 s). Not run here, left to the pull request's CI: `map-editor-auto`, the Resource Editor tiers,
  `map-editor-game-reads-it-m3`.
- **Not looked at:** a unit on the land and one beyond the wall, in a run; the Map Editor's view of a standing cliff
  (its tiers that open a map pass; none shows a cliff with a twin); the cost of the ground copy (one blit of the
  scene a frame once a twin is loaded); winter and spring maps; macOS and Linux, where the shader is first compiled
  by CI.

## A campaign started from the menu keeps the turned views (2026-12-05)

The maintainer on the first USSR mission, with screenshots: "Warehouses also do not stay at their place". The warehouse
(`WB_02`, the yard at AI 7065, 3651) stood half outside its fence at the turned steps, drawn with its unturned 2003
picture.

- **Cause.** The turned views are a mod (`-mod=remastered_views`). "New game", "Campaigns" under any mod commands
  `MISSION_COMMAND_SWITCH_MODE_TO` with an empty mod, the Game asks "Would you like to change current MOD?", and OK
  unloads the mod (`MAIN_COMMAND_CHANGE_MOD ""`, `ClearMOD`): every building and kit object is then its 2003 picture
  at every step. Started directly on the map with the mod, the same warehouse turns and stands inside its fence at
  all four steps (seen, `zig-out/local-test/intro-1205/warehouse-steps.png`).
- **Fix.** A mod whose mod.xml says `<Overlay>1</Overlay>` adds pictures and changes no rule, unit or map: it stays
  where the stock game is asked for. `CICChangeMOD` reads the field into the global var `MOD.Overlay` (`ClearMOD`
  removes it); `CUINewGameState` goes straight to the list of campaigns, and `CInterfaceSwitchModeTo` keeps the mod
  where the empty one is asked for. `build.zig` writes the field into the Remastered views' mod.xml
  (`camera-turn-mod`). A mod without the field is asked to go as in 2003.
- **Kept as it is.** Saves, replays and chapter files are still filed under the mod (`IUserProfile::GetMOD`): games
  saved with the views stay in the mod's own folder, apart from the stock game's. The other way, the views as a layer
  that is no mod at all, would hide the saves made under the mod so far; not done.
- **Tier.** `zig build camera-turn-newgame-game-reads-it` (`tools/zig/camera_turn_full3d_game_reads_it.zig`): the
  real Game at its main menu with a scratch mod, three OKs to "Campaigns", then the USSR campaign's message. The
  harness's new action `get=<name>` prints a global var. With `Overlay`: `MOD.Active=1`, the campaign
  `scenarios\campaigns\ussr\ussr` started, `MOD.Active=1`. Without: the question comes (no campaign), OK, and
  `MOD.Active` is empty. Pass, 112 s.
- **Not looked at:** the staged `remastered_views` mod through the menu by hand (its mod.xml is written by the same
  build step the tier's is modelled on); multiplayer with a mod of views; tutorials and custom missions from the
  menu; saves made under the mod before this change (they stay where they are).
- **Open, from the same screenshots.** A measure of block models against the turned pictures finds 143 of 194 summer
  and 76 of 94 winter buildings more than 4 pixels off at steps 1 to 3 (the measure's own zero: median 1.0, at most
  5.4 pixels). Not checked in the Game against a fence or a road, so no data was changed; the fix would be a `zero`
  per turn in `views.json`.

## The first mission's bridge (2026-12-05)

The maintainer on the same mission (`Data/Maps/USSR/Finland/intro_ussr.bzm`): "The bridge is not correct". The bridge
is the winter asphalt bridge along x (`W_AsphaltBridge_01`), a begin, a line and an end span. Four faults, all in
`CMOBridgeSpan` (`Sources/src/Common/MOBridge.cpp`), the first three changing S04's rules above.

- **Black shadows.** `ApplyCameraTurn` gave a shadow the opacity `0xff`; the world gives every shadow `0x80` when it
  joins the scene (`CWorldBase::AddToScene`). The girders' shadows lay on the river as black blots from the first
  turn on, and stayed so back at step 0. Now `0x80`.
- **A span lying across.** `TurnedSpan` took the span of the turned variant whose footprint covered the own one's
  best, over all its spans, with a floor of IoU 0.5; a begin span's turned picture is up to three tiles longer or
  shorter than its own, and 72 of the 648 shipped spans, damage states and steps found none (the bridge's begin span
  at step 3: 0.47) and kept their own pictures at the turned place, across the river. Now a line span is shown by a
  line span and a begin or an end span by a begin or an end span, the best-covering one, without a floor. Replayed
  over `Data/Bridges` (`zig-out/local-test/bridge-1205/rules.py`): no span is left without one, and no span that
  found one before finds another.
- **Seams in the deck.** The two variants' slabs end at different distances from the span's point (this kind: 16 AI
  units past it along x, 2 along y). The Map Editor lays a line span's edge on the begin span's point
  (`NMapGeometry::PlanBridge`), and there both variants fit, which is S04's placement. This map has its begin and end
  spans 15 and 16 units further out, where the slabs along x still meet: the slabs along y, drawn for them at steps 1
  and 3, left 13 to 16 units of river between them.
  - *Rule* (`JunctionShift`): a begin or an end span drawn turned is moved along the bridge by as much as its slab
    would stop short of the line span beside it, and not at all where it reaches it. A bridge of a begin and an end
    span at one point has no line span and stays as S04 and S08 left it; so does every span at step 0. The shadow's
    span is moved the same way.
  - *The line span beside it* is found among the live spans (an intrusive list in `MOBridge.cpp`, no allocation): of
    its kind, on its line, its near edge within a tile and a half of the own slab's. A line span laid in a turned
    view after its neighbours has them laid again.
  - *Replayed over the 61 bridges of the 57 shipped maps* (`rule_g.py`, by the slabs' footprints): 16 are moved, 10
    of them by at most 1.1 units; this bridge by 13.1 to 16.0; three wooden heavy bridges (Ardennes40, Ukraine44) by
    8.0 and Arnheim's two railway bridges by 4.0, at the half turn. Bridges with a seam wider than half a unit at a
    turned step: 10 before, 1 after (Kharkov43, 1.0 between two line spans, as 2003 draws it).
  - *Tried and dropped:* the drawn span's junction edge always on the own span's, turned (no neighbour needed). Right
    for this map, wrong for a bridge laid as the Map Editor lays it: its slabs along x overlap by 12 to 16 units at
    the point, and the slabs along y drawn for them would have been pushed as far over each other.
- **A loaded game.** A span's turn, span, placement and light are saved only while it is turned (S04). Read from a
  save made in the 2003 view it had neither its placement nor its span: at the first turn every span of every bridge
  was drawn as its kind's first span at the map's corner (found by the new tier). `Recall` takes the placement from
  the slab, which stands there, and the span from the one it was made as; damaged or destroyed, the span of its state
  and type whose slab its slab shows (a destroyed line span is one of up to four, drawn by `rand()` when it fell;
  their slabs' frames differ in all 16 such kinds, `zig-out/local-test/bridge-1205/variants.py`).
- **Tier.** `zig build camera-turn-bridge-deck-game-reads-it` (`tools/zig/camera_turn_bridge_game_reads_it.zig`, its
  second test): the real mission, Remastered on, steps 0 to 3 and step 0 again, each shot without units, then without
  shadows, then without the ground; the game saved, loaded in a second run and turned once.
  - No pixel of nine lines along the deck may be empty with the ground off (at most 4 as dark as the empty view: a
    bare tree's twig before the deck). Before: 1, 45, 1, 231, 1 (the seams at step 1, the begin span across at step 3;
    step 1's seams are thin because the pictures reach a little past their footprints); after: 1, 0, 1, 0, 1.
  - No shadow may leave less than 0.15 of the ground under it (a half-dark one leaves a half, two a quarter; at most
    30 pixels). Before: 0, 529, 729, 1566, and 298 back at step 0; after: 0, 0, 1, 3, 0 (a run before it 0, 2, 3, 0,
    1: the snow falls).
  - After the load and one turn: 1603 of 1805 line pixels empty before, 0 after.
- **Seen.** `zig-out/local-test/intro-1205/bridge-before-after.png`: the mission's bridge at the four steps with the
  Remastered views, before and after; the blots, the two seams and the span across are gone.
- **Tiers run** (Windows x64, debug, the tests' own programs on the final staged Game, one after the other):
  `camera-turn-bridge-deck-game-reads-it` pass, 84 s; `camera-turn-bridge-game-reads-it` (the repair truck on a
  damaged bridge at every step) pass, 166 s; `camera-turn-world-game-reads-it` pass, 254 s;
  `camera-turn-newgame-game-reads-it` pass, 112 s (before the bridge change, which does not touch it).
  `test-editor-bridge` and `test-map-editor-engine` were started after them and are reported in the pull request;
  the other Map Editor tiers and the Resource Editor's are left to its CI.
- **Not looked at:** damaged and destroyed bridges in a picture (the replay covers which span they are shown by, not
  how they look); a damaged or destroyed bridge loaded from a save of the 2003 view and turned (the tier loads a
  whole one); a unit on the deck at a turned step; the shadows' move under a turned sun (the tier runs the 2003
  sun, where the shadow's span is the own one); the Map Editor's view of a turned bridge; a save made by a Game from
  before this change at a turned step (its fields are read as before); the bridges of the random missions' patches;
  macOS and Linux, by CI.

## A fence built in a turned view casts its shadow where it stands (2026-12-06)

The automated review (Codex) of pull requests 11 and 12, on `CMOObject::ApplyCameraTurn`: a fence segment made during
play while the view is turned gets the base of its cast shadow before it is placed.

- **Cause.** Under a light index other than 0 a fence segment's shadow is the shadow its picture casts
  (`ISpriteVisObj::SetGroundCast`, "Tutorial 5 by hand" above), thrown from a base line of the world: the middle line
  of the segment's footprint. `CMOObject::Create` turns the segment (`ApplyCameraTurn`) and the world places it only
  then (`SetPlacement`), and `CWorldClient::Update` turns the objects again only when the view changes. The base of a
  segment made at a turned step was therefore taken from the map's origin: the shadow of a wire fence that engineers
  build lay some 300 pixels from the fence until the next turn of the camera or the sun. A map's own fences are
  turned once more after they are placed (the first `Update` of a mission whose view is not the 2003 one, and the
  first after a load: `nCameraTurn` starts at 0 and is -1 after a load), so they did not show it; that is from the
  code and from the sun tier's fence, not from a run of a mission started under a turned sun.
- **Fix** (`CMOObject::PlaceFenceCast`, `Sources/src/Common/MOObject.cpp`). The base is set by a function of its own,
  called at the turn as before and again whenever the segment is placed (`SetPlacement`, `AIUpdatePlacement`).
- **Tier.** `zig build camera-turn-fence-cast-game-reads-it` (`tools/zig/camera_turn_sun_game_reads_it.zig`): on
  road3d with Remastered on at camera step 1 an engineering truck is selected and ordered to build five tiles of wire
  fence (the order and two clicks of the right button, as a player gives them); after 60 s of game time the truck is
  sent off and let go, and the scene is shot without units, without shadows too and without the ground too; then the
  camera is turned four times, which lays every shadow anew, and the three shots are taken again. In a box of 60
  pixels about the fence's line: 449 fence pixels in both; shadow pixels (darker than four fifths of the shot without
  shadows) right after the build 156, after the circle 156, 156 of them the same (IoU 1.000). Without the fix: 0 right
  after the build, 156 after the circle (IoU 0.000), and the frame shows the shadow of the five segments in the grass
  far below the fence.
- **Tiers run** (Windows x64, debug, the tests' own programs on the staged Game): the new tier pass, 103 s;
  `camera-turn-sun-game-reads-it` (a map's VillageFence under the turned light among it) pass, 406 s;
  `camera-turn-world-game-reads-it` (fences at every step) pass, 234 s.
- **Not looked at:** a fence built under a turned sun at camera step 0 (the same light index rule; the tier runs the
  2003 sun); a segment whose picture changes as it is damaged; a save made right after the build, loaded (a load turns every object anew, by the code); other
  fences than the wire fence built in play (none is); macOS and Linux, by CI.

## Shadows lie on the land before a cliff's wall (2026-12-06)

The automated review (Codex) of pull request 20, on the objects' pass of `CScene::Draw`: the land with the cliff's wall
behind it is painted a second time from the ground as it was kept before the shadows, so whatever was laid on the
ground since is gone from that land.

- **Measured before the fix.** Coast 28 on road3d as the land tier stands it, nine T-34 about it (hidden for the
  shots; a hidden unit's shadow stays), the 2003 sun, against the same tanks on the same map without the cliff. A
  pixel is in shadow where the shot with shadows is darker than four fifths of the shot without. At camera steps 0 to
  3 the land that hides nothing (9757, 6881, 11564, 10899 pixels) carried all of the tanks' shadow that falls there
  (3456, 891, 7653, 5886 pixels); the land with the wall behind it (1439, 430, 4531, 7816 pixels) carried none of the
  748, 147, 3410 and 2473 pixels that fall there. A shadow broke off at the line between the two kinds of land.
- **Fix** (`CScene::Draw`, `Sources/src/Scene/SceneDraw.cpp`). The ground is kept a second time (`IGFX::CopyGround`)
  when the terra objects, marks, tracks and shadows lie on it and before the units are drawn, and the objects' pass
  paints the land before the wall from that copy. Only in a frame whose ground pass has drawn a land
  (`CScene::DrawLands` says whether it did): a frame without a standing cliff in view copies nothing more than before.
  The section above ("The ground kept", "Two passes") holds otherwise.
- **Not taken.** Leaving that land to the ground pass alone and writing only its depth before the units: a depth-only
  effect of the land shader in each backend's pipelines, for the same picture. Not tried.
- **Tier.** `zig build camera-turn-land-shadow-game-reads-it` (`tools/zig/camera_turn_full3d_game_reads_it.zig`): the
  two maps above in the real Game with Remastered on, at each camera step the scene without units, the same without
  shadows, the objects alone, and the scene with the units (kept for the eye). On both kinds of land at every step:
  none of the tanks' shadow lost, no shadow that is not theirs, and every land pixel is the open map's pixel to the
  bit; at least 100 pixels of shadow on each kind (the least: 147). The numbers before the fix are a run of the same
  measurement with the second copy behind a switch, which is gone; the tier's check fails on them.
- **With the units shown** (the experiment's frames, before against after): 589, 149, 3315 and 1027 pixels differ at
  steps 0 to 3, each of them one of the 757, 149, 3432 and 2507 that differ with the units hidden, and each of those
  is the open map's ground to the bit after the fix. In the frames a tank beyond the wall is hidden by the land
  before the wall as it was; that is seen, not measured.
- **Tiers run** (Windows x64, debug, the tests' own programs on the staged Game): the new tier pass (121 s),
  `camera-turn-land-game-reads-it` pass (75 s, its numbers as above), `camera-turn-kit-game-reads-it` pass (421 s),
  `camera-turn-full3d-shadow-game-reads-it` pass (409 s); `gfxgpu-shaders`, `test-gfxgpu-core`, `test-gfxgpu-shaders`
  and `gfxgpu-abi-test` pass (27 s).
- **Not looked at:** another cliff than Coast 28; a turned sun; tracks, craters and marks on that land in a run (the
  code draws them before the second copy, as the shadows); whether the Game lays anything on the ground after the
  units; the cost of the second copy (one more blit of the scene in a frame that shows a cliff's land); tutorial 2
  by eye; macOS and Linux, by CI (the camera-turn tiers run here alone).

## Twelve ravines stand (2026-12-06)

The maintainer on the first USSR mission (`Data/Maps/USSR/Finland/intro_ussr.bzm`) with Remastered on, 2026-12-05:
"coasts are also lying on their side". The banks at its frozen river are winter ravines (`W_RavineBig02` twice,
`W_RavineBig06` once among twelve laid there): flat 2003 pictures that turn with the ground, as the river cliffs did
before "The coast cliffs stand" above. The ravines with a face were modelled as the cliffs were (outside the repo:
`D:/bk-v2/ravines` and `D:/bk-v2/wravines`, each with a README; review sheets `D:/bk-v2/reviews/ravines_2026-12-05.pdf`
and `wravines_2026-12-05.pdf`).

- **Which stand.** Summer `Ravine` 01, 12, 13, 27, 28, 34, 35, 42 (457 of the 3448 summer ravines laid on the shipped
  maps) and winter `Ravine/Big` 01, 02, 04, 06 (77 of the 253 winter ones). Counted by `ravine_places.py`
  (`zig-out/local-test/ravines-1206/`): each object's name in a map's bytes is followed by its AI point.
- **Which stay flat, and still lie on their side in a turned view.** Summer 02, 06, 14, 16, 19, 29, 30, 32, 33 have a
  face and were drawn, but the draws were no banks (a ring, a tray, plates, a string of grains; 507 laid); winter
  Big 03 the same (two of them in the first USSR mission), and the low winter ledges Big 05, 07, 08, 09 and the
  Little kinds. The other 22 summer kinds have no face and were not drawn. Three of the first mission's twelve banks
  stand.
- **Fixtures.** `tools/zig/fixtures/bk-views/kit-objects/TerraObjects/Common/Summer/Ravine/<NN>` and
  `.../Winter/Ravine/Big/<NN>`, 36 pictures and a views.json each, and their lines in index.json, written by
  `D:/bk-v2/cliffs/cliff_fixtures.py` (`BK_FAMILY`) from the two export folders. The twin (the land that shows the
  Game's ground): for summer 01, 12 and 13 the land behind the crest; for 27, 28, 34, 35, 42 and the four winter
  kinds the model's level top too, so a winter bank's top is the map's own snow. The winter kinds lie a folder deeper
  than the others; `build.zig`'s loop takes a path of any depth.
- **The Game reads them.** `zig build kit-objects` (193 s): `bk-views kit --own-turns` lays each of the twelve and
  `bk-views-roundtrip --kit=` checks every pack against its kit view through the engine's reader.
- **Each alone in the Game.** The land tier's test takes another kind than Coast 28 by `BK_LAND_OBJECT=<objects.xml
  name>;<path under Data/Objects>` (`landObject`, `tools/zig/camera_turn_full3d_game_reads_it.zig`); its floors stay
  Coast 28's. Each of the twelve on road3d, Remastered on, at camera steps 0 to 3: the picture with the terrain off is
  the fixture's at its zero cross (IoU 1.000, colour 0.00; Big 01 at step 2 0.06), every land pixel is the ground's
  pixel to the bit, the kind's own pixels are the same with the terrain on and off, none off the screen, and of the
  land one pixel in all shows as with the terrain off (Ravine 27, step 2). Six kinds end with exit 1 by the floor of
  5000 land pixels alone (01, 13, 27, 28, Big 04, Big 06: they are smaller than Coast 28). Land pixels at steps 0 to
  3: 01 613, 1098, 1602, 1173; 12 8232, 9741, 19023, 17149; 13 6217, 12923, 10306, 3399; 27 3610, 2503, 5017, 6368;
  28 3876, 7050, 8933, 5755; 34 12325, 14328, 22522, 21526; 35 11584, 19617, 17516, 9451; 42 34873, 39428, 48995,
  44779; Big 01 14867, 18672, 30262, 27495; Big 02 13016, 20103, 17014, 10505; Big 04 1697, 3286, 2767, 1345;
  Big 06 7639, 10263, 6950, 4554. Scores and frames: `zig-out/local-test/ravines-1206/alone/`.
- **On the maps** (the port's Game, Windows x64, the staged views mod, the 2003 sun; `run-tours.ps1`, `measure.py`
  as the cliffs' of 2026-12-05): the first USSR mission at its three standing banks, tutorial 3 at three places and
  the Kursk map (`Data/Maps/kursk.bzm`) at six, four camera steps each. A ravine is found by its own pixels in the
  shot without shadows, units and rivers. First mission: Big 02 at steps 0 to 3 (its pixels as the picture 0.914 to
  1.000), Big 06 at step 0. Tutorial 3: Big 01 at steps 0 to 3, Big 04 at 0, 2, 3. Kursk: 12 at steps 0 to 3, 01 at
  0, 1, 3, 28 at 1 and 3, 34 at 0 and 1, 27 at 0; 13, 35 and 42 are not found there by this measure (why was not
  looked into; the place's shots show faces among trees). Of the
  found ravines' land, 195082 of 294228 pixels on the winter maps and 93368 of 114425 on Kursk are the pixel of the
  ground alone, 209 and 51 the picture's painted land. In the one marked shot looked at (the first mission's bridge,
  step 0) the rest lies under the trees and shrubs on the bank; it is not separated by code.
- **Seen in the frames** (not measured): on the first mission the banks at the bridge stand as earth faces with the
  snow running to their crest at all four steps, and from behind a bank is the snow ending at a rim. Alone on grass,
  12 and 34 are rock faces, 13 and 35 dark earth walls, 27 a small bank, 42 a long face along a plateau; 28 carries
  dark specks on its top; 01 is a patch of yellow and black grains and Big 04 a thin white outline with a strip of
  sand, the two weakest. Big 01 and Big 06 have stray flecks beside the face.
- **Judged.** The maintainer on 2026-12-06, with both rounds merged and the sheets with them: "Ravines are good,
  approved." The twelve are approved looks and are kept as they are.
- **Not looked at:** the winter top as the model's own snow (`D:/bk-v2/wravines/export_twin`) in the Game; damaged or burning ground on
  a bank; the Map Editor's view of a standing ravine; every other map than the three toured; a turned sun; macOS and
  Linux (the workflow does not lay the views mod, so CI shows nothing of this).

## Eight more ravines stand (2026-12-06)

"Twelve ravines stand" above left ten kinds with a face flat, because their draws were no banks. The maintainer on
2026-12-06: "new models". All ten were drawn again by a written seed rule (outside the repo: `D:/bk-v2/ravines` and
`D:/bk-v2/wravines`, README part "The round of 2026-12-06"; sheets from mocks
`D:/bk-v2/reviews/ravines_new_2026-12-06.pdf`), and each was laid into the Game before any went into the fixtures.
Review sheets from the Game: `D:/bk-v2/reviews/ravines_new_game_2026-12-06.pdf`.

- **Which stand now.** Summer `Ravine` 06, 14, 16, 19, 29, 30, 33 (406 laid on the shipped maps) and winter
  `Ravine/Big` 03 (26 laid, two of them in the first USSR mission). With the twelve, standing kinds cover 863 of the
  3448 summer ravines and 103 of the 253 winter ones (`ravine_places.py`, `zig-out/local-test/ravines-1206b/`).
- **Which of the ten stay flat, and why.** Summer 02 (22 laid): in the Game its model is a V of grains in one even
  yellow at every step; the picture's pale and dark arm, which make it a bank, are not in it. Summer 32 (79 laid): its
  model is a low mound, and with the rule's twin a thin dark edge is left of it in the Game (291, 697, 176, 172
  pixels of its own at the four steps); with the other twin (the model's own top kept: 816, 1198, 744, 745) it is a
  small olive patch. The picture's face under a grass top is in neither. Both were looked at alone in the Game and on
  Kursk and then taken out again; the models stay in `D:/bk-v2/ravines/export_new` and `export_new_twin`. The low
  winter ledges, the Little kinds and the 22 summer kinds without a face are as before.
- **Fixtures.** As the twelve: `.../Summer/Ravine/<NN>` and `.../Winter/Ravine/Big/03`, 36 pictures and a views.json
  each and their lines in index.json (53 lines now), by `cliff_fixtures.py` from the two `export_new` folders. The
  twin by the round's rule (`bare`, the share of the picture's body that is not grass, under 0.9): the land behind
  the crest for 06, 14, 16, 19; the model's level top too for 29, 30, 33 and Big 03.
- **The Game reads them.** `zig build kit-objects` (225 s, 53 kit objects): every pack is laid and checked against
  its kit view through the engine's reader.
- **Each alone in the Game** (`BK_LAND_OBJECT`, as the twelve; `each.sh`): on road3d at camera steps 0 to 3 the
  picture with the terrain off is the fixture's at its zero cross (IoU 1.000, colour 0.00; at step 3 one pixel
  down), every land pixel is the ground's pixel to the bit, none shows as with the terrain off, the kind's own pixels
  are the same with the terrain on and off, none is off the screen. All eight end with exit 1 by the floor of 5000
  land pixels alone, which is Coast 28's: none of them reaches it at all four steps. Land pixels at steps 0 to 3, the
  kind's own in brackets: 06 477, 400, 545, 617 (1077, 1239, 988, 956); 14 1514, 3627, 6752, 4342 (5577, 3261, 315,
  2266); 16 513, 759, 577, 343 (976, 682, 827, 1159); 19 1934, 2783, 2404, 1107 (769, 387, 181, 781); 29 2696, 3667,
  6230, 4916 (3434, 2611, 597, 1843); 30 4369, 7753, 12787, 9887 (6761, 4443, 565, 1346); 33 2166, 3669, 4252, 2115
  (830, 25, 94, 867); Big 03 3635, 5770, 7927, 7218 (7180, 4888, 1434, 3109). Scores and frames:
  `zig-out/local-test/ravines-1206b/alone/`.
- **On the maps** (the port's Game, Windows x64 debug, the staged views mod, the 2003 sun; `run-tours.ps1`,
  `measure.py`): Kursk at nine places, one a kind of the ten (02 and 32 flat there), the first USSR mission and
  tutorial 3 at two places of Big 03 each, four camera steps a place. A ravine is found by its own pixels in the shot
  without shadows, units and rivers; a view with fewer than 400 pixels of its own is not looked for (14 at step 2, 19
  at steps 1 and 2, 33 at steps 1 and 2). Kursk: 06 and 16 at steps 0, 1, 2; 14 at 0 and 1; 19 at 0 and 3; 29 at 3;
  30 at 2 (their pixels as the picture 0.907 to 1.000); 33 is not found, nor 29 and 30 at the steps that show their
  faces: bushes and trees stand before them at their places (seen in the shots, not separated by code). First USSR
  mission: Big 03 at steps 0, 1, 3 (0.967 to 0.996). Tutorial 3: Big 03 at steps 0 to 3 (0.922 to 1.000). Of the
  found ravines' land, the first round's kinds among them, 119732 of 146756 pixels on Kursk and 119060 of 160027 on
  the two winter maps are the pixel of the ground alone, 109 and 99 the picture's painted land; the rest lies under
  what stands on or before a bank (a bridge, trees), as in the first round, and is not separated by code.
- **The tour jumps before it turns.** A turn switches the objects about the screen at once and the others a few
  milliseconds a frame from a queue (`CWorldClient::TurnObjects`, `Update`), with no preference for what comes onto
  the screen. On Kursk a turn queues 3094 to 3862 objects, and with `BK_TURN_TRACE=1` the queue was empty once in six
  turns within the tour's 1500 ticks. A tour that turned and then jumped showed a ravine of the new place from the old
  side (Ravine12 at camera 1288x6989, step 0, with its step 3 view; `stale/`). The tour's steps are `camera=` first,
  then the turn. The Game itself still does this when a player turns and then scrolls far at once: seen, not changed
  here.
- **Seen in the frames** (not measured): 30 and 14 are faces close to their pictures, 14 paler and more even than the
  2003 face; 29 a lower, darker bank than its picture; 33 a small face of pale pillars, next to nothing from the side
  and from behind; Big 03 a sandy rock with snow at step 0 and jagged plates when turned; 06 a string of grains as
  its picture is; 16 a low heap in the picture's tone and 19 a dark stub of rock, the two weakest of the eight. On
  Kursk at the place of 30, step 2, the bank seen from behind hides the lower crown of a tree at its foot along a
  straight edge: the raised ground ends there.
- **A trap found on the way.** One Kursk tour ended after 499 s with "load of value 48, which is not valid for type
  'bool'" in `CStandartSmoothMechPath::IsFinished` (the debug Game; the log is `crash-kursk-nr-pathunit.log`). The
  constructor leaves the field unset; its own fix is pull request 25, not part of this change.
- **Judged.** The maintainer on 2026-12-06: "Ravines are good, approved." No kind was named and nothing was asked
  to change: the eight are approved looks, the weak ones among them, and are kept as they are. That 02 and 32 stay
  flat was on the sheets with its reason and drew no objection.
- **Not looked at:** further draws for 02 and 32; the eight on other maps
  than the three toured; winter Big 03 with its own snow top (`D:/bk-v2/wravines/export_new_twin`) in the Game;
  damaged or burning ground on a bank; the Map Editor's view; a turned sun; macOS and Linux (the workflow does not
  lay the views mod, so CI shows nothing of this).

## Firs stand on their ground point (2026-12-07)

The maintainer's reports from the first USSR mission (`Data/Maps/USSR/Finland/intro_ussr.bzm`, winter, Remastered on,
the camera turned): "We are continue to make progress, but the shadows and tree positions are still not fine" (winter
firs with their shadows loose below them), and "Tents are missing behind the tree" (a fir and a bare tree before a
fence corner, a green object cut at a straight line).

- **Where a flora kind's body stands against its zero cross.** All 65 flora kinds with a shadow were taken apart
  (`bk-views decompose`) and read three ways: the centroid of the AI tiles the kind locks (`1.xml`, passability and
  origin); the base through which the picture's cast fits the 2003 shadow sprite best with the 2003 artists' light
  held (fitted over all kinds: 87.5 degrees from world x, 0.40 pixels a unit of height; the Game's own sun is
  another, 0.71 in summer and 0.47 in winter along the screen's rows); and the same fit with the light free. In
  pixels up the 2003 screen (negative: behind the cross):

  | kind | locked tiles | 2003 shadow, light held (range within 2 % of the best) | light free |
  | --- | --- | --- | --- |
  | Winter FurVeryBig | -12.6 (6 tiles) | -18 (-22 to -16) | -24 |
  | Winter FurMedium | -8.9 (3) | -12 (-18 to -8) | -16 |
  | Winter FurMiddle | -3.1 (1) | -10 (-12 to -6) | -12 |
  | Winter FurLittle | -6.6 (1) | -8 (-10 to -6) | 0 |
  | Winter FurBig | -3.3 (3) | -6 (-8 to -6) | -4 |
  | Summer _FurLittle | -21.4 (3) | -22 (-24 to -22) | -24 |

  The trees on a bare trunk scatter about zero by as much as the method is worth: locked tiles -0.3 to -7.1 (one
  tile, 32 AI units, 11 pixels of depth), the shadow fit +8 to -10 for the birches, poplars, limes and palms (the fit
  runs into its window's end at +8 for ten of them; intersection over union 0.3 to 0.65). So a reading is good
  to about 8 pixels, and the six firs above are the kinds that are clearly off: their boughs reach the ground, the
  zero cross is the boughs' front edge. The bushes read -7 to -15 by tiles and +8 to -40 by the shadow (intersection
  over union 0.05 to 0.3): no consistent reading, so they are left as approved on 2026-12-04.
- **Reading B holds: the body moved over the ground.** A picture drawn at its zero cross at every step turns about
  the cross. With the body b pixels behind the cross at step 0, its ground point shows at (-2b, 0), (0, b) and (2b, 0)
  from the cross at steps 1 to 3, while the picture's body stays at (0, -b): the body is off its ground point by
  (2b, -b), (0, -2b) and (-2b, -b), 36 pixels at step 2 for the largest fir. Measured in the Game before the change
  (road3d, four winter firs on a ring, the picture's foot against the cross's ground point): the same offset at all
  four steps, to a pixel.
- **The loose shadow.** Under a turned light a fir's shadow is cast from its picture (`VisitRoundCast`,
  2026-12-04: the picture hides more of its 2003 shadow than it leaves in sight). The cast read the picture on the
  upright plane through the zero cross. With the light towards the camera (light index 3) the shadow then begins
  where the picture ends, at the boughs' front edge, and lies below the fir as an upside-down fir with lit ground
  between. Measured: over the columns where the shadow shows under the picture, the lit pixels between the two, mean
  20.2, 23.1, 17.3 and 14.0 for FurVeryBig, FurMedium, FurMiddle and FurLittle at step 3.
- **The change.** `NCameraTurn::FloraBodyBehind` (Main/CameraTurn.h) holds the six kinds' distance in world units
  (two a pixel): 36, 24, 20, 16, 12 and 44, the shadow reading with the light held, which lies between the other
  two for four of the six. `CMOObject::ApplyCameraTurn` moves the picture and the shadow of such a kind by
  `NCameraTurn::BodyShift`, what keeps the body on its step-0 ground point (nothing at step 0); the cast's plane
  stands at the body (`SBasicSpriteInfo::fCastBehind`, the fixed point of the draw visitor's map moved up the screen
  from the base). The shift is a camera turn's own state, saved with the object's other turn shifts and laid anew at
  every turn; nothing of it reaches the AI, a command or the network stream. Kinds not in the table are untouched.
- **Measured after** (`zig build camera-turn-sun-game-reads-it`, "a fir stands on its ground point"): the foot is
  within 1 pixel of where the body's ground point turns to at every step, for all four firs (moved by up to 38
  pixels); the lit ground under the fir at step 3 is 5.3, 10.9, 2.7 and 4.6 pixels in the mean (a side bough's
  column has its shadow far below it whatever the base); step 0 is pixel for pixel the frame of before (0 pixels
  differ in the view's rows, with shadows and without). At step 1 the shadow falls away from the camera and now lies
  behind the fir for the most part (39 to 239 pixels in sight, 226 to 882 before): seen, held at steps 2 and 3 only.
- **The second report: the containers behind the fir.** The place is the fence corner at world 4491, 2409 (camera
  `4450x2400`, step 1): W_FurMedium, W_DoubleTree and W_BigBirch stand before Container07, Container09 and
  Container19. The Game picks both containers at their places (`pick=`), so they are in the scene with their step 1
  views; neither shadows off nor the cursor's place changes the picture. Laid where the camera puts them, 2386 of
  Container07's 2486 solid pixels are under solid pixels of the fir and the trees (alpha 200 or more): it stands
  straight behind the fir at that step and is hidden as it should be. Of Container09's 2311, 900 are under solid
  pixels and 846 more under faint ones (alpha 1 to 199), and those were gone too: the Game showed the 565 that no
  tree pixel covers, a pale wedge ending at straight lines.
- **The cause** is the draw order. The objects' pictures are blended and write depth wherever a pixel passes the
  alpha test (1/255), and they are drawn picture by picture (`CSpritesSortFunctional`: priority, texture, depth). A
  winter tree has faint pixels all through its crown (W_DoubleTree: 4756 pixels of alpha 1 to 63 against 5697 of 192
  and more), so a container behind it that is drawn after it loses every pixel under them. In a turned view (a
  camera step or a sun turn other than 0) the objects' list is now drawn far to near
  (`CSpritesFarFirstFunctional`), so the tree is blended over the container. The 2003 view keeps the 2003 order:
  step 0 under the 2003 sun stays pixel for pixel. The same fault is there at step 0 with any tree whose picture
  happens to be drawn before an object behind it; whether the 2003 view should be drawn far to near as well is the
  maintainer's to decide.
- **Measured** ("a container behind a winter tree keeps its pixels under the tree's faint ones", road3d, objects
  only on black, each container with a tree before it at step 0 and another at step 2): in the 2003 order the
  container whose picture is drawn after the trees' shows the backdrop under them, Container07 at 510 and 566 of
  its 2179 pixels behind W_DoubleTree and W_BigBirch in one run of the Game, Container09 at 591 and 663 of its 2515
  in another (the order is the pictures' addresses); far to near at step 2 it is 39 and 7 for Container07, 43 and 6
  for Container09, the trees' own darkest twigs. The test holds step 2 to a twentieth and reports step 0.
- **Tiers run** (Windows x64 debug, each alone on the installed Game): `camera-turn-sun-game-reads-it` 7 of 7 with
  the two new tests; before the change "a fir stands on its ground point" failed with the numbers above.
  `camera-turn-game-reads-it` 3 of 3, `camera-turn-village-game-reads-it` 4 of 4,
  `camera-turn-state-game-reads-it` 2 of 2; `test-map-editor-engine` and `map-editor-smoke` exit 0. The other
  camera turn tiers and the other editors' tiers are left to CI.
- **On the map** (`intro_ussr`, the maintainer's places 3985x4976, 282x2544, 1762x4796, 4995x2581 and the fence
  corner 4450x2400, steps 0 to 3, sun turns 0 and 2, before and after): the sheets are
  `zig-out/local-test/winter-1207/sheet-<place>.png`, the review PDF `D:/bk-v2/reviews/trees_turned_2026-12-07.pdf`.
  At the fence corner, step 1, the fir stands 24 pixels further left, Container07 shows beside it and Container09
  through the double tree's twigs. Snow falls in these shots, so step 0 differs there by a few hundred to 1600
  scattered pixels a shot between two runs; the pixel for pixel reading is road3d's.
- **Not looked at:** the other kinds whose reading is off zero but whose shadow is the 2003 sprite, not a cast
  (Saxaul -14, summer DryTree3 -24, _Pine and PineBig -12, the cypresses -8, winter Birch -12 by the shadow fit):
  their bodies turn about the cross as the firs' did, by less, and are unchanged; FurDouble (reads 0); the firs'
  pick area and their see-through rule at the moved place beyond what the scene does for any shifted picture; the
  draw cost of far to near (one draw a picture instead of one a kind; not timed); buildings and fences, which are
  drawn in their own list before the objects and keep their order; the Map Editor's view; macOS and Linux beyond
  CI.

## A snowed fir, a bridge without its bank, two scarecrows (2026-12-07)

The maintainer's second round on the first USSR mission (`Data/Maps/USSR/Finland/intro_ussr.bzm`, winter, Remastered
on, the camera turned): "This tree is too green for winter. We need more snow.", "the strange patch next to the house
shouldn't be there" and "the crowscare should be more recognizable".

- **The fir** is the winter kind `Objects/Flora/USSR/Winter/FurLittle` (not a summer fir on a winter map), and it is
  green in the 2003 Game too: 0.303 of its 3047 pixels are snow (pale, nearly without colour), against 0.637, 0.747,
  0.672 and 0.689 for FurMiddle, FurBig, FurMedium and FurVeryBig. It stands 339 times on the six shipped winter maps
  (Summa 110, tutorial3 77, Tula 76, mozhaysk 51, intro_ussr 17, LostVictory 8) and 320 times in 173 random-map
  patches. No other winter tree kind is snowless.
- **Its Remastered picture** is made by program outside the repo (`snow_fir.py`, the maintainer's folder
  `winter_20261207b`): snow is laid where the picture is lit from above (a pixel lighter than the boughs about it, open
  to the sky in the rows above it, on the lit side), in lumps, up to nine tenths of the neighbours' mean share; each new
  snow pixel takes a tone of the neighbours' snow by rank, the best lit place the lightest. 1068 pixels change, the
  share is 0.653, no alpha changes. The result is the pack's atlas,
  `tools/zig/fixtures/bk-views/repaint/Objects/Flora/USSR/Winter/FurLittle/1.png`.
- **The Game** shows a flora kind's `<folder>_rm` where the mod holds one and the Remastered option is on
  (`NCameraTurn::RemasteredPath`, `CMOObject::ApplyCameraTurn`), at every step and under every light (`1_l<k>`, relit as
  every flora picture is). With the option off, in multiplayer and in a replay recorded without it, the 2003 fir stays.
  The picture has the 2003 canvas and outline, so the zero cross, the 2003 shadow, the round cast and
  `FloraBodyBehind`'s shift are untouched.
- **The patch** stands beside the railway hut (`RailroadLittleHouse`, camera `1739x2171`; the brief's guess RusHouse12
  was another house), which stands at the end of the road bridge `W_AsphaltBridge_01`. A begin or end slab's picture
  holds, besides the deck and the pier, the bank of the river it was painted for. At an odd step the span is drawn by
  the other variant's pictures (`TurnedSpan`), and that variant's bank, painted for a river that runs the other way,
  lies on the land: yellow rock on the snow at the hut's foot. It showed with the hut's new winter kit view as it did
  with the projected one. Without the mod's turned folders of the ravine Big 02 it showed too (the first guess).
- **Slabs without their bank.** `bank.py` (same folder) reads a slab: the deck's near edge is a line of slope 1/2,
  found per column; the pier is the line slab's own, laid where it fits best along the bridge; what else hangs below
  the edge, in one piece, is the bank. It is cut only where that reading is sure (the edge within 2 pixels of the line
  slab's, 0.4 of the pier found again, the piece 0.08 of the slab): the slab whose bank lies in front of the pier
  (variant 01 the end slab, 02 the begin slab), intact and damaged, of AsphaltBridge, AsphaltBridge_special,
  W_AsphaltBridge and W_AsphaltBridge_special (2583 to 3614 pixels a slab), and of WoodenLittle and W_WoodenLittle intact
  (400 to 443): 20 packs in 12 folders, as masks `<pack>_cut.png` under `tools/zig/fixtures/bk-views/repaint/Bridges`.
  At camera steps 1 to 3 a span's part is taken from `<variant>_bare` where the mod holds the pack
  (`NCameraTurn::BareSpanPath`, `DrawSegment`); step 0 and every pack without a mask show the 2003 picture.
- **`bk-views repaint <variant-dir> <pictures-dir> <out-dir>`** (`tools/zig/bk_views_repaint.zig`) lays both kinds of
  picture over a 2003 pack. The `.san` is copied, so the sprites' squares and the zero cross are the 2003 ones. Of the
  three atlases only the pixels the picture changes are written: in `_h` the colour (repaint) or the alpha (cut), in
  `_l` the same at five bits a channel with its own alpha bit, in `_c` the colour half of each touched DXT5 block
  (repaint; three pairs of ends tried, then least squares) or its alpha half (cut; where the block holds a clear level
  only the cut pixels' indices change). A repainted picture whose outline differs from the 2003 atlas is refused.
  `zig build repainted-packs` lays every folder of `repaint/index.json` and installs it into the mod under its suffix
  (`_rm`, `_bare`); it is part of `full3d-mod`, `camera-turn-mod` and `install-all`.
- **The scarecrows** are `Objects/SimpleObjects/ussr/Summer/RusSyn` (blue coat, straw hat; 64 on 15 maps, 38 in
  patches) and `UkraineSyn` (red coat, a pot for a head; 32 on 12 maps, 44 in patches); both have summer pictures
  only. Their turns were the 2003 picture projected on a block: a blob on a stick. Each is now a kit model built by
  program (`D:/bk-v2/scarecrows`, `README.md` there): a pole, a cross arm, a coat sheet with an open front, a ragged
  hem and sleeves, straw at the cuffs and the neck, a sack head with a straw hat or a pot. Colours are read off the
  2003 picture as numbers; no pixel of it is laid on a model. Outline against the 2003 picture at step 0 (IoU): 0.813
  and 0.702. The views are `tools/zig/fixtures/bk-views/kit-objects/SimpleObjects/ussr/summer/RusSyn` and
  `UkraineSyn` with their paths in `kit-objects/index.json`; both are props of `shape-ids.json`, so `build.zig` lays
  them as it does a stall's. As a stall's, the model is the picture at step 0 too.
- **Tests.** `zig build test-bk-views`, "repaint lays the snowed fir on its 2003 outline and cuts a bridge slab's
  bank, every other byte kept": the fir's alphas, alpha bits and DXT5 alpha halves are the 2003 ones, its snow share
  goes from under a third to over six tenths, the compressed atlas is no further from the picture than the 2003 one is
  from its own by a quarter; the cut clears exactly the mask's pixels and changes no colour byte; every fixture fits
  its pack. `zig build test-map-files`, `TestCameraTurnOwnPictures`: the fir's folder with the option on, off and in
  multiplayer; a span's folder at steps 0 to 4 for an intact, a damaged and a destroyed pack. Both exit 0 on Windows
  x64.
- **Seen in the Game** (Windows x64 debug, the branch's Game, a scratch copy of the mod with the new folders laid by
  the branch's `bk-views`; before and after at the four steps, measured by `measure.py`): at the hut the bank's pixels
  (warm, not dark) among the pixels that differ are 659 before and 0 after at step 1, 241 and 0 at step 2; steps 0 and
  3 differ by falling snow only (118 to 142 scattered pixels). At two firs the share of snow among the pixels that
  differ goes from 0.03 to 0.58 and from 0.02 to 0.53 at step 0, and rises at every turned step; the shots with and
  without shadows differ in the same pixels to within 8, so no shadow moved; with `-remastered=off` the two shots
  differ by 14 and 108 scattered pixels (snowfall), the fir is the 2003 one. On Kursk both scarecrows show the model
  at all four steps, two places each. On Dessau (summer AsphaltBridge 01 and 02, four bridges) the Game runs the four
  steps with the cut packs; the ends there lie in real banks or behind houses, and the moving water makes a count
  useless. Review PDF: `D:/bk-v2/reviews/winter_fir_patch_scarecrow_2026-12-07c.pdf`.
- **Not done, not looked at.** The bank that lies behind the pier (variant 01 the begin slab, 02 the end slab) is not
  cut: the reading cannot tell it from the pier there, and at step 3 a narrow strip of it still shows left of the hut.
  The snow and gravel the slabs paint above the deck's far edge stay. The destroyed packs, the heavy wooden bridge
  (no bank found), the railway bridges and the other kinds were read and hold no sure bank; none of them was looked
  at in the Game. The summer cut was seen on Dessau only. The scarecrows' winter look (there is no 2003 winter picture)
  and the scarecrows in the Map Editor were not looked at. `zig build repainted-packs` was run (exit 0; its folders are
  byte for byte the ones the Game was shown); `kit-objects` was not (the brief kept the big mod steps out of the
  worktree, and CI does not run them): the scarecrows' folders were laid by the same `bk-views kit` command by hand
  over the turns of the scratch mod. The Map Editor and Resource Editor tiers and the camera turn Game tiers were
  not run here; macOS and Linux are CI's.
  (2026-12-08: the bank behind the pier and the railway bridges' banks are cut, see "The audit's flat terra
  objects, and the bridges' banks behind the pier".)

## The audit's flat terra objects, and the bridges' banks behind the pier (2026-12-08)

The audit of 2026-12-07 (rows 6, 7 and 13) listed 186 kinds of terra object, 25,692 placements, that are one flat
2003 picture and tip over with the ground when the camera turns (`D:/bk-v2/audit_20261207/out/rank/flat_terra.csv`).
The task: say per family which lie flat by their nature, and make the kinds with height stand the cliffs' and
ravines' way. Scratch folder `D:/bk-v2/audit_fix_20261208/terra` (its README names every script), review PDF
`D:/bk-v2/reviews/terra_audit_fix_2026-12-08.pdf`.

- **The list after this round: no kind stands.** `flat_after.py` writes `flat_after.csv`, every kind with its reason:
  152 kinds (24,926 placements) lie on the ground by their nature or were left flat by an earlier, recorded round;
  34 kinds (766 placements) have height and are **not fixed**.
- **Flat by nature** (the turned 2003 picture is the right picture, a patch turns with its ground): the patches of
  `Common/Summer/Dirt` and `Common/Winter/Dirt` (dark, darkgrass, flower, grass, light, lightgrass, water, planking,
  and the two kinds named `Dirt/Ravine`, which are grass tufts, a fifth of their box opaque); `Garbage`,
  `Shell_Hole`, `Removal`, the fallen branch `Tree`, `Winter/Snow`; Africa's `A_Arid_Soil`, `A_Dirt`,
  `A_Drift_Sand`, `A_Grass`, `A_Sand` and the pebbles of `A_Stone`; the dunes `A_Dune` (a shading over the sand,
  median alpha 15 to 128, no outline a model could take) and the mounts `A_Mount` (left on 2026-12-06); the summer
  ravines 17, 18, 20, 21, 22 (scattered grains) and 07, 08, 09, 23, 25, 26, 31, 36 to 40 (a low edge of earth, its
  bare face under 20 pixels); the far side of a quay `E_Bank_4` and `E_Bank_3/02`, `/04` (only the coping shows:
  every coarse draw one cell high, the model of 3/04 2.9 units); the loading platform `LoadBoard` (a slab, 6.6 units
  by its model's fit), summer and winter. Left flat by earlier rounds and not opened again: coasts 04, 06, 07, 13,
  ravine 02, the winter ravines.
- **Tried, and why none went in.** Seven TRELLIS.2 models were drawn, placed and staged with the cliffs' scripts
  unchanged (`terra.sh`: `land` with raised land and a twin, `plain` for a thing that stands by itself). A kit
  object's view replaces the 2003 picture at camera step 0 too, so a model has to keep the 2003 look there.
  Coast 17: a wall 120 units high with two mounds where the picture is a low grassy bank; all three coarse draws 12
  to 14 cells high. Ravine 03: overlap 0.78 and 64 units, but a hole through its wall and red sticks for the
  picture's pale branches; dropped by the look. `A_Stone/01`: overlap 0.51, under the limit of 0.62. `LoadBoard/01`:
  overlap 0.96, went in (`1f9eb0d47`, the land tier passed in the Game with it) and came out the same day
  (`64cf906c8`): the model loses the chequered concrete and is paler than the picture at step 0, and a slab 6.6
  units high lies flat anyway. `E_Bank_3/04`: 2.9 units, lies flat. `E_Bank_2/02` (25 units) and `E_Jetty/03`
  (53 units, overlap 0.97) have height, and their models lose the picture's stone: a mossy lump for crisp grey
  masonry 91 pixels wide, plain tan for a stone landing with half its railing gone.
- **Has height, not fixed** (34 kinds, 766 placements): the quay walls `E_Bank_1` (5 kinds), `E_Bank_2` (5),
  `E_Bank_3` 01, 03, 05; the jetties `E_Jetty` (4); the station platforms `RailwayStationPlatform`, summer and winter
  (4; its model's fit gives 12 units; staged, not put in, for the loading platform's reason); coasts 08, 09, 20, 21,
  22, 26 and ravines 04, 05, 10, 15, 24 (entries ready in `D:/bk-trellis2/terra1208/in`, coarse verdicts in
  `look/coarse_wide.json`, not drawn); ravines 32 (no solid in three coarse draws) and 41 (13 to 15 cells high).
  The man-made kinds are small, regular masonry: they want kit models built from parts, as the houses, not a
  TRELLIS.2 draw. The natural ones want their draws; on 2026-12-08 the graphics card, the Game lock and three
  Blender slots were shared by four agents, and ten draws were all the day gave.
- **In the Game.** Windows x64, the main checkout's Game with a scratch copy of the mod, `tours.ps1` with
  `terra_tours2.json`: 18 kinds and families on four maps of four regions (German/Africa/tunis, Multiplayer/
  pattonstrike, German/Kharkov43/Kharkov43, German/France/Ardennes40), each at the four camera steps, shot without
  shadows and units (g3) and as the ground alone (g5). `flat_measure.py` counts the pixels within 100 pixels of the
  object that differ between the two, steps 0 / 1 / 2 / 3: `A_Grass` 961 / 1020 / 1096 / 1157, `A_Sand` 142 / 98 /
  175 / 55, `A_Stone` 6755 / 7058 / 6400 / 6929, `A_Drift_Sand` 4333 / 3869 / 4194 / 3986, `A_Dune/03` 1519 / 1406 /
  2205 / 1217, `Shell_Hole` 2994 / 2999 / 4095 / 2289: a patch keeps its size as the ground turns. The count takes
  every object in the circle, so beside houses and trees it says little (`LoadBoard/01` 21250 / 21565 / 25595 /
  24216 under a shed, `Dirt/Light` 4849 / 13791 / 7161 / 2838 beside cypresses); the sheets of the review PDF are
  what is to be looked at. They show the patches lying right at every step, and the quay walls (`E_Bank_1/02`,
  `/03`, `E_Bank_3/05`), the jetties (`E_Jetty/02`, `/03`), coast 22 and ravine 03 tipped over at the turned steps:
  the fault the audit named, still there. Multiplayer/mozhaysk (the winter families) stops 25 to 32 s into the
  load with exit 0xC000001D, with the maintainer's own mod as with the scratch copy: not this branch's, not looked
  into, and so no winter family was seen in the Game.
- **Bridges: the bank behind the pier, and the railway bridges.** The cut of 2026-12-07 left the bank that lies
  behind the pier and the land above the deck's far edge. `bridges/bank2.py` reads it from the pack itself: the
  line slab (frame 5) is laid on the begin and end slabs (frames 2 and 8) by registration; what a slab holds outside
  the laid line slab (grown by 2) and outside the deck's strip is land, in pieces of 40 pixels and more, with a soft
  fringe of 2; in the strip beyond the laid slab a pixel is land where the line slab shows no like colour (within
  60) along the same line. A slab is cut where the laid slab fits (0.4 and more) or where the damaged pack agrees
  with the intact one within 2 pixels; the destroyed pack (3) is never cut. The masks are or'd with the earlier
  ones and lie beside them (`repaint/Bridges/<kind>/<variant>/<pack>_cut.png`); new folders `railwaybridge_little`
  and `w_railwaybridge_little` 01 and 02; `repaint/index.json` holds 17 folders. Pixels cut by this rule, begin slab
  / end slab of pack 1: AsphaltBridge 01 4018 / 1919, 02 1627 / 6679; W_AsphaltBridge 01 5665 / 2393, 02 2565 /
  5660; RailwayBridge_Little 01 8696 / 6101, 02 6414 / 11119; W_RailwayBridge_Little 01 8716 / 5881, 02 3530 /
  7546; WoodenLittle 02 189 / 2024. The heavy wooden bridges hold no bank on their intact packs (0 pixels; the
  small finds on the damaged ones are debris and snow) and are not changed.
- **Bridges in the Game** (Windows x64, the main checkout's Game, a scratch copy of the mod with the bare packs laid
  by this branch's `bk-views repaint`; `tours.ps1`, shots without shadows and units before and after at the four
  steps; `bridge_measure.py` counts the pixels that were land before and are water or darker by 30 a channel
  after). Land pixels gone, steps 0 / 1 / 2 / 3: at the railway hut (W_AsphaltBridge 01, intro_ussr 1739x2171) 412 / 1945 /
  1110 / 2600; Tula's winter railway bridge (917x4304) 252 / 1659 / 3274 / 3776; Arnheim's railway bridge
  (3032x3550) 1515 / 1694 / 2918 / 1294 and its road bridge (2376x3528) 0 / 1426 / 1722 / 812; Dessau's AsphaltBridge
  01 (783x3281) 0 / 864 / 88 / 728 and 02 (1244x1450) 26 / 473 / 949 / 4138; Kharkov42's little wooden bridge
  (8100x6290) 0 / 0 / 304 / 0. The count is rough: moving water, falling snow and, on Kharkov42 and Dessau, a
  battle's smoke and a passing tank are in it (Kharkov42's heavy wooden bridge, which no mask touches, reads 4 / 58 /
  22 / 3102, all of it an explosion beside the road); the sheets of the review PDF show the banks gone at the hut
  and under both railway bridges. Step 0 shows the 2003 packs, which no mask touches: its counts are the measure's floor
  (falling snow, moving water). Kharkov42 exits 3 when the Game closes, before and after alike, with all 24 shots
  written; not looked into.
- **What remains on the bridges.** Slivers of bank stay on the railway slabs where the bank's colour is the
  sleeper bed's; the destroyed spans keep their banks and were not seen in the Game; the heavy wooden bridges were
  seen on Kharkov42 and Tula and are as they were.
- **The test.** `zig build test-bk-views`, "repaint lays the snowed fir on its 2003 outline and cuts a bridge
  slab's bank, every other byte kept": the share of kept pixels whose colour bytes are the 2003 ones has the floor
  0.99 now (0.994 measured), since a mask takes the land's soft fringe and DXT blocks at its edge are written anew.
  `zig build kit-objects repainted-packs test-bk-views` exit 0 on Windows x64.
- **Coast 24.** The audit's `far_pieces` found 0.022 of its first view apart from the bank: 36 pixels at the
  model's broken low end. `far_cut.py` clears them in the four lights and the twin (`kit-objects/TerraObjects/
  Common/Summer/Coast/24/1_0_*`); the measure reads 0.000.
- **The audit's three lost objects: no fault.** Looked at on the audit's own shots. `DZOT_01` (tutorial2, 1700x950)
  is covered by a house at step 1 and by trees at step 2; `A_Mosque_01_4` (tutorial5, 6800x7550) is covered by a
  palm, and the measure had matched a wrong turn 64 pixels off; `Ravine30` (tutorial2, 1400x6050) stands behind a
  tree and shows few pixels of its own from behind, the look approved on 2026-12-06.
- **StubTrack 03 on Stalingrad: a fault, not fixed here.** The mod's winter views of turns 1 to 3 (pack `1w`) show
  the mound's hidden sides as flat pale blue-white where the 2003 winter picture has snow with brown patches; in
  the Game the wedge is 23 levels lighter than the ground. It comes from the winter pass of the kit model (page 167),
  which the winter package owns.
- **Not done, not looked at.** No kind of the list stands. The flat kinds were looked at in the Game on the maps
  named above only; Berlin (31 places, the quay walls' map) and the winter maps were not toured. The Map
  Editor and Resource Editor tiers were not run (no shared editor code changed); the land tier
  `camera-turn-land-game-reads-it` is main's again after the revert and was not run again; macOS and Linux are
  CI's. A queue lesson: a model draw beside a Game slows the Game to a shot a minute, and holding the Game lock
  for a chunk of draws kept three agents' tours waiting for 23 minutes; draws want a time of their own.


## Small props stand as models (2026-12-08)

The audit by measure of 2026-12-07 (catalogue rows 9, 14, 15) listed 211 simple objects (209 summer and 109 winter
states, 5044 placements on the shipped maps) whose turned views were still the one 2003 picture projected on a body:
"The logs behind look a little unnatural" (`Debris07` on `USSR/Finland/intro_ussr.bzm`), a factory fence whose
shadowed side went near black, crates that came out greener in winter, fences and a sandbox with less snow than their
picture. The market stalls (2026-12-03), the sand heaps (2026-12-04) and the scarecrows (2026-12-07) had the fix
already: a kit model with four views. This slice gives it to the kinds that are placed most.

- **What stands now.** 79 more objects are kit models, and the two sand heaps (`debris/05`, `06`) get the winter
  state they lacked: 138 of the 318 listed states, 4196 of the 5044 placements (96 of them the two scarecrows, models
  since 2026-12-07). They are, under `tools/zig/fixtures/bk-views/kit-objects/SimpleObjects`: `common/summer` barrel
  01, 02; antitank 01 to 04; logs 01 to 08; debris 02, 03, 07, 08, 09; railroadbarrier 01, 02; semaphore 01; box 00;
  watchbox 02; wirefence 03, 04; rick, roadpost, sheaf. `ussr/summer` metalbarrel 01 to 10; villagefence 03, 04, 06,
  08, 10 to 13; bench 01 to 04; container 28, 30, 32; factoryfence 05; posterpedestal 01, 02; toilet 02; kennel, well,
  sandbox 01. `europe/summer` e_fence_bush 01 to 06; e_gravestone 01 to 10; e_milestone 01, 02. `index.json` holds 134
  objects (55 before). As for a stall, the model is the picture at camera step 0 too.
- **How a model is made** (outside the repo, by program; the maintainer's folder `audit_fix_20261208/props`, its
  README has the steps). One generator a family: `drum`, `cask` and `turned` for round things, `posts` and `hedgehog`
  for sticks, `parts` for things built of pieces (box, slab, gable, bar, raft of logs, run of fence boards, lathe,
  cone, blob, stone, grille, wire box), `dumped` for a model made elsewhere (the sand heaps). A family reads its
  measures off the 2003 picture and moves them until the outline at step 0 agrees with the picture's, pixel on pixel
  as a kit building's does. Each part's colour is a number read off the picture where the part shows, set so that the
  part renders as the picture's pixels under the kit's light; no pixel of a 2003 picture is on a model. The light is
  the kit's, fixed in the world, with the ground's light of 2026-12-07 (`ground_bounce`). Fences keep their one cast
  shadow: the fences of `Data/Fences` and the engine are untouched; the village fence pieces here are simple objects.
- **Winter.** A state `1w` is made where the 2003 folder has a winter picture (57 of the 81). Snow is the ground's
  snow tone with the snow tiles' grain, laid on the faces that look up until step 0 shows the share of snow the 2003
  winter picture has on the body; where too few faces look up (posts, rails) steeper faces take snow too. The bare
  parts' winter tone is found by rendering and comparing with the winter picture's bare pixels. The drift the 2003
  winter pictures paint on the ground at the foot is not modelled: ground stays out of the Game's views, the map's
  own snow lies there.
- **`bk-views kit`** needed no change: the states `1` and `1w` of an object were read already. The views were laid
  over a scratch copy of the mod by the branch's `bk-views kit` (81 objects laid, none failed).
- **Measured** (the audit's own scripts `pack_measure.py` and `analyze_a.py`, copied and run over the scratch mod;
  before is the audit's table of 2026-12-07; the states that are models now, 140 measured, 57 of them winter):

  | measure, line | before | after |
  |---|---|---|
  | projected states of the list | 318 | 180 |
  | `dark_pixels_share` over 0.1 | 62 | 8 |
  | `dark_shadowed_side` under -15 | 17 | 4 |
  | `winter_less_snow` under -0.1 | 54 | 29 |
  | `winter_more_green` over 0.03 | 23 | 28 |
  | `smaller_area` under 0.7 | 38 | 44 |
  | `far_pieces` over 0.02 | 11 | 11 |

  The named cases: factoryfence 05 winter, shadowed side -25.1 to 3.0 and near-black share 0.142 to 0; box 00
  near-black share 0.413 to under the picture's, area 0.10 to 0.88; railroadbarrier 01 far pieces 0.064 to none,
  area 0.51 to 0.79; container 28 winter greener by 0.36 to 0.16; sandbox 01 winter snow -0.32 to -0.12; debris 05
  winter snow -0.35 to -0.17; villagefence 11 winter snow -0.32 to -0.18; semaphore 01 winter snow -0.33 to -0.07,
  near-black share 0.227 to 0; antitank 02 winter snow -0.24 to 0.10, area 0.45 to 0.41; logs 02 winter near-black
  share 0.241 to 0, shadowed side -26 to -4.
- **Where the measures do not improve, and why.** `smaller_area` and `far_pieces` compare a turned view with the 2003
  picture's area and pieces. For a model that is the truth of a thin thing: a run of fence boards seen along its run
  is a line (villagefence 04 and 08: 0.05 of the picture's area at steps 1 and 3; the projection had 0.24), a log or
  a bench seen end on is short, two logs lying apart are two pieces (logs 01, 02, 05, 06: 0.5). In winter the picture
  also counts its drift, which no view has. So these two measures cannot judge these models; the counts are given
  as they are. `winter_less_snow` stays past its line for 29 states, mostly by the drift and by logs and fences, whose
  2003 snow lies on faces the model has too few of at a turned step. `winter_more_green` rose: the measure counts
  olive pixels, and the village fences (03, 04, 06, 08) and the green barrels show their olive boards and staves
  broad on at the turned steps where the picture shows them thin or snowed. Debris 07 (the logs of the review) is
  two mats of logs now and measures worse than its projection on three counts (area 0.80 to 0.48, near-black share
  0.003 to 0.17, shadowed side -0.5 to -15.9): its logs are round and cast shade on each other, the projection was a
  lit flat sheet. Barrel 02 (a tub) and the sandbox turn their shadowed side to the camera (-28 and -26): the light is
  fixed in the world.
- **Plainer than the 2003 picture.** The pieced models (well, toilet, kennel, watch box, benches, debris 07 to 09)
  are plain boxes, boards and logs in the picture's tones; the picture's drawn detail (nails, cracks, a bucket's
  rope) is not there. The sandbox has no sand spilled round it (ground). Step 0 outline agreement is 0.72 to 0.99
  in summer for most; lower for things one pixel thin (wire fences 0.39 and 0.35, box 00 0.43, village fences 04, 06
  and 08 about 0.5), where half a pixel's shift counts on both sides.
- **Not modelled: stay projections** (130 objects, 944 placements, 96 of them the scarecrows that are models): USSR
  containers other than 28, 30, 32 (29 objects, 260 placed: tarpaulins and mixed loads), debris 01 and 04 (103; a
  model of 01 was made and dropped, a striped dome, the look refused for the heaps), e_francefence 01 to 04 (81,
  rough stone walls), wickerfence 05 to 07 (55), railroadswitch (38), box 01 to 04 (36), watchbox 01, 03, 04 (29),
  a_ruins_01 (29), ukrainewell (25), factoryfence 06 to 08 (25), woodpier (24), swing (22), factoryfencewire (21),
  nestlingbox (19; a model of 02 was made and dropped for its poor shape), fence_sandbag (16), column clocks and
  signs (27), semaphore 02 (13), the market counters not yet made (18), shellbox (4), villagefence 09 (3),
  conduitbarrel (0). Reason for all: each needs a generator of its own (draped cloth, rubble, rough stone, wicker,
  lattice) for few placements; they were not started.
- **The audit's `game_lost` finding** (`A_Counter01_01`, `Tutorial/tutorial5.bzm`, camera 800x7250, step 1) is no
  fault: the stall stands at the right edge of the screen (its expected centre at x 1034 of 1024, 0.15 of it in
  sight) behind a gun and palms, and is drawn at all four steps in the audit's own shots.
- **Seen in the Game** (Windows x64 debug, the main checkout's Game; before with the installed mod, after with a
  scratch copy that holds the new folders; three places a map at the four camera steps, 24 shots a map and mod,
  measured by the audit's `game_measure.py` and `tour_measure.py`): `USSR/Finland/intro_ussr` and `USSR/Moscow/Tula`
  (winter), `Allies/Normandy/Overlord` and `German/Africa/tunis` (summer). The agreement of the shot with the view
  the mod holds (ncc, mean over the modelled props in sight) at the turned steps 1, 2, 3: intro_ussr 0.85, 0.85, 0.88
  to 0.91, 0.89, 0.91 (35 placements, 16 kinds); Tula 0.42, 0.44, 0.45 to 0.82, 0.82, 0.81 (34 to 42 placements, up
  to 22 kinds); Overlord 0.52, 0.51, 0.54 to 0.91, 0.79, 0.83 (24 to 31, up to 16 kinds); tunis 0.48, 0.55, 0.59 to
  0.78, 0.82, 0.84 (24 or 25, 13 kinds). The factory fence at camera 4995x2581 of intro_ussr: lightness of its pixels
  at steps 0 to 3 from 24.8, 30.4, 12.4, 13.7 to 32.4, 32.4, 30.8, 30.7. The railway barrier there: 11.8, 11.2, 11.2 at
  the turned steps to 27.3, 27.1, 32.6. The logs (debris 07): 37.6 and 36.2 to 38.1 and 35.6, seen at steps 0, 1 and
  3. Review PDF: `D:/bk-v2/reviews/props_kit_models_2026-12-08.pdf` (81 sheets).
- **Not done, not looked at.** `USSR/Kursk/Kursk` (USSR summer) ran past 20 minutes in the before tour and was left
  out. Only the first turn of the sun was shot. 48 of the 81 kinds stand at the tours' places; the others were seen
  in their views only. `zig build kit-objects` ran in the worktree with the twelve barrels only (exit 0); the rest was
  laid with the same `bk-views kit` command by hand. The tier `camera-turn-sun-game-reads-it`, the other camera turn
  tiers, the Map Editor and Resource Editor tiers were not run (no code changed); the props in the Map Editor were not
  looked at; macOS and Linux are CI's.

## The 34 terra kinds with height stay flat (2026-12-09)

The first sorting of the flat terra kinds (pull request 33) left 34 kinds with height that still tip over with the
ground when the camera turns: quay walls, jetties, station platforms, six coasts and seven ravines. A second round
built and drew them; none of them stands. This section records what was tried, so that it is not tried the same
way again. No fixture and no code of that round is in the repository.

- **Quay walls.** Ten pieces (`TerraObjects/Europe/Summer/E_Bank_1` 01 to 05, `E_Bank_2` 01 to 04, `E_Bank_3` 05)
  stood as kit models built by program, each passed the land test alone in the Game, and were taken out for three
  faults the flat pieces do not have:
  1. *Camera step 0 changes.* A terra object whose turns the data holds stands at every step
     (`CMOObject::bStands`): at step 0 too it is drawn as an object with a depth, not as ground. With the 2003
     picture's own pixels as the view at step 0, the picture's soft reflection was still the model's dither, the
     outline gained a rim, and a piece covered part of a bush a flat piece lies under (Berlin, the first review's
     sheet). Arnheim, two places without
     moving water: 10,287 and 12,979 of 786,432 pixels differ from main's step 0. With the model's own view at step 0
     the 2003 stone and the stairs were lost as well (no model met the kit's aims: outline 0.905 to 0.954, near 7.9
     to 16.1, wrong 2.4 to 16.0 %).
  2. *A band of the map's own ground shows.* The 2003 picture lies over a strip of grass and mud between the paving
     and the water. A standing wall covers another part of the screen at the turned steps than the tipped picture
     did, and its land shows the Game's ground at the same pixel: the strip, not the paving behind it.
  3. *Mixed rows.* Over the ten maps that hold quay pieces there are 60 rows (486 pieces). With the ten kinds
     standing, 17 rows were all standing, 24 all flat and 19 mixed (218 pieces, 134 of them standing): a standing
     piece beside a tipped picture. The kinds that stay flat in those rows: `E_Bank_3` 01 02 04, `E_Bank_4` 01 03 04
     05, `E_Bank_2/05` and the four jetties. No subset of the ten is free of them: every one of the ten shares a row
     with a flat kind on some map (`rows.py` of the round's package).
- **What a next try needs, all three together.** The engine drawing a standing terra kind as its 2003 flat picture at
  camera step 0 (a flag a kind, since rocks stand at step 0 on purpose); land that shows the ground behind the strip
  instead of the ground at the same pixel, or a model whose turned views cover what the tipped picture covered; and
  every kind of a row built, which means twelve more kinds: `E_Bank_2/05` (tried, wrong 21 %), `E_Bank_3/01` (tried,
  outline 0.63), `E_Bank_3` 02 04, `E_Bank_4` 01 03 04 05 and the four jetties (only fitted). `E_Bank_3/03` (tried,
  outline 0.776, needs a model in levels) shares no row with the ten.
- **Station platforms and load boards** (`TerraObjects/USSR/Summer` and `Winter`, `RailwayStationPlatform` and
  `LoadBoard` 01 02) were built as low slabs and met the kit's aims (outline 0.994 to 0.998, near 5.3 to 8.6, wrong
  0.6 to 5.9 %). In the Game they were drawn over what stands on them at every camera step: the benches and sheds on
  a winter platform (Lost Victory), the factory halls on the load boards (Patton's Strike). They are ground that
  things stand on and stay flat by their nature.
- **Coasts 08 09 20 21 22 26 and ravines 04 05 10 15 24 32 41** were drawn with TRELLIS.2 (the coasts but 22 and 26
  on two seeds, ravines 32 and 41 on two entries). By the placing's overlap (limit about 0.62) or by the look at
  three times the size none came through. Closed for now; not to be drawn again the same way.
- **Proof that this branch changes no view.** Its difference from main is this section alone. Review PDF with the
  attempts' pictures and figures: `D:/bk-v2/reviews/terra2_stand_2026-12-09b.pdf`; the list of the 34 with every
  figure: `D:/bk-v2/audit_fix_20261208/terra2/status.csv`.

## Damaged and destroyed states cut again from the present intact model (2026-12-09)

The audit of 2026-12-07 (row 11, `state_same_roof`) found that a building that is hit turns into another building:
the damaged (state 2) and destroyed (state 3) kit model of most pages was cut from an earlier model of the page, not
from the intact model the page shows today. Page 59 was done by hand on 2026-12-04; this is the same for every page.

- **What was done.** States 2 and 3 of 115 pages (every page with a damaged state under 0.10 of the measure, and the
  ruin of each) are cut again from the page's present kit model by one resumable batch
  (`D:/bk-v2/audit_fix_20261208/states/states_batch.py`, its README names every script): the stage's generator on the
  kit model, the finishing passes of page 59, and repairs by rule found on the way. Adobe roofs keep their tone (the
  attic floor is darkened only under a pitched roof); a seen wall of a ruin stands in pieces, not in needles; a
  fitting as wide as the plan is not restored as a clean floor; the debris is tuned to the 2003 picture again on the
  finished ruin; faces without a material take the inside's dark; spikes of wall and columns of rubble are set down;
  rubble laid on the ground far behind the plan to cover the 2003 outline is taken away. Six pages have parameters
  written by hand (134, 170, 158, 40: rust or soot read as broken timber, or a one-piece roof dropped; 38 and 70:
  the 2003 damaged picture is the intact picture or a grey stand-in, the damaged state is the intact model). No
  batch failure. Page 70's ruin is not cut again (grey 2003 picture). Every state is rendered in the summer light's
  two parts (the ground's lamps, the far side's light at 0.10 of the sun), as the intact state is.
- **The measure.** The audit's `state_same_roof` (of the intact roof's pixels, the share that keeps the intact colour
  in the damaged view; worst of the four camera steps) over the fixtures, before against after: damaged summer states
  under 0.10: 115 of 194 before, 2 after; median 0.075 to 0.386. The two: page 40 e_chapel_1, 0.018 (the roof is the
  intact roof in shape and place, 0.98 of what lies on the intact surface is in its material; the 2003 damaged picture
  shows the whole roof sooted darker, so no pixel keeps the colour) and page 141 house06, 0.097 (the 2003 damaged
  picture shows the roof fallen in). The 79 damaged states of the other pages are unchanged. A ruin keeps no roof:
  the measure is under 0.10 on all ruins before and after and judges nothing there. The ruins are judged from the
  saved models instead (`check_state.py`): 114 of 115 are cut from the present kit model, and the middle of the
  walls' plan lies within 2 units of the intact walls' on 104 of 115.
- **Tests.** `zig build bk-views test-bk-views -j6` exit 0 on Windows x64 with main merged in. No test was added:
  the proof is the measure over the tracked views (`measure_states.py`, run outside the repo). The Map Editor and
  Resource Editor tiers and the camera turn Game tiers were not run here; macOS and Linux are CI's.
- **Seen in the Game** (Windows x64 debug, the main checkout's Game; before with the installed mod, after with a
  scratch copy that holds the new folders of the 23 kinds the tours show; the four camera steps at each place;
  each damaged building found in the shot by its mod picture, counted where the agreement is 0.8 or more, and the
  measure taken in the shot): `Allies/Italy/Italy` (seven places, 84 shots) under 0.10: 122 of 130 before, 23 of 126
  after, median 0.019 to 0.231, ten kinds; `German/Kharkov43` (two places, 24 shots) 11 of 13 to 0 of 13, median
  0.085 to 0.404, three kinds; `Tutorial/tutorial6` (four places, 48 shots) 48 of 52 to 9 of 51, median 0.062 to
  0.285, ten kinds. By kind on Italy: E_House05_3 0.012 to 0.476, E_House12_3 0.012 to 0.217, E_FrenchShed02 0.028
  to 0.319; on Kharkov: Barracks 0.093 to 0.434, HouseBig 0.084 to 0.193. Review PDF, one sheet a page, before
  beside now beside the 2003 picture: `D:/bk-v2/reviews/states_cut_from_intact_2026-12-09d.pdf`.
- **Not done, not looked at.** Ruins match the 2003 ruin picture less than before: a wall the page's camera sees
  stands only as high as the ruin's picture is still the intact picture, so walls that stand high and broken in 2003
  are stubs, and the rubble that covered their pixels from far behind is gone. Against the 2003 picture the ruins'
  outline went from 0.958 to 0.928 (median), uncovered pixels from 0.3 to 3.3 per cent, and 5 of 115 ruins pass all
  five limits of the gate where 72 did; the damaged states are as before (outline 0.963 to 0.968). Building the high
  broken walls from the intact walls is the next step. The ruins of the three water towers (pages 20, 21, 190) are
  the generator's alone. Single buildings in the Game stay under 0.10 where the kind's median is far over it (23 on
  Italy, 9 on tutorial 6, for example E_House05_3 at 0.002 at one place and 0.47 at the others): not looked at one
  by one. `check_state.py` counts structural straight lines as breaks (28 damaged states and 58 ruins over its limit)
  and was not checked page by page. The winter states 2w and 3w are not made here: the winter package makes them
  from these models. Ruins were looked at on contact sheets from the page's own side, not each from four sides. The
  destroyed states were not measured in the Game by a figure of their own (the roof measure says nothing there).

## Ruins with high broken walls and rooms, second round of the states (2026-12-09)

The first round was not merged: its ruins matched the 2003 ruin picture far less than the earlier ones (5 of 115
passing the gate where 72 did). The maintainer then judged the ruins in the Game on `USSR/Stalingrad`: "The buildings
only have outer walls which feels unnatural for buildings. Can you add rooms and corridors to the destroyed models."

- **High broken walls.** Where the 2003 ruin picture shows wall and the intact model has a wall on that line of
  sight, the intact wall stands again, column by column down to the ground, in its own material with its windows
  and doors; the inner half of each column takes the inside's colour read off the 2003 ruin. Gables under a roof
  line, chimneys and the fittings of walls that stand again come back the same way; a cell between higher
  neighbours is closed. No rubble is laid behind the building. A needle rule (a tooth stands at most three times
  its width over its neighbours) and a pass that removes pieces hanging with no wall keep the ruin sound from all
  four camera steps; they cost covered pixels on the 2003 side.
- **Rooms** (`states_rooms.py`, by rule from the intact model, no hand work). Kind by the page's name and size: no
  rooms for water towers and tanks; one room for churches, chapels, factory halls, sheds, storehouses, warehouses,
  substations and for houses shorter than 1.6 storey heights; cross walls every 2.5 storey heights for barracks,
  railway stations, jetty buildings and `wb`; other houses get rooms in a row (short or one-storey houses) or a
  corridor along the long axis with rooms on both sides. Storeys are counted from the rows of windows. A partition
  is moved off windows and doors or left out, stands only inside the plan, is broken with a ragged top, starts at
  0.6 of the outer walls beside it, has doorways and gaps, and every column is lowered until it lies inside the 2003
  ruin's outline. Buildings with storeys get beam stubs and slab pieces at storey height on walls still that high;
  rubble lies at the partitions' feet inside the plan. Plaster colour is read off the 2003 ruin, with bare brick
  patches by a noise mask. Where rooms cost a gate limit they are lowered (0.5, 0.25) or left out. The damaged state
  gets the same plan under the eaves, seen only through its holes.
- **Counts.** Rooms in 78 ruins (corridor 42, rooms in a row 24, cross walls 12) and 77 damaged states (page 176
  left out: colour). No rooms on 37 pages: kinds without (20, 21, 38, 122, 123, 190), halls (40, 52 to 57, 83 to
  85, 87, 88, 124, 130 to 134, 161 to 164, 189), one room (158, 159), no free place between openings or only a heap
  (14, 15, 100, 135, 138, 141). Of the 78 ruins, 37 passed the gate without rooms and 40 pass with them (page 65
  by its earlier ruin coming back).
- **The gate against the 2003 ruin** (114 ruins cut again; before the package against now): passing all five limits
  72 to 63; outline median 0.958 to 0.9515; uncovered pixels 0.27 to 0.44 per cent, over 1 per cent on 19 ruins (2
  before); colour 5.0 to 7.1; tones 11 to 11; grain 0.83 to 0.81. The targets set for this round (72 passing,
  outline 0.958) are not reached. Passed before and fail now, 18: uncovered pixels on 40, 43, 132, 161, 180; grain
  and uncovered pixels on 44, 76, 88, 158, 186; grain on 56, 81, 124, 137, 185; 69 (tones, grain, uncovered), 147
  (tones, grain), 187 (colour, tones). 27 pages keep their earlier ruin, which under the two-part light passes all
  limits or is no worse on every count, and are therefore not cut from the present intact model: 20, 49, 54, 60,
  61, 65, 66, 67, 73, 75, 77, 79, 87, 119, 122, 123, 130, 131, 136, 137, 138, 142, 144, 148, 159, 189, 190.
- **Damaged states.** Roof coverings are dark from below (they were seen sunlit through the holes). 38 pass all five
  limits (47 before the package, 36 after the first round). Those that fail on colour or tones carry the intact
  colours where the 2003 damaged picture is sooted (the wanted change); those that fail on grain are smoother than
  the pock-marked 2003 picture, or their intact view has the same shortfall; 87, 88 and 160 leave debris at the foot
  uncovered. `state_same_roof` under 0.10 on 2 states as before (40 and 141), median 0.395.
- **Tests.** `zig build bk-views test-bk-views -j6` exit 0 on Windows x64. No test was added. The Map Editor,
  Resource Editor and camera turn Game tiers were not run here; macOS and Linux are CI's.
- **Seen in the Game** (Windows x64 debug, the main checkout's Game with a scratch copy of the mod holding the new
  folders of 38 kinds; four camera steps a place). Damaged buildings found in the shots, the roof measure under
  0.10, before the package against now: `Allies/Italy/Italy` 122 of 130 to 18 of 124, median 0.019 to 0.356;
  `German/Kharkov43` 11 of 14 to 0 of 14, median 0.087 to 0.417; `Tutorial/tutorial6` 49 of 55 to 10 of 53, median
  0.062 to 0.314. Rooms and floor beams were looked at in the shots of `Multiplayer/Barrikady` (summer, the USSR
  town houses of Stalingrad) and `Multiplayer/uferstrasse` (60 shots each). `USSR/Stalingrad/Stalingrad` shows the
  winter views, which the winter package makes from these models: the 45 shots taken there do not judge the rooms.
  Review PDF, twelve sheets of ruins from four camera steps without and with rooms first:
  `D:/bk-v2/reviews/states_cut_from_intact_2026-12-09e.pdf`.
- **Not done, not looked at.** The gate targets above. Thin dark strips of the walls' inner halves remain on pages
  44, 99, 119 and 180, and a plain pale slab on 180's far side. The ruins' grain was not raised (a stain on standing
  walls was tried and moved no figure). On low heaps the rooms are a few stubs and hardly seen. The single damaged
  buildings that stay under 0.10 in the Game while their kind's median is far above were looked at on a sheet of
  crops: they are the same models, cut by the screen's upper edge or standing behind a neighbour or a tree, so the
  measure's roof half is mostly not the building. The structural check does not tell the 27 kept earlier ruins from
  cut ones. The ruins with rooms were not each looked at from four sides (twelve were); the rooms were not measured
  in the Game by a figure. The winter states 2w and 3w with rooms are the winter package's to make.
