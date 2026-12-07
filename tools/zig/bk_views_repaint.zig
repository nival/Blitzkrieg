//! `bk-views repaint`: a 2003 sprite pack with its atlas painted over or cut, its
//! layout kept (docs/superpowers/specs/2026-10-26-camera-turn-design.md, "A snowed
//! fir, a bridge without its bank"). The pack's `.san` goes out byte for byte: the
//! sprites, their squares and the zero cross are the 2003 pack's, and only the three
//! atlases the engine picks from (`_h` ARGB8888, `_l` A1R5G5B5, `_c` DXT5) change,
//! each at the pixels the picture changes and nowhere else.
//!
//! Two kinds of picture:
//! - `<pack>.png`, the whole atlas painted again (the little winter fir with snow
//!   on its boughs). Its alpha must be the 2003 atlas's at every pixel: the outline,
//!   and with it the 2003 shadow and the cast, stay.
//! - `<pack>_cut.png`, a mask the size of the atlas: where it is opaque the 2003
//!   pixel is made clear (a bridge slab's painted bank). No colour changes.

const std = @import("std");
const formats = @import("bk_views_pack.zig");
pub const Image = formats.Image;

pub const Error = error{ NotADds, SizeDiffers, OutlineChanged, UnknownAtlas };

fn header(bytes: []const u8, bits: u32, fourcc: []const u8) Error![2]u32 {
    if (bytes.len < 128 or !std.mem.eql(u8, bytes[0..4], "DDS ")) return error.NotADds;
    const height = std.mem.readInt(u32, bytes[12..16], .little);
    const width = std.mem.readInt(u32, bytes[16..20], .little);
    if (fourcc.len != 0) {
        if (!std.mem.eql(u8, bytes[84..88], fourcc)) return error.UnknownAtlas;
        if (width % 4 != 0 or height % 4 != 0 or bytes.len < 128 + @as(usize, width) * height) return error.UnknownAtlas;
    } else {
        if (std.mem.readInt(u32, bytes[88..92], .little) != bits) return error.UnknownAtlas;
        if (bytes.len < 128 + @as(usize, width) * height * (bits / 8)) return error.UnknownAtlas;
    }
    return .{ width, height };
}

/// One DXT5 block of sixteen pixels (row by row) decoded.
pub fn decodeBlock(block: *const [16]u8) [16][4]u8 {
    var out: [16][4]u8 = undefined;
    var alphas: [8]u8 = undefined;
    alphas[0] = block[0];
    alphas[1] = block[1];
    const a0: usize = block[0];
    const a1: usize = block[1];
    if (a0 > a1) {
        for (2..8) |i| alphas[i] = @intCast(((8 - i) * a0 + (i - 1) * a1) / 7);
    } else {
        for (2..6) |i| alphas[i] = @intCast(((6 - i) * a0 + (i - 1) * a1) / 5);
        alphas[6] = 0;
        alphas[7] = 255;
    }
    const alpha_bits = std.mem.readInt(u48, block[2..8], .little);
    const c0 = std.mem.readInt(u16, block[8..10], .little);
    const c1 = std.mem.readInt(u16, block[10..12], .little);
    var colours: [4][3]u32 = undefined;
    colours[0] = from565(c0);
    colours[1] = from565(c1);
    for (0..3) |k| {
        colours[2][k] = (2 * colours[0][k] + colours[1][k]) / 3;
        colours[3][k] = (colours[0][k] + 2 * colours[1][k]) / 3;
    }
    const colour_bits = std.mem.readInt(u32, block[12..16], .little);
    for (0..16) |i| {
        const c = colours[@intCast((colour_bits >> @intCast(2 * i)) & 3)];
        out[i] = .{ @intCast(c[0]), @intCast(c[1]), @intCast(c[2]), alphas[@intCast((alpha_bits >> @intCast(3 * i)) & 7)] };
    }
    return out;
}

fn from565(c: u16) [3]u32 {
    const r: u32 = (c >> 11) & 31;
    const g: u32 = (c >> 5) & 63;
    const b: u32 = c & 31;
    return .{ (r * 255 + 15) / 31, (g * 255 + 31) / 63, (b * 255 + 15) / 31 };
}

fn to565(rgb: [3]u32) u16 {
    return @intCast((((rgb[0] * 31 + 127) / 255) << 11) | (((rgb[1] * 63 + 127) / 255) << 5) | ((rgb[2] * 31 + 127) / 255));
}

/// The alpha half of a DXT5 block for sixteen alphas: both ends and the six
/// steps between them, each pixel the nearest: clear and opaque come back
/// exactly, a soft edge within one step.
pub fn encodeAlpha(alphas: [16]u8) [8]u8 {
    var lo: u8 = 255;
    var hi: u8 = 0;
    for (alphas) |a| {
        lo = @min(lo, a);
        hi = @max(hi, a);
    }
    var out: [8]u8 = @splat(0);
    out[0] = hi;
    out[1] = lo;
    if (hi == lo) return out;
    var levels: [8]u32 = undefined;
    levels[0] = hi;
    levels[1] = lo;
    for (2..8) |i| levels[i] = @intCast(((8 - i) * @as(usize, hi) + (i - 1) * @as(usize, lo)) / 7);
    var bits: u48 = 0;
    for (alphas, 0..) |a, i| {
        var best: u48 = 0;
        var best_d: u32 = 256;
        for (levels, 0..) |level, k| {
            const d = if (level > a) level - a else a - level;
            if (d < best_d) {
                best_d = d;
                best = @intCast(k);
            }
        }
        bits |= best << @intCast(3 * i);
    }
    std.mem.writeInt(u48, out[2..8], bits, .little);
    return out;
}

/// The alpha half `own` with the pixels whose alpha in `alphas` is 0 made clear,
/// where the half already holds a clear level: only those pixels' indices change,
/// so a soft edge elsewhere in the block keeps its 2003 alphas to the bit. Null
/// where it holds none (encodeAlpha then writes the half anew).
pub fn clearAlpha(own: [8]u8, alphas: [16]u8) ?[8]u8 {
    const a0 = own[0];
    const a1 = own[1];
    const clear: u48 = if (a0 == 0) 0 else if (a1 == 0) 1 else if (a0 <= a1) 6 else return null;
    var bits = std.mem.readInt(u48, own[2..8], .little);
    for (alphas, 0..) |a, i| {
        if (a != 0) continue;
        bits = (bits & ~(@as(u48, 7) << @intCast(3 * i))) | (clear << @intCast(3 * i));
    }
    var out = own;
    std.mem.writeInt(u48, out[2..8], bits, .little);
    return out;
}

/// The colour half of a DXT5 block: the two ends and the two colours between
/// them, each pixel the nearest. The ends are tried three ways (the darkest and
/// the lightest opaque pixel; the least and the most of each channel; those
/// drawn in by a sixteenth) and the pair with the least squared error is kept,
/// then moved to the ends that fit its pixels' choices best (least squares)
/// while that lowers the error. Clear pixels do not weigh.
pub fn encodeColour(pixels: [16][4]u8) [8]u8 {
    var dark: [3]u32 = .{ 255, 255, 255 };
    var light: [3]u32 = .{ 0, 0, 0 };
    var least: [3]u32 = .{ 255, 255, 255 };
    var most: [3]u32 = .{ 0, 0, 0 };
    var dark_sum: u32 = 0;
    var light_sum: u32 = 0;
    var any = false;
    for (pixels) |p| {
        if (p[3] == 0) continue;
        const sum = @as(u32, p[0]) + p[1] + p[2];
        if (!any or sum < dark_sum) {
            dark_sum = sum;
            dark = .{ p[0], p[1], p[2] };
        }
        if (!any or sum > light_sum) {
            light_sum = sum;
            light = .{ p[0], p[1], p[2] };
        }
        for (0..3) |k| {
            least[k] = @min(least[k], p[k]);
            most[k] = @max(most[k], p[k]);
        }
        any = true;
    }
    if (!any) return @splat(0);
    var in_least: [3]u32 = undefined;
    var in_most: [3]u32 = undefined;
    for (0..3) |k| {
        const inset = (most[k] - least[k]) / 16;
        in_least[k] = least[k] + inset;
        in_most[k] = most[k] - inset;
    }
    var best: [8]u8 = undefined;
    var best_error: u64 = std.math.maxInt(u64);
    for ([_][2][3]u32{ .{ light, dark }, .{ most, least }, .{ in_most, in_least } }) |ends| {
        const tried = fitColour(pixels, to565(ends[0]), to565(ends[1]));
        if (tried.err < best_error) {
            best_error = tried.err;
            best = tried.half;
        }
    }
    for (0..4) |_| {
        const tried = refit(pixels, best) orelse break;
        if (tried.err >= best_error) break;
        best_error = tried.err;
        best = tried.half;
    }
    return best;
}

/// The half whose ends fit, by least squares, the choice each opaque pixel made
/// in `half` (a pixel's colour is a known mix of the two ends); null where the
/// pixels chose one colour only.
fn refit(pixels: [16][4]u8, half: [8]u8) ?struct { half: [8]u8, err: u64 } {
    const swapped = std.mem.readInt(u16, half[0..2], .little) <= std.mem.readInt(u16, half[2..4], .little);
    if (swapped) return null; // equal ends: one colour
    const bits = std.mem.readInt(u32, half[4..8], .little);
    const share = [4]f64{ 1.0, 0.0, 2.0 / 3.0, 1.0 / 3.0 }; // of the first end
    var aa: f64 = 0;
    var ab: f64 = 0;
    var bb: f64 = 0;
    var ax: [3]f64 = .{ 0, 0, 0 };
    var bx: [3]f64 = .{ 0, 0, 0 };
    for (pixels, 0..) |px, i| {
        if (px[3] == 0) continue;
        const a = share[@intCast((bits >> @intCast(2 * i)) & 3)];
        const b = 1.0 - a;
        aa += a * a;
        ab += a * b;
        bb += b * b;
        for (0..3) |k| {
            ax[k] += a * @as(f64, @floatFromInt(px[k]));
            bx[k] += b * @as(f64, @floatFromInt(px[k]));
        }
    }
    const det = aa * bb - ab * ab;
    if (@abs(det) < 1e-9) return null;
    var ends: [2][3]u32 = undefined;
    for (0..3) |k| {
        ends[0][k] = @intFromFloat(std.math.clamp(@round((ax[k] * bb - bx[k] * ab) / det), 0, 255));
        ends[1][k] = @intFromFloat(std.math.clamp(@round((bx[k] * aa - ax[k] * ab) / det), 0, 255));
    }
    const tried = fitColour(pixels, to565(ends[0]), to565(ends[1]));
    return .{ .half = tried.half, .err = tried.err };
}

/// The colour half with the ends c0 and c1 (the greater first, as DXT5 reads
/// four colours either way) and its squared error over the opaque pixels.
fn fitColour(pixels: [16][4]u8, end0: u16, end1: u16) struct { half: [8]u8, err: u64 } {
    const c0 = @max(end0, end1);
    const c1 = @min(end0, end1);
    var out: [8]u8 = @splat(0);
    std.mem.writeInt(u16, out[0..2], c0, .little);
    std.mem.writeInt(u16, out[2..4], c1, .little);
    var colours: [4][3]u32 = undefined;
    colours[0] = from565(c0);
    colours[1] = from565(c1);
    for (0..3) |k| {
        colours[2][k] = (2 * colours[0][k] + colours[1][k]) / 3;
        colours[3][k] = (colours[0][k] + 2 * colours[1][k]) / 3;
    }
    var bits: u32 = 0;
    var total: u64 = 0;
    for (pixels, 0..) |p, i| {
        var best: u32 = 0;
        var best_d: u32 = std.math.maxInt(u32);
        for (colours, 0..) |c, k| {
            var d: u32 = 0;
            for (0..3) |j| {
                const diff = if (c[j] > p[j]) c[j] - p[j] else p[j] - c[j];
                d += diff * diff;
            }
            if (d < best_d) {
                best_d = d;
                best = @intCast(k);
            }
        }
        bits |= best << @intCast(2 * i);
        if (p[3] != 0) total += best_d;
    }
    std.mem.writeInt(u32, out[4..8], bits, .little);
    return .{ .half = out, .err = total };
}

pub const Atlases = struct { h: []u8, l: []u8, c: []u8, changed: usize };

/// The three atlases with the pixels of `painted` where it differs from the
/// 2003 `_h` atlas (`cut` false: its alpha must be the 2003 one's everywhere), or
/// with the 2003 pixels made clear where `painted` is opaque (`cut` true). A
/// pixel, or a DXT5 block, that the picture does not change keeps its bytes.
pub fn lay(gpa: std.mem.Allocator, h_2003: []const u8, l_2003: []const u8, c_2003: []const u8, painted: Image, cut: bool) !Atlases {
    const size = try header(h_2003, 32, "");
    const size_l = try header(l_2003, 16, "");
    const size_c = try header(c_2003, 0, "DXT5");
    const w: usize = size[0];
    const ht: usize = size[1];
    if (painted.width != size[0] or painted.height != size[1] or size_l[0] != size[0] or size_l[1] != size[1] or size_c[0] != size[0] or size_c[1] != size[1]) return error.SizeDiffers;
    const h = try gpa.dupe(u8, h_2003);
    const l = try gpa.dupe(u8, l_2003);
    const c = try gpa.dupe(u8, c_2003);
    const touched = try gpa.alloc(bool, (w / 4) * (ht / 4));
    defer gpa.free(touched);
    @memset(touched, false);
    var changed: usize = 0;
    for (0..ht) |y| for (0..w) |x| {
        const i = y * w + x;
        const old = h[128 + 4 * i ..][0..4]; // B, G, R, A
        const p = painted.pixels[i];
        var new: [4]u8 = old.*;
        if (cut) {
            if (p[3] > 127 and old[3] != 0) new[3] = 0;
        } else {
            if ((p[3] > 127) != (old[3] > 127)) return error.OutlineChanged;
            if (p[3] > 127) new = .{ p[2], p[1], p[0], old[3] };
        }
        if (std.mem.eql(u8, &new, old)) continue;
        changed += 1;
        old.* = new;
        // The 16-bit atlas: its own alpha bit (cleared by a cut), the colour at five bits a channel.
        const word = std.mem.readInt(u16, l[128 + 2 * i ..][0..2], .little);
        const colour: u16 = (@as(u16, new[2] >> 3) << 10) | (@as(u16, new[1] >> 3) << 5) | (new[0] >> 3);
        std.mem.writeInt(u16, l[128 + 2 * i ..][0..2], if (cut) word & 0x7fff else (word & 0x8000) | colour, .little);
        touched[(y / 4) * (w / 4) + x / 4] = true;
    };
    for (touched, 0..) |t, b| {
        if (!t) continue;
        const bx = (b % (w / 4)) * 4;
        const by = (b / (w / 4)) * 4;
        const block = c[128 + 16 * b ..][0..16];
        if (cut) {
            // the block's own alphas, the cut pixels cleared; its colours stay
            const own = decodeBlock(block);
            var alphas: [16]u8 = undefined;
            for (0..16) |k| {
                const a = h[128 + 4 * ((by + k / 4) * w + bx + k % 4) + 3];
                alphas[k] = if (a == 0) 0 else own[k][3];
            }
            block[0..8].* = clearAlpha(block[0..8].*, alphas) orelse encodeAlpha(alphas);
        } else {
            // no alpha changes: the alpha half stays, the colours are written anew
            var pixels: [16][4]u8 = undefined;
            for (0..16) |k| {
                const q = h[128 + 4 * ((by + k / 4) * w + bx + k % 4) ..][0..4];
                pixels[k] = .{ q[2], q[1], q[0], q[3] };
            }
            block[8..16].* = encodeColour(pixels);
        }
    }
    return .{ .h = h, .l = l, .c = c, .changed = changed };
}
