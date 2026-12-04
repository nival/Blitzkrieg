//! A building the player's own unit shells shows what the shells do to it,
//! whatever stands between the two (review 2026-12-04, tutorial 1: "the tank
//! does not react anymore", "the graphics did not update").
//!
//! The 2003 game holds back what happens to a static object the player's party
//! does not see until one of its tiles comes into sight
//! (CSuspendedUpdates::CheckToSuspend), and a bush between a unit and a
//! building takes the unit's sight of it. A tank that shelled a shed over two
//! bushes destroyed it unseen: the shed stood whole on the screen and still
//! offered the attack, and the AI did nothing with an order on a dead object.
//! Now a hit a unit of the player's party lands from within its own sight
//! radius is shown (CSuspendedUpdates::ShowHit); what the party does not see
//! and did not do from where it sees stays unseen, as in 2003.
//!
//! Two maps are written from road3d.xml. hit.xml holds the review's corner of
//! tutorial 1, moved by whole AI tiles: the shed E_Shed02_2, the two bushes and
//! a Sherman of player 0 behind them, 467 AI units from the shed (it sees 960).
//! far.xml holds the shed and a T-34/76 of player 0 on open ground 896 units
//! from it: further than the T-34 sees (832), nearer than its gun reaches
//! (960). The real Game is driven by BK_AUTO_UI, three times; each run frames
//! the shed and shoots it whole, has it destroyed, traces its hit points (the
//! maps' script, GetObjectHPs) and shoots it again:
//!
//! - script, on hit.xml: the script destroys the shed (DamageObject). Its
//!   picture must stay the one it had: the Sherman does not see the shed over
//!   the bushes. Without this the next run would prove nothing;
//! - near, on hit.xml: the Sherman is ordered to attack the shed. Once the shed
//!   is at 0 hit points its picture must be the ruin;
//! - far, on far.xml: the T-34 is ordered to attack the shed. The shed is at 0
//!   hit points and its picture must stay the one it had: a hit from further
//!   off than the unit sees is not shown.
//!
//! The shots are of the objects alone (no ground, shadows, effects or fog), so
//! smoke and flashes stay out of them. Shell holes are objects: they lie at
//! the shed's foot and beside it. So the measure counts, in the rectangle of
//! the shed's roof and walls above its foot, the pixels the first shot draws
//! that differ in the second.
//!
//! The Game runs from zig-out/local-test/hit-shown with every user path
//! redirected; frames, logs and scores.txt stay there. BK_VIEWS_GAME names the
//! installed Game; `zig build hit-shown-game-reads-it` sets it.
const std = @import("std");
const turn = @import("camera_turn_game_reads_it.zig");
const control = @import("camera_turn_control_game_reads_it.zig");
const game_views = @import("building_views_game_reads_it.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/hit-shown";
const mod_name = "hit_shown";
const objects_only = "shadows,effects,terrain,noise,warfog,border,haze,grid";
const ai_per_world = std.math.sqrt2;

const shed_name = "E_Shed02_2";
const shed_hp = 200;
const shed_script = 9001;
/// hit.xml's shed (AI units of the map XML): tutorial 1's at 1798.88, 5854.84
/// moved by 42 and 164 AI tiles of 32, so the bushes keep their tiles before
/// it; and, as offsets from the shed, the Sherman where the maintainer's stood
/// and the two bushes between them.
const near_shed = [2]f64{ 454.88, 606.84 };
const sherman = [2]f64{ 288.12, -367.84 };
const bushes = [_]struct { name: []const u8, at: [2]f64 }{
    .{ .name = "_Bush02", .at = .{ 159.10, -86.97 } },
    .{ .name = "_Bush04", .at = .{ 118.09, -231.93 } },
};
/// far.xml's shed and the T-34's offset from it: 28 AI tiles, between the 26
/// it sees and the 30 its gun reaches. The T-34 stands on the shed's -y side:
/// a building is seen by the tiles under its sides, and on other sides they
/// lie nearer than its centre (from 950 units to +x and +y a T-34 still saw
/// the shed in the first runs).
const far_shed = [2]f64{ 500, 1150 };
const t34 = [2]f64{ 0, -896 };

/// The forced attack (USER_ACTION_ATTACK, Common/Actions.h) and the right
/// click that gives it its target: the shed's wall, above its foot at the
/// screen's centre.
const attack_action = 2;
const wall = [2]i32{ turn.centre[0] + 9, turn.centre[1] - 53 };
/// The rectangle of the shed's roof and walls in the shot, the view centred
/// on its foot: above the shell holes at the foot (they begin 29 pixels above
/// the centre in the first runs) and clear of the bushes and the Sherman.
const rect = [4]i32{ turn.centre[0] - 70, turn.centre[1] - 126, turn.centre[0] + 100, turn.centre[1] - 33 };
/// After the order the hit points are traced every `trace_ms` of the Game's
/// time; the shed must be at 0 by the last trace (at 0 by the second, 20 s, in
/// the first runs of both tanks).
const trace_ms = 10000;
const shot_key = 800;

/// A pixel differs when a channel does by more than this, and is drawn when a
/// channel is above it.
const channel_step = 24;
/// Floors. The first shot draws the shed in the rectangle (7104 pixels in the
/// first runs). Shown destroyed, most of them differ (6401; the damaged
/// picture differs in 3726, which is not enough); unseen, none does but where
/// a shell hole at the foot is drawn over the wall's lowest pixels (0 in the
/// script's runs; 0 and 10 in the far tank's, whose shells scatter): a tenth
/// of the shed is allowed, a fifth of what the damaged picture changes.
const min_drawn = 6500;
const min_shown = 5500;
const max_unseen = 700;

/// A run: its map and the map's shed, the tank that is ordered to attack and
/// its offset from the shed (none: the script destroys the shed), how often
/// the hit points are traced after that, and whether the ruin must show.
const Run = struct { name: []const u8, map: []const u8, shed: [2]f64, tank: ?[]const u8 = null, shooter: [2]f64 = .{ 0, 0 }, traces: usize, shown: bool };
const runs = [_]Run{
    .{ .name = "script", .map = "hit.xml", .shed = near_shed, .traces = 1, .shown = false },
    .{ .name = "near", .map = "hit.xml", .shed = near_shed, .tank = "M4A1_General_Sherman_USA", .shooter = sherman, .traces = 4, .shown = true },
    .{ .name = "far", .map = "far.xml", .shed = far_shed, .tank = "T_34_76", .shooter = t34, .traces = 4, .shown = false },
};

/// The world point (`camera=`, TraceSelection) of an offset from a shed.
fn worldOf(shed: [2]f64, d: [2]f64) [2]f64 {
    return .{ (shed[0] + d[0]) / ai_per_world, (shed[1] + d[1]) / ai_per_world };
}

/// The schedule of a run: the shed framed and shot whole; the tank framed,
/// selected and, the shed framed again, ordered to attack it, or the shed
/// destroyed by the script; the hit points traced and the shed shot again.
fn schedule(allocator: std.mem.Allocator, r: Run) ![]const u8 {
    const shed = worldOf(r.shed, .{ 0, 0 });
    var s: std.ArrayList(u8) = .empty;
    try s.print(allocator, "g1000:hover={d}x{d},g10:set=GamePlay.Remastered=ON,g10:camera={d:.0}x{d:.0},g2000:lua=HP(),g{d}:shot", .{ turn.cursor_at[0], turn.cursor_at[1], shed[0], shed[1], shot_key });
    if (r.tank != null) {
        const from = worldOf(r.shed, r.shooter);
        try s.print(allocator, ",g10:camera={d:.0}x{d:.0},g300:drag={d}x{d}x{d}x{d},g500:world=TraceSelection(0)", .{ from[0], from[1], turn.centre[0] - 50, turn.centre[1] - 60, turn.centre[0] + 50, turn.centre[1] + 20 });
        try s.print(allocator, ",g10:camera={d:.0}x{d:.0},g300:msg={d},g200:rclick={d}x{d},g300:hover={d}x{d}", .{ shed[0], shed[1], attack_action, wall[0], wall[1], turn.cursor_at[0], turn.cursor_at[1] });
    } else {
        try s.appendSlice(allocator, ",g300:lua=Kill()");
    }
    for (0..r.traces) |_| try s.print(allocator, ",g{d}:lua=HP()", .{trace_ms});
    try s.print(allocator, ",g{d}:shot,g300:exit", .{shot_key + 1});
    return s.items;
}

test "a hit the player's own unit lands on a building is shown" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try game_views.envValue(allocator, "BK_VIEWS_GAME")) orelse {
        std.debug.print("BK_VIEWS_GAME is not set: run zig build hit-shown-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    const data = try std.fs.path.join(allocator, &.{ root, "mods", mod_name, "data" });
    try cwd.createDirPath(io, try std.fs.path.join(allocator, &.{ data, "maps" }));
    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "mod.xml" }),
        .data = "<?xml version=\"1.0\"?>\r\n<base>\r\n\t<MODName>Hit shown test</MODName>\r\n\t<MODVersion>1.0</MODVersion>\r\n</base>\r\n",
    });
    try writeMaps(io, allocator, data);

    var failed = false;
    var report: std.ArrayList(u8) = .empty;
    try report.appendSlice(allocator, "run: who destroys the shed; its hit points before and at each trace; pixels of the shed in the rectangle that differ between the two shots (floor)\n");
    const env = [_][2][]const u8{.{ "BK_AI_TRACE", "1" }};
    for (runs) |r| {
        const run = try control.runScheduleWith(io, allocator, game, root, mod_name, r.name, r.map, try schedule(allocator, r), objects_only, .{ .env = &env });
        const hp = try control.lines(allocator, run.log, "BK_MAP_TRACE: lua shed hp ");
        const orders = try control.lines(allocator, run.log, "BK_AI_TRACE: forced order click at ");
        const selections = try control.parseSelections(allocator, run.log);
        const ordering: usize = if (r.tank != null) 1 else 0;
        if (hp.len != r.traces + 1 or selections.len != ordering or (ordering == 1 and orders.len == 0)) {
            std.debug.print("{s}: {d} hit point traces, {d} forced orders, {d} selection traces; the Game's output is in {s}\n", .{ r.name, hp.len, orders.len, selections.len, run.log_path });
            return error.MissingTrace;
        }
        // The tank and nothing else is selected, and the order reached the AI.
        var by: []const u8 = "the script";
        if (r.tank) |tank| {
            const from = worldOf(r.shed, r.shooter);
            const places = selections[0].places;
            const picked = places.len == 1 and @abs(places[0][0] - from[0]) < 2 and @abs(places[0][1] - from[1]) < 2 and
                std.mem.indexOf(u8, run.log, try std.fmt.allocPrint(allocator, "BK_SELECTED: \"{s}\"", .{tank})) != null;
            var ordered = false;
            for (orders) |line| {
                if (std.mem.indexOf(u8, line, std.fmt.comptimePrint("action {d} done=1", .{attack_action})) != null) ordered = true;
            }
            by = if (!picked) "the tank was not selected" else if (!ordered) "the tank was not ordered" else tank;
            if (!picked or !ordered) failed = true;
        }
        const first = try std.fmt.parseFloat(f64, hp[0]);
        const last = try std.fmt.parseFloat(f64, hp[r.traces]);

        const before = try control.readShot(io, allocator, run.user, std.fmt.comptimePrint("g{d}", .{shot_key}), root, try std.fmt.allocPrint(allocator, "{s}-before", .{r.name}));
        const after = try control.readShot(io, allocator, run.user, std.fmt.comptimePrint("g{d}", .{shot_key + 1}), root, try std.fmt.allocPrint(allocator, "{s}-after", .{r.name}));
        var drawn: usize = 0;
        var differ: usize = 0;
        var y = rect[1];
        while (y < rect[3]) : (y += 1) {
            var x = rect[0];
            while (x < rect[2]) : (x += 1) {
                const a = turn.pixel(before, x, y);
                if (@max(a[0], a[1], a[2]) <= channel_step) continue;
                drawn += 1;
                const b = turn.pixel(after, x, y);
                if (@max(@abs(a[0] - b[0]), @abs(a[1] - b[1]), @abs(a[2] - b[2])) > channel_step) differ += 1;
            }
        }

        try report.print(allocator, "{s}: {s}; {s}", .{ r.name, by, hp[0] });
        for (hp[1..]) |line| try report.print(allocator, " -> {s}", .{line});
        if (r.shown) {
            try report.print(allocator, "; {d} of {d} differ (at least {d})\n", .{ differ, drawn, min_shown });
        } else {
            try report.print(allocator, "; {d} of {d} differ (at most {d})\n", .{ differ, drawn, max_unseen });
        }
        // The shed stood whole in the first shot and was dead before the second.
        if (first != shed_hp or last != 0 or drawn < min_drawn) failed = true;
        if (r.shown and differ < min_shown) failed = true;
        if (!r.shown and differ > max_unseen) failed = true;
    }

    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "scores.txt" }), .data = report.items });
    if (failed) {
        std.debug.print("{s}a destroyed shed was shown where it must not be, or not where it must; the frames and logs are in {s}\n", .{ report.items, root });
        return error.HitNotShown;
    }
}

/// hit.xml and far.xml from road3d.xml, and hit.lua for both, whose HP() and
/// Kill() the schedules call.
fn writeMaps(io: std.Io, allocator: std.mem.Allocator, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    const map = try cwd.readFileAlloc(io, "Data/Maps/road3d.xml", allocator, .limited(4 << 20));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, map, "<Scripts></Scripts>"));
    const scripted = try std.mem.replaceOwned(u8, allocator, map, "<Scripts></Scripts>", "<Scripts>maps\\hit</Scripts>");

    var near: std.ArrayList(u8) = .empty;
    var link: u32 = 1;
    try item(allocator, &near, shed_name, near_shed, .{ 0, 0 }, shed_script, &link);
    try item(allocator, &near, "M4A1_General_Sherman_USA", near_shed, sherman, -1, &link);
    for (bushes) |b| try item(allocator, &near, b.name, near_shed, b.at, -1, &link);
    try control.writeMap(io, allocator, data, "hit.xml", scripted, near.items);

    var far: std.ArrayList(u8) = .empty;
    link = 1;
    try item(allocator, &far, shed_name, far_shed, .{ 0, 0 }, shed_script, &link);
    try item(allocator, &far, "T_34_76", far_shed, t34, -1, &link);
    try control.writeMap(io, allocator, data, "far.xml", scripted, far.items);

    try cwd.writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ data, "maps", "hit.lua" }),
        .data = std.fmt.comptimePrint("function Init()\r\nend\r\nfunction HP()\r\n\tTrace(\"shed hp %g\", GetObjectHPs({d}));\r\nend\r\nfunction Kill()\r\n\tDamageObject({d}, 0);\r\nend\r\n", .{ shed_script, shed_script }),
    });
}

/// An object of player 0 at an offset from a shed, to the hundredth: the
/// bushes take the Sherman's sight by the tiles they stand on.
fn item(allocator: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, shed: [2]f64, d: [2]f64, script: i32, link: *u32) !void {
    try out.print(allocator, "<item Direction=\"0\" Player=\"0\" ScriptID=\"{d}\" HP=\"1\" FrameIndex=\"-1\"><Name>{s}</Name>" ++
        "<Position x=\"{d:.2}\" y=\"{d:.2}\" z=\"0\"/><Link LinkID=\"{d}\" Intention=\"0\" LinkWith=\"0\"/></item>", .{ script, name, shed[0] + d[0], shed[1] + d[1], link.* });
    link.* += 1;
}
