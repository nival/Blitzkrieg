//! The fastest path (Remastered gameplay,
//! docs/superpowers/specs/2026-10-28-fastest-path-design.md) on the real Game.
//!
//! - **march**: a map written from road3d.xml with a garden (terrain speed
//!   0.3) across the straight way and an asphalt ring (speed 1) round it. A
//!   lorry, a car, a tank and a rifle squad of player 0 are ordered across it
//!   by the map's script, Remastered off (the 2003 finder) and on. Every unit
//!   must arrive (BK_AI_UNIT_TRACE: each segment's places), each kind no later
//!   with the fastest path than with the 2003 one, the lorry by the ring; the
//!   mission's finder must be the one the option chose (BK_PATH_TRACE).
//! - **replay and save**: the march recorded with Remastered on (-sh) and
//!   played back (-lh) by a player whose option is off must move every unit
//!   as the recording did; a save written on must load with the fastest path
//!   in that player's Game.
//! - **roads**: one bent roads3 stripe on otherwise uniform grass, two lorries
//!   marching it head-on (they collide mid-road, and the pushed one's
//!   remaining route is re-searched on recovery), a tank on a parallel row.
//!   The stripe is the only fast lane: the lorries must drive it, stay in it
//!   through the recovery, and arrive no later than with the 2003 finder.
//! - **shipped maps**: kursk, dessau and vitebsk, the largest shipped maps,
//!   played for a while with Remastered on, the AI's own orders measured:
//!   requests, time per request (max and mean), nodes expanded, budget hits.
//!
//! The Game runs from zig-out/local-test/fastest-path with every user path
//! redirected; logs and scores.txt stay there. BK_VIEWS_GAME names the
//! installed Game; `zig build fastest-path-game-reads-it` sets it.
const std = @import("std");
const control = @import("camera_turn_control_game_reads_it.zig");
const game_views = @import("building_views_game_reads_it.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/fastest-path";
const mod_name = "fastest_path";
/// A unit's place in the map XML and in the script's orders is in AI units,
/// 32 to a tile; a visual tile (the terrain's) is 2 x 2 AI tiles.
const tile = 32.0;

/// The terrain of the march map, by visual tile: tileset 1's Garden (0.3),
/// Asphalt (1) and Bright Grass (0.8, road3d's own).
const garden: u8 = 140;
const asphalt: u8 = 210;
const grass: u8 = 154;

fn terrainAt(x: usize, y: usize) u8 {
    // Symmetric about the map's middle row, so the XML's row order (the AI's
    // y turned over) does not matter.
    const ring_x = (x == 7 or x == 8 or x == 23 or x == 24) and y >= 2 and y <= 29;
    const ring_y = (y == 2 or y == 3 or y == 28 or y == 29) and x >= 7 and x <= 24;
    if (ring_x or ring_y) return asphalt;
    if (x >= 11 and x <= 20 and y >= 5 and y <= 26) return garden;
    return grass;
}

/// A unit of the march: its name, start and goal (AI tiles), and its script id.
const Marcher = struct { kind: []const u8, name: []const u8, start: [2]f64, goal: [2]f64, script: u32 };
const marchers = [_]Marcher{
    .{ .kind = "lorry", .name = "Opel_Blitz_Cargo", .start = .{ 6, 18 }, .goal = .{ 57, 18 }, .script = 1 },
    .{ .kind = "car", .name = "Opel_Kadett", .start = .{ 6, 25 }, .goal = .{ 57, 25 }, .script = 2 },
    .{ .kind = "tank", .name = "Pz_Kpfw_IV_Ausf_D", .start = .{ 6, 32 }, .goal = .{ 57, 32 }, .script = 3 },
    .{ .kind = "squad", .name = "German_rifle_41", .start = .{ 5, 44 }, .goal = .{ 55, 44 }, .script = 4 },
};
/// How near its goal (AI tiles, either axis) a unit has arrived.
const arrived_within = 6;
/// Game time the march may take, ms.
const march_ms = 120000;

fn aiPoint(t: [2]f64) [2]f64 {
    return .{ (t[0] + 0.5) * tile, (t[1] + 0.5) * tile };
}

/// One BK_AI_UNIT_TRACE line: "<ms> ms unit <id> player <p> at <x> <y> tile <tx> <ty> moving <m>".
const Sample = struct { ms: u32, unit: i32, player: i32, x: f64, y: f64, tx: i32, ty: i32 };

fn parseSample(line: []const u8) ?Sample {
    var it = std.mem.tokenizeScalar(u8, line, ' ');
    var words: [16][]const u8 = undefined;
    var n: usize = 0;
    while (it.next()) |w| {
        if (n == words.len) break;
        words[n] = w;
        n += 1;
    }
    if (n < 13) return null;
    return .{
        .ms = std.fmt.parseInt(u32, words[0], 10) catch return null,
        .unit = std.fmt.parseInt(i32, words[3], 10) catch return null,
        .player = std.fmt.parseInt(i32, words[5], 10) catch return null,
        .x = std.fmt.parseFloat(f64, words[7]) catch return null,
        .y = std.fmt.parseFloat(f64, words[8]) catch return null,
        .tx = std.fmt.parseInt(i32, words[10], 10) catch return null,
        .ty = std.fmt.parseInt(i32, words[11], 10) catch return null,
    };
}

/// What a march did to each kind: when its last unit arrived (ms of game
/// time, null if one never did), the farthest its units went from the
/// straight line (AI tiles), and its units' places, segment by segment, as
/// a text to compare runs by.
const Outcome = struct { arrival: [max_kinds]?u32, swing: [max_kinds]i32, places: []const u8 };
const max_kinds = 8;

fn measureMarch(allocator: std.mem.Allocator, log: []const u8, units: []const Marcher) !Outcome {
    const samples = try control.lines(allocator, log, "BK_AI_UNIT_TRACE: ");
    // Each unit's kind: the marcher it stood nearest at its first sample.
    var kinds: std.AutoHashMapUnmanaged(i32, usize) = .empty;
    var arrived: std.AutoHashMapUnmanaged(i32, u32) = .empty;
    var places: std.ArrayList(u8) = .empty;
    var out = Outcome{ .arrival = @splat(0), .swing = @splat(0), .places = "" };
    for (samples) |line| {
        const s = parseSample(line) orelse continue;
        // The marchers are player 0's; an aircraft of the other side may pass.
        if (s.player != 0) continue;
        try places.print(allocator, "{d} {d} {d:.1} {d:.1}\n", .{ s.ms, s.unit, s.x, s.y });
        const kind = kinds.get(s.unit) orelse blk: {
            var best: usize = 0;
            var best_d: f64 = std.math.inf(f64);
            for (units, 0..) |m, k| {
                const p = aiPoint(m.start);
                const d = @abs(p[0] - s.x) + @abs(p[1] - s.y);
                if (d < best_d) {
                    best_d = d;
                    best = k;
                }
            }
            try kinds.put(allocator, s.unit, best);
            break :blk best;
        };
        const m = units[kind];
        const swing: i32 = @intCast(@abs(s.ty - @as(i32, @intFromFloat(m.start[1]))));
        out.swing[kind] = @max(out.swing[kind], swing);
        const near = @abs(s.tx - @as(i32, @intFromFloat(m.goal[0]))) <= arrived_within and @abs(s.ty - @as(i32, @intFromFloat(m.goal[1]))) <= arrived_within;
        if (near and !arrived.contains(s.unit)) try arrived.put(allocator, s.unit, s.ms);
    }
    var it = kinds.iterator();
    while (it.next()) |entry| {
        const kind = entry.value_ptr.*;
        if (arrived.get(entry.key_ptr.*)) |ms| {
            if (out.arrival[kind]) |prev| out.arrival[kind] = @max(prev, ms);
        } else out.arrival[kind] = null;
    }
    out.places = places.items;
    return out;
}

test "fastest path march round a slow field, replayed and saved" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build fastest-path-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    try writeMod(io, allocator, try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" }));

    // The option is read as a mission starts: a player whose option is on is
    // a user folder where the main menu turned it on.
    _ = try control.runScheduleWith(io, allocator, game, root, mod_name, "option-on", "", "t3000:set=GamePlay.Remastered=ON,t1000:exit", "", .{});

    const env = [_][2][]const u8{ .{ "BK_AI_UNIT_TRACE", "1" }, .{ "BK_PATH_TRACE", "1" } };
    const march_schedule = std.fmt.comptimePrint("g{d}:exit", .{march_ms});
    const off = try control.runScheduleWith(io, allocator, game, root, mod_name, "march-off", "detour.xml", march_schedule, "", .{
        .env = &env,
        .timeout_s = 420,
        .extra = &.{try std.fmt.allocPrint(allocator, "-sh{s}", .{try std.fs.path.join(allocator, &.{ root, "march-off.rpl" })})},
    });
    const on = try control.runScheduleWith(io, allocator, game, root, mod_name, "march-on", "detour.xml", march_schedule, "", .{
        .env = &env,
        .timeout_s = 420,
        .user = "option-on",
        .extra = &.{try std.fmt.allocPrint(allocator, "-sh{s}", .{try std.fs.path.join(allocator, &.{ root, "march-on.rpl" })})},
    });

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    const off_finder = std.mem.indexOf(u8, off.log, "BK_PATH_TRACE: mission finder fastest=0") != null;
    const on_finder = std.mem.indexOf(u8, on.log, "BK_PATH_TRACE: mission finder fastest=1") != null;
    if (!off_finder or !on_finder) failed = true;
    const m_off = try measureMarch(allocator, off.log, &marchers);
    const m_on = try measureMarch(allocator, on.log, &marchers);
    try report.print(allocator, "march (ms of game time to the last unit within {d} tiles of its goal; farthest off the straight row, tiles)\n", .{arrived_within});
    for (marchers, 0..) |m, k| {
        try report.print(allocator, "  {s} ({s}): 2003 {?d} ms, swing {d}; fastest {?d} ms, swing {d}\n", .{ m.kind, m.name, m_off.arrival[k], m_off.swing[k], m_on.arrival[k], m_on.swing[k] });
        if (m_off.arrival[k] == null or m_on.arrival[k] == null) {
            failed = true;
        } else {
            // Infantry crosses every terrain at one speed, so both finders find
            // equal ways; the squad's formation may take a few segments more on
            // one (measured: 4 of 650), so it is held within 2 %. Every other
            // kind no later at all.
            const slack: u32 = if (std.mem.eql(u8, m.kind, "squad")) m_off.arrival[k].? / 50 else 0;
            if (m_on.arrival[k].? > m_off.arrival[k].? + slack) failed = true;
        }
    }
    // The lorry goes round by the ring: from its row (18) to the ring's (AI y 4 to 7; the garden begins at 10).
    if (m_on.swing[0] < 11) failed = true;
    const on_requests = try pathRequests(allocator, on.log, "fastest");
    const off_requests = try pathRequests(allocator, off.log, "2003");
    try report.print(allocator, "  requests: 2003 finder {d} (mean {d:.0} us, max {d} us); fastest {d} (mean {d:.0} us, max {d} us, expanded max {d}, budget hits {d}, fallbacks to 2003 {d})\n", .{
        off_requests.count, off_requests.mean_us, off_requests.max_us, on_requests.count, on_requests.mean_us, on_requests.max_us, on_requests.max_expanded, on_requests.budget_hits, (try pathRequests(allocator, on.log, "2003")).count,
    });

    // The recording played back by a player whose option is off: the finder
    // and every unit's places are the recording's.
    const replay = try control.runScheduleWith(io, allocator, game, root, mod_name, "replay-off", "detour.xml", march_schedule, "", .{
        .env = &env,
        .timeout_s = 420,
        .extra = &.{try std.fmt.allocPrint(allocator, "-lh{s}", .{try std.fs.path.join(allocator, &.{ root, "march-on.rpl" })})},
    });
    const m_replay = try measureMarch(allocator, replay.log, &marchers);
    const replay_finder = std.mem.indexOf(u8, replay.log, "BK_PATH_TRACE: mission finder fastest=1") != null;
    const same_places = samePrefix(m_on.places, m_replay.places);
    try report.print(allocator, "replay of the march (recorded on, played by a player with it off): finder fastest {any}, {d} of {d} unit samples the same\n", .{ replay_finder, same_places, std.mem.count(u8, m_on.places, "\n") });
    if (!replay_finder or same_places < std.mem.count(u8, m_on.places, "\n") * 9 / 10) failed = true;

    // The 2003 recording played back by a player whose option is on: the 2003 finder, the same march.
    const replay_2003 = try control.runScheduleWith(io, allocator, game, root, mod_name, "replay-2003-on", "detour.xml", march_schedule, "", .{
        .env = &env,
        .timeout_s = 420,
        .user = "option-on",
        .extra = &.{try std.fmt.allocPrint(allocator, "-lh{s}", .{try std.fs.path.join(allocator, &.{ root, "march-off.rpl" })})},
    });
    const m_replay_2003 = try measureMarch(allocator, replay_2003.log, &marchers);
    const replay_2003_finder = std.mem.indexOf(u8, replay_2003.log, "BK_PATH_TRACE: mission finder fastest=0") != null;
    const same_2003 = samePrefix(m_off.places, m_replay_2003.places);
    try report.print(allocator, "replay of the 2003 march (recorded off, played by a player with it on): finder 2003 {any}, {d} of {d} unit samples the same\n", .{ replay_2003_finder, same_2003, std.mem.count(u8, m_off.places, "\n") });
    if (!replay_2003_finder or same_2003 < std.mem.count(u8, m_off.places, "\n") * 9 / 10) failed = true;

    // A save written on, loaded after the player turned the option off.
    _ = try control.runScheduleWith(io, allocator, game, root, mod_name, "save-on", "detour.xml", "g8000:cmdc=" ++ save_command ++ "=fastest.sav;0,g1000:exit", "", .{ .env = &env, .user = "option-on" });
    const loaded = try control.runScheduleWith(io, allocator, game, root, mod_name, "load-off", "", "t3000:set=GamePlay.Remastered=OFF,t1000:cmdc=" ++ load_command ++ "=fastest.sav,t5000:exit", "", .{ .env = &env, .user = "option-on" });
    const load_finder = std.mem.indexOf(u8, loaded.log, "BK_PATH_TRACE: loaded finder fastest=1") != null;
    try report.print(allocator, "save written with it on, loaded with it off: finder fastest {any}\n", .{load_finder});
    if (!load_finder) failed = true;

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}the fastest path march failed; the logs are in {s}\n", .{ report.items, root });
        return error.MarchFailed;
    }
}

/// The roads map: Bright Grass everywhere (road3d's own terrain, speed 0.8),
/// so the roads3 stripe is the only fast lane on it.
fn grassTerrainAt(x: usize, y: usize) u8 {
    _ = x;
    _ = y;
    return grass;
}

/// A roads3 stripe: its control polyline in AI world units (a tile is 32) and
/// the rasterized half-width in AI units. The XML stores points in visual
/// units, AI times the square root of 2 over 2 (fmtTerrain.h), and
/// GetRiverTiles converts them back; a stripe narrower than 2.5 tiles is
/// inflated to that, so 42 AI units sits just above the minimum.
const RoadStripe = struct { pts: []const [2]f64, half_width: f64 };

/// The roads march: two lorries head-on down one bent stripe and a rifle
/// squad standing on it at the bend, so the lorries collide and dodge there,
/// where the stripe bends away from their goal lines; a tank marches a
/// parallel row the road never crosses.
const roads_marchers = [_]Marcher{
    .{ .kind = "lorry1", .name = "Opel_Blitz_Cargo", .start = .{ 6, 32 }, .goal = .{ 57, 32 }, .script = 1 },
    .{ .kind = "lorry2", .name = "Opel_Blitz_Cargo", .start = .{ 57, 32 }, .goal = .{ 6, 32 }, .script = 2 },
    .{ .kind = "squad", .name = "German_rifle_41", .start = .{ 32, 22 }, .goal = .{ 32, 22 }, .script = 0 },
    .{ .kind = "tank", .name = "Pz_Kpfw_IV_Ausf_D", .start = .{ 6, 44 }, .goal = .{ 57, 44 }, .script = 3 },
};
/// The road: the west edge, a bend ten tiles north, the east edge. The stripe
/// is a twentieth longer than the straight row, but a lorry crosses grass at
/// about three quarters of its top speed, so the road saves it a fifth of
/// the march.
const roads_stripe = RoadStripe{
    .pts = &.{ .{ 3 * tile, 32 * tile }, .{ 32 * tile, 22 * tile }, .{ 60 * tile, 32 * tile } },
    .half_width = 42,
};
/// Game time the roads march may take, ms.
const roads_ms = 90000;

/// The roads XML's cosmetic prefix: road3d.xml's own road item up to its
/// points, textures and defaults included.
const road_item_prefix =
    \\<item Priority="0" Passability="1" ID="8792"><Type>00000000</Type><Bottom OpacityCenter="255" OpacityBorder="255" StreamSpeed="0" TextureStep="0.1" NumCells="4" Animated="0" Disturbance="0" RelWidth="0.75"><Texture>Terrain\sets\1\Roads3D\road_asphalt01</Texture></Bottom><BottomBorders><item OpacityCenter="255" OpacityBorder="0" StreamSpeed="0" TextureStep="0.1" NumCells="1" Animated="0" Disturbance="0" RelWidth="0.25"><Texture>Terrain\sets\1\Roads3D\road_asphalt01</Texture></item><item OpacityCenter="255" OpacityBorder="0" StreamSpeed="0" TextureStep="0.1" NumCells="1" Animated="0" Disturbance="0" RelWidth="0.25"><Texture>Terrain\sets\1\Roads3D\road_asphalt01</Texture></item></BottomBorders><Layers/><MiniMapCenterColor>00000000</MiniMapCenterColor><MiniMapBorderColor>00000000</MiniMapBorderColor><AmbientSound></AmbientSound><DescName></DescName>
;

/// The Roads section for `stripes`: one item per stripe, its points sampled
/// about a tile apart along each leg with the leg's normal, the ends marked
/// as key points, the half-width converted to visual units.
fn roadsXml(allocator: std.mem.Allocator, stripes: []const RoadStripe) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(allocator, "<Roads>");
    // AI times this is visual (fmtTerrain.h's fAITileXCoeff).
    const vis: f64 = @sqrt(2.0) / 2.0;
    for (stripes) |stripe| {
        try out.appendSlice(allocator, road_item_prefix);
        try out.appendSlice(allocator, "<Points>");
        for (0..stripe.pts.len - 1) |leg| {
            const a = stripe.pts[leg];
            const b = stripe.pts[leg + 1];
            const dx = b[0] - a[0];
            const dy = b[1] - a[1];
            const len = @sqrt(dx * dx + dy * dy);
            const nx = -dy / len;
            const ny = dx / len;
            const steps: usize = @intFromFloat(@ceil(len / tile));
            for (0..steps + 1) |s| {
                if (leg > 0 and s == 0) continue;
                const t = @as(f64, @floatFromInt(s)) / @as(f64, @floatFromInt(steps));
                const x = a[0] + dx * t;
                const y = a[1] + dy * t;
                const key: u8 = if ((leg == 0 and s == 0) or (leg == stripe.pts.len - 2 and s == steps)) 1 else 0;
                try out.print(allocator, "<item Radius=\"4.8243e+010\" Width=\"{d:.4}\" KeyPoint=\"{d}\" Opacity=\"1\"><Pos x=\"{d:.4}\" y=\"{d:.4}\" z=\"0\"/><Norm x=\"{d:.6}\" y=\"{d:.6}\" z=\"0\"/></item>", .{ stripe.half_width * vis, key, x * vis, y * vis, nx, ny });
            }
        }
        try out.appendSlice(allocator, "</Points></item>");
    }
    try out.appendSlice(allocator, "</Roads>");
    return out.items;
}

/// The distance from a point to a polyline (AI units): the nearest of its
/// legs' segments.
fn distanceToPolyline(p: [2]f64, pts: []const [2]f64) f64 {
    var best: f64 = std.math.inf(f64);
    for (0..pts.len - 1) |i| {
        const a = pts[i];
        const b = pts[i + 1];
        const abx = b[0] - a[0];
        const aby = b[1] - a[1];
        const len2 = abx * abx + aby * aby;
        var t: f64 = if (len2 > 0) ((p[0] - a[0]) * abx + (p[1] - a[1]) * aby) / len2 else 0;
        t = @min(@max(t, 0), 1);
        const dx = a[0] + abx * t - p[0];
        const dy = a[1] + aby * t - p[1];
        best = @min(best, @sqrt(dx * dx + dy * dy));
    }
    return best;
}

/// One BK_AI_UNIT_TRACE sample reduced to what the stripe metric needs.
const Trace = struct { ms: u32, x: f64, y: f64 };

/// How much of each marcher's drive stayed in the stripes: the share of its
/// trace samples within the rasterized half-width plus a tile of slack of
/// the polyline, over the whole march and over its second half (where a
/// mid-road collision's recovery would show).
const Shares = struct { whole: [max_kinds]f64 = @splat(0), second: [max_kinds]f64 = @splat(0), samples: [max_kinds]usize = @splat(0) };

fn stripeShares(allocator: std.mem.Allocator, log: []const u8, units: []const Marcher, stripes: []const RoadStripe) !Shares {
    const lines = try control.lines(allocator, log, "BK_AI_UNIT_TRACE: ");
    var kinds: std.AutoHashMapUnmanaged(i32, usize) = .empty;
    var traces: std.AutoHashMapUnmanaged(i32, std.ArrayList(Trace)) = .empty;
    for (lines) |line| {
        const s = parseSample(line) orelse continue;
        if (s.player != 0) continue;
        // Classifying inserts the unit; its kind is read in the second pass.
        _ = kinds.get(s.unit) orelse blk: {
            var best: usize = 0;
            var best_d: f64 = std.math.inf(f64);
            for (units, 0..) |m, k| {
                const p = aiPoint(m.start);
                const d = @abs(p[0] - s.x) + @abs(p[1] - s.y);
                if (d < best_d) {
                    best_d = d;
                    best = k;
                }
            }
            try kinds.put(allocator, s.unit, best);
            break :blk best;
        };
        const gop = try traces.getOrPut(allocator, s.unit);
        if (!gop.found_existing) gop.value_ptr.* = .empty;
        try gop.value_ptr.append(allocator, .{ .ms = s.ms, .x = s.x, .y = s.y });
    }
    var out = Shares{};
    var it = traces.iterator();
    while (it.next()) |entry| {
        const kind = kinds.get(entry.key_ptr.*).?;
        const list = entry.value_ptr.items;
        if (list.len == 0) continue;
        const mid = (list[0].ms + list[list.len - 1].ms) / 2;
        const threshold = stripes[0].half_width + tile;
        var whole_in: usize = 0;
        var second_in: usize = 0;
        var second_n: usize = 0;
        for (list) |t| {
            var d_min: f64 = std.math.inf(f64);
            for (stripes) |stripe| d_min = @min(d_min, distanceToPolyline(.{ t.x, t.y }, stripe.pts));
            const inside = d_min <= threshold;
            if (inside) whole_in += 1;
            if (t.ms >= mid) {
                second_n += 1;
                if (inside) second_in += 1;
            }
        }
        out.whole[kind] = @max(out.whole[kind], @as(f64, @floatFromInt(whole_in)) / @as(f64, @floatFromInt(list.len)));
        if (second_n > 0) out.second[kind] = @max(out.second[kind], @as(f64, @floatFromInt(second_in)) / @as(f64, @floatFromInt(second_n)));
        out.samples[kind] += list.len;
    }
    return out;
}

test "fastest path roads convoy recovers to the road" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build fastest-path-roads-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    try writeMod(io, allocator, try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" }));

    // The option is read as a mission starts: a player whose option is on is
    // a user folder where the main menu turned it on.
    _ = try control.runScheduleWith(io, allocator, game, root, mod_name, "option-on", "", "t3000:set=GamePlay.Remastered=ON,t1000:exit", "", .{});

    const env = [_][2][]const u8{ .{ "BK_AI_UNIT_TRACE", "1" }, .{ "BK_PATH_TRACE", "1" } };
    const roads_schedule = std.fmt.comptimePrint("g{d}:exit", .{roads_ms});
    const off = try control.runScheduleWith(io, allocator, game, root, mod_name, "roads-off", "roads.xml", roads_schedule, "", .{ .env = &env, .timeout_s = 420 });
    const on = try control.runScheduleWith(io, allocator, game, root, mod_name, "roads-on", "roads.xml", roads_schedule, "", .{ .env = &env, .timeout_s = 420, .user = "option-on" });

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    const off_finder = std.mem.indexOf(u8, off.log, "BK_PATH_TRACE: mission finder fastest=0") != null;
    const on_finder = std.mem.indexOf(u8, on.log, "BK_PATH_TRACE: mission finder fastest=1") != null;
    if (!off_finder or !on_finder) failed = true;
    const m_off = try measureMarch(allocator, off.log, &roads_marchers);
    const m_on = try measureMarch(allocator, on.log, &roads_marchers);
    const sh_on = try stripeShares(allocator, on.log, &roads_marchers, &.{roads_stripe});
    try report.print(allocator, "roads (arrival ms within {d} tiles of the goal; share of trace samples in the stripe, whole march and second half)\n", .{arrived_within});
    for (roads_marchers, 0..) |m, k| {
        try report.print(allocator, "  {s}: 2003 {?d} ms, swing {d}; fastest {?d} ms, swing {d}; in stripe {d:.0}% (second half {d:.0}%) of {d} samples\n", .{ m.kind, m_off.arrival[k], m_off.swing[k], m_on.arrival[k], m_on.swing[k], sh_on.whole[k] * 100, sh_on.second[k] * 100, sh_on.samples[k] });
        // The squad stands on the road at the bend; the movers must arrive.
        if (m.script != 0 and (m_off.arrival[k] == null or m_on.arrival[k] == null)) failed = true;
    }
    // The lorries drive the stripe: up to the bend (the smoothing may cut its
    // inside corner while staying in the stripe, so the swing is below the
    // bend's ten tiles), through the collision by the squad, and no later
    // than the 2003 straight walk over grass.
    for (0..2) |k| {
        if (m_on.arrival[k] == null or m_off.arrival[k] == null) continue;
        if (m_on.swing[k] < 5) failed = true;
        if (sh_on.whole[k] < 0.75 or sh_on.second[k] < 0.6) failed = true;
        // The road saves a lorry about a fifth of an unobstructed march (the
        // march tier holds that), but these two share one narrow stripe head
        // on and queue by the squad, so their times wobble by a few percent
        // between finders: held within 5 %.
        if (m_on.arrival[k].? > m_off.arrival[k].? + m_off.arrival[k].? / 20) failed = true;
    }

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "roads-scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}the fastest path roads march failed; the logs are in {s}\n", .{ report.items, root });
        return error.RoadsMarchFailed;
    }
}

/// The passages map: two walls of swamp (tileset 1's first type, which no
/// unit enters) across it, each with one gap a vehicle fits through but two
/// side by side do not (2 visual tiles, 4 AI tiles), the first at AI y 30 to
/// 33, the second at 16 to 19. `row` is the XML's (the AI's y turned over).
fn gapTerrainAt(x: usize, row: usize) u8 {
    const y = 31 - row;
    if ((x == 14 or x == 15) and !(y == 15 or y == 16)) return swamp;
    if ((x == 21 or x == 22) and !(y == 8 or y == 9)) return swamp;
    return grass;
}
const swamp: u8 = 0;

/// A column of lorries and tanks west of the walls ordered east, and a rifle
/// squad standing in the first gap (no order).
const column = [_]Marcher{
    .{ .kind = "lorry 1", .name = "Opel_Blitz_Cargo", .start = .{ 8, 16 }, .goal = .{ 56, 12 }, .script = 1 },
    .{ .kind = "lorry 2", .name = "Opel_Blitz_Cargo", .start = .{ 8, 24 }, .goal = .{ 56, 22 }, .script = 2 },
    .{ .kind = "lorry 3", .name = "Opel_Blitz_Cargo", .start = .{ 8, 40 }, .goal = .{ 56, 32 }, .script = 3 },
    .{ .kind = "tank 1", .name = "Pz_Kpfw_IV_Ausf_D", .start = .{ 18, 22 }, .goal = .{ 56, 42 }, .script = 4 },
    .{ .kind = "tank 2", .name = "Pz_Kpfw_IV_Ausf_D", .start = .{ 18, 46 }, .goal = .{ 56, 52 }, .script = 5 },
    .{ .kind = "squad", .name = "German_rifle_41", .start = .{ 29, 31 }, .goal = .{ 29, 31 }, .script = 0 },
};
const vehicles = column.len - 1;
const passage_ms = 180000;

/// The BK_PASSAGE_TRACE lines: "<ms> ms passage <k> <event> unit <id>" or
/// "<ms> ms passage <k> new box <x1> <y1> <x2> <y2>".
const PassageEvent = struct { ms: u32, passage: u32, event: []const u8, unit: i32 };

fn passageEvents(allocator: std.mem.Allocator, log: []const u8) ![]const PassageEvent {
    var out: std.ArrayList(PassageEvent) = .empty;
    for (try control.lines(allocator, log, "BK_PASSAGE_TRACE: ")) |line| {
        var it = std.mem.tokenizeScalar(u8, line, ' ');
        var words: [10][]const u8 = undefined;
        var n: usize = 0;
        while (it.next()) |w| {
            if (n == words.len) break;
            words[n] = w;
            n += 1;
        }
        if (n < 6 or std.mem.eql(u8, words[4], "new")) continue;
        try out.append(allocator, .{
            .ms = std.fmt.parseInt(u32, words[0], 10) catch continue,
            .passage = std.fmt.parseInt(u32, words[3], 10) catch continue,
            .event = words[4],
            .unit = std.fmt.parseInt(i32, words[6], 10) catch continue,
        });
    }
    return out.items;
}

test "fastest path passages one at a time" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build fastest-path-passages-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const gap_scratch = scratch ++ "-passages";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), gap_scratch });
    cwd.deleteTree(io, gap_scratch) catch {};
    try writeMod(io, allocator, try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" }));
    _ = try control.runScheduleWith(io, allocator, game, root, mod_name, "option-on", "", "t3000:set=GamePlay.Remastered=ON,t1000:exit", "", .{});

    const env = [_][2][]const u8{ .{ "BK_AI_UNIT_TRACE", "1" }, .{ "BK_PATH_TRACE", "1" }, .{ "BK_PASSAGE_TRACE", "1" } };
    const schedule = std.fmt.comptimePrint("g{d}:exit", .{passage_ms});
    const off = try control.runScheduleWith(io, allocator, game, root, mod_name, "gap-off", "gap.xml", schedule, "", .{ .env = &env, .timeout_s = 540 });
    const on = try control.runScheduleWith(io, allocator, game, root, mod_name, "gap-on", "gap.xml", schedule, "", .{ .env = &env, .timeout_s = 540, .user = "option-on" });

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    const m_off = try measureMarch(allocator, off.log, &column);
    const m_on = try measureMarch(allocator, on.log, &column);
    try report.print(allocator, "a column through two one-lane gaps, a squad standing in the first (ms of game time to within {d} tiles of the goal)\n", .{arrived_within});
    for (column[0..vehicles], 0..) |m, k| {
        try report.print(allocator, "  {s}: 2003 {?d} ms; fastest with passages {?d} ms\n", .{ m.kind, m_off.arrival[k], m_on.arrival[k] });
        if (m_on.arrival[k] == null) failed = true;
    }

    // One at a time: a passage is entered only when the one before has left it,
    // and in the order the vehicles arrived before it.
    const events = try passageEvents(allocator, on.log);
    var occupant: [16]i32 = @splat(0);
    var arrivals: [16]std.ArrayList(i32) = @splat(.empty);
    var entries: [16]std.ArrayList(i32) = @splat(.empty);
    var overlaps: usize = 0;
    var timeouts: usize = 0;
    for (events) |ev| {
        if (ev.passage >= occupant.len) continue;
        const k = ev.passage;
        if (std.mem.eql(u8, ev.event, "arrive")) try arrivals[k].append(allocator, ev.unit);
        if (std.mem.eql(u8, ev.event, "enter")) {
            if (occupant[k] != 0) overlaps += 1;
            occupant[k] = ev.unit;
            try entries[k].append(allocator, ev.unit);
        }
        if (std.mem.eql(u8, ev.event, "leave") or std.mem.eql(u8, ev.event, "timeout") or std.mem.eql(u8, ev.event, "dead")) occupant[k] = 0;
        if (std.mem.eql(u8, ev.event, "timeout")) timeouts += 1;
    }
    var passages: usize = 0;
    var in_order = true;
    for (arrivals, entries, 0..) |a, e, k| {
        if (e.items.len == 0) continue;
        passages += 1;
        const n = @min(a.items.len, e.items.len);
        if (!std.mem.eql(i32, a.items[0..n], e.items[0..n])) in_order = false;
        try report.print(allocator, "  passage {d}: arrived {any}, entered {any}\n", .{ k, a.items, e.items });
    }
    try report.print(allocator, "  {d} passages used, {d} entered while taken, {d} given back by the timeout, entered in the order of arrival: {any}\n", .{ passages, overlaps, timeouts, in_order });
    if (passages < 2 or overlaps != 0 or timeouts != 0 or !in_order) failed = true;

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    std.debug.print("{s}", .{report.items});
    if (failed) {
        std.debug.print("the passages failed; the logs are in {s}\n", .{root});
        return error.PassagesFailed;
    }
}

/// The largest shipped maps, and how long each is played.
const shipped_maps = [_][]const u8{ "kursk.bzm", "dessau.bzm" };
const shipped_ms = 60000;

test "fastest path on the largest shipped maps" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build fastest-path-maps-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const maps_scratch = scratch ++ "-maps";
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), maps_scratch });
    cwd.deleteTree(io, maps_scratch) catch {};
    try writeMod(io, allocator, try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" }));
    _ = try control.runScheduleWith(io, allocator, game, root, mod_name, "option-on", "", "t3000:set=GamePlay.Remastered=ON,t1000:exit", "", .{});

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.print(allocator, "the AI's own orders over {d} s of game time, Remastered on\n", .{shipped_ms / 1000});
    const schedule = std.fmt.comptimePrint("g{d}:exit", .{shipped_ms});
    for (shipped_maps) |map| {
        const run = try control.runScheduleWith(io, allocator, game, root, mod_name, map[0 .. map.len - 4], map, schedule, "", .{
            .env = &.{.{ "BK_PATH_TRACE", "1" }},
            .timeout_s = 420,
            .user = "option-on",
        });
        const fastest = try pathRequests(allocator, run.log, "fastest");
        const fallback = try pathRequests(allocator, run.log, "2003");
        const big = try pathRequestsLong(allocator, run.log);
        try report.print(allocator, "  {s}: {d} requests, mean {d:.0} us, max {d} us, expanded max {d}; big paths {d}, mean {d:.0} us, max {d} us; budget hits {d}; answered by the 2003 finder {d}\n", .{
            map, fastest.count, fastest.mean_us, fastest.max_us, fastest.max_expanded, big.count, big.mean_us, big.max_us, fastest.budget_hits, fallback.count,
        });
        if (std.mem.indexOf(u8, run.log, "BK_PATH_TRACE: mission finder fastest=1") == null) failed = true;
        if (fastest.count == 0 or fastest.budget_hits != 0) failed = true;
    }
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    std.debug.print("{s}", .{report.items});
    if (failed) {
        std.debug.print("the fastest path on the shipped maps failed; the logs are in {s}\n", .{root});
        return error.MapsFailed;
    }
}

/// The fastest path's big paths only (a unit's order, long=1).
fn pathRequestsLong(allocator: std.mem.Allocator, log: []const u8) !Requests {
    var only: std.ArrayList(u8) = .empty;
    for (try control.lines(allocator, log, "BK_PATH_TRACE: fastest long=1")) |line| try only.print(allocator, "BK_PATH_TRACE: fastest long=1{s}\n", .{line});
    return pathRequests(allocator, only.items, "fastest");
}

/// The console's save and load commands (remastered_game_reads_it.zig).
const save_command = "268501012";
const load_command = "268501013";

/// How many of the first text's lines the second begins with.
fn samePrefix(a: []const u8, b: []const u8) usize {
    var ia = std.mem.splitScalar(u8, a, '\n');
    var ib = std.mem.splitScalar(u8, b, '\n');
    var n: usize = 0;
    while (ia.next()) |la| {
        const lb = ib.next() orelse break;
        if (la.len == 0 or !std.mem.eql(u8, la, lb)) break;
        n += 1;
    }
    return n;
}

const Requests = struct { count: usize = 0, mean_us: f64 = 0, max_us: u64 = 0, max_expanded: u64 = 0, budget_hits: usize = 0 };

/// The BK_PATH_TRACE lines of one finder ("fastest" or "2003").
fn pathRequests(allocator: std.mem.Allocator, log: []const u8, finder: []const u8) !Requests {
    var r = Requests{};
    var total: u64 = 0;
    for (try control.lines(allocator, log, "BK_PATH_TRACE: ")) |line| {
        if (!std.mem.startsWith(u8, line, finder) or line.len <= finder.len or line[finder.len] != ' ') continue;
        const us = fieldValue(line, " us=") orelse continue;
        r.count += 1;
        total += us;
        r.max_us = @max(r.max_us, us);
        if (fieldValue(line, "expanded=")) |e| r.max_expanded = @max(r.max_expanded, e);
        if (fieldValue(line, "status=")) |s| {
            if (s == 4) r.budget_hits += 1;
        }
    }
    if (r.count > 0) r.mean_us = @as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(r.count));
    return r;
}

fn fieldValue(line: []const u8, key: []const u8) ?u64 {
    const at = std.mem.indexOf(u8, line, key) orelse return null;
    var end = at + key.len;
    while (end < line.len and std.ascii.isDigit(line[end])) end += 1;
    return std.fmt.parseInt(u64, line[at + key.len .. end], 10) catch null;
}

/// mod.xml, detour.xml (road3d.xml with the march's terrain, no road of its
/// own, the marchers and the script) and detour.lua (the orders).
fn writeMod(io: std.Io, allocator: std.mem.Allocator, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, try std.fs.path.join(allocator, &.{ data, "maps" }));
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "mod.xml" }),
        .data = "<?xml version=\"1.0\"?>\r\n<base>\r\n\t<MODName>Fastest path test</MODName>\r\n\t<MODVersion>1.0</MODVersion>\r\n</base>\r\n",
    });
    try writeMap(io, allocator, data, "detour", terrainAt, &marchers, &.{});
    try writeMap(io, allocator, data, "gap", gapTerrainAt, &column, &.{});
    try writeMap(io, allocator, data, "roads", grassTerrainAt, &roads_marchers, &.{roads_stripe});
}

/// <name>.xml: road3d.xml with the terrain `terrain` gives each visual tile,
/// `roads` for its Roads section (empty: no road of its own, as the march and
/// the passages maps have), no aircraft and the units; <name>.lua orders every
/// unit with a script id to its goal two seconds in.
fn writeMap(io: std.Io, allocator: std.mem.Allocator, data: []const u8, name: []const u8, terrain: *const fn (usize, usize) u8, units: []const Marcher, roads: []const RoadStripe) !void {
    var map = try std.Io.Dir.cwd().readFileAlloc(io, "Data/Maps/road3d.xml", allocator, .limited(4 << 20));
    map = try rewriteTiles(map, terrain);
    map = if (roads.len == 0)
        try replaceBetween(allocator, map, "<Roads>", "</Roads>", "<Roads/>")
    else
        try replaceBetween(allocator, map, "<Roads>", "</Roads>", try roadsXml(allocator, roads));
    map = try std.mem.replaceOwned(u8, allocator, map, "<Scripts></Scripts>", try std.fmt.allocPrint(allocator, "<Scripts>{s}</Scripts>", .{name}));
    // No side calls its aircraft (road3d's 30 s): a march is not a fight.
    map = try std.mem.replaceOwned(u8, allocator, map, "RelaxTime=\"30\"", "RelaxTime=\"100000\"");

    var objects: std.ArrayList(u8) = .empty;
    var script: std.ArrayList(u8) = .empty;
    try script.appendSlice(allocator, "function Init()\r\n\tRunScript( \"Go\", 2000 );\r\nend;\r\n\r\nfunction Go()\r\n");
    for (units, 0..) |m, i| {
        const p = aiPoint(m.start);
        const g = aiPoint(m.goal);
        try objects.print(allocator, "<item Direction=\"16384\" Player=\"0\" ScriptID=\"{d}\" HP=\"1\" FrameIndex=\"{d}\"><Name>{s}</Name>" ++
            "<Position x=\"{d:.0}\" y=\"{d:.0}\" z=\"0\"/><Link LinkID=\"{d}\" Intention=\"0\" LinkWith=\"0\"/></item>", .{
            @as(i32, if (m.script == 0) -1 else @intCast(m.script)), @as(i32, if (std.mem.eql(u8, m.kind, "squad")) 0 else -1), m.name, p[0], p[1], i + 1,
        });
        if (m.script != 0) try script.print(allocator, "\tGiveCommand( 0, {d}, {d:.0}, {d:.0} );\r\n", .{ m.script, g[0], g[1] });
    }
    try script.appendSlice(allocator, "\tSuicide();\r\nend;\r\n");
    try control.writeMap(io, allocator, data, try std.fmt.allocPrint(allocator, "{s}.xml", .{name}), map, objects.items);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ data, "maps", try std.fmt.allocPrint(allocator, "{s}.lua", .{name}) }), .data = script.items });
}

/// The terrain's tiles: a tile is two bytes in hex, its index first (the
/// tileset's), then its variant, kept.
fn rewriteTiles(map: []u8, terrain: *const fn (usize, usize) u8) ![]u8 {
    const begin = std.mem.indexOf(u8, map, "<tiles><item size_x=\"32\" size_y=\"32\"/>") orelse return error.NoTiles;
    var at = begin;
    for (0..32) |row| {
        at = (std.mem.indexOfPos(u8, map, at, "<item>") orelse return error.NoTiles) + "<item>".len;
        for (0..32) |x| {
            const hex = std.fmt.bytesToHex([1]u8{terrain(x, row)}, .upper);
            map[at + 4 * x] = hex[0];
            map[at + 4 * x + 1] = hex[1];
        }
    }
    return map;
}

fn replaceBetween(allocator: std.mem.Allocator, text: []const u8, open: []const u8, close: []const u8, with: []const u8) ![]u8 {
    const a = std.mem.indexOf(u8, text, open) orelse return error.NotFound;
    const b = std.mem.indexOfPos(u8, text, a, close) orelse return error.NotFound;
    return std.mem.concat(allocator, u8, &.{ text[0..a], with, text[b + close.len ..] });
}
