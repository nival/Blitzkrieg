//! An engineering truck repairs a damaged bridge at every camera step (M006
//! round 2, docs/superpowers/specs/2026-10-26-camera-turn-design.md). The
//! maintainer's hand test: with the map turned, the repair truck did not find
//! the bridge.
//!
//! A map written from road3d.xml holds four bridges, one of each shipped kind
//! with both variants (the wooden little, asphalt, railway and wooden heavy
//! bridge, along x and y), laid as the Map Editor lays them (a begin span, line
//! spans, an end span; NMapGeometry::PlanBridge), each with an Opel Blitz
//! engineering truck of player 0 beside it. The bridges are damaged in play
//! (the map's script, DamageObject on the begin span, 0.6 of its HP). The real
//! Game is driven by BK_AUTO_UI; at step k the truck of bridge k is framed, the
//! view centred on bridge k and:
//!
//! - every point of a grid over the view where the shot shows something and
//!   the cursor picks the bridge must offer the repair (`pick=`, the order
//!   DetermineBestAutoAction gives the cursor there, CWorldClient::TracePick);
//! - a right click on the bridge's middle must order the repair (BK_AI_TRACE),
//!   and the bridge's HP must rise (BK_SPAN_TRACE).
//!
//! Run twice: Remastered on, bridge k ordered at step k; Remastered off, the
//! turn key pressed (it must do nothing), every bridge at step 0.
//!
//! The Game runs from zig-out/local-test/camera-turn/bridge with every user
//! path redirected; frames, logs and scores.txt stay there. BK_VIEWS_GAME names
//! the installed Game; `zig build camera-turn-bridge-game-reads-it` sets it.
//!
//! The file's other test, `zig build camera-turn-bridge-deck-game-reads-it`
//! (the maintainer's screenshots of 2026-12-05, the first USSR mission): the
//! real mission's bridge, a begin, a line and an end span of the winter
//! asphalt bridge, at the four camera steps and back at step 0. With the
//! ground switched off no pixel of nine lines along the deck may be empty
//! (the turned spans left the river showing between the slabs, and at step 3
//! the begin span kept its own pictures, lying across), and no shadow may
//! leave less than a half-dark one does (the girders' shadows were black once
//! the bridge had turned, and stayed black back at step 0). The game is then
//! saved back at step 0, loaded in a second run and turned once: the bridge
//! must still stand on its lines (a span read from a save of the unturned
//! view knew neither its place nor which span it was, and the bridge left its
//! river at the first turn). Frames and scores.txt in
//! zig-out/local-test/camera-turn/bridge-deck.
const std = @import("std");
const turn = @import("camera_turn_game_reads_it.zig");
const control = @import("camera_turn_control_game_reads_it.zig");
const game_views = @import("building_views_game_reads_it.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/camera-turn/bridge";
const mod_name = "camera_turn_bridge";
const objects_only = "shadows,effects,terrain,noise,warfog,border,haze,grid";
const ai_per_world = std.math.sqrt2;

/// A bridge of the map: its objects.xml name, whether it runs along x, its
/// line span's length (world units: Length * 16, as the Map Editor plans it),
/// how many line spans and its HP.
const Bridge = struct { name: []const u8, along_x: bool, line: f64, lines: usize, hp: f64 };
const bridges = [_]Bridge{
    .{ .name = "WoodenLittle_01", .along_x = true, .line = 32, .lines = 3, .hp = 250 },
    .{ .name = "AsphaltBridge_02", .along_x = false, .line = 64, .lines = 1, .hp = 1500 },
    .{ .name = "RailwayBridge_Little_01", .along_x = true, .line = 128, .lines = 0, .hp = 1500 },
    .{ .name = "WoodenBig_Heavy_02", .along_x = false, .line = 96, .lines = 1, .hp = 500 },
};
/// Each bridge's begin span (AI offsets from the map's middle), one in each
/// quarter, and its truck's offset from there.
const begins = [_][2]f64{ .{ -300, -300 }, .{ 300, -300 }, .{ 300, 300 }, .{ -300, 300 } };
const truck_at = [2]f64{ -250, -250 };
const script_base = 100;
/// The repair (USER_ACTION_ENGINEER_REPAIR_BUILDING, Common/Actions.h).
const repair_action = 25;
/// The pick grid: n x n points `pitch` pixels apart around the screen's centre.
const grid_n = 41;
const grid_pitch = 10;
const grid_origin = [2]i32{ turn.centre[0] - 200, turn.centre[1] - 200 };

/// Floors: every grid point on the drawn bridge that picks it offers the
/// repair (before the fix the girders, left at the HP they were made with,
/// offered none: up to 17 % of them); enough of them to count (the wooden
/// little bridge shows 113 at step 0); the HP a repair
/// adds in the time given (0.4 to 0.53 and more in the first runs).
const min_offered = 1.0;
const min_points = 100;
const min_rise = 0.1;

/// The AI point of the bridge's span j (0 begin, lines, last end).
fn spanAt(i: usize, j: usize) [2]f64 {
    const b = bridges[i];
    const along = if (j == 0) 0 else if (j == b.lines + 1) @as(f64, @floatFromInt(b.lines)) * b.line * ai_per_world else (@as(f64, @floatFromInt(j - 1)) + 0.5) * b.line * ai_per_world;
    const p = [2]f64{ control.middle + begins[i][0], control.middle + begins[i][1] };
    return if (b.along_x) .{ p[0] + along, p[1] } else .{ p[0], p[1] + along };
}

/// The world point (`camera=`) of the bridge's middle.
fn middleOf(i: usize) [2]f64 {
    const a = spanAt(i, 0);
    const b = spanAt(i, bridges[i].lines + 1);
    return .{ (a[0] + b[0]) / 2 / ai_per_world, (a[1] + b[1]) / 2 / ai_per_world };
}

/// The schedule of one run: bridge i is ordered at steps[i].
fn schedule(allocator: std.mem.Allocator, remastered: []const u8, steps: []const usize) ![]const u8 {
    var s: std.ArrayList(u8) = .empty;
    try s.print(allocator, "g1000:hover=1000x400,g10:set=GamePlay.Remastered={s},g10:lua=Damage(),g500:world=TraceSpans(0)", .{remastered});
    var at: usize = 0;
    for (steps, 0..) |k, i| {
        while (at != k) : (at = (at + 1) % 4) try s.appendSlice(allocator, ",g300:key=COMMA");
        // Remastered off: the key is pressed and must do nothing.
        if (k == 0 and i != 0) try s.appendSlice(allocator, ",g300:key=.");
        const truck = [2]f64{ (control.middle + begins[i][0] + truck_at[0]) / ai_per_world, (control.middle + begins[i][1] + truck_at[1]) / ai_per_world };
        try s.print(allocator, ",g10:camera={d:.0}x{d:.0},g300:drag={d}x{d}x{d}x{d},g500:world=TraceSelection(0),g1000:hover=512x200", .{ truck[0], truck[1], turn.centre[0] - 50, turn.centre[1] - 60, turn.centre[0] + 50, turn.centre[1] + 20 });
        const m = middleOf(i);
        try s.print(allocator, ",g10:camera={d:.0}x{d:.0},g300:anchor,g{d}:shot", .{ m[0], m[1], 800 + i });
        try s.print(allocator, ",g10:pick={d}x{d}x{d}x{d},g300:hover=512x200", .{ grid_origin[0], grid_origin[1], grid_pitch, grid_n });
        try s.print(allocator, ",g300:rclick={d}x{d},g500:hover=512x200", .{ turn.centre[0], turn.centre[1] });
    }
    try s.appendSlice(allocator, ",g30000:world=TraceSpans(0),g300:exit");
    return s.items;
}

test "a repair truck repairs a damaged bridge clicked at every camera step" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-bridge-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" });
    try cwd.createDirPath(io, try std.fs.path.join(allocator, &.{ data, "maps" }));
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "mod.xml" }),
        .data = "<?xml version=\"1.0\"?>\r\n<base>\r\n\t<MODName>Camera turn bridge test</MODName>\r\n\t<MODVersion>1.0</MODVersion>\r\n</base>\r\n",
    });
    try writeMap(io, allocator, data);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    const env = [_][2][]const u8{.{ "BK_AI_TRACE", "1" }};
    const runs = [_]struct { name: []const u8, remastered: []const u8, steps: [4]usize }{
        .{ .name = "on", .remastered = "ON", .steps = .{ 0, 1, 2, 3 } },
        .{ .name = "off", .remastered = "OFF", .steps = .{ 0, 0, 0, 0 } },
    };
    for (runs) |r| {
        const run = try control.runScheduleWith(io, allocator, game, root, mod_name, r.name, "bridge.xml", try schedule(allocator, r.remastered, &r.steps), objects_only, .{ .env = &env });
        const picks = try control.lines(allocator, run.log, "BK_PICK_TRACE: ");
        const orders = try control.lines(allocator, run.log, "BK_AI_TRACE: order click at ");
        const anchors = try control.parseAnchors(allocator, run.log);
        const hp = try spanHp(allocator, run.log);
        if (picks.len != bridges.len * grid_n * grid_n or orders.len != bridges.len or anchors.len != bridges.len or hp.len != 2) {
            std.debug.print("{s}: {d} picks, {d} orders, {d} anchors, {d} span traces; the Game's output is in {s}\n", .{ r.name, picks.len, orders.len, anchors.len, hp.len, run.log_path });
            return error.MissingTrace;
        }
        try report.print(allocator, "Remastered {s}: bridge, step: grid points on the drawn bridge offering the repair / picking it; the order at the middle; HP before -> after\n", .{r.remastered});
        for (bridges, 0..) |b, i| {
            const frame = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g{d}", .{800 + i}), root, try std.fmt.allocPrint(allocator, "{s}-{d}", .{ r.name, i }));
            var picking: usize = 0;
            var offered: usize = 0;
            for (picks[i * grid_n * grid_n ..][0 .. grid_n * grid_n], 0..) |line, p| {
                const x = grid_origin[0] + @as(i32, @intCast(p % grid_n)) * grid_pitch;
                const y = grid_origin[1] + @as(i32, @intCast(p / grid_n)) * grid_pitch;
                if (y < turn.clear_rows[0] or y >= turn.clear_rows[1]) continue;
                const px = turn.pixel(frame, x, y);
                if (@max(px[0], px[1], px[2]) <= 24) continue;
                // The first thing picked, which the cursor takes.
                const first = std.mem.indexOfScalar(u8, line, '"') orelse continue;
                if (!std.mem.startsWith(u8, line[first + 1 ..], b.name)) continue;
                picking += 1;
                if (actionOf(line) == repair_action) offered += 1;
            }
            const fraction = if (picking == 0) 0 else @as(f64, @floatFromInt(offered)) / @as(f64, @floatFromInt(picking));
            const ordered = std.mem.indexOf(u8, orders[i], std.fmt.comptimePrint("action {d} ", .{repair_action})) != null;
            const before = hp[0][i];
            const after = hp[1][i];
            try report.print(allocator, "{s}, {d}: {d} / {d} ({d:.3}); {s}; {d:.3} -> {d:.3}\n", .{ b.name, anchors[i].step, offered, picking, fraction, orders[i], before, after });
            if (anchors[i].step != r.steps[i] or picking < min_points or fraction < min_offered or !ordered or after < before + min_rise) failed = true;
        }
    }

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a bridge was not repaired at a camera step; the frames and logs are in {s}\n", .{ report.items, root });
        return error.BridgeNotRepaired;
    }
}

/// The bridge of the first USSR mission (Data/Maps/USSR/Finland/intro_ussr.bzm,
/// the maintainer's screenshots of 2026-12-05: "The bridge is not correct"):
/// the winter asphalt bridge along x, a begin, a line and an end span laid
/// edge to edge (their AI points).
const deck_map = "ussr\\finland\\intro_ussr.bzm";
const deck_spans = [3][2]f64{ .{ 2655.9, 3232 }, .{ 2735, 3232 }, .{ 2815, 3232 } };
const deck_scratch = "zig-out/local-test/camera-turn/bridge-deck";
/// The Game's show messages (GameTT/iMission.h); each toggles a pass.
const show_units = "0x00200003";
const show_terrain = "0x00200004";
const show_shadows = "0x00200005";
const show_ui = "0x0020000b";
/// Where shadows are measured: 560 x 420 pixels about the view's middle.
const deck_box = [4]i32{ 232, 174, 792, 594 };
/// A shadow leaves half of what it lies on, two over each other a quarter; a
/// pixel left with less than this share of a ground that is not dark itself
/// is black. Before the fix 529, 729 and 1566 such pixels at steps 1 to 3 and
/// 298 back at step 0 (the girders' shadows at full opacity); 0, 0, 3 and 1
/// after it.
const black_share = 0.15;
const lit_floor = 48.0;
const max_black = 30;
/// Shadows are on in the shot that is measured: 2227 to 5761 shaded pixels.
const min_shaded = 500;
/// The deck's lines: along the bridge from this far (AI units) inside the
/// begin span to as far inside the end span (further in, the spans' pictures
/// fade into the banks), at these offsets across it (the slab reaches 128 to
/// each side). With the ground off every pixel of them is the deck's or of a
/// thing in front of it; a pixel as dark as the empty view counts as not
/// drawn, which one of a bare tree's twigs before the deck is too. Before the
/// fix 45 at step 1 (the river between the slabs) and 231 at step 3 (the
/// begin span's own pictures lying across); 1, 0, 1, 0 and 1 after it. After
/// the save was loaded and the view turned once: 1603 of 1805 before the fix,
/// 0 after it.
const deck_inside = 120.0;
const deck_across = [_]f64{ -60, -45, -30, -15, 0, 15, 30, 45, 60 };
const max_undrawn = 4;
/// MAIN_COMMAND_SAVE and MAIN_COMMAND_LOAD (Main/iMainClassIDs.h).
const save_command = "268501012";
const load_command = "268501013";

/// The pixels of the deck's lines in a shot taken with the ground off at
/// camera step `step`, the view's middle on the AI point `look_ai`, and how
/// many of them are not drawn. One AI unit at a time (half a pixel), each
/// pixel once.
fn deckLines(frame: []const u8, look_ai: [2]f64, step: usize) [2]usize {
    var on_lines: usize = 0;
    var undrawn: usize = 0;
    for (deck_across) |across| {
        var last = [2]i32{ -1, -1 };
        var along = deck_spans[0][0] - deck_inside;
        while (along <= deck_spans[2][0] + deck_inside) : (along += 1) {
            const at = control.screenAt(.{ along - look_ai[0], deck_spans[1][1] + across - look_ai[1] }, step);
            if (at[0] == last[0] and at[1] == last[1]) continue;
            last = at;
            on_lines += 1;
            const p = turn.pixel(frame, at[0], at[1]);
            if (@max(p[0], p[1], p[2]) <= 24) undrawn += 1;
        }
    }
    return .{ on_lines, undrawn };
}

test "the first mission's bridge is whole at every camera step, its shadows half dark" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build camera-turn-bridge-deck-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), deck_scratch });
    cwd.deleteTree(io, deck_scratch) catch {};
    try cwd.createDirPath(io, try std.fs.path.join(allocator, &.{ root, "mods" }));

    // The view's middle on the line span's point, in whole world units as
    // `camera=` takes them, and the AI point that is.
    const look = [2]f64{ @round(deck_spans[1][0] / ai_per_world), @round(deck_spans[1][1] / ai_per_world) };
    const look_ai = [2]f64{ look[0] * ai_per_world, look[1] * ai_per_world };
    // Steps 0 to 3 and, after a fourth turn, step 0 again: a shadow kept the
    // opacity a turn gave it. At each: the scene without units (g20<k>), then
    // without shadows too (g30<k>), then without the ground too (g40<k>).
    var s: std.ArrayList(u8) = .empty;
    try s.appendSlice(allocator, "g800:hover=1000x400,g10:set=GamePlay.Remastered=ON,g10:msg=" ++ show_ui);
    for (0..5) |k| {
        if (k != 0) try s.appendSlice(allocator, ",g10:key=COMMA");
        try s.print(allocator, ",g10:camera={d:.0}x{d:.0},g10:msg=" ++ show_units ++ ",g20{d}:shot,g10:msg=" ++ show_shadows ++ ",g30{d}:shot,g10:msg=" ++ show_terrain ++ ",g40{d}:shot", .{ look[0], look[1], k, k, k });
        try s.appendSlice(allocator, ",g10:msg=" ++ show_terrain ++ ",g10:msg=" ++ show_shadows ++ ",g10:msg=" ++ show_units);
    }
    // Saved back at step 0, where a span's save holds nothing of the turn.
    try s.appendSlice(allocator, ",g10:cmdc=" ++ save_command ++ "=deck.sav;0,t1500:exit");
    const run = try control.runScheduleWith(io, allocator, game, root, "", "deck", deck_map, s.items, "", .{ .mod = false });
    // Loaded (the Game stands paused then, the word over the bridge: SPACE lets
    // it run) and turned once: the bridge alone at step 0 (t500) and step 1 (t501).
    const load_schedule = try std.fmt.allocPrint(allocator, "g500:set=GamePlay.Remastered=ON,60:cmdc=" ++ load_command ++ "=deck.sav,t3000:key=SPACE,t300:camera={d:.0}x{d:.0},t10:msg=" ++ show_ui ++ ",t10:msg=" ++ show_units ++ ",t10:msg=" ++ show_shadows ++ ",t10:msg=" ++ show_terrain ++
        ",t500:shot,t10:key=COMMA,t300:camera={d:.0}x{d:.0},t501:shot,t10:exit", .{ look[0], look[1], look[0], look[1] });
    const loaded = try control.runScheduleWith(io, allocator, game, root, "", "load", "", load_schedule, "", .{ .mod = false, .user = "deck" });

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "step: shaded pixels, black ones among them; pixels of the deck's lines, not drawn among them\n");
    for (0..5) |k| {
        const step = k % 4;
        const shaded = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g20{d}", .{k}), root, try std.fmt.allocPrint(allocator, "deck-{d}-shadows", .{k}));
        const lit = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g30{d}", .{k}), root, try std.fmt.allocPrint(allocator, "deck-{d}-lit", .{k}));
        const alone = try control.readShot(io, allocator, run.user, try std.fmt.allocPrint(allocator, "g40{d}", .{k}), root, try std.fmt.allocPrint(allocator, "deck-{d}-alone", .{k}));
        var in_shade: usize = 0;
        var black: usize = 0;
        var y = deck_box[1];
        while (y < deck_box[3]) : (y += 1) {
            var x = deck_box[0];
            while (x < deck_box[2]) : (x += 1) {
                const a = turn.pixel(shaded, x, y);
                const b = turn.pixel(lit, x, y);
                const under = (b[0] + b[1] + b[2]) / 3;
                const left = (a[0] + a[1] + a[2]) / 3;
                if (under < lit_floor) continue;
                if (left < 0.8 * under) in_shade += 1;
                if (left < black_share * under) black += 1;
            }
        }
        const lines = deckLines(alone, look_ai, step);
        try report.print(allocator, "{d}{s}: {d}, {d}; {d}, {d}\n", .{ step, if (k == 4) " again" else "", in_shade, black, lines[0], lines[1] });
        if (in_shade < min_shaded or black > max_black or lines[1] > max_undrawn) failed = true;
    }
    for (0..2) |k| {
        const alone = try control.readShot(io, allocator, loaded.user, try std.fmt.allocPrint(allocator, "t50{d}", .{k}), root, try std.fmt.allocPrint(allocator, "loaded-{d}-alone", .{k}));
        const lines = deckLines(alone, look_ai, k);
        try report.print(allocator, "{d} after the save was loaded: {d}, {d}\n", .{ k, lines[0], lines[1] });
        if (lines[1] > max_undrawn) failed = true;
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    std.debug.print("{s}", .{report.items});
    if (failed) {
        std.debug.print("the bridge shows the ground between its slabs or a black shadow; the frames and the log are in {s}\n", .{root});
        return error.BridgeDeck;
    }
}

/// The cursor's order in a pick line: "<x>,<y>: action <n>: ...".
fn actionOf(line: []const u8) i32 {
    const at = std.mem.indexOf(u8, line, "action ") orelse return -1;
    var end = at + "action ".len;
    while (end < line.len and std.ascii.isDigit(line[end])) end += 1;
    return std.fmt.parseInt(i32, line[at + "action ".len .. end], 10) catch -1;
}

/// Each TraceSpans: the HP of each bridge's begin span (the bridge gives all
/// its spans the same HP), found by its place.
fn spanHp(allocator: std.mem.Allocator, log: []const u8) ![]const [bridges.len]f64 {
    var out: std.ArrayList([bridges.len]f64) = .empty;
    var it = std.mem.tokenizeAny(u8, log, "\r\n");
    var current: ?[bridges.len]f64 = null;
    while (it.next()) |line| {
        if (std.mem.indexOf(u8, line, "Got command: TraceSpans") != null) {
            if (current) |c| try out.append(allocator, c);
            current = @splat(-1);
            continue;
        }
        const at = std.mem.indexOf(u8, line, "BK_SPAN_TRACE: ") orelse continue;
        var parts = std.mem.tokenizeAny(u8, line[at..], " ,");
        _ = parts.next();
        _ = parts.next();
        _ = parts.next();
        const x = try std.fmt.parseFloat(f64, parts.next().?);
        const y = try std.fmt.parseFloat(f64, parts.next().?);
        _ = parts.next();
        const value = try std.fmt.parseFloat(f64, parts.next().?);
        for (0..bridges.len) |i| {
            const p = spanAt(i, 0);
            if (@abs(x - p[0] / ai_per_world) < 1 and @abs(y - p[1] / ai_per_world) < 1) current.?[i] = value;
        }
    }
    if (current) |c| try out.append(allocator, c);
    return out.items;
}

/// bridge.xml from road3d.xml (the spans, their bridges and the trucks) and
/// bridge.lua, whose Damage() the schedule calls.
fn writeMap(io: std.Io, allocator: std.mem.Allocator, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    const map = try cwd.readFileAlloc(io, "Data/Maps/road3d.xml", allocator, .limited(4 << 20));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, map, "<Bridges/>"));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, map, "<Scripts></Scripts>"));
    var items: std.ArrayList(u8) = .empty;
    var list: std.ArrayList(u8) = .empty;
    var lua: std.ArrayList(u8) = .empty;
    try list.appendSlice(allocator, "<Bridges>");
    try lua.appendSlice(allocator, "function Damage()\r\n");
    var link: u32 = 1;
    for (bridges, 0..) |b, i| {
        try list.appendSlice(allocator, "<item><data>");
        for (0..b.lines + 2) |j| {
            var p = spanAt(i, j);
            // As PlanBridge: the begin a tenth back along x, the end a tenth on along y.
            if (j == 0 and b.along_x) p[0] -= 0.1;
            if (j == b.lines + 1 and !b.along_x) p[1] += 0.1;
            const frame: u32 = if (j == 0) 1 else if (j == b.lines + 1) 4 else 2;
            const script: i64 = if (j == 0) script_base + @as(i64, @intCast(i)) else -1;
            try items.print(allocator, "<item Direction=\"0\" Player=\"-1\" ScriptID=\"{d}\" HP=\"1\" FrameIndex=\"{d}\"><Name>{s}</Name>" ++
                "<Position x=\"{d:.1}\" y=\"{d:.1}\" z=\"0\"/><Link LinkID=\"{d}\" Intention=\"0\" LinkWith=\"0\"/></item>", .{ script, frame, b.name, p[0], p[1], link });
            try list.print(allocator, "<item data=\"{d}\"/>", .{link});
            link += 1;
        }
        try list.appendSlice(allocator, "</data></item>");
        // DamageObject names the begin span; the bridge gives its other spans the same HP.
        try lua.print(allocator, "\tDamageObject({d}, {d:.0});\r\n", .{ script_base + i, b.hp * 0.6 });
        try control.item(allocator, &items, "Opel_Blitz_Engineering", .{ begins[i][0] + truck_at[0], begins[i][1] + truck_at[1] }, 0, 0, 0, &link);
    }
    try list.appendSlice(allocator, "</Bridges>");
    try lua.appendSlice(allocator, "end\r\n");
    const with_bridges = try std.mem.replaceOwned(u8, allocator, map, "<Bridges/>", list.items);
    const scripted = try std.mem.replaceOwned(u8, allocator, with_bridges, "<Scripts></Scripts>", "<Scripts>maps\\bridge</Scripts>");
    try control.writeMap(io, allocator, data, "bridge.xml", scripted, items.items);
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ data, "maps", "bridge.lua" }), .data = lua.items });
}
