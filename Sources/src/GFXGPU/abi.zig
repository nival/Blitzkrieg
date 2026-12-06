const std = @import("std");
const bk_memory = @import("bk_memory_allocator");
const gpu_allocator = bk_memory.allocator;
const errors = @import("error.zig");
const formats = @import("formats.zig");
const effects = @import("effects.zig");
const renderer_mod = @import("renderer.zig");
const device_mod = @import("device.zig");
const sdl = @import("sdl.zig");

pub const abi_version: u32 = 1;
pub const RendererHandle = opaque {};
pub const Result = errors.Result;

pub const CreateInfo = extern struct {
    struct_size: u32,
    flags: u32,
    sdl_window: ?*anyopaque,
    width: u32,
    height: u32,
    shader_directory_utf8: ?[*:0]const u8,
    preferred_driver_utf8: ?[*:0]const u8,
    // Appended after the shipped layout - see gfxgpu_c.h. Read only when the
    // caller's struct_size reaches it; a shorter caller gets vsync.
    present_mode: u32 = 0,
};

pub const LiveCounts = extern struct {
    struct_size: u32,
    textures: u32,
    buffers: u32,
    samplers: u32,
    render_targets: u32,
    // Appended after the shipped layout - see gfxgpu_c.h, which also records
    // what the six pool fields carry on each of the two upload paths. Written
    // only when the caller's struct_size reaches them, so the ABI stays
    // backward compatible.
    temporary_draws: u32,
    temporary_bytes: u32,
    temporary_vertex_free: u32,
    temporary_vertex_in_use: u32,
    temporary_index_free: u32,
    temporary_index_in_use: u32,
    temporary_transfer_free: u32,
    temporary_transfer_in_use: u32,
};
pub const ClearInfo = extern struct { struct_size: u32, mask: u32, color_rgba8: u32, depth: f32, stencil: u32 };
pub const ViewportInfo = extern struct { struct_size: u32, x: f32, y: f32, width: f32, height: f32, min_depth: f32, max_depth: f32 };
pub const MatrixInfo = extern struct { struct_size: u32, values: [16]f32 };
pub const TemporaryGeometryInfo = extern struct { struct_size: u32, data: ?*const anyopaque, byte_length: u32, stride: u32, format: u32 };
pub const StateInfo = extern struct { struct_size: u32, kind: u32, index: u32, value: u32, values: [16]f32 };
pub const TextureCreateInfo = extern struct { struct_size: u32, width: u32, height: u32, mip_count: u32, format: u32, usage: u32 };
pub const TextureUploadInfo = extern struct { struct_size: u32, data: ?*const anyopaque, byte_length: u32, row_pitch: u32, mip_level: u32 };
pub const TextureRegionUploadInfo = extern struct { struct_size: u32, data: ?*const anyopaque, byte_length: u32, row_pitch: u32, mip_level: u32, x: u32, y: u32, w: u32, h: u32 };
pub const RenderTargetCreateInfo = extern struct { struct_size: u32, width: u32, height: u32, format: u32 };
pub const BufferCreateInfo = extern struct { struct_size: u32, element_count: u32, format: u32, stride: u32, usage: u32 };
pub const BufferUploadInfo = extern struct { struct_size: u32, data: ?*const anyopaque, byte_length: u32, byte_offset: u32 };
pub const ReadbackInfo = extern struct { struct_size: u32, width: u32, height: u32, byte_length: u32, row_pitch: u32, data: ?*anyopaque };

pub const Api = extern struct {
    abi_version: u32,
    struct_size: u32,
    create: *const fn (?*const CreateInfo, *?*RendererHandle) callconv(.c) Result,
    destroy: *const fn (?*RendererHandle) callconv(.c) void,
    get_last_error: *const fn (?*RendererHandle, ?[*]u8, u32, ?*u32) callconv(.c) Result,
    get_live_counts: *const fn (?*RendererHandle, ?*LiveCounts) callconv(.c) Result,
    begin_frame: *const fn (?*RendererHandle) callconv(.c) Result,
    end_frame: *const fn (?*RendererHandle) callconv(.c) Result,
    present: *const fn (?*RendererHandle) callconv(.c) Result,
    cancel_frame: *const fn (?*RendererHandle) callconv(.c) void,
    clear: *const fn (?*RendererHandle, ?*const ClearInfo) callconv(.c) Result,
    resize: *const fn (?*RendererHandle, u32, u32) callconv(.c) Result,
    set_viewport: *const fn (?*RendererHandle, ?*const ViewportInfo) callconv(.c) Result,
    set_transform: *const fn (?*RendererHandle, ?*const MatrixInfo, ?*const MatrixInfo) callconv(.c) Result,
    set_color: *const fn (?*RendererHandle, u32) callconv(.c) Result,
    set_fog: *const fn (?*RendererHandle, u32) callconv(.c) Result,
    set_state: *const fn (?*RendererHandle, ?*const StateInfo) callconv(.c) Result,
    create_texture: *const fn (?*RendererHandle, ?*const TextureCreateInfo, ?*u64) callconv(.c) Result,
    upload_texture: *const fn (?*RendererHandle, u64, ?*const TextureUploadInfo) callconv(.c) Result,
    destroy_texture: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    create_render_target: *const fn (?*RendererHandle, ?*const RenderTargetCreateInfo, ?*u64) callconv(.c) Result,
    bind_render_target: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    create_buffer: *const fn (?*RendererHandle, ?*const BufferCreateInfo, ?*u64) callconv(.c) Result,
    upload_buffer: *const fn (?*RendererHandle, u64, ?*const BufferUploadInfo) callconv(.c) Result,
    destroy_buffer: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    set_texture: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    set_texture_stage: *const fn (?*RendererHandle, u32, u64) callconv(.c) Result,
    set_sampler: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    draw: *const fn (?*RendererHandle, u32, u32) callconv(.c) Result,
    draw_indexed: *const fn (?*RendererHandle, u64, u32, u32, u32, i32) callconv(.c) Result,
    draw_temporary: *const fn (?*RendererHandle, ?*const TemporaryGeometryInfo, u32) callconv(.c) Result,
    bind_vertex_buffer: *const fn (?*RendererHandle, u64) callconv(.c) Result,
    draw_temporary_indexed: *const fn (?*RendererHandle, ?*const TemporaryIndexedGeometryInfo) callconv(.c) Result,
    // Appended: how a scene that differs from the drawable is presented.
    // 0 = centered 1:1 (borders/crop, gameplay), nonzero = aspect-fit scale
    // (menus and videos, whose controls must never be clipped away).
    set_present_fit: *const fn (?*RendererHandle, c_int) callconv(.c) Result,
    // GFXGPU_PRESENT_MODE_*: vsync, mailbox or immediate.
    set_present_mode: *const fn (?*RendererHandle, u32) callconv(.c) Result,
    // Appended: the editor's overlay. Runs after the scene, before submit;
    // see renderer.OverlayCallback. Null clears it. Refused inside a frame.
    set_overlay: *const fn (?*RendererHandle, ?renderer_mod.OverlayCallback, ?*anyopaque) callconv(.c) Result,
    // Appended: the SDL_GPUDevice* and the swapchain's SDL_GPUTextureFormat,
    // so an overlay can create its own pipelines on the same device.
    get_gpu_device: *const fn (?*RendererHandle, ?*?*anyopaque, ?*u32) callconv(.c) Result,
    // Appended: nonzero captures the next presented frame for
    // gfxgpu_readback_frame. Refused inside a frame.
    set_frame_capture: *const fn (?*RendererHandle, u32) callconv(.c) Result,
    // Appended: uploads a rectangle of a texture's base level; the glyph atlas
    // of the TTF text engine grows by regions, never by whole textures.
    upload_texture_region: *const fn (?*RendererHandle, u64, ?*const TextureRegionUploadInfo) callconv(.c) Result,
};

pub const TemporaryIndexedGeometryInfo = extern struct {
    struct_size: u32,
    vertex_data: ?*const anyopaque,
    vertex_bytes: u32,
    stride: u32,
    format: u32,
    index_data: ?*const anyopaque,
    index_bytes: u32,
    index_size: u32,
    index_count: u32,
};

// The size of the layout the header originally shipped with, so a caller
// compiled against it still passes the gate below - present_mode was appended
// after the fact and defaults to vsync when the caller stops short of it.
const create_info_base_size: u32 = @offsetOf(CreateInfo, "present_mode");

// Copy a caller's struct into a zeroed local of our (possibly grown) layout,
// reading only the bytes the caller says it owns. Dereferencing the pointer as
// a whole struct instead would read past the end of an object compiled against
// a shorter layout - the exact thing struct_size exists to prevent - and the
// fields past the caller's end have to read as zero, which is what every
// appended field documents as its "caller stopped short" value.
fn copyBoundedStruct(comptime T: type, source: *const T, provided_size: u32) T {
    var result = std.mem.zeroes(T);
    const copied = @min(provided_size, @as(u32, @sizeOf(T)));
    const destination: [*]u8 = @ptrCast(&result);
    const bytes: [*]const u8 = @ptrCast(source);
    @memcpy(destination[0..copied], bytes[0..copied]);
    return result;
}

fn create(info: ?*const CreateInfo, out_renderer: ?*?*RendererHandle) callconv(.c) Result {
    if (info == null or out_renderer == null) return errors.invalid_argument;
    // struct_size is the first field of every one of these structs, so it can
    // always be read before anything else is trusted.
    const provided_size = info.?.struct_size;
    if (provided_size < create_info_base_size) return errors.invalid_argument;
    const create_info = copyBoundedStruct(CreateInfo, info.?, provided_size);
    if (create_info.width == 0 or create_info.height == 0)
        return errors.invalid_argument;
    const state = gpu_allocator.create(renderer_mod.Renderer) catch return errors.out_of_memory;
    state.* = renderer_mod.Renderer.init(gpu_allocator);
    if ((create_info.flags & 2) == 0) {
        const shader_formats: u32 = @intCast(sdl.shaderformat_dxil | sdl.shaderformat_spirv | sdl.shaderformat_msl);
        state.device = device_mod.Device.init(gpu_allocator, device_mod.real_api, shader_formats, (create_info.flags & 1) != 0, create_info.preferred_driver_utf8) catch {
            state.deinit();
            gpu_allocator.destroy(state);
            return errors.sdl_error;
        };
        const shader_directory = create_info.shader_directory_utf8 orelse "zig-out/shaders";
        state.setShaderDirectory(shader_directory) catch {
            state.deinit();
            gpu_allocator.destroy(state);
            return errors.out_of_memory;
        };
        if (provided_size >= @sizeOf(CreateInfo))
            state.present_mode = sdl.presentModeFromValue(create_info.present_mode);
        state.attachWindow(create_info.sdl_window, create_info.width, create_info.height) catch {
            state.deinit();
            gpu_allocator.destroy(state);
            return errors.sdl_error;
        };
    }
    out_renderer.?.* = @ptrCast(state);
    return errors.ok;
}

fn destroy(handle: ?*RendererHandle) callconv(.c) void {
    if (handle) |value| {
        const state: *renderer_mod.Renderer = @ptrCast(@alignCast(value));
        if (state.device == null) {
            gpu_allocator.destroy(state);
            return;
        }
        state.deinit();
        gpu_allocator.destroy(state);
    }
}

fn getLastError(handle: ?*RendererHandle, destination: ?[*]u8, capacity: u32, written: ?*u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    const message = if (renderer.last_error.len > 0) renderer.last_error else sdl.getError();
    return errors.copyBounded(message, destination, capacity, written);
}

// The size of the layout the header originally shipped with. A caller compiled
// against it still passes that size, so it - not @sizeOf(LiveCounts) - is what
// the call has to accept.
const live_counts_base_size: u32 = @offsetOf(LiveCounts, "temporary_draws");

fn getLiveCounts(handle: ?*RendererHandle, counts: ?*LiveCounts) callconv(.c) Result {
    if (handle == null or counts == null) return errors.invalid_argument;
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (counts.?.struct_size < live_counts_base_size) return errors.invalid_argument;
    counts.?.textures = @intCast(renderer.textures.count());
    counts.?.buffers = @intCast(renderer.buffers.count());
    counts.?.samplers = 0;
    counts.?.render_targets = 0;
    if (counts.?.struct_size >= @sizeOf(LiveCounts)) {
        counts.?.temporary_draws = renderer.perf_temp_draws;
        counts.?.temporary_bytes = renderer.perf_temp_bytes;
        counts.?.temporary_vertex_free = renderer.perf_temp_vertex_free;
        counts.?.temporary_vertex_in_use = renderer.perf_temp_vertex_in_use;
        counts.?.temporary_index_free = renderer.perf_temp_index_free;
        counts.?.temporary_index_in_use = renderer.perf_temp_index_in_use;
        counts.?.temporary_transfer_free = renderer.perf_temp_transfer_free;
        counts.?.temporary_transfer_in_use = renderer.perf_temp_transfer_in_use;
    }
    return errors.ok;
}

fn withRenderer(handle: ?*RendererHandle) ?*renderer_mod.Renderer {
    const value = handle orelse return null;
    return @ptrCast(@alignCast(value));
}
fn beginFrame(handle: ?*RendererHandle) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    const acquired = renderer.beginFrame() catch |err| {
        renderer.last_error = @errorName(err);
        return errors.invalid_state;
    };
    renderer.last_error = @tagName(renderer.frame.state);
    return if (acquired) errors.ok else errors.invalid_state;
}
fn endFrame(handle: ?*RendererHandle) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.endFrame() catch return errors.invalid_state;
    return errors.ok;
}
fn present(handle: ?*RendererHandle) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.present() catch return errors.invalid_state;
    return errors.ok;
}
fn cancelFrame(handle: ?*RendererHandle) callconv(.c) void {
    if (withRenderer(handle)) |renderer| renderer.cancelFrame();
}
fn clear(handle: ?*RendererHandle, info: ?*const ClearInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(ClearInfo)) return errors.invalid_argument;
    if (renderer.frame.state != .recording) {
        renderer.last_error = @tagName(renderer.frame.state);
        return errors.invalid_state;
    }
    // The engine passes its D3DCOLOR (0xAARRGGBB) through unchanged.
    const color = info.?.color_rgba8;
    renderer.clear(.{
        @as(f32, @floatFromInt((color >> 16) & 0xff)) / 255.0,
        @as(f32, @floatFromInt((color >> 8) & 0xff)) / 255.0,
        @as(f32, @floatFromInt((color >> 0) & 0xff)) / 255.0,
        @as(f32, @floatFromInt((color >> 24) & 0xff)) / 255.0,
    }) catch |err| {
        renderer.last_error = @errorName(err);
        return errors.invalid_state;
    };
    return errors.ok;
}
fn resize(handle: ?*RendererHandle, width: u32, height: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (width == 0 or height == 0) return errors.invalid_argument;
    renderer.resize(width, height) catch |err| return switch (err) {
        error.InvalidViewport, error.InvalidState => errors.invalid_state,
        error.NoDevice, error.SceneTextureCreateFailed, error.DepthTextureCreateFailed => errors.sdl_error,
    };
    return errors.ok;
}
fn setViewport(handle: ?*RendererHandle, viewport: ?*const ViewportInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (viewport == null or viewport.?.struct_size < @sizeOf(ViewportInfo)) return errors.invalid_argument;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    renderer.setViewport(.{ .x = viewport.?.x, .y = viewport.?.y, .width = viewport.?.width, .height = viewport.?.height, .min_depth = viewport.?.min_depth, .max_depth = viewport.?.max_depth }) catch |err| return switch (err) {
        error.InvalidState, error.InvalidViewport => errors.invalid_state,
    };
    return errors.ok;
}
fn setTransform(handle: ?*RendererHandle, world: ?*const MatrixInfo, view_proj: ?*const MatrixInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (world == null or view_proj == null or world.?.struct_size < @sizeOf(MatrixInfo) or view_proj.?.struct_size < @sizeOf(MatrixInfo)) return errors.invalid_argument;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    renderer.world_matrix = world.?.values;
    renderer.view_proj_matrix = view_proj.?.values;
    return errors.ok;
}
fn setColor(handle: ?*RendererHandle, color: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    // D3DCOLOR is 0xAARRGGBB: red lives in bits 16-23, blue in bits 0-7.
    renderer.draw_color = .{ @as(f32, @floatFromInt((color >> 16) & 0xff)) / 255.0, @as(f32, @floatFromInt((color >> 8) & 0xff)) / 255.0, @as(f32, @floatFromInt(color & 0xff)) / 255.0, @as(f32, @floatFromInt((color >> 24) & 0xff)) / 255.0 };
    return errors.ok;
}
fn setFog(handle: ?*RendererHandle, _: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    return errors.ok;
}
const state_wireframe: u32 = 1; // GFXGPU_STATE_WIREFRAME
const state_depth_mode: u32 = 3; // GFXGPU_STATE_DEPTH_MODE
const state_lighting: u32 = 4; // GFXGPU_STATE_LIGHTING
const state_specular: u32 = 5; // GFXGPU_STATE_SPECULAR
const state_material: u32 = 7; // GFXGPU_STATE_MATERIAL
const state_shade_effect: u32 = 8; // GFXGPU_STATE_SHADE_EFFECT
const state_topology: u32 = 9; // GFXGPU_STATE_TOPOLOGY
const state_texture_matrix: u32 = 10; // GFXGPU_STATE_TEXTURE_MATRIX
fn setState(handle: ?*RendererHandle, info: ?*const StateInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(StateInfo)) return errors.invalid_argument;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    // This validated every state and then discarded it, so SHADE_EFFECT,
    // DEPTH_MODE, LIGHTING and the rest were silently dropped. The shading
    // effect selects the blend mode, without which alpha-blended draws such as
    // the war fog paint over the whole screen; lighting and the material
    // together supply the diffuse colour of geometry that carries none.
    switch (info.?.kind) {
        state_shade_effect => {
            renderer.shade_effect = info.?.value;
            // An effect that writes D3DRS_STENCILENABLE or D3DRS_ZENABLE changes
            // it for everything that follows, not just for its own draws: 110
            // opens the shadow pass and 113 closes it. Effects that write neither
            // leave both standing.
            if (effects.stencilChangeFor(info.?.value)) |mode| renderer.stencil_mode = mode;
            if (effects.depthTestChangeFor(info.?.value)) |enabled| renderer.depth_mode = if (enabled) 1 else 0;
            // D3DSAMP_MAGFILTER/MINFILTER travels with the effect too. Without
            // this the sampler only ever changed through an explicit call, so
            // the linear filter text switches on stayed on for the sprites and
            // terrain drawn after it and bled across their atlas neighbours.
            if (effects.linearFilterChangeFor(info.?.value)) |linear| renderer.use_linear_sampler = linear;
            // D3DRS_ALPHABLENDENABLE and the blend factors are deltas too.
            if (effects.blendChangeFor(info.?.value)) |mode| renderer.blend_mode = mode;
        },
        // Dropped with `else` until the map editor's Wire Frame layer measured it
        // (05-06): the fill mode is a pipeline property, see Renderer.wireframe.
        state_wireframe => renderer.wireframe = info.?.value != 0,
        state_lighting => renderer.lighting_enabled = info.?.value != 0,
        state_specular => renderer.specular_enabled = info.?.value != 0,
        // value is EGFXDepthBuffer, index the EGFXCmpFunction.
        state_depth_mode => {
            renderer.depth_mode = info.?.value;
            renderer.depth_compare = info.?.index;
        },
        // SGFXMaterial leads with vDiffuse, and CVec4's colour view names its
        // four floats a, r, g, b in that order.
        state_material => renderer.material_diffuse = .{ info.?.values[1], info.?.values[2], info.?.values[3], info.?.values[0] },
        state_topology => renderer.topology = formats.fromPrimitive(info.?.value) catch return errors.invalid_argument,
        // Only stage 0 has a matrix in the fixed-function paths the engine uses.
        state_texture_matrix => if (info.?.index == 0) {
            renderer.texture_matrix = info.?.values;
        },
        else => {},
    }
    return errors.ok;
}
fn createTexture(handle: ?*RendererHandle, info: ?*const TextureCreateInfo, out_handle: ?*u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or out_handle == null or info.?.struct_size < @sizeOf(TextureCreateInfo) or info.?.width == 0 or info.?.height == 0 or info.?.mip_count == 0) return errors.invalid_argument;
    const id = renderer.createTexture(info.?.width, info.?.height, info.?.format) catch |err| {
        // Without this the caller reported whatever last_error happened to hold,
        // so a texture rejected for its pixel format read as an unrelated
        // failure and the white quads it caused looked unexplained.
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.NoDevice, error.UnsupportedTextureFormat, error.TextureCreateFailed => errors.sdl_error,
            error.OutOfMemory => errors.out_of_memory,
        };
    };
    out_handle.?.* = id;
    return errors.ok;
}
fn uploadTexture(handle: ?*RendererHandle, texture: u64, info: ?*const TextureUploadInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(TextureUploadInfo) or info.?.data == null or info.?.byte_length == 0) return errors.invalid_argument;
    renderer.uploadTexture(texture, info.?.data.?, info.?.byte_length, info.?.row_pitch) catch |err| return switch (err) {
        error.InvalidTexture, error.TextureUploadOutOfBounds => errors.invalid_argument,
        error.NoDevice, error.TransferBufferCreateFailed, error.TransferBufferMapFailed, error.CommandBufferFailed, error.CopyPassFailed, error.SubmitFailed => errors.sdl_error,
    };
    return errors.ok;
}
fn uploadTextureRegion(handle: ?*RendererHandle, texture: u64, info: ?*const TextureRegionUploadInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(TextureRegionUploadInfo) or info.?.data == null or info.?.byte_length == 0) return errors.invalid_argument;
    const region = info.?;
    renderer.uploadTextureRegion(texture, region.data.?, region.byte_length, region.row_pitch, region.mip_level, .{ .x = region.x, .y = region.y, .w = region.w, .h = region.h }) catch |err| {
        if (err == error.InvalidTexture) renderer.last_error = "upload_texture_region: unknown texture";
        return switch (err) {
            error.InvalidTexture, error.TextureUploadOutOfBounds => errors.invalid_argument,
            error.NoDevice, error.TransferBufferCreateFailed, error.TransferBufferMapFailed, error.CommandBufferFailed, error.CopyPassFailed, error.SubmitFailed => errors.sdl_error,
        };
    };
    return errors.ok;
}
fn destroyTexture(handle: ?*RendererHandle, texture: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (texture == 0) return errors.invalid_handle;
    renderer.destroyTexture(texture) catch return errors.invalid_handle;
    return errors.ok;
}
fn createRenderTarget(handle: ?*RendererHandle, info: ?*const RenderTargetCreateInfo, out_handle: ?*u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or out_handle == null or info.?.struct_size < @sizeOf(RenderTargetCreateInfo) or info.?.width == 0 or info.?.height == 0) return errors.invalid_argument;
    const id = renderer.next_resource_handle;
    renderer.next_resource_handle += 1;
    renderer.resources.put(renderer.allocator, id, {}) catch return errors.out_of_memory;
    out_handle.?.* = id;
    return errors.ok;
}
fn bindRenderTarget(handle: ?*RendererHandle, target: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (target != 0 and !renderer.resources.contains(target)) return errors.invalid_handle;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    return errors.ok;
}
fn createBuffer(handle: ?*RendererHandle, info: ?*const BufferCreateInfo, out_handle: ?*u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or out_handle == null or info.?.struct_size < @sizeOf(BufferCreateInfo) or info.?.element_count == 0 or info.?.stride == 0) return errors.invalid_argument;
    const id = renderer.createBuffer(info.?.element_count, info.?.format, info.?.stride, info.?.usage) catch |err| return switch (err) {
        error.BufferTooLarge => errors.invalid_argument,
        error.NoDevice, error.BufferCreateFailed => errors.sdl_error,
        error.OutOfMemory => errors.out_of_memory,
    };
    out_handle.?.* = id;
    return errors.ok;
}
fn uploadBuffer(handle: ?*RendererHandle, buffer: u64, info: ?*const BufferUploadInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(BufferUploadInfo) or info.?.data == null or info.?.byte_length == 0) return errors.invalid_argument;
    renderer.uploadBuffer(buffer, info.?.data.?, info.?.byte_length, info.?.byte_offset) catch |err| return switch (err) {
        error.InvalidBuffer, error.BufferUploadOutOfBounds => errors.invalid_argument,
        error.NoDevice, error.TransferBufferCreateFailed, error.TransferBufferMapFailed, error.CommandBufferFailed, error.CopyPassFailed, error.SubmitFailed => errors.sdl_error,
    };
    return errors.ok;
}
fn destroyBuffer(handle: ?*RendererHandle, buffer: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (buffer == 0) return errors.invalid_handle;
    renderer.destroyBuffer(buffer) catch |err| return switch (err) {
        error.InvalidBuffer => errors.invalid_handle,
        error.NoDevice => errors.sdl_error,
    };
    return errors.ok;
}
fn setTexture(handle: ?*RendererHandle, texture: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    if (texture == 0) {
        renderer.bound_textures[0] = null;
        return errors.ok;
    }
    renderer.bindTextureStage(0, texture) catch return errors.invalid_handle;
    return errors.ok;
}
fn setTextureStage(handle: ?*RendererHandle, stage: u32, texture: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    if (stage > 1) return errors.invalid_argument;
    if (texture == 0) {
        renderer.bound_textures[stage] = null;
        return errors.ok;
    }
    renderer.bindTextureStage(stage, texture) catch return errors.invalid_handle;
    return errors.ok;
}
fn setPresentFit(handle: ?*RendererHandle, fit: c_int) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.present_fit = fit != 0;
    return errors.ok;
}
fn setPresentMode(handle: ?*RendererHandle, mode: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.setPresentMode(sdl.presentModeFromValue(mode)) catch return errors.sdl_error;
    return errors.ok;
}
fn setOverlay(handle: ?*RendererHandle, callback: ?renderer_mod.OverlayCallback, user: ?*anyopaque) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    const overlay: ?renderer_mod.Overlay = if (callback) |value| .{ .callback = value, .user = user } else null;
    renderer.setOverlay(overlay) catch return errors.invalid_state;
    return errors.ok;
}
fn getGpuDevice(handle: ?*RendererHandle, out_device: ?*?*anyopaque, out_format: ?*u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (out_device == null or out_format == null) return errors.invalid_argument;
    const device = renderer.device orelse return errors.invalid_state;
    out_device.?.* = device.handle orelse return errors.invalid_state;
    out_format.?.* = renderer.swapchain_format;
    return errors.ok;
}
fn setFrameCapture(handle: ?*RendererHandle, enabled: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.requestFrameCapture(enabled != 0) catch return errors.invalid_state;
    return errors.ok;
}
fn bindVertexBuffer(handle: ?*RendererHandle, buffer: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (buffer == 0) return errors.invalid_argument;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    renderer.bindVertexBuffer(buffer) catch return errors.invalid_handle;
    return errors.ok;
}
fn setSampler(handle: ?*RendererHandle, sampler: u64) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (sampler == 0) return errors.invalid_argument;
    if (renderer.frame.state != .recording and renderer.frame.state != .pass_active) return errors.invalid_state;
    if (sampler != 1 and sampler != 2) return errors.invalid_argument;
    renderer.use_linear_sampler = sampler == 2;
    return errors.ok;
}
fn draw(handle: ?*RendererHandle, vertex_buffer: u32, primitive_count: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (primitive_count == 0) return errors.invalid_argument;
    if (renderer.frame.state != .pass_active) {
        renderer.last_error = "draw requires active render pass";
        return errors.invalid_state;
    }
    renderer.draw(vertex_buffer, primitive_count) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.InvalidDraw, error.InvalidBuffer, error.UnsupportedVertexFormat => errors.invalid_argument,
            error.InvalidState => errors.invalid_state,
            error.NoDevice, error.ShaderDirectoryMissing, error.ShaderFileMissing, error.ShaderFileReadFailed, error.ShaderCreationFailed, error.PipelineCreateFailed => errors.sdl_error,
            else => errors.internal_error,
        };
    };
    return errors.ok;
}
fn drawIndexed(handle: ?*RendererHandle, index_buffer: u64, index_size: u32, first_index: u32, index_count: u32, vertex_offset: i32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (index_buffer == 0 or (index_size != 2 and index_size != 4) or index_count == 0) return errors.invalid_argument;
    if (renderer.frame.state != .pass_active) return errors.invalid_state;
    renderer.drawIndexed(index_buffer, index_size, first_index, index_count, vertex_offset) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.InvalidDraw, error.InvalidBuffer, error.VertexBufferMissing, error.UnsupportedVertexFormat => errors.invalid_argument,
            error.InvalidState => errors.invalid_state,
            error.NoDevice, error.ShaderDirectoryMissing, error.ShaderFileMissing, error.ShaderFileReadFailed, error.ShaderCreationFailed, error.PipelineCreateFailed => errors.sdl_error,
            else => errors.internal_error,
        };
    };
    return errors.ok;
}
fn drawTemporary(handle: ?*RendererHandle, info: ?*const TemporaryGeometryInfo, primitive_count: u32) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(TemporaryGeometryInfo) or info.?.data == null or info.?.byte_length == 0 or info.?.stride == 0 or primitive_count == 0) return errors.invalid_argument;
    if (renderer.frame.state != .pass_active) {
        renderer.last_error = "draw_temporary requires active render pass";
        return errors.invalid_state;
    }
    renderer.drawTemporary(info.?.data.?, info.?.byte_length, info.?.stride, info.?.format, primitive_count) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.InvalidDraw, error.InvalidState => errors.invalid_argument,
            error.OutOfMemory => errors.out_of_memory,
            else => errors.sdl_error,
        };
    };
    return errors.ok;
}
fn drawTemporaryIndexed(handle: ?*RendererHandle, info: ?*const TemporaryIndexedGeometryInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(TemporaryIndexedGeometryInfo)) return errors.invalid_argument;
    const value = info.?.*;
    if (value.vertex_data == null or value.vertex_bytes == 0 or value.stride == 0 or value.index_data == null or value.index_bytes == 0 or value.index_count == 0) return errors.invalid_argument;
    if (renderer.frame.state != .pass_active) {
        renderer.last_error = "draw_temporary_indexed requires active render pass";
        return errors.invalid_state;
    }
    renderer.drawTemporaryIndexed(value.vertex_data.?, value.vertex_bytes, value.stride, value.format, value.index_data.?, value.index_bytes, value.index_size, value.index_count) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.InvalidDraw, error.InvalidState => errors.invalid_argument,
            error.OutOfMemory => errors.out_of_memory,
            else => errors.sdl_error,
        };
    };
    return errors.ok;
}
pub fn gfxgpu_readback(handle: ?*RendererHandle, info: ?*ReadbackInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(ReadbackInfo) or info.?.width == 0 or info.?.height == 0 or info.?.data == null) return errors.invalid_argument;
    if (info.?.row_pitch < info.?.width * 4 or info.?.byte_length < info.?.row_pitch * info.?.height) return errors.invalid_argument;
    renderer.readback(@as([*]u8, @ptrCast(info.?.data.?))[0..info.?.byte_length], info.?.width, info.?.height, info.?.row_pitch) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.ReadbackUnavailable => errors.unsupported,
            error.ReadbackInvalid => errors.invalid_state,
            error.NoDevice, error.TransferBufferCreateFailed, error.CommandBufferFailed, error.CopyPassFailed, error.SubmitFailed, error.WaitForIdleFailed, error.TransferBufferMapFailed => errors.sdl_error,
        };
    };
    return errors.ok;
}

pub fn gfxgpu_readback_frame(handle: ?*RendererHandle, info: ?*ReadbackInfo) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    if (info == null or info.?.struct_size < @sizeOf(ReadbackInfo) or info.?.width == 0 or info.?.height == 0 or info.?.data == null) return errors.invalid_argument;
    if (info.?.row_pitch < info.?.width * 4 or info.?.byte_length < info.?.row_pitch * info.?.height) return errors.invalid_argument;
    renderer.readbackFrame(@as([*]u8, @ptrCast(info.?.data.?))[0..info.?.byte_length], info.?.width, info.?.height, info.?.row_pitch) catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.ReadbackUnavailable => errors.unsupported,
            error.ReadbackInvalid => errors.invalid_state,
            error.NoDevice, error.TransferBufferCreateFailed, error.CommandBufferFailed, error.CopyPassFailed, error.SubmitFailed, error.WaitForIdleFailed, error.TransferBufferMapFailed => errors.sdl_error,
        };
    };
    return errors.ok;
}

// The frame's ground for the land of the standing cliffs (Renderer.copyGround):
// asked for by the Scene once the terrain's tiles are drawn, and again before
// the units in a frame that shows such a land. Unsupported where
// the scene has no texture of its own to copy.
pub fn gfxgpu_copy_ground(handle: ?*RendererHandle) callconv(.c) Result {
    const renderer = withRenderer(handle) orelse return errors.invalid_handle;
    renderer.copyGround() catch |err| {
        renderer.last_error = @errorName(err);
        return switch (err) {
            error.GroundCopyUnavailable => errors.unsupported,
            error.InvalidState => errors.invalid_state,
            error.NoDevice, error.GroundTextureCreateFailed, error.RenderPassFailed => errors.sdl_error,
        };
    };
    return errors.ok;
}

const api = Api{
    .abi_version = abi_version,
    .struct_size = @sizeOf(Api),
    .create = create,
    .destroy = destroy,
    .get_last_error = getLastError,
    .get_live_counts = getLiveCounts,
    .begin_frame = beginFrame,
    .end_frame = endFrame,
    .present = present,
    .cancel_frame = cancelFrame,
    .clear = clear,
    .resize = resize,
    .set_viewport = setViewport,
    .set_transform = setTransform,
    .set_color = setColor,
    .set_fog = setFog,
    .set_state = setState,
    .create_texture = createTexture,
    .upload_texture = uploadTexture,
    .destroy_texture = destroyTexture,
    .create_render_target = createRenderTarget,
    .bind_render_target = bindRenderTarget,
    .create_buffer = createBuffer,
    .upload_buffer = uploadBuffer,
    .destroy_buffer = destroyBuffer,
    .set_texture = setTexture,
    .set_texture_stage = setTextureStage,
    .set_sampler = setSampler,
    .draw = draw,
    .draw_indexed = drawIndexed,
    .draw_temporary = drawTemporary,
    .bind_vertex_buffer = bindVertexBuffer,
    .draw_temporary_indexed = drawTemporaryIndexed,
    .set_present_fit = setPresentFit,
    .set_present_mode = setPresentMode,
    .set_overlay = setOverlay,
    .get_gpu_device = getGpuDevice,
    .set_frame_capture = setFrameCapture,
    .upload_texture_region = uploadTextureRegion,
};

// The size of the table as it shipped before the presentation entry points
// were appended. A caller compiled against that layout asks for exactly this
// many bytes, and the function pointers appended since (there are six now:
// set_present_fit, set_present_mode, set_overlay, get_gpu_device,
// set_frame_capture and upload_texture_region) do not exist in its struct at all - so requiring
// @sizeOf(Api) here would reject every such caller, which is what
// "appended, callers that predate it keep working via the struct_size
// check" is supposed to rule out.
const api_base_size: u32 = @offsetOf(Api, "set_present_fit");

pub fn gfxgpu_get_api(requested_version: u32, out_api: ?*Api) callconv(.c) Result {
    if (out_api == null) return errors.invalid_argument;
    if (requested_version != abi_version) return errors.unsupported;
    const requested_size = out_api.?.struct_size;
    if (requested_size < api_base_size) return errors.invalid_argument;
    // Fill only as far as the caller's table reaches. Assigning the whole
    // struct would write our size into an object that may be shorter.
    const copied = @min(requested_size, @as(u32, @sizeOf(Api)));
    const destination: [*]u8 = @ptrCast(out_api.?);
    const source: [*]const u8 = @ptrCast(&api);
    @memcpy(destination[0..copied], source[0..copied]);
    // Report what was actually written rather than either side's idea of the
    // full size, so a caller newer than this library can tell a short table
    // from a complete one and leave the entry points it did not get alone.
    out_api.?.struct_size = copied;
    return errors.ok;
}

test "the API table is filled to the caller's size and never past it" {
    // A caller compiled before the presentation entry points were appended
    // passes the shorter size. Model it with a full-size table whose tail is
    // poisoned - an unbounded assignment would overwrite the poison, which is
    // a write past the end of that caller's real object.
    var table: Api = undefined;
    const bytes: [*]u8 = @ptrCast(&table);
    @memset(bytes[0..@sizeOf(Api)], 0xAA);
    table.struct_size = api_base_size;
    try std.testing.expectEqual(errors.ok, gfxgpu_get_api(abi_version, &table));
    try std.testing.expectEqual(abi_version, table.abi_version);
    try std.testing.expect(table.create == api.create);
    try std.testing.expect(table.present == api.present);
    // struct_size reports what was written, so a caller newer than this
    // library can tell a short table from a complete one.
    try std.testing.expectEqual(api_base_size, table.struct_size);
    for (bytes[api_base_size..@sizeOf(Api)]) |byte|
        try std.testing.expectEqual(@as(u8, 0xAA), byte);

    // A caller of this vintage gets the whole table, appended entries and all.
    var full: Api = undefined;
    full.struct_size = @sizeOf(Api);
    try std.testing.expectEqual(errors.ok, gfxgpu_get_api(abi_version, &full));
    try std.testing.expectEqual(@as(u32, @sizeOf(Api)), full.struct_size);
    try std.testing.expect(full.set_present_mode == api.set_present_mode);
}

test "the overlay, device and capture entry points are in the table and validate their arguments" {
    var table: Api = undefined;
    table.struct_size = @sizeOf(Api);
    try std.testing.expectEqual(errors.ok, gfxgpu_get_api(abi_version, &table));
    try std.testing.expectEqual(@as(u32, @sizeOf(Api)), table.struct_size);

    try std.testing.expectEqual(errors.invalid_handle, table.set_overlay(null, null, null));
    try std.testing.expectEqual(errors.invalid_handle, table.set_frame_capture(null, 1));
    var device: ?*anyopaque = null;
    var format: u32 = 0;
    try std.testing.expectEqual(errors.invalid_handle, table.get_gpu_device(null, &device, &format));

    var renderer = renderer_mod.Renderer.init(std.testing.allocator);
    defer renderer.deinit();
    const handle: *RendererHandle = @ptrCast(&renderer);
    // No device yet: there is nothing to hand out.
    try std.testing.expectEqual(errors.invalid_state, table.get_gpu_device(handle, &device, &format));
    try std.testing.expectEqual(errors.invalid_argument, table.get_gpu_device(handle, null, &format));
    try std.testing.expectEqual(errors.ok, table.set_frame_capture(handle, 1));
    try std.testing.expect(renderer.capture_requested);
    try std.testing.expectEqual(errors.ok, table.set_overlay(handle, null, null));

    var pixels: [16]u8 = undefined;
    var info = ReadbackInfo{ .struct_size = @sizeOf(ReadbackInfo), .width = 2, .height = 2, .byte_length = pixels.len, .row_pitch = 8, .data = @ptrCast(&pixels) };
    try std.testing.expectEqual(errors.unsupported, gfxgpu_readback_frame(handle, &info));
    // A new request forgets the frame an older one kept: the read waits for
    // the next frame instead of handing back the old one.
    renderer.capture_ready = true;
    try std.testing.expectEqual(errors.ok, table.set_frame_capture(handle, 1));
    try std.testing.expect(!renderer.capture_ready);
}

test "a caller's struct is read only as far as its struct_size" {
    // The bytes past the caller's end are not its to read: an object compiled
    // against the shorter layout simply stops there. Every appended field
    // documents zero as its "caller stopped short" value, so that - not
    // whatever memory follows - is what a short copy has to produce.
    const source = CreateInfo{
        .struct_size = @sizeOf(CreateInfo),
        .flags = 2,
        .sdl_window = null,
        .width = 320,
        .height = 200,
        .shader_directory_utf8 = null,
        .preferred_driver_utf8 = null,
        .present_mode = 2,
    };
    const full = copyBoundedStruct(CreateInfo, &source, @sizeOf(CreateInfo));
    try std.testing.expectEqual(@as(u32, 2), full.present_mode);
    try std.testing.expectEqual(@as(u32, 320), full.width);
    const short = copyBoundedStruct(CreateInfo, &source, create_info_base_size);
    try std.testing.expectEqual(@as(u32, 0), short.present_mode);
    try std.testing.expectEqual(@as(u32, 320), short.width);
    // A caller asking for more than this library knows about gets our layout,
    // not a read past the end of our own table.
    const generous = copyBoundedStruct(CreateInfo, &source, @sizeOf(CreateInfo) + 64);
    try std.testing.expectEqual(@as(u32, 2), generous.present_mode);
}

test "C ABI uses fixed-width fields and rejects invalid API requests" {
    try std.testing.expectEqual(@as(usize, 4), @sizeOf(Result));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(u64));
    try std.testing.expectEqual(errors.invalid_argument, gfxgpu_get_api(abi_version, null));
    var api_short = api;
    api_short.struct_size = 1;
    try std.testing.expectEqual(errors.invalid_argument, gfxgpu_get_api(abi_version, &api_short));
    try std.testing.expectEqual(errors.unsupported, gfxgpu_get_api(abi_version + 1, &api_short));
}

test "ABI create and destroy balance and rejects null arguments" {
    var output: ?*RendererHandle = null;
    try std.testing.expectEqual(errors.invalid_argument, create(null, &output));
    var info = CreateInfo{
        .struct_size = @sizeOf(CreateInfo),
        .flags = 2,
        .sdl_window = null,
        .width = 640,
        .height = 480,
        .shader_directory_utf8 = null,
        .preferred_driver_utf8 = null,
    };
    try std.testing.expectEqual(errors.ok, create(&info, &output));
    try std.testing.expect(output != null);
    destroy(output);
    try std.testing.expectEqual(errors.invalid_handle, getLastError(null, null, 0, null));
    try std.testing.expectEqual(errors.invalid_argument, getLiveCounts(null, null));
}

test "standalone readback export validates its contract" {
    try std.testing.expectEqual(errors.invalid_handle, gfxgpu_readback(null, null));
    var output: ?*RendererHandle = null;
    var create_info = CreateInfo{
        .struct_size = @sizeOf(CreateInfo),
        .flags = 2,
        .sdl_window = null,
        .width = 2,
        .height = 2,
        .shader_directory_utf8 = null,
        .preferred_driver_utf8 = null,
    };
    try std.testing.expectEqual(errors.ok, create(&create_info, &output));
    defer destroy(output);
    var pixels: [16]u8 = undefined;
    var info = ReadbackInfo{ .struct_size = @sizeOf(ReadbackInfo), .width = 2, .height = 2, .byte_length = pixels.len, .row_pitch = 8, .data = &pixels };
    try std.testing.expectEqual(errors.unsupported, gfxgpu_readback(output, &info));
}
