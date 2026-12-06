const std = @import("std");

pub const Family = enum {
    ui,
    unlit,
    alpha_test,
    alpha_blend,
    particle,
    lightmap,
    lit,
    stencil,
    shadow,
    water,
    special,
};

pub const ShaderEffect = enum { textured, untextured, ui, land, land_ground, text, unlit, unlit_textured, alpha_test, transparent_multiply, transparent_alpha, transparent_additive, particle_additive, particle_modulate, lightmap_modulate, lightmap_complement, lighting, stencil_write, stencil_test, shadow_sprite, shadow_mesh, water, water_single, water_alpha, special_video, special_transform, special_depth };
pub const BlendMode = enum { replace, multiply, straight_alpha, additive };
pub const FogMode = enum { none, linear };

// How an effect combines its two texture stages, read off the D3DTSS_* states
// CGraphicsEngine::SetShadingEffect programs:
//   101  stage0 = tileset MODULATE diffuse, stage1 = noise MODULATE current,
//        alpha from stage0        -> the noise shades the ground
//   100  stage0 = tileset MODULATE diffuse, stage1 colour = CURRENT and
//        alpha = crosset texture  -> the crosset masks a tile transition
//   102  identical stage setup to 100, alpha blended
//   104  stage0 = noise SELECTARG1 (no diffuse), stage1 alpha = crosset,
//        plus ALPHAREF 50 GREATEREQUAL
pub const Combine = enum(u32) { single = 0, modulate_second = 1, mask_alpha = 2, mask_alpha_test = 3 };

// Whether an effect turns the stage-0 texture matrix on. CGraphicsEngine sets
// D3DTTFF_COUNT2 for 303, the flowing river layers, and D3DTTFF_DISABLE for 304,
// which exists only to turn it back off again.
pub fn usesTextureTransform(id: u32) bool {
    const spec = find(id) orelse return false;
    return (spec.fixed_state_overrides & state_texture_transform) != 0;
}

// Stage-0 D3DTSS_COLOROP. Nearly every effect MODULATEs the texture with the
// diffuse colour, but CGraphicsEngine::SetShadingEffect gives 20 -- the vehicle
// tracks -- D3DTOP_ADD against SRCBLEND=DESTCOLOR/DESTBLEND=ZERO. That pairing
// is how a track fades: the multiply darkens the ground by the texture, and as
// the trace ages its vertex colour brightens toward white until the sum
// saturates and the multiply leaves the ground untouched. Drawn as MODULATE and
// REPLACE instead, the tracks appeared as the raw black and white texture and
// never faded.
// D3DRS_ALPHAREF for the effects that enable D3DRS_ALPHATESTENABLE, every one of
// them with D3DCMP_GREATEREQUAL. There is no fixed-function alpha test here, so
// the fragment shader discards below this value. Without the discard the fully
// transparent corners of a tree or grass sprite were still shaded and still
// wrote depth, so the sprite's quad cut a square out of whatever stood behind
// it. 104 is left to textured_dual.hlsl, which tests the crosset's alpha rather
// than the final one.
pub fn alphaRefFor(id: u32) u8 {
    return switch (id) {
        1 => 200,
        13 => 10,
        12 => 5,
        111, 200 => 50,
        3, 8, 10, 19, 21, 303, 305, 306, 307 => 1,
        else => 0,
    };
}

// CGraphicsEngine::SetShadingEffect applies each effect as a delta over the
// current D3D render state, so 110 opens the shadow pass, 111 and 112 draw
// inside it, and 113 closes it again. Only the effects that actually write
// D3DRS_STENCILENABLE report a change here; the rest inherit.
//
// The pass exists because a shadow must darken each pixel exactly once.
// STENCILFUNC EQUAL against a reference of 0 with STENCILPASS INCRSAT lets the
// first fragment through and stamps the pixel, so every later fragment covering
// it fails the test. Without it, overlapping silhouette polygons -- a hull, its
// turret and its gun -- compound at MESH_SHADOW_DENSITY 0.5 into 0.75, then
// 0.875, and the vehicle wears a dark blot.
pub const StencilMode = enum(u32) { off = 0, darken_once = 1 };

pub fn stencilChangeFor(id: u32) ?StencilMode {
    return switch (id) {
        6, 110 => .darken_once,
        7, 113 => .off,
        else => null,
    };
}

// D3DRS_ZENABLE, likewise a delta. 110 drops the depth test for the shadow pass
// and 113 restores it; 200 draws its additive sprites without one.
pub fn depthTestChangeFor(id: u32) ?bool {
    return switch (id) {
        110, 113 => id == 113,
        200 => false,
        else => null,
    };
}

// D3DSAMP_MAGFILTER/MINFILTER for stage 0, straight from SetupShaders. This is
// applied per effect, like every other render state: the GPU path only had an
// explicit set_sampler call, which text used to switch to linear and nothing
// ever switched back, so every sprite and terrain tile drawn after the first
// string in a frame got filtered and bled across its atlas neighbours.
// An effect that leaves the sampler alone inherits the previous one.
pub fn linearFilterChangeFor(id: u32) ?bool {
    return switch (id) {
        // 100 draws the terrain crosses - the masks that blend one tile type
        // into another - and SetupShaders gives it POINT. It was missing here,
        // so the pass inherited whatever the previous effect left, normally
        // linear, and the mask bled across its atlas cell.
        // 3 must stay POINT: it is shared by the world sprite passes
        // (units, buildings, objects at SceneDraw.cpp's DrawSprites sites),
        // whose quads carry the point-era half-texel shift correction, so a
        // linear filter bled their atlas neighbours into each other as grid
        // marks (round-6 in-game report). The UI window art draws under 305
        // instead -- a clone of 3 with the linear filter -- which is safe
        // there because VisitUIRects normalizes the legacy max UV (one
        // texel past the last texel's center) back onto that center, so
        // filtered taps never leave the mapped atlas cell.
        1, 3, 14, 100, 111, 306, 307, 400 => false,
        2, 4, 5, 8, 9, 10, 12, 15, 16, 17, 19, 20, 21, 101, 102, 103, 104, 112, 200, 303, 305 => true,
        else => null,
    };
}

/// D3DRS_ALPHABLENDENABLE and the two blend factors are render states like any
/// other, so an effect that never writes them leaves the previous blend in
/// place. Returns null for those, and the effect's own blend for the rest.
///
/// This is what drew a dark box over every explosion. Flashes are drawn as
///     SetShadingEffect( 16 );   // SRCBLEND=SRCALPHA, DESTBLEND=ONE
///     SetShadingEffect( 22 );   // ZWRITEENABLE=false, and nothing else
///     DrawSprites( spriteFlashes );
/// and 22 carried a blend of its own here, so it replaced 16's additive blend
/// with straight alpha. effects\sprites\flash\1_h.dds is a greyscale radial
/// glow that is opaque on all 4096 texels - it has no alpha channel to shape
/// it, because it is meant to be added, where black contributes nothing.
/// Blended as straight alpha at the sprite's ~0.3 vertex alpha, those black
/// corners darkened the ground to about 0.7 of itself: a hard edged rectangle
/// the size of the flash quad, on explosions and fire only, worst over snow.
pub fn blendChangeFor(id: u32) ?BlendMode {
    return switch (id) {
        // Pure deltas in SetupShaders: Z write, stencil, or the texture
        // transform, and never a blend state.
        6, 7, 11, 18, 22, 23, 110, 113, 300, 302, 304 => null,
        else => if (find(id)) |spec| spec.blend else null,
    };
}

pub const ColorOp = enum(u32) { modulate = 0, add = 1 };

/// The stage-0 colour the fixed function pipeline produces, given the sampled
/// texel and the interpolated diffuse. The shaders branch on g_stage.x to do
/// exactly this; it lives here so the composition itself is testable, because
/// getting it wrong is invisible in a state table and very visible on screen.
/// D3DTOP_ADD pairs with D3DTOP_SELECTARG1 on alpha, which takes the texture's.
pub fn stageColor(id: u32, texel: [4]f32, diffuse: [4]f32) [4]f32 {
    return switch (colorOpFor(id)) {
        .add => .{
            @min(1.0, texel[0] + diffuse[0]),
            @min(1.0, texel[1] + diffuse[1]),
            @min(1.0, texel[2] + diffuse[2]),
            texel[3],
        },
        .modulate => .{ texel[0] * diffuse[0], texel[1] * diffuse[1], texel[2] * diffuse[2], texel[3] * diffuse[3] },
    };
}

pub fn colorOpFor(id: u32) ColorOp {
    return switch (id) {
        20 => .add,
        else => .modulate,
    };
}

pub fn combineFor(id: u32) Combine {
    return switch (id) {
        101 => .modulate_second,
        100, 102 => .mask_alpha,
        104 => .mask_alpha_test,
        else => .single,
    };
}

pub const EffectSpec = struct {
    id: u32,
    family: Family,
    shader_effect: ShaderEffect,
    required_vertex_mask: u32,
    sampler_count: u8,
    uniform_groups: u8,
    fixed_state_overrides: u32,
    caller_state_mask: u32,
    blend: BlendMode,
    depth_write: bool,
    fog: FogMode,
};

const state_none = 0;
const state_alpha_test = 1 << 0;
const state_alpha_blend = 1 << 1;
const state_depth_write = 1 << 2;
const state_stencil = 1 << 3;
const state_texture_transform = 1 << 4;

fn make(id: u32, family: Family, shader_effect: ShaderEffect, samplers: u8, state: u32) EffectSpec {
    return .{
        .id = id,
        .family = family,
        .shader_effect = shader_effect,
        .required_vertex_mask = 0,
        .sampler_count = samplers,
        .uniform_groups = 2,
        .fixed_state_overrides = state,
        .caller_state_mask = 0,
        .blend = if ((state & state_alpha_blend) != 0) .straight_alpha else .replace,
        .depth_write = true,
        .fog = .none,
    };
}

fn withPipelinePolicy(base: EffectSpec, blend_mode: BlendMode, depth_write: bool, fog: FogMode) EffectSpec {
    var result = base;
    result.blend = blend_mode;
    result.depth_write = depth_write;
    result.fog = fog;
    return result;
}

pub const specs = [_]EffectSpec{
    make(1, .alpha_test, .alpha_test, 1, state_alpha_test | state_alpha_blend),
    make(2, .lit, .lighting, 1, state_none),
    make(3, .ui, .ui, 1, state_alpha_test | state_alpha_blend),
    // 4 and 5 both enable blending, so make() inferred straight alpha for them,
    // but SetupShaders gives 4 SRCBLEND=ONE/DESTBLEND=ZERO - a plain replace -
    // and 5 ONE/ONE, which is additive. 5 is the one that shows: it is the light
    // a fire throws onto the scene, and alpha blending a grey quad where the
    // original adds light turns a glow into a dark rectangle.
    withPipelinePolicy(make(4, .lightmap, .lightmap_complement, 2, state_alpha_blend), .replace, true, .none),
    withPipelinePolicy(make(5, .lightmap, .lightmap_modulate, 2, state_alpha_blend), .additive, true, .none),
    make(6, .stencil, .stencil_write, 0, state_stencil),
    make(7, .stencil, .stencil_test, 0, state_none),
    make(8, .alpha_test, .alpha_test, 1, state_alpha_test | state_alpha_blend),
    withPipelinePolicy(make(9, .alpha_blend, .transparent_multiply, 1, state_alpha_blend), .multiply, false, .none),
    withPipelinePolicy(make(10, .particle, .particle_additive, 1, state_alpha_test | state_alpha_blend | state_depth_write), .additive, false, .linear),
    make(11, .particle, .untextured, 0, state_depth_write),
    withPipelinePolicy(make(12, .particle, .particle_modulate, 1, state_alpha_test | state_alpha_blend | state_depth_write), .straight_alpha, false, .linear),
    make(13, .alpha_test, .alpha_test, 1, state_alpha_test | state_alpha_blend),
    withPipelinePolicy(make(14, .alpha_blend, .transparent_alpha, 1, state_alpha_blend | state_depth_write), .straight_alpha, false, .linear),
    withPipelinePolicy(make(15, .alpha_blend, .transparent_alpha, 1, state_alpha_blend | state_depth_write), .straight_alpha, false, .linear),
    withPipelinePolicy(make(16, .particle, .particle_additive, 1, state_alpha_blend), .additive, false, .linear),
    make(17, .special, .special_video, 1, state_none),
    make(18, .special, .special_video, 1, state_none),
    // 19 alpha tests at ALPHAREF 1 and blends SRCALPHA/INVSRCALPHA in
    // SetupShaders. Declaring no state left it opaque with the test off.
    make(19, .special, .special_transform, 1, state_alpha_test | state_alpha_blend),
    // Vehicle tracks: SRCBLEND=DESTCOLOR, DESTBLEND=ZERO. See colorOpFor.
    withPipelinePolicy(make(20, .special, .special_transform, 1, state_alpha_blend), .multiply, false, .none),
    make(21, .ui, .textured, 1, state_alpha_blend),
    // 22 and 23 only switch D3DRS_ZWRITEENABLE in SetupShaders: off for the
    // flash sprites CScene::Draw draws between them, on again after. The
    // renderer takes the write flag from the effect in force at the draw, so
    // 22 has to say "off" itself. With make()'s default every flash wrote its
    // whole quad into the depth buffer - nothing tests its alpha, and the
    // glow is drawn as an upright card through the burst - and an aircraft,
    // drawn last and tested against that depth, lost whatever lay behind the
    // glow of the shell that hit it for as long as the glow lived.
    withPipelinePolicy(make(22, .ui, .textured, 1, state_alpha_blend), .straight_alpha, false, .none),
    make(23, .ui, .textured, 1, state_alpha_blend),
    // 305 is the UI window pass's own id: a state-for-state clone of 3
    // (alpha test at ref 1, straight alpha, the .ui shader) whose ONLY
    // difference is the stage-0 filter -- linear, because the UI rect path
    // (VisitUIRects) insets its UVs half a texel inward on both edges, so
    // filtered taps stay inside the atlas cell. 3 itself must stay POINT:
    // the world sprite passes (units, buildings, objects at SceneDraw.cpp's
    // DrawSprites sites) share the id and carry the point-era shift
    // correction, which bleeds under a linear filter (round-6 in-game
    // report -- the horizontal/vertical grid marks). SceneDraw maps the
    // visitor's UI rects from 3 to 305 at the single TYPE_RECTS draw site.
    make(305, .ui, .ui, 1, state_alpha_test | state_alpha_blend),
    // 306 draws a standing cliff whose picture has a twin (the Remastered
    // views; SceneDraw's DrawSprites): a state-for-state clone of 3 with the
    // land shader, under which the picture's land before the cliff's wall
    // shows the frame's own ground and the rest of its land is left out
    // (land.hlsl). Its second and third samplers are the twin and the ground
    // copy, which the renderer binds itself; where either is missing the draw
    // is 3's, and the picture shows its land as painted.
    make(306, .ui, .land, 1, state_alpha_test | state_alpha_blend),
    // 307 lays such a picture's land alone as the frame's ground, before the
    // Scene draws what lies on the ground (SceneDraw's DrawLands): the same
    // states, the land shader's other entry.
    make(307, .ui, .land_ground, 1, state_alpha_test | state_alpha_blend),
    // 400 draws bk_text glyphs from an R8 coverage atlas: straight alpha with
    // no alpha test, because the coverage already is the edge, and a POINT
    // filter, because glyph quads sit on whole pixels. Selecting it picks the
    // ps_text_r8 fragment shader, see Renderer.ensurePipeline.
    make(400, .ui, .text, 1, state_alpha_blend),
    // 100-104 are the terrain passes, and their blend modes come straight from
    // the D3D states CGraphicsEngine::SetShadingEffect sets. 102 is alpha
    // blended there despite the name, and 103/104 use SRCBLEND=DESTCOLOR with
    // DESTBLEND=ZERO -- a pure multiply, the noise modulating the ground under
    // it. Treating those two as straight alpha painted the noise texture over
    // the terrain as flat grey.
    make(100, .water, .water, 2, state_alpha_blend),
    make(101, .water, .water, 2, state_none),
    withPipelinePolicy(make(102, .water, .water, 2, state_alpha_blend), .straight_alpha, true, .none),
    withPipelinePolicy(make(103, .water, .water_single, 1, state_alpha_blend), .multiply, true, .none),
    withPipelinePolicy(make(104, .water, .water_alpha, 2, state_alpha_test | state_alpha_blend), .multiply, true, .none),
    make(110, .shadow, .stencil_test, 0, state_stencil),
    make(111, .shadow, .shadow_sprite, 1, state_alpha_test | state_alpha_blend),
    make(112, .shadow, .shadow_mesh, 1, state_alpha_blend),
    make(113, .shadow, .stencil_test, 0, state_stencil),
    withPipelinePolicy(make(200, .alpha_blend, .transparent_additive, 1, state_alpha_test | state_alpha_blend), .additive, false, .linear),
    make(300, .stencil, .stencil_write, 0, state_stencil),
    make(301, .stencil, .stencil_test, 0, state_stencil),
    make(302, .stencil, .stencil_test, 0, state_none),
    make(303, .special, .special_transform, 1, state_alpha_test | state_alpha_blend | state_texture_transform),
    // 304 is D3DTTFF_DISABLE: the effect that clears the transform, not one that
    // uses it. Carrying the flag here left the water's scroll matrix applied to
    // everything drawn after the river.
    make(304, .special, .special_transform, 1, state_none),
    make(310, .special, .special_depth, 0, state_none),
    make(311, .special, .special_depth, 0, state_none),
    make(312, .special, .special_depth, 0, state_none),
    make(313, .special, .special_depth, 0, state_none),
    make(314, .special, .special_depth, 0, state_none),
    make(315, .special, .special_depth, 0, state_none),
    make(316, .special, .special_depth, 0, state_none),
    make(317, .special, .special_depth, 0, state_none),
    make(318, .special, .special_depth, 0, state_none),
    make(319, .special, .special_depth, 0, state_none),
    make(320, .special, .special_depth, 0, state_none),
    make(321, .special, .special_depth, 0, state_none),
    make(322, .special, .special_depth, 0, state_none),
    make(323, .special, .special_depth, 0, state_none),
    make(324, .special, .special_depth, 0, state_none),
    make(325, .special, .special_depth, 0, state_none),
    make(326, .special, .special_depth, 0, state_none),
    make(327, .special, .special_depth, 0, state_none),
    make(328, .special, .special_depth, 0, state_none),
    make(329, .special, .special_depth, 0, state_none),
};

pub fn find(id: u32) ?EffectSpec {
    for (specs) |spec| if (spec.id == id) return spec;
    return null;
}

pub fn uiHalfPixel(clip_position: [4]f32, viewport_size: [2]f32) [4]f32 {
    return .{ clip_position[0] - clip_position[3] / viewport_size[0], clip_position[1] + clip_position[3] / viewport_size[1], clip_position[2], clip_position[3] };
}

pub fn modulateColor(texture: [4]f32, vertex: [4]f32, draw: [4]f32) [4]f32 {
    return .{ texture[0] * vertex[0] * draw[0], texture[1] * vertex[1] * draw[1], texture[2] * vertex[2] * draw[2], texture[3] * vertex[3] * draw[3] };
}

pub fn alphaPassGreaterEqual(alpha: f32, reference: u8) bool {
    return alpha >= @as(f32, @floatFromInt(reference)) / 255.0;
}

pub fn blend(mode: BlendMode, source: [4]f32, destination: [4]f32) [4]f32 {
    return switch (mode) {
        .replace => source,
        .multiply => .{ source[0] * destination[0], source[1] * destination[1], source[2] * destination[2], source[3] * destination[3] },
        .straight_alpha => .{ source[0] * source[3] + destination[0] * (1.0 - source[3]), source[1] * source[3] + destination[1] * (1.0 - source[3]), source[2] * source[3] + destination[2] * (1.0 - source[3]), source[3] + destination[3] * (1.0 - source[3]) },
        .additive => .{ source[0] * source[3] + destination[0], source[1] * source[3] + destination[1], source[2] * source[3] + destination[2], source[3] + destination[3] },
    };
}

pub fn linearFogFactor(depth: f32, start: f32, end: f32) f32 {
    if (end <= start) return 1.0;
    return std.math.clamp((end - depth) / (end - start), 0.0, 1.0);
}

pub fn lightmapCombine(base: [3]f32, lightmap: [3]f32, complement: bool) [3]f32 {
    const factor = if (complement) [3]f32{ 1.0 - lightmap[0], 1.0 - lightmap[1], 1.0 - lightmap[2] } else lightmap;
    return .{ base[0] * factor[0], base[1] * factor[1], base[2] * factor[2] };
}

pub fn lambert(normal: [3]f32, light_direction: [3]f32) f32 {
    const length = @sqrt(normal[0] * normal[0] + normal[1] * normal[1] + normal[2] * normal[2]);
    if (length <= 0.000001) return 0.0;
    const dot = (normal[0] * light_direction[0] + normal[1] * light_direction[1] + normal[2] * light_direction[2]) / length;
    return @max(dot, 0.0);
}

pub fn pointAttenuation(distance: f32, range: f32, a0: f32, a1: f32, a2: f32) f32 {
    if (distance < 0.0 or distance > range) return 0.0;
    return 1.0 / @max(a0 + distance * a1 + distance * distance * a2, 0.000001);
}

pub fn animateWaterUv(uv: [2]f32, velocity: [2]f32, time: f32) [2]f32 {
    return .{ uv[0] + velocity[0] * time, uv[1] + velocity[1] * time };
}

pub fn stencilEqual(value: u8, reference: u8) bool {
    return value == reference;
}

test "effect catalog is complete and unique" {
    for (specs, 0..) |spec, index| {
        switch (spec.shader_effect) {
            .textured, .untextured, .ui, .land, .land_ground, .text, .unlit, .unlit_textured, .alpha_test, .transparent_multiply, .transparent_alpha, .transparent_additive, .particle_additive, .particle_modulate, .lightmap_modulate, .lightmap_complement, .lighting, .stencil_write, .stencil_test, .shadow_sprite, .shadow_mesh, .water, .water_single, .water_alpha, .special_video, .special_transform, .special_depth => {},
        }
        try std.testing.expect(spec.uniform_groups != 0);
        try std.testing.expect(find(spec.id) != null);
        for (specs[index + 1 ..]) |later| try std.testing.expect(spec.id != later.id);
    }
    for ([_]u32{ 310, 311, 312, 313, 314, 315, 316, 317, 318, 319, 320, 321, 322, 323, 324, 325, 326, 327, 328, 329 }) |id|
        try std.testing.expect(find(id) != null);
}

test "UI and alpha reference fixtures" {
    const corrected = uiHalfPixel(.{ 0.0, 0.0, 0.5, 1.0 }, .{ 800.0, 600.0 });
    try std.testing.expectApproxEqAbs(-1.0 / 800.0, corrected[0], 0.000001);
    try std.testing.expectApproxEqAbs(1.0 / 600.0, corrected[1], 0.000001);

    const color = modulateColor(.{ 0.5, 0.25, 1.0, 0.5 }, .{ 0.2, 0.4, 0.6, 0.8 }, .{ 0.5, 1.0, 0.25, 1.0 });
    try std.testing.expectApproxEqAbs(0.05, color[0], 0.000001);
    try std.testing.expectApproxEqAbs(0.1, color[1], 0.000001);
    try std.testing.expectApproxEqAbs(0.15, color[2], 0.000001);
    try std.testing.expectApproxEqAbs(0.4, color[3], 0.000001);
    try std.testing.expect(alphaPassGreaterEqual(1.0 / 255.0, 1));
    try std.testing.expect(!alphaPassGreaterEqual(0.0, 1));
    try std.testing.expect(alphaPassGreaterEqual(200.0 / 255.0, 200));

    // The D3DRS_ALPHAREF each effect sets, straight from
    // CGraphicsEngine::SetShadingEffect. 1 is the sprite cutout the trees and
    // grass use; an effect that reports 0 leaves D3DRS_ALPHATESTENABLE off.
    try std.testing.expectEqual(@as(u8, 200), alphaRefFor(1));
    try std.testing.expectEqual(@as(u8, 10), alphaRefFor(13));
    try std.testing.expectEqual(@as(u8, 5), alphaRefFor(12));
    try std.testing.expectEqual(@as(u8, 50), alphaRefFor(111));
    try std.testing.expectEqual(@as(u8, 50), alphaRefFor(200));
    for ([_]u32{ 3, 8, 10, 19, 21, 303 }) |id| try std.testing.expectEqual(@as(u8, 1), alphaRefFor(id));
    for ([_]u32{ 2, 9, 11, 14, 20, 100, 102 }) |id| try std.testing.expectEqual(@as(u8, 0), alphaRefFor(id));
    // 104 tests the crosset's alpha, not the final one, so textured_dual.hlsl
    // owns its cutout and the shared path must leave it alone.
    try std.testing.expectEqual(@as(u8, 0), alphaRefFor(104));
    try std.testing.expectEqual(Combine.mask_alpha_test, combineFor(104));

    // A sprite whose transparent corner survives the test would write depth and
    // cut a square out of what stands behind it, so the cutout must reject it.
    try std.testing.expect(!alphaPassGreaterEqual(0.0, alphaRefFor(1)));
    try std.testing.expect(!alphaPassGreaterEqual(150.0 / 255.0, alphaRefFor(1)));
    try std.testing.expect(alphaPassGreaterEqual(1.0, alphaRefFor(1)));

    // The sampler is a per-effect state too: the sprite cutouts are point
    // sampled and the lit and blended passes are filtered, and an effect that
    // sets neither inherits whatever the last one left.
    try std.testing.expectEqual(false, linearFilterChangeFor(1).?);
    try std.testing.expectEqual(false, linearFilterChangeFor(14).?);
    try std.testing.expectEqual(false, linearFilterChangeFor(111).?);
    try std.testing.expectEqual(true, linearFilterChangeFor(8).?);
    try std.testing.expectEqual(true, linearFilterChangeFor(112).?);
    // The UI window pass draws under 305 -- a clone of 3 with a linear
    // filter (safe there: VisitUIRects pulls the legacy max UV back onto
    // the last texel's center) -- while 3 itself stays point for the world
    // sprite passes that share it (round-6). The terrain cross pass is
    // point sampled in SetupShaders; leaving it out let it inherit the
    // previous effect's filter.
    try std.testing.expectEqual(false, linearFilterChangeFor(3).?);
    try std.testing.expectEqual(true, linearFilterChangeFor(305).?);
    // 305 must be a state-for-state clone of 3 apart from the filter:
    // same straight-alpha blend, same alpha test at reference 1, same
    // modulate colour op, same single-texture combine.
    try std.testing.expectEqual(linearFilterChangeFor(3), linearFilterChangeFor(14));
    try std.testing.expectEqual(blendChangeFor(3), blendChangeFor(305));
    try std.testing.expectEqual(alphaRefFor(3), alphaRefFor(305));
    try std.testing.expectEqual(colorOpFor(3), colorOpFor(305));
    try std.testing.expectEqual(combineFor(3), combineFor(305));
    try std.testing.expectEqual(find(3).?.depth_write, find(305).?.depth_write);
    try std.testing.expectEqual(find(3).?.shader_effect, find(305).?.shader_effect);
    // 306, the cliffs' land, is 3 in every state and in its filter: the twin's
    // codes and the ground's pixels are read as they are, never blended.
    try std.testing.expectEqual(false, linearFilterChangeFor(306).?);
    try std.testing.expectEqual(blendChangeFor(3), blendChangeFor(306));
    try std.testing.expectEqual(alphaRefFor(3), alphaRefFor(306));
    try std.testing.expectEqual(colorOpFor(3), colorOpFor(306));
    try std.testing.expectEqual(combineFor(3), combineFor(306));
    try std.testing.expectEqual(find(3).?.depth_write, find(306).?.depth_write);
    try std.testing.expectEqual(ShaderEffect.land, find(306).?.shader_effect);
    try std.testing.expectEqual(false, linearFilterChangeFor(307).?);
    try std.testing.expectEqual(blendChangeFor(3), blendChangeFor(307));
    try std.testing.expectEqual(alphaRefFor(3), alphaRefFor(307));
    try std.testing.expectEqual(colorOpFor(3), colorOpFor(307));
    try std.testing.expectEqual(combineFor(3), combineFor(307));
    try std.testing.expectEqual(find(3).?.depth_write, find(307).?.depth_write);
    try std.testing.expectEqual(ShaderEffect.land_ground, find(307).?.shader_effect);
    try std.testing.expectEqual(false, linearFilterChangeFor(100).?);
    try std.testing.expectEqual(true, linearFilterChangeFor(4).?);
    try std.testing.expectEqual(true, linearFilterChangeFor(5).?);
    for ([_]u32{ 11, 13, 110, 113, 300 }) |id| try std.testing.expect(linearFilterChangeFor(id) == null);

    // An effect that leaves the test off must keep every texel, including a
    // fully transparent one: D3D only rejects alpha strictly below the
    // reference, and clip() only rejects a strictly negative argument.
    try std.testing.expect(alphaPassGreaterEqual(0.0, alphaRefFor(14)));
    try std.testing.expect(alphaPassGreaterEqual(0.0, alphaRefFor(15)));
    // Half-transparent texels belong to the icons and the haze, so a threshold
    // taken from the draw colour (which is opaque) would have erased them.
    try std.testing.expect(alphaPassGreaterEqual(0.5, alphaRefFor(14)));
    // The sprite shadow keeps its own cutout at 50 either way.
    try std.testing.expect(!alphaPassGreaterEqual(0.1, alphaRefFor(111)));
    try std.testing.expect(alphaPassGreaterEqual(0.5, alphaRefFor(111)));
}

// A class the object factory does not know cannot be recreated when a saved
// game is loaded: GetObjectTypeID returns -1, the type id is written as -1, and
// CreateObject hands back null on the way in. The assert that would have caught
// it is compiled out of a release build, so the null travels until something
// dereferences it - CTerrain::MovePatch on a null tileset, for one. The GPU
// factory therefore has to register everything the D3D factory does, for every
// class the GPU backend implements.
test "the gpu object factory registers what the d3d one does" {
    const gpu = @embedFile("GfxGpuObjectFactory.cpp");

    // Everything CGFXObjectFactory::Init registers in GFX/GFXObjectFactory.cpp,
    // minus GFX_RT_TEXTURE, GFX_VERTICES and GFX_INDICES, which no saved game
    // reaches through a serialized pointer. Add one here the moment it does.
    const required = [_][]const u8{
        "GFX_GFX",           "GFX_TEXTURE_MANAGER", "GFX_MESH_MANAGER",
        "GFX_FONT_MANAGER",  "GFX_TEXTURE",         "GFX_MESH",
        "GFX_FONT",          "GFX_TEXT",
    };

    for (required) |id| {
        const needle = try std.fmt.allocPrint(std.testing.allocator, "REGISTER_CLASS( this, {s},", .{id});
        defer std.testing.allocator.free(needle);
        std.testing.expect(std.mem.indexOf(u8, gpu, needle) != null) catch |err| {
            std.debug.print("GPU object factory does not register {s}\n", .{id});
            return err;
        };
    }

    // A registered class must also be constructible: REGISTER_CLASS goes
    // through CreateNewClassInstanceInternal, and a stub returning null puts
    // the null straight back into the loaded save.
    try std.testing.expect(std.mem.indexOf(u8, gpu, "CreateNewClassInstanceInternal() { return nullptr; }") == null);
}

// Every shader that clips has to take its threshold from the effect's
// D3DRS_ALPHAREF, which travels in g_stage.y. Taking it from g_color.a instead
// clipped against the draw colour: opaque for most draws, so only fully opaque
// texels survived, and for water g_color is not even a colour but a UV scroll.
test "alpha-testing shaders read the reference from g_stage" {
    const sources = [_][]const u8{
        @embedFile("shaders/particle.hlsl"),
        @embedFile("shaders/stencil_shadow.hlsl"),
        @embedFile("shaders/transparent.hlsl"),
        @embedFile("shaders/ui.hlsl"),
        @embedFile("shaders/unlit.hlsl"),
        @embedFile("shaders/water.hlsl"),
    };
    for (sources) |source| {
        try std.testing.expect(std.mem.indexOf(u8, source, "alpha_threshold = g_stage.y") != null);
        try std.testing.expect(std.mem.indexOf(u8, source, "alpha_threshold = g_color.a") == null);
    }
}

test "the shadow pass opens and closes as a render-state delta" {
    // 110 opens it, 111 and 112 draw inside it and touch neither state, 113
    // closes it. Anything that reported a change for 111 or 112 would end the
    // pass halfway through and let the shadows compound again.
    try std.testing.expectEqual(StencilMode.darken_once, stencilChangeFor(110).?);
    try std.testing.expectEqual(StencilMode.off, stencilChangeFor(113).?);
    try std.testing.expectEqual(StencilMode.darken_once, stencilChangeFor(6).?);
    try std.testing.expectEqual(StencilMode.off, stencilChangeFor(7).?);
    for ([_]u32{ 111, 112, 1, 3, 20, 100, 300 }) |id| try std.testing.expect(stencilChangeFor(id) == null);

    // D3DRS_ZENABLE travels with it: off for the shadow pass, back on after.
    try std.testing.expectEqual(false, depthTestChangeFor(110).?);
    try std.testing.expectEqual(true, depthTestChangeFor(113).?);
    try std.testing.expectEqual(false, depthTestChangeFor(200).?);
    for ([_]u32{ 111, 112, 6, 7, 1, 20 }) |id| try std.testing.expect(depthTestChangeFor(id) == null);
}

test "vehicle tracks add the diffuse colour and multiply into the ground" {
    try std.testing.expectEqual(ColorOp.add, colorOpFor(20));
    try std.testing.expectEqual(BlendMode.multiply, (find(20) orelse unreachable).blend);
    // Everything else keeps D3DTOP_MODULATE.
    for ([_]u32{ 1, 3, 12, 19, 21, 100, 303 }) |id| try std.testing.expectEqual(ColorOp.modulate, colorOpFor(id));

    // The fade: a track's vertex colour brightens toward white as it ages, and
    // ADD then saturates, so the multiply leaves the ground exactly as it was.
    const ground = [4]f32{ 0.4, 0.5, 0.3, 1.0 };
    const track_texel = [4]f32{ 0.25, 0.25, 0.25, 1.0 };
    const fresh = blend(.multiply, track_texel, ground);
    try std.testing.expectApproxEqAbs(0.1, fresh[0], 0.000001);
    const faded = [4]f32{ 1.0, 1.0, 1.0, 1.0 };
    const gone = blend(.multiply, faded, ground);
    try std.testing.expectApproxEqAbs(ground[0], gone[0], 0.000001);
    try std.testing.expectApproxEqAbs(ground[1], gone[1], 0.000001);
}

test "every effect's blend matches the D3D source and destination factors" {
    // Transcribed from CGraphicsEngine::SetupShaders. make() infers the blend
    // from whether ALPHABLENDENABLE is set, which is right for SRCALPHA over
    // INVSRCALPHA and wrong for everything else, so each exception has to be
    // declared. 4, 5 and 19 were not, and 5 is a light: ONE/ONE adds a fire's
    // glow to the scene, while straight alpha painted a grey quad over it.
    const expected = [_]struct { id: u32, blend: BlendMode }{
        .{ .id = 1, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 3, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 4, .blend = .replace }, // ONE/ZERO
        .{ .id = 5, .blend = .additive }, // ONE/ONE
        .{ .id = 8, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 9, .blend = .multiply }, // DESTCOLOR/ZERO
        .{ .id = 10, .blend = .additive }, // SRCALPHA/ONE
        .{ .id = 12, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 13, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 14, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 15, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 16, .blend = .additive }, // SRCALPHA/ONE
        .{ .id = 19, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 20, .blend = .multiply }, // DESTCOLOR/ZERO
        .{ .id = 21, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 100, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 101, .blend = .replace }, // ONE/ZERO
        .{ .id = 102, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 103, .blend = .multiply }, // DESTCOLOR/ZERO
        .{ .id = 104, .blend = .multiply }, // DESTCOLOR/ZERO
        .{ .id = 111, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 112, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
        .{ .id = 200, .blend = .additive }, // SRCALPHA/ONE
        .{ .id = 303, .blend = .straight_alpha }, // SRCALPHA/INVSRCALPHA
    };
    for (expected) |want| {
        const spec = find(want.id) orelse return error.TestUnexpectedResult;
        try std.testing.expectEqual(want.blend, spec.blend);
    }

    // A light adds to what is already there, so a glow over a bright background
    // can only brighten it. Alpha blending the same grey darkens it instead.
    const scene = [4]f32{ 0.80, 0.83, 0.82, 1.0 };
    const glow = [4]f32{ 0.53, 0.56, 0.55, 0.78 };
    const added = blend(.additive, glow, scene);
    try std.testing.expect(added[0] >= scene[0]);
    const alphaed = blend(.straight_alpha, glow, scene);
    try std.testing.expect(alphaed[0] < scene[0]);
}

test "the gaps in a track texture leave the ground alone" {
    // Measured from a winter F9 capture: every trace quad multiplied the snow
    // under it by a flat 0.89 on all three channels, drawing a hard edged
    // rectangle on the ground. 0.89 is the diffuse, which is what a modulate
    // produces where the track texture is white - the gaps between the tread
    // marks and the whole margin of the quad.
    const ground = [4]f32{ 0.72, 0.76, 0.75, 1.0 };
    const diffuse = [4]f32{ 0.89, 0.89, 0.89, 1.0 };
    const white = [4]f32{ 1.0, 1.0, 1.0, 1.0 };

    // Adding saturates, so the multiply is a no-op and the terrain is untouched.
    const gap = blend(.multiply, stageColor(20, white, diffuse), ground);
    try std.testing.expectApproxEqAbs(ground[0], gap[0], 0.000001);
    try std.testing.expectApproxEqAbs(ground[1], gap[1], 0.000001);
    try std.testing.expectApproxEqAbs(ground[2], gap[2], 0.000001);

    // Modulating, which is what the special shader used to do, dims the lot.
    const wrong = blend(.multiply, stageColor(1, white, diffuse), ground);
    try std.testing.expectApproxEqAbs(ground[0] * 0.89, wrong[0], 0.000001);
    try std.testing.expect(wrong[0] < ground[0] - 0.05);

    // The tread marks themselves still darken: a dark texel plus the diffuse
    // stays below one, so the ground is multiplied down.
    const tread = blend(.multiply, stageColor(20, .{ 0.0, 0.0, 0.0, 1.0 }, diffuse), ground);
    try std.testing.expectApproxEqAbs(ground[0] * 0.89, tread[0], 0.000001);
}

test "transparent blend and range fog fixtures" {
    const source = [4]f32{ 0.8, 0.4, 0.2, 0.5 };
    const destination = [4]f32{ 0.2, 0.2, 0.2, 1.0 };
    const alpha = blend(.straight_alpha, source, destination);
    try std.testing.expectApproxEqAbs(0.5, alpha[0], 0.000001);
    try std.testing.expectApproxEqAbs(0.3, alpha[1], 0.000001);
    const additive = blend(.additive, source, destination);
    try std.testing.expectApproxEqAbs(0.6, additive[0], 0.000001);
    const multiply = blend(.multiply, source, destination);
    try std.testing.expectApproxEqAbs(0.16, multiply[0], 0.000001);
    try std.testing.expectApproxEqAbs(1.0, linearFogFactor(0.0, 10.0, 100.0), 0.000001);
    try std.testing.expectApproxEqAbs(0.5, linearFogFactor(55.0, 10.0, 100.0), 0.000001);
    try std.testing.expectApproxEqAbs(0.0, linearFogFactor(120.0, 10.0, 100.0), 0.000001);
    try std.testing.expect(!specs[9].depth_write);
    try std.testing.expectEqual(BlendMode.additive, specs[9].blend);
}

test "lightmap and fixed-light fixtures" {
    const normal = lambert(.{ 0.0, 0.0, 2.0 }, .{ 0.0, 0.0, 1.0 });
    try std.testing.expectApproxEqAbs(1.0, normal, 0.000001);
    try std.testing.expectApproxEqAbs(0.0, lambert(.{ 0.0, 0.0, 0.0 }, .{ 0.0, 0.0, 1.0 }), 0.000001);
    const combined = lightmapCombine(.{ 0.8, 0.6, 0.4 }, .{ 0.5, 0.25, 1.0 }, false);
    try std.testing.expectApproxEqAbs(0.4, combined[0], 0.000001);
    try std.testing.expectApproxEqAbs(0.15, combined[1], 0.000001);
    const inverted = lightmapCombine(.{ 0.8, 0.6, 0.4 }, .{ 0.5, 0.25, 1.0 }, true);
    try std.testing.expectApproxEqAbs(0.0, inverted[2], 0.000001);
    try std.testing.expectApproxEqAbs(0.5, pointAttenuation(1.0, 10.0, 1.0, 1.0, 0.0), 0.000001);
    try std.testing.expectApproxEqAbs(0.0, pointAttenuation(11.0, 10.0, 1.0, 1.0, 0.0), 0.000001);
}

test "stencil and water special-effect fixtures" {
    try std.testing.expect(stencilEqual(3, 3));
    try std.testing.expect(!stencilEqual(2, 3));
    const uv = animateWaterUv(.{ 0.25, 0.5 }, .{ 0.1, -0.2 }, 2.5);
    try std.testing.expectApproxEqAbs(0.5, uv[0], 0.000001);
    try std.testing.expectApproxEqAbs(0.0, uv[1], 0.000001);
    for (specs) |spec| {
        if (spec.family == .stencil or spec.family == .shadow or spec.family == .water or spec.family == .special)
            try std.testing.expect(spec.shader_effect != .textured and spec.shader_effect != .untextured);
    }
}

test "only the flowing-water effect enables the stage-0 texture matrix" {
    // CGraphicsEngine sets D3DTTFF_COUNT2 for 303 and D3DTTFF_DISABLE for 304.
    try std.testing.expect(usesTextureTransform(303));
    try std.testing.expect(!usesTextureTransform(304));
    // Nothing else transforms its texcoords, so every other draw gets identity.
    try std.testing.expect(!usesTextureTransform(3));
    try std.testing.expect(!usesTextureTransform(101));
    try std.testing.expect(!usesTextureTransform(9999));
}

test "terrain effects declare the stage combines their D3D states describe" {
    try std.testing.expectEqual(Combine.modulate_second, combineFor(101));
    try std.testing.expectEqual(Combine.mask_alpha, combineFor(100));
    try std.testing.expectEqual(Combine.mask_alpha, combineFor(102));
    try std.testing.expectEqual(Combine.mask_alpha_test, combineFor(104));
    // 103 is the single-stage noise pass, and everything outside the terrain
    // family samples one texture.
    try std.testing.expectEqual(Combine.single, combineFor(103));
    try std.testing.expectEqual(Combine.single, combineFor(3));
    try std.testing.expectEqual(BlendMode.multiply, (find(103) orelse unreachable).blend);
    try std.testing.expectEqual(BlendMode.multiply, (find(104) orelse unreachable).blend);
    try std.testing.expectEqual(BlendMode.replace, (find(101) orelse unreachable).blend);
}

test "the flash sprites leave the depth buffer alone" {
    // CGraphicsEngine::SetupShaders: 22 is ZWRITEENABLE=false and 23 is
    // ZWRITEENABLE=true, and CScene::Draw draws the flash sprites between
    // them, after everything on the ground and before the aircraft. A flash
    // that wrote depth hid the far wing of a plane behind the burst of the
    // shell that hit it (seen in the Game on 2026-12-03).
    try std.testing.expect(!find(16).?.depth_write);
    try std.testing.expect(!find(22).?.depth_write);
    try std.testing.expect(find(23).?.depth_write);
    // The other effects whose D3D set-up writes ZWRITEENABLE: the two particle
    // passes and the icons turn it off, 11 turns it back on.
    for ([_]u32{ 10, 12, 14 }) |id| try std.testing.expect(!find(id).?.depth_write);
    try std.testing.expect(find(11).?.depth_write);
    // Switching Z writes off must not touch the blend 16 set (the test below).
    try std.testing.expect(blendChangeFor(22) == null);
}

test "a blend survives the effects that only change Z writes" {
    // The flash sequence from CScene::Draw:
    //   SetShadingEffect( 16 );  SRCALPHA/ONE
    //   SetShadingEffect( 22 );  ZWRITEENABLE=false, nothing else
    //   DrawSprites( spriteFlashes );
    //   SetShadingEffect( 23 );  ZWRITEENABLE=true, nothing else
    // 22 must leave 16's additive blend standing, or the flash draws as
    // straight alpha and its black surround paints a box on the ground.
    try std.testing.expectEqual(BlendMode.additive, blendChangeFor(16).?);
    try std.testing.expect(blendChangeFor(22) == null);
    try std.testing.expect(blendChangeFor(23) == null);

    var current: BlendMode = .replace;
    for ([_]u32{ 16, 22 }) |id| {
        if (blendChangeFor(id)) |mode| current = mode;
    }
    try std.testing.expectEqual(BlendMode.additive, current);

    // Every effect that writes D3DRS_ALPHABLENDENABLE still reports its blend.
    for ([_]u32{ 1, 3, 9, 10, 12, 16, 20, 100, 103, 111, 200 }) |id| {
        try std.testing.expect(blendChangeFor(id) != null);
    }
    // And the other pure deltas leave it alone.
    for ([_]u32{ 6, 7, 11, 18, 110, 113, 300, 304 }) |id| {
        try std.testing.expect(blendChangeFor(id) == null);
    }

    // The flash texture is opaque everywhere, so straight alpha can only paint
    // its black surround onto the scene, while additive leaves it untouched.
    const ground = [4]f32{ 0.80, 0.83, 0.82, 1.0 };
    const surround = [4]f32{ 0.0, 0.0, 0.0, 0.30 };
    try std.testing.expectApproxEqAbs(ground[0], blend(.additive, surround, ground)[0], 0.000001);
    try std.testing.expect(blend(.straight_alpha, surround, ground)[0] < ground[0] - 0.2);
}
