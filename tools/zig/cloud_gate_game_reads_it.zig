//! The hold a live cloud sync puts on the profile, on the real Game. A sync
//! run may still replace the profile's saves, so while one is live nothing
//! that reads or writes them starts: the menu's entries behind which a game
//! starts or loads are greyed out and their messages dropped, and a save
//! named on the command line waits at the main menu. Both go on when the run
//! settles. The indicator's skip asks the run to stop, and both go on when it
//! has stopped, not at the click: until then rclone may still be writing.
//!
//! Everything runs against a local-filesystem remote in the scratch folder,
//! never a real cloud: the credentials name rclone's `local` backend with the
//! scratch `c` folder as the remote root, and the rclone is the one the
//! install ships beside the Game. The sync is slow by rclone's own means and
//! no other: `RCLONE_BWLIMIT` in the Game's environment, which the daemon it
//! starts inherits, and files sized for that limit. Nothing in the Game waits
//! for the test's sake. Five launches of the profile `CG`:
//!
//! - save: a mission on a shipped map without cloud sync, saved as `held.sav`;
//!   the options are set for the launches after it (Cloud.Provider `local`,
//!   Cloud.Sync.OnStartup on). The credentials are written only afterwards,
//!   so this launch syncs nothing.
//! - line-settle: `-held.sav` on the command line. The startup sync is the
//!   profile's pairing, slowed to about `settle_seconds`. The load is held,
//!   the menu's New game and Load game drop their messages, and the load
//!   starts by itself when the run settles.
//! - menu-settle: a file only the remote has makes the startup sync a slow
//!   pull. Load game is held; once the run has settled the same message opens
//!   the load menu, and the save loads through the load dialog.
//! - line-skip: `-held.sav` again, behind a pull that would take minutes. The
//!   indicator is clicked, and the load starts once the cancelled run has
//!   settled.
//! - menu-skip: the same pull. Load game is held, the indicator is clicked,
//!   the entries come back once the cancelled run has settled, and the save
//!   loads through the load dialog.
//!
//! The trace lines are the measurement: the Game's own `CICLoad::Exec` lines
//! say when a load starts and that it ended, the cloud sync's lines when the
//! run was live, settled or skipped, and each launch must show them in the
//! one order that holds. A frame shot while the hold is on and one after it
//! measure the greyed entries by their text's colour. The Game runs from the
//! scratch folder with HOME, XDG_*, BK_USER_ROOT and BK_PROFILES_ROOT there,
//! so the user's profiles, settings, short links and cloud setup are never
//! touched; the logs stay in zig-out/local-test/cg. BK_CLOUD_GATE_GAME names
//! the installed Game; `zig build cloud-gate-game-reads-it` sets it.
const std = @import("std");
const timed_run = @import("timed_run.zig");
const l10n_measure = @import("l10n_measure.zig");
const testing = std.testing;

const scratch = "zig-out/local-test/cg";
const profile = "CG";
const save = "held.sav";
/// A shipped map with nothing on it: quick to start, save and load.
const map = "river3d.xml";
/// MAIN_COMMAND_SAVE.
const save_command = "268501012";

/// How long a sync that is to settle is made to take, from the daemon's
/// start. It has to outlast the Game's startup and the menu's first hundred
/// frames; a launch whose sync settled before them fails by its missing
/// "held" lines, never by passing.
const settle_seconds = 40;
/// The limit for the pulls, in bytes a second, and the files that take
/// `settle_seconds` and about ten minutes at it.
const pull_rate = 16 * 1024;
const settle_pad_bytes = pull_rate * settle_seconds;
const endless_pad_bytes = pull_rate * 600;

const begun = "cloud sync: startup sync begun for \"" ++ profile ++ "\"";
const load_held = "cloud sync: load of \"" ++ save ++ "\" held while the startup sync is live";
const menu_holds = "cloud sync: the menu holds its profile entries";
const menu_gives_back = "cloud sync: the menu gives back its profile entries";
const new_game_held = "cloud sync: menu entry 10002 held while the sync is live";
const load_game_held = "cloud sync: menu entry 10004 held while the sync is live";
const skip_requested = "cloud sync: skip to offline requested";
/// A cancelled run settles as failed.
const sync_failed = "cloud sync: sync failed:";
const load_begins = "LOADTRACE: CICLoad::Exec begin";
const load_ends = "LOADTRACE: CICLoad::Exec end";

/// The main menu's Load game (10004) and New game (10002) while the run is
/// live, with a shot between them.
const held_entries = "60:msg=10004,80:shot,100:msg=10002,";
/// The exit after a load: once the loaded mission is there, and a moment
/// later. A plain `t` entry will not do. A load restores the save's absolute
/// time, here two seconds, and the entry would wait for the clock to climb
/// back to where the menu had left it: half a minute after a sync of forty
/// seconds.
const exit_after_load = "vAreWeInMission=1:var=CloudGate.Loaded=1,t300:exit";
/// Load game, the load menu's Load game (10002), the dialog's OK on the save
/// it selects, and the exit.
const load_by_menu = "msg=10004,t700:msg=10002,t1500:ok," ++ exit_after_load;
/// The indicator (element 21001) is 640x50 with its lower edge 54 above the
/// bottom of the 1024x768 canvas, (10, 664) to (650, 714); its one line of
/// text is drawn across the middle.
const skip_click = "click=60x690";
/// What a skip launch needs to leave. A load restores the save's global
/// vars, the save counter among them, which the main loop reads as a save of
/// this session: it begins a sync at the exit, here against the pull that
/// would take ten minutes. The shutdown screen's own skip (its Cancel) cuts
/// it short; it takes the request once its notice is up, hence the repeats.
const leave_exit_sync = ",vCloudSync.ExitSync=1:cancel,t100:cancel,t100:cancel,t100:cancel";

fn envValue(allocator: std.mem.Allocator, key: []const u8) !?[]const u8 {
    var environ = try testing.environ.createMap(allocator);
    const value = environ.get(key) orelse return null;
    return try allocator.dupe(u8, value);
}

test "a live startup sync holds a load, from the menu and from the command line, until the run has settled, skipped or not" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const game = (try envValue(allocator, "BK_CLOUD_GATE_GAME")) orelse {
        std.debug.print("BK_CLOUD_GATE_GAME is not set: run zig build cloud-gate-game-reads-it\n", .{});
        return error.MissingGame;
    };
    const cwd = std.Io.Dir.cwd();
    const root = try std.fs.path.join(allocator, &.{ try std.process.currentPathAlloc(io, allocator), scratch });
    cwd.deleteTree(io, scratch) catch {};
    const user = try std.fs.path.join(allocator, &.{ root, "u" });
    const cloud = try std.fs.path.join(allocator, &.{ root, "c" });
    const profile_dir = try std.fs.path.join(allocator, &.{ user, "profiles", profile });
    const remote_dir = try std.fs.path.join(allocator, &.{ cloud, "profiles", profile });
    try cwd.createDirPath(io, profile_dir);
    try cwd.createDirPath(io, cloud);

    // save: the mission, its save, and the options the next launches start with.
    {
        const schedule = "g2000:cmdc=" ++ save_command ++ "=" ++ save ++ ";0,g1000:set=Cloud.Provider=local,g100:set=Cloud.Sync.OnStartup=ON,g500:exit";
        const log = try runGame(io, allocator, game, root, user, "save", schedule, &.{map}, &.{});
        try testing.expectEqual(@as(usize, 0), std.mem.count(u8, log, "cloud sync: startup sync begun"));
    }
    const save_bytes = try fileSize(io, allocator, profile_dir, "saves/" ++ save);
    try testing.expect(save_bytes > 4096);

    // The local backend, rooted at the scratch cloud folder. No secrets.
    const document = try std.fmt.allocPrint(
        allocator,
        "{{\"backend\":\"local\",\"remote_root\":{f},\"fingerprint\":\"local:#cloud-gate-test\"," ++
            "\"options\":{{}},\"secret_options\":[],\"password_options\":[],\"rclone_path\":null}}",
        .{std.json.fmt(cloud, .{})},
    );
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ user, "profiles", "cloud.credentials" }), .data = document });

    // line-settle: the pairing uploads the profile at a limit that makes it
    // take `settle_seconds`.
    {
        const upload = try treeBytes(io, allocator, profile_dir);
        const limit = try std.fmt.allocPrint(allocator, "{d}B", .{@max(upload / settle_seconds, 256)});
        const schedule = held_entries ++ "vCloudSync.State=4:var=CloudGate.Settled=1," ++ exit_after_load;
        const log = try runGame(io, allocator, game, root, user, "line-settle", schedule, &.{"-" ++ save}, &.{.{ "RCLONE_BWLIMIT", limit }});
        try expectOrder(log, "line-settle", &.{ begun, load_held, menu_holds, load_game_held, new_game_held, "cloud sync: sync finished (paired)", "cloud sync: held load of \"" ++ save ++ "\" begun, the sync settled", load_begins, load_ends });
        try expectOneLoad(log, "line-settle");
        std.debug.print("line-settle: {d} bytes paired at {s}/s; the load was held for at least {d} menu frames and began when the sync settled\n", .{ upload, limit, try heldFrames(log, "cloud sync: sync finished (paired)") });
        try expectFile(io, allocator, remote_dir, "saves/" ++ save, save_bytes);
    }

    // menu-settle: a file of the other machine's, pulled at the limit.
    const limit = std.fmt.comptimePrint("{d}B", .{pull_rate});
    try writeZeros(io, allocator, remote_dir, "pad_settle.bin", settle_pad_bytes);
    {
        const schedule = held_entries ++ "vCloudSync.State=4:" ++ load_by_menu;
        const log = try runGame(io, allocator, game, root, user, "menu-settle", schedule, &.{}, &.{.{ "RCLONE_BWLIMIT", limit }});
        try expectOrder(log, "menu-settle", &.{ begun, menu_holds, load_game_held, new_game_held, "cloud sync: sync finished (synced)", menu_gives_back, load_begins, load_ends });
        try expectOneLoad(log, "menu-settle");
        // Held once: the same message after the settle opened the load menu.
        try testing.expectEqual(@as(usize, 1), std.mem.count(u8, log, load_game_held));
        std.debug.print("menu-settle: Load game was held for at least {d} menu frames and loaded the save once the sync had settled\n", .{try heldFrames(log, "cloud sync: sync finished (synced)")});
        try expectFile(io, allocator, profile_dir, "pad_settle.bin", settle_pad_bytes);
        try expectGreyed(io, allocator, user, "80", true);
    }

    // The pull the skips cut short: ten minutes of it.
    try writeZeros(io, allocator, remote_dir, "pad_endless.bin", endless_pad_bytes);

    // line-skip: the held load starts when the skipped run has stopped, after
    // the click and not with it.
    {
        const schedule = "60:msg=10004,t1500:" ++ skip_click ++ "," ++ exit_after_load ++ leave_exit_sync;
        const log = try runGame(io, allocator, game, root, user, "line-skip", schedule, &.{"-" ++ save}, &.{.{ "RCLONE_BWLIMIT", limit }});
        try expectOrder(log, "line-skip", &.{ begun, load_held, menu_holds, load_game_held, skip_requested, sync_failed, "cloud sync: held load of \"" ++ save ++ "\" begun, the skipped sync has stopped", load_begins, load_ends });
        try expectOneLoad(log, "line-skip");
        // The run was cut short, not finished: the load did not wait it out.
        try testing.expectEqual(@as(usize, 0), std.mem.count(u8, log, "cloud sync: sync finished"));
    }

    // menu-skip: the entries come back when the skipped run has stopped, and
    // the save loads. The schedule follows the run's end (state 5, failed: a
    // cancelled run), not a guess at how long the stop takes.
    {
        const schedule = "60:msg=10004,t1500:" ++ skip_click ++ ",vCloudSync.State=5:var=CloudGate.Stopped=1,t300:shot,t300:" ++ load_by_menu ++ leave_exit_sync;
        const log = try runGame(io, allocator, game, root, user, "menu-skip", schedule, &.{}, &.{.{ "RCLONE_BWLIMIT", limit }});
        // The main loop cancels the run on the pass after the click; the menu
        // gives its entries back only once that run has settled.
        try expectOrder(log, "menu-skip", &.{ begun, menu_holds, load_game_held, skip_requested, sync_failed, menu_gives_back, load_begins, load_ends });
        try expectOneLoad(log, "menu-skip");
        try testing.expectEqual(@as(usize, 1), std.mem.count(u8, log, load_game_held));
        try testing.expectEqual(@as(usize, 0), std.mem.count(u8, log, "cloud sync: sync finished"));
        try expectGreyed(io, allocator, user, "t300", false);
    }
    // The pull never finished, so the file never arrived.
    const pad_path = try std.fs.path.join(allocator, &.{ profile_dir, "pad_endless.bin" });
    try testing.expectError(error.FileNotFound, cwd.statFile(io, pad_path, .{}));
}

/// Runs the Game in the scratch user folder under `schedule`, with `extra`
/// arguments (a map, a save) and `env` added to its environment; it must exit
/// 0 without a leak. Its output is kept as `<name>.log`.
fn runGame(io: std.Io, allocator: std.mem.Allocator, game: []const u8, root: []const u8, user: []const u8, name: []const u8, schedule: []const u8, extra: []const []const u8, env: []const [2][]const u8) ![]const u8 {
    const cwd = std.Io.Dir.cwd();
    const log_path = try std.fmt.allocPrint(allocator, "{s}/{s}.log", .{ root, name });
    var environ = try testing.environ.createMap(allocator);
    try environ.put("HOME", user);
    try environ.put("XDG_DATA_HOME", try std.fs.path.join(allocator, &.{ user, "xdg-data" }));
    try environ.put("XDG_CONFIG_HOME", try std.fs.path.join(allocator, &.{ user, "xdg-config" }));
    try environ.put("XDG_CACHE_HOME", try std.fs.path.join(allocator, &.{ user, "xdg-cache" }));
    try environ.put("XDG_STATE_HOME", try std.fs.path.join(allocator, &.{ user, "xdg-state" }));
    try environ.put("BK_USER_ROOT", user);
    try environ.put("BK_PROFILES_ROOT", try std.fs.path.join(allocator, &.{ user, "profiles" }));
    try environ.put("BK_MODS_ROOT", try std.fs.path.join(allocator, &.{ root, "mods" }));
    try environ.put("BK_MEM_REPORT", "count");
    try environ.put("BK_DEBUG_LOG", "1");
    try environ.put("BK_NO_HELP", "1");
    // A copy made on the server's side (a clone on a file system that has
    // them) would pass the limit by; every transfer goes through rclone.
    try environ.put("RCLONE_DISABLE", "copy");
    for (env) |pair| try environ.put(pair[0], pair[1]);
    try environ.put("BK_AUTO_UI", schedule);
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(allocator, &.{ game, "-windowed", "-mode=1024x768", "-profile=" ++ profile });
    try argv.appendSlice(allocator, extra);
    const result = try timed_run.run(allocator, io, .{
        .argv = argv.items,
        .cwd = .{ .path = user },
        .environ_map = &environ,
        .timeout = .{ .duration = .{ .raw = .fromSeconds(180), .clock = .awake } },
    });
    const log = try std.mem.concat(allocator, u8, &.{ result.stdout, result.stderr });
    try cwd.writeFile(io, .{ .sub_path = log_path, .data = log });
    if (!result.term.success()) {
        std.debug.print("Game ({s}) ended {any}; its output is in {s}\n", .{ name, result.term, log_path });
        return error.GameFailed;
    }
    try l10n_measure.expectNoLeak(log, log_path);
    return log;
}

/// Every line of `lines` is in `log`, each after the one before it.
fn expectOrder(log: []const u8, name: []const u8, lines: []const []const u8) !void {
    var from: usize = 0;
    for (lines, 0..) |line, index| {
        if (std.mem.indexOfPos(u8, log, from, line)) |at| {
            from = at + line.len;
            continue;
        }
        if (std.mem.indexOf(u8, log, line) == null) {
            std.debug.print("{s}: no \"{s}\" line; the Game's output is in " ++ scratch ++ "/{s}.log\n", .{ name, line, name });
            return error.LineMissing;
        }
        std.debug.print("{s}: \"{s}\" comes before \"{s}\"; the Game's output is in " ++ scratch ++ "/{s}.log\n", .{ name, line, lines[index - 1], name });
        return error.WrongOrder;
    }
}

/// One load, and it began after everything `expectOrder` put before it: a
/// second `CICLoad::Exec begin` would be a load that started while held.
fn expectOneLoad(log: []const u8, name: []const u8) !void {
    const loads = std.mem.count(u8, log, load_begins);
    if (loads == 1) return;
    std.debug.print("{s}: {d} loads began, expected 1; the Game's output is in " ++ scratch ++ "/{s}.log\n", .{ name, loads, name });
    return error.WrongLoadCount;
}

/// The frames the main menu ran between the first held message and `until`,
/// from the harness's own frame lines: how long the hold was seen to last.
fn heldFrames(log: []const u8, until: []const u8) !u32 {
    const first = std.mem.indexOf(u8, log, "BK_AUTO_UI: frame 60 action") orelse return error.LineMissing;
    const settled = std.mem.indexOfPos(u8, log, first, until) orelse return error.LineMissing;
    const marker = "BK_AUTO_UI: frame ";
    const last = std.mem.lastIndexOf(u8, log[0..settled], marker) orelse return error.LineMissing;
    var digits = std.mem.tokenizeScalar(u8, log[last + marker.len .. settled], ' ');
    const frame = try std.fmt.parseInt(u32, digits.next() orelse return error.LineMissing, 10);
    return frame - 60;
}

/// The main menu's New game and Load game rows in the shot `<key>`. A held
/// entry keeps its plate and draws its label in the disabled grey (0x999999)
/// in place of the menu's gold (0xffbe34): the label's colour is the only
/// thing it draws differently, so that is what is counted. The plate has some
/// pixels near that grey, the same in every row; Multiplayer, the row between
/// the two and never held, gives their count. The menu (element 2000) is 400
/// wide at (610, 267), its rows 50 high and 65 apart.
fn expectGreyed(io: std.Io, allocator: std.mem.Allocator, user: []const u8, key: []const u8, held: bool) !void {
    const shot_path = try std.fmt.allocPrint(allocator, "{s}/autoshot_{s}_{d}x{d}.rgba", .{ user, key, shot_width, shot_height });
    const pixels = std.Io.Dir.cwd().readFileAlloc(io, shot_path, allocator, .limited(shot_width * shot_height * 4 + 1)) catch |err| {
        std.debug.print("{s}: {s}\n", .{ shot_path, @errorName(err) });
        return err;
    };
    try testing.expectEqual(@as(usize, shot_width * shot_height * 4), pixels.len);
    const free = rowColours(pixels, 332);
    std.debug.print("shot {s}, Multiplayer: {d} grey and {d} gold pixels\n", .{ key, free.grey, free.gold });
    if (free.gold < 15) {
        std.debug.print("shot {s}: Multiplayer is not in the menu's gold; the shot is {s}\n", .{ key, shot_path });
        return error.WrongEntryColour;
    }
    const rows = [_]struct { name: []const u8, top: usize }{ .{ .name = "New game", .top = 267 }, .{ .name = "Load game", .top = 397 } };
    for (rows) |row| {
        const colours = rowColours(pixels, row.top);
        std.debug.print("shot {s}, {s}: {d} grey and {d} gold pixels\n", .{ key, row.name, colours.grey, colours.gold });
        const as_expected = if (held)
            colours.gold <= 3 and colours.grey >= free.grey + 40
        else
            colours.gold >= 15 and colours.grey <= free.grey + 15;
        if (!as_expected) {
            std.debug.print("shot {s}, {s}: expected a {s} label; the shot is {s}\n", .{ key, row.name, if (held) "grey" else "gold", shot_path });
            return error.WrongEntryColour;
        }
    }
}

const shot_width = 1024;
const shot_height = 768;

/// The pixels of a menu row within ten of the disabled grey and of the gold.
fn rowColours(pixels: []const u8, top: usize) struct { grey: usize, gold: usize } {
    var grey: usize = 0;
    var gold: usize = 0;
    for (top..top + 50) |y| {
        for (610..1010) |x| {
            const pixel = pixels[(y * shot_width + x) * 4 ..][0..3];
            if (near(pixel, .{ 0x99, 0x99, 0x99 })) grey += 1;
            if (near(pixel, .{ 0xff, 0xbe, 0x34 })) gold += 1;
        }
    }
    return .{ .grey = grey, .gold = gold };
}

fn near(pixel: *const [3]u8, colour: [3]u8) bool {
    for (pixel, colour) |got, want| {
        if (@abs(@as(i32, got) - @as(i32, want)) > 10) return false;
    }
    return true;
}

fn writeZeros(io: std.Io, allocator: std.mem.Allocator, dir: []const u8, name: []const u8, len: usize) !void {
    const zeros = try allocator.alloc(u8, len);
    @memset(zeros, 0);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(allocator, &.{ dir, name }), .data = zeros });
}

fn fileSize(io: std.Io, allocator: std.mem.Allocator, dir: []const u8, name: []const u8) !u64 {
    const file_path = try std.fs.path.join(allocator, &.{ dir, name });
    const stat = std.Io.Dir.cwd().statFile(io, file_path, .{}) catch |err| {
        std.debug.print("{s}: {s}\n", .{ file_path, @errorName(err) });
        return err;
    };
    return stat.size;
}

fn expectFile(io: std.Io, allocator: std.mem.Allocator, dir: []const u8, name: []const u8, expected: u64) !void {
    const size = try fileSize(io, allocator, dir, name);
    if (size == expected) return;
    std.debug.print("{s}/{s} is {d} bytes, expected {d}\n", .{ dir, name, size, expected });
    return error.FileDiffers;
}

/// The bytes a pairing uploads: every file of the profile but its config,
/// which the sync leaves on the machine.
fn treeBytes(io: std.Io, allocator: std.mem.Allocator, dir_path: []const u8) !u64 {
    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(allocator);
    defer walker.deinit();
    var total: u64 = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or std.mem.eql(u8, entry.path, "config.cfg")) continue;
        total += (try dir.statFile(io, entry.path, .{})).size;
    }
    return total;
}
