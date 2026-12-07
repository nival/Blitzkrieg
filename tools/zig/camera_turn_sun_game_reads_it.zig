//! The sun stays in the world at every camera step (M006 round 2,
//! docs/superpowers/specs/2026-10-26-camera-turn-design.md, "The sun fixed in
//! the world"). With the Remastered option on, the turn key (`.`) turns the
//! view a quarter turn about the point at the screen centre; the light and
//! every shadow keep coming from the world's sun, so a shadow turns with the
//! ground and a building shows its turned side lit as it stands in the world.
//!
//! A map written from road3d.xml holds, on rings around the centre (the
//! point the camera turns about) that a quarter turn takes onto themselves,
//! a T-34 (a mesh), a lime tree (_Lime, a sprite with a 2003 shadow sprite), a
//! German sniper (infantry) and, on a smaller ring clear of the pause label at
//! the centre, a 2003 shed (E_FrenchShed01), two eighths apart. The shed's turns lit by
//! the world's sun (`<variant>_r<k>_l<k>`, `bk-views side` with `1l1,2l2,3l3`)
//! and lit by the 2003 light fixed to the camera (`_r<k>`) are made into a
//! scratch mod.
//!
//! - Shadows, Remastered on, the game paused (SPACE): the map with the
//!   terrain on, once with shadows and once without; an object's shadow is
//!   where the first is darker. Each object's shadow at step k must be its own
//!   step-0 shadow turned with the ground about it, on the ground neither
//!   picture of it covers (`sunShadow`: IoU at the best offset within 4
//!   pixels), better than that shadow not turned (the sun turning with the
//!   camera), and the centroids of the two must point the same way, at every
//!   step where it shows 100 pixels or more (a shadow cast behind its object
//!   may be all hidden at a step). The sniper's shadow is drawn in its 2003
//!   pictures, not by the shadow pass: reported, not held. The shed's turned
//!   shadow is its model's own since 2026-10-30 (the full 3D objects' spec,
//!   "The hand test of 2026-10-30"), its step-0 one the 2003 artist's: two
//!   shapes, so the IoU is reported and the shed is held to the other two.
//! - Objects only: the shed at step k must be its world-lit turn's sprite
//!   (outline IoU and colour, as building-views-game-reads-it), closer in
//!   colour than its turn lit by the camera's light; the tree its picture
//!   relit for step k (`bk-views relight`, `1_l<k>`), closer than its 2003
//!   picture, and its lit side must follow the sun: the left half of the
//!   crown brighter than the right at step 0, the right brighter at step 2.
//! - Remastered off: the key changes no pixel of the shots with shadows.
//! - A second map (round 4) holds the lime, a hay rick, a VillageFence
//!   segment and a house drawn by its turns lit by the camera's light, whose
//!   shadows are 2003 sprites laid turned. At steps 1 to 3 the ray from each
//!   zero cross along the sun must meet its shadow as soon as at step 0, the
//!   ground its picture hid at step 0 inside its shadow's hull must show dark
//!   (the fill, Scene/SpriteVisObj.cpp), and the shadow must be as dark as the
//!   2003 one.
//! - A third map (review 2026-12-04) holds the four summer bushes. A bush's
//!   picture hides most of its 2003 shadow, so its shadow under a turned light
//!   is cast from its picture: it must reach the foot, be as dark as the 2003
//!   one, and lie for the most part outside the hull of its 2003 shadow turned
//!   with the ground (the 2003 sliver turned and filled lies all inside it).
//! - A fourth map (the automated review of pull requests 11 and 12) holds an
//!   engineering truck. At camera step 1 its crew builds a wire fence, whose
//!   shadow right after the build must be the one a circle of turns lays
//!   (`zig build camera-turn-fence-cast-game-reads-it`, a step of its own).
//!
//! The Game runs from zig-out/local-test/camera-turn/sun with every user path
//! redirected (camera_turn_game_reads_it.runGame); frames, logs and scores.txt
//! stay there. BK_VIEWS_GAME names the installed Game and BK_VIEWS_TOOL
//! bk-views; `zig build camera-turn-sun-game-reads-it` sets both.
const std = @import("std");
const turn = @import("camera_turn_game_reads_it.zig");
const units = @import("camera_turn_units_game_reads_it.zig");
const control = @import("camera_turn_control_game_reads_it.zig");
const game_views = @import("building_views_game_reads_it.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/camera-turn/sun";
const centre = turn.centre;

/// The middle of road3d's 32 x 32 tiles.
const look = [2]u32{ 512, 512 };
const ai_per_world = std.math.sqrt2;

const objects_only = "shadows,effects,terrain,noise,warfog,border,haze,grid";
const with_shadows = "effects,noise,warfog,haze,grid";
const without_shadows = "shadows,effects,noise,warfog,haze,grid";

const shed = "E_FrenchShed01";
const shed_folder = "Data/Buildings/europe/summer/e_frenchshed01";
const mod_buildings = "buildings/europe/summer";
const tree_folder = "Data/Objects/Flora/USSR/summer/_NEW/_Lime";
const mod_tree = "objects/flora/USSR/summer/_NEW/_Lime";

/// An object of the map: its objects.xml name, its player (-1 for none), the
/// ring and eighth it stands at, the pixels around its place its shadow may
/// reach, and its FrameIndex where the map gives one (a fence's direction).
/// `cast`: under a turned light its shadow is cast from its own picture by the
/// scene's sun (a fence segment since 2026-11-30), not a 2003 shadow laid
/// turned.
/// `screen`: the object stands where the 2003 camera shows this offset from
/// the screen's middle, not on a ring.
const Placed = struct { name: []const u8, player: i32, ring: f64, eighth: u32, reach: [4]i32, frame: ?u32 = null, cast: bool = false, screen: ?[2]i32 = null };
const ring = 560.0;
const placed = [_]Placed{
    .{ .name = shed, .player = -1, .ring = 400, .eighth = 6, .reach = .{ -130, -150, 130, 90 } },
    .{ .name = "T-34", .player = 0, .ring = ring, .eighth = 0, .reach = .{ -90, -80, 90, 70 } },
    .{ .name = "_Lime", .player = -1, .ring = ring, .eighth = 2, .reach = .{ -90, -170, 90, 60 } },
    .{ .name = "German_sniper", .player = 0, .ring = ring, .eighth = 4, .reach = .{ -40, -50, 40, 30 } },
};

/// Floors. A shadow seen at step k is its step-0 shadow turned; the
/// threshold that finds it (darker by 30 over the three channels) cuts it
/// differently on grass and on the road it may be turned onto (a T-34's
/// at step 2: 0.40 to 0.46), so the floor is low and the shadow not turned
/// must score lower. A shadow shows min_shadow_pixels or more to be held.
const min_shadow_iou: f64 = 0.35;
const min_shadow_pixels = 100;
/// building-views-game-reads-it's floors: the Game draws the packs' pixels unchanged.
const min_iou = 0.95;
const max_colour = 2.0;
/// A crown's soft edge blends with the black backdrop: the Game draws the
/// 2003 tree at 3.09 from its decomposed picture.
const max_tree_colour = 4.0;

test "the sun stays in the world: shadows of a building, a tank, a tree and a soldier turn with the ground, the building is lit as it stands" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-sun-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const tool = (try game_views.envValue(allocator, "BK_VIEWS_TOOL")) orelse return error.MissingTool;
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    const turned = try std.fs.path.join(allocator, &.{ data, mod_buildings });
    try cwd.createDirPath(io, turned);
    try game_views.runTool(io, allocator, tool, &.{ "side", shed_folder, "1,2,3,1l1,2l2,3l3", turned, try std.fs.path.join(allocator, &.{ root, "work" }) });
    const relit = try std.fs.path.join(allocator, &.{ data, mod_tree });
    try game_views.runTool(io, allocator, tool, &.{ "relight", tree_folder, relit });
    try writeMod(io, allocator, data, "sun.xml", &placed);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;

    // The shed: step k draws its turn lit by the world's sun.
    const base = std.fs.path.basename(shed_folder);
    var lit: [4]game_views.Sprite = undefined;
    var fixed: [4]game_views.Sprite = undefined;
    for (0..4) |k| {
        lit[k] = try game_views.decompose(io, allocator, tool, if (k == 0) shed_folder else try std.fmt.allocPrint(allocator, "{s}/{s}_r{d}_l{d}", .{ turned, base, k, k }), try std.fmt.allocPrint(allocator, "{s}/sprites/lit{d}", .{ root, k }));
        fixed[k] = try game_views.decompose(io, allocator, tool, if (k == 0) shed_folder else try std.fmt.allocPrint(allocator, "{s}/{s}_r{d}", .{ turned, base, k }), try std.fmt.allocPrint(allocator, "{s}/sprites/fixed{d}", .{ root, k }));
    }
    try report.appendSlice(allocator, "shed: step: lit by the world's sun IoU / colour (offset); lit by the camera's light IoU / colour\n");
    const objects = try turn.runGameWith(io, allocator, game, root, "objects", "sun.xml", look, "ON", objects_only, 4, true);
    for (objects, 0..) |frame, k| {
        const at = screenOf(placed[0].ring, (placed[0].eighth + 2 * @as(u32, @intCast(k))) % 8);
        const own = game_views.score(frame, lit[k], at);
        const other = game_views.score(frame, fixed[k], at);
        try report.print(allocator, "{d}: {d:.3} / {d:.2} ({d},{d}); {d:.3} / {d:.2}\n", .{ k, own.iou, own.colour, own.dx, own.dy, other.iou, other.colour });
        if (own.iou < min_iou or own.colour > max_colour or (k != 0 and other.colour <= own.colour)) failed = true;
    }

    // The tree: step k draws its picture relit for step k, its lit side on the sun's side.
    var tree: [4]game_views.Sprite = undefined;
    tree[0] = try game_views.decompose(io, allocator, tool, tree_folder, try std.fmt.allocPrint(allocator, "{s}/sprites/tree", .{root}));
    try game_views.runTool(io, allocator, tool, &.{ "decompose", relit, try std.fmt.allocPrint(allocator, "{s}/sprites/tree-lit", .{root}) });
    for (1..4) |k| tree[k] = try game_views.decomposed(io, allocator, try std.fmt.allocPrint(allocator, "{s}/sprites/tree-lit", .{root}), try std.fmt.allocPrint(allocator, "1_l{d}", .{k}));
    try report.appendSlice(allocator, "tree: step: relit IoU / colour (offset); 2003 picture IoU / colour; crown left against right\n");
    var sides: [4]f64 = undefined;
    for (objects, 0..) |frame, k| {
        const at = screenOf(placed[2].ring, (placed[2].eighth + 2 * @as(u32, @intCast(k))) % 8);
        const own = game_views.score(frame, tree[k], at);
        const old = game_views.score(frame, tree[0], at);
        sides[k] = leftAgainstRight(frame, tree[k], .{ at[0] + own.dx, at[1] + own.dy });
        try report.print(allocator, "{d}: {d:.3} / {d:.2} ({d},{d}); {d:.3} / {d:.2}; {d:.3}\n", .{ k, own.iou, own.colour, own.dx, own.dy, old.iou, old.colour, sides[k] });
        if (own.iou < min_iou or own.colour > max_tree_colour or (k != 0 and old.colour <= own.colour)) failed = true;
    }
    if (sides[0] <= 1 or sides[2] >= 1) failed = true;

    // Shadows: where the frame with shadows is darker than the one without.
    try report.appendSlice(allocator, "shadows: step name: IoU against its own step-0 shadow turned / not turned; centroids apart (degrees); pixels\n");
    const shadowed = try turn.runGameWith(io, allocator, game, root, "shadows", "sun.xml", look, "ON", with_shadows, 4, true);
    const plain = try turn.runGameWith(io, allocator, game, root, "no-shadows", "sun.xml", look, "ON", without_shadows, 4, true);
    var held: [placed.len]usize = @splat(0);
    for (1..4) |k| for (placed, 0..) |object, i| {
        // The object that stood at this one's turned place at step 0 is the next one on the ring.
        const from = screenOf(object.ring, object.eighth);
        const to = screenOf(object.ring, (object.eighth + 2 * @as(u32, @intCast(k))) % 8);
        const world = units.sunShadow(.{ shadowed[0], plain[0], objects[0] }, from, .{ shadowed[k], plain[k], objects[k] }, to, k, object.reach);
        const screen = units.sunShadow(.{ shadowed[0], plain[0], objects[0] }, from, .{ shadowed[k], plain[k], objects[k] }, to, 0, object.reach);
        try report.print(allocator, "{d} {s}: {d:.3} / {d:.3}; {d:.1}; {d}\n", .{ k, object.name, world.iou, screen.iou, world.off_degrees, world.pixels });
        if (std.mem.eql(u8, object.name, "German_sniper")) continue;
        if (world.pixels >= min_shadow_pixels) {
            held[i] += 1;
            // The shed's turned shadow is not its step-0 shadow turned (above): 0.28 at step 2.
            const floor: f64 = if (std.mem.eql(u8, object.name, shed)) 0 else min_shadow_iou;
            if (world.iou < floor or world.iou <= screen.iou or world.off_degrees > units.max_shadow_degrees) failed = true;
        }
    };

    for (placed, held) |object, n| {
        try report.print(allocator, "{s}: held at {d} steps\n", .{ object.name, n });
        if (n == 0 and !std.mem.eql(u8, object.name, "German_sniper")) failed = true;
    }

    // Remastered off: the key changes nothing between the interface's rows.
    const off = try turn.runGameWith(io, allocator, game, root, "off", "sun.xml", look, "OFF", with_shadows, 2, true);
    var changed: usize = 0;
    for (@intCast(turn.clear_rows[0] * turn.width)..@intCast(turn.clear_rows[1] * turn.width)) |p| {
        if (!std.mem.eql(u8, off[0][p * 4 ..][0..3], off[1][p * 4 ..][0..3])) changed += 1;
    }
    try report.print(allocator, "off: pixels changed by the key: {d}\n", .{changed});
    if (changed != 0) failed = true;

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}the light or a shadow does not stay with the world's sun; the frames are in {s}\n", .{ report.items, root });
        return error.DrawnWrong;
    }
}

/// Objects whose shadow is a 2003 shadow sprite laid turned with the ground
/// (the hand test's round 4: "shadows point in the right direction but have a
/// lit gap which need to be filled with dark"): the lime tree, a hay rick
/// (a prop) and a house drawn by its turns lit by the camera's light (`_r<k>`,
/// no `_l`), whose shadow is its step-0 one turned; and a VillageFence
/// segment, whose shadow at a turned step is cast from its picture (`cast`).
/// They stand on the odd eighths, off road3d's road, which runs along the AI
/// axes and is drawn over shadows.
const gap_ring = 480.0;
const gap_placed = [_]Placed{
    .{ .name = "_Lime", .player = -1, .ring = gap_ring, .eighth = 1, .reach = .{ -90, -170, 90, 60 } },
    .{ .name = "Rick", .player = -1, .ring = gap_ring, .eighth = 3, .reach = .{ -60, -70, 60, 40 } },
    .{ .name = "VillageFence", .player = -1, .ring = gap_ring, .eighth = 5, .reach = .{ -60, -60, 60, 50 }, .frame = 0x10001, .cast = true },
    .{ .name = "E_House09_1", .player = -1, .ring = gap_ring, .eighth = 7, .reach = .{ -110, -140, 110, 70 } },
};
const gap_house = "Data/Buildings/europe/summer/e_house09_1";
/// A turned shadow's darkness (the shadowed frame over the one without, mean
/// over its pixels) may differ this much from the 2003 one at step 0.
const max_darkness_change = 0.05;
/// The lit ground on the ray from the zero cross along the sun to the shadow
/// at a turned step may be this many pixels longer than at step 0.
const max_foot_gap_growth = 2;
/// At most this share of the ground the object hid at step 0 inside its
/// shadow's hull may show lit at a turned step (all of it is lit without the
/// fill): the shadow sprite and its fill are point-sampled, so their edges
/// move by a pixel against the ground's turn, most at a quarter turn's 2:1
/// stretch, and where the turned picture leaves only a thin band of that
/// ground in sight (a house at a quarter turn) the edge is most of it.
const max_hidden_lit = 0.3;

test "a turned shadow reaches its object's foot: no lit ground between them, as dark as in 2003" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-sun-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const tool = (try game_views.envValue(allocator, "BK_VIEWS_TOOL")) orelse return error.MissingTool;
    const cwd = std.Io.Dir.cwd();
    const gap_scratch = scratch ++ "-gap";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), gap_scratch });
    cwd.deleteTree(io, gap_scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    const turned = try std.fs.path.join(allocator, &.{ data, mod_buildings });
    try cwd.createDirPath(io, turned);
    try game_views.runTool(io, allocator, tool, &.{ "side", gap_house, "1,2,3", turned, try std.fs.path.join(allocator, &.{ root, "work" }) });
    try writeMod(io, allocator, data, "gap.xml", &gap_placed);

    const objects = try turn.runGameWith(io, allocator, game, root, "objects", "gap.xml", look, "ON", objects_only, 4, true);
    const shadowed = try turn.runGameWith(io, allocator, game, root, "shadows", "gap.xml", look, "ON", with_shadows, 4, true);
    const plain = try turn.runGameWith(io, allocator, game, root, "no-shadows", "gap.xml", look, "ON", without_shadows, 4, true);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "step name: lit ground on the ray from the zero cross along the sun to the shadow (step 0's); ground hidden at step 0 in the shadow's hull lit / all; darkness (step 0's); shadow pixels\n");
    for (gap_placed) |object| {
        const from = screenOf(object.ring, object.eighth);
        const zero_frames = [3][]const u8{ shadowed[0], plain[0], objects[0] };
        const zero = footGap(zero_frames, from, object.reach);
        const hull = try shadowHull(allocator, zero_frames, from, object.reach);
        for (0..4) |k| {
            const at = screenOf(object.ring, (object.eighth + 2 * @as(u32, @intCast(k))) % 8);
            const frames = [3][]const u8{ shadowed[k], plain[k], objects[k] };
            const gap = footGap(frames, at, object.reach);
            const hidden = if (k == 0) [2]usize{ 0, 0 } else hiddenLit(zero_frames, from, hull, frames, at, k, object.reach);
            try report.print(allocator, "{d} {s}: {d} ({d}); {d} / {d}; {d:.3} ({d:.3}); {d}\n", .{ k, object.name, gap.foot, zero.foot, hidden[0], hidden[1], gap.darkness, zero.darkness, gap.pixels });
            if (k == 0 or gap.pixels < min_shadow_pixels) continue;
            // A cast shadow is the sun's, not the 2003 artist's turned: the hull of
            // the 2003 shadow is not held to it (the fence's lies behind the fence
            // at steps 1 and 2 and shows between the pickets). Its foot and its
            // darkness are.
            const share = if (hidden[1] == 0 or object.cast) 0 else @as(f64, @floatFromInt(hidden[0])) / @as(f64, @floatFromInt(hidden[1]));
            if (gap.foot > zero.foot + max_foot_gap_growth or share > max_hidden_lit or @abs(gap.darkness - zero.darkness) > max_darkness_change) failed = true;
        }
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a turned shadow leaves lit ground between it and its object, or is not as dark as in 2003; the frames are in {s}\n", .{ report.items, root });
        return error.DrawnWrong;
    }
}

/// The bushes of the summer set (review 2026-12-04: "This bush shadow does not
/// seem to be right. It seems all bushes have this problem"). A bush's 2003
/// shadow sprite is the sliver its picture leaves in sight beside it; laid
/// turned with its fill it was a slab with straight sides from the foot. Under
/// a turned light the shadow is cast from the bush's own picture
/// (Scene/SpriteVisObj.cpp, `VisitRoundCast`), so it has the bush's size.
const bush_placed = [_]Placed{
    .{ .name = "_Bush01", .player = -1, .ring = gap_ring, .eighth = 1, .reach = .{ -110, -110, 110, 90 }, .cast = true },
    .{ .name = "_Bush02", .player = -1, .ring = gap_ring, .eighth = 3, .reach = .{ -110, -110, 110, 90 }, .cast = true },
    .{ .name = "_Bush03", .player = -1, .ring = gap_ring, .eighth = 5, .reach = .{ -110, -110, 110, 90 }, .cast = true },
    .{ .name = "_Bush04", .player = -1, .ring = gap_ring, .eighth = 7, .reach = .{ -110, -110, 110, 90 }, .cast = true },
};
/// At most this share of a bush's shadow at a turned step may lie inside the
/// hull of its step-0 shadow and its zero cross, turned with the ground. The
/// 2003 sliver laid turned with its fill is that hull's inside and nothing
/// else (1.0 but for the edges); the shadow the picture casts is as wide as
/// the bush.
const max_bush_in_hull = 0.7;
/// A bush is stems at its foot: the ray from the zero cross may cross this
/// much lit ground between their shadows before it meets the shadow.
const max_bush_foot_gap = 8;
/// A shadow of fewer pixels is twigs, most of them edge pixels, which the
/// sheared picture's sampling leaves half dark: its darkness is not held.
const min_dense_shadow = 500;

test "a bush's shadow under a turned light is cast from its picture: as wide as the bush, at its foot, as dark as in 2003" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-sun-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const bush_scratch = scratch ++ "-bush";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), bush_scratch });
    cwd.deleteTree(io, bush_scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    try cwd.createDirPath(io, data);
    try writeMod(io, allocator, data, "bush.xml", &bush_placed);

    const objects = try turn.runGameWith(io, allocator, game, root, "objects", "bush.xml", look, "ON", objects_only, 4, true);
    const shadowed = try turn.runGameWith(io, allocator, game, root, "shadows", "bush.xml", look, "ON", with_shadows, 4, true);
    const plain = try turn.runGameWith(io, allocator, game, root, "no-shadows", "bush.xml", look, "ON", without_shadows, 4, true);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "step name: lit ground on the ray from the zero cross along the sun to the shadow; darkness (step 0's); shadow pixels inside the step-0 shadow's hull turned / all\n");
    for (bush_placed) |object| {
        const from = screenOf(object.ring, object.eighth);
        const zero_frames = [3][]const u8{ shadowed[0], plain[0], objects[0] };
        const zero = footGap(zero_frames, from, object.reach);
        const hull = try shadowHull(allocator, zero_frames, from, object.reach);
        for (0..4) |k| {
            const at = screenOf(object.ring, (object.eighth + 2 * @as(u32, @intCast(k))) % 8);
            const frames = [3][]const u8{ shadowed[k], plain[k], objects[k] };
            const gap = footGap(frames, at, object.reach);
            const inside = inTurnedHull(frames, at, object.reach, hull, from, k);
            try report.print(allocator, "{d} {s}: {d}; {d:.3} ({d:.3}); {d} / {d}\n", .{ k, object.name, gap.foot, gap.darkness, zero.darkness, inside, gap.pixels });
            if (k == 0) continue;
            // Every bush must show its shadow at every turned step: none of
            // them hides it behind itself, as a house may.
            if (gap.pixels < min_shadow_pixels) failed = true;
            if (@as(f64, @floatFromInt(inside)) > max_bush_in_hull * @as(f64, @floatFromInt(gap.pixels))) failed = true;
            if (gap.foot > max_bush_foot_gap) failed = true;
            if (gap.pixels >= min_dense_shadow and @abs(gap.darkness - zero.darkness) > max_darkness_change) failed = true;
        }
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a bush's shadow under a turned light is not the one its picture casts; the frames are in {s}\n", .{ report.items, root });
        return error.DrawnWrong;
    }
}

/// The winter firs whose boughs reach the ground (review 2026-12-07, the first
/// USSR mission: "the shadows and tree positions are still not fine"). Such a
/// fir's zero cross is the front edge of its boughs and its body stands
/// behind it: `behind` pixels up the 2003 screen (Main/CameraTurn.h,
/// `FloraBodyBehind`, two world units a pixel). Its shadow is cast from its
/// picture as a bush's is.
const Fir = struct { placed: Placed, behind: i32 };
const fir_placed = [_]Fir{
    .{ .placed = .{ .name = "W_FurVeryBig", .player = -1, .ring = gap_ring, .eighth = 1, .reach = .{ -110, -230, 110, 90 }, .cast = true }, .behind = 18 },
    .{ .placed = .{ .name = "W_FurMedium", .player = -1, .ring = gap_ring, .eighth = 3, .reach = .{ -110, -230, 110, 90 }, .cast = true }, .behind = 12 },
    .{ .placed = .{ .name = "W_FurMiddle", .player = -1, .ring = gap_ring, .eighth = 5, .reach = .{ -110, -230, 110, 90 }, .cast = true }, .behind = 10 },
    .{ .placed = .{ .name = "W_FurLittle", .player = -1, .ring = gap_ring, .eighth = 7, .reach = .{ -110, -230, 110, 90 }, .cast = true }, .behind = 8 },
};
/// The lit ground under a fir, between its picture and its shadow, at the
/// step whose light throws the shadow towards the camera: the mean over the
/// columns where the shadow shows below the picture. The picture stood on its
/// zero cross for the cast until 2026-12-07, so the shadow began where the
/// picture ends: 20.2, 23.1, 17.3 and 14.0 pixels for the four at step 3 then,
/// 5.3, 10.9, 2.7 and 4.6 with the plane at the body (a side bough's column
/// has its shadow far below it at any base, so the mean does not reach 0).
const max_fir_gap = 12.0;
/// How far a fir's foot may be from where its body's ground point turns to.
const max_fir_off = 3;
/// The rows of a picture's foot: its lowest ones, whose middle is the trunk's.
const foot_rows = 12;
/// A fir's picture ends no further below its ground point than this (a
/// moved one 2 * 18 further); lower in its window is the tip of the next fir.
const fir_below = 45;

test "a fir stands on its ground point at every camera step and its shadow begins under it" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-sun-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const fir_scratch = scratch ++ "-fir";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), fir_scratch });
    cwd.deleteTree(io, fir_scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    try cwd.createDirPath(io, data);
    var objects_placed: [fir_placed.len]Placed = undefined;
    for (fir_placed, 0..) |fir, i| objects_placed[i] = fir.placed;
    try writeMod(io, allocator, data, "fir.xml", &objects_placed);

    const objects = try turn.runGameWith(io, allocator, game, root, "objects", "fir.xml", look, "ON", objects_only, 4, true);
    const shadowed = try turn.runGameWith(io, allocator, game, root, "shadows", "fir.xml", look, "ON", with_shadows, 4, true);
    const plain = try turn.runGameWith(io, allocator, game, root, "no-shadows", "fir.xml", look, "ON", without_shadows, 4, true);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "step name: the foot's offset from the zero cross's ground point (where the body's ground point turns to); lit ground between picture and shadow, mean and largest over the columns / columns; shadow pixels\n");
    for (fir_placed) |fir| {
        const object = fir.placed;
        const from = screenOf(object.ring, object.eighth);
        const zero_foot = pictureFoot(objects[0], from, object.reach) orelse return error.NoPicture;
        var worst_gap: f64 = 0;
        for (0..4) |k| {
            const at = screenOf(object.ring, (object.eighth + 2 * @as(u32, @intCast(k))) % 8);
            const frames = [3][]const u8{ shadowed[k], plain[k], objects[k] };
            const foot = pictureFoot(objects[k], at, object.reach) orelse return error.NoPicture;
            // The body's ground point, `behind` up the step-0 screen from the
            // zero cross, as step k shows it; the picture's body is `behind` up
            // from its own cross at every step.
            const body = turn.turnScreen(.{ centre[0], centre[1] - fir.behind }, k);
            const want = [2]i32{ zero_foot[0] + body[0] - centre[0], zero_foot[1] + body[1] - centre[1] + fir.behind };
            const loose = looseShadow(frames, at, object.reach);
            const gap = footGap(frames, at, object.reach);
            try report.print(allocator, "{d} {s}: {d},{d} ({d},{d}); {d:.1} {d} / {d}; {d}\n", .{ k, object.name, foot[0], foot[1], want[0], want[1], loose.mean, loose.largest, loose.columns, gap.pixels });
            if (@abs(foot[0] - want[0]) > max_fir_off or @abs(foot[1] - want[1]) > max_fir_off) failed = true;
            if (k == 0) continue;
            // At step 1 the light throws the shadow away from the camera, and
            // one that begins under the body lies behind the fir for the most
            // part (39 to 239 pixels in sight): held at steps 2 and 3.
            if (k != 1 and gap.pixels < min_shadow_pixels) failed = true;
            worst_gap = @max(worst_gap, loose.mean);
        }
        if (worst_gap > max_fir_gap) failed = true;
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a fir does not stand on its ground point, or its shadow lies loose below it; the frames are in {s}\n", .{ report.items, root });
        return error.DrawnWrong;
    }
}

/// Containers of the first USSR mission behind winter trees (review
/// 2026-12-07: "Tents are missing behind the tree"). A bare winter tree's
/// picture has faint pixels all through its crown, and every pixel that is not
/// clear writes depth: a container behind it, drawn after it, lost every pixel
/// under them. In a turned view the objects' pictures are drawn far to near
/// (Scene/SceneDraw.cpp, `CSpritesFarFirstFunctional`); the 2003 view keeps
/// the 2003 order, picture by picture. Each container has a tree's crown
/// before it at step 0 (`behind_trees`) and another's at step 2
/// (`behind_trees_turned`, behind it at step 0); `behind_alone` is the same
/// map without the trees.
const behind_reach = [4]i32{ -70, -80, 70, 40 };
const behind_alone = [_]Placed{
    .{ .name = "Container07", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -372, 0 } },
    .{ .name = "Container09", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -132, 0 } },
    .{ .name = "Container07", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 128, 0 } },
    .{ .name = "Container09", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 368, 0 } },
};
const behind_trees = [_]Placed{
    .{ .name = "W_DoubleTree", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -362, 70 } },
    .{ .name = "W_DoubleTree", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -122, 70 } },
    .{ .name = "W_BigBirch", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 138, 70 } },
    .{ .name = "W_BigBirch", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 378, 70 } },
};
const behind_trees_turned = [_]Placed{
    .{ .name = "W_DoubleTree", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -382, -70 } },
    .{ .name = "W_DoubleTree", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ -142, -70 } },
    .{ .name = "W_BigBirch", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 118, -70 } },
    .{ .name = "W_BigBirch", .player = -1, .ring = 0, .eighth = 0, .reach = behind_reach, .screen = .{ 358, -70 } },
};
/// Of a container's pixels, how many may show the black backdrop with a tree
/// before it in a turned view: a tree's own darkest twigs (6 to 43 of 2179
/// and 2515 measured far to near; in the 2003 order 510 and 566 of
/// Container07's in one run and 591 and 663 of Container09's in another,
/// whichever picture is drawn after the trees').
const max_behind_cut = 0.05;

test "a container behind a winter tree keeps its pixels under the tree's faint ones" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-sun-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const behind_scratch = scratch ++ "-behind";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), behind_scratch });
    cwd.deleteTree(io, behind_scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    try cwd.createDirPath(io, data);
    try writeMod(io, allocator, data, "alone.xml", &behind_alone);
    try writeMod(io, allocator, data, "behind.xml", &(behind_alone ++ behind_trees ++ behind_trees_turned));

    const alone = try turn.runGameWith(io, allocator, game, root, "alone", "alone.xml", look, "ON", objects_only, 3, true);
    const behind = try turn.runGameWith(io, allocator, game, root, "behind", "behind.xml", look, "ON", objects_only, 3, true);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "step, container behind tree: its pixels; of them the black backdrop with the tree before it (step 0: the 2003 order, reported; step 2: far to near, held)\n");
    for (behind_alone, behind_trees) |object, tree| {
        for ([_]usize{ 0, 2 }) |k| {
            const at = turn.turnScreen(.{ centre[0] + object.screen.?[0], centre[1] + object.screen.?[1] }, k);
            var pixels: usize = 0;
            var cut: usize = 0;
            var y = at[1] + object.reach[1];
            while (y <= at[1] + object.reach[3]) : (y += 1) {
                var x = at[0] + object.reach[0];
                while (x <= at[0] + object.reach[2]) : (x += 1) {
                    if (!units.drawn(units.rgb(alone[k], x, y))) continue;
                    pixels += 1;
                    if (!units.drawn(units.rgb(behind[k], x, y))) cut += 1;
                }
            }
            try report.print(allocator, "{d} {s} behind {s}: {d}; {d}\n", .{ k, object.name, tree.name, pixels, cut });
            if (pixels < 500) failed = true;
            if (k != 0 and @as(f64, @floatFromInt(cut)) > max_behind_cut * @as(f64, @floatFromInt(pixels))) failed = true;
        }
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a container behind a winter tree is cut under the tree's faint pixels; the frames are in {s}\n", .{ report.items, root });
        return error.DrawnWrong;
    }
}

/// Where a picture's foot is against the ground point `at` in a shot of
/// objects only: the middle column of its lowest `foot_rows` rows, and its
/// lowest row.
fn pictureFoot(frame: []const u8, at: [2]i32, reach: [4]i32) ?[2]i32 {
    var bottom: ?i32 = null;
    var y = at[1] + @min(reach[3], fir_below);
    while (y >= at[1] + reach[1] and bottom == null) : (y -= 1) {
        var x = at[0] + reach[0];
        while (x <= at[0] + reach[2]) : (x += 1) {
            if (units.drawn(units.rgb(frame, x, y))) {
                bottom = y;
                break;
            }
        }
    }
    const low = bottom orelse return null;
    var sum: i64 = 0;
    var count: i64 = 0;
    y = low;
    while (y > low - foot_rows) : (y -= 1) {
        var x = at[0] + reach[0];
        while (x <= at[0] + reach[2]) : (x += 1) {
            if (!units.drawn(units.rgb(frame, x, y))) continue;
            sum += x - at[0];
            count += 1;
        }
    }
    return .{ @intCast(@divTrunc(sum, count)), low - at[1] };
}

/// The lit ground between an object's picture and its shadow below it: over
/// the columns where the shadow shows under the picture's lowest pixel, the
/// lit pixels between the two (mean and largest), and how many columns.
const Loose = struct { mean: f64, largest: usize, columns: usize };
fn looseShadow(frames: [3][]const u8, at: [2]i32, reach: [4]i32) Loose {
    var sum: usize = 0;
    var largest: usize = 0;
    var columns: usize = 0;
    var x = at[0] + reach[0];
    while (x <= at[0] + reach[2]) : (x += 1) {
        var low: ?i32 = null;
        var y = at[1] + @min(reach[3], fir_below);
        while (y >= at[1] + reach[1]) : (y -= 1) {
            if (units.drawn(units.rgb(frames[2], x, y))) {
                low = y;
                break;
            }
        }
        var row = (low orelse continue) + 1;
        var lit: usize = 0;
        var met = false;
        while (row <= at[1] + reach[3]) : (row += 1) {
            if (units.inInterface(row)) break;
            if (isShadow(frames, x, row)) {
                met = true;
                break;
            }
            lit += 1;
        }
        if (!met) continue;
        sum += lit;
        largest = @max(largest, lit);
        columns += 1;
    }
    return .{ .mean = if (columns == 0) 0 else @as(f64, @floatFromInt(sum)) / @as(f64, @floatFromInt(columns)), .largest = largest, .columns = columns };
}

/// How many pixels of an object's shadow at step k (`frames`, the object at
/// `at`) lie inside `hull`, the hull of its step-0 shadow and zero cross
/// (the object at `from` there), turned with the ground by k quarter turns.
fn inTurnedHull(frames: [3][]const u8, at: [2]i32, reach: [4]i32, hull: []const [2]i64, from: [2]i32, k: usize) usize {
    var inside: usize = 0;
    var y = at[1] + reach[1];
    while (y <= at[1] + reach[3]) : (y += 1) {
        var x = at[0] + reach[0];
        while (x <= at[0] + reach[2]) : (x += 1) {
            if (!isShadow(frames, x, y)) continue;
            const back = turn.unturn(.{ @floatFromInt(x - at[0]), @floatFromInt(y - at[1]) }, k);
            if (inHull(hull, .{ from[0] + @as(i32, @intFromFloat(@round(back[0]))), from[1] + @as(i32, @intFromFloat(@round(back[1]))) })) inside += 1;
        }
    }
    return inside;
}

/// A pixel of an object's picture in a shot of objects only, or next to one
/// (a dark picture pixel reads as the black backdrop).
fn nearPicture(frame: []const u8, x: i32, y: i32) bool {
    var j: i32 = -1;
    while (j <= 1) : (j += 1) {
        var i: i32 = -1;
        while (i <= 1) : (i += 1) if (units.drawn(units.rgb(frame, x + i, y + j))) return true;
    }
    return false;
}

fn isShadow(frames: [3][]const u8, x: i32, y: i32) bool {
    return !units.inInterface(y) and !units.drawn(units.rgb(frames[2], x, y)) and units.shadowed(frames[0], frames[1], x, y);
}

/// An object's shadow around its zero cross `at` (`frames`: with shadows,
/// without, objects only): its pixels on the ground (not under a picture),
/// their darkness, and the lit ground on the ray from `at` towards the
/// shadow's centroid (the sun's direction on the ground) before the ray
/// first meets the shadow, pictures left out.
const Gap = struct { foot: usize, darkness: f64, pixels: usize };
fn footGap(frames: [3][]const u8, at: [2]i32, reach: [4]i32) Gap {
    var pixels: usize = 0;
    var sum = [2]f64{ 0, 0 };
    var darkness: f64 = 0;
    var y = at[1] + reach[1];
    while (y <= at[1] + reach[3]) : (y += 1) {
        var x = at[0] + reach[0];
        while (x <= at[0] + reach[2]) : (x += 1) {
            if (!isShadow(frames, x, y)) continue;
            pixels += 1;
            sum = .{ sum[0] + @as(f64, @floatFromInt(x - at[0])), sum[1] + @as(f64, @floatFromInt(y - at[1])) };
            const a = units.rgb(frames[0], x, y).?;
            const b = units.rgb(frames[1], x, y).?;
            darkness += @as(f64, @floatFromInt(@as(u32, a[0]) + a[1] + a[2])) / @max(1, @as(f64, @floatFromInt(@as(u32, b[0]) + b[1] + b[2])));
        }
    }
    if (pixels == 0) return .{ .foot = 0, .darkness = 0, .pixels = 0 };
    const n: f64 = @floatFromInt(pixels);
    const along = @sqrt(sum[0] * sum[0] + sum[1] * sum[1]) / n;
    var foot: usize = 0;
    if (along >= 1) {
        const d = [2]f64{ sum[0] / n / along, sum[1] / n / along };
        const length: usize = @intCast(@max(-reach[0], -reach[1], reach[2], reach[3]));
        for (0..length) |step| {
            const t: f64 = @floatFromInt(step);
            const x = at[0] + @as(i32, @intFromFloat(@round(t * d[0])));
            const yy = at[1] + @as(i32, @intFromFloat(@round(t * d[1])));
            if (units.inInterface(yy) or units.drawn(units.rgb(frames[2], x, yy))) continue;
            if (isShadow(frames, x, yy)) break;
            foot += 1;
        }
    }
    return .{ .foot = foot, .darkness = darkness / n, .pixels = pixels };
}

/// The convex hull of the zero cross `at` and an object's shadow pixels
/// (Andrew's monotone chain), counter-clockwise on the screen.
fn shadowHull(allocator: std.mem.Allocator, frames: [3][]const u8, at: [2]i32, reach: [4]i32) ![][2]i64 {
    var points: std.ArrayList([2]i64) = .empty;
    try points.append(allocator, .{ at[0], at[1] });
    var y = at[1] + reach[1];
    while (y <= at[1] + reach[3]) : (y += 1) {
        var x = at[0] + reach[0];
        while (x <= at[0] + reach[2]) : (x += 1) if (isShadow(frames, x, y)) try points.append(allocator, .{ x, y });
    }
    std.mem.sort([2]i64, points.items, {}, struct {
        fn less(_: void, a: [2]i64, b: [2]i64) bool {
            return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]);
        }
    }.less);
    const hull = try allocator.alloc([2]i64, 2 * points.items.len);
    var k: usize = 0;
    for (points.items) |p| {
        while (k >= 2 and cross(hull[k - 2], hull[k - 1], p) <= 0) k -= 1;
        hull[k] = p;
        k += 1;
    }
    var i = points.items.len - 1;
    const lower = k + 1;
    while (i > 0) {
        i -= 1;
        const p = points.items[i];
        while (k >= lower and cross(hull[k - 2], hull[k - 1], p) <= 0) k -= 1;
        hull[k] = p;
        k += 1;
    }
    return hull[0..@max(k, 1) - 1];
}

fn cross(o: [2]i64, a: [2]i64, b: [2]i64) i64 {
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
}

fn inHull(hull: []const [2]i64, p: [2]i64) bool {
    if (hull.len < 3) return false;
    for (hull, 0..) |c, j| {
        if (cross(c, hull[(j + 1) % hull.len], p) < 0) return false;
    }
    return true;
}

/// The ground the object's picture hid at step 0 inside its shadow's hull
/// there (the part of its shadow the 2003 sprite leaves out), as step k
/// shows it turned about the object (`to`): how much of it is lit, of all of
/// it the step-k picture leaves in sight.
fn hiddenLit(zero: [3][]const u8, from: [2]i32, hull: []const [2]i64, frames: [3][]const u8, to: [2]i32, k: usize, reach: [4]i32) [2]usize {
    var lit: usize = 0;
    var all: usize = 0;
    var y = to[1] + 2 * reach[1];
    while (y <= to[1] + 2 * reach[3]) : (y += 1) {
        var x = to[0] + 2 * reach[0];
        while (x <= to[0] + 2 * reach[2]) : (x += 1) {
            if (units.inInterface(y) or units.rgb(frames[0], x, y) == null or nearPicture(frames[2], x, y)) continue;
            const back = turn.unturn(.{ @floatFromInt(x - to[0]), @floatFromInt(y - to[1]) }, k);
            const q = [2]i32{ from[0] + @as(i32, @intFromFloat(@round(back[0]))), from[1] + @as(i32, @intFromFloat(@round(back[1]))) };
            if (units.inInterface(q[1]) or !units.drawn(units.rgb(zero[2], q[0], q[1])) or !inHull(hull, .{ q[0], q[1] })) continue;
            all += 1;
            if (!units.shadowed(frames[0], frames[1], x, y)) lit += 1;
        }
    }
    return .{ lit, all };
}

/// The mean brightness of the frame over the sprite's left half against its
/// right half (split at its zero cross's column), the sprite's zero cross at
/// `at`.
fn leftAgainstRight(frame: []const u8, sprite: game_views.Sprite, at: [2]i32) f64 {
    var sums = [2]f64{ 0, 0 };
    var counts = [2]f64{ 0, 0 };
    for (sprite.image.pixels, 0..) |p, i| {
        if (p[3] < 128) continue;
        const sx: i32 = @intCast(i % sprite.image.width);
        const sy: i32 = @intCast(i / sprite.image.width);
        const x = at[0] + sx - sprite.anchor[0];
        const y = at[1] + sy - sprite.anchor[1];
        if (x < 0 or y < 0 or x >= turn.width or y >= turn.height) continue;
        const q = turn.pixel(frame, x, y);
        const side: usize = @intFromBool(sx >= sprite.anchor[0]);
        sums[side] += q[0] + q[1] + q[2];
        counts[side] += 1;
    }
    return (sums[0] / @max(1, counts[0])) / @max(1, sums[1] / @max(1, counts[1]));
}

/// A wire fence that an engineering truck's crew builds while the camera
/// stands turned (the automated review of pull requests 11 and 12). A segment
/// is made, turned and only then placed (Common/MOObject.cpp, `Create`), and
/// the world turns its objects again only when the view changes: the shadow
/// its picture casts was thrown from the map's corner until the next turn. A
/// full circle of turns lays every shadow anew, so the shadow seen right after
/// the build must be the one seen after the circle. The truck is sent off and
/// let go before the shots: a hidden unit's shadow and a selected one's bar
/// stay in the picture.
const built_truck = Placed{ .name = "Opel_Blitz_Engineering", .player = 0, .ring = 250, .eighth = 5, .reach = .{ 0, 0, 0, 0 } };
/// The fence's ends from the map's middle (AI units): five tiles along x, on
/// the grass below road3d's crossroads as step 1 shows it.
const built_line = [2][2]f64{ .{ -310, -90 }, .{ -150, -90 } };
/// Where the truck is sent after the build, and where the click lands that
/// lets it go (the screen at step 1): grass far from the fence.
const built_away = [2]i32{ 760, 250 };
const built_let_go = [2]i32{ 200, 520 };
/// Game time for the truck to drive there.
const away_ms = 15000;
/// USER_ACTION_ENGINEER_BUILD_FENCE (Common/Actions.h).
const build_fence_action = 23;
/// Game time for the crew to walk up and build.
const build_ms = 60000;
/// The fence's pixels and its shadow's lie this far about its line at most.
const built_margin = 60;
/// A wire fence is posts and wire: its picture and the shadow it casts are few
/// pixels. Fewer than these and nothing was built, or nothing is cast; more
/// shadow than these and another thing's shadow lies about the fence (the
/// truck's is 2360 pixels).
const min_built_pixels = 300;
const min_built_shadow = 60;
const max_built_shadow = 1000;
/// The shadow right after the build against the one a circle of turns lays.
const min_built_iou = 0.9;
const show_units = "0x00200003";
const show_terrain = "0x00200004";
const show_shadows = "0x00200005";
const show_ui = "0x0020000b";

test "a fence built at a turned camera step casts its shadow from where it stands" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-fence-cast-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const built_scratch = scratch ++ "-built";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), built_scratch });
    cwd.deleteTree(io, built_scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", turn.mod_name, "data" });
    try writeMod(io, allocator, data, "built.xml", &.{built_truck});

    // Step 1, the truck framed and selected, then the view on the map's middle:
    // the order and its two clicks (the right button gives orders) on the
    // fence's ends as step 1 draws them.
    const truck = ringPoint(built_truck.ring, built_truck.eighth);
    const ends = [2][2]i32{ control.screenAt(built_line[0], 1), control.screenAt(built_line[1], 1) };
    var s: std.ArrayList(u8) = .empty;
    try s.appendSlice(allocator, "g1000:hover=1000x400,g10:set=GamePlay.Remastered=ON,g300:key=COMMA");
    try s.print(allocator, ",g300:camera={d:.0}x{d:.0},g300:drag={d}x{d}x{d}x{d},g500:world=TraceSelection(0)", .{ truck[0] / ai_per_world, truck[1] / ai_per_world, centre[0] - 50, centre[1] - 60, centre[0] + 50, centre[1] + 20 });
    try s.print(allocator, ",g300:camera={d}x{d},g300:msg={d},g300:rclick={d}x{d},g300:rclick={d}x{d},g500:hover={d}x{d}", .{ look[0], look[1], build_fence_action, ends[0][0], ends[0][1], ends[1][0], ends[1][1], turn.cursor_at[0], turn.cursor_at[1] });
    // The scene without units and interface (g2<n>), then without shadows too
    // (g3<n>), then without the ground too (g4<n>): right after the build
    // (n = 01) and after four turns (n = 02).
    const shots = ",g2{s}:shot,g10:msg=" ++ show_shadows ++ ",g3{s}:shot,g10:msg=" ++ show_terrain ++ ",g4{s}:shot,g10:msg=" ++ show_terrain ++ ",g10:msg=" ++ show_shadows;
    try s.print(allocator, ",g{d}:rclick={d}x{d},g{d}:click={d}x{d},g500:hover={d}x{d},g300:msg=" ++ show_ui ++ ",g10:msg=" ++ show_units ++ shots, .{ build_ms, built_away[0], built_away[1], away_ms, built_let_go[0], built_let_go[1], turn.cursor_at[0], turn.cursor_at[1], "01", "01", "01" });
    try s.appendSlice(allocator, ",g300:key=COMMA,g300:key=COMMA,g300:key=COMMA,g300:key=COMMA");
    try s.print(allocator, shots ++ ",g300:exit", .{ "02", "02", "02" });
    const env = [_][2][]const u8{.{ "BK_AI_TRACE", "1" }};
    const run = try control.runScheduleWith(io, allocator, game, root, turn.mod_name, "built", "built.xml", s.items, with_shadows, .{ .env = &env, .timeout_s = 300 });

    const selections = try control.parseSelections(allocator, run.log);
    const orders = try control.lines(allocator, run.log, "BK_AI_TRACE: client fence END tiles ");
    if (selections.len != 1 or selections[0].places.len != 1 or orders.len != 1) {
        std.debug.print("{d} selections, {d} fence orders: the truck was not selected or the fence's line refused; the Game's output is in {s}\n", .{ selections.len, orders.len, run.log_path });
        return error.MissingTrace;
    }

    const box = [4]i32{
        @max(0, @min(ends[0][0], ends[1][0]) - built_margin),
        @max(turn.clear_rows[0], @min(ends[0][1], ends[1][1]) - built_margin),
        @min(turn.width, @max(ends[0][0], ends[1][0]) + built_margin),
        @min(turn.clear_rows[1], @max(ends[0][1], ends[1][1]) + built_margin),
    };
    const cells: usize = @intCast((box[2] - box[0]) * (box[3] - box[1]));
    var masks: [2][]bool = undefined;
    var built: [2]usize = .{ 0, 0 };
    var shaded: [2]usize = .{ 0, 0 };
    for (0..2) |n| {
        const tag = if (n == 0) "01" else "02";
        const name = if (n == 0) "built" else "circle";
        const with = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g2{s}", .{tag}), root, try std.fmt.allocPrint(allocator, "{s}-shadows", .{name}));
        const lit = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g3{s}", .{tag}), root, try std.fmt.allocPrint(allocator, "{s}-lit", .{name}));
        const alone = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g4{s}", .{tag}), root, try std.fmt.allocPrint(allocator, "{s}-alone", .{name}));
        masks[n] = try allocator.alloc(bool, cells);
        var i: usize = 0;
        var y = box[1];
        while (y < box[3]) : (y += 1) {
            var x = box[0];
            while (x < box[2]) : ({
                x += 1;
                i += 1;
            }) {
                const o = turn.pixel(alone, x, y);
                if (@max(o[0], o[1], o[2]) > 24) built[n] += 1;
                const a = turn.pixel(with, x, y);
                const b = turn.pixel(lit, x, y);
                const under = (b[0] + b[1] + b[2]) / 3;
                masks[n][i] = under >= 48 and (a[0] + a[1] + a[2]) / 3 < 0.8 * under;
                if (masks[n][i]) shaded[n] += 1;
            }
        }
    }
    var both: usize = 0;
    for (masks[0], masks[1]) |a, b| {
        if (a and b) both += 1;
    }
    const iou = if (shaded[0] + shaded[1] == both) 0 else @as(f64, @floatFromInt(both)) / @as(f64, @floatFromInt(shaded[0] + shaded[1] - both));
    const report = try std.fmt.allocPrint(allocator, "the order: {s}\nbox {d},{d} to {d},{d}\nright after the build: fence pixels {d}, shadow pixels {d}\nafter a circle of turns: fence pixels {d}, shadow pixels {d}\nshadow pixels in both {d}, IoU {d:.3}\n", .{ orders[0], box[0], box[1], box[2], box[3], built[0], shaded[0], built[1], shaded[1], both, iou });
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report });
    std.debug.print("{s}", .{report});
    if (built[0] < min_built_pixels or built[1] < min_built_pixels or shaded[1] < min_built_shadow or shaded[1] > max_built_shadow or iou < min_built_iou) {
        std.debug.print("the fence was not built, another shadow lies about it, or its shadow right after the build is not the one a turn lays; the frames and the log are in {s}\n", .{root});
        return error.DrawnWrong;
    }
}

/// mod.xml and maps/<map_name> with `objects`, written from road3d.xml.
fn writeMod(io: std.Io, allocator: std.mem.Allocator, data: []const u8, map_name: []const u8, objects: []const Placed) !void {
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, try std.fs.path.join(allocator, &.{ data, "maps" }));
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "mod.xml" }),
        .data = "<?xml version=\"1.0\"?>\r\n<base>\r\n\t<MODName>Camera turn sun test</MODName>\r\n\t<MODVersion>1.0</MODVersion>\r\n</base>\r\n",
    });
    const map = try cwd.readFileAlloc(io, "Data/Maps/road3d.xml", allocator, .limited(4 << 20));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, map, "<Objects/>"));
    var items: std.ArrayList(u8) = .empty;
    try items.appendSlice(allocator, "<Objects>");
    for (objects, 1..) |object, link| {
        const at = if (object.screen) |s| screenPoint(s) else ringPoint(object.ring, object.eighth);
        // Units face along the ring, as in camera-turn-units-game-reads-it;
        // a squad's FrameIndex is its formation (0), a unit's and a static
        // object's unused.
        const unit = object.player >= 0;
        const infantry = std.mem.eql(u8, object.name, "German_sniper");
        try items.print(allocator, "<item Direction=\"{d}\" Player=\"{d}\" ScriptID=\"-1\" HP=\"1\" FrameIndex=\"{d}\"><Name>{s}</Name>" ++
            "<Position x=\"{d:.0}\" y=\"{d:.0}\" z=\"0\"/><Link LinkID=\"{d}\" Intention=\"0\" LinkWith=\"0\"/></item>", .{ if (unit) object.eighth * 8192 else 0, object.player, if (object.frame) |f| @as(i64, f) else @as(i64, if (infantry) 0 else -1), object.name, at[0], at[1], link });
    }
    try items.appendSlice(allocator, "</Objects>");
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "maps", map_name }),
        .data = try std.mem.replaceOwned(u8, allocator, map, "<Objects/>", items.items),
    });
}

/// A ring point in AI units around the AI point under the screen centre.
fn ringPoint(radius: f64, eighth: u32) [2]f64 {
    const middle = @as(f64, @floatFromInt(look[0])) * ai_per_world;
    const angle = @as(f64, @floatFromInt(eighth)) * std.math.pi / 4.0;
    return .{ middle + radius * @cos(angle), middle + radius * @sin(angle) };
}

/// The AI point the 2003 camera shows at a screen offset from the middle
/// (`screenOf` the other way).
fn screenPoint(offset: [2]i32) [2]f64 {
    const middle = @as(f64, @floatFromInt(look[0])) * ai_per_world;
    const x: f64 = @floatFromInt(offset[0]);
    const y: f64 = @floatFromInt(offset[1]);
    return .{ middle + x + 2 * y, middle + x - 2 * y };
}

/// Where the 2003 camera puts a ring point at step 0 (AI x half a pixel right
/// and a quarter down, AI y half right and a quarter up).
fn screenOf(radius: f64, eighth: u32) [2]i32 {
    const middle = @as(f64, @floatFromInt(look[0])) * ai_per_world;
    const at = ringPoint(radius, eighth);
    const dx = at[0] - middle;
    const dy = at[1] - middle;
    return .{ centre[0] + @as(i32, @intFromFloat(@round((dx + dy) / 2))), centre[1] + @as(i32, @intFromFloat(@round((dx - dy) / 4))) };
}

test "a quarter turn takes the ring onto itself, two eighths on" {
    try testing.expectEqual(turn.turnScreen(screenOf(ring, 0), 1), screenOf(ring, 2));
    try testing.expectEqual(turn.turnScreen(screenOf(400, 6), 1), screenOf(400, 0));
}
