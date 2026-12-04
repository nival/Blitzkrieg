//! Finishing a tutorial brings the player back to the tutorial list, and the list is filled again each
//! time. Finishing the second tutorial after the first crashed the Game (review 2026-12-04): the list
//! reads each row's stats as BASIC and frees them (GameTT/CustomList.cpp), and the objects database
//! handed it its own stats of a tutorial played before under the same name (CObjectsDB::GetGameStats,
//! Main/GameDB.cpp). The next fill of the list, the next start of that tutorial or the exit then read
//! freed memory.
//!
//! This tier plays the maintainer's sequence on the real Game, in English, without a mod: the tutorial
//! list from the main menu, tutorial 1 from its row, won by the mission's own script (Win(0)), Finish
//! Mission, the Profiles screen a new profile shows once, the list again, tutorial 2 from its row, won,
//! Finish Mission, the list a third time, exit. It holds:
//!
//! - the Game exits 0 without a leak or a missing glyph (list_lines' playFor);
//! - the frame taken before the second Finish Mission is the mission, not the list: more than `left`
//!   of the rows' rectangle differs from the list's first frame. Without it a list that never went
//!   away would pass;
//! - the frame after the second Finish Mission shows the list as the first frame did: its six entries
//!   with the same count of lines each (list_lines' measure of the rows' ink), and no more than `same`
//!   of the rows' rectangle differing from the first frame. The stone panel under the rows is the
//!   same picture each time and the first row is selected each time, so on win-home no pixel differs.
//!
//! The clicks are the layouts' places at 1024x768: a row's middle (list_lines' first_row and
//! row_pitch), the list's OK button, the Finish Mission button of the "You won!" dialog and the
//! Profiles screen's OK button. The cursor is parked right of the list before the last frame, so it is
//! not in the rectangle.
//!
//! The frames are kept as zig-out/local-test/tutorial-return/<name>.tga with the log and report.txt.
//! XDG_DATA_HOME, BK_USER_ROOT, BK_PROFILES_ROOT and BK_MODS_ROOT are the scratch folder; the user's
//! data is never touched. BK_LIST_LINES_GAME names the installed Game executable;
//! `zig build tutorial-return-game-reads-it` sets it.
const std = @import("std");
const list_lines = @import("list_lines_game_reads_it.zig");
const l10n_measure = @import("l10n_measure.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/tutorial-return";
const list = list_lines.lists[0];

/// The middle of a row of the list (0 is the first), where a click selects it.
fn rowClick(comptime row: usize) []const u8 {
    return std.fmt.comptimePrint("click=500x{d}", .{list_lines.first_row + row * list_lines.row_pitch + list_lines.row_height / 2});
}
const list_ok = "click=345x655";
const finish_mission = "click=510x422";
const profiles_ok = "click=426x638";
/// Once a mission runs: the cursor parked, then the script's win after three seconds of its time.
const win = "g1000:hover=1000x400,g3000:lua=Win(0)";

const Shot = struct { key: []const u8, name: []const u8 };
const shots = [_]Shot{
    .{ .key = "300", .name = "list-first" },
    .{ .key = "t4000", .name = "mission-won" },
    .{ .key = "t1000", .name = "list-back" },
};
/// One run. The t entries wait in the timer's time for the screen the entry before them opens: the
/// "You won!" dialog, the Profiles screen, the list. Only the entries with `shot` name a frame, so
/// the other entries' keys may repeat.
const schedule = "60:cmd=" ++ list_lines.tutorial_list_command ++ ",300:shot" ++
    ",310:" ++ rowClick(0) ++ ",360:" ++ list_ok ++ "," ++ win ++ ",t4000:" ++ finish_mission ++
    ",t4000:" ++ profiles_ok ++
    ",t3000:" ++ rowClick(1) ++ ",t1500:" ++ list_ok ++ "," ++ win ++ ",t4000:shot,t100:" ++ finish_mission ++
    ",t3000:hover=1000x400,t1000:shot,t500:exit";

/// A pixel differs when a channel does by more than this.
const channel_step = 24;
/// Shares of the rows' rectangle: at least `left` differs between the list and the mission (0.90 on
/// win-home), at most `same` between the list's first frame and its frame after the second return (0).
const left = 0.5;
const same = 0.01;

test "the schedule clicks the rows' middles and names each frame once" {
    try testing.expect(std.mem.indexOf(u8, schedule, ",310:click=500x223,") != null);
    try testing.expect(std.mem.indexOf(u8, schedule, ",t3000:click=500x270,") != null);
    for (shots) |shot| {
        const entry = try std.fmt.allocPrint(testing.allocator, ",{s}:shot", .{shot.key});
        defer testing.allocator.free(entry);
        try testing.expectEqual(@as(usize, 1), std.mem.count(u8, schedule, entry));
    }
    try testing.expectEqual(shots.len, std.mem.count(u8, schedule, ":shot"));
}

test "finishing a second tutorial fills the tutorial list again" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try list_lines.envValue(allocator, "BK_LIST_LINES_GAME")) orelse {
        std.debug.print("BK_LIST_LINES_GAME is not set: run zig build tutorial-return-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, root) catch {};
    const user = try std.fs.path.join(allocator, &.{ root, "user" });
    try cwd.createDirPath(io, user);
    const mods = try std.fs.path.join(allocator, &.{ root, "mods" });
    try cwd.createDirPath(io, mods);

    // A Game that crashes on the way ends the tier here, with its exit code and its log's place.
    const log = try list_lines.playFor(io, allocator, game, user, mods, root, "tutorials", schedule, 480);
    if (std.mem.count(u8, log, "BK_AUTO_UI: shot written") != shots.len) {
        std.debug.print("the Game did not write its {d} shots; its log is in {s}\n", .{ shots.len, root });
        return error.ShotMissing;
    }
    var frames: [shots.len][]const u8 = undefined;
    for (shots, &frames) |shot, *frame| {
        const path = try std.fmt.allocPrint(allocator, "{s}/autoshot_{s}_{d}x{d}.rgba", .{ user, shot.key, list_lines.width, list_lines.height });
        frame.* = try cwd.readFileAlloc(io, path, allocator, .limited(16 << 20));
        try testing.expectEqual(@as(usize, list_lines.width * list_lines.height * 4), frame.*.len);
        try list_lines.writeTga(io, allocator, try std.fmt.allocPrint(allocator, "{s}/{s}.tga", .{ root, shot.name }), frame.*);
        try cwd.deleteFile(io, path);
    }

    const rows: l10n_measure.Rect = .{
        .x1 = list.x1,
        .y1 = list_lines.first_row,
        .x2 = list.x2,
        .y2 = list_lines.first_row + (list.entries - 1) * list_lines.row_pitch + list_lines.row_height,
    };
    const area: f64 = @floatFromInt(rows.width() * rows.height());
    const first = list_lines.measureList(frames[0], list);
    const back = list_lines.measureList(frames[2], list);
    const mission_share = @as(f64, @floatFromInt(l10n_measure.changedPixels(frames[0], frames[1], list_lines.width, rows, channel_step))) / area;
    const back_share = @as(f64, @floatFromInt(l10n_measure.changedPixels(frames[0], frames[2], list_lines.width, rows, channel_step))) / area;

    var report: std.ArrayList(u8) = .empty;
    var ok = first.shown == list.entries and back.shown == list.entries and mission_share >= left and back_share <= same;
    for (first.entries[0..list.entries], back.entries[0..list.entries], 0..) |a, b, at| {
        if (a.lines == 0 or a.lines != b.lines) ok = false;
        try report.print(allocator, "entry {d}: {d} line(s) and {d} ink pixels at first, {d} line(s) and {d} ink pixels after the second tutorial\n", .{ at + 1, a.lines, a.ink, b.lines, b.ink });
    }
    try report.print(allocator, "{s}: {d} of {d} entries shown at first, {d} after the second tutorial; of the rows' rectangle {d:.3} differs in the mission's frame (at least {d}) and {d:.3} in the list's frame after the second tutorial (at most {d})\n", .{
        if (ok) "ok" else "FAIL", first.shown, list.entries, back.shown, mission_share, left, back_share, same,
    });
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ root, "report.txt" }), .data = report.items });
    std.debug.print("{s}", .{report.items});
    if (!ok) {
        std.debug.print("the tutorial list did not come back as it was after the second tutorial; the frames and the log are in {s}\n", .{root});
        return error.ListNotBack;
    }
}
