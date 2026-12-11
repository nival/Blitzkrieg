const std = @import("std");
const build_support = @import("tools/zig/build_support.zig");
const package_policy = @import("tools/zig/verify_runtime.zig");
const season_textures_plan = @import("tools/zig/season_textures.zig");

/// Single source of truth for the game version. Bump the patch component with
/// every change. The version is embedded into Game.exe as a Win32 VERSIONINFO
/// resource and displayed on the title screen.
const game_version = std.SemanticVersion{ .major = 2, .minor = 0, .patch = 0 };

const cflags_debug = &.{
    "-D_WINDOWS",
    "-DWIN32",
    "-D_DEBUG",
    "-D_DO_CHECKED_CAST",
    "-D_STL_RANGE_CHECK",
    "-D_MT",
    "-D_DLL",
    "-Wno-deprecated-non-prototype",
};
const portable_cflags = &.{
    "-include",                     "Sources/src/Platform/PortableCrt.h",
    "-Wno-switch",                  "-Wno-enum-compare",
    "-Wno-deprecated-declarations", "-Wno-comment",
    "-Wno-pointer-to-int-cast",     "-Wno-implicit-float-conversion",
    "-Wno-c++11-narrowing",         "-Wno-c23-extensions",
    "-Wno-extra-tokens",            "-Wno-extra-qualification",
    "-Wno-logical-not-parentheses", "-D__stdcall=",
    "-DBK_STDCALL=",
    "-Wno-macro-redefined",         "-fPIC",
};
const portable_cppflags = portable_cflags.* ++ [_][]const u8{ "-std=c++17", "-nostdinc++", "-Wno-invalid-constexpr" };
const portable_cppflags_release = portable_cflags_release ++ [_][]const u8{ "-std=c++17", "-nostdinc++", "-Wno-invalid-constexpr" };

// The portable flag set is shared by both variants because the debug macros
// (_DEBUG, _DO_ASSERT_SLOW, _STL_RANGE_CHECK) gate code that has never been
// compiled outside Windows. The release macros are a different matter: without
// them a macOS release build still ran with assert() live and _FINALRELEASE
// undefined, so development-only code stayed in -- the unit name in the status
// bar, for one, carried its "id N,(frozen flags),CState," debug prefix.
const portable_cflags_release = portable_cflags.* ++ [_][]const u8{ "-DNDEBUG", "-D_FINALRELEASE" };

const cflags_release = &.{
    "-D_WINDOWS",
    "-DWIN32",
    "-DNDEBUG",
    "-D_FINALRELEASE",
    "-D_MT",
    "-D_DLL",
    "-Wno-deprecated-non-prototype",
};

const cppflags_debug = &.{
    // C++17 to match the mac build (clang's default there); the MSVC target
    // otherwise defaults to C++14, which empties <filesystem> out of the STL.
    // _HAS_AUTO_PTR_ETC keeps std::random_shuffle, which LegacyAlgorithm.h
    // uses to preserve the engine's historical shuffle sequences.
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-D_DEBUG",
    "-D_DO_ASSERT_SLOW",
    "-D_DO_CHECKED_CAST",
    "-D_STL_RANGE_CHECK",
    "-D_MT",
    "-D_DLL",
    "-fms-extensions",

    "-fms-compatibility",
    "-fms-compatibility",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-non-pod-varargs",
    "-Wno-extra-tokens",
    "-Wno-parentheses-equality",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
};

// -Dubsan-trap: compile UBSan checks as trap instructions (ud2) instead of the
// zig runtime that prints a panic and aborts. Traps raise an illegal-instruction
// exception at the faulting line, which GUI debuggers (vsdbg) break on directly.
var ubsan_trap = false;
var build_target_os: std.Target.Os.Tag = .windows;
var build_host_os: std.Target.Os.Tag = .windows;
/// The machine the build runs on, for the tools it builds and runs itself (shadercross
/// and its SPIRV-Tools, DXC and clang, the generators). b.graph.host is the native CPU,
/// and a cached tool only hits on the same CPU model: CI runners differ, so a tier job
/// on another model rebuilt the whole shader toolchain (run 39068432953: 18 seconds in
/// one job, 30 minutes in another from the same cache). The baseline CPU hits on every
/// runner. macOS keeps the native host: its runners share one CPU, and Zig fills in the
/// SDK paths only for a native query.
var portable_host: std.Build.ResolvedTarget = undefined;
// Windows has two ABIs and only one of them is Visual Studio. The MSVC
// helpers below used to gate on the OS alone, so a MinGW target picked up
// Visual Studio include paths and the msvcrt/ucrt import libraries it has no
// business linking - and failed when that toolchain was not installed.
var build_target_msvc: bool = true;
const cppflags_debug_trap = &(cppflags_debug.* ++ .{"-fsanitize-trap=undefined"});

const cppflags_release = &.{
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-DNDEBUG",
    "-D_FINALRELEASE",
    "-D_MT",
    "-D_DLL",
    "-fms-extensions",
    "-fms-compatibility",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-non-pod-varargs",
    "-Wno-extra-tokens",
    "-Wno-parentheses-equality",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
};

const cflags_sfx_debug = &.{
    "-D_WINDOWS",
    "-DWIN32",
    "-D_DEBUG",
    "-D_DO_CHECKED_CAST",
    "-D_STL_RANGE_CHECK",
    "-D_MT",
    "-D_DLL",
    "-DSFX_USE_OPEN_AUDIO_BACKEND",
    "-Wno-deprecated-non-prototype",
};

const cflags_sfx_release = &.{
    "-D_WINDOWS",
    "-DWIN32",
    "-DNDEBUG",
    "-D_FINALRELEASE",
    "-D_MT",
    "-D_DLL",
    "-DSFX_USE_OPEN_AUDIO_BACKEND",
    "-Wno-deprecated-non-prototype",
};

const cppflags_sfx_debug = &.{
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-D_DEBUG",
    "-D_DO_ASSERT_SLOW",
    "-D_DO_CHECKED_CAST",
    "-D_STL_RANGE_CHECK",
    "-D_MT",
    "-D_DLL",
    "-DSFX_USE_OPEN_AUDIO_BACKEND",
    "-fms-extensions",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-microsoft-cast",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
    "-Wno-pointer-compare",
};

const cppflags_sfx_release = &.{
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-DNDEBUG",
    "-D_FINALRELEASE",
    "-D_MT",
    "-D_DLL",
    "-DSFX_USE_OPEN_AUDIO_BACKEND",
    "-fms-extensions",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-microsoft-cast",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
    "-Wno-pointer-compare",
};

const zlib_sources = &.{
    "Sources/src/zlib/adler32.c",
    "Sources/src/zlib/compress.c",
    "Sources/src/zlib/crc32.c",
    "Sources/src/zlib/deflate.c",
    "Sources/src/zlib/gzio.c",
    "Sources/src/zlib/infblock.c",
    "Sources/src/zlib/infcodes.c",
    "Sources/src/zlib/inffast.c",
    "Sources/src/zlib/inflate.c",
    "Sources/src/zlib/inftrees.c",
    "Sources/src/zlib/infutil.c",
    "Sources/src/zlib/trees.c",
    "Sources/src/zlib/uncompr.c",
    "Sources/src/zlib/zutil.c",
};

const libpng_sources = &.{
    "Sources/src/libpng/png.c",
    "Sources/src/libpng/pngerror.c",
    "Sources/src/libpng/pnggccrd.c",
    "Sources/src/libpng/pngget.c",
    "Sources/src/libpng/pngmem.c",
    "Sources/src/libpng/pngpread.c",
    "Sources/src/libpng/pngread.c",
    "Sources/src/libpng/pngrio.c",
    "Sources/src/libpng/pngrtran.c",
    "Sources/src/libpng/pngrutil.c",
    "Sources/src/libpng/pngset.c",
    "Sources/src/libpng/pngtrans.c",
    "Sources/src/libpng/pngvcrd.c",
    "Sources/src/libpng/pngwio.c",
    "Sources/src/libpng/pngwrite.c",
    "Sources/src/libpng/pngwtran.c",
    "Sources/src/libpng/pngwutil.c",
};

const misc_sources = &.{
    "Sources/src/Platform/Debug.cpp",
    "Sources/src/PlatformABI/PlatformClient.cpp",
    "Sources/src/Platform/DynamicLibrary.cpp",
    "Sources/src/Platform/LegacyVariant.cpp",
    "Sources/src/Platform/Paths.cpp",
    "Sources/src/Platform/Sync.cpp",
    "Sources/src/Platform/System.cpp",
    "Sources/src/Misc/FileUtils.cpp",
    "Sources/src/Misc/FreeIDs.cpp",
    "Sources/src/Misc/GRect.cpp",
    "Sources/src/Misc/HPTimer.cpp",
    "Sources/src/Misc/Spline.cpp",
    "Sources/src/Misc/StrProc.cpp",
    "Sources/src/Misc/Win32Random.cpp",
    "Sources/src/Misc/StdAfx.cpp",
    "Sources/src/Misc/BasicObjectFactory.cpp",
    "Sources/src/Misc/Manipulator.cpp",
    "Sources/src/Misc/Thread.cpp",
};

const image_sources = &.{
    "Sources/src/Image/ImageBMP.cpp",
    "Sources/src/Image/ImageMMP.cpp",
    "Sources/src/Image/ImageObjectFactory.cpp",
    "Sources/src/Image/ImagePNG.cpp",
    "Sources/src/Image/ImageProcessor.cpp",
    "Sources/src/Image/ImageReal.cpp",
    "Sources/src/Image/DxtCodec.cpp",
    "Sources/src/Image/ImageScale.cpp",
    "Sources/src/Image/ImageTGA.cpp",
    "Sources/src/Image/RectsComposition.cpp",
    "Sources/src/Image/GlobalsLoader.cpp",
    "Sources/src/Image/StdAfx.cpp",
};

const lualib_c_sources = &.{
    "Sources/src/LuaLib/LuaSrc/lapi.c",
    "Sources/src/LuaLib/LuaSrc/lcode.c",
    "Sources/src/LuaLib/LuaSrc/ldebug.c",
    "Sources/src/LuaLib/LuaSrc/ldo.c",
    "Sources/src/LuaLib/LuaSrc/lfunc.c",
    "Sources/src/LuaLib/LuaSrc/lgc.c",
    "Sources/src/LuaLib/LuaSrc/llex.c",
    "Sources/src/LuaLib/LuaSrc/lmem.c",
    "Sources/src/LuaLib/LuaSrc/lobject.c",
    "Sources/src/LuaLib/LuaSrc/lparser.c",
    "Sources/src/LuaLib/LuaSrc/lstate.c",
    "Sources/src/LuaLib/LuaSrc/lstring.c",
    "Sources/src/LuaLib/LuaSrc/ltable.c",
    "Sources/src/LuaLib/LuaSrc/ltm.c",
    "Sources/src/LuaLib/LuaSrc/lundump.c",
    "Sources/src/LuaLib/LuaSrc/lvm.c",
    "Sources/src/LuaLib/LuaSrc/lzio.c",
};

const lualib_cpp_sources = &.{
    "Sources/src/LuaLib/Script.cpp",
};

const net_sources = &.{
    "Sources/src/Net/GlobalsLoader.cpp",
    "Sources/src/Net/StdAfx.cpp",
    "Sources/src/Net/NetA4.cpp",
    "Sources/src/Net/NetAcks.cpp",
    "Sources/src/Net/NetConnection.cpp",
    "Sources/src/Net/NetDriverConsts.cpp",
    "Sources/src/Net/NetLogin.cpp",
    "Sources/src/Net/NetLowest.cpp",
    "Sources/src/Net/NetPeer2Peer.cpp",
    "Sources/src/Net/NetServerInfo.cpp",
    "Sources/src/Net/NetStream.cpp",
    "Sources/src/Net/NetObjectFactory.cpp",
    "Sources/src/Net/Streams.cpp",
};

const input_sources = &.{
    "Sources/src/Input/GlobalsLoader.cpp",
    "Sources/src/Input/StdAfx.cpp",
    "Sources/src/Input/InputCodes.cpp",
    "Sources/src/Input/InputAPI.cpp",
    "Sources/src/Input/InputBinder.cpp",
    "Sources/src/Input/InputObjectFactory.cpp",
    "Sources/src/Input/InputSlider.cpp",
    "Sources/src/Input/Visitors.cpp",
};

const formats_sources = &.{
    "Sources/src/Formats/StdAfx.cpp",
    "Sources/src/Formats/fmtAIGeneral.cpp",
    "Sources/src/Formats/fmtAnimation.cpp",
    "Sources/src/Formats/fmtEffect.cpp",
    "Sources/src/Formats/fmtFont.cpp",
    "Sources/src/Formats/fmtMap.cpp",
    "Sources/src/Formats/fmtMesh.cpp",
    "Sources/src/Formats/fmtSound.cpp",
    "Sources/src/Formats/fmtSprite.cpp",
    "Sources/src/Formats/fmtTerrain.cpp",
    "Sources/src/Formats/fmtUnitCreation.cpp",
    "Sources/src/Formats/fmtVSO.cpp",
};

const anim_sources = &.{
    "Sources/src/Anim/GlobalsLoader.cpp",
    "Sources/src/Anim/StdAfx.cpp",
    "Sources/src/Anim/MeshAnimation.cpp",
    "Sources/src/Anim/SpriteAnimation.cpp",
    "Sources/src/Anim/AnimationManager.cpp",
    "Sources/src/Anim/AnimObjectFactory.cpp",
    "Sources/src/Anim/MatrixEffectorJogging.cpp",
    "Sources/src/Anim/MatrixEffectorLeveling.cpp",
};

const common_sources = &.{
    "Sources/src/Common/StdAfx.cpp",
    "Sources/src/Common/MapObject.cpp",
    "Sources/src/Common/MOBridge.cpp",
    "Sources/src/Common/MOBuilding.cpp",
    "Sources/src/Common/MOEntrenchment.cpp",
    "Sources/src/Common/MOObject.cpp",
    "Sources/src/Common/MOProjectile.cpp",
    "Sources/src/Common/MOSquad.cpp",
    "Sources/src/Common/TurnPreload.cpp",
    "Sources/src/Common/MOUnit.cpp",
    "Sources/src/Common/MOUnitInfantry.cpp",
    "Sources/src/Common/MOUnitMechanical.cpp",
    "Sources/src/Common/Passangers.cpp",
    "Sources/src/Common/UISquadElement.cpp",
    "Sources/src/Common/WorldBase.cpp",
    "Sources/src/Common/InterfaceScreenBase.cpp",
};

const ui_sources = &.{
    "Sources/src/UI/GlobalsLoader.cpp",
    "Sources/src/UI/StdAfx.cpp",
    "Sources/src/UI/UIBasic.cpp",
    "Sources/src/UI/UIBasicM.cpp",
    "Sources/src/UI/UIInternal.cpp",
    "Sources/src/UI/UIInternalM.cpp",
    "Sources/src/UI/UIColorTextScroll.cpp",
    "Sources/src/UI/UIButton.cpp",
    "Sources/src/UI/UIConsole.cpp",
    "Sources/src/UI/UICreditsScroller.cpp",
    "Sources/src/UI/UIDialog.cpp",
    "Sources/src/UI/UIEdit.cpp",
    "Sources/src/UI/UIMessageBox.cpp",
    "Sources/src/UI/UIMiniMap.cpp",
    "Sources/src/UI/UINumberIndicator.cpp",
    "Sources/src/UI/UIScreen.cpp",
    "Sources/src/UI/UIScrollText.cpp",
    "Sources/src/UI/UISlider.cpp",
    "Sources/src/UI/UIStatusBar.cpp",
    "Sources/src/UI/UITimeCounter.cpp",
    "Sources/src/UI/UIVideoButton.cpp",
    "Sources/src/UI/UIComplexScroll.cpp",
    "Sources/src/UI/UIComboBox.cpp",
    "Sources/src/UI/UIList.cpp",
    "Sources/src/UI/UIListSorter.cpp",
    "Sources/src/UI/UIMedals.cpp",
    "Sources/src/UI/UIObjectiveScreen.cpp",
    "Sources/src/UI/UIObjMap.cpp",
    "Sources/src/UI/UIShortcutBar.cpp",
    "Sources/src/UI/UITree.cpp",
    "Sources/src/UI/MaskManager.cpp",
    "Sources/src/UI/UIMask.cpp",
    "Sources/src/UI/UIObjectFactory.cpp",
};

const sfx_cpp_sources = &.{
    "Sources/src/SFX/AudioBackend.cpp",
    "Sources/src/SFX/AudioBackendOpen.cpp",
    "Sources/src/SFX/GlobalsLoader.cpp",
    "Sources/src/SFX/StdAfx.cpp",
    "Sources/src/SFX/SampleSounds.cpp",
    "Sources/src/SFX/SoundsSerialize.cpp",
    "Sources/src/SFX/StreamingSound.cpp",
    "Sources/src/SFX/SoundEngine.cpp",
    "Sources/src/SFX/SoundManager.cpp",
    "Sources/src/SFX/SoundObjectFactory.cpp",
    "Sources/src/SFX/StreamFadeOff.cpp",
};

const sfx_c_sources = &.{
    "Sources/src/SFX/AudioBackendXiphVorbis.c",
    "Sources/sdk/xiph/ogg-1.3.5/src/bitwise.c",
    "Sources/sdk/xiph/ogg-1.3.5/src/framing.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/analysis.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/bitrate.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/block.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/codebook.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/envelope.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/floor0.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/floor1.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/info.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/lookup.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/lpc.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/lsp.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/mapping0.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/mdct.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/psy.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/registry.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/res0.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/sharedbook.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/smallft.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/synthesis.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/vorbisfile.c",
    "Sources/sdk/xiph/vorbis-1.3.7/lib/window.c",
};

const gfx_sources = &.{
    "Sources/src/GFX/GlobalsLoader.cpp",
    "Sources/src/GFX/StdAfx.cpp",
    "Sources/src/GFX/GFXObjectFactory.cpp",
    "Sources/src/GFX/GraphicsEngine.cpp",
    "Sources/src/GFX/VideoCheck.cpp",
    "Sources/src/GFX/Texture.cpp",
    "Sources/src/GFX/TextureManager.cpp",
    "Sources/src/GFX/GeometryBuffer.cpp",
    "Sources/src/GFX/GeometryManager.cpp",
    "Sources/src/GFX/GeometryMesh.cpp",
    "Sources/src/GFX/RangeAllocs.cpp",
    "Sources/src/GFX/Clipping.cpp",
    "Sources/src/GFX/Font.cpp",
    "Sources/src/GFX/FontManager.cpp",
    "Sources/src/GFX/GFXTextVisitors.cpp",
    "Sources/src/GFX/Text.cpp",
};

const gfx_gpu_sources = &.{
    "Sources/src/GFXGPU/GraphicsEngineGpu.cpp",
    "Sources/src/GFXGPU/TextureGpu.cpp",
    "Sources/src/GFXGPU/GeometryBufferGpu.cpp",
    "Sources/src/GFXGPU/MeshGpu.cpp",
    "Sources/src/GFXGPU/MeshManagerGpu.cpp",
    "Sources/src/GFXGPU/GlobalsLoader.cpp",
    "Sources/src/GFXGPU/GfxGpuObjectFactory.cpp",
    "Sources/src/GFXGPU/BkTextBridge.cpp",
};

fn auditDefaultRendererInputs(files: []const []const u8) void {
    const forbidden = [_][]const u8{ "GraphicsEngine.cpp", "Texture.cpp", "GeometryBuffer.cpp", "d3d9", "dxguid", "Specific.h" };
    for (files) |file| {
        for (forbidden) |token| {
            if (std.mem.indexOf(u8, file, token) != null) {
                std.log.err("SDL GPU renderer input audit failed: {s} contains {s}", .{ file, token });
                @panic("default renderer contains legacy D3D input");
            }
        }
    }
}

const randommapgen_sources = &.{
    "Sources/src/RandomMapGen/StdAfx.cpp",
    "Sources/src/RandomMapGen/BetaSpline.cpp",
    "Sources/src/RandomMapGen/PNoise.cpp",
    "Sources/src/RandomMapGen/TerrainBuilder.cpp",
    "Sources/src/RandomMapGen/TerrainGenerator.cpp",
    "Sources/src/RandomMapGen/IB_Methods.cpp",
    "Sources/src/RandomMapGen/IB_StaticMethods.cpp",
    "Sources/src/RandomMapGen/LA_Methods.cpp",
    "Sources/src/RandomMapGen/MapInfo_CheckSums.cpp",
    "Sources/src/RandomMapGen/MapInfo_Consts.cpp",
    "Sources/src/RandomMapGen/MapInfo_Methods.cpp",
    "Sources/src/RandomMapGen/MapInfo_StaticMethods.cpp",
    "Sources/src/RandomMapGen/MapInfo_StaticMethods_MiniMapCreation.cpp",
    "Sources/src/RandomMapGen/MapInfo_StaticMethods_RMGeneration.cpp",
    "Sources/src/RandomMapGen/MapInfo_StaticMethods_SoundsCreation.cpp",
    "Sources/src/RandomMapGen/MiniMap_Methods.cpp",
    "Sources/src/RandomMapGen/Polygons_Methods.cpp",
    "Sources/src/RandomMapGen/Registry_Sources.cpp",
    "Sources/src/RandomMapGen/Resource_Functions.cpp",
    "Sources/src/RandomMapGen/Resource_Methods.cpp",
    "Sources/src/RandomMapGen/Resource_StaticMethods.cpp",
    "Sources/src/RandomMapGen/RMG_Consts.cpp",
    "Sources/src/RandomMapGen/RMG_Methods.cpp",
    "Sources/src/RandomMapGen/RMG_StaticMethods.cpp",
    "Sources/src/RandomMapGen/RP_Methods.cpp",
    "Sources/src/RandomMapGen/VA_Methods.cpp",
    "Sources/src/RandomMapGen/VA_StaticMethods.cpp",
    "Sources/src/RandomMapGen/VSO_Methods.cpp",
    "Sources/src/RandomMapGen/VSO_StaticMethods.cpp",
};

const main_sources = &.{
    "Sources/src/Main/StdAfx.cpp",
    "Sources/src/Main/iMainInternal.cpp",
    "Sources/src/Main/MainLoopCommands.cpp",
    "Sources/src/Main/MainObjectFactory.cpp",
    "Sources/src/Main/RandomMapHelper.cpp",
    "Sources/src/Main/GameTimerInternal.cpp",
    "Sources/src/Main/GameDB.cpp",
    "Sources/src/Main/GameStats.cpp",
    "Sources/src/Main/RPGStats.cpp",
    "Sources/src/Main/FilesInspector.cpp",
    "Sources/src/Main/InitGlobalVarConsts.cpp",
    "Sources/src/Main/Initialization.cpp",
    "Sources/src/Main/LoadDLLs.cpp",
    "Sources/src/Main/TextManager.cpp",
    "Sources/src/Main/TextObject.cpp",
    "Sources/src/Main/TextLayers.cpp",
    "Sources/src/Main/TextPrecedence.cpp",
    "Sources/src/Main/AILogicCommand.cpp",
    "Sources/src/Main/AILogicCommandInternal.cpp",
    "Sources/src/Main/MultiPlayerTransceiver.cpp",
    "Sources/src/Main/SinglePlayerTransceiver.cpp",
    "Sources/src/Main/ChatMessages.cpp",
    "Sources/src/Main/GameCreationMessages.cpp",
    "Sources/src/Main/MessagesStore.cpp",
    "Sources/src/Main/ServersListMessages.cpp",
    "Sources/src/Main/assert.cpp",
    "Sources/src/Main/GameCreation.cpp",
    "Sources/src/Main/GamePlaying.cpp",
    "Sources/src/Main/LanChat.cpp",
    "Sources/src/Main/MultiplayerInternal.cpp",
    "Sources/src/Main/ServerInfo.cpp",
    "Sources/src/Main/ServersList.cpp",
    "Sources/src/Main/CommandsHistory.cpp",
    "Sources/src/Main/PlayerScenarioInfo.cpp",
    "Sources/src/Main/PlayerSkill.cpp",
    "Sources/src/Main/ScenarioStatistics.cpp",
    "Sources/src/Main/ScenarioTracker2Internal.cpp",
    "Sources/src/Main/UserProfile.cpp",
    "Sources/src/Main/BetaKey.cpp",
};

const game_sources = &.{
    "Sources/src/Game/GlobalsLoader.cpp",
    "Sources/src/Game/StdAfx.cpp",
    "Sources/src/Game/GameMain.cpp",
    "Sources/src/Game/main.cpp",
    "Sources/src/Game/GameFrame.cpp",
    "Sources/src/Game/SysKeys.cpp",
    "Sources/src/Game/MouseCapture.cpp",
    "Sources/src/Main/CloudSyncFacade.cpp",
    "Sources/src/Platform/CloudSyncLoader.cpp",
    "Sources/src/Platform/SDLApplication.cpp",
};
const windows_game_sources = &.{
    "Sources/src/Game/WindowsMain.cpp",
    "Sources/src/Game/WinFrame.cpp",
};

// P00-M01 keeps this manifest next to the source declarations. The audit
// derives playable paths from these declarations and fails if a new source
// array is not classified, so additions cannot silently escape inventory.
const runtime_platform_playable_source_arrays = &.{
    "zlib_sources",    "libpng_sources", "misc_sources",    "image_sources",   "lualib_c_sources",     "lualib_cpp_sources",
    "net_sources",     "input_sources",  "formats_sources", "anim_sources",    "common_sources",       "ui_sources",
    "sfx_cpp_sources", "sfx_c_sources",  "gfx_sources",     "gfx_gpu_sources", "randommapgen_sources", "main_sources",
    "game_sources",    "windows_game_sources",
};
const runtime_platform_non_playable_source_arrays = &.{};
const runtime_platform_playable_link_module_names = &.{
    "module",     "game_module",    "net_module", "input_module", "sfx_module",
    "gfx_module", "gfx_gpu_module",
};
const runtime_platform_playable_build_functions = &.{
    "addLegacyProjectDll", "addGame", "addNet", "addInput", "addSFX", "addGFX", "addGFXGPU",
};

const cppflags_game_debug = &.{
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-D_DEBUG",
    "-D_DO_ASSERT_SLOW",
    "-D_DO_SEH",
    "-D_DO_CHECKED_CAST",
    "-D_STL_RANGE_CHECK",
    "-D_MT",
    "-D_DLL",
    "-fms-extensions",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
};

const cppflags_game_release = &.{
    "-std=c++17",
    "-D_HAS_AUTO_PTR_ETC=1",
    "-D_WINDOWS",
    "-DWIN32",
    "-DNDEBUG",
    "-D_FINALRELEASE",
    "-D_MT",
    "-D_DLL",
    "-fms-extensions",
    "-fdelayed-template-parsing",
    "-Wno-deprecated-declarations",
    "-Wno-microsoft-template",
    "-Wno-nonportable-include-path",
    "-Wno-reserved-user-defined-literal",
    "-Wno-comment",
    "-Wno-enum-compare",
    "-Wno-microsoft-enum-forward-reference",
    "-Wno-return-type",
    "-Wno-address-of-temporary",
    "-Wno-switch",
    "-Wno-unused-command-line-argument",
};

/// Zig 0.17 no longer exposes --sysroot to build.zig, so a macOS build against an explicit SDK passes
/// these three paths instead; they are also forwarded to the sdl package, which has the same options.
/// Declared once in build(); options may not be declared twice.
var system_include_path_option: ?std.Build.LazyPath = null;
var system_framework_path_option: ?std.Build.LazyPath = null;
var library_path_option: ?std.Build.LazyPath = null;

/// Absolute path of `sub` under a package's build root. The 0.17 build API dropped getPath, so run
/// steps get their path strings from here; a relative root would silently change the args, so it asserts.
/// stage.zig's executable, set in build() before the editors and tools that installBesideGame
/// puts beside Game.
var stage_tool_artifact: ?*std.Build.Step.Compile = null;

/// Installs an executable into the game installation beside Game, after install-game, and returns
/// the step after which the installed copy is ready to run. Zig links every dynamic library with
/// a cwd-relative -rpath into its build-cache directory; stage.zig drops those from what it
/// stages, but an executable installed here bypasses it, and the cache's libSDL3 then loads
/// beside the installed one when it starts from the repository root (two SDL3 copies, CI's
/// "Check the installed SDL3"). So on macOS the installed copy goes through
/// `stage-game --drop-rpaths`, which deletes them and signs it again.
fn installBesideGame(b: *std.Build, artifact: *std.Build.Step.Compile, stage_root: []const u8, install_game_step: *std.Build.Step, options: std.Build.Step.InstallArtifact.Options) *std.Build.Step {
    var install_options = options;
    install_options.dest_dir = .{ .override = .{ .custom = stage_root["zig-out/".len..] } };
    const install = b.addInstallArtifact(artifact, install_options);
    install.step.dependOn(install_game_step);
    if (build_host_os != .macos or artifact.rootModuleTarget().os.tag != .macos) return &install.step;
    const drop = b.addRunArtifact(stage_tool_artifact.?);
    drop.addArgs(&.{ "--drop-rpaths", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, artifact.out_filename })) });
    // The installed file is not a declared input: a fresh install copies the rpaths back in.
    drop.has_side_effects = true;
    drop.step.dependOn(&install.step);
    return &drop.step;
}

fn rootPath(b: *std.Build, sub: []const u8) []const u8 {
    const joined = b.root.joinString(b.allocator, sub) catch @panic("OOM");
    std.debug.assert(std.fs.path.isAbsolute(joined));
    // joinString keeps the sub path as written, so a "/" would stay inside a Windows path; the editors
    // compare these strings with OS paths they build themselves, which carry only the native separator.
    return b.pathResolve(&.{joined});
}

/// Like rootPath for a fetched package. Its root is reported relative to the build root, so it is
/// resolved against ours before the absolute check. An already absolute root is resolved too: joinString
/// keeps `sub` as written, so "bin/x64" would otherwise leave a "/" in the Windows PATH entry.
fn dependencyRootPath(b: *std.Build, dep: *std.Build.Dependency, sub: []const u8) []const u8 {
    const joined = dep.builder.root.joinString(b.allocator, sub) catch @panic("OOM");
    const resolved = if (std.fs.path.isAbsolute(joined)) b.pathResolve(&.{joined}) else b.pathResolve(&.{ rootPath(b, ""), joined });
    std.debug.assert(std.fs.path.isAbsolute(resolved));
    return resolved;
}

/// Engine-hosted runs fail on a leaked block of ours (exit 3), as every other tier does. They used to
/// only count (D079) while LeakObjectsOnExit, the CLinkObject registries and the hosts' missing
/// shutdowns leaked; those are fixed and the count is zero on every platform. The mode is the
/// strict `1`, which counts without walking the records, so a tier with a regression fails at once
/// instead of symbolizing stacks for minutes. Run a failing tier by hand with BK_MEM_REPORT=log
/// (and -Dbk-mem-stack-frames=24 on Linux and macOS x64) for the stacks. Foreign libraries'
/// blocks (libLLVM under Mesa, CoreML) are reported per library and never fail.
fn setLeakReportStrict(run: *std.Build.Step.Run) void {
    run.setEnvironmentVariable("BK_MEM_REPORT", "1");
}

/// A tool a test runs reports what it wrote on stdout, for a human at a terminal. The test
/// judges the files instead, so the report is kept out of a passing run (a test that passes
/// prints nothing); stderr, where the tool says why it failed, still reaches the terminal. A
/// captured stdout would make the run cacheable, so it is marked as having side effects: the
/// tool reads Data and the fixtures by plain path, which the cache does not see.
fn discardToolStdOut(run: *std.Build.Step.Run) void {
    _ = run.captureStdOut(.{});
    run.has_side_effects = true;
}

/// A test whose run writes to stderr even when it passes: code under test that reports on
/// stderr on purpose (a diagnostic with no host attached, an unattended error box), the Zig
/// test runner's per-test lines in terminal mode, an editor's scripted run (its frame and action
/// trail, the PASS line, the engine's DebugTrace in a debug build) or BkMemory's per-library
/// foreign-block lines of a clean report. The stream is captured, so a pass prints
/// nothing, and a failing exit code still shows all of it with the step's error. A check of
/// the text (expectStdErrMatch) would not: Zig then reports a wrong exit code without the
/// stderr, which loses a leak report or a failed check's line. Marked as having side effects
/// because a captured stream would make the run cacheable.
fn captureStdErrForFailure(run: *std.Build.Step.Run) void {
    _ = run.captureStdErr(.{});
    run.has_side_effects = true;
}

/// Appends `dir` to the run step's PATH like the removed Run.addPathDir did.
fn addPathDir(run: *std.Build.Step.Run, dir: []const u8) void {
    const b = run.step.owner;
    const env = run.getEnvMap();
    if (env.get("PATH")) |prev| {
        env.put("PATH", b.fmt("{s}{c}{s}", .{ prev, std.fs.path.delimiter, dir })) catch @panic("OOM");
    } else {
        env.put("PATH", b.dupePath(dir)) catch @panic("OOM");
    }
}

pub fn build(b: *std.Build) void {
    // The process directory must hold build.zig: zig walks up and happily
    // starts the build from anywhere below the checkout, but the relative
    // compiler paths (the forced PortableCrt include, the cache manifests)
    // anchor in the process directory and fail with a FileNotFound far from
    // the real cause. Fail here, where the message says what to do.
    var cwd_dir = std.Io.Dir.cwd();
    const in_root = if (cwd_dir.access(b.graph.io, "build.zig", .{})) |_| true else |_| false;
    if (!in_root) {
        std.debug.print(
            \\run `zig build` from the checkout root (the folder holding build.zig), not from the current directory:
            \\the compile's relative paths anchor in the process directory and the caches
            \\fail with a FileNotFound far from the real cause.
            \\
        , .{});
        std.process.exit(1);
    }
    system_include_path_option = b.option(std.Build.LazyPath, "system_include_path", "System header search path for macOS cross builds (replaces --sysroot)");
    system_framework_path_option = b.option(std.Build.LazyPath, "system_framework_path", "System framework search path for macOS cross builds (replaces --sysroot)");
    library_path_option = b.option(std.Build.LazyPath, "library_path", "Library search path for macOS cross builds (replaces --sysroot)");
    // The default target follows the host CPU on Linux as it already did on
    // macOS. This branch used to hardcode x86_64, so a plain `zig build` on an
    // arm64 Linux host silently cross-compiled for x86_64 and then failed to
    // find /usr/lib/x86_64-linux-gnu/libstdc++.so.6.
    const default_target: std.Target.Query = switch (b.graph.host.result.os.tag) {
        .linux => switch (b.graph.host.result.cpu.arch) {
            .aarch64 => .{
                .cpu_arch = .aarch64,
                .os_tag = .linux,
                .abi = .gnu,
            },
            else => .{
                .cpu_arch = .x86_64,
                .os_tag = .linux,
                .abi = .gnu,
            },
        },
        .windows => .{
            .cpu_arch = .x86_64,
            .os_tag = .windows,
            .abi = .msvc,
        },
        .macos => switch (b.graph.host.result.cpu.arch) {
            .x86_64 => .{
                .cpu_arch = .x86_64,
                .os_tag = .macos,
            },
            .aarch64 => .{
                .cpu_arch = .aarch64,
                .os_tag = .macos,
            },
            else => .{
                .cpu_arch = .x86_64,
                .os_tag = .macos,
            },
        },
        else => .{
            .cpu_arch = .x86_64,
            .os_tag = .linux,
            .abi = .gnu,
        },
    };

    var selected_target = b.standardTargetOptions(.{
        .default_target = default_target,
    });
    // The Linux build compiles against the host's GCC libstdc++ headers and
    // links its shared libstdc++ (linkCxxRuntime), and those headers assume
    // the host's glibc - GCC 13's <ext/atomicity.h> unconditionally includes
    // <sys/single_threaded.h>, which needs glibc 2.32+. An unversioned
    // -Dtarget=x86_64-linux-gnu makes zig model its older cross-default
    // glibc, whose bundled headers reject that include with an #error. When
    // building on a Linux host for Linux, adopt the host's detected glibc
    // version unless the command line pinned one explicitly.
    if (b.graph.host.result.os.tag == .linux and
        selected_target.result.os.tag == .linux and
        selected_target.result.abi.isGnu() and
        selected_target.query.glibc_version == null)
    {
        var query = selected_target.query;
        query.glibc_version = b.graph.host.result.os.version_range.linux.glibc;
        selected_target = b.resolveTargetQuery(query);
    }
    // The editor's single-instance socket (Sources/editor/app/single_instance.zig) is an
    // AF_UNIX stream socket, which Windows has had since Windows 10 version 1803 (build
    // 17063, "redstone 4"). The std keeps `net.UnixAddress` behind
    // `builtin.os.version_range.windows.isAtLeast(.win10_rs4)`, and a target that names no
    // Windows version leaves that unknown - read as false - so a plain
    // -Dtarget=x86_64-windows-msvc build would have a second launch that never reaches the
    // first (its socket tests fail with AddressFamilyUnsupported). Name the oldest Windows
    // this project builds for unless the command line pinned a version.
    if (selected_target.result.os.tag == .windows and selected_target.query.os_version_min == null) {
        var query = selected_target.query;
        query.os_version_min = .{ .windows = .win10_rs4 };
        selected_target = b.resolveTargetQuery(query);
    }
    const platform = build_support.classify(selected_target.result) catch @panic("unsupported target; supported triples are x86_64-windows-msvc, x86_64-windows-gnu, x86_64-linux-gnu, aarch64-linux-gnu, x86_64-macos, and aarch64-macos");
    build_target_os = selected_target.result.os.tag;
    build_target_msvc = build_support.usesMsvc(platform);
    build_host_os = b.graph.host.result.os.tag;
    portable_host = if (b.graph.host.result.os.tag == .macos) b.graph.host else b.resolveTargetQuery(.{ .cpu_model = .baseline });
    // Runtime eligibility follows the host OS and CPU. Windows can execute
    // an MSVC-targeted binary even when the Zig host itself reports the GNU
    // Windows ABI (the common Scoop Zig installation does); ABI selection is
    // still enforced by the target and linker configuration below.
    const native_target = selected_target.result.os.tag == b.graph.host.result.os.tag and
        selected_target.result.cpu.arch == b.graph.host.result.cpu.arch;
    // Preserve an explicitly selected target for project artifacts, but let
    // dependencies see Zig's native target query when the OS and CPU match.
    // SDL distinguishes native macOS builds from cross-compiles using the
    // target query; forwarding `-Dtarget=aarch64-macos` verbatim on an Apple
    // Silicon host incorrectly makes SDL require an explicit SDK sysroot.
    // Off macOS the dependencies get the baseline-CPU host (portable_host): with
    // the native CPU a cached SDL only hit on the same CPU model.
    const dependency_target = if (native_target and
        selected_target.result.abi == b.graph.host.result.abi) portable_host else selected_target;
    // The project's own macOS modules link SDL's Apple frameworks transitively.
    // Zig only populates SDK framework search paths for a *native* target query,
    // so an explicit `-Dtarget=aarch64-macos` yields "searched paths: none" at
    // link time. Reuse the native query on Apple hosts; Windows and Linux keep
    // the explicitly selected target unchanged.
    const target = if (selected_target.result.os.tag == .macos) dependency_target else selected_target;
    const test_mode_text = b.option([]const u8, "test-mode", "Test execution mode: compile or run") orelse switch (build_support.defaultTestMode(native_target)) {
        .compile => "compile",
        .run => "run",
    };
    const test_mode = build_support.parseTestMode(test_mode_text) catch @panic("invalid -Dtest-mode; expected compile or run");
    build_support.validateTestMode(test_mode, native_target) catch @panic("-Dtest-mode=run requires a matching native target; use -Dtest-mode=compile for cross targets");
    const platform_policy = build_support.policy(platform, native_target);
    const build_support_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/build_support.zig"),
        .target = target,
        .optimize = .debug,
    });
    const build_support_tests = b.addTest(.{ .root_module = build_support_module });
    const build_support_tests_run = b.addRunArtifact(build_support_tests);
    const build_support_step = b.step("test-build-support", "Validate the supported cross-platform target policy");
    build_support_step.dependOn(&build_support_tests.step);
    if (test_mode == .run) build_support_step.dependOn(&build_support_tests_run.step);

    const runtime_platform_audit_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/runtime_platform_audit_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const runtime_platform_audit_tests = b.addTest(.{ .root_module = runtime_platform_audit_module });
    const runtime_platform_audit_run = b.addRunArtifact(runtime_platform_audit_tests);
    const runtime_platform_audit_step = b.step("test-runtime-platform-audit", "Audit playable source platform dependencies");
    runtime_platform_audit_step.dependOn(&runtime_platform_audit_tests.step);
    if (test_mode == .run) runtime_platform_audit_step.dependOn(&runtime_platform_audit_run.step);

    // Every setting in Data/Configs/defconf.cfg has its label, tooltip and value texts, in Data/Textes and Data/ELK.
    const option_texts_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/option_texts_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const option_texts_tests = b.addTest(.{ .root_module = option_texts_module });
    const option_texts_run = b.addRunArtifact(option_texts_tests);
    option_texts_run.setCwd(b.path("."));
    option_texts_run.has_side_effects = true;
    const option_texts_step = b.step("test-option-texts", "Every setting in Data/Configs/defconf.cfg has its label, tooltip and value texts in Data/Textes and as ELK originals");
    if (test_mode == .run) option_texts_step.dependOn(&option_texts_run.step);

    // The CI workflow runs the l10n tiers (M002 S09 T03): a text check of cross-platform.yml.
    const ci_l10n_wiring_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/ci_l10n_wiring_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const ci_l10n_wiring_tests = b.addTest(.{ .root_module = ci_l10n_wiring_module });
    const ci_l10n_wiring_run = b.addRunArtifact(ci_l10n_wiring_tests);
    ci_l10n_wiring_run.setCwd(b.path("."));
    ci_l10n_wiring_run.has_side_effects = true;
    const ci_l10n_wiring_step = b.step("test-ci-l10n-wiring", "The CI workflow runs the l10n tiers in the jobs that own them and installs hb-view where a measured tier runs (M002 S09 T03)");
    ci_l10n_wiring_step.dependOn(&ci_l10n_wiring_tests.step);
    if (test_mode == .run) ci_l10n_wiring_step.dependOn(&ci_l10n_wiring_run.step);

    // Data/Scenarios against GOG Blitzkrieg 1.2 and the chapter screen's rules
    // (docs/superpowers/specs/2026-09-25-revive-random-missions-design.md).
    // Reads Data, so it runs from the repository root.
    const mission_data_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/mission_data_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const mission_data_tests = b.addTest(.{ .root_module = mission_data_module });
    const mission_data_run = b.addRunArtifact(mission_data_tests);
    mission_data_run.setCwd(b.path("."));
    const mission_data_step = b.step("test-mission-data", "Check Data/Scenarios against GOG 1.2 and the chapter rules");
    mission_data_step.dependOn(&mission_data_tests.step);
    if (test_mode == .run) mission_data_step.dependOn(&mission_data_run.step);

    const platform_linkage_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/platform_linkage_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const platform_linkage_tests = b.addTest(.{ .root_module = platform_linkage_module });
    const platform_linkage_step = b.step("test-platform-linkage", "Validate one target-correct PlatformRuntime and staged linkage policy");
    platform_linkage_step.dependOn(&platform_linkage_tests.step);

    const standard_optimize = b.standardOptimizeOption(.{});
    const build_variant = b.option([]const u8, "build-variant", "Output variant: default, debug, or release. Also selects the optimisation unless -Doptimize is given") orelse "default";
    if (!std.mem.eql(u8, build_variant, "default") and
        !std.mem.eql(u8, build_variant, "debug") and
        !std.mem.eql(u8, build_variant, "release"))
    {
        @panic("-Dbuild-variant must be default, debug, or release");
    }
    // The variant names what the staged tree is for, so it has to choose the
    // optimisation as well. It used to be a directory suffix and nothing else,
    // which meant zig-out/game/<platform>-release held an unoptimised build
    // compiled with _DEBUG. An explicit -Doptimize still wins.
    const optimize = if (b.user_input_options.contains("optimize"))
        standard_optimize
    else if (std.mem.eql(u8, build_variant, "release"))
        std.builtin.OptimizeMode.fast
    else if (std.mem.eql(u8, build_variant, "debug"))
        std.builtin.OptimizeMode.debug
    else
        standard_optimize;
    const library_arch = build_support.libraryArch(platform);
    const toolchain = ToolchainIncludes{
        .msvc_include = b.option([]const u8, "msvc-include", "MSVC C/C++ include directory") orelse "C:\\Program Files\\Microsoft Visual Studio\\18\\Insiders\\VC\\Tools\\MSVC\\14.51.36231\\include",
        .windows_sdk_include = b.option([]const u8, "windows-sdk-include", "Windows SDK library include directory") orelse "C:\\Program Files (x86)\\Windows Kits\\10\\Include\\10.0.26100.0",
        .msvc_lib = b.option([]const u8, "msvc-lib", "MSVC library directory") orelse "C:\\Program Files\\Microsoft Visual Studio\\18\\Insiders\\VC\\Tools\\MSVC\\14.51.36231\\lib",
        .windows_sdk_lib = b.option([]const u8, "windows-sdk-lib", "Windows SDK library directory") orelse "C:\\Program Files (x86)\\Windows Kits\\10\\Lib\\10.0.26100.0",
        .library_arch = library_arch,
    };
    if (platform == .windows_x64 and b.graph.host.result.os.tag != .windows and
        (!b.user_input_options.contains("msvc-include") or
            !b.user_input_options.contains("windows-sdk-include") or
            !b.user_input_options.contains("msvc-lib") or
            !b.user_input_options.contains("windows-sdk-lib")))
    {
        @panic("Windows target on a non-Windows host requires explicit MSVC/Windows SDK paths: pass -Dmsvc-include, -Dwindows-sdk-include, -Dmsvc-lib, and -Dwindows-sdk-lib.");
    }

    // BkMemory is created before the first C++ module so every module below can link it
    // through linkEngineCxxRuntime, the PlatformRuntime and its test consumers included.
    // `safe` is the default in every optimize mode: M003 S02 T06 measured it against smp in --release=fast
    // (random missions repeat=20 heap flat on both, Game frame time within noise; crt does not link with the
    // dynamic CRT). See .planning/gsd2/safe-allocator-design.md section 5.
    const bk_mem_allocator = b.option(BkMemAllocator, "bk-mem-allocator", "BkMemory backend: safe (SafeAllocator leak records over smp, the default in every optimize mode), safe_page, safe_c, smp or crt (crt and safe_c do not link on MSVC)") orelse .safe;
    // 0 keeps the platform default from bk_memory.zig; a Linux or macOS leak
    // investigation passes -Dbk-mem-stack-frames=24 explicitly for that run.
    const bk_mem_stack_frames = b.option(usize, "bk-mem-stack-frames", "Frames recorded per allocation for the leak reports (0 = platform default, 24 for a leak investigation)") orelse 0;
    bk_memory_artifact = addBkMemory(b, target, optimize, toolchain, bk_mem_allocator, bk_mem_stack_frames);

    const platform_abi_layout_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    platform_abi_layout_module.addIncludePath(b.path("Sources/src"));
    platform_abi_layout_module.addCSourceFile(.{ .file = b.path("tools/zig/platform_abi_layout_test.cpp"), .flags = &.{"-std=c++17"} });
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_abi_layout_module, toolchain);
        addMsvcLibraryPaths(b, platform_abi_layout_module, toolchain);
        linkMsvcRuntime(platform_abi_layout_module, .debug);
    }
    const platform_abi_layout_test = b.addExecutable(.{ .name = "platform-abi-layout-test", .root_module = platform_abi_layout_module });
    if (platform == .windows_x64) {
        platform_abi_layout_test.subsystem = .console;
        platform_abi_layout_test.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const platform_abi_layout_run = b.addRunArtifact(platform_abi_layout_test);

    const platform_abi_compile_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/platform_abi_compile_test.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "platform_c", .module = addTranslatedHeaders(b, target, .debug, toolchain, &.{"PlatformABI/platform_c.h"}, &.{b.path("Sources/src")}) }},
    });
    platform_abi_compile_module.addIncludePath(b.path("Sources/src"));
    const platform_abi_compile_tests = b.addTest(.{ .root_module = platform_abi_compile_module });
    const platform_abi_compile_run = b.addRunArtifact(platform_abi_compile_tests);
    const platform_abi_layout_step = b.step("test-platform-abi-layout", "Validate the versioned platform C ABI layout and C import");
    platform_abi_layout_step.dependOn(&platform_abi_layout_test.step);
    platform_abi_layout_step.dependOn(&platform_abi_compile_tests.step);
    if (test_mode == .run) {
        platform_abi_layout_step.dependOn(&platform_abi_layout_run.step);
        platform_abi_layout_step.dependOn(&platform_abi_compile_run.step);
    }

    // The shipped runtime follows the build's optimisation like every other
    // module. Pinning it to Debug left a release install with a debug copy of the
    // layer everything else calls -- clock, file I/O, sockets, heap, debug output
    // -- and on Windows it also pinned the CRT, so a release build there would
    // have mixed debug and release CRTs across the DLL boundary.
    const platform_runtime_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, platform_runtime_module, optimize);
    platform_runtime_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, platform_runtime_module);
    platform_runtime_module.addCMacro("BK_PLATFORM_RUNTIME_BUILD", "1");
    platform_runtime_module.addCSourceFile(.{ .file = b.path("Sources/src/PlatformABI/PlatformRuntime.cpp"), .flags = &.{"-std=c++17"} });
    platform_runtime_module.addCSourceFile(.{ .file = b.path("Sources/src/Platform/Clock.cpp"), .flags = &.{"-std=c++17"} });
    platform_runtime_module.addCSourceFile(.{ .file = b.path("Sources/src/Platform/SocketWin32.cpp"), .flags = &.{"-std=c++17"} });
    platform_runtime_module.addCSourceFile(.{ .file = b.path("Sources/src/Platform/SocketPosix.cpp"), .flags = &.{"-std=c++17"} });
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, platform_runtime_module, toolchain);
        addMsvcLibraryPaths(b, platform_runtime_module, toolchain);
    }
    // Winsock is a property of the OS, not of the toolchain: MinGW needs it just
    // as much as MSVC does, and bundling the two together left the GNU ABI
    // build failing to link every WSA* symbol in SocketWin32.cpp.
    if (build_support.isWindows(platform)) platform_runtime_module.linkSystemLibrary("ws2_32", .{});
    applyLoaderPath(target, platform_runtime_module);
    addSharedObjectFinalizer(b, target, platform_runtime_module);
    const platform_runtime = b.addLibrary(.{
        .name = "PlatformRuntime",
        .linkage = .dynamic,
        .root_module = platform_runtime_module,
        .win32_module_definition = if (platform == .windows_x64) b.path("Sources/src/PlatformABI/PlatformRuntime.def") else null,
    });
    const platform_runtime_test_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, platform_runtime_test_module, .debug);
    platform_runtime_test_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, platform_runtime_test_module);
    platform_runtime_test_module.addCSourceFile(.{ .file = b.path("tools/zig/platform_runtime_lifecycle_test.cpp"), .flags = &.{"-std=c++17"} });
    platform_runtime_test_module.linkLibrary(platform_runtime);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_runtime_test_module, toolchain);
        addMsvcLibraryPaths(b, platform_runtime_test_module, toolchain);
    }
    const platform_runtime_test = b.addExecutable(.{ .name = "platform-runtime-lifecycle-test", .root_module = platform_runtime_test_module });
    if (platform == .windows_x64) {
        platform_runtime_test.subsystem = .console;
        platform_runtime_test.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const platform_runtime_run = b.addRunArtifact(platform_runtime_test);
    const platform_runtime_step = b.step("test-platform-runtime", "Run shared platform runtime lifecycle tests");
    platform_runtime_step.dependOn(&platform_runtime.step);
    platform_runtime_step.dependOn(&platform_runtime_test.step);
    if (test_mode == .run) platform_runtime_step.dependOn(&platform_runtime_run.step);

    const consumer_a_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, consumer_a_module, .debug);
    consumer_a_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, consumer_a_module);
    consumer_a_module.addCSourceFiles(.{ .files = &.{ "Sources/src/PlatformABI/PlatformClient.cpp", "tools/zig/platform_test_consumer_a.cpp" }, .flags = &.{"-std=c++17"} });
    consumer_a_module.linkLibrary(platform_runtime);
    const consumer_a = b.addLibrary(.{ .name = "platform-consumer-a", .linkage = .dynamic, .root_module = consumer_a_module });
    const consumer_b_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, consumer_b_module, .debug);
    consumer_b_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, consumer_b_module);
    consumer_b_module.addCSourceFiles(.{ .files = &.{ "Sources/src/PlatformABI/PlatformClient.cpp", "tools/zig/platform_test_consumer_b.cpp" }, .flags = &.{"-std=c++17"} });
    consumer_b_module.linkLibrary(platform_runtime);
    const consumer_b = b.addLibrary(.{ .name = "platform-consumer-b", .linkage = .dynamic, .root_module = consumer_b_module });
    const client_test_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, client_test_module, .debug);
    client_test_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, client_test_module);
    client_test_module.addCSourceFiles(.{ .files = &.{ "Sources/src/PlatformABI/PlatformClient.cpp", "tools/zig/platform_client_test.cpp" }, .flags = &.{"-std=c++17"} });
    client_test_module.linkLibrary(platform_runtime);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, consumer_a_module, toolchain);
        addMsvcLibraryPaths(b, consumer_a_module, toolchain);
        addMsvcIncludePaths(b, consumer_b_module, toolchain);
        addMsvcLibraryPaths(b, consumer_b_module, toolchain);
        addMsvcIncludePaths(b, client_test_module, toolchain);
        addMsvcLibraryPaths(b, client_test_module, toolchain);
    }
    const client_test = b.addExecutable(.{ .name = "platform-client-test", .root_module = client_test_module });
    if (platform == .windows_x64) {
        client_test.subsystem = .console;
        client_test.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const client_run = b.addRunArtifact(client_test);
    client_run.addArtifactArg(consumer_a);
    client_run.addArtifactArg(consumer_b);
    captureStdErrForFailure(client_run);
    const client_step = b.step("test-platform-client", "Run checked C++ platform client tests");
    client_step.dependOn(&platform_runtime.step);
    client_step.dependOn(&consumer_a.step);
    client_step.dependOn(&consumer_b.step);
    client_step.dependOn(&client_test.step);
    if (test_mode == .run) client_step.dependOn(&client_run.step);

    const platform_headers_step = b.step("test-platform-headers", "Validate portable compiler and legacy value types");
    if (test_mode == .run) {
        const platform_headers_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
        platform_headers_module.addCSourceFiles(.{ .files = &.{"tools/zig/platform_headers_test.cpp"}, .flags = &.{} });
        platform_headers_module.addIncludePath(b.path("Sources/src"));
        addLinuxCxxIncludePaths(b, platform_headers_module);
        linkCxxRuntime(platform_headers_module, target);
        if (platform == .windows_x64) addMsvcIncludePaths(b, platform_headers_module, toolchain);
        const platform_headers_test = b.addExecutable(.{ .name = "platform-headers-test-run", .root_module = platform_headers_module });
        if (platform == .windows_x64) {
            addMsvcLibraryPaths(b, platform_headers_module, toolchain);
            linkMsvcRuntime(platform_headers_module, optimize);
            platform_headers_test.entry = .{ .symbol_name = "mainCRTStartup" };
        }
        const platform_headers_run = b.addRunArtifact(platform_headers_test);
        platform_headers_step.dependOn(&platform_headers_run.step);
    } else {
        const platform_headers_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
        platform_headers_module.addCSourceFiles(.{ .files = &.{"tools/zig/platform_headers_test.cpp"}, .flags = &.{} });
        platform_headers_module.addIncludePath(b.path("Sources/src"));
        addLinuxCxxIncludePaths(b, platform_headers_module);
        linkCxxRuntime(platform_headers_module, target);
        if (platform == .windows_x64) addMsvcIncludePaths(b, platform_headers_module, toolchain);
        const platform_headers_object = b.addObject(.{ .name = "platform-headers-test", .root_module = platform_headers_module });
        platform_headers_step.dependOn(&platform_headers_object.step);
    }

    const platform_clock_module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntime(b, platform_clock_module, .debug);
    addProjectIncludePaths(b, platform_clock_module);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_clock_module, toolchain);
        addMsvcLibraryPaths(b, platform_clock_module, toolchain);
    }
    platform_clock_module.addIncludePath(b.path("Sources/src/Misc"));
    platform_clock_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/platform_clock_test.cpp",
            "Sources/src/Platform/Clock.cpp",
            "Sources/src/Misc/HPTimer.cpp",
        },
        .flags = &.{},
    });
    const platform_clock_test = b.addExecutable(.{ .name = "platform-clock-test", .root_module = platform_clock_module });
    platform_clock_test.subsystem = .console;
    if (platform == .windows_x64) platform_clock_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_clock_run = b.addRunArtifact(platform_clock_test);
    const platform_clock_step = b.step("test-platform-clock", "Run monotonic clock and high-resolution timer tests");
    platform_clock_step.dependOn(&platform_clock_test.step);
    if (test_mode == .run) platform_clock_step.dependOn(&platform_clock_run.step);

    const platform_sync_module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntimeFlags(b, platform_sync_module, .debug, if (platform == .windows_x64) cppflags_debug else &.{});
    addProjectIncludePaths(b, platform_sync_module);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_sync_module, toolchain);
        addMsvcLibraryPaths(b, platform_sync_module, toolchain);
    }
    platform_sync_module.addIncludePath(b.path("Sources/src/Misc"));
    platform_sync_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/platform_sync_test.cpp",
            "Sources/src/Platform/Sync.cpp",
            "Sources/src/Platform/Clock.cpp",
            "Sources/src/Misc/Thread.cpp",
        },
        .flags = if (platform == .windows_x64) &(cppflags_debug.* ++ .{"-DBLITZKRIEG_PLATFORM_SYNC_ONLY"}) else &.{"-DBLITZKRIEG_PLATFORM_SYNC_ONLY"},
    });
    const platform_sync_test = b.addExecutable(.{ .name = "platform-sync-test", .root_module = platform_sync_module });
    platform_sync_test.subsystem = .console;
    if (platform == .windows_x64) platform_sync_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_sync_run = b.addRunArtifact(platform_sync_test);
    const platform_sync_step = b.step("test-platform-sync", "Run synchronization and worker thread stress tests");
    platform_sync_step.dependOn(&platform_sync_test.step);
    if (test_mode == .run) platform_sync_step.dependOn(&platform_sync_run.step);

    const platform_debug_module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntimeFlags(b, platform_debug_module, .debug, if (platform == .windows_x64) cppflags_debug else &.{});
    addProjectIncludePaths(b, platform_debug_module);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_debug_module, toolchain);
        addMsvcLibraryPaths(b, platform_debug_module, toolchain);
    }
    platform_debug_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/platform_debug_test.cpp",
            "Sources/src/PlatformABI/PlatformClient.cpp",
            "Sources/src/Platform/Debug.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_debug else &.{},
    });
    platform_debug_module.linkLibrary(platform_runtime);
    const platform_debug_test = b.addExecutable(.{ .name = "platform-debug-test", .root_module = platform_debug_module });
    platform_debug_test.subsystem = .console;
    if (platform == .windows_x64) platform_debug_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_debug_run = b.addRunArtifact(platform_debug_test);
    captureStdErrForFailure(platform_debug_run);
    const platform_debug_step = b.step("test-platform-debug", "Run portable diagnostic and debugger facade tests");
    platform_debug_step.dependOn(&platform_debug_test.step);
    platform_debug_step.dependOn(&platform_runtime.step);
    if (test_mode == .run) platform_debug_step.dependOn(&platform_debug_run.step);

    const platform_test_module_module = b.createModule(.{ .target = target, .optimize = .fast });
    linkEngineCxxRuntimeFlags(b, platform_test_module_module, .fast, if (platform == .windows_x64) cppflags_debug else &.{});
    platform_test_module_module.addCSourceFile(.{ .file = b.path("tools/zig/platform_test_module.cpp"), .flags = if (platform == .windows_x64) cppflags_release else &.{} });
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_test_module_module, toolchain);
        addMsvcLibraryPaths(b, platform_test_module_module, toolchain);
    }
    const platform_test_module = b.addLibrary(.{ .name = "platform-test-module", .linkage = .dynamic, .root_module = platform_test_module_module });
    const sdl_dynamic_dep = b.dependency("sdl", .{
        .target = dependency_target,
        .optimize = .fast,
        .system_include_path = system_include_path_option,
        .system_framework_path = system_framework_path_option,
        .library_path = library_path_option,
        .preferred_linkage = .dynamic,
        .install_build_config_h = true,
    });
    const sdl_dynamic = sdl_dynamic_dep.artifact("SDL3");
    const platform_dynamic_module = b.createModule(.{ .target = target, .optimize = .fast });
    linkEngineCxxRuntimeFlags(b, platform_dynamic_module, .fast, if (platform == .windows_x64) cppflags_release else &.{});
    addProjectIncludePaths(b, platform_dynamic_module);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_dynamic_module, toolchain);
        addMsvcLibraryPaths(b, platform_dynamic_module, toolchain);
        platform_dynamic_module.linkSystemLibrary("kernel32", .{});
    }
    platform_dynamic_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/platform_dynamic_library_test.cpp",
            "Sources/src/PlatformABI/PlatformClient.cpp",
            "Sources/src/Platform/DynamicLibrary.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_release else &.{},
    });
    platform_dynamic_module.linkLibrary(platform_runtime);
    const platform_dynamic_test = b.addExecutable(.{ .name = "platform-dynamic-library-test", .root_module = platform_dynamic_module });
    platform_dynamic_test.subsystem = .console;
    if (platform == .windows_x64) platform_dynamic_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_dynamic_run = b.addRunArtifact(platform_dynamic_test);
    platform_dynamic_run.addArtifactArg(platform_test_module);
    const platform_dynamic_step = b.step("test-platform-dynamic-library", "Run portable dynamic library ownership tests");
    platform_dynamic_step.dependOn(&platform_dynamic_test.step);
    platform_dynamic_step.dependOn(&platform_test_module.step);
    platform_dynamic_step.dependOn(&platform_runtime.step);
    if (test_mode == .run) platform_dynamic_step.dependOn(&platform_dynamic_run.step);

    const platform_system_module = b.createModule(.{ .target = target, .optimize = .fast, .link_libc = if (build_support.usesMsvc(platform)) false else null });
    // BkMemory and its operator new/delete first: the test hooks SDL onto bk_mem_* before System.cpp's first SDL call.
    linkEngineCxxRuntimeFlags(b, platform_system_module, .fast, if (platform == .windows_x64) cppflags_release else &.{});
    addProjectIncludePaths(b, platform_system_module);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, platform_system_module, toolchain);
        addMsvcLibraryPaths(b, platform_system_module, toolchain);
    }
    platform_system_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/platform_system_test.cpp",
            "Sources/src/Platform/System.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_release else &.{},
    });
    platform_system_module.addIncludePath(sdl_dynamic_dep.path("include"));
    linkSdlImport(platform_system_module, target, sdl_dynamic);
    const platform_system_test = b.addExecutable(.{ .name = "platform-system-test", .root_module = platform_system_module });
    auditBkMemoryImports(platform_system_test);
    platform_system_test.subsystem = .console;
    if (platform == .windows_x64) platform_system_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_system_run = b.addRunArtifact(platform_system_test);
    setLeakReportStrict(platform_system_run);
    captureStdErrForFailure(platform_system_run);
    platform_system_run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    platform_system_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    addPathDir(platform_system_run, rootPath(b, if (build_support.isWindows(platform)) "zig-out/bin" else "zig-out/lib"));
    if (!build_support.isWindows(platform)) platform_system_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const platform_system_step = b.step("test-platform-system", "Run portable system facade tests");
    platform_system_step.dependOn(&platform_system_test.step);
    if (test_mode == .run) platform_system_step.dependOn(&platform_system_run.step);

    const legacy_variant_module = b.createModule(.{ .target = target, .optimize = .debug });
    legacy_variant_module.link_libc = !build_support.usesMsvc(platform);
    legacy_variant_module.link_libcpp = build_support.needsBundledLibcpp(platform);
    legacy_variant_module.addIncludePath(b.path("Sources/src"));
    addLinuxCxxIncludePaths(b, legacy_variant_module);
    linkCxxRuntime(legacy_variant_module, target);
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, legacy_variant_module, toolchain);
        addMsvcLibraryPaths(b, legacy_variant_module, toolchain);
        linkMsvcRuntime(legacy_variant_module, .debug);
        linkComSupport(legacy_variant_module, .debug);
    }
    legacy_variant_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/legacy_variant_test.cpp",
            "Sources/src/Platform/LegacyVariant.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_debug else &.{},
    });
    const legacy_variant_test = b.addExecutable(.{ .name = "legacy-variant-test", .root_module = legacy_variant_module });
    legacy_variant_test.subsystem = .console;
    if (platform == .windows_x64) legacy_variant_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const legacy_variant_run = b.addRunArtifact(legacy_variant_test);
    const legacy_variant_step = b.step("test-legacy-variant", "Run portable legacy variant ownership and conversion tests");
    legacy_variant_step.dependOn(&legacy_variant_test.step);
    if (test_mode == .run) legacy_variant_step.dependOn(&legacy_variant_run.step);
    // The UTF-8 <-> UTF-16 conversion of Platform/LegacyText.h, header only.
    const legacy_text_module = b.createModule(.{ .target = target, .optimize = .debug });
    legacy_text_module.link_libc = !build_support.usesMsvc(platform);
    legacy_text_module.link_libcpp = !build_support.usesMsvc(platform);
    legacy_text_module.addIncludePath(b.path("Sources/src"));
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, legacy_text_module, toolchain);
        addMsvcLibraryPaths(b, legacy_text_module, toolchain);
        linkMsvcRuntime(legacy_text_module, .debug);
    }
    legacy_text_module.addCSourceFiles(.{
        .files = &.{"tools/zig/legacy_text_test.cpp"},
        .flags = if (platform == .windows_x64) cppflags_debug else &.{},
    });
    const legacy_text_test = b.addExecutable(.{ .name = "legacy-text-test", .root_module = legacy_text_module });
    legacy_text_test.subsystem = .console;
    if (platform == .windows_x64) legacy_text_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const legacy_text_run = b.addRunArtifact(legacy_text_test);
    const legacy_text_step = b.step("test-legacy-text", "Run the UTF-8 <-> UTF-16 conversion tests every 8-bit to wide string of the engine goes through");
    legacy_text_step.dependOn(&legacy_text_test.step);
    if (test_mode == .run) legacy_text_step.dependOn(&legacy_text_run.step);
    // Project-XML round trip (spec D-07): Sources/src/ResourceModel/xml.cpp over the 21 ResourceEditor
    // fixtures plus an unknown-node preservation check and the MFC editor's own saved projects. No engine modules are loaded, so no rdynamic;
    // the $ORIGIN rpath keeps the AGENTS.md Linux pattern.
    const resource_xml_roundtrip_module = b.createModule(.{
        .target = target,
        .optimize = .debug,
    });
    resource_xml_roundtrip_module.link_libc = !build_support.usesMsvc(platform);
    resource_xml_roundtrip_module.link_libcpp = !build_support.usesMsvc(platform);
    resource_xml_roundtrip_module.addIncludePath(b.path("Sources/src"));
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, resource_xml_roundtrip_module, toolchain);
        addMsvcLibraryPaths(b, resource_xml_roundtrip_module, toolchain);
        linkMsvcRuntime(resource_xml_roundtrip_module, .debug);
    }
    resource_xml_roundtrip_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/resource_xml_roundtrip_test.cpp",
            "Sources/src/ResourceModel/xml.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_debug else &.{"-std=c++17"},
    });
    const resource_xml_roundtrip_test = b.addExecutable(.{ .name = "resource-xml-roundtrip-test", .root_module = resource_xml_roundtrip_module });
    resource_xml_roundtrip_test.subsystem = .console;
    if (platform == .windows_x64) resource_xml_roundtrip_test.entry = .{ .symbol_name = "mainCRTStartup" };
    applyLoaderPath(target, resource_xml_roundtrip_module);
    const resource_xml_roundtrip_run = b.addRunArtifact(resource_xml_roundtrip_test);
    resource_xml_roundtrip_run.setCwd(b.path("."));
    resource_xml_roundtrip_run.addArg("tools/zig/fixtures/resource_editor");
    resource_xml_roundtrip_run.addArg("zig-out/local-test/resource_editor/roundtrip");
    // The MFC editor's own saved projects, read only.
    resource_xml_roundtrip_run.addArg("Data/Editor/TestProjects");
    const resource_xml_roundtrip_step = b.step("test-resource-xml-roundtrip", "Round-trip the 21 ResourceEditor project XML fixtures and check unknown-node preservation");
    resource_xml_roundtrip_step.dependOn(&resource_xml_roundtrip_test.step);
    if (test_mode == .run) resource_xml_roundtrip_step.dependOn(&resource_xml_roundtrip_run.step);

    // DXT tolerance measurement (spec D-11 / R019, S03 T07): shipped _c.dds textures re-encoded by
    // NDxt and by the MFC-era S3TC encoder (Sources/src/ResourceModel/spike/legacy_dxt.*). The
    // measure step writes the tolerance JSON the D-11 comparator's DXT gate reads; the test step
    // measures again and fails unless the committed JSON is unchanged.
    const dxt_tolerance_module = b.createModule(.{
        .target = target,
        .optimize = .debug,
    });
    dxt_tolerance_module.link_libc = !build_support.usesMsvc(platform);
    dxt_tolerance_module.link_libcpp = !build_support.usesMsvc(platform);
    dxt_tolerance_module.addIncludePath(b.path("Sources/src"));
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, dxt_tolerance_module, toolchain);
        addMsvcLibraryPaths(b, dxt_tolerance_module, toolchain);
        linkMsvcRuntime(dxt_tolerance_module, .debug);
    }
    dxt_tolerance_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/dxt_tolerance_test.cpp",
            "Sources/src/ResourceModel/dxt_gate.cpp",
            "Sources/src/ResourceModel/spike/legacy_dxt.cpp",
            "Sources/src/Image/DxtCodec.cpp",
        },
        .flags = if (platform == .windows_x64) cppflags_debug else &.{"-std=c++17"},
    });
    const dxt_tolerance_test = b.addExecutable(.{ .name = "dxt-tolerance-test", .root_module = dxt_tolerance_module });
    dxt_tolerance_test.subsystem = .console;
    if (platform == .windows_x64) dxt_tolerance_test.entry = .{ .symbol_name = "mainCRTStartup" };
    applyLoaderPath(target, dxt_tolerance_module);
    const dxt_tolerance_run = b.addRunArtifact(dxt_tolerance_test);
    dxt_tolerance_run.setCwd(b.path("."));
    dxt_tolerance_run.addArg("tools/zig/fixtures/resource_editor/dxt-tolerance.json");
    dxt_tolerance_run.addArg("zig-out/local-test/resource_editor/dxt");
    dxt_tolerance_run.addArg("--check");
    dxt_tolerance_run.has_side_effects = true;
    const dxt_tolerance_step = b.step("test-dxt-tolerance", "Re-measure the DXT tolerance on shipped _c.dds (DXT1/3/5, colour and alpha) and require dxt-tolerance.json unchanged");
    dxt_tolerance_step.dependOn(&dxt_tolerance_test.step);
    if (test_mode == .run) dxt_tolerance_step.dependOn(&dxt_tolerance_run.step);
    const dxt_measure_run = b.addRunArtifact(dxt_tolerance_test);
    dxt_measure_run.setCwd(b.path("."));
    dxt_measure_run.addArg("tools/zig/fixtures/resource_editor/dxt-tolerance.json");
    dxt_measure_run.addArg("zig-out/local-test/resource_editor/dxt");
    dxt_measure_run.has_side_effects = true;
    const dxt_measure_step = b.step("measure-dxt-tolerance", "Measure the DXT tolerance on shipped _c.dds textures and write tools/zig/fixtures/resource_editor/dxt-tolerance.json");
    dxt_measure_step.dependOn(&dxt_measure_run.step);

    const foundation_matrix_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/platform_build_matrix_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const foundation_matrix_tests = b.addTest(.{ .root_module = foundation_matrix_module });
    const foundation_matrix_run = b.addRunArtifact(foundation_matrix_tests);

    const stage_tests_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/stage_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const stage_tests = b.addTest(.{ .root_module = stage_tests_module });
    const stage_tests_run = b.addRunArtifact(stage_tests);
    // One test reads build.zig (every stage-game run goes through
    // addStageGameRun), so the run starts in the build root wherever zig build
    // was invoked from.
    stage_tests_run.setCwd(b.path("."));
    const stage_test_step = b.step("test-stage", "Run shell-free runtime staging tests");
    stage_test_step.dependOn(&stage_tests.step);
    if (test_mode == .run) stage_test_step.dependOn(&stage_tests_run.step);

    const package_tests_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/package_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const package_tests = b.addTest(.{ .root_module = package_tests_module });
    const package_tests_run = b.addRunArtifact(package_tests);
    const package_test_step = b.step("test-package", "Run release zip writer tests");
    package_test_step.dependOn(&package_tests.step);
    if (test_mode == .run) package_test_step.dependOn(&package_tests_run.step);

    const present_fit_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/GFXGPU/present_fit.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const present_fit_tests = b.addTest(.{ .root_module = present_fit_module });
    const present_fit_tests_run = b.addRunArtifact(present_fit_tests);
    const present_fit_step = b.step("test-present-fit", "Run the shrink-only present fit rect tests");
    present_fit_step.dependOn(&present_fit_tests.step);
    if (test_mode == .run) present_fit_step.dependOn(&present_fit_tests_run.step);

    const runtime_verify_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_runtime.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const runtime_verify_tests = b.addTest(.{ .root_module = runtime_verify_module });
    const runtime_verify_run = b.addRunArtifact(runtime_verify_tests);
    const runtime_verify_step = b.step("verify-runtime", "Run the staged runtime layout verifier tests");
    runtime_verify_step.dependOn(&runtime_verify_tests.step);
    if (test_mode == .run) runtime_verify_step.dependOn(&runtime_verify_run.step);

    const shader_parser_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/compile_gfxgpu_shaders.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const shader_parser_tests = b.addTest(.{ .root_module = shader_parser_module });
    const shader_parser_tests_run = b.addRunArtifact(shader_parser_tests);
    const shader_tests_step = b.step("test-gfxgpu-shaders", "Run shader manifest parser tests");
    shader_tests_step.dependOn(&shader_parser_tests.step);
    if (test_mode == .run) shader_tests_step.dependOn(&shader_parser_tests_run.step);

    const hermeticity_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/build_hermeticity_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const hermeticity_test = b.addTest(.{ .root_module = hermeticity_module });
    const hermeticity_run = b.addRunArtifact(hermeticity_test);
    const hermeticity_step = b.step("audit-build-hermeticity", "Reject shell-dependent shader/build-tool steps");
    hermeticity_step.dependOn(&hermeticity_test.step);
    if (test_mode == .run) hermeticity_step.dependOn(&hermeticity_run.step);

    // windows.h min/max macros break bare std::min( in the ResourceModel and EditorBridge on MSVC only; this
    // host-side lint catches it on every platform, including the fast Linux tiers.
    const minmax_lint_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/windows_minmax_lint.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const minmax_lint_test = b.addTest(.{ .root_module = minmax_lint_module });
    const minmax_lint_run = b.addRunArtifact(minmax_lint_test);
    const minmax_lint_step = b.step("audit-windows-minmax", "Reject bare std::min/std::max in ResourceModel and EditorBridge, which windows.h macros break on MSVC");
    minmax_lint_step.dependOn(&minmax_lint_test.step);
    if (test_mode == .run) minmax_lint_step.dependOn(&minmax_lint_run.step);

    const test_platform_foundation = b.step("test-platform-foundation", "Run the portable foundation test matrix");
    test_platform_foundation.dependOn(build_support_step);
    test_platform_foundation.dependOn(platform_headers_step);
    test_platform_foundation.dependOn(stage_test_step);
    test_platform_foundation.dependOn(shader_tests_step);
    test_platform_foundation.dependOn(hermeticity_step);
    test_platform_foundation.dependOn(minmax_lint_step);
    test_platform_foundation.dependOn(&foundation_matrix_tests.step);
    test_platform_foundation.dependOn(platform_abi_layout_step);
    test_platform_foundation.dependOn(platform_runtime_step);
    test_platform_foundation.dependOn(client_step);
    test_platform_foundation.dependOn(runtime_platform_audit_step);
    test_platform_foundation.dependOn(present_fit_step);
    test_platform_foundation.dependOn(platform_linkage_step);
    if (test_mode == .run) test_platform_foundation.dependOn(&foundation_matrix_run.step);
    const test_platform_core = b.step("test-platform-core", "Run the Phase 01 portable runtime core tests");
    test_platform_core.dependOn(test_platform_foundation);
    test_platform_core.dependOn(platform_clock_step);
    test_platform_core.dependOn(platform_sync_step);
    test_platform_core.dependOn(platform_debug_step);
    test_platform_core.dependOn(platform_dynamic_step);
    test_platform_core.dependOn(platform_system_step);
    const platform_foundation = b.step("platform-foundation", "Build the supported portable foundation matrix");
    platform_foundation.dependOn(test_platform_foundation);
    addGameCommandLineTest(b, target, test_mode, toolchain);
    addGameFrameTest(b, target, test_mode, toolchain, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"));
    addGameSystemKeysTest(b, target, test_mode, toolchain);
    addGameMouseCaptureTest(b, target, test_mode, toolchain);
    addGameLoopTest(b, target, test_mode, toolchain, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"));
    addSdlApplicationTest(b, target, test_mode, toolchain, sdl_dynamic, sdl_dynamic_dep.path("include"), platform_runtime);
    addSdlEventTest(b, target, test_mode, toolchain, sdl_dynamic, sdl_dynamic_dep.path("include"), platform_runtime);
    addInputCodesTest(b, target, test_mode, toolchain);
    addPlatformInputTest(b, target, test_mode, toolchain);
    addInputStateFixtureTest(b, target, test_mode, toolchain);
    const wheel_scroll_step = addWheelScrollTest(b, target, platform, test_mode, toolchain);
    // Task 7.3 review: in the foundation matrix, so every CI job builds it and
    // the run-mode jobs run it.
    test_platform_foundation.dependOn(wheel_scroll_step);
    const remastered_step = addRemasteredTest(b, target, platform, test_mode, toolchain, "tools/zig/remastered_test.cpp", "remastered-test", "test-remastered", "Run the Remastered option's policy test: off by default, always off in multiplayer, a replay keeps its recorded mode");
    // The sun's turn (Sources/src/Main/SunTurn.h): its pick as a mission starts, the light index and the laid shadow's turn.
    const sun_turn_step = addRemasteredTest(b, target, platform, test_mode, toolchain, "tools/zig/sun_turn_test.cpp", "sun-turn-test", "test-sun-turn", "Run the sun turn's rules test: a mission's pick is never the one before it and covers all four turns, 0 where the Remastered option does not hold, the light index is the camera's step plus the sun's turn, BK_SUN_TURN forces only 0 to 3");
    addFastestPathTest(b, target, test_mode);
    const replay_core_step = addReplayCoreTest(b, target, platform, test_mode, toolchain);
    addInputHeaderAuditTest(b, target, test_mode, toolchain);
    addInputTextRepeatTest(b, target, test_mode, toolchain);
    addInputControllerTest(b, target, test_mode, toolchain);
    addInputBindingsTest(b, target, test_mode, toolchain);
    addPlatformClipboardTest(b, target, test_mode, toolchain);
    addPlatformControllerTest(b, target, test_mode, toolchain, sdl_dynamic, sdl_dynamic_dep.path("include"), platform_runtime);
    addPlatformAudioTest(b, target, test_mode, toolchain);
    addAudioLifecycleFixtureTest(b, target, test_mode, toolchain);
    addAudioWorkerTest(b, target, test_mode, toolchain);
    addAudioStreamTest(b, target, test_mode, toolchain);
    addInputAudioGateTest(b, target, test_mode, toolchain);
    addPlatformSocketTypesTest(b, target, test_mode, toolchain);
    addPlatformNetworkTest(b, target, test_mode, toolchain);
    addPlatformSocketAbiTest(b, target, test_mode, toolchain, platform_runtime);
    addNetLowestTest(b, target, test_mode, toolchain, platform_runtime);
    addNetworkWorkersTest(b, target, test_mode, toolchain, platform_runtime);
    addNetworkSystemGateTest(b, target, test_mode, toolchain, sdl_dynamic, sdl_dynamic_dep.path("include"));
    addRuntimeHeadersTest(b, target, test_mode, toolchain);
    addResourceModelScaffoldTest(b, target, test_mode, toolchain);
    addResourceModelReferencesTest(b, target, test_mode, toolchain);
    addResourceModelGridProjectionTest(b, target, test_mode, toolchain);
    addResourceModelFidelityTest(b, target, test_mode, toolchain);

    const sdl3_dep = b.dependency("sdl3", .{
        .target = dependency_target,
        .optimize = optimize,
        .sdl_system_include_path = system_include_path_option,
        .sdl_system_framework_path = system_framework_path_option,
        .sdl_library_path = library_path_option,
        .c_sdl_preferred_linkage = .dynamic,
        .c_sdl_install_build_config_h = true,
        // Runtime shaders are precompiled into DXIL on Windows.  The
        // standalone shadercross CLI below remains enabled for generation,
        // while omitting the optional runtime extension avoids pulling the
        // libc++-based SPIR-V Cross library into the MSVC game DLLs.
        // Shadercross is used by the standalone shader-generation tool below;
        // the game runtime does not use the optional SDL shadercross module.
        // Keeping it out of the runtime graph prevents libc++ from being
        // mixed into the legacy libstdc++ module ABI on Linux.
        .ext_shadercross = false,
        // Windows shader generation uses the prebuilt DXC runtime below.  Do
        // not compile the source DXC backend into the MSVC SDL runtime
        // library: that backend is MinGW-oriented and is incompatible with
        // the MSVC target ABI.  The generated DXIL blobs still use DXC.
        .ext_shadercross_dxc = false,
    });
    const sdl3 = sdl3_dep.module("sdl3");
    const gfx_gpu_zig = addGfxGpuZig(b, target, optimize, sdl3);
    const editor_imgui = addEditorImgui(b, target, optimize, toolchain, sdl_dynamic_dep.path("include"), .plain);
    const editor_imgui_step = b.step("editor-imgui", "Build Dear ImGui with its SDL3 backends for the editor");
    editor_imgui_step.dependOn(&editor_imgui.step);
    const editor_imgui_module = editorImguiModule(b, target, optimize, toolchain, editor_imgui);
    // The three editors run on the DLL CRT of the build mode (EditorImguiFlavour).
    const editor_imgui_dll_crt_module = if (target.result.abi == .msvc)
        editorImguiModule(b, target, optimize, toolchain, addEditorImgui(b, target, optimize, toolchain, sdl_dynamic_dep.path("include"), .dll_crt))
    else
        editor_imgui_module;

    const editor_overlay_spike_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/editor_overlay_spike.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "sdl3", .module = sdl3 },
            .{ .name = "gfxgpu", .module = gfx_gpu_zig.root_module },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
        },
    });
    // The spike links editor-imgui, a C++ static library, so the executable
    // needs the C++ runtime and - on MSVC - the CRT search paths as well: a
    // static library propagates the libraries it wants, not where to find
    // them. Without this the Linux jobs fail on __cxa_* and _Unwind_Resume,
    // and the MSVC job cannot find ucrtd.
    addMsvcLibraryPaths(b, editor_overlay_spike_module, toolchain);
    // On MSVC the library already names the CRT it wants and Zig supplies its
    // own libc for the executable; naming the CRT a second time here links two
    // of them (duplicate _cexit, _wctype, ...). Everywhere else the executable
    // is the one that has to pull the C++ runtime in.
    if (target.result.abi == .msvc) {
        // Zig supplies the CRT once the module asks for libc; the vendored
        // ImGui only adds the C++ standard library on top. Naming the CRT
        // again here linked two of them (duplicate _cexit, _wctype, ...).
        editor_overlay_spike_module.link_libc = true;

    } else {
        linkMsvcRuntime(editor_overlay_spike_module, optimize);
    }
    linkBkMemoryAllocator(b, editor_overlay_spike_module, true);
    const editor_overlay_spike = b.addExecutable(.{ .name = "editor-overlay-spike", .root_module = editor_overlay_spike_module });
    if (target.result.os.tag == .windows) editor_overlay_spike.subsystem = .console;
    const editor_overlay_spike_install = b.addInstallArtifact(editor_overlay_spike, .{});
    const editor_overlay_spike_build_step = b.step("editor-overlay-spike-build", "Build the Map Editor ImGui overlay spike");
    editor_overlay_spike_build_step.dependOn(&editor_overlay_spike_install.step);
    addGameBootstrapSmoke(b, target, dependency_target, optimize, toolchain, gfx_gpu_zig, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), test_mode);
    const renderer = b.option([]const u8, "renderer", "Graphics renderer: sdl_gpu (default) or legacy (comparison)") orelse "sdl_gpu";
    if (!std.mem.eql(u8, renderer, "legacy") and !std.mem.eql(u8, renderer, "sdl_gpu")) {
        @panic("invalid -Drenderer value; expected legacy or sdl_gpu");
    }
    if (std.mem.eql(u8, renderer, "sdl_gpu")) auditDefaultRendererInputs(gfx_gpu_sources);
    _ = b.option(bool, "sdl-debug", "Enable SDL GPU debug validation") orelse false;
    const sdl3_verify_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_sdl3.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "sdl3", .module = sdl3 }},
    });
    const sdl3_verify = b.addExecutable(.{
        .name = "verify-sdl3",
        .root_module = sdl3_verify_module,
    });
    const sdl3_verify_run = b.addRunArtifact(sdl3_verify);
    const sdl3_step = b.step("sdl3", "Build and verify the zig-sdl3 dependency");
    sdl3_step.dependOn(&sdl3_verify_run.step);

    const sdl3_build = b.lazyImport(@This(), "sdl3") orelse return;
    const shadercross_cli = sdl3_build.shadercross.cli(
        b,
        null,
        true,
        b.graph.host.result.os.tag != .windows,
    ) orelse return;
    if (b.graph.host.result.os.tag == .macos)
        addMacosSysrootPathsToModule(b, shadercross_cli.root_module);
    var dxc_runtime_path: ?[]const u8 = null;
    if (b.graph.host.result.os.tag == .windows) {
        const dxc_binary = b.lazyDependency("dxc_binary", .{}) orelse return;
        const dxc_arch = switch (b.graph.host.result.cpu.arch) {
            .x86 => "x86",
            .x86_64 => "x64",
            .aarch64 => "arm64",
            else => @panic("unsupported Windows shadercross host architecture"),
        };
        shadercross_cli.root_module.addCMacro("SDL_SHADERCROSS_DXC", "1");
        shadercross_cli.root_module.addIncludePath(dxc_binary.path("inc"));
        shadercross_cli.root_module.addObjectFile(dxc_binary.path(b.fmt("lib/{s}/dxcompiler.lib", .{dxc_arch})));
        shadercross_cli.root_module.addObjectFile(dxc_binary.path(b.fmt("lib/{s}/dxil.lib", .{dxc_arch})));
        dxc_runtime_path = dependencyRootPath(b, dxc_binary, b.fmt("bin/{s}", .{dxc_arch}));
    }
    const shadercross_build_step = b.step("shadercross-build", "Build the pinned host SDL_shadercross tool");
    shadercross_build_step.dependOn(&shadercross_cli.step);

    const shadercross_verify_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_shadercross.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const shadercross_verify = b.addExecutable(.{
        .name = "verify-shadercross",
        .root_module = shadercross_verify_module,
    });
    const shadercross_verify_run = b.addRunArtifact(shadercross_verify);
    shadercross_verify_run.addArtifactArg(shadercross_cli);
    if (dxc_runtime_path) |path| addPathDir(shadercross_verify_run, path);
    shadercross_verify_run.step.dependOn(shadercross_build_step);
    const shadercross_verify_step = b.step("verify-shadercross", "Verify shadercross CLI options and host installation");
    shadercross_verify_step.dependOn(&shadercross_verify_run.step);

    const shader_driver_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/compile_gfxgpu_shaders.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const shader_driver = b.addExecutable(.{
        .name = "compile-gfxgpu-shaders",
        .root_module = shader_driver_module,
    });
    const shader_driver_run = b.addRunArtifact(shader_driver);
    const shader_formats = b.option([]const u8, "shader-formats", "Comma-separated shader output formats: dxil,spirv,msl") orelse switch (target.result.os.tag) {
        .linux => "spirv",
        .macos => "msl",
        else => "dxil",
    };
    shader_driver_run.step.dependOn(shadercross_build_step);
    if (dxc_runtime_path) |path| addPathDir(shader_driver_run, path);
    shader_driver_run.addArg("Sources/src/GFXGPU/shaders/manifest.json");
    shader_driver_run.addArtifactArg(shadercross_cli);
    shader_driver_run.addArg("zig-out/shaders");
    shader_driver_run.addArg(shader_formats);
    // The driver reads the manifest and every .hlsl beside it but takes them as a
    // plain path argument, so none of its real inputs were visible to the build
    // cache: it was keyed on its argv alone and an edited shader was silently
    // never recompiled. Declaring the sources makes both this step and the
    // staging that consumes its output re-run exactly when a shader changes.
    const shader_sources = shaderSourceFiles(b) catch &[_][]const u8{};
    for (shader_sources) |source| shader_driver_run.addFileInput(b.path(source));

    const gfx_gpu_shaders_step = b.step("gfxgpu-shaders", "Compile deterministic GfxGpu shader blobs and manifest");
    gfx_gpu_shaders_step.dependOn(&shader_driver_run.step);
    // The driver parses the manifest this step compiles from, so the parser has
    // to build. Running its tests belongs to test-gfxgpu-shaders: depending on
    // the run put a test-runner handshake in front of every install-game, and a
    // build that merely failed to talk to that process failed shader
    // compilation, and the whole install, along with it.
    gfx_gpu_shaders_step.dependOn(&shader_parser_tests.step);

    const shader_determinism_a = b.addRunArtifact(shader_driver);
    shader_determinism_a.step.dependOn(shadercross_build_step);
    if (dxc_runtime_path) |path| addPathDir(shader_determinism_a, path);
    shader_determinism_a.addArg("Sources/src/GFXGPU/shaders/manifest.json");
    shader_determinism_a.addArtifactArg(shadercross_cli);
    shader_determinism_a.addArg("zig-out/shaders-determinism-a");
    shader_determinism_a.addArg(shader_formats);
    const shader_determinism_b = b.addRunArtifact(shader_driver);
    shader_determinism_b.step.dependOn(shadercross_build_step);
    if (dxc_runtime_path) |path| addPathDir(shader_determinism_b, path);
    shader_determinism_b.addArg("Sources/src/GFXGPU/shaders/manifest.json");
    shader_determinism_b.addArtifactArg(shadercross_cli);
    shader_determinism_b.addArg("zig-out/shaders-determinism-b");
    shader_determinism_b.addArg(shader_formats);

    const shader_compare_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/compare_trees.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const shader_compare = b.addExecutable(.{
        .name = "compare-shader-trees",
        .root_module = shader_compare_module,
    });
    const shader_compare_run = b.addRunArtifact(shader_compare);
    shader_compare_run.step.dependOn(&shader_determinism_a.step);
    shader_compare_run.step.dependOn(&shader_determinism_b.step);
    shader_compare_run.addArgs(&.{ "zig-out/shaders-determinism-a", "zig-out/shaders-determinism-b" });
    const shader_determinism_step = b.step("test-gfxgpu-shader-determinism", "Compare two clean shader compiler output directories");
    shader_determinism_step.dependOn(&shader_compare_run.step);

    const blitz64 = addBlitz64(b, target, optimize);
    // <os>/<arch>[/<variant>], so a second architecture for one OS lands beside
    // the first rather than on top of it: macos/arm64/release next to
    // macos/x86_64/release. The default variant stays unqualified, as it was when
    // this was a "-release"/"-debug" suffix on a single directory name.
    // The staged tree is named for what it holds, and the optimize mode is what
    // decides that: `--release=fast` stages release, a plain `zig build` stages
    // debug, whichever way the mode was reached. Naming the directory from
    // -Dbuild-variant instead left the unqualified variant covering both modes,
    // so a debug build and a release build staged over each other and the tree
    // said nothing about which one was in it. Deriving it from the mode also
    // means the name can never disagree with the contents.
    const variant_suffix = b.fmt("/{s}", .{if (optimize == .debug) "debug" else "release"});
    const platform_root = b.fmt("{s}/{s}", .{ platform_policy.os_dir, platform_policy.arch_dir });
    const stage_root = b.fmt("zig-out/game/{s}{s}", .{ platform_root, variant_suffix });
    const package_root = b.fmt("zig-out/packages/{s}{s}", .{ platform_root, variant_suffix });
    const stage_game_name = platform_policy.executable_name;
    const stage_metadata_files = package_policy.required_metadata_files[0..];
    // rclone ships beside the game so cloud sync works on a machine with
    // nothing on PATH: daemon discovery already searches the executable's own
    // directory before PATH, so bundling is entirely a staging job and needs no
    // discovery change. stage.zig copies these names out of zig-out/bin, which
    // is why the binary is installed there first, below game-all.
    const rclone_bundle = build_support.bundledRclone(platform);
    const stage_runtime_files = stage_files: {
        const engine_files: []const []const u8 = switch (target.result.os.tag) {
            .windows => &[_][]const u8{ "Game.exe", "PlatformRuntime.dll", "BkMemory.dll", "StreamIO.dll", "StreamIOOptionsAbi.dll", "CloudSync.dll", "Anim.dll", "GFXGPU.dll", "SDL3.dll", "Image.dll", "Input.dll", "Net.dll", "SFX.dll", "UI.dll", "Scene.dll", "AILogic.dll", "GameTT.dll" },
            .linux => &[_][]const u8{ "Game", "libPlatformRuntime.so", "libBkMemory.so", "libStreamIO.so", "libStreamIOOptionsAbi.so", "libCloudSync.so", "libAnim.so", "libGFXGPU.so", "libGfxGpuZig.so", "libBkText.so", "libSDL3.so.0", "libImage.so", "libInput.so", "libNet.so", "libSFX.so", "libUI.so", "libScene.so", "libAILogic.so", "libGameTT.so" },
            .macos => &[_][]const u8{ "Game", "libPlatformRuntime.dylib", "libBkMemory.dylib", "libStreamIO.dylib", "libStreamIOOptionsAbi.dylib", "libCloudSync.dylib", "libAnim.dylib", "libGFXGPU.dylib", "libSDL3.dylib", "libImage.dylib", "libInput.dylib", "libNet.dylib", "libSFX.dylib", "libUI.dylib", "libScene.dylib", "libAILogic.dylib", "libGameTT.dylib" },
            else => &[_][]const u8{stage_game_name},
        };
        const files = b.allocator.alloc([]const u8, engine_files.len + 1) catch @panic("OOM");
        @memcpy(files[0..engine_files.len], engine_files);
        files[engine_files.len] = rclone_bundle.installed_name;
        break :stage_files files;
    };
    const stage_debug_files = if (target.result.os.tag == .windows)
        &[_][]const u8{ "Game.pdb", "BkMemory.pdb", "StreamIO.pdb", "StreamIOOptionsAbi.pdb", "Anim.pdb", "GFXGPU.pdb", "Image.pdb", "Input.pdb", "Net.pdb", "SFX.pdb", "UI.pdb", "Scene.pdb", "AILogic.pdb", "GameTT.pdb" }
    else
        &[_][]const u8{};
    const gfx_gpu_abi_test_module = b.createModule(.{
        // An explicitly selected native Apple target still needs Zig's host
        // target query for framework discovery (CoreMedia, Metal, etc.).
        .target = dependency_target,
        .optimize = optimize,
    });
    if (target.result.os.tag == .macos) {
        // The same duplicate BkMemory link as the factory test above: gfx_gpu_zig
        // is static here and brings the library, so a direct link is a second
        // LC_LOAD_DYLIB that dyld on macOS 26 rejects.
        addEngineCxxNewDelete(b, gfx_gpu_abi_test_module, optimize, cppflagsForTarget(target, optimize));
    } else {
        linkEngineCxxRuntimeEngine(b, gfx_gpu_abi_test_module, optimize);
    }
    gfx_gpu_abi_test_module.addCSourceFiles(.{
        .files = &.{"tools/zig/gfxgpu_abi_test.cpp"},
        .flags = cppflagsForTarget(target, optimize),
    });
    gfx_gpu_abi_test_module.addIncludePath(b.path("Sources/src/GFXGPU"));
    addMsvcIncludePaths(b, gfx_gpu_abi_test_module, toolchain);
    addLinuxCxxIncludePaths(b, gfx_gpu_abi_test_module);
    addMsvcLibraryPaths(b, gfx_gpu_abi_test_module, toolchain);
    gfx_gpu_abi_test_module.linkLibrary(gfx_gpu_zig);
    const gfx_gpu_abi_test = b.addExecutable(.{
        .name = "gfxgpu-abi-test",
        .root_module = gfx_gpu_abi_test_module,
    });
    if (target.result.os.tag == .windows) {
        gfx_gpu_abi_test.subsystem = .console;
        gfx_gpu_abi_test.entry = .{ .symbol_name = "main" };
    }
    const gfx_gpu_abi_test_run = b.addRunArtifact(gfx_gpu_abi_test);
    const gfx_gpu_abi_test_step = b.step("gfxgpu-abi-test", "Run the C++ GfxGpu ABI test");
    gfx_gpu_abi_test_step.dependOn(&gfx_gpu_abi_test_run.step);

    const gfx_gpu_smoke_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/gfxgpu_smoke.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "sdl3", .module = sdl3 }, .{ .name = "gfxgpu", .module = gfx_gpu_zig.root_module } },
    });
    // The smoke hooks SDL onto BkMemory before its first SDL call; the library comes with gfxgpu.
    linkBkMemoryAllocator(b, gfx_gpu_smoke_module, true);
    const gfx_gpu_smoke = b.addExecutable(.{
        .name = "gfxgpu-smoke",
        .root_module = gfx_gpu_smoke_module,
    });
    const gfx_gpu_smoke_run = b.addRunArtifact(gfx_gpu_smoke);
    const gfx_gpu_smoke_install = b.addInstallArtifact(gfx_gpu_smoke, .{});
    const gfx_gpu_smoke_build_step = b.step("gfxgpu-smoke-build", "Build the Zig SDL3 GPU shader smoke test");
    gfx_gpu_smoke_build_step.dependOn(&gfx_gpu_smoke_install.step);
    gfx_gpu_smoke_build_step.dependOn(gfx_gpu_shaders_step);
    gfx_gpu_smoke_run.step.dependOn(&gfx_gpu_smoke_install.step);
    gfx_gpu_smoke_run.step.dependOn(gfx_gpu_shaders_step);
    gfx_gpu_smoke_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{ .dest_dir = .{ .override = .bin } }).step);
    gfx_gpu_smoke_run.setCwd(b.path("."));
    if (target.result.os.tag == .linux) {
        gfx_gpu_smoke_run.setEnvironmentVariable("LD_LIBRARY_PATH", "zig-out/bin:zig-out/lib");
    }
    const gpu_driver = b.option([]const u8, "gpu-driver", "Native SDL_GPU driver expected by gfxgpu-smoke") orelse switch (target.result.os.tag) {
        .windows => "direct3d12",
        .linux => "vulkan",
        .macos => "metal",
        else => "",
    };
    if (gpu_driver.len != 0) {
        gfx_gpu_smoke_run.addArg("--driver");
        gfx_gpu_smoke_run.addArg(gpu_driver);
    }
    const gfx_gpu_smoke_step = b.step("gfxgpu-smoke", "Run the Zig SDL3 GPU shader smoke test");
    gfx_gpu_smoke_step.dependOn(&gfx_gpu_smoke_run.step);

    // Does this machine have a GPU device SDL can use? Nothing in CI has ever
    // created a real one - gfxgpu-factory-test fakes device creation and the
    // overlay spike is only built - so the answer is unknown rather than
    // known-bad. The probe prints it and always exits 0; it gates nothing.
    const gpu_device_probe_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/gpu_device_probe.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "sdl3", .module = sdl3 }, .{ .name = "gfxgpu", .module = gfx_gpu_zig.root_module } },
    });
    linkBkMemoryAllocator(b, gpu_device_probe_module, true);
    const gpu_device_probe = b.addExecutable(.{ .name = "gpu-device-probe", .root_module = gpu_device_probe_module });
    const gpu_device_probe_run = b.addRunArtifact(gpu_device_probe);
    // The probe tears SDL and the device down itself, also on a machine with no
    // display or no GPU, and ends with no leaked block; the report stays the
    // count like the other tiers'.
    setLeakReportStrict(gpu_device_probe_run);
    gpu_device_probe_run.step.dependOn(&b.addInstallArtifact(gpu_device_probe, .{}).step);
    gpu_device_probe_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{ .dest_dir = .{ .override = .bin } }).step);
    gpu_device_probe_run.setCwd(b.path("."));
    if (target.result.os.tag == .linux) gpu_device_probe_run.setEnvironmentVariable("LD_LIBRARY_PATH", "zig-out/bin:zig-out/lib");
    const gpu_device_probe_step = b.step("gpu-device-probe", "Report whether this machine has a GPU device SDL can use");
    gpu_device_probe_step.dependOn(&gpu_device_probe_run.step);

    const editor_overlay_spike_run = b.addRunArtifact(editor_overlay_spike);
    editor_overlay_spike_run.step.dependOn(&editor_overlay_spike_install.step);
    editor_overlay_spike_run.step.dependOn(gfx_gpu_shaders_step);
    editor_overlay_spike_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{ .dest_dir = .{ .override = .bin } }).step);
    editor_overlay_spike_run.setCwd(b.path("."));
    if (target.result.os.tag == .linux) editor_overlay_spike_run.setEnvironmentVariable("LD_LIBRARY_PATH", "zig-out/bin:zig-out/lib");
    editor_overlay_spike_run.addPassthruArgs();
    const editor_overlay_spike_step = b.step("editor-overlay-spike", "Run the Map Editor ImGui overlay spike");
    editor_overlay_spike_step.dependOn(&editor_overlay_spike_run.step);

    const gfx_reference_compare_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/compare_gfx_reference.zig"),
        .target = target,
        .optimize = optimize,
    });
    const gfx_reference_compare = b.addExecutable(.{
        .name = "compare-gfx-reference",
        .root_module = gfx_reference_compare_module,
    });
    const gfx_reference_compare_run = b.addRunArtifact(gfx_reference_compare);
    gfx_reference_compare_run.addPassthruArgs();
    const gfx_reference_compare_step = b.step("compare-gfx-reference", "Compare two RGBA8 renderer reference captures");
    gfx_reference_compare_step.dependOn(&gfx_reference_compare_run.step);

    // The missing winter/Africa unit textures, derived from the summer ones:
    // `zig build season-textures -- Data [--dry-run] [--only Units/...]`.
    // A host tool; ReleaseFast writes the same bytes as Debug (no fast-math),
    // in a fraction of the time over all of Data/Units.
    const season_textures_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/season_textures.zig"),
        .target = portable_host,
        .optimize = .fast,
    });
    const season_textures = b.addExecutable(.{
        .name = "season-textures",
        .root_module = season_textures_module,
    });
    const season_textures_run = b.addRunArtifact(season_textures);
    season_textures_run.setCwd(b.path("."));
    season_textures_run.addPassthruArgs();
    const season_textures_step = b.step("season-textures", "Generate the missing winter/Africa unit textures in a Data tree");
    season_textures_step.dependOn(&season_textures_run.step);
    const season_textures_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/season_textures.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const season_textures_tests = b.addTest(.{ .root_module = season_textures_test_module });
    const season_textures_test_step = b.step("test-season-textures", "Run the season texture tool's codec and transform tests");
    season_textures_test_step.dependOn(&season_textures_tests.step);
    if (test_mode == .run) season_textures_test_step.dependOn(&b.addRunArtifact(season_textures_tests).step);

    // The bk-* modding tools (Phase 8). `bk-pak` makes, unpacks, lists and
    // verifies `.pak` archives with the release packager's own writer. It is
    // std-only Zig, so it is built for the selected target and installed to
    // zig-out/bin; its tests run a host build. `test-bk-tools` is the shared
    // command-line convention test every bk-* tool is registered in.
    const bk_pak = b.addExecutable(.{
        .name = "bk-pak",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_pak.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const bk_pak_step = b.step("bk-pak", "Build and install the bk-pak .pak archive tool");
    bk_pak_step.dependOn(&b.addInstallArtifact(bk_pak, .{}).step);
    const bk_pak_host = b.addExecutable(.{
        .name = "bk-pak",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_pak.zig"),
            .target = portable_host,
            .optimize = .debug,
        }),
    });
    const bk_tools_options = b.addOptions();
    bk_tools_options.addOptionPath("bk_pak", bk_pak_host.getEmittedBin());
    const bk_tools_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_tool_conventions_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    bk_tools_test_module.addOptions("bk_tools", bk_tools_options);
    const bk_tools_tests = b.addTest(.{ .root_module = bk_tools_test_module });
    const bk_tools_tests_run = b.addRunArtifact(bk_tools_tests);
    // The options hold build-root-relative paths; the test resolves them
    // from its cwd.
    bk_tools_tests_run.setCwd(b.path("."));
    const bk_tools_test_step = b.step("test-bk-tools", "Run the bk-* tools' shared command-line convention test");
    bk_tools_test_step.dependOn(&bk_tools_tests.step);
    if (test_mode == .run) bk_tools_test_step.dependOn(&bk_tools_tests_run.step);
    const bk_tool_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_tool.zig"),
        .target = portable_host,
        .optimize = .debug,
    }) });
    const bk_pak_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_pak_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    }) });
    const bk_pak_test_step = b.step("test-bk-pak", "Run the bk-pak archive tests and the bk-* convention test");
    bk_pak_test_step.dependOn(&bk_tool_tests.step);
    bk_pak_test_step.dependOn(&bk_pak_tests.step);
    bk_pak_test_step.dependOn(bk_tools_test_step);
    if (test_mode == .run) {
        bk_pak_test_step.dependOn(&b.addRunArtifact(bk_tool_tests).step);
        bk_pak_test_step.dependOn(&b.addRunArtifact(bk_pak_tests).step);
    }
    // The bk-* tools' string-table runtime (M002 S07, D062): the editor kit's .lang format without
    // ImGui, std-only. Its tests run a host build.
    const bk_l10n_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_l10n_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    }) });
    const bk_l10n_test_step = b.step("test-bk-l10n", "Run the bk-* tools' string-table runtime tests (M002 S07)");
    bk_l10n_test_step.dependOn(&bk_l10n_tests.step);
    if (test_mode == .run) bk_l10n_test_step.dependOn(&b.addRunArtifact(bk_l10n_tests).step);
    // `bk-table` (D-08..D-11): ExcelExporter's stat sheets, exported as TSV and
    // imported by patching values in place. std-only Zig like bk-pak, built
    // the same way, staged beside it in Tools/ and in the convention test.
    const bk_table = b.addExecutable(.{
        .name = "bk-table",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_table.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const bk_table_step = b.step("bk-table", "Build and install the bk-table stat sheet tool");
    bk_table_step.dependOn(&b.addInstallArtifact(bk_table, .{}).step);
    const bk_table_host = b.addExecutable(.{
        .name = "bk-table",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_table.zig"),
            .target = portable_host,
            .optimize = .debug,
        }),
    });
    bk_tools_options.addOptionPath("bk_table", bk_table_host.getEmittedBin());
    const bk_table_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_table_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    }) });
    const bk_table_test_step = b.step("test-bk-table", "Run the bk-table sheet and XML tests and the bk-* convention test");
    bk_table_test_step.dependOn(&bk_table_tests.step);
    bk_table_test_step.dependOn(bk_tools_test_step);
    if (test_mode == .run) bk_table_test_step.dependOn(&b.addRunArtifact(bk_table_tests).step);
    // `bk-image` (D-21): OffsetRomb's tile offsetter, std-only Zig like
    // bk-table, built the same way, staged beside it in Tools/ and in the
    // convention test. Its own test runs the host build against the goldens.
    const bk_image = b.addExecutable(.{
        .name = "bk-image",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_image.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const bk_image_step = b.step("bk-image", "Build and install the bk-image image conversion tool");
    bk_image_step.dependOn(&b.addInstallArtifact(bk_image, .{}).step);
    const bk_image_host = b.addExecutable(.{
        .name = "bk-image",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_image.zig"),
            .target = portable_host,
            .optimize = .debug,
        }),
    });
    bk_tools_options.addOptionPath("bk_image", bk_image_host.getEmittedBin());
    const bk_image_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_image_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    bk_image_test_module.addOptions("bk_tools", bk_tools_options);
    const bk_image_tests = b.addTest(.{ .root_module = bk_image_test_module });
    const bk_image_tests_run = b.addRunArtifact(bk_image_tests);
    bk_image_tests_run.setCwd(b.path("."));
    const bk_image_test_step = b.step("test-bk-image", "Run the bk-image golden tests and the bk-* convention test");
    bk_image_test_step.dependOn(&bk_image_tests.step);
    bk_image_test_step.dependOn(bk_tools_test_step);
    if (test_mode == .run) bk_image_test_step.dependOn(&bk_image_tests_run.step);
    // `bk-views`: the building views pipeline (docs/superpowers/specs/
    // 2026-10-25-building-views-design.md), std-only Zig built like bk-image.
    // Its tests read tracked buildings in Data/ and the camera fixture; the
    // round trip through the engine is bk-views-roundtrip (addBkSprite).
    const bk_views = b.addExecutable(.{
        .name = "bk-views",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_views.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const bk_views_step = b.step("bk-views", "Build and install the bk-views building views tool");
    bk_views_step.dependOn(&b.addInstallArtifact(bk_views, .{}).step);
    const bk_views_host = b.addExecutable(.{
        .name = "bk-views",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_views.zig"),
            .target = portable_host,
            .optimize = .debug,
        }),
    });
    bk_tools_options.addOptionPath("bk_views", bk_views_host.getEmittedBin());
    const bk_views_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_views_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    bk_views_test_module.addOptions("bk_tools", bk_tools_options);
    // The quality gate draws 23 sides again with `bk-views holdout`: under a
    // minute in ReleaseFast, over ten in Debug.
    const bk_views_fast = b.addExecutable(.{
        .name = "bk-views-fast",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_views.zig"),
            .target = portable_host,
            .optimize = .ReleaseFast,
        }),
    });
    const bk_views_gate_options = b.addOptions();
    bk_views_gate_options.addOptionPath("bk_views_fast", bk_views_fast.getEmittedBin());
    bk_views_test_module.addOptions("bk_views_gate", bk_views_gate_options);
    const bk_views_tests = b.addTest(.{ .root_module = bk_views_test_module });
    const bk_views_tests_run = b.addRunArtifact(bk_views_tests);
    bk_views_tests_run.setCwd(b.path("."));
    // The tests read Data/ and the camera fixture by plain path.
    bk_views_tests_run.has_side_effects = true;
    const bk_views_test_step = b.step("test-bk-views", "Run the bk-views decoder, picture, camera, inventory, quarter-turn and side tests, the quality gate (hold-out and style against tools/zig/fixtures/bk-views/gate.json) and the bk-* convention test");
    bk_views_test_step.dependOn(&bk_views_tests.step);
    bk_views_test_step.dependOn(bk_tools_test_step);
    if (test_mode == .run) bk_views_test_step.dependOn(&bk_views_tests_run.step);
    // `bk-video` (D-22): convert_bik_to_ogv.ps1 as a std-only Zig wrapper over
    // ffmpeg/ffprobe on PATH, built and staged like bk-image. Its tests convert
    // tracked Bink movies; the ones that need ffmpeg skip, saying so, without it.
    const bk_video = b.addExecutable(.{
        .name = "bk-video",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_video.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const bk_video_step = b.step("bk-video", "Build and install the bk-video Bink to Ogg Theora converter");
    bk_video_step.dependOn(&b.addInstallArtifact(bk_video, .{}).step);
    const bk_video_host = b.addExecutable(.{
        .name = "bk-video",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/bk_video.zig"),
            .target = portable_host,
            .optimize = .debug,
        }),
    });
    bk_tools_options.addOptionPath("bk_video", bk_video_host.getEmittedBin());
    const bk_video_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_video_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    bk_video_test_module.addOptions("bk_tools", bk_tools_options);
    const bk_video_tests = b.addTest(.{ .root_module = bk_video_test_module });
    const bk_video_tests_run = b.addRunArtifact(bk_video_tests);
    bk_video_tests_run.setCwd(b.path("."));
    const bk_video_test_step = b.step("test-bk-video", "Run the bk-video conversion tests (ffmpeg ones skip without ffmpeg) and the bk-* convention test");
    bk_video_test_step.dependOn(&bk_video_tests.step);
    bk_video_test_step.dependOn(bk_tools_test_step);
    if (test_mode == .run) bk_video_test_step.dependOn(&bk_video_tests_run.step);
    // The same tool, run by every staging (install-game, and so
    // install-map-editor and every tier staged on it, package-game and
    // package-game-editors, with or without -Dcopy-data): see addSeasonData.
    const season_data = addSeasonData(b, season_textures);

    // The bk-* tools and their tests ask macOS for the user's languages through CoreFoundation
    // (bk_l10n.OsLocales), so each module that compiles bk_l10n.zig names the framework.
    for ([_]*std.Build.Module{ bk_pak.root_module, bk_pak_host.root_module, bk_tools_test_module, bk_tool_tests.root_module, bk_pak_tests.root_module, bk_l10n_tests.root_module, bk_table.root_module, bk_table_host.root_module, bk_table_tests.root_module, bk_image.root_module, bk_image_host.root_module, bk_image_test_module, bk_views.root_module, bk_views_host.root_module, bk_views_fast.root_module, bk_views_test_module, bk_video.root_module, bk_video_host.root_module, bk_video_test_module }) |module| linkOsLocale(module);

    // ResourceEditor fixture generator. See
    // tools/zig/resource_editor_fixtures.zig for the design rationale and
    // the 21-row Fixture table it mirrors from Sources/src/editor/*Frm.cpp.
    const resource_editor_fixtures_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/resource_editor_fixtures.zig"),
        .target = portable_host,
        .optimize = .fast,
    });
    const resource_editor_fixtures_exe = b.addExecutable(.{
        .name = "resource-editor-fixtures",
        .root_module = resource_editor_fixtures_module,
    });
    const resource_editor_fixtures_run = b.addRunArtifact(resource_editor_fixtures_exe);
    resource_editor_fixtures_run.setCwd(b.path("."));
    resource_editor_fixtures_run.addArg("--out");
    resource_editor_fixtures_run.addArg("tools/zig/fixtures/resource_editor");
    resource_editor_fixtures_run.addArg("--log");
    resource_editor_fixtures_run.addArg("zig-out/local-test/resource_editor/make-fixtures.log");
    const resource_editor_fixtures_step = b.step(
        "make-resource-fixtures",
        "Regenerate repo-owned ResourceEditor fixtures (21 extensions, project.<ext> + source art, deterministic)",
    );
    resource_editor_fixtures_step.dependOn(&resource_editor_fixtures_run.step);
    const resource_editor_fixtures_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/resource_editor_fixtures.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const resource_editor_fixtures_tests = b.addTest(.{ .root_module = resource_editor_fixtures_test_module });
    const resource_editor_fixtures_test_step = b.step(
        "test-resource-editor-fixtures",
        "Run the ResourceEditor fixture generator's in-memory tests",
    );
    resource_editor_fixtures_test_step.dependOn(&resource_editor_fixtures_tests.step);
    if (test_mode == .run) resource_editor_fixtures_test_step.dependOn(&b.addRunArtifact(resource_editor_fixtures_tests).step);
    // StreamIOOptionsAbi ships in the same directory as the shared SDL3
    // library and is loaded alongside it. It must share the game's one SDL3
    // image on every platform: a *static* SDL3 here is a second, private SDL
    // whose video subsystem is never initialized, so SDL_GetDisplays returns
    // nothing and the options menu degrades to a single monitor and no video
    // modes. On macOS the duplicate also collides at the Objective-C runtime
    // (duplicate class implementations, resolved arbitrarily by dyld).
    const options_bridge_sdl = sdl_dynamic;
    const options_bridge = addOptionsBridge(b, target, optimize, toolchain, platform_runtime, options_bridge_sdl);
    const options_bridge_test_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, options_bridge_test_module, optimize);
    options_bridge_test_module.addCSourceFile(.{
        .file = b.path("tools/zig/options_bridge_test.cpp"),
        .flags = cppflagsForOptimize(optimize),
    });
    addProjectIncludePaths(b, options_bridge_test_module);
    addMsvcIncludePaths(b, options_bridge_test_module, toolchain);
    addMsvcLibraryPaths(b, options_bridge_test_module, toolchain);
    if (target.result.os.tag == .windows) {
        options_bridge_test_module.linkSystemLibrary("oleaut32", .{});
        options_bridge_test_module.linkSystemLibrary("comsuppw", .{});
    }
    const options_bridge_test = b.addExecutable(.{
        .name = "options-bridge-test",
        .root_module = options_bridge_test_module,
    });
    options_bridge_test.subsystem = .console;
    options_bridge_test.entry = .{ .symbol_name = "main" };
    const options_bridge_test_step = b.step("options-bridge-test", "Build portable options bridge contract tests");
    options_bridge_test_step.dependOn(&b.addInstallArtifact(options_bridge_test, .{}).step);


    // This module used to declare no C runtime at all and lean entirely on
    // linkMsvcRuntime below. That works when Zig supplies libc itself, but on a
    // Linux host linkCxxRuntime links the host's libstdc++ directly without
    // asking for libc, so the module compiled with no system headers and failed
    // on <stdio.h> - the long-standing red in the Linux CI job. MSVC still gets
    // its CRT from linkMsvcRuntime and must not have one forced here.
    const platform_module_test_module = b.createModule(.{
        .target = target,
        .optimize = .debug,
        .link_libc = !build_support.usesMsvc(platform),
        .link_libcpp = build_support.needsBundledLibcpp(platform),
    });
    linkEngineCxxRuntimeEngine(b, platform_module_test_module, .debug);
    const platform_module_test_flags: []const []const u8 = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"};
    platform_module_test_module.addCSourceFile(.{ .file = b.path("tools/zig/platform_module_test.cpp"), .flags = platform_module_test_flags });
    addMsvcIncludePaths(b, platform_module_test_module, toolchain);
    addMsvcLibraryPaths(b, platform_module_test_module, toolchain);
    const platform_module_test = b.addExecutable(.{ .name = "platform-module-test", .root_module = platform_module_test_module });
    if (platform == .windows_x64) {
        platform_module_test.subsystem = .console;
        platform_module_test.entry = .{ .symbol_name = "main" };
    }
    const platform_module_test_run = b.addRunArtifact(platform_module_test);
    platform_module_test_run.setCwd(b.path("."));
    const platform_module_test_step = b.step("test-platform-modules", "Run portable runtime module tests");
    // Every other test step gates its run on the mode; this one did not, so a
    // cross-compile of it tried to execute a foreign binary on the host and
    // failed -Dtest-mode=compile outright.
    platform_module_test_step.dependOn(&platform_module_test.step);
    if (test_mode == .run) platform_module_test_step.dependOn(&platform_module_test_run.step);
    const platform_storage_gate_module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntimeEngine(b, platform_storage_gate_module, .debug);
    var storage_gate_flags: std.ArrayListUnmanaged([]const u8) = .empty;
    storage_gate_flags.appendSlice(b.allocator, cppflagsForOptimize(.debug)) catch @panic("OOM");
    storage_gate_flags.append(b.allocator, "-std=c++17") catch @panic("OOM");
    platform_storage_gate_module.addCSourceFile(.{ .file = b.path("tools/zig/platform_storage_gate.cpp"), .flags = storage_gate_flags.items });
    addMsvcIncludePaths(b, platform_storage_gate_module, toolchain);
    addMsvcLibraryPaths(b, platform_storage_gate_module, toolchain);
    const platform_storage_gate = b.addExecutable(.{ .name = "platform-storage-gate", .root_module = platform_storage_gate_module });
    platform_storage_gate.subsystem = .console;
    // mainCRTStartup is the Windows CRT's; elsewhere it does not exist and lld left the start address unset.
    if (build_support.isWindows(platform)) platform_storage_gate.entry = .{ .symbol_name = "mainCRTStartup" };
    const platform_storage_gate_run = b.addRunArtifact(platform_storage_gate);
    platform_storage_gate_run.setCwd(b.path("."));
    const platform_storage_gate_step = b.step("test-platform-storage", "Run config/save/package storage gate");
    platform_storage_gate_step.dependOn(&platform_storage_gate_run.step);
    // Save-load spends its time in the zig structure reader; at Debug (-O0 +
    // safety) that alone made big-mission loads take ~1 min. The zig half of
    // StreamIO is unit-tested and ABI-thin, so it defaults to ReleaseFast even
    // in Debug builds. Pass -Dstreamio-fast=false when debugging streamio.zig
    // itself (the C++ bridge and CRT selection stay at the game's optimize
    // mode either way).
    const streamio_fast = b.option(bool, "streamio-fast", "Compile the StreamIO zig core ReleaseFast even in Debug builds") orelse true;
    const streamio_zig = addStreamIOZig(b, target, optimize, toolchain, options_bridge, platform_runtime, sdl_dynamic, streamio_fast);
    // Cloud profile sync. Nothing loads it yet — the C++ facade arrives with
    // P06-M01 — so it is built and exercised by test-cloudsync-abi rather than
    // installed into the game layout; the packet that gives the game a reason
    // to load it is the packet that adds it to the staged runtime files.
    const cloudsync = addCloudSync(b, target, optimize, toolchain);
    // The library itself is exercised through the test steps; a plain
    // `zig build` should not have to relink it, so it is only installed by
    // the steps that need it.
    const test_bk_memory_zig_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/BkMemory/bk_memory.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_bk_memory_zig_module.addOptions("bk_memory_options", bkMemoryOptions(b, bk_mem_allocator, bk_mem_stack_frames));
    const bk_memory_zig_tests = b.addTest(.{ .root_module = test_bk_memory_zig_module });
    const run_bk_memory_zig_tests = b.addRunArtifact(bk_memory_zig_tests);
    const test_bk_memory_zig_step = b.step("test-bk-memory-zig", "Run the BkMemory header, realloc and counter unit tests");
    test_bk_memory_zig_step.dependOn(&bk_memory_zig_tests.step);
    if (test_mode == .run) test_bk_memory_zig_step.dependOn(&run_bk_memory_zig_tests.step);
    // Compile check for the replacement operator new/delete TU: built with the
    // zig tier in every test mode; the runtime proof is the cross-module test.
    const bk_new_delete_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    linkEngineCxxRuntime(b, bk_new_delete_module, optimize);
    addLinuxCxxIncludePaths(b, bk_new_delete_module);
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, bk_new_delete_module, toolchain);
        addMsvcLibraryPaths(b, bk_new_delete_module, toolchain);
    }
    const bk_new_delete_check = b.addLibrary(.{ .name = "BkNewDeleteCheck", .linkage = .static, .root_module = bk_new_delete_module });
    test_bk_memory_zig_step.dependOn(&bk_new_delete_check.step);
    // Cross-module proof: two DLLs and an exe, each with its own operator
    // new/delete copy, one allocator instance. Runs of the exe: a clean pass, a
    // planted leak that only BkMemory's detach report may fail (exit 3 and the
    // SafeAllocator report on stderr) and the explicit bk_mem_report path.
    const bk_consumer_a = addBkMemoryTestModule(b, target, platform, toolchain, optimize, .dynamic, "bk-memory-consumer-a", "tools/zig/bk_memory_consumer_a.cpp");
    const bk_consumer_b = addBkMemoryTestModule(b, target, platform, toolchain, optimize, .dynamic, "bk-memory-consumer-b", "tools/zig/bk_memory_consumer_b.cpp");
    // Like every engine module: on Linux a Zig-linked shared object runs its C++
    // static destructors at dlclose only through SharedObjectFinalize.cpp, and B's
    // destructor is what the test unloads it to see.
    addSharedObjectFinalizer(b, target, bk_consumer_a.root_module);
    addSharedObjectFinalizer(b, target, bk_consumer_b.root_module);
    // macOS: dyld never unloads an image with thread-local variables, and in
    // Debug Zig bundled its UBSan runtime (Zig code with thread-locals) into the
    // consumers, so B stayed loaded at dlclose and its destructor ran only at exit
    // (run 39093744040). Undefined behaviour still traps, without the runtime.
    for ([_]*std.Build.Step.Compile{ bk_consumer_a, bk_consumer_b }) |consumer| {
        consumer.root_module.sanitize_c = .trap;
        consumer.bundle_ubsan_rt = false;
    }
    const bk_cross_test = addBkMemoryTestModule(b, target, platform, toolchain, optimize, null, "bk-memory-cross-module-test", "tools/zig/bk_memory_cross_module_test.cpp");
    const test_bk_memory_step = b.step("test-bk-memory", "Run the cross-DLL BkMemory allocator test and its planted-leak failure");
    test_bk_memory_step.dependOn(test_bk_memory_zig_step);
    test_bk_memory_step.dependOn(&bk_consumer_a.step);
    test_bk_memory_step.dependOn(&bk_consumer_b.step);
    test_bk_memory_step.dependOn(&bk_cross_test.step);
    if (test_mode == .run) {
        // report_mode is the BK_MEM_REPORT value. The log run plants the same
        // leak as the strict one and must still exit 0, with the summary line.
        const modes = [_]struct { arg: ?[]const u8, report_mode: []const u8 = "1", exit: u8, stderr: ?[]const u8 }{
            .{ .arg = null, .exit = 0, .stderr = null },
            .{ .arg = "report", .exit = 0, .stderr = null },
            .{ .arg = "plant-leak", .exit = 3, .stderr = "leaked" },
            .{ .arg = "plant-leak", .report_mode = "log", .exit = 0, .stderr = "bk_mem: 1 leaked block(s)" },
        };
        var previous: ?*std.Build.Step = null;
        for (modes) |mode| {
            const run = b.addRunArtifact(bk_cross_test);
            run.addArtifactArg(bk_consumer_a);
            run.addArtifactArg(bk_consumer_b);
            if (mode.arg) |arg| run.addArg(arg);
            // The report is a debug-build default; pin it so -Doptimize does not change the test.
            run.setEnvironmentVariable("BK_MEM_REPORT", mode.report_mode);
            run.expectExitCode(mode.exit);
            if (mode.stderr) |text| run.expectStdErrMatch(text);
            // One at a time: a failing run's report must not interleave with another.
            if (previous) |prev| run.step.dependOn(prev);
            previous = &run.step;
            test_bk_memory_step.dependOn(&run.step);
        }
    }
    // A Zig host on the shared allocator: allocations, reallocs and frees across
    // the C boundary must leave the live count where it started, and a block
    // leaked from Zig must fail the process through BkMemory's detach report.
    const bk_zig_host_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_memory_zig_host_test.zig"),
        .target = target,
        .optimize = optimize,
        // The detach report runs from libc's exit on ELF/Mach-O; Windows has none.
        .link_libc = target.result.os.tag != .windows,
    });
    linkBkMemoryAllocator(b, bk_zig_host_module, false);
    applyLoaderPath(target, bk_zig_host_module);
    const bk_zig_host_test = b.addExecutable(.{ .name = "bk-memory-zig-host-test", .root_module = bk_zig_host_module });
    const test_bk_memory_zig_host_step = b.step("test-bk-memory-zig-host", "Run a Zig host on the shared BkMemory allocator, clean and with a planted Zig leak");
    test_bk_memory_zig_host_step.dependOn(&bk_zig_host_test.step);
    if (test_mode == .run) {
        const clean = b.addRunArtifact(bk_zig_host_test);
        clean.setEnvironmentVariable("BK_MEM_REPORT", "1");
        // A nonzero exit fails the run without a check; the foreign-block line of a clean report stays
        // out of a pass and is shown with a failure.
        captureStdErrForFailure(clean);
        const planted = b.addRunArtifact(bk_zig_host_test);
        planted.setEnvironmentVariable("BK_MEM_REPORT", "1");
        planted.setEnvironmentVariable("BK_ZIG_PLANT_LEAK", "1");
        planted.expectExitCode(3);
        planted.expectStdErrMatch("leaked");
        // One at a time: the planted report must not interleave with the clean run.
        planted.step.dependOn(&clean.step);
        test_bk_memory_zig_host_step.dependOn(&planted.step);
        // BK_MEM_TRACE_CABI: the same planted leak, printed with its size and stack.
        const traced = b.addRunArtifact(bk_zig_host_test);
        traced.setEnvironmentVariable("BK_MEM_REPORT", "1");
        traced.setEnvironmentVariable("BK_ZIG_PLANT_LEAK", "1");
        traced.setEnvironmentVariable("BK_MEM_TRACE_CABI", "1");
        traced.expectExitCode(3);
        traced.expectStdErrMatch("C ABI block of");
        traced.step.dependOn(&planted.step);
        test_bk_memory_zig_host_step.dependOn(&traced.step);
        // BK_ZIG_EXIT_CHURN: foreign threads allocate through the exit report.
        // It must not count their blocks in flight as ours nor panic on an
        // allocation after it; the window is narrow, so the run repeats. POSIX
        // only: there exit() runs the report while the threads still run.
        // Windows' ExitProcess kills them first, possibly inside an allocation,
        // which the report rightly refuses as "allocator in use" (exit 4), and
        // no foreign DLL reaches our operator new there anyway.
        var previous = &traced.step;
        const churn_runs: usize = if (target.result.os.tag == .windows) 0 else 8;
        for (0..churn_runs) |_| {
            const churn = b.addRunArtifact(bk_zig_host_test);
            churn.setEnvironmentVariable("BK_MEM_REPORT", "1");
            churn.setEnvironmentVariable("BK_ZIG_EXIT_CHURN", "1");
            captureStdErrForFailure(churn);
            churn.has_side_effects = true;
            churn.step.dependOn(previous);
            previous = &churn.step;
        }
        test_bk_memory_zig_host_step.dependOn(previous);
    }
    // Backend measurement: every backend as its own BkMemory build linked into
    // its own bench exe, one process per pass so the peak memory is per pass.
    // Not gated on test-mode; it measures, it asserts nothing. The release
    // backends are ReleaseFast, plus the safe one in Debug (the default there).
    const bk_bench_step = b.step("bk-memory-bench", "Measure the BkMemory backends (ns/op and peak memory); prints a table");
    {
        const configs = [_]struct { label: []const u8, backend: BkMemAllocator, optimize: std.builtin.OptimizeMode }{
            .{ .label = "crt", .backend = .crt, .optimize = .ReleaseFast },
            .{ .label = "smp", .backend = .smp, .optimize = .ReleaseFast },
            .{ .label = "safe+smp", .backend = .safe, .optimize = .ReleaseFast },
            .{ .label = "safe+page", .backend = .safe_page, .optimize = .ReleaseFast },
            .{ .label = "safe+c", .backend = .safe_c, .optimize = .ReleaseFast },
            .{ .label = "safe+smp debug", .backend = .safe, .optimize = .Debug },
        };
        // 10^7 mixed 16-512 B allocations, and 10^6 of 8-64 KiB (the page and
        // VirtualAlloc granularity cases): a few minutes for the whole table.
        const passes = [_]struct { name: []const u8, threads: []const u8, allocs: []const u8 }{
            .{ .name = "small", .threads = "1", .allocs = "10000000" },
            .{ .name = "small", .threads = "8", .allocs = "10000000" },
            .{ .name = "large", .threads = "1", .allocs = "1000000" },
            .{ .name = "large", .threads = "8", .allocs = "1000000" },
        };
        var previous: ?*std.Build.Step = null;
        for (configs) |config| {
            const library = addBkMemory(b, target, config.optimize, toolchain, config.backend, bk_mem_stack_frames);
            const bench_module = b.createModule(.{
                .root_source_file = b.path("tools/zig/bk_memory_bench.zig"),
                .target = target,
                .optimize = config.optimize,
            });
            bench_module.linkLibrary(library);
            const bench = b.addExecutable(.{ .name = "bk-memory-bench", .root_module = bench_module });
            for (passes) |pass| {
                const run = b.addRunArtifact(bench);
                run.addArgs(&.{ config.label, pass.name, pass.threads, pass.allocs });
                // One at a time: concurrent rows would disturb each other's timing.
                if (previous) |prev| run.step.dependOn(prev);
                previous = &run.step;
                bk_bench_step.dependOn(&run.step);
            }
        }
    }
    const bk_memory_build_step = b.step("bk-memory", "Build the BkMemory shared library");
    bk_memory_build_step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const copy_data = b.option(bool, "copy-data", "Copy Data into install layout (the default)") orelse true;
    const use_prebuilt_shaders = b.option(bool, "use-prebuilt-shaders", "Skip gfxgpu-shaders and reuse existing zig-out/shaders outputs") orelse false;
    const startup_trace = b.option(bool, "startup-trace", "Emit Windows startup checkpoint markers to the debugger") orelse false;
    ubsan_trap = b.option(bool, "ubsan-trap", "Compile UBSan checks as traps so debuggers break at the faulting line (Debug only)") orelse false;
    const random_missions_sweep = b.option([]const u8, "random-missions-sweep", "test-random-missions: all, cover, cover-from=<n> (cover without its first n cases, to resume a cut-short run), only=<text> or shard=<k>/<n> (the all sweep's templates k, k+n, ... for n CI jobs side by side; default all)") orelse "all";
    const random_missions_repeat = b.option(u32, "random-missions-repeat", "test-random-missions: generate the sweep this many times; from 4 on, fail if the heap grows over the second half of the rounds (default 1)") orelse 1;

    const zlib = addZlib(b, target, optimize, toolchain);
    const fastest_path = addFastestPathLib(b, target);
    const libpng = addLibpng(b, target, optimize, toolchain, zlib);
    const misc = addMisc(b, target, optimize, toolchain, sdl_dynamic_dep.path("include"));
    const image = addImage(b, target, optimize, toolchain, zlib, libpng, misc, platform_runtime, sdl_dynamic);
    const lualib = addLuaLib(b, target, optimize, toolchain);
    const net = addNet(b, target, optimize, toolchain, misc, platform_runtime, sdl_dynamic);
    const input = addInput(b, target, optimize, toolchain, misc, platform_runtime, sdl_dynamic);
    addInputModuleTest(b, target, optimize, test_mode, toolchain, platform_runtime, input, misc, sdl_dynamic, sdl_dynamic_dep.path("include"));
    const formats = addFormats(b, target, optimize, toolchain);
    const scene = addLegacyProjectDll(b, target, optimize, toolchain, "Scene", "Sources/src/Scene/Scene.vcxproj", "Sources/src/Scene/Scene.def", &.{ "Sources/src/Scene", "Sources/src/Common", "Sources/src/StreamIO", "Sources/src/GFX", "Sources/src/Input", "Sources/src/Anim", "Sources/src/Image", "Sources/src/SFX", "Sources/src/UI", "Sources/src/Main", "Sources/sdk/xiph/ogg-1.3.5/include", "Sources/sdk/xiph/libtheora-1.2.0/include" }, &.{ misc, formats }, platform_runtime, sdl_dynamic);
    const anim = addAnim(b, target, optimize, toolchain, misc, platform_runtime, formats, sdl_dynamic);
    const common = addCommon(b, target, optimize, toolchain);
    const ui = addUI(b, target, optimize, toolchain, misc, platform_runtime, common, lualib, sdl_dynamic);
    const sfx = addSFX(b, target, optimize, toolchain, misc, platform_runtime, common, sdl_dynamic);
    addSfxModuleTest(b, target, toolchain, platform_runtime, sfx, misc, sdl_dynamic, options_bridge, streamio_zig);
    addBkMemoryCSourcesTest(b, target, platform, toolchain, optimize, test_mode, zlib, libpng, lualib, sdl_dynamic, sdl_dynamic_dep.path("include"));
    const gfx_legacy = if (platform == .windows_x64) addGFX(b, target, optimize, toolchain, misc, platform_runtime, formats, sdl_dynamic) else null;
    const gfx_gpu = addGFXGPU(b, target, optimize, toolchain, misc, platform_runtime, formats, gfx_gpu_zig, sdl_dynamic, sdl_dynamic_dep.path("include"));
    if (!std.mem.eql(u8, renderer, "sdl_gpu") and platform != .windows_x64) @panic("legacy renderer is Windows-only; use -Drenderer=sdl_gpu");
    const gfx = if (std.mem.eql(u8, renderer, "sdl_gpu")) gfx_gpu else gfx_legacy.?;
    const randommapgen = addRandomMapGen(b, target, optimize, toolchain);
    const map_file = addMapFile(b, target, optimize, toolchain);
    addMapFileTest(b, target, optimize, toolchain, map_file, formats, randommapgen, misc, platform_runtime, streamio_zig, options_bridge, sdl_dynamic, test_mode);
    const bk_font = addBkFont(b, target, optimize, toolchain, formats, misc, platform_runtime, image, streamio_zig, options_bridge, sdl_dynamic, test_mode);
    addBkShaperTest(b, target, optimize, toolchain, test_mode);
    addBkTextTests(b, target, optimize, toolchain, test_mode);
    // bk-font is in the shared convention test too. It runs the installed
    // executable, which finds the engine libraries beside it or in ../lib.
    bk_tools_options.addOption([]const u8, "bk_font", if (target.result.os.tag == .windows) "zig-out/bin/bk-font.exe" else "zig-out/bin/bk-font");
    bk_tools_tests_run.step.dependOn(bk_font.install);
    // The option is a plain path string, so the binary is named as an input:
    // a changed bk-font runs the test again instead of reusing a cached pass.
    bk_tools_tests_run.addFileInput(bk_font.tool.getEmittedBin());
    setUserRootsForTest(bk_tools_tests_run, "bk-tools-user");
    // That test judges stdout, stderr and exit codes byte for byte, and any report
    // mode adds BkMemory's summary line to stderr, so it runs without one. bk-font
    // leaks nothing (count 0 on a help run and on a conversion, 2026-10-22); the
    // Game tiers that run it, test-bk-font among them, fail on a leak count above 0.
    bk_tools_tests_run.setEnvironmentVariable("BK_MEM_REPORT", "0");
    const ailogic = addLegacyProjectDll(b, target, optimize, toolchain, "AILogic", "Sources/src/AILogic/AILogic.vcxproj", "Sources/src/AILogic/AILogic.def", &.{ "Sources/src/AILogic", "Sources/src/Common", "Sources/src/StreamIO", "Sources/src/GFX", "Sources/src/Input", "Sources/src/Anim", "Sources/src/Image", "Sources/src/SFX", "Sources/src/UI", "Sources/src/Main", "Sources/src/GameTT", "Sources/sdk/xiph/ogg-1.3.5/include", "Sources/sdk/xiph/vorbis-1.3.7/include" }, &.{ misc, lualib, formats, randommapgen, zlib, fastest_path }, platform_runtime, sdl_dynamic);
    const gamett = addLegacyProjectDll(b, target, optimize, toolchain, "GameTT", "Sources/src/GameTT/GameTT.vcxproj", "Sources/src/GameTT/GameTT.def", &.{ "Sources/src/GameTT", "Sources/src/Common", "Sources/src/StreamIO", "Sources/src/GFX", "Sources/src/Input", "Sources/src/Anim", "Sources/src/Image", "Sources/src/SFX", "Sources/src/UI", "Sources/src/Main", "Sources/src/AILogic" }, &.{ misc, formats, common, randommapgen }, platform_runtime, sdl_dynamic);
    // Compile the game version directly into GameTT.dll so the title screen
    // shows the version string without relying on the Win32 version resource
    // API (which Zig's resinator does not produce correctly for runtime reads).
    gamett.root_module.addCMacro("BLITZKRIEG_VERSION", b.fmt("\"{d}.{d}.{d}\"", .{ game_version.major, game_version.minor, game_version.patch }));
    const main = addMain(b, target, optimize, toolchain);
    // bk-map, like bk-font, is in the convention test as the installed
    // executable, its binary a file input of that run.
    const bk_map = addBkMap(b, target, optimize, toolchain, map_file, main, randommapgen, formats, misc, lualib, zlib, platform_runtime, image, streamio_zig, options_bridge, sdl_dynamic, test_mode);
    bk_tools_options.addOption([]const u8, "bk_map", if (target.result.os.tag == .windows) "zig-out/bin/bk-map.exe" else "zig-out/bin/bk-map");
    bk_tools_tests_run.step.dependOn(bk_map.install);
    bk_tools_tests_run.addFileInput(bk_map.tool.getEmittedBin());
    // bk-sprite, the same way.
    const bk_sprite = addBkSprite(b, target, optimize, toolchain, formats, misc, platform_runtime, image, streamio_zig, options_bridge, sdl_dynamic, randommapgen, bk_views, test_mode);
    bk_tools_options.addOption([]const u8, "bk_sprite", if (target.result.os.tag == .windows) "zig-out/bin/bk-sprite.exe" else "zig-out/bin/bk-sprite");
    bk_tools_tests_run.step.dependOn(bk_sprite.install);
    bk_tools_tests_run.addFileInput(bk_sprite.tool.getEmittedBin());
    addBuildingViewsBatch(b, target, bk_views_fast, bk_sprite);
    addShapesReview(b, bk_views_fast);
    const full3d_mod_step = addFull3d(b, target, bk_views_fast, bk_sprite);
    // The per-language half of the conventions (M002 S07): help in every language for the seven
    // tools, the language order for a real process, and the dropped-key fallback. It runs the same
    // executables, so it waits for the same installs and names the same binaries as inputs.
    const bk_tools_l10n_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_tool_l10n_test.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    bk_tools_l10n_module.addOptions("bk_tools", bk_tools_options);
    const bk_tools_l10n_tests = b.addTest(.{ .root_module = bk_tools_l10n_module });
    linkOsLocale(bk_tools_l10n_module);
    const bk_tools_l10n_run = b.addRunArtifact(bk_tools_l10n_tests);
    bk_tools_l10n_run.setCwd(b.path("."));
    bk_tools_l10n_run.step.dependOn(bk_font.install);
    bk_tools_l10n_run.step.dependOn(bk_map.install);
    bk_tools_l10n_run.step.dependOn(bk_sprite.install);
    bk_tools_l10n_run.addFileInput(bk_font.tool.getEmittedBin());
    bk_tools_l10n_run.addFileInput(bk_map.tool.getEmittedBin());
    bk_tools_l10n_run.addFileInput(bk_sprite.tool.getEmittedBin());
    setUserRootsForTest(bk_tools_l10n_run, "bk-tools-l10n-user");
    bk_tools_l10n_run.setEnvironmentVariable("BK_MEM_REPORT", "0");
    const bk_tools_l10n_step = b.step("test-bk-tools-l10n", "Run the bk-* tools' per-language help, language order and dropped-key tests (M002 S07)");
    bk_tools_l10n_step.dependOn(&bk_tools_l10n_tests.step);
    if (test_mode == .run) bk_tools_l10n_step.dependOn(&bk_tools_l10n_run.step);
    bk_pak_test_step.dependOn(bk_tools_l10n_step);
    const editor_bridge = addEditorBridge(b, target, optimize, toolchain, common, sdl_dynamic_dep.path("include"));
    if (startup_trace) main.root_module.addCMacro("BK_STARTUP_TRACE", "1");
    const game = addGame(b, target, optimize, toolchain, main, misc, platform_runtime, lualib, zlib, randommapgen, formats, blitz64, startup_trace, renderer, platform, sdl_dynamic, sdl_dynamic_dep.path("include"));
    const package_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/package.zig"),
        .target = portable_host,
        .optimize = .fast,
    });
    const stage_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/stage.zig"),
        .target = portable_host,
        .optimize = .fast,
    });
    b.installArtifact(zlib);
    b.installArtifact(libpng);
    b.installArtifact(misc);
    b.installArtifact(image);
    b.installArtifact(lualib);
    b.installArtifact(net);
    b.installArtifact(input);
    b.installArtifact(formats);
    b.installArtifact(anim);
    b.installArtifact(common);
    b.installArtifact(ui);
    b.installArtifact(sfx);
    b.installArtifact(gfx);
    b.installArtifact(randommapgen);
    b.installArtifact(main);
    b.installArtifact(options_bridge);
    b.installArtifact(platform_runtime);
    b.installArtifact(ailogic);
    b.installArtifact(gamett);
    b.installArtifact(streamio_zig);
    b.installArtifact(cloudsync);
    // Every C++ module imports BkMemory at load time, so it is staged beside the
    // game and both editors; the installs below find it in the same layout.
    b.installArtifact(bk_memory_artifact.?);
    b.installArtifact(game);
    b.installArtifact(gfx_gpu_zig);
    b.installArtifact(addBkTextLib(b, target, optimize, toolchain));

    const zlib_step = b.step("zlib", "Build the zlib static library");
    zlib_step.dependOn(&b.addInstallArtifact(zlib, .{}).step);

    const libpng_step = b.step("libpng", "Build the libpng static library");
    libpng_step.dependOn(&b.addInstallArtifact(libpng, .{}).step);

    const misc_step = b.step("misc", "Build the Misc static library");
    misc_step.dependOn(&b.addInstallArtifact(misc, .{}).step);

    const image_step = b.step("image", "Build the Image dynamic library");
    image_step.dependOn(&b.addInstallArtifact(image, .{}).step);

    const lualib_step = b.step("lualib", "Build the LuaLib static library");
    lualib_step.dependOn(&b.addInstallArtifact(lualib, .{}).step);

    const net_step = b.step("net", "Build the Net dynamic library");
    net_step.dependOn(&b.addInstallArtifact(net, .{}).step);

    const net_module_test_module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntimeEngine(b, net_module_test_module, .debug);
    net_module_test_module.addCSourceFile(.{ .file = b.path("tools/zig/net_module_test.cpp"), .flags = cppflagsForTarget(target, .debug) });
    addProjectIncludePaths(b, net_module_test_module);
    net_module_test_module.addIncludePath(b.path("Sources/src/Net"));
    addMsvcIncludePaths(b, net_module_test_module, toolchain);
    addMsvcLibraryPaths(b, net_module_test_module, toolchain);
    net_module_test_module.linkLibrary(misc);
    net_module_test_module.linkLibrary(platform_runtime);
    // SDL_Quit at the end, on the same SDL the module loaded, as in the SFX module test.
    net_module_test_module.addIncludePath(sdl_dynamic_dep.path("include"));
    linkSdlImport(net_module_test_module, target, sdl_dynamic);
    const net_module_test = b.addExecutable(.{ .name = "net-module-test", .root_module = net_module_test_module });
    if (target.result.os.tag == .windows) {
        net_module_test.subsystem = .console;
        net_module_test.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const net_module_test_run = b.addRunArtifact(net_module_test);
    setLeakReportStrict(net_module_test_run);
    net_module_test_run.setCwd(b.path("."));
    net_module_test_run.addArg(if (target.result.os.tag == .windows) "zig-out/bin/Net.dll" else if (target.result.os.tag == .macos) "zig-out/lib/libNet.dylib" else "zig-out/lib/libNet.so");
    addPathDir(net_module_test_run, rootPath(b, "zig-out/bin"));
    if (target.result.os.tag == .linux) net_module_test_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    if (target.result.os.tag == .macos) net_module_test_run.setEnvironmentVariable("DYLD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    net_module_test_run.step.dependOn(&b.addInstallArtifact(net, .{}).step);
    net_module_test_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    net_module_test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    net_module_test_run.step.dependOn(&b.addInstallArtifact(options_bridge, .{}).step);
    net_module_test_run.step.dependOn(&b.addInstallArtifact(streamio_zig, .{}).step);
    const net_module_test_step = b.step("test-net-module", "Load the real Net module and verify its factory contract");
    net_module_test_step.dependOn(&net_module_test_run.step);

    const input_step = b.step("input", "Build the Input dynamic library");
    input_step.dependOn(&b.addInstallArtifact(input, .{}).step);

    const formats_step = b.step("formats", "Build the Formats static library");
    formats_step.dependOn(&b.addInstallArtifact(formats, .{}).step);

    const anim_step = b.step("anim", "Build the Anim dynamic library");
    anim_step.dependOn(&b.addInstallArtifact(anim, .{}).step);

    const common_step = b.step("common", "Build the Common static library");
    common_step.dependOn(&b.addInstallArtifact(common, .{}).step);

    const ui_step = b.step("ui", "Build the UI dynamic library");
    ui_step.dependOn(&b.addInstallArtifact(ui, .{}).step);

    const sfx_step = b.step("sfx", "Build the SFX dynamic library");
    sfx_step.dependOn(&b.addInstallArtifact(sfx, .{}).step);

    const gfx_step = b.step("gfx", "Build the GFX dynamic library");
    gfx_step.dependOn(&b.addInstallArtifact(gfx, .{}).step);

    if (gfx_legacy) |artifact| {
        const gfx_legacy_step = b.step("gfx-legacy", "Build the legacy DirectX GFX dynamic library");
        gfx_legacy_step.dependOn(&b.addInstallArtifact(artifact, .{}).step);
    }

    const gfx_gpu_step = b.step("gfx-sdl-gpu", "Build the SDL GPU GFX adapter dynamic library");
    gfx_gpu_step.dependOn(&b.addInstallArtifact(gfx_gpu, .{}).step);
    gfx_gpu_step.dependOn(&b.addInstallArtifact(addBkTextLib(b, target, optimize, toolchain), .{}).step);

    const gfx_gpu_factory_test_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    if (target.result.os.tag == .macos) {
        // gfx_gpu_zig is a static library here and already carries the BkMemory
        // link to this executable (addGfxGpuZig): linking it again put a second
        // LC_LOAD_DYLIB for @rpath/libBkMemory.dylib into the test, which dyld
        // on macOS 26 rejects ("duplicate linked dylib"), the same as the SDL3
        // note below. Take only new/delete, as addGFXGPU does.
        addEngineCxxNewDelete(b, gfx_gpu_factory_test_module, optimize, cppflagsForTarget(target, optimize));
    } else {
        linkEngineCxxRuntimeEngine(b, gfx_gpu_factory_test_module, optimize);
    }
    gfx_gpu_factory_test_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/gfxgpu_factory_test.cpp", "Sources/src/GFXGPU/GraphicsEngineGpu.cpp", "Sources/src/GFXGPU/TextureGpu.cpp", "Sources/src/GFXGPU/GeometryBufferGpu.cpp", "Sources/src/GFXGPU/MeshGpu.cpp", "Sources/src/GFXGPU/BkTextBridge.cpp" },
        // These are the real engine sources, so they need the portable CRT
        // shim that every other non-Windows build force-includes: bare
        // -std=c++17 leaves LARGE_INTEGER and QueryPerformanceCounter
        // undefined and the test cannot compile off Windows at all.
        .flags = cppflagsForOptimize(optimize),
    });
    addProjectIncludePaths(b, gfx_gpu_factory_test_module);
    gfx_gpu_factory_test_module.addIncludePath(b.path("Sources/src/GFX"));
    gfx_gpu_factory_test_module.addIncludePath(b.path("Sources/src/GFXGPU"));
    addMsvcIncludePaths(b, gfx_gpu_factory_test_module, toolchain);
    addLinuxCxxIncludePaths(b, gfx_gpu_factory_test_module);
    addMsvcLibraryPaths(b, gfx_gpu_factory_test_module, toolchain);
    addMacosSysrootPaths(b, gfx_gpu_factory_test_module, target);
    gfx_gpu_factory_test_module.linkLibrary(gfx_gpu_zig);
    // GraphicsEngineGpu.cpp creates the bk_text context, so the harness takes the same library.
    gfx_gpu_factory_test_module.addIncludePath(b.path("Sources/src/BkText"));
    gfx_gpu_factory_test_module.linkLibrary(addBkTextLib(b, target, optimize, toolchain));
    // gfx_gpu_zig already brings the dynamic SDL3 in, the same copy the GFXGPU
    // module this harness dlopens was linked against. Linking the static SDL3
    // on top of it put two SDL runtimes into one process: the ObjC runtime
    // flagged the duplicate Metal classes on macOS, and on Linux and Windows
    // the run died in SDL before the harness printed anything. Take the same
    // SDL the module takes (addGFXGPU), so there is exactly one.
    if (target.result.os.tag == .macos) {
        gfx_gpu_factory_test_module.addIncludePath(sdl_dynamic_dep.path("include"));
    } else {
        linkSdlRuntime(gfx_gpu_factory_test_module, target, sdl_dynamic, sdl_dynamic_dep.path("include"));
    }
    gfx_gpu_factory_test_module.linkLibrary(formats);
    if (target.result.os.tag == .windows) {
        gfx_gpu_factory_test_module.linkSystemLibrary("user32", .{});
        // CommandLineToArgvW, see the entry-point note below.
        gfx_gpu_factory_test_module.linkSystemLibrary("shell32", .{});
    }
    const gfx_gpu_factory_test = b.addExecutable(.{
        .name = "gfxgpu-factory-test",
        .root_module = gfx_gpu_factory_test_module,
    });
    gfx_gpu_factory_test.subsystem = .console;
    // Mach-O and ELF entry points are not literally called "main"; forcing the
    // symbol left the test unlinkable anywhere but Windows. On Windows the
    // entry stays at main itself: the CRT's mainCRTStartup cannot be linked
    // here - the Zig GPU library brings Zig's libc objects and the engine
    // sources the MSVC runtime, and the startup object makes the two collide
    // on _wctype and friends. Entering at main skips the CRT's argv setup, so
    // the harness reads its command line through Win32 instead
    // (gfxgpu_factory_test.cpp, ModulePathFromCommandLine).
    if (target.result.os.tag == .windows) gfx_gpu_factory_test.entry = .{ .symbol_name = "main" };
    const gfx_gpu_factory_test_run = b.addRunArtifact(gfx_gpu_factory_test);
    // The harness quits SDL and releases the GFX object it creates, so it ends
    // with no leaked block; the report stays the count like the other tiers'.
    setLeakReportStrict(gfx_gpu_factory_test_run);
    gfx_gpu_factory_test_run.step.dependOn(&b.addInstallArtifact(gfx_gpu, .{}).step);
    gfx_gpu_factory_test_run.step.dependOn(&b.addInstallArtifact(addBkTextLib(b, target, optimize, toolchain), .{}).step);
    // The module's own dependencies: on Windows a DLL's imports resolve from
    // the executable's directory and PATH, not from the DLL's, so the runtime
    // DLLs the module needs are installed and the install directory put on the
    // PATH (the pattern of the other module tests). ELF and Mach-O carry
    // loader-relative rpaths and need neither.
    gfx_gpu_factory_test_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    gfx_gpu_factory_test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    addPathDir(gfx_gpu_factory_test_run, rootPath(b, "zig-out/bin"));
    gfx_gpu_factory_test_run.setCwd(b.path("."));
    // The built module is GFXGPU.dll, libGFXGPU.dylib or libGFXGPU.so depending
    // on the host, so hand the test the artifact's own path rather than the
    // Windows file name.
    gfx_gpu_factory_test_run.addFileArg(gfx_gpu.getEmittedBin());
    const gfx_gpu_factory_test_step = b.step("gfxgpu-factory-test", "Load the SDL GPU GFX DLL and create its IGFX object");
    // Honour -Dtest-mode=compile like every other test step: this one ran the
    // artifact unconditionally, so it could not be built without executing it.
    gfx_gpu_factory_test_step.dependOn(&gfx_gpu_factory_test.step);
    // Installed as well, so a CI job that saw it crash can rerun the same
    // binary under a debugger from the repository root.
    gfx_gpu_factory_test_step.dependOn(&b.addInstallArtifact(gfx_gpu_factory_test, .{}).step);
    if (test_mode == .run) gfx_gpu_factory_test_step.dependOn(&gfx_gpu_factory_test_run.step);

    // M004 S03: every measuring call of the GPU font and text objects against the geometry the
    // draw path emits, on bk_text. The harness is the GFXGPU module's own sources (the real
    // FontGpu, TextGpu and GraphicsEngineGpu) over a fake GPU API that records the vertices,
    // so the numbers compared are the ones the Game draws. BK_TEXT_FONTS_DIR points the bridge
    // at the tracked vendor/fonts, as the run happens from the build cache.
    const text_measure_draw_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addAtexitStub(b, text_measure_draw_module, target, optimize, toolchain);
    if (target.result.os.tag == .macos) {
        addEngineCxxNewDelete(b, text_measure_draw_module, optimize, cppflagsForTarget(target, optimize));
    } else {
        linkEngineCxxRuntimeEngine(b, text_measure_draw_module, optimize);
    }
    text_measure_draw_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/text_measure_draw_test.cpp",
            "Sources/src/GFXGPU/GraphicsEngineGpu.cpp",
            "Sources/src/GFXGPU/TextureGpu.cpp",
            "Sources/src/GFXGPU/GeometryBufferGpu.cpp",
            "Sources/src/GFXGPU/MeshGpu.cpp",
            "Sources/src/GFXGPU/MeshManagerGpu.cpp",
            "Sources/src/GFXGPU/GfxGpuObjectFactory.cpp",
            "Sources/src/GFXGPU/BkTextBridge.cpp",
        },
        .flags = cppflagsForOptimize(optimize),
    });
    addProjectIncludePaths(b, text_measure_draw_module);
    text_measure_draw_module.addIncludePath(b.path("Sources/src/GFX"));
    text_measure_draw_module.addIncludePath(b.path("Sources/src/GFXGPU"));
    text_measure_draw_module.addIncludePath(b.path("Sources/src/BkText"));
    addMsvcIncludePaths(b, text_measure_draw_module, toolchain);
    addLinuxCxxIncludePaths(b, text_measure_draw_module);
    addMsvcLibraryPaths(b, text_measure_draw_module, toolchain);
    addMacosSysrootPaths(b, text_measure_draw_module, target);
    text_measure_draw_module.linkLibrary(misc);
    text_measure_draw_module.linkLibrary(platform_runtime);
    text_measure_draw_module.linkLibrary(formats);
    text_measure_draw_module.linkLibrary(gfx_gpu_zig);
    text_measure_draw_module.linkLibrary(addBkTextLib(b, target, optimize, toolchain));
    if (target.result.os.tag == .macos) {
        text_measure_draw_module.addIncludePath(sdl_dynamic_dep.path("include"));
    } else {
        linkSdlRuntime(text_measure_draw_module, target, sdl_dynamic, sdl_dynamic_dep.path("include"));
    }
    if (target.result.os.tag == .windows) {
        text_measure_draw_module.linkSystemLibrary("user32", .{});
        text_measure_draw_module.linkSystemLibrary("gdi32", .{});
        text_measure_draw_module.linkSystemLibrary("shell32", .{});
    }
    applyLoaderPath(target, text_measure_draw_module);
    const text_measure_draw_test = b.addExecutable(.{
        .name = "text-measure-draw-test",
        .root_module = text_measure_draw_module,
    });
    text_measure_draw_test.subsystem = .console;
    text_measure_draw_test.rdynamic = true;
    if (target.result.os.tag == .windows) text_measure_draw_test.entry = .{ .symbol_name = "main" };
    const text_measure_draw_run = b.addRunArtifact(text_measure_draw_test);
    setLeakReportStrict(text_measure_draw_run);
    text_measure_draw_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    text_measure_draw_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    addPathDir(text_measure_draw_run, rootPath(b, "zig-out/bin"));
    text_measure_draw_run.setCwd(b.path("."));
    text_measure_draw_run.setEnvironmentVariable("BK_TEXT_FONTS_DIR", rootPath(b, "vendor/fonts"));
    text_measure_draw_run.has_side_effects = true;
    const text_measure_draw_step = b.step("test-text-measure-draw", "Check every IGFXFont/IGFXText measuring call on bk_text equals the geometry the draw path emits (M004 S03)");
    text_measure_draw_step.dependOn(&text_measure_draw_test.step);
    if (test_mode == .run) text_measure_draw_step.dependOn(&text_measure_draw_run.step);

    // M004 S05: a mod that ships fonts/<size>/1.tfd keeps its bitmap font for that size while the
    // other sizes draw on bk_text. The harness is the real FontGpu over a fake storage with a base
    // layer and a mod layer; the check is the decision FontGpu::Load makes per size.
    const mod_font_fallback_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addAtexitStub(b, mod_font_fallback_module, target, optimize, toolchain);
    if (target.result.os.tag == .macos) {
        addEngineCxxNewDelete(b, mod_font_fallback_module, optimize, cppflagsForTarget(target, optimize));
    } else {
        linkEngineCxxRuntimeEngine(b, mod_font_fallback_module, optimize);
    }
    mod_font_fallback_module.addCSourceFiles(.{
        .files = &.{
            "tools/zig/mod_font_fallback_test.cpp",
            "Sources/src/GFXGPU/GraphicsEngineGpu.cpp",
            "Sources/src/GFXGPU/TextureGpu.cpp",
            "Sources/src/GFXGPU/GeometryBufferGpu.cpp",
            "Sources/src/GFXGPU/MeshGpu.cpp",
            "Sources/src/GFXGPU/MeshManagerGpu.cpp",
            "Sources/src/GFXGPU/GfxGpuObjectFactory.cpp",
            "Sources/src/GFXGPU/BkTextBridge.cpp",
        },
        .flags = cppflagsForOptimize(optimize),
    });
    addProjectIncludePaths(b, mod_font_fallback_module);
    mod_font_fallback_module.addIncludePath(b.path("Sources/src/GFX"));
    mod_font_fallback_module.addIncludePath(b.path("Sources/src/GFXGPU"));
    mod_font_fallback_module.addIncludePath(b.path("Sources/src/BkText"));
    addMsvcIncludePaths(b, mod_font_fallback_module, toolchain);
    addLinuxCxxIncludePaths(b, mod_font_fallback_module);
    addMsvcLibraryPaths(b, mod_font_fallback_module, toolchain);
    addMacosSysrootPaths(b, mod_font_fallback_module, target);
    mod_font_fallback_module.linkLibrary(misc);
    mod_font_fallback_module.linkLibrary(platform_runtime);
    mod_font_fallback_module.linkLibrary(formats);
    mod_font_fallback_module.linkLibrary(gfx_gpu_zig);
    mod_font_fallback_module.linkLibrary(addBkTextLib(b, target, optimize, toolchain));
    if (target.result.os.tag == .macos) {
        mod_font_fallback_module.addIncludePath(sdl_dynamic_dep.path("include"));
    } else {
        linkSdlRuntime(mod_font_fallback_module, target, sdl_dynamic, sdl_dynamic_dep.path("include"));
    }
    if (target.result.os.tag == .windows) {
        mod_font_fallback_module.linkSystemLibrary("user32", .{});
        mod_font_fallback_module.linkSystemLibrary("gdi32", .{});
        mod_font_fallback_module.linkSystemLibrary("shell32", .{});
    }
    applyLoaderPath(target, mod_font_fallback_module);
    const mod_font_fallback_test = b.addExecutable(.{
        .name = "mod-font-fallback-test",
        .root_module = mod_font_fallback_module,
    });
    mod_font_fallback_test.subsystem = .console;
    mod_font_fallback_test.rdynamic = true;
    if (target.result.os.tag == .windows) mod_font_fallback_test.entry = .{ .symbol_name = "main" };
    const mod_font_fallback_run = b.addRunArtifact(mod_font_fallback_test);
    setLeakReportStrict(mod_font_fallback_run);
    mod_font_fallback_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    mod_font_fallback_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    addPathDir(mod_font_fallback_run, rootPath(b, "zig-out/bin"));
    mod_font_fallback_run.setCwd(b.path("."));
    mod_font_fallback_run.setEnvironmentVariable("BK_TEXT_FONTS_DIR", rootPath(b, "vendor/fonts"));
    mod_font_fallback_run.has_side_effects = true;
    const mod_font_fallback_step = b.step("test-mod-font-fallback", "Check a size a mod ships a 1.tfd for keeps its bitmap font while the other sizes use bk_text (M004 S05)");
    mod_font_fallback_step.dependOn(&mod_font_fallback_test.step);
    if (test_mode == .run) mod_font_fallback_step.dependOn(&mod_font_fallback_run.step);

    const randommapgen_step = b.step("randommapgen", "Build the RandomMapGen static library");
    randommapgen_step.dependOn(&b.addInstallArtifact(randommapgen, .{}).step);

    const main_step = b.step("main", "Build the Main static library");
    main_step.dependOn(&b.addInstallArtifact(main, .{}).step);

    const streamio_step = b.step("streamio", "Build the Zig StreamIO dynamic library");
    streamio_step.dependOn(&b.addInstallArtifact(streamio_zig, .{}).step);

    const scene_step = b.step("scene", "Build the Scene x64 dynamic library");
    scene_step.dependOn(&b.addInstallArtifact(scene, .{}).step);

    const ailogic_step = b.step("ailogic", "Build the AILogic x64 dynamic library");
    ailogic_step.dependOn(&b.addInstallArtifact(ailogic, .{}).step);

    const gamett_step = b.step("gamett", "Build the GameTT x64 dynamic library");
    gamett_step.dependOn(&b.addInstallArtifact(gamett, .{}).step);

    const game_step = b.step("game", "Build the Game executable");
    game_step.dependOn(&b.addInstallArtifact(game, .{}).step);

    const gfx_gpu_zig_step = b.step("GfxGpuZig", "Build the Zig GPU renderer static library");
    gfx_gpu_zig_step.dependOn(&b.addInstallArtifact(gfx_gpu_zig, .{}).step);

    const game_all_step = b.step("game-all", "Build and install the playable game runtime set");
    game_all_step.dependOn(runtime_platform_audit_step);
    game_all_step.dependOn(present_fit_step);
    game_all_step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(game, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(streamio_zig, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(options_bridge, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(scene, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(ailogic, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(gamett, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(anim, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(gfx_gpu_zig, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(addBkTextLib(b, target, optimize, toolchain), .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(gfx, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(image, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(input, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(net, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(sfx, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(ui, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(cloudsync, .{}).step);
    game_all_step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);

    // Only the archive matching -Dtarget is ever asked for, and it is lazy, so
    // the ~31 MB download is not part of the eager dependency set.
    const rclone_dependency = b.lazyDependency(rclone_bundle.dependency, .{}) orelse return;
    const rclone_archive_member = rclone_dependency.path(rclone_bundle.archive_member);
    // Zig's zip extraction does not carry a member's unix mode, so the archive
    // copy of rclone arrives as 0644 and every copy after it inherits that:
    // Step.installFile and stage.zig's copyFile both preserve the source's
    // permissions. A staged rclone without the executable bit is found by
    // discovery and then rejected as .not_executable, which is a confusing way
    // to fail, so the bit goes on once here — before zig-out/bin — and staging
    // and packaging carry it from there. Windows has no such bit and no
    // `install`, so there it is a plain file copy.
    const install_rclone = install_rclone: {
        if (b.graph.host.result.os.tag == .windows)
            break :install_rclone b.addInstallBinFile(rclone_archive_member, rclone_bundle.installed_name);
        const mark_executable = b.addSystemCommand(&.{ "install", "-m", "0755" });
        mark_executable.addFileArg(rclone_archive_member);
        const executable_copy = mark_executable.addOutputFileArg(rclone_bundle.installed_name);
        break :install_rclone b.addInstallBinFile(executable_copy, rclone_bundle.installed_name);
    };
    game_all_step.dependOn(&install_rclone.step);

    const stage_tool = b.addExecutable(.{
        .name = "stage-game",
        .root_module = stage_module,
    });
    stage_tool_artifact = stage_tool;

    // bk-map and bk-sprite link the engine libraries and find them, from
    // Tools/, by their loader-relative path to the game folder. A Windows
    // executable has no such path and would not start there, so on Windows
    // they stay in zig-out/bin.
    const staged_tools: []const *std.Build.Step.Compile = if (target.result.os.tag == .windows) &.{ bk_pak, bk_table, bk_image, bk_video, bk_font.tool } else &.{ bk_pak, bk_table, bk_image, bk_video, bk_font.tool, bk_map.tool, bk_sprite.tool };
    const stage_game_inputs: StageGameInputs = .{
        .tool = stage_tool,
        .game_all_step = game_all_step,
        .shaders_step = if (use_prebuilt_shaders) null else gfx_gpu_shaders_step,
        .shader_sources = shader_sources,
        .game_name = stage_game_name,
        .runtime_files = stage_runtime_files,
        .debug_files = stage_debug_files,
        .metadata_files = stage_metadata_files,
        .editors_supported = target.result.os.tag == .windows,
        .tools = b.allocator.dupe(*std.Build.Step.Compile, staged_tools) catch @panic("OOM"),
        .extra_tool_files = if (target.result.os.tag == .linux) &.{"tools/install_desktop_entry.sh"} else &.{},
    };
    const install_game_cmd = addStageGameRun(b, stage_game_inputs, stage_root);
    if (!copy_data) install_game_cmd.addArg("--link-data");
    install_game_cmd.addArg("--season-data");
    install_game_cmd.addDirectoryArg(season_data);

    const install_game_step = b.step("install-game", "Create runnable game install layout with binaries and Data");
    install_game_step.dependOn(&install_game_cmd.step);

    // D-14's measured look on the real Game: the staged bk-font writes the
    // fixture font into mods/bkfonttest of the install, the Game's own
    // main-menu captures with the shipped font, the generated one and the
    // generated one with no ink are measured against each other and against
    // the font's description (tools/zig/bk_font_game_reads_it.zig). It needs
    // a desktop and a GPU, so it is not part of `test`.
    const bk_font_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_font_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, bk_font_game_reads_module, toolchain);
    }
    const bk_font_game_reads_tests = b.addTest(.{ .root_module = bk_font_game_reads_module });
    const bk_font_game_reads_run = b.addRunArtifact(bk_font_game_reads_tests);
    bk_font_game_reads_run.setCwd(b.path("."));
    bk_font_game_reads_run.setEnvironmentVariable("BK_FONT_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    bk_font_game_reads_run.setEnvironmentVariable("BK_FONT_TOOL", rootPath(b, b.fmt("{s}/Tools/bk-font{s}", .{ stage_root, target.result.exeFileExt() })));
    bk_font_game_reads_run.has_side_effects = true;
    bk_font_game_reads_run.step.dependOn(install_game_step);
    const bk_font_game_reads_step = b.step("bk-font-game-reads-it", "Generate the fixture font into a mod with bk-font, capture the real Game's main menu with it, without it and with its ink removed, and prove from the frames that it draws the font legibly in the medium-font windows only (D-14)");
    bk_font_game_reads_step.dependOn(&bk_font_game_reads_tests.step);
    if (test_mode == .run) bk_font_game_reads_step.dependOn(&bk_font_game_reads_run.step);

    // A mod made for the original game, in a Cyrillic-named folder: the main menu's
    // BinkFile videos play and the mod's Russian label is drawn on the real Game
    // (tools/zig/mod_compat_game_reads_it.zig). Desktop and GPU, so not part of `test`.
    const mod_compat_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/mod_compat_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, mod_compat_game_reads_module, toolchain);
    }
    const mod_compat_game_reads_tests = b.addTest(.{ .root_module = mod_compat_game_reads_module });
    const mod_compat_game_reads_run = b.addRunArtifact(mod_compat_game_reads_tests);
    mod_compat_game_reads_run.setCwd(b.path("."));
    mod_compat_game_reads_run.setEnvironmentVariable("BK_MOD_COMPAT_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    mod_compat_game_reads_run.has_side_effects = true;
    mod_compat_game_reads_run.step.dependOn(install_game_step);
    const mod_compat_game_reads_step = b.step("mod-compat-game-reads-it", "Write a mod made for the original game into a Cyrillic-named folder of the install (Russian MODName and label, the main menu with the original BinkFile key) and prove on the real Game that its smoke videos play, its label is drawn and Options > Load Mod lists it");
    mod_compat_game_reads_step.dependOn(&mod_compat_game_reads_tests.step);
    if (test_mode == .run) mod_compat_game_reads_step.dependOn(&mod_compat_game_reads_run.step);

    // The Remastered option on the real Game (tools/zig/remastered_game_reads_it.zig):
    // a mission with soldiers in a house and a truck, the who-is-inside strip
    // clicked, the occupants ordered into another house, with the option off
    // (the original game) and on, and saves carried between the two modes.
    // Desktop and GPU, so not part of `test`.
    const remastered_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/remastered_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, remastered_game_module, toolchain);
    }
    const remastered_game_tests = b.addTest(.{ .root_module = remastered_game_module });
    const remastered_game_run = b.addRunArtifact(remastered_game_tests);
    remastered_game_run.setCwd(b.path("."));
    remastered_game_run.setEnvironmentVariable("BK_REMASTERED_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    remastered_game_run.has_side_effects = true;
    remastered_game_run.step.dependOn(install_game_step);
    const remastered_game_step = b.step("remastered-game-reads-it", "Drive the who-is-inside strip of a house and a truck and a change of building on the real Game with the Remastered option off (the original game) and on, and load a save written in one mode in the other");
    remastered_game_step.dependOn(&remastered_game_tests.step);
    if (test_mode == .run) remastered_game_step.dependOn(&remastered_game_run.step);

    // Orders from inside to inside on the real Game
    // (tools/zig/transfer_board_game_reads_it.zig): squads in trucks, houses and
    // an entrenchment right-clicked onto another container, Remastered on and
    // off, at step 0 and a quarter camera turn on. Desktop and GPU, so not part
    // of `test`.
    const transfer_board_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/transfer_board_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, transfer_board_module, toolchain);
    }
    const transfer_board_tests = b.addTest(.{ .root_module = transfer_board_module });
    const transfer_board_run = b.addRunArtifact(transfer_board_tests);
    transfer_board_run.setCwd(b.path("."));
    transfer_board_run.setEnvironmentVariable("BK_TRANSFER_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    transfer_board_run.has_side_effects = true;
    transfer_board_run.step.dependOn(install_game_step);
    const transfer_board_step = b.step("transfer-board-game-reads-it", "Order infantry from inside a truck, a house or an entrenchment onto another truck or house with one right click on the real Game (Remastered on, also a quarter camera turn on), prove each soldier ends inside, a full target and the squad's own truck refuse under the 2003 no cursor, and Remastered off plays as the original");
    transfer_board_step.dependOn(&transfer_board_tests.step);
    if (test_mode == .run) transfer_board_step.dependOn(&transfer_board_run.step);

    // Mission replays on the real Game (tools/zig/replay_game_reads_it.zig): a
    // mission with two sides that fight recorded with an order, played back
    // twice, every state hash equal to the recording's; and a save written mid-
    // mission loaded in two fresh processes that go on alike. Desktop and GPU,
    // so not part of `test`.
    const replay_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/replay_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, replay_game_module, toolchain);
    }
    const replay_game_tests = b.addTest(.{ .root_module = replay_game_module });
    const replay_game_run = b.addRunArtifact(replay_game_tests);
    replay_game_run.setCwd(b.path("."));
    replay_game_run.setEnvironmentVariable("BK_REPLAY_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    replay_game_run.has_side_effects = true;
    replay_game_run.step.dependOn(install_game_step);
    const replay_game_step = b.step("replay-game-reads-it", "Record a mission where two sides fight with an order and Call HQ on the real Game, play the replay back twice and prove every state hash and script call equals the recording's; then load a save written mid-mission in two fresh processes and prove they go on with identical hashes, equal to the saving run's");
    replay_game_step.dependOn(&replay_game_tests.step);
    if (test_mode == .run) replay_game_step.dependOn(&replay_game_run.step);

    // The replay input audit's trap on the real Game (tools/zig/replay_rng_audit.zig):
    // a mission with orders, Call HQ and a save, recorded and played back by a
    // debug Game with BK_RNG_AUDIT=1, must draw from the AI's random generator
    // only inside the simulation. Desktop and GPU, so not part of `test`; the
    // trap is compiled into debug builds only, so run it without --release.
    const replay_rng_audit_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/replay_rng_audit.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, replay_rng_audit_module, toolchain);
    }
    const replay_rng_audit_tests = b.addTest(.{ .root_module = replay_rng_audit_module });
    const replay_rng_audit_run = b.addRunArtifact(replay_rng_audit_tests);
    replay_rng_audit_run.setCwd(b.path("."));
    replay_rng_audit_run.setEnvironmentVariable("BK_REPLAY_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    replay_rng_audit_run.has_side_effects = true;
    replay_rng_audit_run.step.dependOn(install_game_step);
    const replay_rng_audit_step = b.step("replay-rng-audit", "Play a mission with orders, Call HQ and a save on the real debug Game, record it and play it back, and prove that neither run draws from the AI's random generator outside the simulation (BK_RNG_AUDIT names any caller that does)");
    replay_rng_audit_step.dependOn(&replay_rng_audit_tests.step);
    if (test_mode == .run) replay_rng_audit_step.dependOn(&replay_rng_audit_run.step);

    // Load transparency on the real Game (tools/zig/replay_load_transparency.zig):
    // test missions and a campaign mission, each saved mid-mission and loaded in
    // a fresh process, whose state hashes after the load must equal the saving
    // run's at every segment traced. Desktop and GPU, so not part of `test`.
    const replay_load_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/replay_load_transparency.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, replay_load_module, toolchain);
    }
    const replay_load_tests = b.addTest(.{ .root_module = replay_load_module });
    const replay_load_run = b.addRunArtifact(replay_load_tests);
    replay_load_run.setCwd(b.path("."));
    replay_load_run.setEnvironmentVariable("BK_REPLAY_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    replay_load_run.has_side_effects = true;
    replay_load_run.step.dependOn(install_game_step);
    const replay_load_step = b.step("replay-load-transparency", "Save several missions (test maps with and without a script, tanks and guns, a campaign mission) mid-mission on the real Game, load each save in a fresh process and prove every state hash after the load equals the saving run's at the same segment; BK_STATE_HASH_DETAIL names what differs first");
    replay_load_step.dependOn(&replay_load_tests.step);
    if (test_mode == .run) replay_load_step.dependOn(&replay_load_run.step);

    // The Cloud tab's Repair on the real Game (tools/zig/cloud_repair_game_reads_it.zig):
    // a profile paired against a local-filesystem remote in zig-out/local-test, its
    // sync broken to needs_resync, Repair clicked, its box cancelled and confirmed,
    // and the remote-only save measured in the profile. Desktop, so not part of `test`.
    const cloud_repair_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/cloud_repair_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, cloud_repair_game_module, toolchain);
    }
    const cloud_repair_game_tests = b.addTest(.{ .root_module = cloud_repair_game_module });
    const cloud_repair_game_run = b.addRunArtifact(cloud_repair_game_tests);
    cloud_repair_game_run.setCwd(b.path("."));
    cloud_repair_game_run.setEnvironmentVariable("BK_CLOUD_REPAIR_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    cloud_repair_game_run.has_side_effects = true;
    cloud_repair_game_run.step.dependOn(install_game_step);
    const cloud_repair_game_step = b.step("cloud-repair-game-reads-it", "On the real Game, break a paired profile's sync against a local-filesystem remote to needs_resync, click Settings > Cloud > Repair, cancel its confirmation and then confirm it, and prove the repair settles paired, a remote-only save arrives and nothing is deleted");
    cloud_repair_game_step.dependOn(&cloud_repair_game_tests.step);
    if (test_mode == .run) cloud_repair_game_step.dependOn(&cloud_repair_game_run.step);

    // The hold a live cloud sync puts on the profile, on the real Game
    // (tools/zig/cloud_gate_game_reads_it.zig): a startup sync against a
    // local-filesystem remote in zig-out/local-test, slowed by rclone's own
    // bandwidth limit, with a load asked for from the menu and from the command
    // line while it is live. Desktop and GPU, so not part of `test`.
    const cloud_gate_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/cloud_gate_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, cloud_gate_game_module, toolchain);
    }
    // The filter keeps the tests of the modules this one imports out of the run
    // (l10n_measure's own need hb-view, which the tier does not).
    const cloud_gate_game_tests = b.addTest(.{ .root_module = cloud_gate_game_module, .filters = &.{"a live startup sync holds a load"} });
    const cloud_gate_game_run = b.addRunArtifact(cloud_gate_game_tests);
    cloud_gate_game_run.setCwd(b.path("."));
    cloud_gate_game_run.setEnvironmentVariable("BK_CLOUD_GATE_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    cloud_gate_game_run.has_side_effects = true;
    cloud_gate_game_run.step.dependOn(install_game_step);
    const cloud_gate_game_step = b.step("cloud-gate-game-reads-it", "On the real Game, keep a startup sync against a local-filesystem remote live with rclone's bandwidth limit and prove that a load, asked for from the main menu or by a save on the command line, does not start while the sync is live, starts when it settles and, after the indicator's skip, starts only once the cancelled run has stopped");
    cloud_gate_game_step.dependOn(&cloud_gate_game_tests.step);
    if (test_mode == .run) cloud_gate_game_step.dependOn(&cloud_gate_game_run.step);

    // The generated building views on the real Game (M005 S04,
    // tools/zig/building_views_game_reads_it.zig): bk-views side writes them
    // into a scratch mod, side k of both families stands on map k, and each
    // shot is measured against the sprites. Desktop and GPU, so not part of `test`.
    const views_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/building_views_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, views_game_module, toolchain);
    }
    const views_game_tests = b.addTest(.{ .root_module = views_game_module, .filters = &.{"the Game draws all four sides"} });
    const views_game_run = b.addRunArtifact(views_game_tests);
    views_game_run.setCwd(b.path("."));
    views_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    views_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    views_game_run.has_side_effects = true;
    views_game_run.step.dependOn(install_game_step);
    views_game_run.step.dependOn(bk_views_step);
    views_game_run.step.dependOn(bk_sprite.install);
    const views_game_step = b.step("building-views-game-reads-it", "Make side 3 of e_ctownhouse01 and, as the Resource Editor's Generate sides does, the other sides of a modder's copy of e_frenchshed01 with bk-views side into a scratch mod, draw all eight sides on the real Game, four maps of two buildings, and measure each shot against the sprites");
    views_game_step.dependOn(&views_game_tests.step);
    if (test_mode == .run) views_game_step.dependOn(&views_game_run.step);

    // The Game camera's quarter turns (M006 S01,
    // tools/zig/camera_turn_game_reads_it.zig): bk-views side writes the turned
    // sides of two 2003 buildings into a scratch mod at their Data paths, the
    // Game presses the turn key with Remastered on and off, and each shot is
    // measured against the sprites and the turned ground. Desktop and GPU, so
    // not part of `test`.
    const turn_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, turn_game_module, toolchain);
    }
    const turn_game_tests = b.addTest(.{ .root_module = turn_game_module, .filters = &.{ "a quarter turn", "the Game camera turns" } });
    const turn_game_run = b.addRunArtifact(turn_game_tests);
    turn_game_run.setCwd(b.path("."));
    turn_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    turn_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    turn_game_run.has_side_effects = true;
    turn_game_run.step.dependOn(install_game_step);
    turn_game_run.step.dependOn(bk_views_step);
    turn_game_run.step.dependOn(bk_sprite.install);
    const turn_game_step = b.step("camera-turn-game-reads-it", "Make the turned sides of two 2003 buildings with bk-views side into a scratch mod, press the camera turn key on the real Game with Remastered on and off, and measure each building's side and place and the turned ground in the shots of all four steps");
    turn_game_step.dependOn(&turn_game_tests.step);
    if (test_mode == .run) turn_game_step.dependOn(&turn_game_run.step);

    // Full 3D props and a damaged building turned (docs/superpowers/specs/
    // 2026-10-29-full-3d-objects-design.md, tools/zig/camera_turn_full3d_game_reads_it.zig):
    // bk-views side renders every state of each from its own model into a
    // scratch mod, the Game turns the camera, and each shot is measured
    // against the rendered packs. Desktop and GPU, so not part of `test`.
    const full3d_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_full3d_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, full3d_game_module, toolchain);
    }
    const full3d_game_tests = b.addTest(.{ .root_module = full3d_game_module, .filters = &.{"the Game turns full 3D props"} });
    const full3d_game_run = b.addRunArtifact(full3d_game_tests);
    full3d_game_run.setCwd(b.path("."));
    full3d_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    full3d_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    full3d_game_run.has_side_effects = true;
    full3d_game_run.step.dependOn(install_game_step);
    full3d_game_run.step.dependOn(bk_views_step);
    full3d_game_run.step.dependOn(bk_sprite.install);
    const full3d_game_step = b.step("camera-turn-full3d-game-reads-it", "Render the turns of two props and the damaged warehouse e_wb/01 from their full 3D models with bk-views side into a scratch mod, press the camera turn key on the real Game, and measure each object's turn and place in the shots of all four steps");
    full3d_game_step.dependOn(&full3d_game_tests.step);
    if (test_mode == .run) full3d_game_step.dependOn(&full3d_game_run.step);
    // The kit review shoots the mod camera-turn-mod makes, which is declared below.
    var kit_review_run: ?*std.Build.Step.Run = null;
    const full3d_review_before = b.option([]const u8, "full3d-review-before", "A checkout whose staged Game and bk-views the camera-turn-full3d-review-* steps shoot instead of this one's (its turns made as that checkout's camera-turn-mod made them)");
    // The same file's other tests (the maintainer's hand test of
    // 2026-10-30): full 3D objects turn in place, each standing where its
    // 2003 picture stands at every step, and cast their shadows from their
    // foot under the world's sun, a building at its own facing too.
    for ([_][3][]const u8{
        .{ "camera-turn-full3d-anchor-game-reads-it", "the Game turns full 3D objects in place", "Render the turns of the barn E_WB_01, the L-shaped house A_H01_1, the house E_House02_2 and the prop Rick with bk-views side into a scratch mod, press the camera turn key on the real Game, and measure that each stands where its 2003 picture stands at all four steps" },
        .{ "camera-turn-hand-game-reads-it", "a hand model is what the Game draws at every step", "Render the turns of the hand models E_House01_1 and E_House01_3 at own facings 0 and 2, turn 0 included, with bk-views side into a scratch mod, press the camera turn key on the real Game over road3d with shadows on and off, and measure each step against that turn's pack, step 0 against the hand model and not its 2003 picture; the shots stay in zig-out/local-test/camera-turn/hand" },
        .{ "camera-turn-kit-game-reads-it", "kit views are what the Game draws at every step", "Lay the kit views of E_House01_1 (which also has a hand model), A_H07_1 at own facing 1 and the damaged warehouse E_WB_01 over their turns with bk-views side and kit into a scratch mod, press the camera turn key on the real Game over road3d, and measure each step against that turn's fixture picture at its zero cross, which the turn bk-views side drew must fail; the shots stay in zig-out/local-test/camera-turn/kit" },
        .{ "camera-turn-land-game-reads-it", "a standing cliff's land is the ground the Game has drawn", "Lay the kit views of the cliff Coast 28 (tools/zig/fixtures/bk-views/kit-objects) with bk-views kit into a scratch mod, stand it alone on road3d in the real Game with Remastered on, and measure at all four camera steps that every pixel of the land raised behind its crest (the views' twin) is the pixel of the ground alone, to the bit, that the cliff's own pixels are its picture's, and that with the terrain off the cliff shows its whole fixture picture at its zero cross; the shots stay in zig-out/local-test/camera-turn/land" },
        .{ "camera-turn-land-shadow-game-reads-it", "shadows lie on a standing cliff's land", "Stand the cliff Coast 28 by its kit views on road3d in the real Game with Remastered on, nine tanks about it, and the same tanks on the same map without it, and measure at all four camera steps that the tanks' shadows on the land raised behind its crest are the ones they cast without the cliff, on the land with the wall behind it too, and that no other shadow lies on the land" },
        .{ "camera-turn-newgame-game-reads-it", "New game keeps a mod of views alone", "Start the real Game at its main menu with a scratch mod whose mod.xml says Overlay (views alone, as the Remastered views say) and choose New game: the Game does not ask to switch to the stock game and the mod stays through the campaign list; with a mod that does not say so it asks, and the mod goes on OK, as in 2003" },
        .{ "camera-turn-kit-sun-game-reads-it", "one sun for the mission", "Lay the kit views of E_House01_1 over its turns with bk-views side and kit into a scratch mod, start the real Game with Remastered on and the sun forced to each of its four turns (BK_SUN_TURN) on a map with the house at own facing 2, and measure at all four camera steps that the house is the fixture picture of its turn under light step + sun and that its shadow is that view's fixture shadow, joined to it and cast the way the turned sun casts; the shots stay in zig-out/local-test/camera-turn/kit-sun" },
        .{ "camera-turn-sun-state-game-reads-it", "the sun's turn is the mission's", "With the kit views of E_House01_1 in a scratch mod and Remastered on, measure in the real Game that a T-34's shadow falls the same way as the house's under sun turn 1 at the camera steps, that a mission saved under sun turn 2 loads under it in a Game started with another turn forced and the house keeps that light, that taking the option off draws the step's light again, and that without Remastered a forced sun turn changes nothing; the shots stay in zig-out/local-test/camera-turn/sun-state" },
        .{ "camera-turn-sun-terrain-game-reads-it", "the ground's shade turns with the sun", "Raise a hill on road3d with the shades the Map Editor bakes for the 2003 sun, start the real Game with Remastered on and the sun forced to each of its four turns (BK_SUN_TURN), and measure in shots of the ground alone that the hill's brightest slope is the one facing that sun and the darkest the one across, and that without Remastered a forced turn changes nothing; the shots stay in zig-out/local-test/camera-turn/sun-terrain" },
        .{ "camera-turn-full3d-shadow-game-reads-it", "a full 3D object's shadow", "Render the turns of the barns E_WB_01 and E_WB_02 (at own facing 1, as in the hand test's screenshot), each turn with its shadow alone cast under the Game's sun as a vehicle's, and the prop Rick with bk-views side into a scratch mod, press the camera turn key on the real Game over road3d with shadows on, and measure that each shadow is that one, lies against its object and falls the way that sun casts" },
        // Not tiers: the frames of the review of 2026-10-31 (no checks), each
        // its own step so that one stays within a ten-minute command.
        .{ "camera-turn-full3d-review-a", "review frames a", "Shoot the first half of the review's full 3D objects alone over road3d with shadows on at all four camera steps into zig-out/local-test/camera-turn/full3d-review-<after|before>; -Dfull3d-review-before=<checkout> shoots that checkout's Game and bk-views instead" },
        .{ "camera-turn-full3d-review-b", "review frames b", "Shoot the second half of the review's full 3D objects, as camera-turn-full3d-review-a" },
        .{ "camera-turn-kit-review", "kit review frames", "Make the Remastered views mod (camera-turn-mod) and shoot four of its kit maps (nine buildings each: African, European, Russian, and the European ones damaged) in the real Game with that mod at all four camera steps, whole scene, the European map under all four turns of the sun and the others under one each, into zig-out/review/kit-views as <map>-sun<t>-step<k>.png" },
        .{ "camera-turn-full3d-review-village", "review frames village", "Shoot a European village of full 3D buildings at several facings and props over road3d with shadows on at all four camera steps, as camera-turn-full3d-review-a" },
    }) |tier| {
        const tier_tests = b.addTest(.{ .root_module = full3d_game_module, .filters = &.{tier[1]} });
        const tier_run = b.addRunArtifact(tier_tests);
        tier_run.setCwd(b.path("."));
        if (std.mem.startsWith(u8, tier[1], "review") and full3d_review_before != null) {
            tier_run.setEnvironmentVariable("BK_VIEWS_GAME", b.pathJoin(&.{ full3d_review_before.?, stage_root, stage_game_name }));
            tier_run.setEnvironmentVariable("BK_VIEWS_TOOL", b.pathJoin(&.{ full3d_review_before.?, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()}) }));
            tier_run.setEnvironmentVariable("BK_REVIEW_BEFORE", "1");
        } else {
            tier_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            tier_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
        }
        tier_run.has_side_effects = true;
        tier_run.step.dependOn(install_game_step);
        tier_run.step.dependOn(bk_views_step);
        tier_run.step.dependOn(bk_sprite.install);
        if (std.mem.eql(u8, tier[0], "camera-turn-kit-review")) kit_review_run = tier_run;
        const tier_step = b.step(tier[0], tier[2]);
        tier_step.dependOn(&tier_tests.step);
        if (test_mode == .run) tier_step.dependOn(&tier_run.step);
    }

    // The village of the maintainer's hand test (M006 S07,
    // tools/zig/camera_turn_village_game_reads_it.zig): four of Poland's
    // village houses turned by bk-views side into a scratch mod, shot at all
    // four steps in three window sizes, each house measured for its side and
    // its place. Desktop and GPU, so not part of `test`.
    const village_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_village_game_reads_it.zig"),
        .target = target,
        // The place search walks a house's box 169 times in 48 house shots.
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, village_game_module, toolchain);
    }
    const village_game_tests = b.addTest(.{ .root_module = village_game_module, .filters = &.{ "the village ring", "the village's houses", "the buildings' bars" } });
    const village_game_run = b.addRunArtifact(village_game_tests);
    village_game_run.setCwd(b.path("."));
    village_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    village_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    village_game_run.has_side_effects = true;
    village_game_run.step.dependOn(install_game_step);
    village_game_run.step.dependOn(bk_views_step);
    village_game_run.step.dependOn(bk_sprite.install);
    const village_game_step = b.step("camera-turn-village-game-reads-it", "Turn four houses of Poland's village with bk-views side into a scratch mod, press the camera turn key on the real Game in windows of 1024x768, 1280x1024 and 1920x1080, and measure each house's side and its place at all four steps, and that europe's storages' HP bars stand over their turned pictures' middles");
    village_game_step.dependOn(&village_game_tests.step);
    if (test_mode == .run) village_game_step.dependOn(&village_game_run.step);
    // The same map's ground alone at the three window sizes (S07): a half
    // turn must lay it with no offset. Its own step, so each stays under ten
    // minutes.
    const ground_game_tests = b.addTest(.{ .root_module = village_game_module, .filters = &.{"the ground stands where the turn puts it"} });
    const ground_game_run = b.addRunArtifact(ground_game_tests);
    ground_game_run.setCwd(b.path("."));
    ground_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    ground_game_run.has_side_effects = true;
    ground_game_run.step.dependOn(install_game_step);
    const ground_game_step = b.step("camera-turn-ground-game-reads-it", "Press the camera turn key on the real Game over river3d's ground alone in windows of 1024x768, 1280x1024 and 1920x1080 and measure that a half turn lays the ground with no offset");
    ground_game_step.dependOn(&ground_game_tests.step);
    if (test_mode == .run) ground_game_step.dependOn(&ground_game_run.step);
    // Poland's whole village (S07): every building's turned picture at its
    // turned map place, turned with `.` and with `,`, in two window sizes.
    const poland_game_tests = b.addTest(.{ .root_module = village_game_module, .filters = &.{"Poland's village"} });
    const poland_game_run = b.addRunArtifact(poland_game_tests);
    poland_game_run.setCwd(b.path("."));
    poland_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    poland_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    poland_game_run.has_side_effects = true;
    poland_game_run.step.dependOn(install_game_step);
    poland_game_run.step.dependOn(bk_views_step);
    poland_game_run.step.dependOn(bk_sprite.install);
    const poland_game_step = b.step("camera-turn-poland-game-reads-it", "Turn every building of Poland's village with bk-views side, lay the village on river3d as Poland holds it, turn the camera with the period and the comma key in windows of 1024x768 and 1920x1080, and find each building's picture at its map place turned");
    poland_game_step.dependOn(&poland_game_tests.step);
    if (test_mode == .run) poland_game_step.dependOn(&poland_game_run.step);

    // What the first hand test left open (M006 S08,
    // tools/zig/camera_turn_open_game_reads_it.zig): a storage placed for no
    // player loads; a building standing turned fires from its turned slots,
    // is hit on its turned sides and flashes at its windows; two players at
    // different camera steps play the same game. Desktop and GPU, so not part
    // of `test`; each its own step, under ten minutes.
    const open_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_open_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, open_game_module, toolchain);
    }
    const open_steps = [_]struct { name: []const u8, filter: []const u8, about: []const u8 }{
        .{ .name = "camera-turn-storage-game-reads-it", .filter = "a storage placed for no player", .about = "Load a map holding the barn E_WB_01, a storage, placed for no player on the real Game and find it drawn" },
        .{ .name = "camera-turn-fire-game-reads-it", .filter = "a building standing turned fires", .about = "Stand E_FrenchShed01 turned by its own facing with soldiers inside and attackers turned with it on the real Game, and hold the traced fire slots, armour sides and flashes to its 1.xml turned" },
        .{ .name = "camera-turn-multiplayer-game-reads-it", .filter = "two players at different camera steps", .about = "Run a host and a client Game on loopback, the client turning its view while they play, and hold every second of their game state equal for a minute" },
    };
    for (open_steps) |open| {
        const open_tests = b.addTest(.{ .root_module = open_game_module, .filters = &.{ open.filter, "the AI's direction convention" } });
        const open_run = b.addRunArtifact(open_tests);
        open_run.setCwd(b.path("."));
        open_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
        open_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
        open_run.has_side_effects = true;
        open_run.step.dependOn(install_game_step);
        open_run.step.dependOn(bk_views_step);
        open_run.step.dependOn(bk_sprite.install);
        const open_step = b.step(open.name, open.about);
        open_step.dependOn(&open_tests.step);
        if (test_mode == .run) open_step.dependOn(&open_run.step);
    }

    // The focus pause (tools/zig/focus_pause_game_reads_it.zig): a fight on
    // the real Game, the window unfocused for eight seconds by SDL focus
    // events the harness pushes; game time, the absolute clock and the shots
    // must stop, and the frame rate measurement must skip the pause. Desktop
    // and GPU, so not part of `test`.
    const focus_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/focus_pause_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, focus_game_module, toolchain);
    }
    const focus_game_tests = b.addTest(.{ .root_module = focus_game_module, .filters = &.{"the focus pause"} });
    const focus_game_run = b.addRunArtifact(focus_game_tests);
    focus_game_run.setCwd(b.path("."));
    focus_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    focus_game_run.has_side_effects = true;
    focus_game_run.step.dependOn(install_game_step);
    const focus_game_step = b.step("focus-pause-game-reads-it", "Unfocus the real Game for eight seconds in the middle of a fight, Remastered on and off, by SDL focus events, and measure that game time, the absolute clock and the shots stop and the frame rate measurement skips the pause");
    focus_game_step.dependOn(&focus_game_tests.step);
    if (test_mode == .run) focus_game_step.dependOn(&focus_game_run.step);

    // The files inspector with a large mod (tools/zig/mod_scan_game_reads_it.zig):
    // the real Game to its main menu without and with a mod of 20,000 loose
    // files; every inspection under 1.5 s and only its folders' files listed.
    // Desktop and GPU, so not part of `test`.
    const mod_scan_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/mod_scan_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, mod_scan_module, toolchain);
    }
    const mod_scan_tests = b.addTest(.{ .root_module = mod_scan_module, .filters = &.{"the files inspector"} });
    const mod_scan_run = b.addRunArtifact(mod_scan_tests);
    mod_scan_run.setCwd(b.path("."));
    mod_scan_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    mod_scan_run.has_side_effects = true;
    mod_scan_run.step.dependOn(install_game_step);
    const mod_scan_step = b.step("mod-scan-game-reads-it", "Start the real Game without and with a mod of 20,000 loose files and measure from its log that the files inspector stays under 1.5 s and lists only its folders' files, the mod's custom mission included");
    mod_scan_step.dependOn(&mod_scan_tests.step);
    if (test_mode == .run) mod_scan_step.dependOn(&mod_scan_run.step);

    // The fastest path (tools/zig/fastest_path_game_reads_it.zig): a march
    // round a slow field, a roads3 stripe marched by two lorries head-on, and
    // the AI's own orders on the largest shipped maps, Remastered off and on,
    // replayed and saved across the option, measured. Desktop and GPU, so not
    // part of `test`.
    const fastest_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/fastest_path_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, fastest_game_module, toolchain);
    }
    const fastest_steps = [_]struct { name: []const u8, filter: []const u8, about: []const u8 }{
        .{ .name = "fastest-path-game-reads-it", .filter = "fastest path march", .about = "March a lorry, a car, a tank and a squad round a slow field on the real Game with the 2003 finder and the fastest path (Remastered), each kind arriving no later with it, and replay and load the march across the option" },
        .{ .name = "fastest-path-passages-game-reads-it", .filter = "fastest path passages one at a time", .about = "Drive a column of lorries and tanks through two one-lane gaps, a squad standing in the first, on the real Game with the fastest path (Remastered): all arrive, one at a time in a gap, in the order they came" },
        .{ .name = "fastest-path-maps-game-reads-it", .filter = "fastest path on the largest shipped maps", .about = "Play kursk, dessau and vitebsk on the real Game with the fastest path (Remastered) and measure the AI's path requests: count, time, nodes, budget hits" },
        .{ .name = "fastest-path-roads-game-reads-it", .filter = "fastest path roads convoy", .about = "March two lorries head-on down a bent roads3 stripe on uniform grass, a tank on a parallel row, Remastered off and on: the lorries drive the stripe, stay in it through their mid-road collision's recovery, and arrive no later than the 2003 finder" },
    };
    for (fastest_steps) |fastest| {
        const fastest_tests = b.addTest(.{ .root_module = fastest_game_module, .filters = &.{fastest.filter} });
        const fastest_run = b.addRunArtifact(fastest_tests);
        fastest_run.setCwd(b.path("."));
        fastest_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
        fastest_run.has_side_effects = true;
        fastest_run.step.dependOn(install_game_step);
        const fastest_step = b.step(fastest.name, fastest.about);
        fastest_step.dependOn(&fastest_tests.step);
        if (test_mode == .run) fastest_step.dependOn(&fastest_run.step);
    }

    // The rest of the world at every camera step (M006 S03,
    // tools/zig/camera_turn_world_game_reads_it.zig): the ground of dessau and
    // road3d, the dessau scene, and objects of each kind on a ring, each shot
    // measured against the step-0 frame turned. Desktop and GPU, so not part
    // of `test`.
    const world_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_world_game_reads_it.zig"),
        .target = target,
        // The block and object scores walk every pixel of a dozen shots.
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, world_game_module, toolchain);
    }
    const world_game_tests = b.addTest(.{ .root_module = world_game_module, .filters = &.{ "a ring point", "a turned fence segment", "the ground, roads" } });
    const world_game_run = b.addRunArtifact(world_game_tests);
    world_game_run.setCwd(b.path("."));
    world_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    world_game_run.has_side_effects = true;
    world_game_run.step.dependOn(install_game_step);
    const world_game_step = b.step("camera-turn-world-game-reads-it", "Press the camera turn key on the real Game with Remastered on over dessau's and road3d's ground, the dessau scene and objects of every kind, and measure each shot against the step-0 frame turned; with it off the key changes nothing");
    world_game_step.dependOn(&world_game_tests.step);
    if (test_mode == .run) world_game_step.dependOn(&world_game_run.step);

    // Units at every camera step (M006 S04,
    // tools/zig/camera_turn_units_game_reads_it.zig): snipers, tanks and guns
    // on rings, their shadows, and the key with Remastered off. Desktop and
    // GPU, so not part of `test`.
    const units_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_units_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, units_game_module, toolchain);
    }
    const units_game_tests = b.addTest(.{ .root_module = units_game_module, .filters = &.{ "a quarter turn takes each ring", "units turn with the camera" } });
    const units_game_run = b.addRunArtifact(units_game_tests);
    units_game_run.setCwd(b.path("."));
    units_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    units_game_run.has_side_effects = true;
    units_game_run.step.dependOn(install_game_step);
    const units_game_step = b.step("camera-turn-units-game-reads-it", "Press the camera turn key on the real Game with Remastered on over snipers, tanks and guns on rings and measure each unit, its facing and its shadow where the turn puts it; with it off the key changes nothing");
    units_game_step.dependOn(&units_game_tests.step);
    if (test_mode == .run) units_game_step.dependOn(&units_game_run.step);

    // The sun fixed in the world at every camera step (M006 round 2,
    // tools/zig/camera_turn_sun_game_reads_it.zig): the shadows of a building,
    // a tank, a tree and a soldier, and the building's world-lit turns.
    // Desktop and GPU, so not part of `test`.
    const sun_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_sun_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, sun_game_module, toolchain);
    }
    const sun_game_tests = b.addTest(.{ .root_module = sun_game_module, .filters = &.{ "a quarter turn takes the ring onto itself", "the sun stays in the world", "a turned shadow reaches", "a bush's shadow under a turned light", "a fir stands on its ground point", "a container behind a winter tree" } });
    const sun_game_run = b.addRunArtifact(sun_game_tests);
    sun_game_run.setCwd(b.path("."));
    sun_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    sun_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    sun_game_run.has_side_effects = true;
    sun_game_run.step.dependOn(install_game_step);
    sun_game_run.step.dependOn(bk_views_step);
    sun_game_run.step.dependOn(bk_sprite.install);
    const sun_game_step = b.step("camera-turn-sun-game-reads-it", "Press the camera turn key on the real Game with Remastered on over a shed, a tank, a tree and a sniper and measure that each shadow turns with the ground and the shed shows its turns lit by the world's sun; with it off the key changes nothing; a tree's, a prop's, a fence's and a house's turned 2003 shadows reach their feet, the ground their objects hid at step 0 dark");
    sun_game_step.dependOn(&sun_game_tests.step);
    if (test_mode == .run) sun_game_step.dependOn(&sun_game_run.step);

    // A fence built during play at a turned camera step (the same file): its
    // cast shadow right after the build against the one a circle of turns lays.
    const fence_cast_tests = b.addTest(.{ .root_module = sun_game_module, .filters = &.{"a fence built at a turned camera step"} });
    const fence_cast_run = b.addRunArtifact(fence_cast_tests);
    fence_cast_run.setCwd(b.path("."));
    fence_cast_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    fence_cast_run.has_side_effects = true;
    fence_cast_run.step.dependOn(install_game_step);
    const fence_cast_step = b.step("camera-turn-fence-cast-game-reads-it", "Have an engineering truck's crew build a wire fence on the real Game with Remastered on while the camera stands at step 1, and measure that the shadow the fence casts right after the build is the one it casts after a full circle of turns");
    fence_cast_step.dependOn(&fence_cast_tests.step);
    if (test_mode == .run) fence_cast_step.dependOn(&fence_cast_run.step);

    // The turn preload (M006 round 2,
    // tools/zig/camera_turn_preload_game_reads_it.zig): a turn on the second
    // tutorial's map, its time and its frames against the turn drawn whole.
    // Desktop and GPU, so not part of `test`.
    const preload_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_preload_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, preload_game_module, toolchain);
    }
    const preload_game_tests = b.addTest(.{ .root_module = preload_game_module, .filters = &.{ "the trace's lines are read", "a camera turn on the second tutorial" } });
    const preload_game_run = b.addRunArtifact(preload_game_tests);
    preload_game_run.setCwd(b.path("."));
    preload_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    preload_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    preload_game_run.has_side_effects = true;
    preload_game_run.step.dependOn(install_game_step);
    preload_game_run.step.dependOn(bk_views_step);
    preload_game_run.step.dependOn(bk_sprite.install);
    const preload_game_step = b.step("camera-turn-preload-game-reads-it", "Press the camera turn keys on the real Game with Remastered on over the second tutorial's map with its buildings' turns and the relit flora, and measure each turn's frame and the frames after it, load time and memory, with the turn preload and without; the shots must be equal");
    preload_game_step.dependOn(&preload_game_tests.step);
    if (test_mode == .run) preload_game_step.dependOn(&preload_game_run.step);

    // The turn keys with a config written before they were swapped, the
    // option set on the settings screen (M006 round 2,
    // tools/zig/camera_turn_keys_game_reads_it.zig). Desktop and GPU, so not
    // part of `test`.
    const keys_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_keys_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, keys_game_module, toolchain);
    }
    const keys_game_tests = b.addTest(.{ .root_module = keys_game_module, .filters = &.{ "the config readers", "the turn keys turn the camera", "the command line's -remastered=on" } });
    const keys_game_run = b.addRunArtifact(keys_game_tests);
    keys_game_run.setCwd(b.path("."));
    keys_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    keys_game_run.has_side_effects = true;
    keys_game_run.step.dependOn(install_game_step);
    const keys_game_step = b.step("camera-turn-keys-game-reads-it", "Set Remastered on the real Game's settings screen and press the camera turn keys on the second tutorial's map with a profile whose config was written before the keys were swapped: each press turns the view a quarter, and the older binds are dropped from the config; then -remastered=on and -remastered=off on the command line: each decides its session against the profile's option, which the config keeps");
    keys_game_step.dependOn(&keys_game_tests.step);
    if (test_mode == .run) keys_game_step.dependOn(&keys_game_run.step);

    // The controls at every camera step (M006 S05,
    // tools/zig/camera_turn_control_game_reads_it.zig): picking, selection,
    // orders, scrolling, the minimap, the turn's pivot on a hill and draw
    // order. Desktop and GPU, so not part of `test`.
    const control_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_control_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, control_game_module, toolchain);
    }
    const control_game_tests = b.addTest(.{ .root_module = control_game_module, .filters = &.{ "a ring point and the screen's right", "picking, selection, orders" } });
    const control_game_run = b.addRunArtifact(control_game_tests);
    control_game_run.setCwd(b.path("."));
    control_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    control_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    control_game_run.has_side_effects = true;
    control_game_run.step.dependOn(install_game_step);
    control_game_run.step.dependOn(bk_views_step);
    // bk-views side composes the shed's turns with the bk-sprite beside it.
    control_game_run.step.dependOn(bk_sprite.install);
    const control_game_step = b.step("camera-turn-control-game-reads-it", "Press the camera turn keys on the real Game with Remastered on and measure at every step picking, clicking and framing units, an order's target, the arrow key, edge and swipe scrolling, the minimap's picture, frame and click, the turn's pivot on a hill, and draw order against the step-0 shot of the world turned");
    control_game_step.dependOn(&control_game_tests.step);
    if (test_mode == .run) control_game_step.dependOn(&control_game_run.step);

    // A repair truck ordered onto a damaged bridge at every camera step (M006
    // round 2, tools/zig/camera_turn_bridge_game_reads_it.zig). Desktop and
    // GPU, so not part of `test`.
    const bridge_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_bridge_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, bridge_game_module, toolchain);
    }
    const bridge_game_tests = b.addTest(.{ .root_module = bridge_game_module, .filters = &.{"a repair truck repairs a damaged bridge"} });
    const bridge_game_run = b.addRunArtifact(bridge_game_tests);
    bridge_game_run.setCwd(b.path("."));
    bridge_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    bridge_game_run.has_side_effects = true;
    bridge_game_run.step.dependOn(install_game_step);
    const bridge_game_step = b.step("camera-turn-bridge-game-reads-it", "Order an engineering truck onto a damaged bridge clicked where each camera step draws it on the real Game with Remastered on, and on it with Remastered off, and hold the bridge's HP to rise back to whole");
    bridge_game_step.dependOn(&bridge_game_tests.step);
    if (test_mode == .run) bridge_game_step.dependOn(&bridge_game_run.step);
    // The same file's other test (the maintainer's screenshots of
    // 2026-12-05): the first USSR mission's bridge at every camera step.
    const bridge_deck_tests = b.addTest(.{ .root_module = bridge_game_module, .filters = &.{"the first mission's bridge is whole at every camera step"} });
    const bridge_deck_run = b.addRunArtifact(bridge_deck_tests);
    bridge_deck_run.setCwd(b.path("."));
    bridge_deck_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    bridge_deck_run.has_side_effects = true;
    bridge_deck_run.step.dependOn(install_game_step);
    const bridge_deck_step = b.step("camera-turn-bridge-deck-game-reads-it", "Start the first USSR mission on the real Game with Remastered on and measure its bridge at the four camera steps and back at step 0: no ground between the deck's slabs along nine lines of it, and no shadow darker than a half-dark one; then save, load the save in a second run, turn once and hold the deck to be whole there too");
    bridge_deck_step.dependOn(&bridge_deck_tests.step);
    if (test_mode == .run) bridge_deck_step.dependOn(&bridge_deck_run.step);

    // A building the player's own tank shells over bushes shows its ruin, and
    // one shelled from beyond sight does not (review 2026-12-04,
    // tools/zig/hit_shown_game_reads_it.zig). Desktop and GPU, so not part of
    // `test`.
    const hit_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/hit_shown_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, hit_game_module, toolchain);
    }
    const hit_game_tests = b.addTest(.{ .root_module = hit_game_module, .filters = &.{"a hit the player's own unit lands on a building"} });
    const hit_game_run = b.addRunArtifact(hit_game_tests);
    hit_game_run.setCwd(b.path("."));
    hit_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    hit_game_run.has_side_effects = true;
    hit_game_run.step.dependOn(install_game_step);
    const hit_game_step = b.step("hit-shown-game-reads-it", "Order a tank of the player's on the real Game to shell a shed over two bushes that dim its sight and measure that the shed's picture changes once it is destroyed; a tank that shells it from further off than it sees leaves the picture as it was");
    hit_game_step.dependOn(&hit_game_tests.step);
    if (test_mode == .run) hit_game_step.dependOn(&hit_game_run.step);

    // The camera step in saves, replays and the multiplayer start (M006 S05,
    // tools/zig/camera_turn_state_game_reads_it.zig). Desktop and GPU, so not
    // part of `test`.
    const state_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_state_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, state_game_module, toolchain);
    }
    const state_game_tests = b.addTest(.{ .root_module = state_game_module, .filters = &.{"the camera step in saves"} });
    const state_game_run = b.addRunArtifact(state_game_tests);
    state_game_run.setCwd(b.path("."));
    state_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    state_game_run.has_side_effects = true;
    state_game_run.step.dependOn(install_game_step);
    const state_game_step = b.step("camera-turn-state-game-reads-it", "Save and load the real Game at a turned camera step and at step 0, record a replay with the view turned and play it at step 0 and turned (the units' state must not change), and check the multiplayer start step's rule on the player's anchor in each corner");
    state_game_step.dependOn(&state_game_tests.step);
    if (test_mode == .run) state_game_step.dependOn(&state_game_run.step);

    // The Map Editor turns buildings by the Game's rule (M006 S06,
    // tools/zig/camera_turn_editor_game_reads_it.zig): the installed editor
    // turns two town houses, a shed and a bench with Q and E and saves the
    // map; the Game draws them at every camera step and stands the shed turned
    // for a sniper's walk and entry. The editor install is wired in at the end
    // of build(), where install-map-editor exists. Desktop and GPU, so not
    // part of `test`.
    const editor_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_editor_game_reads_it.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, editor_game_module, toolchain);
    }
    const editor_game_tests = b.addTest(.{ .root_module = editor_game_module, .filters = &.{ "a turn of an AI point", "the Map Editor turns buildings" } });
    const editor_game_run = b.addRunArtifact(editor_game_tests);
    editor_game_run.setCwd(b.path("."));
    editor_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    editor_game_run.setEnvironmentVariable("BK_VIEWS_EDITOR", rootPath(b, b.fmt("{s}/MapEditor{s}", .{ stage_root, target.result.exeFileExt() })));
    editor_game_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    editor_game_run.has_side_effects = true;
    editor_game_run.step.dependOn(install_game_step);
    editor_game_run.step.dependOn(bk_views_step);
    const editor_game_step = b.step("camera-turn-editor-game-reads-it", "Turn two town houses, a shed and a bench with Q and E in the installed Map Editor and save the map, measure the sides the editor draws, then the real Game's at every camera step with Remastered on and off, and a sniper's walk past and into the turned shed");
    editor_game_step.dependOn(&editor_game_tests.step);
    if (test_mode == .run) editor_game_step.dependOn(&editor_game_run.step);
    // The same file's kit test (tools/blender/README.md): the Map Editor, opened
    // with a mod that holds kit views, draws them. The Game's side of it is
    // camera-turn-kit-game-reads-it.
    const editor_kit_views_tests = b.addTest(.{ .root_module = editor_game_module, .filters = &.{"the Map Editor shows kit views"} });
    const editor_kit_views_run = b.addRunArtifact(editor_kit_views_tests);
    editor_kit_views_run.setCwd(b.path("."));
    editor_kit_views_run.setEnvironmentVariable("BK_VIEWS_EDITOR", rootPath(b, b.fmt("{s}/MapEditor{s}", .{ stage_root, target.result.exeFileExt() })));
    editor_kit_views_run.setEnvironmentVariable("BK_VIEWS_TOOL", rootPath(b, b.fmt("zig-out/bin/bk-views{s}", .{target.result.exeFileExt()})));
    editor_kit_views_run.has_side_effects = true;
    editor_kit_views_run.step.dependOn(bk_views_step);
    editor_kit_views_run.step.dependOn(bk_sprite.install);
    const editor_kit_views_step = b.step("camera-turn-kit-editor-reads-it", "Lay the kit views of E_House01_1, A_H07_1 and E_WB_01 over their turns with bk-views side and kit, and the rock A_Mount_03's as its turns (kit --own-turns), into a scratch mod, open a map of them in the installed Map Editor with that mod, turn three with E, and measure that the side the editor draws of each is its kit view's fixture picture and not the turn bk-views side drew (the rock: not its 2003 picture); the shots stay in zig-out/local-test/camera-turn/kit-editor");
    editor_kit_views_step.dependOn(&editor_kit_views_tests.step);
    if (test_mode == .run) editor_kit_views_step.dependOn(&editor_kit_views_run.step);

    // The turned buildings and props as a mod, to try the camera turn by hand
    // (docs/superpowers/specs/2026-10-26-camera-turn-design.md): the turns the
    // full3d-<region> runs make (full3d-mod) and the relit flora and props, in
    // zig-out/remastered/mods/remastered_views/data, where a Game run with
    // BK_MODS_ROOT=zig-out/remastered/mods -mod=remastered_views finds each turn
    // by its variant's Data path. Not the install's mods folder, which is the
    // player's and is packaged. The language mods are copied beside it (below,
    // after install-language-mods), as that run sees no other mods folder.
    // install-all makes it too; every run is cached, so a pull that changed
    // none of their inputs draws nothing again.
    const turn_mod_files = b.addWriteFiles();
    const turn_mod_xml = turn_mod_files.add("mod.xml", "<?xml version=\"1.0\"?>\r\n<base>\r\n\t<MODName>Remastered views</MODName>\r\n\t<MODVersion>1.0</MODVersion>\r\n\t<Overlay>1</Overlay>\r\n</base>\r\n");
    const turn_mod_step = b.step("camera-turn-mod", "Make the turned buildings and props of every full3d-<region> step and the relit flora and props, and install them as the mod zig-out/remastered/mods/remastered_views, to try the Remastered camera turn by hand");
    turn_mod_step.dependOn(&b.addInstallFile(turn_mod_xml, "remastered/mods/remastered_views/data/mod.xml").step);
    turn_mod_step.dependOn(full3d_mod_step);
    if (kit_review_run) |review| review.step.dependOn(turn_mod_step);
    // Maps to look at the kit views by hand (tools/blender/README.md): every building of
    // tools/zig/fixtures/bk-views/kit-views in the index's order, nine a map on the flat road3d, as
    // maps/kit_views_<nn>.xml of the mod (intact) and kit_views_<nn>_damaged.xml (HP 0.3, the damaged
    // state). `zig build run-remastered -- kit_views_01.xml` plays the first. A sparse checkout
    // without Data/objects.xml or Data/Maps (the CI jobs that build no game) makes no maps: this
    // runs while the graph is evaluated, for every step, so a missing file must not stop it.
    kit_maps: {
        const kit_index_path = "tools/zig/fixtures/bk-views/kit-views/index.json";
        const read = struct {
            fn f(owner: *std.Build, path: []const u8) ?[]const u8 {
                return owner.root.root_dir.handle.readFileAlloc(owner.graph.io, path, owner.allocator, .limited(16 * 1024 * 1024)) catch |err| switch (err) {
                    error.FileNotFound => null,
                    else => std.debug.panic("{s}: {s}", .{ path, @errorName(err) }),
                };
            }
        }.f;
        const kit_index = std.json.parseFromSliceLeaky([]const struct { path: []const u8 }, b.allocator, read(b, kit_index_path) orelse break :kit_maps, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
        const objects_xml = read(b, "Data/objects.xml") orelse break :kit_maps;
        const road = read(b, "Data/Maps/road3d.xml") orelse break :kit_maps;
        // Named only once all three are there: the configuration fails on a file it is told to watch and cannot find.
        for ([_][]const u8{ kit_index_path, "Data/objects.xml", "Data/Maps/road3d.xml" }) |tracked| b.dependOnFileContents(b.path(tracked));
        const hole = "<Objects/>";
        const at = std.mem.indexOf(u8, road, hole) orelse @panic("Data/Maps/road3d.xml has no <Objects/>");
        // road3d's middle and the grid's pitch in AI units (multiples of 4: a whole pixel on the screen).
        const middle = 724;
        const pitch = 420;
        const per_map = 9;
        var first: usize = 0;
        while (first < kit_index.len) : (first += per_map) {
            for ([_][2][]const u8{ .{ "", "1" }, .{ "_damaged", "0.3" } }) |kind| {
                var map: std.ArrayList(u8) = .empty;
                map.appendSlice(b.allocator, road[0..at]) catch @panic("OOM");
                map.appendSlice(b.allocator, "<Objects>") catch @panic("OOM");
                for (kit_index[first..@min(first + per_map, kit_index.len)], 0..) |entry, i| {
                    // The building's objects.xml name: the item whose path is its Data folder.
                    const folder = b.allocator.dupe(u8, entry.path) catch @panic("OOM");
                    std.mem.replaceScalar(u8, folder, '/', '\\');
                    const wanted = b.fmt("<path>buildings\\{s}</path>", .{folder});
                    var found: ?usize = null;
                    var pos: usize = 0;
                    while (std.mem.indexOfPos(u8, objects_xml, pos, "<path>")) |open| : (pos = open + 1) {
                        if (open + wanted.len <= objects_xml.len and std.ascii.eqlIgnoreCase(objects_xml[open..][0..wanted.len], wanted)) {
                            found = open;
                            break;
                        }
                    }
                    const item = std.mem.lastIndexOf(u8, objects_xml[0 .. found orelse std.debug.panic("{s}: Data/objects.xml names no building at {s}", .{ kit_index_path, entry.path })], "<name>").?;
                    const name = objects_xml[item + "<name>".len .. std.mem.indexOfPos(u8, objects_xml, item, "</name>").?];
                    const x = middle + (@as(i32, @intCast(i % 3)) - 1) * pitch;
                    const y = middle + (@as(i32, @intCast(i / 3)) - 1) * pitch;
                    // Player 2 is road3d's neutral one (the Map Editor's Check Map refuses -1).
                    map.appendSlice(b.allocator, b.fmt("<item Direction=\"0\" Player=\"2\" ScriptID=\"-1\" HP=\"{s}\" FrameIndex=\"-1\"><Name>{s}</Name>" ++
                        "<Position x=\"{d}\" y=\"{d}\" z=\"0\"/><Link LinkID=\"{d}\" Intention=\"0\" LinkWith=\"0\"/></item>", .{ kind[1], name, x, y, i + 1 })) catch @panic("OOM");
                }
                map.appendSlice(b.allocator, "</Objects>") catch @panic("OOM");
                map.appendSlice(b.allocator, road[at + hole.len ..]) catch @panic("OOM");
                const file = b.fmt("kit_views_{d:0>2}{s}.xml", .{ first / per_map + 1, kind[0] });
                turn_mod_step.dependOn(&b.addInstallFile(turn_mod_files.add(b.fmt("maps/{s}", .{file}), map.items), b.fmt("remastered/mods/remastered_views/data/maps/{s}", .{file})).step);
            }
        }
    }
    // Flora and props lit by the sun fixed in the world at each camera step
    // (M006 round 2, bk-views relight): <pack>_l<k> beside each object's
    // 2003 packs, at its Data path. Cached as the full3d runs are: into the
    // run's cache folder, with the folders it read in its dep file.
    const relight_step = b.step("objects-relight", "Relight every flora and prop picture with bk-views relight for camera steps 1 to 3 under the sun fixed in the world, into zig-out/remastered/Objects (the props' turns are the full3d-<region> steps')");
    // bk-views-fast, as the full3d runs: bk-views is also copied beside ResourceEditor in the
    // staged game, and Zig named that copy as the run's input at times, which install-game
    // rewrites, so the cache missed.
    for ([_][]const u8{ "Flora", "SimpleObjects" }) |group| {
        const relight = b.addRunArtifact(bk_views_fast);
        relight.setCwd(b.path("."));
        setUserRootsForTest(relight, "bk-views-user");
        relight.addArgs(&.{ "relight", b.fmt("Data/Objects/{s}", .{group}) });
        const relit = relight.addOutputDirectoryArg(group);
        _ = relight.addPrefixedDepFileOutputArg("--deps=", "deps.d");
        relight.addFileInput(b.path(b.fmt("zig-out/bin/bk-sprite{s}", .{target.result.exeFileExt()})));
        relight.step.dependOn(bk_sprite.install);
        addPathDir(relight, rootPath(b, "zig-out/bin"));
        relight.expectExitCode(0);
        relight_step.dependOn(&b.addInstallDirectory(.{ .source_dir = relit, .install_dir = .prefix, .install_subdir = b.fmt("remastered/Objects/{s}", .{group}) }).step);
        turn_mod_step.dependOn(&b.addInstallDirectory(.{ .source_dir = relit, .install_dir = .prefix, .install_subdir = b.fmt("remastered/mods/remastered_views/data/objects/{s}", .{group}) }).step);
    }

    // 03-08 Task 1's fixture mod (tools/zig/fixtures/editor_mod/EditorTestMod),
    // for the engine-tier test's TestModsListSetAndClear and the host-check's
    // -mod=EditorTestMod run below - never a dependency of install-map-editor
    // or any package step (the fixture is not AchtungPanzer2 and is tracked,
    // but it is still not part of what ships). It is staged in a scratch mods
    // folder the runs name with BK_MODS_ROOT (setFixtureModsRoot), not in the
    // install's mods: that folder is the player's, and the Game's Load Mod list
    // showed the fixture there.
    const install_fixture_mod = b.addInstallDirectory(.{
        .source_dir = b.path("tools/zig/fixtures/editor_mod/EditorTestMod"),
        .install_dir = .{ .custom = fixture_mods_root["zig-out/".len..] },
        .install_subdir = "EditorTestMod",
    });

    // R045/R046: every C++ module in the staged layout allocates through BkMemory.
    // The audit reads the PE import tables of what install-game (and, if they were
    // installed, the editors) put in the layout; it does not install the editors
    // itself. Off Windows it reports "not run" and succeeds.
    const bk_audit_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_memory_import_audit.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const bk_audit = b.addExecutable(.{ .name = "bk-memory-import-audit", .root_module = bk_audit_module });
    const bk_audit_run_step = b.addRunArtifact(bk_audit);
    bk_audit_run = bk_audit_run_step;
    drainBkMemoryAuditPending(bk_audit_run_step);
    bk_audit_run_step.setCwd(b.path("."));
    bk_audit_run_step.addArgs(&.{ "--os", @tagName(target.result.os.tag), "--dir", stage_root });
    if (target.result.os.tag == .windows) {
        // The shipped set, by name: a stale file left in the layout by an earlier
        // build must not decide the result. The editors are optional because the
        // caller may not have installed them; their imports are audited when they
        // are there.
        for (stage_runtime_files) |name| bk_audit_run_step.addArgs(&.{ "--module", name });
        bk_audit_run_step.addArgs(&.{ "--optional", "MapEditor.exe", "--optional", "ResourceEditor.exe" });
    }
    bk_audit_run_step.step.dependOn(install_game_step);
    const bk_audit_step = b.step("bk-memory-import-audit", "Fail if a staged C++ module binds a CRT operator new/delete or lacks the BkMemory.dll import");
    bk_audit_step.dependOn(&bk_audit_run_step.step);
    const bk_audit_tests = b.addTest(.{ .root_module = bk_audit_module });
    const bk_audit_tests_run = b.addRunArtifact(bk_audit_tests);
    const bk_audit_test_step = b.step("test-bk-memory-import-audit", "Unit-test the PE import-table audit on in-memory images");
    bk_audit_test_step.dependOn(&bk_audit_tests.step);
    if (test_mode == .run) bk_audit_test_step.dependOn(&bk_audit_tests_run.step);

    // D083: the Zig hosts and libraries allocate through the one BkMemory
    // allocator. The audit fails with file:line for any DebugAllocator,
    // smp_allocator, page_allocator or c_allocator left in their sources, and
    // its own unit test proves a planted line is reported.
    const zig_audit_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/zig_allocator_audit.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const zig_audit = b.addExecutable(.{ .name = "zig-allocator-audit", .root_module = zig_audit_module });
    const zig_audit_run = b.addRunArtifact(zig_audit);
    zig_audit_run.setCwd(b.path("."));
    zig_audit_run.addArgs(&.{ "Sources/editor", "Sources/src/StreamIOZig", "Sources/src/GFXGPU", "Sources/src/CloudSync" });
    // Reads the source tree, which is not a declared input of the step.
    zig_audit_run.has_side_effects = true;
    const zig_audit_step = b.step("zig-allocator-audit", "Fail with file:line if a Zig host or library source names DebugAllocator, smp_allocator, page_allocator or c_allocator");
    zig_audit_step.dependOn(&zig_audit_run.step);
    const zig_audit_tests = b.addTest(.{ .root_module = zig_audit_module });
    const zig_audit_tests_run = b.addRunArtifact(zig_audit_tests);
    const zig_audit_test_step = b.step("test-zig-allocator-audit", "Unit-test the Zig allocator audit on in-memory sources");
    zig_audit_test_step.dependOn(&zig_audit_tests.step);
    if (test_mode == .run) {
        zig_audit_test_step.dependOn(&zig_audit_tests_run.step);
        zig_audit_test_step.dependOn(&zig_audit_run.step);
    }

    // After install-game, whose step it depends on: the tier's executable is
    // staged into the layout that step creates.
    addEditorBridgeTest(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode, &install_fixture_mod.step);
    // S04 T01: the resource bridge's smoke tier (test-resource-bridge). Reuses
    // the same engine static libraries addEditorBridgeTest links, and is staged
    // into the same install directory so NPlatform::Paths derives the right
    // roots. The step compiles unconditionally and runs only in test_mode==.run.
    addResourceBridge(b, target, optimize, toolchain, addResourceComparatorLib(b, target, optimize, toolchain, sdl_dynamic_dep.path("include")), editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode, .{
        .exe_name = "resource-bridge-test",
        .source = "Sources/src/EditorBridge/resource_bridge_test.cpp",
        .step_name = "test-resource-bridge",
        .step_description = "Drive the resource bridge through the engine: every fixture, geometry, export, references and the preview captures",
    });
    // M001 S17 (D053): a third-party mod's game data through import and export, hosted the same way.
    // -Dmod-root names the mod's data folder; without one only the tracked mini-mod runs.
    addResourceBridge(b, target, optimize, toolchain, addResourceComparatorLib(b, target, optimize, toolchain, sdl_dynamic_dep.path("include")), editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode, .{
        .exe_name = "resource-mod-roundtrip-test",
        .source = "tools/zig/resource_mod_roundtrip_test.cpp",
        .step_name = "test-resource-mod-roundtrip",
        .step_description = "Import every resource of a third-party mod (-Dmod-root or BK_MOD_ROOT), export it again and compare field by field; always runs the tracked mini-mod first",
        .mod_root = b.option([]const u8, "mod-root", "test-resource-mod-roundtrip: the third-party mod's data folder (exported as BK_MOD_ROOT)"),
        .mod_roundtrip = true,
    });
    // S03 T06: the D-11 comparator, hosted the same way; test-resource-model aggregates it.
    addResourceModelComparatorTest(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode);
    addResourceModelAggregateStep(b);
    addResourcesAllAggregateStep(b);
    // The editor's platforms: macOS on Apple Silicon and Intel, Linux x64 and
    // Windows x64 (MSVC); everywhere else there is no MapEditor.
    const map_editor_platform = (target.result.os.tag == .macos and (target.result.cpu.arch == .aarch64 or target.result.cpu.arch == .x86_64)) or
        (target.result.os.tag == .linux and target.result.cpu.arch == .x86_64) or
        (target.result.os.tag == .windows and target.result.cpu.arch == .x86_64 and target.result.abi == .msvc);
    // Captured (rather than discarded, as before) so the package steps below
    // can stage this exact build of MapEditor beside Game (D-08); null on
    // every other platform, where there is no MapEditor to package.
    const map_editor: ?MapEditorBuild = if (map_editor_platform) addMapEditor(b, target, optimize, toolchain, editor_imgui_dll_crt_module, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode, &install_fixture_mod.step) else null;
    const map_editor_exe: ?*std.Build.Step.Compile = if (map_editor) |built| built.exe else null;
    // M001 S05: ResourceEditor, on exactly MapEditor's platforms and staged
    // beside it; the package steps below stage this exact binary too.
    const resource_editor_exe: ?*std.Build.Step.Compile = if (map_editor_platform) addResourceEditor(b, target, optimize, toolchain, editor_imgui_dll_crt_module, addResourceComparatorLib(b, target, optimize, toolchain, sdl_dynamic_dep.path("include")), editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, &.{ bk_views, bk_sprite.tool }, test_mode) else null;
    // Phase 7: ELK, on the editors' platforms and installed beside them, but
    // with no engine (D-01); the package steps do not stage it yet.
    if (map_editor_platform) addElk(b, target, optimize, toolchain, editor_imgui_dll_crt_module, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode);
    addRandomMissionsTest(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode, random_missions_sweep, random_missions_repeat);
    addRmgDeterminismTest(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode);
    addComposerRoundtripTest(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode);
    addPreviewSceneSpike(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main, lualib, zlib, platform_runtime, sdl_dynamic, sdl_dynamic_dep.path("include"), stage_root, install_game_step, test_mode);

    // Backwards-compatible alias for the older command used in project scripts.
    const game_install_step = b.step("game-install", "Create runnable game install layout with binaries and Data");
    game_install_step.dependOn(install_game_step);

    // Drives the shipped console bridge through the engine's own IConsoleBuffer
    // signature. It carries wchar_t, the Zig core stores UTF-16, and the vtable
    // slots match either way, so only an actual round trip catches a width
    // mismatch at that boundary.
    const console_bridge_test_module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, console_bridge_test_module, optimize);
    if (platform != .windows_x64) {
        console_bridge_test_module.link_libc = true;
        // Linux compiles against the native libstdc++ headers (addProjectIncludePaths) and links
        // its soname; Zig's libc++ beside them is two standard libraries in one translation unit.
        if (build_support.isLinux(platform)) linkCxxRuntime(console_bridge_test_module, target) else console_bridge_test_module.link_libcpp = true;
    }
    console_bridge_test_module.addCSourceFile(.{
        .file = b.path("tools/zig/console_bridge_test.cpp"),
        .flags = cppflagsForOptimize(optimize),
    });
    addProjectIncludePaths(b, console_bridge_test_module);
    addMsvcIncludePaths(b, console_bridge_test_module, toolchain);
    addMsvcLibraryPaths(b, console_bridge_test_module, toolchain);
    const console_bridge_test = b.addExecutable(.{
        .name = "console-bridge-test",
        .root_module = console_bridge_test_module,
    });
    console_bridge_test.subsystem = .console;
    if (platform == .windows_x64) console_bridge_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const console_bridge_run = b.addRunArtifact(console_bridge_test);
    // The bridge dlopens its Zig core next to itself, so point at the staged
    // copy rather than the cache artefact, which sits alone.
    console_bridge_run.setCwd(b.path(stage_root));
    console_bridge_run.addArg(switch (target.result.os.tag) {
        .windows => "StreamIOOptionsAbi.dll",
        .macos => "./libStreamIOOptionsAbi.dylib",
        else => "./libStreamIOOptionsAbi.so",
    });
    // The bridge falls back to a bare dlopen of its core, so the loader needs
    // the staged directory on its search path.
    console_bridge_run.setEnvironmentVariable(switch (target.result.os.tag) {
        .macos => "DYLD_LIBRARY_PATH",
        .windows => "PATH",
        else => "LD_LIBRARY_PATH",
    }, rootPath(b, stage_root));
    console_bridge_run.step.dependOn(install_game_step);
    // The terrain is built at integer screen coordinates and then scaled by
    // width/1024 against height/768, which is not a whole number on most
    // windows. Scaled vertices have to land on whole pixels or a point sampled
    // tile edge reads its neighbour out of the tileset.
    const scene_scale_module = b.createModule(.{ .target = target, .optimize = .debug });
    if (platform != .windows_x64) {
        scene_scale_module.link_libc = true;
        scene_scale_module.link_libcpp = true;
    }
    scene_scale_module.addCSourceFile(.{
        .file = b.path("tools/zig/scene_screen_scale_test.cpp"),
        .flags = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"},
    });
    // Its own Globals.h (every option at its default) comes before the engine's headers.
    scene_scale_module.addIncludePath(b.path("tools/zig/scene_scale_test"));
    scene_scale_module.addIncludePath(b.path("Sources/src"));
    addMsvcIncludePaths(b, scene_scale_module, toolchain);
    addMsvcLibraryPaths(b, scene_scale_module, toolchain);
    linkMsvcRuntime(scene_scale_module, .debug);
    const scene_scale_test = b.addExecutable(.{ .name = "scene-screen-scale-test", .root_module = scene_scale_module });
    scene_scale_test.subsystem = .console;
    if (platform == .windows_x64) scene_scale_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const scene_scale_run = b.addRunArtifact(scene_scale_test);
    // The noise texture is addressed in world tile units; neighbouring map
    // tiles must get adjacent coordinates or the pattern jumps at the seam.
    const noise_seam_module = b.createModule(.{ .target = target, .optimize = .debug });
    if (platform != .windows_x64) {
        noise_seam_module.link_libc = true;
        noise_seam_module.link_libcpp = true;
    }
    noise_seam_module.addCSourceFile(.{
        .file = b.path("tools/zig/terrain_noise_seam_test.cpp"),
        .flags = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, noise_seam_module, toolchain);
    addMsvcLibraryPaths(b, noise_seam_module, toolchain);
    linkMsvcRuntime(noise_seam_module, .debug);
    const noise_seam_test = b.addExecutable(.{ .name = "terrain-noise-seam-test", .root_module = noise_seam_module });
    noise_seam_test.subsystem = .console;
    if (platform == .windows_x64) noise_seam_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const noise_seam_run = b.addRunArtifact(noise_seam_test);
    // A layout's text shadow is a second draw of the same glyph. It reads as a
    // shadow only under light text; under dark text it doubles the letters.
    const text_shadow_module = b.createModule(.{ .target = target, .optimize = .debug });
    if (platform != .windows_x64) {
        text_shadow_module.link_libc = true;
        text_shadow_module.link_libcpp = true;
    }
    text_shadow_module.addCSourceFile(.{
        .file = b.path("tools/zig/ui_text_shadow_test.cpp"),
        .flags = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, text_shadow_module, toolchain);
    addMsvcLibraryPaths(b, text_shadow_module, toolchain);
    linkMsvcRuntime(text_shadow_module, .debug);
    const text_shadow_test = b.addExecutable(.{ .name = "ui-text-shadow-test", .root_module = text_shadow_module });
    text_shadow_test.subsystem = .console;
    if (platform == .windows_x64) text_shadow_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const text_shadow_run = b.addRunArtifact(text_shadow_test);
    const text_shadow_step = b.step("test-ui-text-shadow", "Check a text shadow is drawn only where it reads as a shadow");
    text_shadow_step.dependOn(&text_shadow_test.step);
    if (test_mode == .run) text_shadow_step.dependOn(&text_shadow_run.step);

    // The GPU text wrap breaks CJK text that has no spaces, with kinsoku. The
    // test drives the wrap template with a fixed-width font.
    const text_wrap_module = b.createModule(.{ .target = target, .optimize = .debug });
    if (platform != .windows_x64) {
        text_wrap_module.link_libc = true;
        text_wrap_module.link_libcpp = true;
    }
    text_wrap_module.addCSourceFile(.{
        .file = b.path("tools/zig/gfx_text_wrap_test.cpp"),
        .flags = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, text_wrap_module, toolchain);
    addMsvcLibraryPaths(b, text_wrap_module, toolchain);
    linkMsvcRuntime(text_wrap_module, .debug);
    const text_wrap_test = b.addExecutable(.{ .name = "gfx-text-wrap-test", .root_module = text_wrap_module });
    text_wrap_test.subsystem = .console;
    if (platform == .windows_x64) text_wrap_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const text_wrap_run = b.addRunArtifact(text_wrap_test);
    const text_wrap_step = b.step("test-gfx-text-wrap", "Check CJK text wraps between characters with kinsoku and Latin text wraps as before");
    text_wrap_step.dependOn(&text_wrap_test.step);
    if (test_mode == .run) text_wrap_step.dependOn(&text_wrap_run.step);

    // Which text a key shows under a gameplay mod and a language mod: the language's translation
    // where the mod kept the base game's English, the mod's own text where it changed it, and the
    // translation of the same English under another key for a text only the mod has.
    const text_precedence_module = b.createModule(.{ .target = target, .optimize = .debug });
    if (platform != .windows_x64) {
        text_precedence_module.link_libc = true;
        text_precedence_module.link_libcpp = true;
    }
    text_precedence_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/text_precedence_test.cpp", "Sources/src/Main/TextPrecedence.cpp" },
        .flags = if (platform == .windows_x64) cppflagsForOptimize(.debug) else &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, text_precedence_module, toolchain);
    addMsvcLibraryPaths(b, text_precedence_module, toolchain);
    linkMsvcRuntime(text_precedence_module, .debug);
    const text_precedence_test = b.addExecutable(.{ .name = "text-precedence-test", .root_module = text_precedence_module });
    text_precedence_test.subsystem = .console;
    if (platform == .windows_x64) text_precedence_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const text_precedence_run = b.addRunArtifact(text_precedence_test);
    const text_precedence_step = b.step("test-text-precedence", "Check a gameplay mod's unchanged English shows the language's translation, its changed texts stay its own");
    text_precedence_step.dependOn(&text_precedence_test.step);
    if (test_mode == .run) text_precedence_step.dependOn(&text_precedence_run.step);

    const noise_seam_step = b.step("test-terrain-noise", "Check terrain noise coordinates are continuous across patches");
    noise_seam_step.dependOn(&noise_seam_test.step);
    if (test_mode == .run) noise_seam_step.dependOn(&noise_seam_run.step);

    const scene_scale_step = b.step("test-scene-scale", "Check scaled terrain vertices land on whole pixels");
    scene_scale_step.dependOn(&scene_scale_test.step);
    if (test_mode == .run) scene_scale_step.dependOn(&scene_scale_run.step);

    const console_bridge_test_step = b.step("test-console-bridge", "Round-trip a wide string through the console bridge");
    console_bridge_test_step.dependOn(&console_bridge_test.step);
    if (test_mode == .run) console_bridge_test_step.dependOn(&console_bridge_run.step);

    const run_game_cmd = b.addSystemCommand(&.{stage_game_name});
    run_game_cmd.setCwd(b.path(stage_root));
    run_game_cmd.step.dependOn(install_game_step);
    run_game_cmd.addPassthruArgs();

    const run_step = b.step("run", "Build, install, and run Game.exe from install layout");
    run_step.dependOn(install_game_step);
    run_step.dependOn(&run_game_cmd.step);

    const verify_x64_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_x64_runtime.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const verify_x64_tool = b.addExecutable(.{
        .name = "verify-x64-runtime",
        .root_module = verify_x64_module,
    });
    const verify_x64_cmd = b.addRunArtifact(verify_x64_tool);
    verify_x64_cmd.addArg(stage_root);
    verify_x64_cmd.step.dependOn(install_game_step);
    const verify_x64_step = b.step("verify-x64-runtime", "Validate the staged Windows x64 runtime");
    verify_x64_step.dependOn(&verify_x64_cmd.step);

    const endurance_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_gfxgpu_endurance.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const endurance_tool = b.addExecutable(.{
        .name = "verify-gfxgpu-endurance",
        .root_module = endurance_module,
    });
    const endurance_cmd = b.addRunArtifact(endurance_tool);
    endurance_cmd.addArg(stage_root);
    endurance_cmd.step.dependOn(install_game_step);
    const endurance_step = b.step("verify-gfxgpu-endurance", "Run SDL GPU resize, restart, and endurance validation");
    endurance_step.dependOn(&endurance_cmd.step);

    // The tree the zip is built from. It was `<stage_root>/game`, which on a
    // case-insensitive filesystem is the staged `Game` executable sitting in
    // that same directory, so every macOS package run died in stage-game with
    // `NotDir` before it copied a byte. `package` collides with nothing the
    // layout stages, and the name says what the directory is for.
    const package_stage_root = b.fmt("{s}/package", .{stage_root});
    const stage_package_game_cmd = addStageGameRun(b, stage_game_inputs, package_stage_root);
    stage_package_game_cmd.addArg("--season-data");
    stage_package_game_cmd.addDirectoryArg(season_data);
    // D-08: the game package carries MapEditor beside Game on the editor's two
    // platforms. addFileArg (not a hand-built path string) both resolves the
    // exact binary this build produced and makes this Run step depend on it,
    // so `zig build package-game` always packages a freshly built MapEditor.
    if (map_editor_exe) |editor_exe| {
        stage_package_game_cmd.addArg("--map-editor");
        stage_package_game_cmd.addFileArg(editor_exe.getEmittedBin());
    }
    if (resource_editor_exe) |editor_exe| {
        stage_package_game_cmd.addArg("--resource-editor");
        stage_package_game_cmd.addFileArg(editor_exe.getEmittedBin());
    }

    const package_tool = b.addExecutable(.{
        .name = "package",
        .root_module = package_module,
    });
    const package_tool_run = b.addRunArtifact(package_tool);
    package_tool_run.addArg(package_stage_root);
    package_tool_run.addArg(b.fmt("{s}/Blitzkrieg-game.zip", .{package_root}));
    package_tool_run.step.dependOn(&stage_package_game_cmd.step);

    const package_game_step = b.step("package-game", "Create game-only installation zip package");
    package_game_step.dependOn(game_all_step);
    if (!use_prebuilt_shaders) package_game_step.dependOn(gfx_gpu_shaders_step);
    package_game_step.dependOn(&stage_package_game_cmd.step);
    package_game_step.dependOn(&package_tool_run.step);

    const stage_package_game_editors_cmd = addStageGameRun(b, stage_game_inputs, package_stage_root);
    stage_package_game_editors_cmd.addArg("--include-editors");
    stage_package_game_editors_cmd.addArg("--editors-only");
    // Same reasoning as package-game above: this run reuses package_stage_root
    // (already staged by stage_package_game_cmd, MapEditor included), but the
    // flag and its file dependency are added here too so this step's own graph
    // also depends on the exact MapEditor build, not only on the earlier step
    // having run at some point.
    if (map_editor_exe) |editor_exe| {
        stage_package_game_editors_cmd.addArg("--map-editor");
        stage_package_game_editors_cmd.addFileArg(editor_exe.getEmittedBin());
    }
    if (resource_editor_exe) |editor_exe| {
        stage_package_game_editors_cmd.addArg("--resource-editor");
        stage_package_game_editors_cmd.addFileArg(editor_exe.getEmittedBin());
    }
    stage_package_game_editors_cmd.step.dependOn(&package_tool_run.step);

    const package_tool_editors = b.addRunArtifact(package_tool);
    package_tool_editors.step.dependOn(&stage_package_game_editors_cmd.step);
    package_tool_editors.addArg(package_stage_root);
    package_tool_editors.addArg(b.fmt("{s}/Blitzkrieg-game-with-editors.zip", .{package_root}));

    const package_game_editors_step = b.step("package-game-editors", "Create installation zip package with editor tools");
    package_game_editors_step.dependOn(game_all_step);
    package_game_editors_step.dependOn(&package_tool_editors.step);

    const package_step = b.step("package", "Create both game-only and with-editors installation zip packages");
    package_step.dependOn(runtime_platform_audit_step);
    package_step.dependOn(package_game_step);
    package_step.dependOn(package_game_editors_step);

    const abi_test_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addIncludePath(b.path("Sources/src/Blitz64"));
    abi_test_module.addCSourceFiles(.{
        .files = &.{"tools/zig/blitz64_abi_test.cpp"},
        .flags = &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, abi_test_module, toolchain);
    addMsvcLibraryPaths(b, abi_test_module, toolchain);
    abi_test_module.linkLibrary(blitz64);
    linkMsvcRuntime(abi_test_module, optimize);
    const abi_test = b.addExecutable(.{
        .name = "blitz64-abi-test",
        .root_module = abi_test_module,
    });
    if (target.result.os.tag == .windows) {
        abi_test.subsystem = .console;
        abi_test.entry = .{ .symbol_name = "main" };
    }
    const run_abi_test = b.addRunArtifact(abi_test);
    const abi_test_step = b.step("blitz64-abi-test", "Run the Blitz64 C++ ABI smoke test");
    abi_test_step.dependOn(&run_abi_test.step);

    const blitz64_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/Blitz64/blitz64.zig"),
        .target = target,
        .optimize = optimize,
    });
    const blitz64_unit_tests = b.addTest(.{
        .root_module = blitz64_test_module,
    });
    const run_blitz64_unit_tests = b.addRunArtifact(blitz64_unit_tests);
    const streamio_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/StreamIOZig/streamio.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    linkBkMemoryAllocator(b, streamio_test_module, false);
    const streamio_unit_tests = b.addTest(.{ .root_module = streamio_test_module });
    const run_streamio_unit_tests = b.addRunArtifact(streamio_unit_tests);
    const test_streamio_step = b.step("test-streamio", "Run Zig StreamIO unit tests");
    test_streamio_step.dependOn(&streamio_unit_tests.step);
    if (test_mode == .run) test_streamio_step.dependOn(&run_streamio_unit_tests.step);
    const cloudsync_rc_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/rc_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_rc_unit_tests = b.addTest(.{ .root_module = cloudsync_rc_test_module });
    const run_cloudsync_rc_unit_tests = b.addRunArtifact(cloudsync_rc_unit_tests);
    const test_cloudsync_rc_step = b.step("test-cloudsync-rc", "Run Zig CloudSync rc client unit tests");
    test_cloudsync_rc_step.dependOn(&cloudsync_rc_unit_tests.step);
    if (test_mode == .run) test_cloudsync_rc_step.dependOn(&run_cloudsync_rc_unit_tests.step);
    const cloudsync_daemon_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/daemon_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_daemon_unit_tests = b.addTest(.{ .root_module = cloudsync_daemon_test_module });
    const run_cloudsync_daemon_unit_tests = b.addRunArtifact(cloudsync_daemon_unit_tests);
    const test_cloudsync_daemon_step = b.step("test-cloudsync-daemon", "Run Zig CloudSync rclone discovery unit tests");
    test_cloudsync_daemon_step.dependOn(&cloudsync_daemon_unit_tests.step);
    if (test_mode == .run) test_cloudsync_daemon_step.dependOn(&run_cloudsync_daemon_unit_tests.step);
    const cloudsync_plan_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/plan_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_plan_unit_tests = b.addTest(.{ .root_module = cloudsync_plan_test_module });
    const run_cloudsync_plan_unit_tests = b.addRunArtifact(cloudsync_plan_unit_tests);
    const test_cloudsync_plan_step = b.step("test-cloudsync-plan", "Run Zig CloudSync sync planning unit tests");
    test_cloudsync_plan_step.dependOn(&cloudsync_plan_unit_tests.step);
    if (test_mode == .run) test_cloudsync_plan_step.dependOn(&run_cloudsync_plan_unit_tests.step);
    const cloudsync_engine_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/engine_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_engine_unit_tests = b.addTest(.{ .root_module = cloudsync_engine_test_module });
    const run_cloudsync_engine_unit_tests = b.addRunArtifact(cloudsync_engine_unit_tests);
    const test_cloudsync_engine_step = b.step("test-cloudsync-engine", "Run Zig CloudSync sync engine tests");
    test_cloudsync_engine_step.dependOn(&cloudsync_engine_unit_tests.step);
    if (test_mode == .run) test_cloudsync_engine_step.dependOn(&run_cloudsync_engine_unit_tests.step);
    const cloudsync_creds_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/creds_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_creds_unit_tests = b.addTest(.{ .root_module = cloudsync_creds_test_module });
    const run_cloudsync_creds_unit_tests = b.addRunArtifact(cloudsync_creds_unit_tests);
    const test_cloudsync_creds_step = b.step("test-cloudsync-creds", "Run Zig CloudSync credentials tests");
    test_cloudsync_creds_step.dependOn(&cloudsync_creds_unit_tests.step);
    if (test_mode == .run) test_cloudsync_creds_step.dependOn(&run_cloudsync_creds_unit_tests.step);
    const cloudsync_backend_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/backend_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_backend_unit_tests = b.addTest(.{ .root_module = cloudsync_backend_test_module });
    const run_cloudsync_backend_unit_tests = b.addRunArtifact(cloudsync_backend_unit_tests);
    const test_cloudsync_backend_step = b.step("test-cloudsync-backend", "Run Zig CloudSync backend integration tests");
    test_cloudsync_backend_step.dependOn(&cloudsync_backend_unit_tests.step);
    if (test_mode == .run) test_cloudsync_backend_step.dependOn(&run_cloudsync_backend_unit_tests.step);
    const cloudsync_backup_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/backup_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_backup_unit_tests = b.addTest(.{ .root_module = cloudsync_backup_test_module });
    const run_cloudsync_backup_unit_tests = b.addRunArtifact(cloudsync_backup_unit_tests);
    const test_cloudsync_backup_step = b.step("test-cloudsync-backup", "Run Zig CloudSync config backup tests");
    test_cloudsync_backup_step.dependOn(&cloudsync_backup_unit_tests.step);
    if (test_mode == .run) test_cloudsync_backup_step.dependOn(&run_cloudsync_backup_unit_tests.step);
    // The catalogue tests read a committed snapshot of one rclone version's
    // `config/providers` reply rather than a live daemon, so they stay offline;
    // the fixture reaches `@embedFile` as an anonymous import because it lives
    // outside the module's own directory.
    const cloudsync_catalogue_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/catalogue_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    cloudsync_catalogue_test_module.addAnonymousImport("config_providers_fixture", .{
        .root_source_file = b.path("tools/zig/fixtures/config_providers.json"),
    });
    const cloudsync_catalogue_unit_tests = b.addTest(.{ .root_module = cloudsync_catalogue_test_module });
    const run_cloudsync_catalogue_unit_tests = b.addRunArtifact(cloudsync_catalogue_unit_tests);
    const test_cloudsync_catalogue_step = b.step("test-cloudsync-catalogue", "Run Zig CloudSync provider catalogue tests");
    test_cloudsync_catalogue_step.dependOn(&cloudsync_catalogue_unit_tests.step);
    if (test_mode == .run) test_cloudsync_catalogue_step.dependOn(&run_cloudsync_catalogue_unit_tests.step);
    // The form model derives widgets from the same committed snapshot the
    // catalogue tests read, so its fixture arrives the same way.
    const cloudsync_form_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/form_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    cloudsync_form_test_module.addAnonymousImport("config_providers_fixture", .{
        .root_source_file = b.path("tools/zig/fixtures/config_providers.json"),
    });
    const cloudsync_form_unit_tests = b.addTest(.{ .root_module = cloudsync_form_test_module });
    const run_cloudsync_form_unit_tests = b.addRunArtifact(cloudsync_form_unit_tests);
    const test_cloudsync_form_step = b.step("test-cloudsync-form", "Run Zig CloudSync form model tests");
    test_cloudsync_form_step.dependOn(&cloudsync_form_unit_tests.step);
    if (test_mode == .run) test_cloudsync_form_step.dependOn(&run_cloudsync_form_unit_tests.step);
    const cloudsync_worker_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/worker_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_worker_unit_tests = b.addTest(.{ .root_module = cloudsync_worker_test_module });
    const run_cloudsync_worker_unit_tests = b.addRunArtifact(cloudsync_worker_unit_tests);
    const test_cloudsync_worker_step = b.step("test-cloudsync-worker", "Run Zig CloudSync worker thread tests");
    test_cloudsync_worker_step.dependOn(&cloudsync_worker_unit_tests.step);
    if (test_mode == .run) test_cloudsync_worker_step.dependOn(&run_cloudsync_worker_unit_tests.step);
    const cloudsync_oauth_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/oauth_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const cloudsync_oauth_unit_tests = b.addTest(.{ .root_module = cloudsync_oauth_test_module });
    const run_cloudsync_oauth_unit_tests = b.addRunArtifact(cloudsync_oauth_unit_tests);
    const test_cloudsync_oauth_step = b.step("test-cloudsync-oauth", "Run Zig CloudSync config state machine tests");
    test_cloudsync_oauth_step.dependOn(&cloudsync_oauth_unit_tests.step);
    if (test_mode == .run) test_cloudsync_oauth_step.dependOn(&run_cloudsync_oauth_unit_tests.step);
    // The live cases start their own `rclone serve webdav` and `rclone rcd` on scratch folders,
    // so all they need is an rclone binary: BK_TEST_RCLONE, else the first one on PATH, and they
    // return early when there is none (CI). On Linux PATH often holds the distribution's rclone
    // (1.68 on the maintainer's machine), older than the 1.75 the game ships and finds beside
    // itself first; its bisync and error texts differ from what the cases pin, and three engine
    // cases, the backend cycle and the worker's auth_failed case failed against it. Linux runs
    // them against the bundled binary instead.
    if (target.result.os.tag == .linux) {
        const live_rclone_runs = [_]*std.Build.Step.Run{
            run_cloudsync_daemon_unit_tests,
            run_cloudsync_engine_unit_tests,
            run_cloudsync_backend_unit_tests,
            run_cloudsync_backup_unit_tests,
            run_cloudsync_worker_unit_tests,
            run_cloudsync_oauth_unit_tests,
        };
        for (live_rclone_runs) |run| {
            run.setEnvironmentVariable("BK_TEST_RCLONE", rootPath(b, b.fmt("zig-out/bin/{s}", .{rclone_bundle.installed_name})));
            run.step.dependOn(&install_rclone.step);
        }
    }
    // The C ABI is proven from both sides in one step: the zig tests below
    // cover the discovery cache and its threading contract, and the C++ smoke
    // consumer links the real shared library and calls every export, which is
    // the only thing that can catch an export that compiles but is not
    // reachable from C++ (a missing .def entry, above all).
    const cloudsync_abi_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/cloudsync.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    linkBkMemoryAllocator(b, cloudsync_abi_test_module, false);
    const cloudsync_abi_unit_tests = b.addTest(.{ .root_module = cloudsync_abi_test_module });
    const run_cloudsync_abi_unit_tests = b.addRunArtifact(cloudsync_abi_unit_tests);
    const cloudsync_abi_consumer_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    cloudsync_abi_consumer_module.addCSourceFiles(.{
        .files = &.{"tools/zig/cloudsync_abi_test.cpp"},
        // Deliberately C-runtime only: pulling MSVC's STL objects (locale,
        // iostreams, <thread>) into this consumer starts a RuntimeLibrary
        // fight with the mixed link line that the game itself never has to
        // win. The consumer proves the ABI, not the STL.
        .flags = &.{"-std=c++17"},
    });
    // <cstdio> and <cstring> are C++ headers all the same; Linux takes them from the native
    // libstdc++ the engine uses, with the soname and libc beside it.
    if (target.result.os.tag == .linux) {
        addLinuxCxxIncludePaths(b, cloudsync_abi_consumer_module);
        linkCxxRuntime(cloudsync_abi_consumer_module, target);
    }
    addMsvcIncludePaths(b, cloudsync_abi_consumer_module, toolchain);
    addMsvcLibraryPaths(b, cloudsync_abi_consumer_module, toolchain);
    cloudsync_abi_consumer_module.linkLibrary(cloudsync);
    // Calls bk_mem_report itself, before exit: see the comment at its declaration.
    cloudsync_abi_consumer_module.linkLibrary(bk_memory_artifact.?);
    linkMsvcRuntime(cloudsync_abi_consumer_module, optimize);
    applyLoaderPath(target, cloudsync_abi_consumer_module);
    const cloudsync_abi_consumer = b.addExecutable(.{
        .name = "cloudsync-abi-test",
        .root_module = cloudsync_abi_consumer_module,
    });
    if (target.result.os.tag == .windows) {
        cloudsync_abi_consumer.subsystem = .console;
        cloudsync_abi_consumer.entry = .{ .symbol_name = "main" };
    }
    const run_cloudsync_abi_consumer = b.addRunArtifact(cloudsync_abi_consumer);
    const test_cloudsync_abi_step = b.step("test-cloudsync-abi", "Run the CloudSync C ABI tests and C++ smoke consumer");
    test_cloudsync_abi_step.dependOn(&cloudsync_abi_unit_tests.step);
    test_cloudsync_abi_step.dependOn(&cloudsync_abi_consumer.step);
    if (test_mode == .run) {
        test_cloudsync_abi_step.dependOn(&run_cloudsync_abi_unit_tests.step);
        test_cloudsync_abi_step.dependOn(&run_cloudsync_abi_consumer.step);
    }
    // The facade loads the library at runtime, so unlike the ABI consumer it
    // links nothing: the two run modes prove the degraded path (no library
    // anywhere near the working directory) and the live path (cwd holding
    // the freshly built artifact).
    const cloudsync_facade_test_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    cloudsync_facade_test_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/cloudsync_facade_test.cpp", "Sources/src/Main/CloudSyncFacade.cpp", "Sources/src/Platform/CloudSyncLoader.cpp" },
        .flags = &.{"-std=c++17"},
    });
    addMsvcIncludePaths(b, cloudsync_facade_test_module, toolchain);
    addMsvcLibraryPaths(b, cloudsync_facade_test_module, toolchain);
    // CloudSyncFacade.cpp allocates its strings through bk_mem_*.
    linkEngineCxxRuntimeFlags(b, cloudsync_facade_test_module, optimize, &.{});
    applyLoaderPath(target, cloudsync_facade_test_module);
    const cloudsync_facade_test = b.addExecutable(.{
        .name = "cloudsync-facade-test",
        .root_module = cloudsync_facade_test_module,
    });
    if (target.result.os.tag == .windows) {
        cloudsync_facade_test.subsystem = .console;
        // The CRT's own entry: the facade allocates through BkMemory now, and the allocator and the
        // operator new copy expect an initialised C runtime (entry `main` faulted at startup).
        cloudsync_facade_test.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    auditBkMemoryImports(cloudsync_facade_test);
    // The mode still travels by env, which keeps the two run steps identical but for it.
    const run_facade_absent = b.addRunArtifact(cloudsync_facade_test);
    run_facade_absent.setEnvironmentVariable("BK_FACADE_MODE", "absent");
    const run_facade_present = b.addRunArtifact(cloudsync_facade_test);
    run_facade_present.setEnvironmentVariable("BK_FACADE_MODE", "present");
    run_facade_present.setCwd(cloudsync.getEmittedBin().dirname());
    // The build's PATH entry for BkMemory.dll is relative to the build root and the cwd above is
    // elsewhere, so the loader would not find it: give the run the installed copy by absolute path.
    addPathDir(run_facade_present, rootPath(b, "zig-out/bin"));
    // The Linux and macOS loaders find the installed libBkMemory only through their library path from
    // there: the test's own rpath entry is relative to the build root, which this cwd is not.
    if (target.result.os.tag == .linux) run_facade_present.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    if (target.result.os.tag == .macos) run_facade_present.setEnvironmentVariable("DYLD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    run_facade_present.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const test_cloudsync_facade_step = b.step("test-cloudsync-facade", "Run the CloudSync C++ facade tests");
    test_cloudsync_facade_step.dependOn(&cloudsync_facade_test.step);
    if (test_mode == .run) {
        test_cloudsync_facade_step.dependOn(&run_facade_absent.step);
        test_cloudsync_facade_step.dependOn(&run_facade_present.step);
    }
    const streamio_platform_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/streamio_platform_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "streamio", .module = streamio_test_module }},
    });
    const streamio_platform_tests = b.addTest(.{ .root_module = streamio_platform_module });
    const run_streamio_platform_tests = b.addRunArtifact(streamio_platform_tests);
    const streamio_platform_step = b.step("test-platform-files", "Run portable StreamIO host filesystem tests");
    streamio_platform_step.dependOn(&streamio_platform_tests.step);
    if (test_mode == .run) streamio_platform_step.dependOn(&run_streamio_platform_tests.step);

    const file_utils_module = b.createModule(.{ .target = target, .optimize = .debug });
    file_utils_module.addIncludePath(b.path("Sources/src"));
    file_utils_module.addIncludePath(b.path("Sources/src/Misc"));
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, file_utils_module, toolchain);
        addMsvcLibraryPaths(b, file_utils_module, toolchain);
        linkMsvcRuntime(file_utils_module, .debug);
    } else {
        // FileUtils.cpp is C++ (std::filesystem), so the host build needs the
        // C++ runtime as well; without it the target never compiled off Windows.
        file_utils_module.link_libc = true;
        file_utils_module.link_libcpp = true;
    }
    file_utils_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/platform_file_utils_test.cpp", "Sources/src/Misc/FileUtils.cpp" },
        .flags = if (platform == .windows_x64) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"},
    });
    const file_utils_test = b.addExecutable(.{ .name = "platform-file-utils-test", .root_module = file_utils_module });
    file_utils_test.subsystem = .console;
    if (platform == .windows_x64) file_utils_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const file_utils_run = b.addRunArtifact(file_utils_test);
    const file_utils_step = b.step("test-file-utils", "Run portable legacy file utility tests");
    file_utils_step.dependOn(&file_utils_test.step);
    if (test_mode == .run) file_utils_step.dependOn(&file_utils_run.step);

    // Cyrillic and CJK profile, folder and file names through NFile, the UTF-8
    // path helpers and the profile directories. Meant for Windows above all,
    // where the narrow file calls read UTF-8 in the ANSI code page.
    const unicode_paths_module = b.createModule(.{ .target = target, .optimize = .debug });
    unicode_paths_module.addIncludePath(b.path("Sources/src"));
    unicode_paths_module.addIncludePath(b.path("Sources/src/Misc"));
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, unicode_paths_module, toolchain);
        addMsvcLibraryPaths(b, unicode_paths_module, toolchain);
        linkMsvcRuntime(unicode_paths_module, .debug);
    } else {
        unicode_paths_module.link_libc = true;
        unicode_paths_module.link_libcpp = true;
    }
    unicode_paths_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/unicode_paths_test.cpp", "Sources/src/Misc/FileUtils.cpp", "Sources/src/Platform/Paths.cpp" },
        .flags = if (platform == .windows_x64) &(cppflags_debug.* ++ .{ "-std=c++17", "-DBLITZKRIEG_PATHS_TEST" }) else &.{ "-std=c++17", "-DBLITZKRIEG_PATHS_TEST" },
    });
    const unicode_paths_test = b.addExecutable(.{ .name = "unicode-paths-test", .root_module = unicode_paths_module });
    unicode_paths_test.subsystem = .console;
    if (platform == .windows_x64) unicode_paths_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const unicode_paths_run = b.addRunArtifact(unicode_paths_test);
    const unicode_paths_step = b.step("test-unicode-paths", "Run Cyrillic and CJK file, folder and profile name tests");
    unicode_paths_step.dependOn(&unicode_paths_test.step);
    if (test_mode == .run) unicode_paths_step.dependOn(&unicode_paths_run.step);

    const paths_module = b.createModule(.{ .target = target, .optimize = .debug });
    paths_module.addIncludePath(b.path("Sources/src"));
    paths_module.addCSourceFiles(.{
        .files = &.{ "tools/zig/platform_paths_test.cpp", "Sources/src/Platform/Paths.cpp" },
        .flags = if (platform == .windows_x64) &(cppflags_debug.* ++ .{ "-std=c++17", "-DBLITZKRIEG_PATHS_TEST" }) else &.{ "-std=c++17", "-DBLITZKRIEG_PATHS_TEST" },
    });
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, paths_module, toolchain);
        addMsvcLibraryPaths(b, paths_module, toolchain);
        linkMsvcRuntime(paths_module, .debug);
    } else {
        paths_module.link_libc = true;
        // Paths.h includes <string> and Paths.cpp uses <filesystem>, so this
        // needs the C++ standard library. Without it the step never compiled
        // and the writable-root assertions had never once run.
        paths_module.link_libcpp = true;
    }
    const paths_test = b.addExecutable(.{ .name = "platform-paths-test", .root_module = paths_module });
    paths_test.subsystem = .console;
    if (platform == .windows_x64) paths_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const paths_run = b.addRunArtifact(paths_test);
    const paths_step = b.step("test-platform-paths", "Run portable data and writable root tests");
    paths_step.dependOn(&paths_test.step);
    if (test_mode == .run) paths_step.dependOn(&paths_run.step);

    // The mods folders of a game folder holding both "mods" and "Mods" (StreamIO/ModsPaths.h).
    const mods_paths_module = b.createModule(.{ .target = target, .optimize = .debug });
    mods_paths_module.addIncludePath(b.path("Sources/src"));
    mods_paths_module.addCSourceFiles(.{
        .files = &.{"tools/zig/mods_paths_test.cpp"},
        .flags = if (platform == .windows_x64) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"},
    });
    if (platform == .windows_x64) {
        addMsvcIncludePaths(b, mods_paths_module, toolchain);
        addMsvcLibraryPaths(b, mods_paths_module, toolchain);
        linkMsvcRuntime(mods_paths_module, .debug);
    } else {
        mods_paths_module.link_libc = true;
        mods_paths_module.link_libcpp = true;
    }
    const mods_paths_test = b.addExecutable(.{ .name = "mods-paths-test", .root_module = mods_paths_module });
    mods_paths_test.subsystem = .console;
    if (platform == .windows_x64) mods_paths_test.entry = .{ .symbol_name = "mainCRTStartup" };
    const mods_paths_run = b.addRunArtifact(mods_paths_test);
    const mods_paths_step = b.step("test-mods-paths", "Run the mods folder lookup tests: every case variant of mods is one mods folder");
    mods_paths_step.dependOn(&mods_paths_test.step);
    if (test_mode == .run) mods_paths_step.dependOn(&mods_paths_run.step);
    const gfx_gpu_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/GFXGPU/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "sdl3", .module = sdl3 }},
    });
    linkBkMemoryAllocator(b, gfx_gpu_test_module, false);
    const gfx_gpu_unit_tests = b.addTest(.{ .root_module = gfx_gpu_test_module });
    const run_gfx_gpu_unit_tests = b.addRunArtifact(gfx_gpu_unit_tests);
    const gfx_gpu_test_step = b.step("test-gfxgpu-core", "Run the Zig GPU renderer core tests");
    gfx_gpu_test_step.dependOn(&run_gfx_gpu_unit_tests.step);
    const gfx_gpu_compat_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/GFXGPU/compatibility_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "gfxgpu", .module = gfx_gpu_test_module }},
    });
    const gfx_gpu_compat_tests = b.addTest(.{ .root_module = gfx_gpu_compat_module });
    const run_gfx_gpu_compat_tests = b.addRunArtifact(gfx_gpu_compat_tests);
    const gfx_gpu_compat_step = b.step("test-gfxgpu-compatibility", "Run the Phase 8 compatibility matrix");
    gfx_gpu_compat_step.dependOn(&run_gfx_gpu_compat_tests.step);
    const test_gfxgpu_step = b.step("test-gfxgpu", "Run the GfxGpu core, C ABI, and SDL smoke tests");
    test_gfxgpu_step.dependOn(gfx_gpu_test_step);
    test_gfxgpu_step.dependOn(gfx_gpu_abi_test_step);
    test_gfxgpu_step.dependOn(gfx_gpu_smoke_step);
    const test_step = b.step("test", "Run Zig unit tests and the Blitz64 ABI smoke test");
    test_step.dependOn(wheel_scroll_step);
    test_step.dependOn(remastered_step);
    test_step.dependOn(sun_turn_step);
    test_step.dependOn(replay_core_step);
    // The editor kit tier: reusable editor plumbing (files, shipped, autosave,
    // history stack primitive, settings primitive, host, crt, imgui wrapper,
    // BK_EDITOR_AUTO schedule driver, pictures-cache, testlaunch) without any
    // engine-bridge dependency. T01 scaffolds the module; later S02 tasks move
    // submodules in. The kit must not import editor_core; editor_core imports
    // the kit so core submodules can be re-pointed at the kit later without a
    // second build.zig edit.
    const editor_kit_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/kit/root.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "sdl3", .module = sdl3 },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
            .{ .name = "bridge_c", .module = editorBridgeC(b, target, .debug, toolchain) },
            .{ .name = "l10n_languages", .module = b.createModule(.{ .root_source_file = b.path("tools/zig/l10n_languages.zig"), .target = target, .optimize = .debug }) },
        },
    });
    // bridge.h: the engine's C ABI; kit/host.zig imports its translation so any editor
    // on the kit (ResourceEditor, future tier editors) shares one wrapper.
    editor_kit_module.addIncludePath(b.path("Sources/src/EditorBridge"));
    // kit/fonts.zig and kit/l10n.zig reach the HarfBuzz font loader in imgui_backend.cpp, which needs the C++ runtime.
    if (!build_support.usesMsvc(platform)) linkCxxRuntime(editor_kit_module, target);
    // kit/l10n.zig keeps its tables on the process's one heap, so the exit report sees them.
    linkBkMemoryAllocator(b, editor_kit_module, false);
    // The test tiers build for the requested target. Only an MSVC target needs
    // the Visual Studio library paths (Zig's own libc supplies the runtime, and
    // naming vcruntimed too fails to link); MinGW has everything built in.
    // The core tiers import the kit, so the same applies to them below.
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, editor_kit_module, toolchain);
    }
    const editor_kit_tests = b.addTest(.{ .root_module = editor_kit_module });
    const editor_kit_tests_run = b.addRunArtifact(editor_kit_tests);
    // app_identity's tests read the desktop-entry script, the Game's source and Data/icon.bmp.
    editor_kit_tests_run.setCwd(b.path("."));
    const editor_kit_step = b.step("test-editor-kit", "Run the editor kit tests (reusable editor plumbing shared by the Zig editors)");
    editor_kit_step.dependOn(&editor_kit_tests.step);
    if (test_mode == .run) editor_kit_step.dependOn(&editor_kit_tests_run.step);
    test_step.dependOn(editor_kit_step);
    // The editor core tier: plain Zig against the fake bridge, so it runs on
    // every target, the MinGW job included.
    const editor_core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/core/root.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "editor_kit", .module = editor_kit_module }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, editor_core_module, toolchain);
    }
    const editor_core_tests = b.addTest(.{ .root_module = editor_core_module });
    const editor_core_tests_run = b.addRunArtifact(editor_core_tests);
    const editor_core_step = b.step("test-editor-core", "Run the Map Editor core tests against the fake bridge");
    editor_core_step.dependOn(&editor_core_tests.step);
    if (test_mode == .run) editor_core_step.dependOn(&editor_core_tests_run.step);
    test_step.dependOn(editor_core_step);
    // The resource editor core tier (S04 T03): plain Zig against the fake
    // resource bridge, so it builds on every target including
    // x86_64-windows-gnu where the engine C++ does not. Mirrors the map core's
    // addEditorCore wiring so Resource and Map stay symmetric on the Zig side.
    const resource_core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/resource_core/root.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "editor_kit", .module = editor_kit_module }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, resource_core_module, toolchain);
    }
    const resource_core_tests = b.addTest(.{ .root_module = resource_core_module });
    const resource_core_tests_run = b.addRunArtifact(resource_core_tests);
    const resource_core_step = b.step("test-resource-core", "Run the Resource Editor core tests against the fake resource bridge");
    resource_core_step.dependOn(&resource_core_tests.step);
    if (test_mode == .run) resource_core_step.dependOn(&resource_core_tests_run.step);
    test_step.dependOn(resource_core_step);
    // The ELK core tier (Phase 7, D-02): std-only Zig, no kit, no engine, so
    // it runs on every target. It reads the database through the engine's
    // own std-only XML reader and runs from the repository root, because its
    // byte-identity tests read the tracked Data/ELK and Data/AmericanELK and
    // write their scratch copies under zig-out/local-test/elk.
    const elk_xml_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/StreamIOZig/xml.zig"),
        .target = target,
        .optimize = .debug,
    });
    // The imports read .pak and .upd files with the engine's own zip reader
    // (D-08), std-only like the XML reader.
    const elk_zip_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/StreamIOZig/zip.zig"),
        .target = target,
        .optimize = .debug,
    });
    const elk_core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/elk/core/root.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "xml", .module = elk_xml_module },
            .{ .name = "zip", .module = elk_zip_module },
        },
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, elk_core_module, toolchain);
    }
    const elk_core_tests = b.addTest(.{ .root_module = elk_core_module });
    const elk_core_tests_run = b.addRunArtifact(elk_core_tests);
    elk_core_tests_run.setCwd(b.path("."));
    const elk_core_step = b.step("test-elk-core", "Run the ELK core tests (text database, codec, elk.xml, imports, pak export by filter too, spreadsheets, progress and Cancel) against the tracked Data/ELK");
    elk_core_step.dependOn(&elk_core_tests.step);
    if (test_mode == .run) elk_core_step.dependOn(&elk_core_tests_run.step);
    test_step.dependOn(elk_core_step);
    // The ELK app's pure parts (session model, elk.cfg, spell check): plain
    // Zig over the core and the kit's settings helpers, no SDL, ImGui or
    // window, so it runs everywhere the core tier does, from the repository
    // root for the same tracked Data/ELK. The spell check's tests run the
    // vendored Hunspell itself on the tracked test dictionary.
    const elk_app_logic_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/elk/app/logic.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "elk_core", .module = elk_core_module },
            .{ .name = "editor_kit", .module = editor_kit_module },
        },
    });
    elk_app_logic_module.linkLibrary(addHunspell(b, target, .debug, toolchain, .static));
    // The help text embedded in ELK (D-02): its own module, since the
    // Markdown lives in Sources/editor/elk/help, outside the app's folder.
    const elk_help_module = b.createModule(.{ .root_source_file = b.path("Sources/editor/elk/help/help.zig"), .target = target, .optimize = .debug });
    const elk_help_tests = b.addTest(.{ .root_module = elk_help_module });
    const elk_help_tests_run = b.addRunArtifact(elk_help_tests);
    addMsvcLibraryPaths(b, elk_app_logic_module, toolchain);
    if (target.result.abi == .msvc) elk_app_logic_module.link_libc = true else linkMsvcRuntime(elk_app_logic_module, .debug);
    const elk_app_logic_tests = b.addTest(.{ .root_module = elk_app_logic_module });
    const elk_app_logic_tests_run = b.addRunArtifact(elk_app_logic_tests);
    elk_app_logic_tests_run.setCwd(b.path("."));
    const elk_app_logic_step = b.step("test-elk-app", "Run the ELK app's pure logic tests (session model and save points, elk.cfg, the embedded help) against the tracked Data/ELK");
    elk_app_logic_step.dependOn(&elk_app_logic_tests.step);
    if (test_mode == .run) elk_app_logic_step.dependOn(&elk_app_logic_tests_run.step);
    elk_app_logic_step.dependOn(&elk_help_tests.step);
    if (test_mode == .run) elk_app_logic_step.dependOn(&elk_help_tests_run.step);
    test_step.dependOn(elk_app_logic_step);
    // E-06 on the real Game: the tracked Data/ELK exported to mods/ELKTest of
    // the install, the Game's own main-menu capture before and after a marker
    // translation of one label, and the frames measured
    // (tools/zig/elk_game_reads_it.zig); and E-11, the Game's Language option
    // switched to that mod and back on the real settings screen. It needs a
    // desktop and a GPU, so it is not part of `test`.
    const elk_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/elk_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "elk", .module = elk_core_module }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, elk_game_reads_module, toolchain);
    }
    const elk_game_reads_tests = b.addTest(.{ .root_module = elk_game_reads_module });
    const elk_game_reads_run = b.addRunArtifact(elk_game_reads_tests);
    elk_game_reads_run.setCwd(b.path("."));
    elk_game_reads_run.setEnvironmentVariable("BK_ELK_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    elk_game_reads_run.has_side_effects = true;
    elk_game_reads_run.step.dependOn(install_game_step);
    const elk_game_reads_step = b.step("elk-game-reads-it", "Export the tracked Data/ELK to mods/ELKTest, capture the real Game's main menu before and after a marker translation of one label and prove from the frames that it shows the marker there (E-06); then switch the Game's Language option to the mod and back on its settings screen and across a restart, measured the same way (E-11)");
    elk_game_reads_step.dependOn(&elk_game_reads_tests.step);
    if (test_mode == .run) elk_game_reads_step.dependOn(&elk_game_reads_run.step);
    // The language mods (M002 D060; texts only since M004 S05): the nine lang-* mods of the install,
    // built by ELK's pak export from Localization/ and the tracked Data/ELK, plain Unicode and no fonts
    // (tools/zig/language_mods.zig).
    const language_mods_bk_text = bkTextModule(b, target, optimize, toolchain);
    const language_mods_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/language_mods.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "elk", .module = elk_core_module }, .{ .name = "zip", .module = elk_zip_module }, .{ .name = "bk_text", .module = language_mods_bk_text }, .{ .name = "l10n_wrap", .module = language_mods_bk_text.import_table.get("l10n_wrap").? } },
    });
    // bk_text links the engine's C++ runtime and HarfBuzz into this module graph.
    const language_mods_tests = b.addTest(.{ .root_module = language_mods_module });
    const language_mods_run = b.addRunArtifact(language_mods_tests);
    language_mods_run.setCwd(b.path("."));
    language_mods_run.setEnvironmentVariable("BK_LM_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    // The run step does not pass the caller's environment on, so the subset options are build options
    // that export the variables the test reads: -Dlm-langs limits the codes, -Dlm-overlays reads the
    // overlays from another root, and -Dlm-allow-missing is the one switch that lets a missing overlay
    // be skipped instead of failing (D091).
    if (b.option([]const u8, "lm-langs", "language-mods: comma separated language codes to build (BK_LM_LANGS); default all")) |codes| language_mods_run.setEnvironmentVariable("BK_LM_LANGS", codes);
    if (b.option([]const u8, "lm-overlays", "language-mods: overlay root to read instead of Localization/game (BK_LM_OVERLAYS)")) |root| language_mods_run.setEnvironmentVariable("BK_LM_OVERLAYS", root);
    if (b.option(bool, "lm-allow-missing", "language-mods: skip a language whose overlay is missing instead of failing (BK_LM_ALLOW_MISSING=1)") orelse false) language_mods_run.setEnvironmentVariable("BK_LM_ALLOW_MISSING", "1");
    language_mods_run.has_side_effects = true;
    language_mods_run.step.dependOn(install_game_step);
    const language_mods_step = b.step("language-mods", "Build the nine language mods (texts only: plain Unicode, no fonts, no Private Use Area; bk_text draws them) from the Localization overlays through ELK's pak export and install them into the game's mods folder; BK_LM_LANGS limits it to some codes (M002 D060)");
    language_mods_step.dependOn(&language_mods_tests.step);
    if (test_mode == .run) language_mods_step.dependOn(&language_mods_run.step);
    // The install form of the same run (D087): `language-mods` only runs under test_mode == .run and
    // install-game does not depend on it, so a fresh install gets its mods/lang-<code>/ from this step,
    // in every test mode.
    const install_language_mods_step = b.step("install-language-mods", "Write the nine language mods into the game installation's mods folder (fresh-install step; M002 D087)");
    install_language_mods_step.dependOn(&language_mods_run.step);
    // The hand run of camera-turn-mod names zig-out/remastered/mods with BK_MODS_ROOT, which is
    // then the only mods folder: without copies of the language mods beside remastered_views,
    // Options > Language offered only Default there.
    for ([_][]const u8{ "de", "es", "fr", "hi", "id", "ja", "pt-br", "ru", "zh-hans" }) |code| {
        const copy = b.addInstallDirectory(.{
            .source_dir = b.path(b.fmt("{s}/mods/lang-{s}", .{ stage_root, code })),
            .install_dir = .prefix,
            .install_subdir = b.fmt("remastered/mods/lang-{s}", .{code}),
        });
        copy.step.dependOn(&language_mods_run.step);
        turn_mod_step.dependOn(&copy.step);
    }
    // The turn keys tier lays its mods folder out the same way, from the install's language mods.
    keys_game_run.step.dependOn(&language_mods_run.step);

    // Every tutorial (Default and lang-ru) and a campaign mission of each side
    // played with Remastered on and the turn preload, the turn keys pressed: the
    // sixth tutorial's script deleted two birches the preload still listed
    // (tools/zig/camera_turn_missions_game_reads_it.zig). A step per set, each
    // under ten minutes on a debug Game. Desktop and GPU, so not part of `test`.
    const missions_game_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/camera_turn_missions_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, missions_game_module, toolchain);
    }
    const missions_game_tests = b.addTest(.{ .root_module = missions_game_module, .filters = &.{ "the trace readers", "the missions play" } });
    const mission_sets = [_][2][]const u8{
        .{ "tutorials", "Play every tutorial mission" },
        .{ "tutorials-ru", "Play every tutorial mission under lang-ru" },
        .{ "campaign", "Play the first mission of a German, an Allied and a Soviet campaign" },
    };
    for (mission_sets) |set| {
        const missions_game_run = b.addRunArtifact(missions_game_tests);
        missions_game_run.setCwd(b.path("."));
        missions_game_run.setEnvironmentVariable("BK_VIEWS_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
        missions_game_run.setEnvironmentVariable("BK_TURN_MISSIONS", set[0]);
        missions_game_run.has_side_effects = true;
        missions_game_run.step.dependOn(install_game_step);
        // Under lang-ru the scratch mods folder holds a copy of the installed one.
        if (std.mem.endsWith(u8, set[0], "-ru")) missions_game_run.step.dependOn(&language_mods_run.step);
        const missions_game_step = b.step(b.fmt("camera-turn-{s}-game-reads-it", .{set[0]}), b.fmt("{s} on the real Game with Remastered on and -mod=remastered_views, let the turn preload finish while the mission's script runs and press the turn keys: no crash, the preload done, four turns drawn, no leak at exit", .{set[1]}));
        missions_game_step.dependOn(&missions_game_tests.step);
        if (test_mode == .run) missions_game_step.dependOn(&missions_game_run.step);
    }

    // A gameplay mod made in English under a language mod (Achtung Panzer 2 with lang-ru), from
    // tracked data: which of their texts the Game shows, that the mod's empty .bik videos stay off and
    // that a save does not switch the session's language (tools/zig/mod_language_game_reads_it.zig).
    // Desktop and GPU, so not part of `test`.
    const mod_language_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/mod_language_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, mod_language_game_reads_module, toolchain);
    }
    const mod_language_game_reads_tests = b.addTest(.{ .root_module = mod_language_game_reads_module });
    const mod_language_game_reads_run = b.addRunArtifact(mod_language_game_reads_tests);
    mod_language_game_reads_run.setCwd(b.path("."));
    mod_language_game_reads_run.setEnvironmentVariable("BK_MOD_LANGUAGE_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    mod_language_game_reads_run.has_side_effects = true;
    mod_language_game_reads_run.step.dependOn(&language_mods_run.step);
    const mod_language_game_reads_step = b.step("mod-language-game-reads-it", "Prove on the real Game that a gameplay mod's unchanged English shows lang-ru's translation and its changed texts stay its own, that its empty .bik videos play nothing and that loading a save keeps the session's language");
    mod_language_game_reads_step.dependOn(&mod_language_game_reads_tests.step);
    if (test_mode == .run) mod_language_game_reads_step.dependOn(&mod_language_game_reads_run.step);

    // The Achtung Panzer 2 mod's own save under lang-ru, where the mod is at hand: -Dap2-mod names its
    // folder and -Dap2-save a save written with it (tools/zig/ap2_save_game_reads_it.zig); without them
    // the test is skipped. Its content is not tracked.
    const ap2_options = b.addOptions();
    ap2_options.addOption([]const u8, "mod", b.option([]const u8, "ap2-mod", "ap2-save-game-reads-it, ap2-menu-game-reads-it: the Achtung Panzer 2 mod's folder (holding data/)") orelse "");
    ap2_options.addOption([]const u8, "save", b.option([]const u8, "ap2-save", "ap2-save-game-reads-it: a .sav written with the Achtung Panzer 2 mod") orelse "");
    ap2_options.addOption([]const u8, "langs", b.option([]const u8, "ap2-langs", "ap2-menu-game-reads-it: comma separated language codes to measure (Localization/game codes); default all nine") orelse "");
    const ap2_save_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/ap2_save_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    ap2_save_game_reads_module.addOptions("ap2_options", ap2_options);
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, ap2_save_game_reads_module, toolchain);
    }
    const ap2_save_game_reads_tests = b.addTest(.{ .root_module = ap2_save_game_reads_module });
    const ap2_save_game_reads_run = b.addRunArtifact(ap2_save_game_reads_tests);
    ap2_save_game_reads_run.setCwd(b.path("."));
    ap2_save_game_reads_run.setEnvironmentVariable("BK_AP2_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    ap2_save_game_reads_run.has_side_effects = true;
    ap2_save_game_reads_run.step.dependOn(&language_mods_run.step);
    const ap2_save_game_reads_step = b.step("ap2-save-game-reads-it", "Load an Achtung Panzer 2 save (-Dap2-mod, -Dap2-save; skipped without them) under lang-ru on the real Game and prove it stays Russian on bk_text and leaks nothing at exit");
    ap2_save_game_reads_step.dependOn(&ap2_save_game_reads_tests.step);
    if (test_mode == .run) ap2_save_game_reads_step.dependOn(&ap2_save_game_reads_run.step);
    // The same mod's main menu and the sub-menus it reaches without a mission, in the nine languages
    // (-Dap2-mod; skipped without it): each caption a whole line inside its control at full size, a
    // title that says something else than its buttons, the sans stand-in for the mod's fonts
    // (tools/zig/ap2_menu_game_reads_it.zig).
    const ap2_menu_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/ap2_menu_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    ap2_menu_game_reads_module.addOptions("ap2_options", ap2_options);
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, ap2_menu_game_reads_module, toolchain);
    }
    const ap2_menu_game_reads_tests = b.addTest(.{ .root_module = ap2_menu_game_reads_module });
    const ap2_menu_game_reads_run = b.addRunArtifact(ap2_menu_game_reads_tests);
    ap2_menu_game_reads_run.setCwd(b.path("."));
    ap2_menu_game_reads_run.setEnvironmentVariable("BK_AP2_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    ap2_menu_game_reads_run.has_side_effects = true;
    ap2_menu_game_reads_run.step.dependOn(&language_mods_run.step);
    const ap2_menu_game_reads_step = b.step("ap2-menu-game-reads-it", "Open the Achtung Panzer 2 mod's main menu and its Load Game, Options, New Game and Custom Game menus (-Dap2-mod; skipped without it, -Dap2-langs to pick languages) in the nine languages on the real Game, capture them and measure that each caption's ink is one whole line inside its control at full size, each title differs from its buttons, the stand-in face is sans and the settings screen's player name tooltip is drawn inside its frame with no missing glyph");
    ap2_menu_game_reads_step.dependOn(&ap2_menu_game_reads_tests.step);
    if (test_mode == .run) ap2_menu_game_reads_step.dependOn(&ap2_menu_game_reads_run.step);
    // The settings screen's "Settings of <profile>" caption in English and under lang-ru, in the base
    // game's style and (-Dap2-mod) the Achtung Panzer 2 one: where its layout puts it, measured on the
    // captured frame (tools/zig/settings_caption_game_reads_it.zig).
    const settings_caption_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/settings_caption_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    settings_caption_module.addOptions("ap2_options", ap2_options);
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, settings_caption_module, toolchain);
    }
    const settings_caption_tests = b.addTest(.{ .root_module = settings_caption_module });
    const settings_caption_run = b.addRunArtifact(settings_caption_tests);
    settings_caption_run.setCwd(b.path("."));
    settings_caption_run.setEnvironmentVariable("BK_SETTINGS_CAPTION_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    settings_caption_run.has_side_effects = true;
    settings_caption_run.step.dependOn(&language_mods_run.step);
    const settings_caption_step = b.step("settings-caption-game-reads-it", "Open the settings screen for a profile named Johannes in English and under lang-ru on the real Game, in the base game's style and with -Dap2-mod the Achtung Panzer 2 one, capture it and measure that the caption's ink starts (base, left aligned) or is centred (the mod's style) within 2 pixels of where its layout puts it");
    settings_caption_step.dependOn(&settings_caption_tests.step);
    if (test_mode == .run) settings_caption_step.dependOn(&settings_caption_run.step);
    // A live language switch on the settings screen as a user made it, German to Russian, Chinese and
    // Default through the language row, in the base game and (-Dap2-mod) under Achtung Panzer 2: no
    // frame of the new choice over the old texts, no missing letter, no stale tooltip
    // (tools/zig/language_cycle_game_reads_it.zig).
    const language_cycle_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/language_cycle_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    language_cycle_module.addOptions("ap2_options", ap2_options);
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, language_cycle_module, toolchain);
    }
    const language_cycle_tests = b.addTest(.{ .root_module = language_cycle_module });
    const language_cycle_run = b.addRunArtifact(language_cycle_tests);
    language_cycle_run.setCwd(b.path("."));
    language_cycle_run.setEnvironmentVariable("BK_LANGUAGE_CYCLE_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    language_cycle_run.has_side_effects = true;
    language_cycle_run.step.dependOn(&language_mods_run.step);
    const language_cycle_step = b.step("language-cycle-game-reads-it", "Start the real Game in German, click the settings screen's language row on to Russian, Chinese and Default without saving, in the base game and with -Dap2-mod under Achtung Panzer 2, and measure that no captured frame shows the new choice beside the old language's labels, no letter is drawn in a font without it and the player name tooltip is the English start's");
    language_cycle_step.dependOn(&language_cycle_tests.step);
    if (test_mode == .run) language_cycle_step.dependOn(&language_cycle_run.step);
    // Checks the staged install this build mode writes (stage_root is the debug or release folder, as
    // install-game's). The editor installs are added as its dependencies at the end of build().
    const verify_install_l10n_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/verify_install_l10n.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const verify_install_l10n_exe = b.addExecutable(.{ .name = "verify-install-l10n", .root_module = verify_install_l10n_module });
    const verify_install_l10n_run = b.addRunArtifact(verify_install_l10n_exe);
    verify_install_l10n_run.setCwd(b.path("."));
    verify_install_l10n_run.addArg(stage_root);
    verify_install_l10n_run.has_side_effects = true;
    const verify_install_l10n_step = b.step("verify-install-l10n", "Verify the staged install holds the ten languages: nine lang-* mods, editor Fonts, tools guide (run after install-game install-language-mods install-map-editor install-resource-editor install-elk)");
    verify_install_l10n_step.dependOn(&verify_install_l10n_run.step);
    // The measures of the l10n-game-reads-it tier below (tools/zig/l10n_measure.zig): pure
    // functions over gray images and the hb-view runs that draw the references. It
    // needs hb-view on the PATH (libharfbuzz-bin) and fails without it (D069).
    const l10n_measure_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_measure.zig"),
        .target = target,
        .optimize = .debug,
    });
    const l10n_measure_tests = b.addTest(.{ .root_module = l10n_measure_module });
    const l10n_measure_run = b.addRunArtifact(l10n_measure_tests);
    l10n_measure_run.setCwd(b.path("."));
    l10n_measure_run.has_side_effects = true;
    const l10n_measure_step = b.step("test-l10n-measure", "Unit tests of the l10n tier's measures: PNG decode, ink boxes, resampling, correlation, Hindi headline and matra measures, and hb-view's Simplified and Japanese Han forms (M002 D066)");
    l10n_measure_step.dependOn(&l10n_measure_tests.step);
    if (test_mode == .run) l10n_measure_step.dependOn(&l10n_measure_run.step);
    // The glossaries in Localization/glossary share one structure (tools/zig/l10n_glossary_test.zig).
    const l10n_glossary_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_glossary_test.zig"),
        .target = target,
        .optimize = .debug,
    });
    const l10n_glossary_tests = b.addTest(.{ .root_module = l10n_glossary_module });
    const l10n_glossary_run = b.addRunArtifact(l10n_glossary_tests);
    l10n_glossary_run.setCwd(b.path("."));
    l10n_glossary_run.has_side_effects = true;
    const l10n_glossary_step = b.step("test-l10n-glossary", "The nine glossaries in Localization/glossary have the same sections, table header and CRLF lines (M002 S02 T03)");
    l10n_glossary_step.dependOn(&l10n_glossary_tests.step);
    if (test_mode == .run) l10n_glossary_step.dependOn(&l10n_glossary_run.step);
    // The completeness gate (tools/zig/l10n_check.zig, M002 S03): no engine modules, but since M004 S04 it links libc,
    // the C++ runtime and HarfBuzz through bk_text, which measures the D097 fit rule at the Game's own sizes.
    // `l10n-check` reads the tracked tree from the repository root and fails the build on a finding.
    const l10n_bk_text_module = bkTextModule(b, target, .debug, toolchain);
    const l10n_check_exe = b.addExecutable(.{
        .name = "l10n-check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zig/l10n_check.zig"),
            .target = target,
            .optimize = .debug,
            .imports = &.{ .{ .name = "bk_text", .module = l10n_bk_text_module }, .{ .name = "l10n_wrap", .module = l10n_bk_text_module.import_table.get("l10n_wrap").? } },
        }),
    });
    const l10n_check_run = b.addRunArtifact(l10n_check_exe);
    l10n_check_run.setCwd(b.path("."));
    l10n_check_run.has_side_effects = true;
    const l10n_check_step = b.step("l10n-check", "Fail with one `l10n-check: <rule>: <code>: <where>: <detail>` line per finding when an overlay text or state file is missing, stale or malformed (M002 S03)");
    l10n_check_step.dependOn(&l10n_check_run.step);
    // Rewrites Localization/game/base-hashes.txt after the translations of a changed English text were reviewed (D075).
    const l10n_update_base_run = b.addRunArtifact(l10n_check_exe);
    l10n_update_base_run.addArg("--update-base");
    l10n_update_base_run.setCwd(b.path("."));
    l10n_update_base_run.has_side_effects = true;
    const l10n_update_base_step = b.step("l10n-check-update-base", "Rewrite Localization/game/base-hashes.txt from the English texts of the scope keys, keeping its same-as-base lines (M002 S03)");
    l10n_update_base_step.dependOn(&l10n_update_base_run.step);
    // The seeded-fault fixtures run the installed checker against trees written under zig-out/local-test/l10n-check.
    const l10n_check_install = b.addInstallArtifact(l10n_check_exe, .{});
    const l10n_check_unit = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_check.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{ .{ .name = "bk_text", .module = l10n_bk_text_module }, .{ .name = "l10n_wrap", .module = l10n_bk_text_module.import_table.get("l10n_wrap").? } },
    }) });
    const l10n_check_test_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_check_test.zig"),
        .target = target,
        .optimize = .debug,
        // The fit fixtures derive their box sizes from the same bk_text measures the rule uses.
        .imports = &.{.{ .name = "bk_text", .module = l10n_bk_text_module }},
    });
    const l10n_check_tests = b.addTest(.{ .root_module = l10n_check_test_module });
    const l10n_check_tests_run = b.addRunArtifact(l10n_check_tests);
    l10n_check_tests_run.setCwd(b.path("."));
    l10n_check_tests_run.setEnvironmentVariable("BK_L10N_CHECK_EXE", rootPath(b, b.fmt("zig-out/bin/l10n-check{s}", .{target.result.exeFileExt()})));
    l10n_check_tests_run.has_side_effects = true;
    l10n_check_tests_run.step.dependOn(&l10n_check_install.step);
    const l10n_check_unit_run = b.addRunArtifact(l10n_check_unit);
    // The cmap tests read the vendored fonts from the repository root.
    l10n_check_unit_run.setCwd(b.path("."));
    const l10n_check_tests_step = b.step("test-l10n-check", "The l10n-check rules and one seeded-fault fixture per rule, each failing with its exact line (M002 S03)");
    l10n_check_tests_step.dependOn(&l10n_check_tests.step);
    l10n_check_tests_step.dependOn(&l10n_check_unit.step);
    if (test_mode == .run) {
        l10n_check_tests_step.dependOn(&l10n_check_tests_run.step);
        l10n_check_tests_step.dependOn(&l10n_check_unit_run.step);
    }
    // The fit rule on bk_text (M004 S04): the l10n-check unit tests whose names start with "fit", from the repository root.
    const l10n_fit_unit = b.addTest(.{
        .root_module = l10n_check_unit.root_module,
        .filters = &.{"fit"},
    });
    const l10n_fit_step = b.step("test-l10n-fit", "The D097 fit rule measured with the bk_text module at the Game's size table: the l10n-check unit tests named fit* (M004 S04)");
    l10n_fit_step.dependOn(&l10n_fit_unit.step);
    if (test_mode == .run) {
        const l10n_fit_run = b.addRunArtifact(l10n_fit_unit);
        l10n_fit_run.setCwd(b.path("."));
        l10n_fit_step.dependOn(&l10n_fit_run.step);
    }

    // The fit rule's parts (M003 S01 T02): the 1.tfd reader reads the shipped fonts and the wrap port
    // breaks the lines the way gfx_text_wrap_test.cpp expects. Both run from the repository root.
    const l10n_font_step = b.step("test-l10n-font", "The 1.tfd reader and the game's text wrap ported to Zig, on the shipped fonts (M003 S01 T02)");
    for ([_][]const u8{ "tools/zig/l10n_font.zig", "tools/zig/l10n_wrap.zig" }) |source| {
        const font_tests = b.addTest(.{ .root_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = .debug,
        }) });
        l10n_font_step.dependOn(&font_tests.step);
        if (test_mode == .run) {
            const font_tests_run = b.addRunArtifact(font_tests);
            font_tests_run.setCwd(b.path("."));
            l10n_font_step.dependOn(&font_tests_run.step);
        }
    }

    // The overlay sheet helper (tools/zig/l10n_sheet.zig, M003 S01 T01): export the English originals under
    // key prefixes to a text sheet, import the translated sheet as UTF-16LE overlay texts.
    const l10n_sheet_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_sheet.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{ .{ .name = "bk_text", .module = l10n_bk_text_module }, .{ .name = "l10n_wrap", .module = l10n_bk_text_module.import_table.get("l10n_wrap").? } },
    });
    const l10n_sheet_exe = b.addExecutable(.{ .name = "l10n-sheet", .root_module = l10n_sheet_module });
    for ([_][]const u8{ "export", "import" }) |command| {
        const run = b.addRunArtifact(l10n_sheet_exe);
        run.addArg(command);
        run.addPassthruArgs();
        run.setCwd(b.path("."));
        run.has_side_effects = true;
        const step = b.step(b.fmt("l10n-sheet-{s}", .{command}), if (std.mem.eql(u8, command, "export"))
            "Write the English texts the Game reads under key prefixes to zig-out/local-test/l10n-sheet/<code>-<n>.txt: zig build l10n-sheet-export -- <code> <prefix>... (M003 S01)"
        else
            "Write a translated sheet as the overlay texts of a language: zig build l10n-sheet-import -- <code> <sheet> (M003 S01)");
        step.dependOn(&run.step);
    }
    const l10n_sheet_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_sheet_test.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{ .{ .name = "bk_text", .module = l10n_bk_text_module }, .{ .name = "l10n_wrap", .module = l10n_bk_text_module.import_table.get("l10n_wrap").? } },
    }) });
    const l10n_sheet_tests_run = b.addRunArtifact(l10n_sheet_tests);
    l10n_sheet_tests_run.setCwd(b.path("."));
    l10n_sheet_tests_run.has_side_effects = true;
    const l10n_sheet_tests_step = b.step("test-l10n-sheet", "The overlay sheet export and import: round trip, line breaks, refusals (M003 S01)");
    l10n_sheet_tests_step.dependOn(&l10n_sheet_tests.step);
    if (test_mode == .run) l10n_sheet_tests_step.dependOn(&l10n_sheet_tests_run.step);

    // The scope parser of l10n-check, for the routes of l10n-game-reads-it below.
    const l10n_check_scope_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_check.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{ .{ .name = "bk_text", .module = l10n_bk_text_module }, .{ .name = "l10n_wrap", .module = l10n_bk_text_module.import_table.get("l10n_wrap").? } },
    });

    // M002 R056/D066 on the real Game, on bk_text: the ten languages' menus, briefings and routes measured against
    // hb-view's rasters of the same strings (tools/zig/l10n_game_reads_it.zig). It needs a
    // desktop, a GPU and hb-view, and fails without them; the mods are built first.
    const l10n_game_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "elk", .module = elk_core_module },
            .{ .name = "zip", .module = elk_zip_module },
            .{ .name = "l10n_measure", .module = l10n_measure_module },
            // The scope parser of the completeness gate, so a route is measured against English
            // only for a language whose scope holds its keys.
            .{ .name = "l10n_check", .module = l10n_check_scope_module },
        },
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, l10n_game_reads_module, toolchain);
    }
    const l10n_game_reads_tests = b.addTest(.{ .root_module = l10n_game_reads_module });
    // The briefing table of that file against Data/Scenarios (no Game needed): the filter keeps the
    // Game-driven test out of this step.
    const l10n_briefing_table_tests = b.addTest(.{ .root_module = l10n_game_reads_module, .filters = &.{"briefing table"} });
    const l10n_briefing_table_run = b.addRunArtifact(l10n_briefing_table_tests);
    l10n_briefing_table_run.setCwd(b.path("."));
    const l10n_briefing_table_step = b.step("test-l10n-game-reads-it-table", "Check the briefing table of l10n-game-reads-it (each campaign's first chapter and its first mission) against Data/Scenarios (M004 S07)");
    if (test_mode == .run) l10n_briefing_table_step.dependOn(&l10n_briefing_table_run.step);
    // One shard per language (BK_L10N_LANGS), each well under the 10 minute foreground
    // limit: the menu, the briefing, a live switch and a restart. The aggregate runs its
    // own copy of every shard in a chain, so two Games never start at once; a shard run
    // alone does not pull the others in.
    const l10n_game_reads_step = b.step("l10n-game-reads-it", "Start the real Game on bk_text (the default engine) on English and the nine language mods, one shard per language (l10n-game-reads-it-<code>): capture the main menu, the first mission's briefing, the options screen with a hovered tooltip and a unit's encyclopedia page and measure them against hb-view of the language's face (Liberation Serif for the Latin languages, Noto for ru, zh-Hans, ja and hi; the two newer routes only where the language's scope covers their keys), fail on a BK_GLYPH_TRACE line or a missing 'engine ttf' log line, then a live switch and a restart (M002 R056, D066, M003 S01, M004 S05)");
    const l10n_shards = [_][]const u8{ "en", "ru", "zh-hans", "ja", "hi", "es", "fr", "de", "pt-br", "id" };
    var l10n_chain: ?*std.Build.Step = null;
    for (l10n_shards) |code| {
        const shard_about = b.fmt("l10n-game-reads-it for {s} alone: menu, briefing, options with tooltip, unit encyclopedia, live switch and restart on the real Game on bk_text, measured against hb-view, report in zig-out/local-test/l10n-game-reads-it/<code>/report.txt (M002 R056, M004 S05)", .{code});
        const shard_step = b.step(b.fmt("l10n-game-reads-it-{s}", .{code}), shard_about);
        shard_step.dependOn(&l10n_game_reads_tests.step);
        for ([_]bool{ false, true }) |chained| {
            const run = b.addRunArtifact(l10n_game_reads_tests);
            run.setCwd(b.path("."));
            run.setEnvironmentVariable("BK_L10N_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            run.setEnvironmentVariable("BK_L10N_LANGS", code);
            run.has_side_effects = true;
            run.step.dependOn(&language_mods_run.step);
            if (chained) {
                if (l10n_chain) |before| run.step.dependOn(before);
                l10n_chain = &run.step;
                if (test_mode == .run) l10n_game_reads_step.dependOn(&run.step);
            } else if (test_mode == .run) shard_step.dependOn(&run.step);
        }
    }
    l10n_game_reads_step.dependOn(&l10n_game_reads_tests.step);
    // The tutorial and custom mission lists' two-line rows in the ten languages, measured on the
    // captured frames (tools/zig/list_lines_game_reads_it.zig).
    const list_lines_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/list_lines_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, list_lines_module, toolchain);
    }
    const list_lines_tests = b.addTest(.{ .root_module = list_lines_module });
    // The measure on synthetic frames, no Game needed.
    const list_lines_measure_tests = b.addTest(.{ .root_module = list_lines_module, .filters = &.{"the measure"} });
    const list_lines_measure_step = b.step("test-list-lines-measure", "The list-lines-game-reads-it measure on synthetic frames: two lines inside their row and selection frame, a third line outside");
    if (test_mode == .run) list_lines_measure_step.dependOn(&b.addRunArtifact(list_lines_measure_tests).step);
    // One shard per language (BK_LIST_LINES_LANGS), each well under the 10 minute foreground limit;
    // the aggregate chains its own copies so two Games never start at once.
    const list_lines_step = b.step("list-lines-game-reads-it", "Open the tutorial list and the custom mission list in English and the nine language mods on the real Game (list-lines-game-reads-it-<code> is one shard), capture them and measure that every entry's text is one or two lines inside its 43 pixel row and the first entry's ink inside its selection frame");
    list_lines_step.dependOn(&list_lines_tests.step);
    var list_lines_chain: ?*std.Build.Step = null;
    for (l10n_shards) |code| {
        const shard_step = b.step(b.fmt("list-lines-game-reads-it-{s}", .{code}), b.fmt("list-lines-game-reads-it for {s} alone, frames and logs in zig-out/local-test/list-lines/{s}", .{ code, code }));
        shard_step.dependOn(&list_lines_tests.step);
        for ([_]bool{ false, true }) |chained| {
            const run = b.addRunArtifact(list_lines_tests);
            run.setCwd(b.path("."));
            run.setEnvironmentVariable("BK_LIST_LINES_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            run.setEnvironmentVariable("BK_LIST_LINES_LANGS", code);
            run.has_side_effects = true;
            run.step.dependOn(&language_mods_run.step);
            if (chained) {
                if (list_lines_chain) |before| run.step.dependOn(before);
                list_lines_chain = &run.step;
                if (test_mode == .run) list_lines_step.dependOn(&run.step);
            } else if (test_mode == .run) shard_step.dependOn(&run.step);
        }
    }
    // Finishing the second tutorial after the first, back in the tutorial list each time (review
    // 2026-12-04, tools/zig/tutorial_return_game_reads_it.zig): English, no mod, so it waits for the
    // Game alone. Desktop and GPU, so not part of `test`.
    const tutorial_return_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/tutorial_return_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, tutorial_return_module, toolchain);
    }
    const tutorial_return_tests = b.addTest(.{ .root_module = tutorial_return_module, .filters = &.{ "finishing a second tutorial", "the schedule clicks" } });
    const tutorial_return_run = b.addRunArtifact(tutorial_return_tests);
    tutorial_return_run.setCwd(b.path("."));
    tutorial_return_run.setEnvironmentVariable("BK_LIST_LINES_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    tutorial_return_run.has_side_effects = true;
    tutorial_return_run.step.dependOn(install_game_step);
    const tutorial_return_step = b.step("tutorial-return-game-reads-it", "Play tutorial 1 and then tutorial 2 from the tutorial list on the real Game, each won by its own script and ended with Finish Mission, and hold that the Game exits 0 and that the list's frame after the second tutorial shows its six entries as its first frame did");
    tutorial_return_step.dependOn(&tutorial_return_tests.step);
    if (test_mode == .run) tutorial_return_step.dependOn(&tutorial_return_run.step);
    // M004 S02 on the real Game: BK_TEXT_ENGINE=ttf draws the menu and a briefing in en, de and hi
    // through bk_text, measured like the l10n tier (tools/zig/text_engine_game_reads_it.zig), and a
    // save written on the bitmap path loads under ttf. The test compiles on every target; it runs where
    // the Game does. It needs lang-ru (the blank background's fonts), lang-de and the plain-Unicode Hindi
    // mod, so it builds those alone, one run after the other (all write below the game's mods folder),
    // and does not wait for the other languages' mods.
    const text_engine_reads_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/text_engine_game_reads_it.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "elk", .module = elk_core_module },
            .{ .name = "zip", .module = elk_zip_module },
            .{ .name = "l10n_measure", .module = l10n_measure_module },
        },
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, text_engine_reads_module, toolchain);
    }
    const text_engine_reads_tests = b.addTest(.{ .root_module = text_engine_reads_module });
    // The l10n tier takes the helpers it shares with this one from it.
    l10n_game_reads_module.addImport("text_engine_reads", text_engine_reads_module);
    const text_engine_mods_run = b.addRunArtifact(language_mods_tests);
    text_engine_mods_run.setCwd(b.path("."));
    text_engine_mods_run.setEnvironmentVariable("BK_LM_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    text_engine_mods_run.setEnvironmentVariable("BK_LM_LANGS", "ru,de,hi");
    text_engine_mods_run.has_side_effects = true;
    text_engine_mods_run.step.dependOn(install_game_step);
    const text_engine_reads_step = b.step("text-engine-game-reads-it", "Start the real Game on bk_text (the default since M004 S05; BK_TEXT_ENGINE=bitmap is the escape hatch) on English, German and Hindi (text-engine-game-reads-it-<code> is one shard): capture the main menu, the first mission's briefing, the options screen with a tooltip, a unit's encyclopedia page and the first mission running, and measure them (hb-view for hi on the menu and briefing), fail on a BK_GLYPH_TRACE line or a missing 'engine ttf' log line, and load a save written on the bitmap path, and the reverse (M004 S02, S05)");
    var text_engine_chain: ?*std.Build.Step = null;
    for ([_][]const u8{ "en", "de", "hi" }) |code| {
        const shard_step = b.step(b.fmt("text-engine-game-reads-it-{s}", .{code}), b.fmt("text-engine-game-reads-it for {s} alone, report in zig-out/local-test/text-engine-game-reads-it/{s}/report.txt (M004 S02)", .{ code, code }));
        shard_step.dependOn(&text_engine_reads_tests.step);
        for ([_]bool{ false, true }) |chained| {
            const run = b.addRunArtifact(text_engine_reads_tests);
            run.setCwd(b.path("."));
            run.setEnvironmentVariable("BK_TEXT_ENGINE_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            run.setEnvironmentVariable("BK_TEXT_ENGINE_LANGS", code);
            run.has_side_effects = true;
            run.step.dependOn(&text_engine_mods_run.step);
            if (chained) {
                if (text_engine_chain) |before| run.step.dependOn(before);
                text_engine_chain = &run.step;
                if (test_mode == .run) text_engine_reads_step.dependOn(&run.step);
            } else if (test_mode == .run) shard_step.dependOn(&run.step);
        }
    }
    text_engine_reads_step.dependOn(&text_engine_reads_tests.step);
    // M004 S05: old and new side by side for the maintainer's approval (tools/zig/text_engine_sidebyside.zig).
    // The Game runs four screens on BK_TEXT_ENGINE=bitmap and on BK_TEXT_ENGINE=ttf in en, de, ru and hi and
    // keeps PNG pairs, a composite per screen and a measured report.txt. It needs lang-de, lang-ru and the
    // language mods (text_engine_mods_run); the bitmap side draws their texts with the Game's own fonts.
    const text_engine_sbs_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/text_engine_sidebyside.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "elk", .module = elk_core_module },
            .{ .name = "zip", .module = elk_zip_module },
            .{ .name = "l10n_measure", .module = l10n_measure_module },
            .{ .name = "text_engine_reads", .module = text_engine_reads_module },
        },
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, text_engine_sbs_module, toolchain);
    }
    const text_engine_sbs_tests = b.addTest(.{ .root_module = text_engine_sbs_module });
    const text_engine_sbs_step = b.step("text-engine-sidebyside", "Start the real Game on the main menu, the first briefing, the options screen with a tooltip and the Churchill's encyclopedia page on BK_TEXT_ENGINE=bitmap and on BK_TEXT_ENGINE=ttf in en, de, ru and hi (text-engine-sidebyside-<code> is one shard): PNG pairs, a side-by-side composite per screen and a measured report.txt in zig-out/local-test/text-engine-sidebyside/<code>/, for the maintainer's approval (M004 S05)");
    var text_engine_sbs_chain: ?*std.Build.Step = null;
    for ([_][]const u8{ "en", "de", "ru", "hi" }) |code| {
        const shard_step = b.step(b.fmt("text-engine-sidebyside-{s}", .{code}), b.fmt("text-engine-sidebyside for {s} alone, report in zig-out/local-test/text-engine-sidebyside/{s}/report.txt (M004 S05)", .{ code, code }));
        shard_step.dependOn(&text_engine_sbs_tests.step);
        for ([_]bool{ false, true }) |chained| {
            const run = b.addRunArtifact(text_engine_sbs_tests);
            run.setCwd(b.path("."));
            run.setEnvironmentVariable("BK_TEXT_ENGINE_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            run.setEnvironmentVariable("BK_TEXT_ENGINE_LANGS", code);
            run.has_side_effects = true;
            run.step.dependOn(&text_engine_mods_run.step);
            if (chained) {
                if (text_engine_sbs_chain) |before| run.step.dependOn(before);
                text_engine_sbs_chain = &run.step;
                if (test_mode == .run) text_engine_sbs_step.dependOn(&run.step);
            } else if (test_mode == .run) shard_step.dependOn(&run.step);
        }
    }
    text_engine_sbs_step.dependOn(&text_engine_sbs_tests.step);
    // M004 S03: the frame-time tier. The Game runs each screen on the bitmap fonts and on bk_text with
    // BK_PERF=1 and the medians of its `BK_PERF text:` line are compared (tools/zig/text_engine_perf.zig).
    // It needs the language mods (texts only); ja has no mod
    // (language-mods fails its fit check), so the tier reports ja as not run unless the mod is installed.
    // One shard per language (text-engine-perf-<code>) keeps each under the foreground limit.
    const text_engine_perf_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/text_engine_perf.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_measure", .module = l10n_measure_module }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, text_engine_perf_module, toolchain);
    }
    const text_engine_perf_tests = b.addTest(.{ .root_module = text_engine_perf_module });
    const text_engine_perf_hi_run = b.addRunArtifact(language_mods_tests);
    text_engine_perf_hi_run.setCwd(b.path("."));
    text_engine_perf_hi_run.setEnvironmentVariable("BK_LM_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
    text_engine_perf_hi_run.setEnvironmentVariable("BK_LM_LANGS", "hi");
    text_engine_perf_hi_run.has_side_effects = true;
    text_engine_perf_hi_run.step.dependOn(install_game_step);
    const text_engine_perf_step = b.step("text-engine-perf", "Start the real Game on the options screen with a tooltip, the encyclopedia, the briefing and the first mission, on the bitmap fonts (BK_TEXT_ENGINE=bitmap, set explicitly: bk_text is the default) and on bk_text, in en, hi and ja (ja only where its mod is installed), and fail if bk_text spends more text time per frame than bitmap * 1.10 + 0.3 ms, 1.6 ms in a debug build (text-engine-perf-<code> is one shard; report in zig-out/local-test/text-engine-perf/; M004 S03)");
    var text_engine_perf_chain: ?*std.Build.Step = null;
    for ([_][]const u8{ "en", "hi", "ja" }) |code| {
        const shard_step = b.step(b.fmt("text-engine-perf-{s}", .{code}), b.fmt("text-engine-perf for {s} alone, report in zig-out/local-test/text-engine-perf/report-{s}.txt (M004 S03)", .{ code, code }));
        shard_step.dependOn(&text_engine_perf_tests.step);
        for ([_]bool{ false, true }) |chained| {
            const run = b.addRunArtifact(text_engine_perf_tests);
            run.setCwd(b.path("."));
            run.setEnvironmentVariable("BK_TEXT_PERF_GAME", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, stage_game_name })));
            run.setEnvironmentVariable("BK_TEXT_PERF_LANGS", code);
            run.has_side_effects = true;
            run.step.dependOn(&text_engine_perf_hi_run.step);
            if (chained) {
                if (text_engine_perf_chain) |before| run.step.dependOn(before);
                text_engine_perf_chain = &run.step;
                if (test_mode == .run) text_engine_perf_step.dependOn(&run.step);
            } else if (test_mode == .run) shard_step.dependOn(&run.step);
        }
    }
    text_engine_perf_step.dependOn(&text_engine_perf_tests.step);
    // The resource app's pure logic tier (S05 T08): panels_logic.zig against
    // the fake resource bridge, built on every target like test-resource-core.
    // c_bridge.zig, the real ResBridge over resource_bridge.h, is compiled
    // here as an object so every C call it makes is type-checked even where
    // the engine C++ does not build; its BkRes* symbols resolve only where
    // ResourceEditor links the engine.
    const resource_app_logic_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/resource_app/panels_logic.zig"),
        .target = target,
        .optimize = .debug,
        // editor_kit for lifecycle.zig and settings.zig (S05 T09): autosave,
        // shipped, files and the shared settings keys.
        .imports = &.{
            .{ .name = "resource_core", .module = resource_core_module },
            .{ .name = "editor_kit", .module = editor_kit_module },
            // The Building editor's Sides view reads packs as bk-views does (M005 S08).
            .{ .name = "bk_views_pack", .module = b.createModule(.{ .root_source_file = b.path("tools/zig/bk_views_pack.zig"), .target = target, .optimize = .debug }) },
        },
    });
    const resource_app_logic_tests = b.addTest(.{ .root_module = resource_app_logic_module });
    const resource_app_logic_tests_run = b.addRunArtifact(resource_app_logic_tests);
    // sides_logic's test reads a tracked building in Data/.
    resource_app_logic_tests_run.setCwd(b.path("."));
    const resource_app_c_bridge_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/resource_app/c_bridge.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "resource_core", .module = resource_core_module },
            .{ .name = "resource_bridge_c", .module = resourceBridgeC(b, target, .debug, toolchain) },
        },
    });
    resource_app_c_bridge_module.addIncludePath(b.path("Sources/src/EditorBridge"));
    // A static library, not an object: 0.17 rejects an object that has linked libraries (the
    // kit pulls in SDL3 and editor-imgui) on COFF, and nothing here is run.
    const resource_app_c_bridge_object = b.addLibrary(.{ .name = "resource-app-c-bridge", .linkage = .static, .root_module = resource_app_c_bridge_module });
    const resource_app_logic_step = b.step("test-resource-app-logic", "Run the Resource Editor app's pure logic tests against the fake resource bridge and compile its real bridge adapter");
    resource_app_logic_step.dependOn(&resource_app_logic_tests.step);
    resource_app_logic_step.dependOn(&resource_app_c_bridge_object.step);
    if (test_mode == .run) resource_app_logic_step.dependOn(&resource_app_logic_tests_run.step);
    test_step.dependOn(resource_app_logic_step);
    test_step.dependOn(zig_audit_test_step);
    // The map view's pure parts (camera scrolling, the button-to-tool-event
    // mapping): plain Zig, no SDL or engine, so this runs without a GPU or a
    // staged installation.
    const view_math_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/app/view_math.zig"),
        .target = target,
        .optimize = .debug,
    });
    const view_math_tests = b.addTest(.{ .root_module = view_math_module });
    const view_math_tests_run = b.addRunArtifact(view_math_tests);
    const view_math_step = b.step("test-map-editor-view", "Run the map view's pure camera and input-mapping tests");
    view_math_step.dependOn(&view_math_tests.step);
    if (test_mode == .run) view_math_step.dependOn(&view_math_tests_run.step);
    // view.zig's own event-wiring tests (WINDOWS.md 2) need the app's SDL
    // headers, so they exist only where MapEditor builds.
    if (map_editor) |built| view_math_step.dependOn(built.view_test_step);
    test_step.dependOn(view_math_step);
    // The panels' pure parts (the file dialogs' hand-over and the file
    // actions, the palette's filter, directions, the title): plain Zig
    // against the core's fake bridge, no SDL, ImGui or engine.
    const panels_logic_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/app/panels_logic.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "editor_core", .module = editor_core_module },
            .{ .name = "editor_kit", .module = editor_kit_module },
        },
    });
    // single_instance.zig's job state allocates through the shared allocator; the kit it
    // imports links BkMemory already, and a second copy aborts dyld on macOS.
    linkBkMemoryAllocator(b, panels_logic_module, true);
    const panels_logic_tests = b.addTest(.{ .root_module = panels_logic_module });
    const panels_logic_tests_run = b.addRunArtifact(panels_logic_tests);
    const panels_logic_step = b.step("test-map-editor-panels", "Run the panels' pure file-action, palette and properties tests");
    panels_logic_step.dependOn(&panels_logic_tests.step);
    if (test_mode == .run) panels_logic_step.dependOn(&panels_logic_tests_run.step);
    test_step.dependOn(panels_logic_step);
    // Test in game's argv construction and exit classification: plain Zig,
    // no sdl3 and no c_bridge (testlaunch.zig's own doc comment), so this
    // runs on every target with no engine, GPU or staged installation.
    const testlaunch_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/kit/testlaunch.zig"),
        .target = target,
        .optimize = .debug,
    });
    const testlaunch_tests = b.addTest(.{ .root_module = testlaunch_module });
    const testlaunch_tests_run = b.addRunArtifact(testlaunch_tests);
    const testlaunch_step = b.step("test-map-editor-testlaunch", "Run Test in game's argv-construction and exit-classification tests");
    testlaunch_step.dependOn(&testlaunch_tests.step);
    if (test_mode == .run) testlaunch_step.dependOn(&testlaunch_tests_run.step);
    test_step.dependOn(testlaunch_step);
    // BK_EDITOR_AUTO's schedule parser and TGA comparison: plain Zig, no
    // sdl3 and no c_bridge (auto_schedule.zig's own doc comment), so this
    // runs on every target with no engine, GPU or staged installation.
    const auto_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/kit/auto_schedule.zig"),
        .target = target,
        .optimize = .debug,
    });
    const auto_tests = b.addTest(.{ .root_module = auto_module });
    const auto_tests_run = b.addRunArtifact(auto_tests);
    const auto_step = b.step("test-map-editor-auto", "Run BK_EDITOR_AUTO's schedule parser and TGA comparison tests");
    auto_step.dependOn(&auto_tests.step);
    if (test_mode == .run) auto_step.dependOn(&auto_tests_run.step);
    test_step.dependOn(auto_step);
    test_step.dependOn(&run_blitz64_unit_tests.step);
    test_step.dependOn(&run_streamio_unit_tests.step);
    test_step.dependOn(&run_abi_test.step);
    if (target.result.cpu.arch == .x86_64) test_step.dependOn(&verify_x64_cmd.step);

    // verify-install-l10n runs after the installs it checks. This zig has no mustRunAfter, and without an
    // edge a command naming them together would race the verifier against the install, so the verifier
    // depends on them: one command installs and checks the ten languages (the editor installs only
    // exist where the editors build).
    for ([_][]const u8{ "install-game", "install-language-mods", "install-map-editor", "install-resource-editor", "install-elk" }) |name| {
        if (b.top_level_steps.get(name)) |install| verify_install_l10n_run.step.dependOn(&install.step);
    }
    if (b.top_level_steps.get("install-map-editor")) |install| editor_game_run.step.dependOn(&install.step);
    if (b.top_level_steps.get("install-map-editor")) |install| editor_kit_views_run.step.dependOn(&install.step);

    // install-all: every install step this host has, in one command. Looked up by name because the
    // editor installs only exist where the editors build.
    const install_all_step = b.step("install-all", "Install the Game, the nine language mods, MapEditor, ResourceEditor and ELK into the game installation, and make the Remastered views mod of camera-turn-mod (cached: only objects whose inputs changed are drawn again)");
    for ([_][]const u8{ "install-game", "install-language-mods", "install-map-editor", "install-resource-editor", "install-elk", "camera-turn-mod" }) |name| {

        if (b.top_level_steps.get(name)) |install| install_all_step.dependOn(&install.step);
    }

    // The Game and the editors started with the Remastered views mod of camera-turn-mod, which is kept out of
    // the installation's mods folder (tools/blender/README.md): BK_MODS_ROOT names zig-out/remastered/mods and
    // -mod=remastered_views the mod. Arguments after `--` go to the program, e.g. a map of the mod:
    // `zig build run-remastered -- kit_views_01.xml`. The Game is started with -remastered=on, so the views show
    // without a visit to the settings screen and the profile's own option stays as it is; the last switch given
    // wins, so `zig build run-remastered -- -remastered=off kit_views_01.xml` shows the same map as 2003 drew it.
    // A mission started with Remastered on picks the turn its sun
    // stands at, another one each time (Sources/src/Main/SunTurn.h); -Dsun-turn=<0..3> starts the Game with
    // BK_SUN_TURN set, which forces that turn (0 is the 2003 sun).
    const run_sun_turn = b.option(u8, "sun-turn", "The turn of the sun (0 to 3, 0 where 2003 had it) run-remastered forces on every mission instead of the random pick (BK_SUN_TURN)");
    if (run_sun_turn) |forced| {
        if (forced > 3) std.debug.panic("-Dsun-turn={d}: the sun has the turns 0 to 3", .{forced});
    }
    for ([_][4][]const u8{
        .{ "run-remastered", "install-game", stage_game_name, "Install the Game, make the Remastered views mod (camera-turn-mod) and start the Game with it: the buildings' kit views and the turned props at every camera step under the mission's sun (started with -remastered=on, `-- -remastered=off` plays the 2003 look; , and . turn the camera; each mission picks another turn of the sun, -Dsun-turn=<0..3> forces one)" },
        .{ "run-remastered-map-editor", "install-map-editor", b.fmt("MapEditor{s}", .{target.result.exeFileExt()}), "Install MapEditor, make the Remastered views mod (camera-turn-mod) and start MapEditor with it" },
        .{ "run-remastered-resource-editor", "install-resource-editor", b.fmt("ResourceEditor{s}", .{target.result.exeFileExt()}), "Install ResourceEditor, make the Remastered views mod (camera-turn-mod) and start ResourceEditor with it" },
    }) |program| {
        const install = b.top_level_steps.get(program[1]) orelse continue;
        const start = b.addSystemCommand(&.{ rootPath(b, b.fmt("{s}/{s}", .{ stage_root, program[2] })), "-mod=remastered_views" });
        start.setCwd(b.path(stage_root));
        start.setEnvironmentVariable("BK_MODS_ROOT", rootPath(b, "zig-out/remastered/mods"));
        if (std.mem.eql(u8, program[0], "run-remastered")) start.addArg("-remastered=on");
        if (run_sun_turn) |forced| {
            if (std.mem.eql(u8, program[0], "run-remastered")) start.setEnvironmentVariable("BK_SUN_TURN", b.fmt("{d}", .{forced}));
        }
        start.addPassthruArgs();
        start.step.dependOn(&install.step);
        if (b.top_level_steps.get("camera-turn-mod")) |mod| start.step.dependOn(&mod.step);
        b.step(program[0], program[3]).dependOn(&start.step);
    }

    b.default_step = game_all_step;
    macosRuntimeFixes(b);
}

/// Two fixes for every macOS artifact, applied once the graph is complete so they reach every
/// module, the dependencies' included. Without a macOS host there is no SDK; nothing changes.
///
/// C++ links the system's libc++.dylib, never Zig's bundled libc++. Zig turns `link_libcpp`
/// (and `linkSystemLibrary("c++")`) into its own static libc++ and libc++abi, so each engine
/// module carried a private copy of the C++ runtime: its own exception globals and type
/// information, and thread-local variables that keep dyld from ever unloading the module. The
/// pass clears the switch, compiles against the SDK's libc++ headers and links the SDK's
/// libc++.tbd, one file for arm64 and x86_64.
///
/// C and C++ compile with -fno-use-cxa-atexit. Once a module can unload, its static destructors
/// must run at dlclose: dyld calls __cxa_finalize_ranges with the image's executable ranges, and
/// libc runs each handler whose DSO handle lies inside them. Zig 0.17's Mach-O linker gives
/// ___dso_handle the address of __DATA,__data instead of the image's header
/// (link/MachO/InternalObject.zig, allocateSyntheticSymbols; master is the same), so no handler
/// ever matched: test-bk-memory unloaded consumer B, its destructor stayed queued and exit()
/// jumped into the unmapped image (SIGSEGV; B linked by Apple's ld passed). With the flag the
/// compiler registers destructors through atexit(), for which libc finds the calling image
/// itself, and ___dso_handle is no longer used.
fn macosRuntimeFixes(b: *std.Build) void {
    if (b.graph.host.result.os.tag != .macos) return;
    var state: MacosRuntimeFixes = .{ .b = b };
    for (b.top_level_steps.values()) |top| state.visit(&top.step);
}

const MacosRuntimeFixes = struct {
    b: *std.Build,
    seen: std.AutoHashMapUnmanaged(*std.Build.Step, void) = .empty,
    /// Each macOS compile step and whether its code, or a static library it links, used libc++.
    uses: std.AutoHashMapUnmanaged(*std.Build.Step.Compile, bool) = .empty,
    /// Modules already given the flag or the headers (a module can belong to several steps).
    flagged: std.AutoHashMapUnmanaged(*std.Build.Module, void) = .empty,
    headers: std.AutoHashMapUnmanaged(*std.Build.Module, void) = .empty,
    /// One module per target holding only libc++.tbd, imported by every root that needs it. Zig
    /// links the link objects of every module in a step's import graph, each module once, so a
    /// library's root module imported by a test still yields one libc++ - dyld refuses an image
    /// that names the same dylib twice.
    runtime: std.StringHashMapUnmanaged(*std.Build.Module) = .empty,
    c_roots: std.AutoHashMapUnmanaged(*std.Build.Module, void) = .empty,
    sdk: ?[]const u8 = null,
    /// The flags every macOS C and C++ source gets, settled with the SDK.
    flags: []const []const u8 = &.{},

    /// The SDK the build was given (-Dsystem_include_path=<SDK>/usr/include, as CI passes it)
    /// wins over xcrun's choice, so headers and libc++ come from the same SDK.
    fn sdkRoot(state: *MacosRuntimeFixes, target: std.Build.ResolvedTarget) []const u8 {
        if (state.sdk) |sdk| return sdk;
        const b = state.b;
        if (system_include_path_option) |given| switch (given) {
            .cwd_relative => |include| if (std.mem.endsWith(u8, include, "/usr/include")) {
                state.sdk = include[0 .. include.len - "/usr/include".len];
            },
            else => {},
        };
        if (state.sdk == null) state.sdk = std.zig.system.darwin.getSdk(b.allocator, b.graph.io, &target.result) orelse
            @panic("no macOS SDK: xcrun --sdk macosx --show-sdk-path failed (install the Xcode command line tools)");
        // libc++ 17 (SDK 14) gives std::bad_function_call no key function by default, so every
        // translation unit using it carries a weak copy of its vtable and typeinfo and refers
        // to that copy directly. Zig 0.17's Mach-O linker ranks the dylib's export above an
        // object's weak definition (Apple's ld keeps the object's), so the direct reference
        // pointed at an import: "failed to resolve relocations and write atoms: Overflow" for
        // ResourceEditor and two tests on the macos-14 runner (an instrumented linker named
        // __ZTINSt3__117bad_function_callE). Apple's libc++.dylib defines the key function, so
        // saying so makes the headers match it: no weak copies, references through the GOT.
        // libc++ 19 decides this from the deployment target instead.
        var buffer: [256 << 10]u8 = undefined;
        const header = std.Io.Dir.cwd().readFile(b.graph.io, b.pathJoin(&.{ state.sdk.?, "usr/include/c++/v1/__functional/function.h" }), &buffer) catch "";
        const old_switch = std.mem.indexOf(u8, header, "#ifdef _LIBCPP_ABI_BAD_FUNCTION_CALL_KEY_FUNCTION") != null;
        state.flags = if (old_switch) &.{ "-fno-use-cxa-atexit", "-D_LIBCPP_ABI_BAD_FUNCTION_CALL_KEY_FUNCTION" } else &.{"-fno-use-cxa-atexit"};
        return state.sdk.?;
    }

    fn visit(state: *MacosRuntimeFixes, step: *std.Build.Step) void {
        const b = state.b;
        if ((state.seen.getOrPut(b.allocator, step) catch @panic("OOM")).found_existing) return;
        // Dependencies first: a static library is settled before what links it.
        for (step.dependencies.items) |dependency| state.visit(dependency);
        const compile = step.cast(std.Build.Step.Compile) orelse return;
        const target = compile.root_module.resolved_target orelse return;
        if (target.result.os.tag != .macos) return;
        _ = state.sdkRoot(target);
        var modules: std.ArrayList(*std.Build.Module) = .empty;
        var listed: std.AutoHashMapUnmanaged(*std.Build.Module, void) = .empty;
        modules.append(b.allocator, compile.root_module) catch @panic("OOM");
        listed.put(b.allocator, compile.root_module, {}) catch @panic("OOM");
        var uses = false;
        var i: usize = 0;
        while (i < modules.items.len) : (i += 1) {
            const module = modules.items[i];
            if (module.link_libcpp orelse false) uses = true;
            const first = !(state.flagged.getOrPut(b.allocator, module) catch @panic("OOM")).found_existing;
            for (module.link_objects.items) |object| switch (object) {
                .other_step => |library| {
                    // A linked library is not always among the step's dependencies yet (those
                    // are completed when the step runs), so it is settled here first.
                    state.visit(&library.step);
                    if (library.isStaticLibrary() and (state.uses.get(library) orelse false)) uses = true;
                },
                .c_source_file => |source| if (first) {
                    source.flags = std.mem.concat(b.allocator, []const u8, &.{ source.flags, state.flags }) catch @panic("OOM");
                },
                .c_source_files => |sources| if (first) {
                    sources.flags = std.mem.concat(b.allocator, []const u8, &.{ sources.flags, state.flags }) catch @panic("OOM");
                },
                else => {},
            };
            for (module.import_table.values()) |imported| {
                if ((listed.getOrPut(b.allocator, imported) catch @panic("OOM")).found_existing) continue;
                modules.append(b.allocator, imported) catch @panic("OOM");
            }
        }
        state.uses.put(b.allocator, compile, uses) catch @panic("OOM");
        if (!uses) return;
        const sdk = state.sdkRoot(target);
        // As on Linux (addLinuxCxxIncludePaths): the C++ headers as an ordinary include path and
        // the C headers after them, so libc++'s #include_next reaches the SDK's C headers.
        for (modules.items) |module| {
            module.link_libcpp = false;
            if ((state.headers.getOrPut(b.allocator, module) catch @panic("OOM")).found_existing) continue;
            module.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/include/c++/v1" }) });
            module.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/include" }) });
        }
        // A static library is only an archive of objects; what links it links the runtime.
        if (compile.isStaticLibrary()) return;
        compile.root_module.link_libc = true;
        // A root without Zig source cannot import a module, and no graph can import it either:
        // the tbd goes on it directly, once.
        if (compile.root_module.root_source_file == null) {
            if ((state.c_roots.getOrPut(b.allocator, compile.root_module) catch @panic("OOM")).found_existing) return;
            compile.root_module.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/lib/libc++.tbd" }) });
            return;
        }
        const triple = target.result.zigTriple(b.allocator) catch @panic("OOM");
        const gop = state.runtime.getOrPut(b.allocator, triple) catch @panic("OOM");
        if (!gop.found_existing) {
            // Zig imports only modules with a root source file; this one is empty.
            const empty = b.addWriteFiles().add("bk_macos_libcxx.zig", "");
            gop.value_ptr.* = b.createModule(.{ .root_source_file = empty, .target = target });
            gop.value_ptr.*.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/lib/libc++.tbd" }) });
        }
        compile.root_module.addImport("bk_macos_libcxx", gop.value_ptr.*);
    }
};

/// What every stage-game run is built from. See addStageGameRun.
const StageGameInputs = struct {
    tool: *std.Build.Step.Compile,
    game_all_step: *std.Build.Step,
    /// null under -Duse-prebuilt-shaders, which reuses zig-out/shaders as is.
    shaders_step: ?*std.Build.Step,
    shader_sources: []const []const u8,
    game_name: []const u8,
    runtime_files: []const []const u8,
    debug_files: []const []const u8,
    metadata_files: []const []const u8,
    editors_supported: bool,
    /// The bk-* modding tools, staged into <install>/Tools on every platform
    /// (Phase 8, D-27), so the release zip carries them.
    tools: []const *std.Build.Step.Compile,
    /// Repository files staged into <install>/Tools beside the guide, for one
    /// platform only. Linux ships the opt-in desktop-entry installer here.
    extra_tool_files: []const []const u8 = &.{},
};

/// The one way to create a stage-game run (install-game, package-game,
/// package-game-editors). stage.zig copies the runtime out of zig-out/bin and
/// zig-out/lib and the shader blobs out of zig-out/shaders by plain path, so
/// the build graph cannot see that it reads them: the run has to be ordered
/// after the installs that write them by hand. Only install-game was. The two
/// package runs hung off package-game(-editors) beside game-all, not after
/// it, so in a tree with no zig-out/bin yet they raced the installs and died
/// in copyGameRuntime with FileNotFound - reliably under --release=fast, whose
/// optimised compiles lose that race - and in a tree that had one they
/// zipped whatever binaries an earlier build had left there, a Debug Game in
/// a release package included. stage_test.zig holds every stage-game run in
/// build.zig to this helper.
fn addStageGameRun(b: *std.Build, inputs: StageGameInputs, install_dir: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(inputs.tool);
    setLeakReportStrict(run);
    run.addArg(".");
    run.addArg(install_dir);
    addStageLayoutArgs(run, inputs.game_name, inputs.runtime_files, inputs.debug_files, inputs.metadata_files, inputs.editors_supported);
    run.step.dependOn(inputs.game_all_step);
    // addFileArg both names the exact binary this build produced and orders
    // the run after its compile, as --map-editor does.
    for (inputs.tools) |tool| {
        run.addArg("--tool");
        run.addFileArg(tool.getEmittedBin());
    }
    // The tools guide in ten languages lives in tools/guide and stages to
    // Tools/ under the same names; addFileArg makes an edited guide re-run
    // staging. The root README translations are metadata files, which staging
    // copies by plain path: they are cache inputs below.
    for (package_policy.required_tool_docs) |staged| {
        run.addArg("--tool-doc");
        run.addFileArg(b.path(b.fmt("tools/guide/{s}", .{staged[("Tools/").len..]})));
    }
    for (inputs.extra_tool_files) |path| {
        run.addArg("--tool-doc");
        run.addFileArg(b.path(path));
    }
    for (inputs.metadata_files) |name| run.addFileInput(b.path(name));
    // Staging copies the third-party notice out of a plain path, the way it
    // copies the shader blobs, so an edited licence text has to be part of the
    // cache key or the staged and packaged copies keep the superseded notice.
    run.addFileInput(b.path(package_policy.third_party_notices_source));
    if (inputs.shaders_step) |shaders_step| {
        run.step.dependOn(shaders_step);
        // Staging copies the compiled shader blobs out of a plain path, so the same
        // sources have to be part of its cache key or an edited shader never reaches
        // the install layout. It cannot simply always run: it deletes and re-copies
        // the whole 2.7 GB Data tree.
        for (inputs.shader_sources) |source| run.addFileInput(b.path(source));
    }
    return run;
}

fn addStageLayoutArgs(run: anytype, game_name: []const u8, runtime_files: []const []const u8, debug_files: []const []const u8, metadata_files: []const []const u8, editors_supported: bool) void {
    run.addArg("--game-name");
    run.addArg(game_name);
    for (runtime_files) |name| {
        run.addArg("--runtime-file");
        run.addArg(name);
    }
    for (debug_files) |name| {
        run.addArg("--debug-file");
        run.addArg(name);
    }
    for (metadata_files) |name| {
        run.addArg("--metadata-file");
        run.addArg(name);
    }
    if (editors_supported) run.addArg("--editors-supported");
}

fn addRandomMapGen(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const randommapgen_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, randommapgen_module);
    addMsvcIncludePaths(b, randommapgen_module, toolchain);
    randommapgen_module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    randommapgen_module.addIncludePath(b.path("Sources/src/Main"));
    randommapgen_module.addIncludePath(b.path("Sources/src/Common"));
    randommapgen_module.addIncludePath(b.path("Sources/src/Image"));
    // The randommapgen archive is linked into several runtime binaries (AILogic,
    // GameTT, Game, the editors). Its globals - SRMTemplateUnitsTable's string
    // array and lookup maps, the RMGC_* names - have default visibility, so on
    // ELF every copy interposes to the first-loaded instance while each module
    // still registers its own destructor for it: the one array is then destroyed
    // once per module at UnloadAllModules, and the double frees abort glibc at
    // exit ("double free or corruption"). Hiding visibility gives every binary
    // its own private copy - constructed once, destroyed once - which is what
    // the Windows build already does with per-DLL static data.
    const randommapgen_flags = std.mem.concat(
        b.allocator,
        []const u8,
        &.{ cppflagsForOptimize(optimize), &.{ "-fvisibility=hidden", "-fvisibility-inlines-hidden" } },
    ) catch @panic("out of memory");
    randommapgen_module.addCSourceFiles(.{
        .files = randommapgen_sources,
        .flags = randommapgen_flags,
    });

    return b.addLibrary(.{
        .name = "RandomMapGen",
        .linkage = .static,
        .root_module = randommapgen_module,
    });
}

fn addBlitz64(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const blitz64_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/Blitz64/blitz64.zig"),
        .target = target,
        .optimize = optimize,
    });
    return b.addLibrary(.{
        .name = "Blitz64",
        .linkage = .static,
        .root_module = blitz64_module,
    });
}

fn addOptionsBridge(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
    sdl: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    var flags: std.ArrayListUnmanaged([]const u8) = .empty;
    flags.appendSlice(b.allocator, cppflagsForOptimize(optimize)) catch @panic("OOM");
    flags.append(b.allocator, "-std=c++17") catch @panic("OOM");
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/StreamIOZig/options_bridge.cpp",
            "Sources/src/PlatformABI/PlatformClient.cpp",
            "Sources/src/Platform/DynamicLibrary.cpp",
            "Sources/src/Platform/Paths.cpp",
        },
        .flags = flags.items,
    });
    addProjectIncludePaths(b, module);
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    module.linkLibrary(platform_runtime);
    module.linkLibrary(sdl);
    if (target.result.os.tag == .windows) module.linkSystemLibrary("comsuppw", .{});
    applyLoaderPath(target, module);
    addSharedObjectFinalizer(b, target, module);
    return b.addLibrary(.{ .name = "StreamIOOptionsAbi", .linkage = .dynamic, .root_module = module });
}

fn addStreamIOZig(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    options_bridge: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl: *std.Build.Step.Compile,
    streamio_fast: bool,
) *std.Build.Step.Compile {
    // The module optimize mode applies to the zig sources only; the C++
    // bridge below is compiled with cppflagsForOptimize(optimize) and the CRT
    // link stays keyed on the game's optimize mode, so a Debug game still
    // gets ucrtbased and a debuggable bridge.
    const zig_optimize = if (streamio_fast and optimize == .debug) std.builtin.OptimizeMode.fast else optimize;
    const streamio_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/StreamIOZig/streamio.zig"),
        .target = target,
        .optimize = zig_optimize,
        .link_libc = true,
    });
    linkEngineCxxRuntimeEngine(b, streamio_module, optimize);
    linkBkMemoryAllocator(b, streamio_module, true);
    var flags: std.ArrayListUnmanaged([]const u8) = .empty;
    flags.appendSlice(b.allocator, cppflagsForOptimize(optimize)) catch @panic("OOM");
    flags.append(b.allocator, "-std=c++17") catch @panic("OOM");
    if (streamio_fast and optimize == .debug) {
        // Optimize the bridge itself while keeping the _DEBUG/debug-STL
        // defines above (they must match the ucrtbased link); optimization
        // level does not affect that ABI.
        flags.appendSlice(b.allocator, &.{ "-O2", "-fno-sanitize=undefined" }) catch @panic("OOM");
    }
    streamio_module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/StreamIOZig/legacy_bridge.cpp",
            "Sources/src/PlatformABI/PlatformClient.cpp",
            "Sources/src/Platform/Debug.cpp",
            // The load trace (OpenTraceLog) needs the user root. Every module links its
            // own copy of Paths.cpp: StreamIOOptionsAbi's copy exports nothing on
            // Windows, where a DLL only offers what it marks dllexport, so a call
            // into it linked on Linux and macOS and failed with lld-link.
            "Sources/src/Platform/Paths.cpp",
        },
        .flags = flags.items,
    });
    addProjectIncludePaths(b, streamio_module);
    addMsvcIncludePaths(b, streamio_module, toolchain);
    addMsvcLibraryPaths(b, streamio_module, toolchain);
    streamio_module.linkLibrary(options_bridge);
    streamio_module.linkLibrary(platform_runtime);
    // Paths.cpp asks SDL for the base and preference paths: the Game's one shared SDL3.
    streamio_module.linkLibrary(sdl);
    // x86 exports carry stdcall decorations (_name@N) that do not exist on
    // x86_64, so the def file is per-arch.
    const def_path = if (target.result.cpu.arch == .x86)
        "Sources/src/StreamIOZig/StreamIO.def"
    else
        "Sources/src/StreamIOZig/StreamIO.x64.def";
    applyLoaderPath(target, streamio_module);
    addSharedObjectFinalizer(b, target, streamio_module);
    return b.addLibrary(.{
        .name = "StreamIO",
        .linkage = .dynamic,
        .root_module = streamio_module,
        .win32_module_definition = b.path(def_path),
    });
}

fn addCloudSync(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    // Pure zig, unlike StreamIO: there is no C++ bridge here, because the
    // whole point of the C ABI below is that C++ never sees a zig type.
    const cloudsync_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/CloudSync/cloudsync.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    addMsvcIncludePaths(b, cloudsync_module, toolchain);
    addMsvcLibraryPaths(b, cloudsync_module, toolchain);
    linkMsvcRuntime(cloudsync_module, optimize);
    linkBkMemoryAllocator(b, cloudsync_module, false);
    // x86 exports carry a leading underscore that does not exist on x86_64,
    // so the def file is per-arch exactly as StreamIO's is.
    const def_path = if (target.result.cpu.arch == .x86)
        "Sources/src/CloudSync/CloudSync.def"
    else
        "Sources/src/CloudSync/CloudSync.x64.def";
    applyLoaderPath(target, cloudsync_module);
    return b.addLibrary(.{
        .name = "CloudSync",
        .linkage = .dynamic,
        .root_module = cloudsync_module,
        .win32_module_definition = b.path(def_path),
    });
}

/// Backend of the process-wide allocator in BkMemory: `safe` is SafeAllocator
/// over the smp allocator (leak records), `safe_page` and `safe_c` the same
/// over the page and C allocators (measured by bk-memory-bench), `smp` the
/// release candidate, `crt` the CRT baseline. Same order as Mode in bk_memory.zig.
const BkMemAllocator = enum { safe, smp, crt, safe_page, safe_c };

/// The BkMemory library, set early in build() so every module that links the
/// allocator (the later operator new/delete rollout) can reach it.
var bk_memory_artifact: ?*std.Build.Step.Compile = null;

/// The bk-memory-import-audit run step, created in build() before the modules
/// that register themselves with it. Engine-hosted test tools are only
/// installed by their run steps, so the audit reads the freshly built binary
/// instead of whatever an earlier run left in the layout.
var bk_audit_run: ?*std.Build.Step.Run = null;

/// Executables registered before the audit run step exists (the platform tests
/// come earlier in build()). auditBkMemoryImports queues them and the drain
/// after the run step's creation passes them on.
var bk_audit_pending: std.ArrayListUnmanaged(*std.Build.Step.Compile) = .empty;

/// Adds a built C++ executable to the import audit.
fn auditBkMemoryImports(exe: *std.Build.Step.Compile) void {
    // The audit reads PE import tables; there is nothing to read off Windows.
    if (exe.rootModuleTarget().os.tag != .windows) return;
    if (bk_audit_run) |run| {
        run.addArg("--file");
        run.addArtifactArg(exe);
    } else {
        bk_audit_pending.append(exe.step.owner.allocator, exe) catch @panic("OOM");
    }
}

/// Passes the queued registrations to the freshly created audit run step.
fn drainBkMemoryAuditPending(run: *std.Build.Step.Run) void {
    for (bk_audit_pending.items) |exe| {
        run.addArg("--file");
        run.addArtifactArg(exe);
    }
    bk_audit_pending.clearRetainingCapacity();
}

fn bkMemoryOptions(b: *std.Build, allocator: BkMemAllocator, stack_frames: usize) *std.Build.Step.Options {
    const options = b.addOptions();
    options.addOption(u8, "allocator_mode", @intFromEnum(allocator));
    options.addOption(usize, "stack_frames", stack_frames);
    return options;
}

fn addBkMemory(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    allocator: BkMemAllocator,
    stack_frames: usize,
) *std.Build.Step.Compile {
    // Pure zig like CloudSync: the C ABI in bk_memory.h is the whole surface.
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/src/BkMemory/bk_memory.zig"),
        .target = target,
        .optimize = optimize,
        // No CRT on Windows unless the baseline backend asks for malloc: the
        // allocator must not depend on a C runtime that may load after it,
        // and a libc here leaks into every module that links the import lib.
        .link_libc = allocator == .crt or allocator == .safe_c or target.result.os.tag != .windows,
        // The leak records' stacks walk frame pointers on macOS arm64
        // (bk_memory.zig, FramePointerSelfInfo), which std.debug only does
        // when this library keeps its own.
        .omit_frame_pointer = false,
    });
    module.addOptions("bk_memory_options", bkMemoryOptions(b, allocator, stack_frames));
    // The ELF/Mach-O exit report is a C destructor; Zig cannot emit .fini_array in debug.
    if (target.result.os.tag != .windows) {
        module.addCSourceFile(.{ .file = b.path("Sources/src/BkMemory/bk_memory_fini.c") });
    }
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    linkMsvcRuntime(module, optimize);
    applyLoaderPath(target, module);
    return b.addLibrary(.{
        .name = "BkMemory",
        .linkage = .dynamic,
        .root_module = module,
        // Only x86_64 has a def file; exports are explicit elsewhere.
        .win32_module_definition = if (target.result.os.tag == .windows and target.result.cpu.arch != .x86)
            b.path("Sources/src/BkMemory/BkMemory.x64.def")
        else
            null,
    });
}

/// The one way a C++ module gets BkMemory: its own copy of the replacement
/// operator new/delete (all forwarding to the one BkMemory instance, so the
/// order in which the loader binds the operators does not matter), the dynamic
/// CRT through linkMsvcRuntime, and the BkMemory import library.
///
/// The order is the contract and is why this is one function. new_delete.cpp
/// goes before the CRT libraries, or lld pulls the CRT's own operator copies
/// from them first and reports every form as a duplicate symbol. BkMemory.lib
/// goes after them, so a DLL's entry point (`_DllMainCRTStartup`) is the CRT's
/// and its static constructors and destructors run. BkMemory.lib is built from
/// BkMemory.x64.def and carries only the bk_mem_* imports, so the order is
/// belt and braces for the entry point, but the operator order is a hard rule.
///
/// Call it after the module's own sources are added and in place of a bare
/// linkMsvcRuntime. Not part of linkMsvcRuntime itself: pure-Zig modules
/// (CloudSync) use that and have no C++ new. The caller keeps the Windows
/// include and library paths (addMsvcIncludePaths/addMsvcLibraryPaths).
fn linkEngineCxxRuntime(b: *std.Build, module: *std.Build.Module, optimize: std.builtin.OptimizeMode) void {
    linkEngineCxxRuntimeFlags(b, module, optimize, &.{});
}

/// linkEngineCxxRuntime for a module whose sources use the engine's cppflags:
/// new_delete.cpp is compiled with the same flags, because the debug STL
/// records _ITERATOR_DEBUG_LEVEL in every object and lld-link refuses to link
/// a level 2 object with a level 0 one.
fn linkEngineCxxRuntimeEngine(b: *std.Build, module: *std.Build.Module, optimize: std.builtin.OptimizeMode) void {
    linkEngineCxxRuntimeFlags(b, module, optimize, cppflagsForTarget(module.resolved_target.?, optimize));
}

/// The flags are the module's own C++ flags (minus -std), see
/// linkEngineCxxRuntimeEngine. Pure-Zig modules (CloudSync, BkMemory itself)
/// do not call any of these: they have no C++ new to replace.
fn linkEngineCxxRuntimeFlags(b: *std.Build, module: *std.Build.Module, optimize: std.builtin.OptimizeMode, module_flags: []const []const u8) void {
    addEngineCxxNewDelete(b, module, optimize, module_flags);
    module.linkLibrary(bk_memory_artifact.?);
}

/// linkEngineCxxRuntimeFlags without the BkMemory link, for a module that
/// already gets the library through a static library it links (addGFXGPU on
/// macOS, through GfxGpuZig).
fn addEngineCxxNewDelete(b: *std.Build, module: *std.Build.Module, optimize: std.builtin.OptimizeMode, module_flags: []const []const u8) void {
    var flags: std.ArrayListUnmanaged([]const u8) = .empty;
    flags.appendSlice(b.allocator, module_flags) catch @panic("OOM");
    flags.appendSlice(b.allocator, &.{ "-std=c++17", "-fsized-deallocation", "-faligned-allocation" }) catch @panic("OOM");
    module.addIncludePath(b.path("Sources/src/BkMemory"));
    module.addCSourceFile(.{
        .file = b.path("Sources/src/BkMemory/new_delete.cpp"),
        .flags = flags.items,
    });
    // new_delete.cpp includes <cstddef>, so every one of these modules needs
    // the C++ standard headers on Linux and macOS; the callers that compiled
    // before BkMemory added theirs per module, the new ones did not know to.
    addLinuxCxxIncludePaths(b, module);
    linkMsvcRuntime(module, optimize);
}

var bk_memory_allocator_module: ?*std.Build.Module = null;

/// The one way a Zig module reaches the shared allocator: the named import
/// `bk_memory_allocator` (a std.mem.Allocator over the BkMemory C ABI) and the
/// BkMemory library it calls. The process has exactly one allocator instance,
/// so every Zig host, test and library allocates through this instead of its
/// own DebugAllocator or page allocator (D071, D083). C++ modules already link
/// BkMemory through linkEngineCxxRuntime*; they pass `already_linked` so only
/// the import is added and the library is not linked twice.
fn linkBkMemoryAllocator(b: *std.Build, module: *std.Build.Module, already_linked: bool) void {
    const allocator_module = bk_memory_allocator_module orelse blk: {
        const created = b.createModule(.{
            .root_source_file = b.path("Sources/src/BkMemory/bk_memory_allocator.zig"),
        });
        bk_memory_allocator_module = created;
        break :blk created;
    };
    module.addImport("bk_memory_allocator", allocator_module);
    if (!already_linked) module.linkLibrary(bk_memory_artifact.?);
}

/// A BkMemory test module: a DLL when `linkage` is given, otherwise a console
/// exe. Both link the allocator and carry their own operator new/delete copy.
fn addBkMemoryTestModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    platform: build_support.PlatformTarget,
    toolchain: ToolchainIncludes,
    optimize: std.builtin.OptimizeMode,
    linkage: ?std.builtin.LinkMode,
    name: []const u8,
    source: []const u8,
) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = if (build_support.usesMsvc(platform)) null else true,
        .link_libcpp = build_support.needsBundledLibcpp(platform),
    });
    linkEngineCxxRuntime(b, module, optimize);
    // The same dynamic CRT and link order as the engine DLLs, through the one
    // helper; the test DLLs no longer carry a static UCRT of their own. It goes
    // before the test source so new_delete.cpp is the first object on the link.
    module.addIncludePath(b.path("tools/zig"));
    addLinuxCxxIncludePaths(b, module);
    module.addCSourceFile(.{
        .file = b.path(source),
        .flags = &.{ "-std=c++17", "-fsized-deallocation", "-faligned-allocation" },
    });
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
    }
    if (linkage) |link_mode| {
        return b.addLibrary(.{ .name = name, .linkage = link_mode, .root_module = module });
    }
    const exe = b.addExecutable(.{ .name = name, .root_module = module });
    if (platform == .windows_x64) {
        exe.subsystem = .console;
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    return exe;
}

fn addLegacyProjectDll(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    name: []const u8,
    project: []const u8,
    definition: []const u8,
    includes: []const []const u8,
    libraries: []const *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    // The configure result is cached, so the project file read here must be declared.
    b.dependOnFileContents(b.path(project));
    const contents = b.root.root_dir.handle.readFileAlloc(b.graph.io, project, b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    var files: std.ArrayListUnmanaged([]const u8) = .empty;
    // libtheora/libogg are math-heavy decoders; at -O0 (Debug) clang emits code
    // ~2x slower than MSVC /Od, which breaks realtime video decode (measured
    // 60-90ms/frame vs the 40ms budget). Build just these sources optimized,
    // in a ReleaseFast module that links the SAME CRT as the rest of the game
    // (passing the project `optimize` to linkMsvcRuntime) so there's no
    // debug/release CRT mismatch.
    var xiph_files: std.ArrayListUnmanaged([]const u8) = .empty;
    var audio_files: std.ArrayListUnmanaged([]const u8) = .empty;
    var offset: usize = 0;
    const marker = "<ClCompile Include=\"";
    while (std.mem.indexOfPos(u8, contents, offset, marker)) |start| {
        const path_start = start + marker.len;
        const path_end = std.mem.indexOfPos(u8, contents, path_start, "\"") orelse break;
        const source = contents[path_start..path_end];
        const normalized_source = b.allocator.dupe(u8, source) catch @panic("OOM");
        std.mem.replaceScalar(u8, normalized_source, '\\', '/');
        if (std.mem.endsWith(u8, source, ".cpp") or std.mem.endsWith(u8, source, ".c")) {
            const placed = b.fmt("Sources/src/{s}/{s}", .{ name, normalized_source });
            if (std.mem.indexOf(u8, normalized_source, "xiph") != null) {
                xiph_files.append(b.allocator, placed) catch @panic("OOM");
            } else if (std.mem.indexOf(u8, source, "AudioBackend") != null) {
                // SFX's AudioBackend*.cpp/.c hold the whole miniaudio
                // implementation (mixer, dr_mp3, resampler) plus the vorbis
                // wrapper — the audio thread's realtime hot path. At -O0 +
                // UBSan the mp3 decode is borderline-realtime and the menu
                // music stutters; compile these TUs optimized even in Debug
                // (defines stay debug-ABI, same trick as legacy_bridge).
                audio_files.append(b.allocator, placed) catch @panic("OOM");
            } else {
                files.append(b.allocator, placed) catch @panic("OOM");
            }
        }
        offset = path_end + 1;
    }
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    for (includes) |include| module.addIncludePath(b.path(include));
    if (std.mem.eql(u8, name, "AILogic")) {
        var flags: std.ArrayListUnmanaged([]const u8) = .empty;
        flags.appendSlice(b.allocator, cppflagsForOptimize(optimize)) catch @panic("OOM");
        flags.append(b.allocator, "-include") catch @panic("OOM");
        flags.append(b.allocator, "Sources/src/AILogic/StdAfx.h") catch @panic("OOM");
        module.addCSourceFiles(.{ .files = files.items, .flags = flags.items });
    } else module.addCSourceFiles(.{ .files = files.items, .flags = cppflagsForOptimize(optimize) });
    if (audio_files.items.len > 0) {
        var audio_flags: std.ArrayListUnmanaged([]const u8) = .empty;
        audio_flags.appendSlice(b.allocator, cppflagsForOptimize(optimize)) catch @panic("OOM");
        if (optimize == .debug) {
            audio_flags.appendSlice(b.allocator, &.{ "-O2", "-fno-sanitize=undefined" }) catch @panic("OOM");
        }
        module.addCSourceFiles(.{ .files = audio_files.items, .flags = audio_flags.items });
    }
    if (xiph_files.items.len > 0) {
        // Static lib of just the decoder objects; it does NOT link a CRT itself
        // (no linkMsvcRuntime) — its CRT symbols resolve when Scene.dll links
        // against the game's CRT (ucrtbased in Debug), avoiding any mismatch.
        const xiph_module = b.createModule(.{ .target = target, .optimize = .fast });
        addProjectIncludePaths(b, xiph_module);
        addMsvcIncludePaths(b, xiph_module, toolchain);
        for (includes) |include| xiph_module.addIncludePath(b.path(include));
        xiph_module.addCSourceFiles(.{ .files = xiph_files.items, .flags = cflagsForOptimize(.fast) });
        const xiph_lib = b.addLibrary(.{ .name = b.fmt("{s}_xiph", .{name}), .linkage = .static, .root_module = xiph_module });
        module.linkLibrary(xiph_lib);
    }
    for (libraries) |library| module.linkLibrary(library);
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);
    if (target.result.os.tag == .windows) {
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        linkComSupport(module, optimize);
    }
    applyLoaderPath(target, module);
    addSharedObjectFinalizer(b, target, module);
    const library = b.addLibrary(.{
        .name = name,
        .linkage = .dynamic,
        .root_module = module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path(definition) else null,
    });
    // These engine modules are loaded by Game, which owns the Main objects they
    // call back into (RPGStats typeinfo, for example). ELF permits those
    // undefined symbols in a shared object by default, which is what the Linux
    // build relies on; Mach-O rejects them unless asked to defer resolution to
    // load time, so opt macOS into the same contract.
    if (target.result.os.tag == .macos) library.linker_allow_shlib_undefined = true;
    return library;
}

fn addMain(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const main_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, main_module);
    addMsvcIncludePaths(b, main_module, toolchain);
    main_module.addIncludePath(b.path("Sources/src/Main"));
    main_module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    main_module.addIncludePath(b.path("Sources/src/Common"));
    main_module.addIncludePath(b.path("Sources/src/UI"));
    main_module.addIncludePath(b.path("Sources/src/GFX"));
    main_module.addIncludePath(b.path("Sources/src/SFX"));
    main_module.addIncludePath(b.path("Sources/src/Net"));
    main_module.addIncludePath(b.path("Sources/src/Input"));
    main_module.addIncludePath(b.path("Sources/src/Anim"));
    main_module.addIncludePath(b.path("Sources/src/Image"));
    main_module.addCSourceFiles(.{
        .files = main_sources,
        .flags = cppflagsForOptimize(optimize),
    });

    return b.addLibrary(.{
        .name = "Main",
        .linkage = .static,
        .root_module = main_module,
    });
}

fn addGame(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    main: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    blitz64: *std.Build.Step.Compile,
    startup_trace: bool,
    renderer: []const u8,
    platform: build_support.PlatformTarget,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) *std.Build.Step.Compile {
    const game_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, game_module, optimize);
    addProjectIncludePaths(b, game_module);
    addLinuxCxxIncludePaths(b, game_module);
    addMsvcIncludePaths(b, game_module, toolchain);
    addMsvcLibraryPaths(b, game_module, toolchain);
    game_module.addIncludePath(b.path("Sources/src/Game"));
    game_module.addIncludePath(sdl_include);
    game_module.addIncludePath(b.path("Sources/src/Main"));
    game_module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    if (startup_trace) game_module.addCMacro("BK_STARTUP_TRACE", "1");
    game_module.addCSourceFiles(.{
        .files = if (target.result.os.tag == .windows) &(game_sources.* ++ windows_game_sources.*) else game_sources,
        .flags = cppflagsGameForOptimize(optimize),
    });
    game_module.linkLibrary(main);
    game_module.linkLibrary(misc);
    game_module.linkLibrary(platform_runtime);
    linkSdlImport(game_module, target, sdl_dynamic);
    game_module.linkLibrary(lualib);
    game_module.linkLibrary(zlib);
    game_module.linkLibrary(randommapgen);
    game_module.linkLibrary(formats);
    game_module.linkLibrary(blitz64);
    if (target.result.os.tag == .windows) {
        game_module.linkSystemLibrary("version", .{});
        game_module.linkSystemLibrary("winmm", .{});
        game_module.linkSystemLibrary("odbc32", .{});
        game_module.linkSystemLibrary("odbccp32", .{});
    }
    if (target.result.os.tag == .macos) {
        // SDLApplication::SetAppIcon talks to AppKit through the Objective-C
        // runtime to give the bare executable a Dock icon.
        game_module.linkSystemLibrary("objc", .{});
        addMacosSysrootPaths(b, game_module, target);
    }
    if (target.result.os.tag == .windows and std.mem.eql(u8, renderer, "legacy")) {
        game_module.linkSystemLibrary("d3d9", .{});
    }
    if (target.result.os.tag == .windows) {
        game_module.linkSystemLibrary("shlwapi", .{});
        game_module.linkSystemLibrary("advapi32", .{});
        game_module.linkSystemLibrary("user32", .{});
        game_module.linkSystemLibrary("gdi32", .{});
        game_module.linkSystemLibrary("shell32", .{});
        linkComSupport(game_module, optimize);
    }
    if (target.result.os.tag == .windows) {
    // Splash screen, icon and bitmap resources: WinFrame.cpp creates the
    // IDD_SPLASH_SCREEN dialog from these — without them the loader shows a
    // bare white window. SplashResources.rc is an ASCII-only extract of
    // Game.rc (whose windows-1251 string tables the resource compiler cannot
    // process); winres.h comes from the SDK um directory.
    game_module.addWin32ResourceFile(.{
        .file = b.path("Sources/src/Game/SplashResources.rc"),
        .include_paths = &.{
            b.path("Sources/src/Game"),
            .{ .cwd_relative = b.fmt("{s}\\um", .{toolchain.windows_sdk_include}) },
            .{ .cwd_relative = b.fmt("{s}\\shared", .{toolchain.windows_sdk_include}) },
        },
    });

    // Game version VERSIONINFO resource. Bump game_version in build.zig then
    // update Sources/src/Game/GameVersion.rc FILEVERSION/PRODUCTVERSION to
    // match.
    game_module.addWin32ResourceFile(.{
        .file = b.path("Sources/src/Game/GameVersion.rc"),
        .include_paths = &.{
            b.path("Sources/src/Game"),
            .{ .cwd_relative = b.fmt("{s}\\um", .{toolchain.windows_sdk_include}) },
            .{ .cwd_relative = b.fmt("{s}\\shared", .{toolchain.windows_sdk_include}) },
        },
    });
    }

    applyLoaderPath(target, game_module);
    const game = b.addExecutable(.{
        .name = "Game",
        .root_module = game_module,
        // UTF-8 as the process's ANSI code page, so the narrow file calls
        // take the engine's UTF-8 paths; ignored off Windows.
        .win32_manifest = b.path("Sources/src/Game/Game.manifest"),
    });
    if (target.result.os.tag == .linux or target.result.os.tag == .macos) {
        // Legacy modules resolve RTTI owned by Main from the executable when
        // they are loaded with RTLD_NOW (for example SBuildingRPGStats).
        // macOS needs the same export set: its module dylibs defer those
        // symbols to load time, so they must be visible in the executable.
        game.rdynamic = true;
    }
    game.subsystem = switch (build_support.subsystem(platform, true)) {
        .windows => .windows,
        .console => .console,
    };
    switch (build_support.entryPoint(platform, true)) {
        .win_main_crt_startup => game.entry = .{ .symbol_name = "WinMainCRTStartup" },
        .main_crt_startup => game.entry = .{ .symbol_name = "mainCRTStartup" },
        .main => {},
    }
    return game;
}

fn addZlib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const zlib_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addLinuxCxxIncludePaths(b, zlib_module);
    addMsvcIncludePaths(b, zlib_module, toolchain);
    zlib_module.addIncludePath(b.path("Sources/src/zlib"));
    // zutil.c routes zcalloc/zcfree to bk_mem_*; the consumers link BkMemory.
    zlib_module.addIncludePath(b.path("Sources/src/BkMemory"));
    zlib_module.addCSourceFiles(.{
        .files = zlib_sources,
        .flags = cflagsForOptimize(optimize),
    });

    const zlib = b.addLibrary(.{
        .name = "zlib",
        .linkage = .static,
        .root_module = zlib_module,
    });

    return zlib;
}

fn addLibpng(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    zlib: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const libpng_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addLinuxCxxIncludePaths(b, libpng_module);
    addMsvcIncludePaths(b, libpng_module, toolchain);
    libpng_module.addIncludePath(b.path("Sources/src/libpng"));
    libpng_module.addIncludePath(b.path("Sources/src/zlib"));
    // pngmem.c routes png_malloc_default/png_free_default to bk_mem_*.
    libpng_module.addIncludePath(b.path("Sources/src/BkMemory"));
    libpng_module.addCSourceFiles(.{
        .files = libpng_sources,
        .flags = cflagsForOptimize(optimize),
    });
    libpng_module.linkLibrary(zlib);

    return b.addLibrary(.{
        .name = "libpng",
        .linkage = .static,
        .root_module = libpng_module,
    });
}

fn addMisc(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    sdl_include: std.Build.LazyPath,
) *std.Build.Step.Compile {
    const misc_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, misc_module);
    addMsvcIncludePaths(b, misc_module, toolchain);
    misc_module.addIncludePath(b.path("Sources/src/Misc"));
    misc_module.addIncludePath(b.path("Sources/src/zlib"));
    misc_module.addIncludePath(sdl_include);
    var misc_flags: std.ArrayListUnmanaged([]const u8) = .empty;
    misc_flags.appendSlice(b.allocator, cppflagsForOptimize(optimize)) catch @panic("OOM");
    misc_flags.append(b.allocator, "-std=c++17") catch @panic("OOM");
    misc_module.addCSourceFiles(.{
        .files = misc_sources,
        .flags = misc_flags.items,
    });
    return b.addLibrary(.{
        .name = "Misc",
        .linkage = .static,
        .root_module = misc_module,
    });
}

fn addImage(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    zlib: *std.Build.Step.Compile,
    libpng: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const image_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, image_module, optimize);
    addProjectIncludePaths(b, image_module);
    addMsvcIncludePaths(b, image_module, toolchain);
    addMsvcLibraryPaths(b, image_module, toolchain);
    image_module.addIncludePath(b.path("Sources/src/Image"));
    image_module.addIncludePath(b.path("Sources/src/zlib"));
    image_module.addIncludePath(b.path("Sources/src/libpng"));
    image_module.addCSourceFiles(.{
        .files = image_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    image_module.linkLibrary(misc);
    image_module.linkLibrary(platform_runtime);
    linkSdlImport(image_module, target, sdl_dynamic);
    image_module.linkLibrary(libpng);
    image_module.linkLibrary(zlib);
    if (target.result.os.tag == .windows) image_module.linkSystemLibrary("user32", .{});

    applyLoaderPath(target, image_module);
    addSharedObjectFinalizer(b, target, image_module);
    return b.addLibrary(.{
        .name = "Image",
        .linkage = .dynamic,
        .root_module = image_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/Image/Image.def") else null,
    });
}

fn addLuaLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const lualib_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, lualib_module);
    addMsvcIncludePaths(b, lualib_module, toolchain);
    lualib_module.addIncludePath(b.path("Sources/src/LuaLib"));
    lualib_module.addIncludePath(b.path("Sources/src/LuaLib/LuaSrc"));
    // lmem.c routes luaM_realloc to bk_mem_*; every copy of the file forwards to the one allocator.
    lualib_module.addIncludePath(b.path("Sources/src/BkMemory"));
    lualib_module.addCSourceFiles(.{
        .files = lualib_c_sources,
        .flags = cflagsForOptimize(optimize),
    });
    lualib_module.addCSourceFiles(.{
        .files = lualib_cpp_sources,
        .flags = cppflagsForOptimize(optimize),
    });

    return b.addLibrary(.{
        .name = "LuaLib",
        .linkage = .static,
        .root_module = lualib_module,
    });
}

fn addNet(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const net_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, net_module, optimize);
    addProjectIncludePaths(b, net_module);
    addMsvcIncludePaths(b, net_module, toolchain);
    addMsvcLibraryPaths(b, net_module, toolchain);
    net_module.addIncludePath(b.path("Sources/src/Net"));
    net_module.addIncludePath(b.path("Sources/src/StreamIO"));
    net_module.addCSourceFiles(.{
        .files = net_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    net_module.linkLibrary(misc);
    net_module.linkLibrary(platform_runtime);
    linkSdlImport(net_module, target, sdl_dynamic);
    if (target.result.os.tag == .windows) {
        net_module.linkSystemLibrary("ws2_32", .{});
        net_module.linkSystemLibrary("odbc32", .{});
        net_module.linkSystemLibrary("odbccp32", .{});
    }

    applyLoaderPath(target, net_module);
    addSharedObjectFinalizer(b, target, net_module);
    return b.addLibrary(.{
        .name = "Net",
        .linkage = .dynamic,
        .root_module = net_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/Net/net.def") else null,
    });
}

fn addInput(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const input_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, input_module, optimize);
    addProjectIncludePaths(b, input_module);
    addMsvcIncludePaths(b, input_module, toolchain);
    addMsvcLibraryPaths(b, input_module, toolchain);
    input_module.addIncludePath(b.path("Sources/src/Input"));
    input_module.addCMacro("BK_INPUT_EVENT_ONLY", "1");
    // Cache-buster (S04/T08a): the input module's header dependency on
    // Misc/Basic.h was not invalidating its compile, leaving a stale
    // CInputBinder in the staged DLL. Bump this macro when a header-only
    // edit fails to reach this module's binary.
    input_module.addCMacro("BK_INPUT_BUILD_INCREMENT", "1");
    input_module.addCSourceFiles(.{
        .files = input_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    input_module.linkLibrary(misc);
    input_module.linkLibrary(platform_runtime);
    linkSdlImport(input_module, target, sdl_dynamic);
    if (target.result.os.tag == .windows) {
        input_module.linkSystemLibrary("winmm", .{});
        input_module.linkSystemLibrary("dinput8", .{});
        input_module.linkSystemLibrary("dxguid", .{});
        input_module.linkSystemLibrary("user32", .{});
        input_module.linkSystemLibrary("odbc32", .{});
        input_module.linkSystemLibrary("odbccp32", .{});
        linkComSupport(input_module, optimize);
    }

    applyLoaderPath(target, input_module);
    addSharedObjectFinalizer(b, target, input_module);
    return b.addLibrary(.{
        .name = "Input",
        .linkage = .dynamic,
        .root_module = input_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/Input/Input.def") else null,
    });
}

fn addInputModuleTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
    input: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Input"));
    // SDL_Quit at the end, on the same SDL the module loaded, as in the SFX module test.
    module.addIncludePath(sdl_include);
    linkSdlImport(module, target, sdl_dynamic);
    module.addCSourceFiles(.{ .files = &.{ "tools/zig/input_module_test.cpp" }, .flags = if (target.result.os.tag == .windows) cppflagsForOptimize(optimize) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    module.linkLibrary(misc);
    module.linkLibrary(platform_runtime);
    const exe = b.addExecutable(.{ .name = "input-module-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("zig-out/bin"));
    addPathDir(run, rootPath(b, "zig-out/bin"));
    // The test executable itself needs libBkMemory before it loads Input; the Linux and macOS
    // loaders find it only through their library path, as for the net-module and SFX tests.
    if (target.result.os.tag == .linux) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    if (target.result.os.tag == .macos) run.setEnvironmentVariable("DYLD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    run.addArg(if (target.result.os.tag == .windows) rootPath(b, "zig-out/bin/Input.dll") else if (target.result.os.tag == .macos) rootPath(b, "zig-out/lib/libInput.dylib") else rootPath(b, "zig-out/lib/libInput.so"));
    const step = b.step("test-input-module", "Load and exercise the real Input module factory lifecycle");
    step.dependOn(&b.addInstallArtifact(input, .{}).step);
    step.dependOn(&b.addInstallArtifact(misc, .{}).step);
    step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addFormats(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const formats_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, formats_module);
    addMsvcIncludePaths(b, formats_module, toolchain);
    formats_module.addIncludePath(b.path("Sources/src/Formats"));
    formats_module.addIncludePath(b.path("Sources/src/Image"));
    formats_module.addIncludePath(b.path("Sources/src/Anim"));
    formats_module.addIncludePath(b.path("Sources/src/Common"));
    formats_module.addCSourceFiles(.{
        .files = formats_sources,
        .flags = cppflagsForOptimize(optimize),
    });

    return b.addLibrary(.{
        .name = "Formats",
        .linkage = .static,
        .root_module = formats_module,
    });
}

fn addMapFile(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const map_file_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, map_file_module);
    addMsvcIncludePaths(b, map_file_module, toolchain);
    map_file_module.addIncludePath(b.path("Sources/src/Formats"));
    map_file_module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    map_file_module.addIncludePath(b.path("Sources/src/Common"));
    map_file_module.addIncludePath(b.path("Sources/src/Main"));
    map_file_module.addIncludePath(b.path("Sources/src/Image"));
    map_file_module.addCSourceFiles(.{
        .files = &.{ "Sources/src/MapFile/MapFile.cpp", "Sources/src/MapFile/MapEquivalence.cpp", "Sources/src/MapFile/MapOverlay.cpp", "Sources/src/MapFile/MapRecords.cpp", "Sources/src/MapFile/MapGeometry.cpp" },
        .flags = cppflagsForOptimize(optimize),
    });
    return b.addLibrary(.{
        .name = "MapFile",
        .linkage = .static,
        .root_module = map_file_module,
    });
}

fn addEditorBridge(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    // The engine's own object layer, CWorldBase, which world.cpp subclasses the
    // way the MFC editor's frame does. GameTT links the same static library.
    common: *std.Build.Step.Compile,
    // The headers only: BkEditorStart reads the window's size to set the mode.
    // Whatever links the bridge links SDL, as editor-bridge-test does.
    sdl_include: std.Build.LazyPath,
) *std.Build.Step.Compile {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    addProjectIncludePaths(b, module);
    addMsvcIncludePaths(b, module, toolchain);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src/Formats"));
    module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    // Scene/SceneScreenScale.h's own bare #include "Globals.h" resolves
    // relative to Scene's directory first, same as every other module that
    // includes it (build.zig's Scene target carries this path too) - without
    // it, the zoom bridge's #include "../Scene/SceneScreenScale.h" fails to
    // find Globals.h even though StdAfx.h already pulls the same header in
    // through its own relative "../StreamIO/Globals.h" include.
    module.addIncludePath(b.path("Sources/src/StreamIO"));
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/EditorBridge/bridge.cpp",
            "Sources/src/EditorBridge/session.cpp",
            "Sources/src/EditorBridge/session_records.cpp",
            "Sources/src/EditorBridge/session_terrain.cpp",
            "Sources/src/EditorBridge/session_vso.cpp",
            "Sources/src/EditorBridge/session_groups.cpp",
            "Sources/src/EditorBridge/catalogue.cpp",
            "Sources/src/EditorBridge/filters.cpp",
            "Sources/src/EditorBridge/session_rmg.cpp",
            "Sources/src/EditorBridge/session_fields.cpp",
            "Sources/src/EditorBridge/session_layers.cpp",
            "Sources/src/EditorBridge/world.cpp",
            // S04 T01: the resource bridge's C ABI, stubbed today, filled in
            // by T02..T06. One archive beside bridge.cpp so a resource editor
            // process links EditorBridge and gets both ABIs.
            "Sources/src/EditorBridge/resource_bridge.cpp",
            // S04 T02: ResourceModel's Project+Tree model, pulled into the
            // bridge archive so resource_bridge.cpp links against Load, Save,
            // CTreeItemFactory and the typed root classes without needing a
            // separate static library. The test tiers that already compile
            // these sources into their own executables (test-resource-model,
            // -references, -fidelity) continue to do so; the compile cost
            // of a second copy is negligible against the integration shape
            // this archive gives the resource bridge.
            "Sources/src/ResourceModel/combos.cpp",
            "Sources/src/ResourceModel/factory.cpp",
            "Sources/src/ResourceModel/future_blob.cpp",
            "Sources/src/ResourceModel/key_frame_tree_item.cpp",
            "Sources/src/ResourceModel/localization.cpp",
            "Sources/src/ResourceModel/localization_item.cpp",
            "Sources/src/ResourceModel/editor_env.cpp",
            "Sources/src/ResourceModel/exporter.cpp",
            "Sources/src/ResourceModel/grid_projection.cpp",
            "Sources/src/ResourceModel/mfc_value.cpp",
            "Sources/src/ResourceModel/project.cpp",
            "Sources/src/ResourceModel/references.cpp",
            "Sources/src/ResourceModel/tree_item.cpp",
            "Sources/src/ResourceModel/ui_screen.cpp",
            "Sources/src/ResourceModel/variant.cpp",
            "Sources/src/ResourceModel/xml.cpp",
            "Sources/src/ResourceModel/items/stats_item.cpp",
            "Sources/src/ResourceModel/items/ai_tiles.cpp",
            "Sources/src/ResourceModel/items/bridge/bridge.cpp",
            "Sources/src/ResourceModel/items/building/building.cpp",
            "Sources/src/ResourceModel/items/campaign/campaign.cpp",
            "Sources/src/ResourceModel/items/chapter/chapter.cpp",
            "Sources/src/ResourceModel/items/effect/effect.cpp",
            "Sources/src/ResourceModel/items/fence/fence.cpp",
            "Sources/src/ResourceModel/items/gui/gui.cpp",
            "Sources/src/ResourceModel/items/infantry/infantry.cpp",
            "Sources/src/ResourceModel/items/medal/medal.cpp",
            "Sources/src/ResourceModel/items/mesh/mesh.cpp",
            "Sources/src/ResourceModel/items/mine/mine.cpp",
            "Sources/src/ResourceModel/items/mission/mission.cpp",
            "Sources/src/ResourceModel/items/object/object.cpp",
            "Sources/src/ResourceModel/items/particle/particle.cpp",
            "Sources/src/ResourceModel/items/river3d/river3d.cpp",
            "Sources/src/ResourceModel/items/road3d/road3d.cpp",
            "Sources/src/ResourceModel/items/sprite/sprite.cpp",
            "Sources/src/ResourceModel/items/squad/squad.cpp",
            "Sources/src/ResourceModel/items/tileset/tileset.cpp",
            "Sources/src/ResourceModel/items/trench/trench.cpp",
            "Sources/src/ResourceModel/items/weapon/weapon.cpp",
            // S06: the stats exporters. They write through the engine's
            // CTreeAccessor and stats structs, so they live here and not in
            // resource_model_sources, which the engine-free model tests build.
            "Sources/src/ResourceModel/items/stats_export.cpp",
            "Sources/src/ResourceModel/image_export.cpp",
            "Sources/src/ResourceModel/compose.cpp",
            "Sources/src/ResourceModel/anim_names.cpp",
            "Sources/src/ResourceModel/items/weapon/weapon_export.cpp",
            "Sources/src/ResourceModel/items/mine/mine_export.cpp",
            "Sources/src/ResourceModel/items/medal/medal_export.cpp",
            "Sources/src/ResourceModel/items/chapter/chapter_export.cpp",
            "Sources/src/ResourceModel/items/campaign/campaign_export.cpp",
            "Sources/src/ResourceModel/items/mission/mission_export.cpp",
            "Sources/src/ResourceModel/items/gui/gui_export.cpp",
            "Sources/src/ResourceModel/items/trench/trench_export.cpp",
            "Sources/src/ResourceModel/items/squad/squad_export.cpp",
            "Sources/src/ResourceModel/items/sprite/sprite_export.cpp",
            "Sources/src/ResourceModel/items/infantry/infantry_export.cpp",
            "Sources/src/ResourceModel/items/mesh/mesh_export.cpp",
            "Sources/src/ResourceModel/items/object/object_export.cpp",
            "Sources/src/ResourceModel/items/fence/fence_export.cpp",
            "Sources/src/ResourceModel/items/building/building_export.cpp",
            "Sources/src/ResourceModel/items/bridge/bridge_export.cpp",
            "Sources/src/ResourceModel/items/particle/particle_export.cpp",
            "Sources/src/ResourceModel/items/effect/effect_export.cpp",
            "Sources/src/ResourceModel/items/road3d/road3d_export.cpp",
            "Sources/src/ResourceModel/items/river3d/river3d_export.cpp",
            "Sources/src/ResourceModel/items/tileset/tileset_export.cpp",
        },
        .flags = cppflagsForOptimize(optimize),
    });
    module.linkLibrary(common);
    return b.addLibrary(.{
        .name = "EditorBridge",
        .linkage = .static,
        .root_module = module,
    });
}

fn addAnim(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const anim_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, anim_module, optimize);
    addProjectIncludePaths(b, anim_module);
    addMsvcIncludePaths(b, anim_module, toolchain);
    addMsvcLibraryPaths(b, anim_module, toolchain);
    anim_module.addIncludePath(b.path("Sources/src/Anim"));
    anim_module.addIncludePath(b.path("Sources/src/Formats"));
    anim_module.addCSourceFiles(.{
        .files = anim_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    anim_module.linkLibrary(misc);
    anim_module.linkLibrary(platform_runtime);
    linkSdlImport(anim_module, target, sdl_dynamic);
    anim_module.linkLibrary(formats);
    if (target.result.os.tag == .windows) {
        anim_module.linkSystemLibrary("odbc32", .{});
        anim_module.linkSystemLibrary("odbccp32", .{});
    }
    if (target.result.os.tag == .windows) linkComSupport(anim_module, optimize);

    applyLoaderPath(target, anim_module);
    addSharedObjectFinalizer(b, target, anim_module);
    return b.addLibrary(.{
        .name = "Anim",
        .linkage = .dynamic,
        .root_module = anim_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/Anim/Animation.def") else null,
    });
}

fn addCommon(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    const common_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    addProjectIncludePaths(b, common_module);
    addMsvcIncludePaths(b, common_module, toolchain);
    common_module.addIncludePath(b.path("Sources/src/Common"));
    common_module.addIncludePath(b.path("Sources/src/AILogic"));
    common_module.addIncludePath(b.path("Sources/src/GameTT"));
    common_module.addIncludePath(b.path("Sources/src/Main"));
    common_module.addIncludePath(b.path("Sources/src/GFX"));
    common_module.addIncludePath(b.path("Sources/src/SFX"));
    common_module.addIncludePath(b.path("Sources/src/Input"));
    common_module.addIncludePath(b.path("Sources/src/Scene"));
    common_module.addIncludePath(b.path("Sources/src/UI"));
    common_module.addIncludePath(b.path("Sources/src/Anim"));
    common_module.addIncludePath(b.path("Sources/src/Image"));
    common_module.addIncludePath(b.path("Sources/src/StreamIO"));
    common_module.addCSourceFiles(.{
        .files = common_sources,
        .flags = cppflagsForOptimize(optimize),
    });

    return b.addLibrary(.{
        .name = "Common",
        .linkage = .static,
        .root_module = common_module,
    });
}

fn addUI(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    common: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const ui_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, ui_module, optimize);
    addProjectIncludePaths(b, ui_module);
    addMsvcIncludePaths(b, ui_module, toolchain);
    addMsvcLibraryPaths(b, ui_module, toolchain);
    ui_module.addIncludePath(b.path("Sources/src/UI"));
    ui_module.addIncludePath(b.path("Sources/src/Common"));
    ui_module.addIncludePath(b.path("Sources/src/LuaLib"));
    ui_module.addIncludePath(b.path("Sources/src/LuaLib/LuaSrc"));
    ui_module.addIncludePath(b.path("Sources/src/Image"));
    ui_module.addIncludePath(b.path("Sources/src/Input"));
    ui_module.addIncludePath(b.path("Sources/src/GFX"));
    ui_module.addIncludePath(b.path("Sources/src/SFX"));
    ui_module.addIncludePath(b.path("Sources/src/Scene"));
    ui_module.addIncludePath(b.path("Sources/src/Main"));
    ui_module.addCSourceFiles(.{
        .files = ui_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    ui_module.linkLibrary(misc);
    ui_module.linkLibrary(platform_runtime);
    linkSdlImport(ui_module, target, sdl_dynamic);
    ui_module.linkLibrary(common);
    ui_module.linkLibrary(lualib);
    if (target.result.os.tag == .windows) {
        ui_module.linkSystemLibrary("odbc32", .{});
        ui_module.linkSystemLibrary("odbccp32", .{});
    }
    if (target.result.os.tag == .windows) linkComSupport(ui_module, optimize);

    applyLoaderPath(target, ui_module);
    addSharedObjectFinalizer(b, target, ui_module);
    return b.addLibrary(.{
        .name = "UI",
        .linkage = .dynamic,
        .root_module = ui_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/UI/UI.def") else null,
    });
}

fn addSFX(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    common: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const sfx_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, sfx_module, optimize);
    addProjectIncludePaths(b, sfx_module);
    addMsvcIncludePaths(b, sfx_module, toolchain);
    addMsvcLibraryPaths(b, sfx_module, toolchain);
    sfx_module.addIncludePath(b.path("Sources/src/SFX"));
    sfx_module.addIncludePath(b.path("Sources/src/Common"));
    sfx_module.addIncludePath(b.path("Sources/src/StreamIO"));
    sfx_module.addIncludePath(b.path("Sources/src/Main"));
    sfx_module.addIncludePath(b.path("Sources/sdk/miniaudio"));
    sfx_module.addIncludePath(b.path("Sources/sdk/xiph/ogg-1.3.5/include"));
    sfx_module.addIncludePath(b.path("Sources/sdk/xiph/vorbis-1.3.7/include"));
    sfx_module.addIncludePath(b.path("Sources/sdk/xiph/vorbis-1.3.7/lib"));
    sfx_module.addCSourceFiles(.{
        .files = sfx_cpp_sources,
        .flags = cppflagsSfxForOptimize(optimize),
    });
    sfx_module.addCSourceFiles(.{
        .files = sfx_c_sources,
        .flags = cflagsSfxForOptimize(optimize),
    });
    sfx_module.linkLibrary(misc);
    sfx_module.linkLibrary(platform_runtime);
    linkSdlImport(sfx_module, target, sdl_dynamic);
    sfx_module.linkLibrary(common);
    if (target.result.os.tag == .windows) {
        sfx_module.linkSystemLibrary("winmm", .{});
        sfx_module.linkSystemLibrary("odbc32", .{});
        sfx_module.linkSystemLibrary("odbccp32", .{});
        linkComSupport(sfx_module, optimize);
    }

    applyLoaderPath(target, sfx_module);
    addSharedObjectFinalizer(b, target, sfx_module);
    return b.addLibrary(.{
        .name = "SFX",
        .linkage = .dynamic,
        .root_module = sfx_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/SFX/Sound.def") else null,
    });
}

/// Proves the hooked C libraries (zlib, libpng, Lua, SDL) allocate through
/// BkMemory: the exe takes live count and bytes before, during and after each
/// library operation and fails by library name. It links the same static
/// libraries the engine does, so a library still on the CRT shows no delta.
fn addBkMemoryCSourcesTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    platform: build_support.PlatformTarget,
    toolchain: ToolchainIncludes,
    optimize: std.builtin.OptimizeMode,
    test_mode: build_support.TestMode,
    zlib: *std.Build.Step.Compile,
    libpng: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    const exe = addBkMemoryTestModule(b, target, platform, toolchain, optimize, null, "bk-memory-c-sources-test", "tools/zig/bk_memory_c_sources_test.cpp");
    const module = exe.root_module;
    module.addIncludePath(b.path("Sources/src/zlib"));
    module.addIncludePath(b.path("Sources/src/libpng"));
    module.addIncludePath(b.path("Sources/src/LuaLib/LuaSrc"));
    module.addIncludePath(sdl_include);
    module.linkLibrary(libpng);
    module.linkLibrary(zlib);
    module.linkLibrary(lualib);
    linkSdlImport(module, target, sdl_dynamic);
    const step = b.step("test-bk-memory-c-sources", "Prove zlib, libpng, Lua and SDL allocate through BkMemory (live count and bytes per library)");
    step.dependOn(&exe.step);
    if (test_mode == .run) {
        const run = b.addRunArtifact(exe);
        // BK_MEM_REPORT=1 so a block the test itself leaks fails the run too.
        run.setEnvironmentVariable("BK_MEM_REPORT", "1");
        addPathDir(run, rootPath(b, "zig-out/bin"));
        run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
        run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
        run.expectExitCode(0);
        step.dependOn(&run.step);
    }
}

fn addSfxModuleTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
    sfx: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    options_bridge: *std.Build.Step.Compile,
    streamio_zig: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntimeEngine(b, module, .debug);
    module.addCSourceFile(.{ .file = b.path("tools/zig/sfx_module_test.cpp"), .flags = cppflagsForTarget(target, .debug) });
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/SFX"));
    module.linkLibrary(misc);
    module.linkLibrary(platform_runtime);
    // SDL_Quit at the end, on the same SDL the module loaded.
    linkSdlImport(module, target, sdl_dynamic);
    if (target.result.os.tag == .windows) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
    }
    const exe = b.addExecutable(.{ .name = "sfx-module-test", .root_module = module });
    if (target.result.os.tag == .windows) {
        exe.subsystem = .console;
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const run = b.addRunArtifact(exe);
    run.setCwd(b.path("."));
    // The module test hosts StreamIOOptionsAbi, whose leaks are fixed; a block of ours left
    // fails this tier like the others.
    setLeakReportStrict(run);
    run.addArg(if (target.result.os.tag == .windows) "zig-out/bin/SFX.dll" else if (target.result.os.tag == .macos) "zig-out/lib/libSFX.dylib" else "zig-out/lib/libSFX.so");
    addPathDir(run, rootPath(b, "zig-out/bin"));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    // dyld ignores LD_LIBRARY_PATH: without this the module's own
    // CGlobalsLoader cannot find libStreamIO, the singleton stays null and
    // CSoundEngine::Init crashes reading a global var.
    if (target.result.os.tag == .macos) run.setEnvironmentVariable("DYLD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    run.step.dependOn(&b.addInstallArtifact(sfx, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(options_bridge, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(streamio_zig, .{}).step);
    const step = b.step("test-sfx-module", "Load the real SFX module and verify its lifecycle contract");
    step.dependOn(&run.step);
}

fn addGFX(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
) *std.Build.Step.Compile {
    const gfx_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    linkEngineCxxRuntimeEngine(b, gfx_module, optimize);
    addProjectIncludePaths(b, gfx_module);
    addMsvcIncludePaths(b, gfx_module, toolchain);
    addMsvcLibraryPaths(b, gfx_module, toolchain);
    gfx_module.addIncludePath(b.path("Sources/src/GFX"));
    gfx_module.addIncludePath(b.path("Sources/src/Image"));
    gfx_module.addIncludePath(b.path("Sources/src/Anim"));
    gfx_module.addCSourceFiles(.{
        .files = gfx_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    gfx_module.linkLibrary(misc);
    gfx_module.linkLibrary(platform_runtime);
    linkSdlImport(gfx_module, target, sdl_dynamic);
    gfx_module.linkLibrary(formats);
    if (target.result.os.tag == .windows) {
        gfx_module.linkSystemLibrary("d3d9", .{});
        gfx_module.linkSystemLibrary("dxguid", .{});
        gfx_module.linkSystemLibrary("user32", .{});
        gfx_module.linkSystemLibrary("gdi32", .{});
        gfx_module.linkSystemLibrary("odbc32", .{});
        gfx_module.linkSystemLibrary("odbccp32", .{});
        linkComSupport(gfx_module, optimize);
    }

    applyLoaderPath(target, gfx_module);
    addSharedObjectFinalizer(b, target, gfx_module);
    return b.addLibrary(.{
        .name = "GFX",
        .linkage = .dynamic,
        .root_module = gfx_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/GFX/GFX.def") else null,
    });
}

fn addGFXGPU(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    gfx_gpu_zig: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) *std.Build.Step.Compile {
    const gfx_gpu_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    if (target.result.os.tag == .macos) {
        // gfx_gpu_zig links BkMemory too, and on macOS the second link is a
        // second LC_LOAD_DYLIB for @rpath/libBkMemory.dylib, which dyld on
        // macOS 26 rejects ("duplicate linked dylib", the same as SDL3 below):
        // the game then runs without a renderer. Take only new/delete here.
        addEngineCxxNewDelete(b, gfx_gpu_module, optimize, cppflagsForTarget(target, optimize));
    } else {
        linkEngineCxxRuntimeEngine(b, gfx_gpu_module, optimize);
    }
    addProjectIncludePaths(b, gfx_gpu_module);
    addMsvcIncludePaths(b, gfx_gpu_module, toolchain);
    addMsvcLibraryPaths(b, gfx_gpu_module, toolchain);
    gfx_gpu_module.addIncludePath(b.path("Sources/src/GFX"));
    gfx_gpu_module.addIncludePath(b.path("Sources/src/GFXGPU"));
    gfx_gpu_module.addCSourceFiles(.{
        .files = gfx_gpu_sources,
        .flags = cppflagsForOptimize(optimize),
    });
    gfx_gpu_module.linkLibrary(misc);
    gfx_gpu_module.linkLibrary(platform_runtime);
    gfx_gpu_module.linkLibrary(formats);
    gfx_gpu_module.linkLibrary(gfx_gpu_zig);
    gfx_gpu_module.addIncludePath(b.path("Sources/src/BkText"));
    gfx_gpu_module.linkLibrary(addBkTextLib(b, target, optimize, toolchain));
    if (target.result.os.tag == .macos) {
        // gfx_gpu_zig already links SDL3, so linking it again here emits a
        // second LC_LOAD_DYLIB for @rpath/libSDL3.dylib. ELF tolerates the
        // duplicate DT_NEEDED, but dyld rejects the image outright
        // ("duplicate linked dylib"), so take only the headers here.
        gfx_gpu_module.addIncludePath(sdl_include);
    } else {
        linkSdlRuntime(gfx_gpu_module, target, sdl_dynamic, sdl_include);
    }
    if (target.result.os.tag == .windows) {
        gfx_gpu_module.linkSystemLibrary("user32", .{});
        gfx_gpu_module.linkSystemLibrary("gdi32", .{});
    }

    applyLoaderPath(target, gfx_gpu_module);
    addSharedObjectFinalizer(b, target, gfx_gpu_module);
    return b.addLibrary(.{
        .name = "GFXGPU",
        .linkage = .dynamic,
        .root_module = gfx_gpu_module,
        .win32_module_definition = if (target.result.os.tag == .windows) b.path("Sources/src/GFXGPU/GFXGPU.def") else null,
    });
}

fn addGfxGpuZig(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    sdl3: *std.Build.Module,
) *std.Build.Step.Compile {
    const gfx_gpu_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/GFXGPU/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "sdl3", .module = sdl3 }},
    });
    applyLoaderPath(target, gfx_gpu_module);
    // libGfxGpuZig.so links BkMemory itself on Linux; elsewhere the static
    // library's consumers get the link through the module.
    linkBkMemoryAllocator(b, gfx_gpu_module, false);

    return b.addLibrary(.{
        .name = "GfxGpuZig",
        .linkage = if (target.result.os.tag == .linux) .dynamic else .static,
        .root_module = gfx_gpu_module,
    });
}

// Dear ImGui (docking branch) with the dear_bindings C API and the SDL3 +
// SDL GPU backends, for the portable editors. Static: it lives inside the
// editor executable and shares the one dynamic SDL3 the game ships.
/// The Zig module over an editor-imgui archive: its translated headers and the archive.
fn editorImguiModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, toolchain: ToolchainIncludes, archive: *std.Build.Step.Compile) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/kit/imgui/imgui.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "imgui_c", .module = addTranslatedHeaders(b, target, optimize, toolchain, &.{ "cimgui.h", "imgui_backend.h" }, &.{ b.path("vendor/dcimgui/src-docking"), b.path("Sources/editor/kit/imgui") }) }},
    });
    module.addIncludePath(b.path("vendor/dcimgui/src-docking"));
    module.addIncludePath(b.path("Sources/editor/kit/imgui"));
    // cimgui.h includes <assert.h>. A consumer that does not link libc
    // (MapEditor, whose CRT is the engine's) gets no libc headers from Zig for
    // its @cImport on MSVC, so name the MSVC and UCRT ones here.
    addMsvcIncludePaths(b, module, toolchain);
    module.linkLibrary(archive);
    return module;
}

/// Which programs an editor-imgui archive is linked into, which on MSVC decides its CRT. Since
/// M002 the archive holds the HarfBuzz shaper and the Devanagari loader, which use the C++
/// standard library, so its objects carry the CRT's _ITERATOR_DEBUG_LEVEL and must match
/// their program's: `plain` for the Zig programs and tests, which link Zig's static release
/// CRT (and libcpmt through HarfBuzz), `dll_crt` for the three editors, which link the DLL
/// CRT of the build mode (the debug one in Debug): the Map and Resource Editors for the
/// engine, ELK for hunspell. Elsewhere the two are the same build.
const EditorImguiFlavour = enum { plain, dll_crt };

fn addEditorImgui(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    sdl_include: std.Build.LazyPath,
    flavour: EditorImguiFlavour,
) *std.Build.Step.Compile {
    const dll_crt = target.result.abi == .msvc and flavour == .dll_crt;
    // Zig links the release CRT for an MSVC target even in Debug, so the plain C++ objects
    // are built against the release CRT too: a debug build here references the debug CRT
    // and the two cannot be linked together. The dll_crt flavour follows the build's mode.
    const cxx_optimize = if (target.result.abi == .msvc and !dll_crt) .fast else optimize;
    const module = b.createModule(.{
        .target = target,
        .optimize = cxx_optimize,
    });
    module.addIncludePath(b.path("vendor/dcimgui/src-docking"));
    module.addIncludePath(b.path("vendor/dcimgui/backends"));
    module.addIncludePath(b.path("Sources/editor/kit/imgui"));
    // The Devanagari font loader in imgui_backend.cpp shapes with HarfBuzz.
    module.addIncludePath(b.path("Sources/src/FontAtlas"));
    module.addIncludePath(b.path("vendor/harfbuzz/src"));
    module.addIncludePath(sdl_include);
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    // ImGui's default IME hook (imgui.cpp Platform_SetImeDataFn_DefaultImpl)
    // needs imm32. Naming it here lets every consumer, the test tiers that
    // compile for the host included, resolve it with the SDK library paths above.
    if (target.result.os.tag == .windows) module.linkSystemLibrary("imm32", .{});
    // On MSVC the CRT is the consumer's business: Zig links its own libc into
    // the Zig programs that use this library, and naming the MSVC CRT here as
    // well links two of them (duplicate _cexit, _wctype, ...).
    // On Linux the C++ runtime is the host's shared libstdc++ and libgcc_s,
    // which a static archive cannot hold as members (LLD rejects them); the
    // consuming executable links them itself, so only libc is named here.
    if (target.result.os.tag == .linux) {
        module.link_libc = true;
    } else if (target.result.abi != .msvc or dll_crt) linkMsvcRuntime(module, optimize);
    module.addCSourceFiles(.{
        .files = &.{
            "vendor/dcimgui/src-docking/imgui.cpp",
            "vendor/dcimgui/src-docking/imgui_demo.cpp",
            "vendor/dcimgui/src-docking/imgui_draw.cpp",
            "vendor/dcimgui/src-docking/imgui_tables.cpp",
            "vendor/dcimgui/src-docking/imgui_widgets.cpp",
            "vendor/dcimgui/src-docking/cimgui.cpp",
            "vendor/dcimgui/backends/imgui_impl_sdl3.cpp",
            "vendor/dcimgui/backends/imgui_impl_sdlgpu3.cpp",
            "Sources/editor/kit/imgui/imgui_backend.cpp",
            "Sources/src/FontAtlas/Shaper.cpp",
        },
        // Plain C++17 everywhere: the project's MSVC flag set selects the DLL
        // CRT (-D_MT -D_DLL), which does not match the CRT Zig links into the
        // Zig programs that consume this library. ImGui needs none of it.
        // On MSVC the thread-safe static initialisers are left out (ImGui runs on
        // one thread) because their helpers live in the CRT, which the Zig test
        // tiers do not link; msvc_fltused.c stands in for the CRT's _fltused.
        // The dll_crt flavour takes the engine's flag set, the DLL CRT of its mode included.
        .flags = if (dll_crt) cppflagsForTarget(target, optimize) else if (target.result.abi == .msvc) &.{ "-std=c++17", "-fno-threadsafe-statics" } else &.{"-std=c++17"},
    });
    if (target.result.abi == .msvc and !dll_crt) module.addCSourceFile(.{ .file = b.path("Sources/editor/kit/imgui/msvc_fltused.c") });
    // HarfBuzz to match: the DLL CRT build for the dll_crt flavour, the static release one
    // (no _DEBUG, libcpmt) for the plain flavour on MSVC.
    module.linkLibrary(addHarfBuzz(b, target, optimize, toolchain, if (target.result.abi == .msvc and !dll_crt) .static else .dll));
    return b.addLibrary(.{ .name = if (dll_crt) "editor-imgui-dll-crt" else "editor-imgui", .linkage = .static, .root_module = module });
}

/// Hunspell (vendor/hunspell, D-11), ELK's spell checker, as a static
/// library: the C API in `hunspell.h` is all ELK calls. On MSVC it is built
/// for the DLL CRT of its consumer's mode, which ELK links like the other
/// editors; libc only on Linux (the consumer links libstdc++), the C++ runtime
/// named on macOS.
fn addHunspell(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    /// The CRT its consumer links on MSVC: .dll for ELK (the editors' recipe,
    /// linkMsvcRuntime), .static for test-elk-app, whose host editor kit links
    /// Zig's libc, the static release CRT.
    crt: enum { dll, static },
) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    module.addIncludePath(b.path("vendor/hunspell/src/hunspell"));
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    // On MSVC as the engine's own C++ libraries: linkMsvcRuntime names the DLL
    // CRT, and without it the C++ sources pulled in Zig's libc, the static CRT,
    // whose _cexit and friends collided with ucrtd in ELK's link.
    if (target.result.os.tag == .linux) {
        module.link_libc = true;
    } else if (target.result.abi != .msvc or crt == .dll) {
        linkMsvcRuntime(module, optimize);
    } else {
        // Zig's libc and the C++ runtime that matches it (static, release).
        module.link_libc = true;
        module.linkSystemLibrary("libcpmt", .{});
    }
    // Compiled for the CRT `crt` names: for the DLL one -D_MT -D_DLL (and
    // -D_DEBUG in Debug), or its objects record the static release CRT and the
    // link fails with "/failifmismatch: RuntimeLibrary" (main run 39086936588).
    module.addCSourceFiles(.{
        .root = b.path("vendor/hunspell/src/hunspell"),
        .files = &.{
            "affentry.cxx",
            "affixmgr.cxx",
            "csutil.cxx",
            "filemgr.cxx",
            "hashmgr.cxx",
            "hunspell.cxx",
            "hunzip.cxx",
            "phonet.cxx",
            "replist.cxx",
            "suggestmgr.cxx",
        },
        .flags = if (target.result.abi != .msvc or crt == .static)
            &.{ "-std=c++17", "-DHUNSPELL_STATIC", "-Wno-deprecated-declarations" }
        else if (optimize == .debug)
            &.{ "-std=c++17", "-DHUNSPELL_STATIC", "-Wno-deprecated-declarations", "-D_MT", "-D_DLL", "-D_DEBUG" }
        else
            &.{ "-std=c++17", "-DHUNSPELL_STATIC", "-Wno-deprecated-declarations", "-D_MT", "-D_DLL" },
    });
    return b.addLibrary(.{ .name = "hunspell", .linkage = .static, .root_module = module });
}

/// HarfBuzz (vendor/harfbuzz, M002 D058) as a static library: the amalgamated
/// `harfbuzz.cc` with no FreeType, ICU or glib, so only the built-in OpenType
/// shaper and Unicode data are compiled. The CRT choice is addHunspell's: the
/// engine's DLL CRT on MSVC, libc only on Linux, the C++ runtime named on macOS.
fn addHarfBuzz(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    crt: enum { dll, static },
) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    module.addIncludePath(b.path("vendor/harfbuzz/src"));
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    if (target.result.os.tag == .linux) {
        module.link_libc = true;
    } else if (target.result.abi != .msvc or crt == .dll) {
        linkMsvcRuntime(module, optimize);
    } else {
        module.link_libc = true;
        module.linkSystemLibrary("libcpmt", .{});
    }
    // HarfBuzz is built upstream without exceptions and RTTI; -fno-exceptions also
    // keeps libstdc++'s unwinder out of the consumers' link.
    module.addCSourceFile(.{
        .file = b.path("vendor/harfbuzz/src/harfbuzz.cc"),
        .flags = if (target.result.abi != .msvc or crt == .static)
            &.{ "-std=c++17", "-fno-exceptions", "-fno-rtti", "-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR", "-Wno-deprecated-declarations" }
        else if (optimize == .debug)
            &.{ "-std=c++17", "-fno-exceptions", "-fno-rtti", "-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR", "-Wno-deprecated-declarations", "-D_MT", "-D_DLL", "-D_DEBUG" }
        else
            &.{ "-std=c++17", "-fno-exceptions", "-fno-rtti", "-DHB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR", "-Wno-deprecated-declarations", "-D_MT", "-D_DLL" },
    });
    return b.addLibrary(.{ .name = "harfbuzz", .linkage = .static, .root_module = module });
}

/// test-bk-shaper: the shaper C ABI and the PUA cluster table on the vendored
/// Noto faces (M002 D058). Standalone: it links HarfBuzz and Shaper.cpp only,
/// reads the tracked vendor/fonts and checks them against SHA256SUMS.
fn addBkShaperTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    test_mode: build_support.TestMode,
) void {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    module.addIncludePath(b.path("vendor/harfbuzz/src"));
    module.addCSourceFiles(.{
        .files = &.{ "Sources/src/FontAtlas/Shaper.cpp", "tools/zig/bk_shaper_test.cpp" },
        .flags = cppflagsForTarget(target, optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    module.linkLibrary(addHarfBuzz(b, target, optimize, toolchain, .dll));
    const exe = b.addExecutable(.{ .name = "bk-shaper-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.addArg(rootPath(b, "vendor/fonts"));
    const step = b.step("test-bk-shaper", "Shape Devanagari, Latin and Cyrillic with HarfBuzz and check the PUA cluster table (M002 D058)");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

/// The bk_text module (M004): the Zig text engine over HarfBuzz and a file-local
/// stb_truetype. Later tools (S04) and the hbview test import it from here.
fn bkTextModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Module {
    return bkTextModuleAt(b, target, optimize, toolchain, "Sources/src/BkText/root.zig", true);
}

/// bkTextModule with another root file: the library's is abi.zig, which imports root.zig.
fn bkTextModuleAt(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    root_source: []const u8,
    link_memory: bool,
) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path(root_source),
        .target = target,
        .optimize = optimize,
        // On MSVC the CRT is the engine's (the C++ runtime link below): Zig's own libc as well puts two
        // of them into the consumer (duplicate _cexit, _wctype, ...).
        .link_libc = target.result.abi != .msvc,
    });
    module.addImport("hb_c", addTranslatedHeaders(b, target, optimize, toolchain, &.{ "hb.h", "hb-ot.h" }, &.{b.path("vendor/harfbuzz/src")}));
    // The game's wrap port in tools/zig, the cross-check for wrap.zig's tests.
    module.addImport("l10n_wrap", b.createModule(.{ .root_source_file = b.path("tools/zig/l10n_wrap.zig") }));
    module.addIncludePath(b.path("vendor/harfbuzz/src"));
    module.addIncludePath(b.path("vendor/dcimgui/src-docking"));
    module.addCSourceFile(.{ .file = b.path("Sources/src/BkText/stbtt.c"), .flags = &.{"-fno-sanitize=undefined"} });
    // HarfBuzz needs the C++ runtime (std::mutex); the engine's own new/delete
    // keep it on the same allocator as the rest, as in addBkShaperTest.
    if (link_memory) {
        linkEngineCxxRuntimeEngine(b, module, optimize);
    } else {
        addEngineCxxNewDelete(b, module, optimize, cppflagsForTarget(target, optimize));
    }
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    module.linkLibrary(addHarfBuzz(b, target, optimize, toolchain, .dll));
    return module;
}

/// The BkText library behind bk_text.h: dynamic on Linux, static elsewhere, like GfxGpuZig. The
/// module links BkMemory itself only on Linux (see below); the allocator import is always added.
fn addBkTextLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step.Compile {
    // One library per graph: the contract test and GFXGPU share it, and a second addLibrary named
    // BkText would clash on the artifact name.
    if (bk_text_lib) |lib| return lib;
    // A static library (macOS, Windows) must not link BkMemory itself: every consumer already gets it
    // through GfxGpuZig or its own runtime link, and a second link is a second LC_LOAD_DYLIB in the
    // consumer, which dyld on macOS 26 rejects ("duplicate linked dylib", as for SDL3 in addGFXGPU).
    const module = bkTextModuleAt(b, target, optimize, toolchain, "Sources/src/BkText/abi.zig", target.result.os.tag == .linux);
    applyLoaderPath(target, module);
    linkBkMemoryAllocator(b, module, true);
    const lib = b.addLibrary(.{
        .name = "BkText",
        .linkage = if (target.result.os.tag == .linux) .dynamic else .static,
        .root_module = module,
    });
    bk_text_lib = lib;
    return lib;
}

var bk_text_lib: ?*std.Build.Step.Compile = null;

/// test-bk-text: faces, UTF-16 and the HarfBuzz/stb_truetype spike on the
/// vendored fonts; the fonts directory arrives as BK_TEXT_FONTS_DIR.
fn addBkTextTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    test_mode: build_support.TestMode,
) void {
    const tests = b.addTest(.{ .root_module = bkTextModule(b, target, optimize, toolchain) });
    const run = b.addRunArtifact(tests);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("BK_TEXT_FONTS_DIR", rootPath(b, "vendor/fonts"));
    const step = b.step("test-bk-text", "bk_text: the Zig core tests and the C++ contract test of bk_text.h (M004)");
    step.dependOn(&tests.step);
    if (test_mode == .run) step.dependOn(&run.step);

    // The C ABI from C++: the library, linked like any engine module, run with the leak report on.
    const abi_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = if (target.result.abi == .msvc) false else null });
    linkEngineCxxRuntimeEngine(b, abi_module, optimize);
    abi_module.addIncludePath(b.path("Sources/src/BkText"));
    abi_module.addCSourceFiles(.{
        .files = &.{"tools/zig/bk_text_abi_test.cpp"},
        .flags = cppflagsForTarget(target, optimize),
    });
    addMsvcIncludePaths(b, abi_module, toolchain);
    addMsvcLibraryPaths(b, abi_module, toolchain);
    addLinuxCxxIncludePaths(b, abi_module);
    applyLoaderPath(target, abi_module);
    abi_module.linkLibrary(addBkTextLib(b, target, optimize, toolchain));
    const abi_exe = b.addExecutable(.{ .name = "bk-text-abi-test", .root_module = abi_module });
    abi_exe.subsystem = .console;
    if (target.result.os.tag == .linux) abi_exe.rdynamic = true;
    if (target.result.os.tag == .windows) abi_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const abi_run = b.addRunArtifact(abi_exe);
    setLeakReportStrict(abi_run);
    abi_run.setCwd(b.path("."));
    abi_run.addArg(rootPath(b, "vendor/fonts"));
    step.dependOn(&abi_exe.step);
    if (test_mode == .run) step.dependOn(&abi_run.step);

    // The lines of five scripts against hb-view and hb-shape (D069); part of test-bk-text so the
    // slice gate covers it, and a step of its own for the fast loop.
    const hbview_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_text_hbview_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = target.result.abi != .msvc,
    });
    hbview_module.addImport("bk_text", bkTextModule(b, target, optimize, toolchain));
    hbview_module.addImport("l10n_measure", b.createModule(.{ .root_source_file = b.path("tools/zig/l10n_measure.zig") }));
    const hbview_tests = b.addTest(.{ .root_module = hbview_module });
    const hbview_run = b.addRunArtifact(hbview_tests);
    hbview_run.setCwd(b.path("."));
    hbview_run.has_side_effects = true;
    hbview_run.setEnvironmentVariable("BK_TEXT_FONTS_DIR", rootPath(b, "vendor/fonts"));
    const hbview_step = b.step("test-bk-text-hbview", "bk_text lines against hb-view and hb-shape: ink boxes, advances and correlation (M004 D069)");
    hbview_step.dependOn(&hbview_tests.step);
    if (test_mode == .run) hbview_step.dependOn(&hbview_run.step);
    step.dependOn(hbview_step);
}

fn cflagsForOptimize(optimize: std.builtin.OptimizeMode) []const []const u8 {
    if (build_target_os != .windows) return switch (optimize) {
        .debug => portable_cflags,
        .safe, .fast, .small => &portable_cflags_release,
    };
    return switch (optimize) {
        .debug => cflags_debug,
        .safe, .fast, .small => cflags_release,
    };
}

fn cppflagsForOptimize(optimize: std.builtin.OptimizeMode) []const []const u8 {
    if (build_target_os != .windows) return switch (optimize) {
        .debug => &portable_cppflags,
        .safe, .fast, .small => &portable_cppflags_release,
    };
    return switch (optimize) {
        .debug => if (ubsan_trap) cppflags_debug_trap else cppflags_debug,
        .safe, .fast, .small => cppflags_release,
    };
}

/// atexit for a Windows test executable that is entered at main: no C runtime start-up or exit sequence
/// runs in it, so a registered handler is never called, and the engine libraries' global destructors
/// otherwise take atexit out of the static C runtime, whose members clash with the debug DLL runtime
/// (duplicate _cexit, _wctype, ...). An object, added before the libraries, so it is read first.
fn addAtexitStub(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, toolchain: ToolchainIncludes) void {
    if (target.result.abi != .msvc) return;
    const stub_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = false });
    stub_module.addCSourceFile(.{ .file = b.path("tools/zig/atexit_stub.cpp"), .flags = cppflagsForOptimize(optimize) });
    addMsvcIncludePaths(b, stub_module, toolchain);
    module.addObject(b.addObject(.{ .name = "atexit-stub", .root_module = stub_module }));
}

fn cppflagsForTarget(target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) []const []const u8 {
    // Only real MSVC needs the -fms-extensions/-fms-compatibility flags; a
    // windows-gnu (mingw) target compiles with the plain libstdc++ flags,
    // and previously got the MSVC set solely because its os.tag is .windows.
    if (target.result.os.tag != .windows or target.result.abi != .msvc) return &.{"-std=c++17"};
    return cppflagsForOptimize(optimize);
}

// Debian multiarch library directory for a Linux target. This was hardcoded to
// the x86_64 triple, so an arm64 Linux host looked for its C++ runtime under
// /usr/lib/x86_64-linux-gnu and found nothing: the aarch64 job could not link
// libstdc++ at all. Only ever consulted for native Linux builds, where the
// target architecture is also the host's.
// Debian multiarch architecture name. libstdc++ keeps bits/c++config.h under
// /usr/include/<arch>-linux-gnu/c++/<version>, so a hardcoded x86_64 here left
// an arm64 host unable to find it and every <cstdint> include failed.
fn linuxArchName(arch: std.Target.Cpu.Arch) []const u8 {
    return switch (arch) {
        .aarch64 => "aarch64",
        else => "x86_64",
    };
}

fn linuxMultiarchDir(arch: std.Target.Cpu.Arch) []const u8 {
    return switch (arch) {
        .aarch64 => "/usr/lib/aarch64-linux-gnu",
        else => "/usr/lib/x86_64-linux-gnu",
    };
}

/// linkCxxRuntime for a standalone C++ test executable on Linux. libstdc++ is
/// built on glibc, and a test module that asked for nothing but C++ left
/// printf, pthread_mutex_lock and getauxval undefined, so it links libc too.
/// The engine modules keep their own libc setup and call linkCxxRuntime.
fn linkLinuxTestCxxRuntime(module: *std.Build.Module, target: std.Build.ResolvedTarget) void {
    module.link_libc = true;
    linkCxxRuntime(module, target);
}

fn linkCxxRuntime(module: *std.Build.Module, target: std.Build.ResolvedTarget) void {
    switch (target.result.os.tag) {
        // Zig treats the abstract name `stdc++` as its libc++ switch. The
        // native Linux C++ headers in the supported WSL/CI toolchain are
        // libstdc++, so use the concrete soname to match headers and ABI.
        .linux => {
            if (build_host_os == .linux) {
                switch (target.result.cpu.arch) {
                    .aarch64 => {
                        module.addObjectFile(.{ .cwd_relative = "/usr/lib/aarch64-linux-gnu/libstdc++.so.6" });
                        module.addObjectFile(.{ .cwd_relative = "/usr/lib/aarch64-linux-gnu/libgcc_s.so.1" });
                    },
                    else => {
                        module.addObjectFile(.{ .cwd_relative = "/usr/lib/x86_64-linux-gnu/libstdc++.so.6" });
                        module.addObjectFile(.{ .cwd_relative = "/usr/lib/x86_64-linux-gnu/libgcc_s.so.1" });
                    },
                }
            } else {
                module.linkSystemLibrary("stdc++", .{});
            }
        },
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
}

fn cflagsSfxForOptimize(optimize: std.builtin.OptimizeMode) []const []const u8 {
    if (build_target_os != .windows) return portable_cflags;
    return switch (optimize) {
        .debug => cflags_sfx_debug,
        .safe, .fast, .small => cflags_sfx_release,
    };
}

fn cppflagsSfxForOptimize(optimize: std.builtin.OptimizeMode) []const []const u8 {
    if (build_target_os != .windows) return switch (optimize) {
        .debug => &portable_cppflags,
        .safe, .fast, .small => &portable_cppflags_release,
    };
    return switch (optimize) {
        .debug => cppflags_sfx_debug,
        .safe, .fast, .small => cppflags_sfx_release,
    };
}

fn cppflagsGameForOptimize(optimize: std.builtin.OptimizeMode) []const []const u8 {
    if (build_target_os != .windows) return switch (optimize) {
        .debug => &portable_cppflags,
        .safe, .fast, .small => &portable_cppflags_release,
    };
    return switch (optimize) {
        .debug => cppflags_game_debug,
        .safe, .fast, .small => cppflags_game_release,
    };
}

fn addProjectIncludePaths(b: *std.Build, module: *std.Build.Module) void {
    module.addIncludePath(b.path("Sources/src"));
    module.addIncludePath(b.path("Sources/src/Misc"));
    module.addIncludePath(b.path("Sources/src/Formats"));
    addLinuxCxxIncludePaths(b, module);
}

const ToolchainIncludes = struct {
    msvc_include: []const u8,
    windows_sdk_include: []const u8,
    msvc_lib: []const u8,
    windows_sdk_lib: []const u8,
    library_arch: []const u8,
};

// zig resolves macOS frameworks from the native SDK on its own, but a build
// against an explicit SDK (which is how CI invokes every macOS step) searches no
// framework directory at all, so anything that links SDL fails with
// "unable to find framework 'Cocoa'". Point the module at the framework, header
// and library directories given with -Dsystem_framework_path, -Dsystem_include_path
// and -Dlibrary_path; with none given nothing is added.
fn addMacosSysrootPaths(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget) void {
    if (target.result.os.tag != .macos) return;
    addMacosSysrootPathsToModule(b, module);
}

/// The same for a module whose target is the host rather than a resolved one -
/// the shadercross tool. Split out because the paths are global to the build, so
/// a host tool needs them just as much as a cross-compiled one does.
fn addMacosSysrootPathsToModule(b: *std.Build, module: *std.Build.Module) void {
    _ = b;
    if (system_framework_path_option) |path| module.addFrameworkPath(path);
    if (system_include_path_option) |path| module.addSystemIncludePath(path);
    // libobjc and the rest of the system libraries live there as .tbd stubs.
    // Without this, linkSystemLibrary("objc") fails with "unable to find dynamic
    // system library 'objc' ... searched paths: none", which is what the engine
    // tier hit the first time CI built the game on macOS.
    if (library_path_option) |path| module.addLibraryPath(path);
}

fn addMsvcIncludePaths(b: *std.Build, module: *std.Build.Module, toolchain: ToolchainIncludes) void {
    if (!build_target_msvc) return;
    module.addSystemIncludePath(.{ .cwd_relative = toolchain.msvc_include });
    module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/ucrt", .{toolchain.windows_sdk_include}) });
    module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/shared", .{toolchain.windows_sdk_include}) });
    module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/um", .{toolchain.windows_sdk_include}) });
    module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/winrt", .{toolchain.windows_sdk_include}) });
}

fn addMsvcLibraryPaths(b: *std.Build, module: *std.Build.Module, toolchain: ToolchainIncludes) void {
    if (!build_target_msvc) return;
    module.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/{s}", .{ toolchain.msvc_lib, toolchain.library_arch }) });
    module.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/ucrt/{s}", .{ toolchain.windows_sdk_lib, toolchain.library_arch }) });
    module.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/um/{s}", .{ toolchain.windows_sdk_lib, toolchain.library_arch }) });
}

/// macOS counterpart to the Linux libstdc++ policy below. Zig ships its own
/// libc++ and injects those headers whenever a module links it, so the macOS
/// build standardizes on that single header set and implementation rather than
/// mixing in the SDK's copy: having both visible redefines libc++'s configuration
/// macros and leaves <cstring>/<cerrno> using-declarations unresolved.
fn addMacosCxxIncludePaths(b: *std.Build, module: *std.Build.Module) void {
    if (build_target_os != .macos or b.graph.host.result.os.tag != .macos) return;
    module.link_libcpp = true;
}

/// The staged runtime layout puts Game and every shared library side by side
/// in one directory, so each binary resolves its dependencies relative to its
/// own location: `$ORIGIN` in ELF runpaths, `@loader_path` in Mach-O rpaths.
/// Without this the staged layout only resolves against the build-time
/// .zig-cache paths Zig records, and Game fails to launch
/// ("libPlatformRuntime.so: cannot open shared object file" on Linux).
// Every C++ shared object gets Platform/SharedObjectFinalize.cpp: Zig links no
// crtbegin into a shared object, so without it nothing calls __cxa_finalize at
// dlclose and the library's static destructors run at exit() in unmapped code.
// Linux only; dyld and the Windows loader handle this themselves.
fn addSharedObjectFinalizer(b: *std.Build, target: std.Build.ResolvedTarget, module: *std.Build.Module) void {
    if (target.result.os.tag != .linux) return;
    module.addCSourceFile(.{ .file = b.path("Sources/src/Platform/SharedObjectFinalize.cpp"), .flags = &.{"-std=c++17"} });
}

fn applyLoaderPath(target: std.Build.ResolvedTarget, module: *std.Build.Module) void {
    switch (target.result.os.tag) {
        .linux => module.addRPathSpecial("$ORIGIN"),
        .macos => module.addRPathSpecial("@loader_path"),
        else => {},
    }
}

fn addLinuxCxxIncludePaths(b: *std.Build, module: *std.Build.Module) void {
    addMacosCxxIncludePaths(b, module);
    if (build_target_os != .linux or b.graph.host.result.os.tag != .linux) return;
    module.addLibraryPath(.{ .cwd_relative = linuxMultiarchDir(b.graph.host.result.cpu.arch) });
    // Both scans read system directories outside the cache's view of the project.
    b.dependOnDirectoryContents(.{ .cwd_relative = "/usr/include/c++" });
    b.dependOnDirectoryContents(.{ .cwd_relative = b.fmt("/usr/lib/gcc/{s}-linux-gnu", .{linuxArchName(b.graph.host.result.cpu.arch)}) });
    var versions = std.Io.Dir.openDirAbsolute(b.graph.io, "/usr/include/c++", .{ .iterate = true }) catch return;
    defer std.Io.Dir.close(versions, b.graph.io);
    // The newest libstdc++ that Zig's clang can parse, compared as numbers ("9" sorts after "16"
    // as text). Ubuntu 26.04 ships libstdc++ 15 and 16 headers beside 14; clang 21 (Zig 0.16) rejects
    // their __make_unsigned and constexpr cmath, so anything after 14 is skipped. The shared
    // libstdc++.so.6 linked below is backward compatible with the older headers.
    const newest_parsable_libstdcxx = 14;
    var selected: ?[]const u8 = null;
    var selected_major: u32 = 0;
    var iterator = versions.iterate();
    while (iterator.next(b.graph.io) catch null) |entry| {
        if (entry.kind != .directory) continue;
        const major = std.fmt.parseInt(u32, entry.name, 10) catch continue;
        if (major > newest_parsable_libstdcxx) continue;
        if (selected == null or major > selected_major) {
            selected = b.allocator.dupe(u8, entry.name) catch @panic("OOM");
            selected_major = major;
        }
    }
    const version = selected orelse return;
    const arch = linuxArchName(b.graph.host.result.cpu.arch);
    // Zig's Linux C++ driver injects libc++ system headers first. These
    // legacy modules share STL-bearing C++ objects across DLL boundaries, so
    // treat the native libstdc++ headers as ordinary include paths and keep one
    // ABI across Game, Main, Misc, and the loaded modules.
    module.addIncludePath(.{ .cwd_relative = b.fmt("/usr/include/c++/{s}", .{version}) });
    module.addSystemIncludePath(.{ .cwd_relative = "/usr/include" });
    module.addSystemIncludePath(.{ .cwd_relative = b.fmt("/usr/include/{s}-linux-gnu", .{arch}) });
    module.addIncludePath(.{ .cwd_relative = b.fmt("/usr/include/{s}-linux-gnu/c++/{s}", .{ arch, version }) });
    module.addIncludePath(.{ .cwd_relative = b.fmt("/usr/include/c++/{s}/backward", .{version}) });
    var gcc_versions = std.Io.Dir.openDirAbsolute(b.graph.io, b.fmt("/usr/lib/gcc/{s}-linux-gnu", .{arch}), .{ .iterate = true }) catch return;
    defer std.Io.Dir.close(gcc_versions, b.graph.io);
    var selected_gcc: ?[]const u8 = null;
    var gcc_iterator = gcc_versions.iterate();
    while (gcc_iterator.next(b.graph.io) catch null) |entry| {
        if (entry.kind != .directory) continue;
        if (std.mem.eql(u8, entry.name, version)) {
            selected_gcc = b.allocator.dupe(u8, entry.name) catch @panic("OOM");
            break;
        }
        if (selected_gcc == null or std.mem.order(u8, selected_gcc.?, entry.name) == .lt) {
            selected_gcc = b.allocator.dupe(u8, entry.name) catch @panic("OOM");
        }
    }
    if (selected_gcc) |gcc_version| {
        module.addSystemIncludePath(.{ .cwd_relative = b.fmt("/usr/lib/gcc/{s}-linux-gnu/{s}/include", .{ arch, gcc_version }) });
    }
}

fn addPortableStreamioFilesTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    test_mode: build_support.TestMode,
) void {
    const streamio_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/src/StreamIOZig/streamio.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    linkBkMemoryAllocator(b, streamio_test_module, false);
    const streamio_platform_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/streamio_platform_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "streamio", .module = streamio_test_module }},
    });
    const streamio_platform_tests = b.addTest(.{ .root_module = streamio_platform_module });
    const run_streamio_platform_tests = b.addRunArtifact(streamio_platform_tests);
    const streamio_platform_step = b.step("test-platform-files", "Run portable StreamIO host filesystem tests");
    streamio_platform_step.dependOn(&streamio_platform_tests.step);
    if (test_mode == .run) streamio_platform_step.dependOn(&run_streamio_platform_tests.step);
}

fn addPortableModuleTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
) void {
    const module = b.createModule(.{
        .target = target,
        .optimize = .debug,
        .link_libc = true,
    });
    module.addCSourceFile(.{
        .file = b.path("tools/zig/platform_module_test.cpp"),
        .flags = &.{"-std=c++17"},
    });
    const test_exe = b.addExecutable(.{ .name = "platform-module-test", .root_module = module });
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    const test_step = b.step("test-platform-modules", "Run portable runtime module tests");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addGameCommandLineTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{
        .target = target,
        .optimize = .debug,
        .link_libc = true,
    });
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/Game/main.cpp",
            "tools/zig/game_command_line_test.cpp",
        },
        .flags = &.{"-std=c++17"},
    });
    module.addCMacro("BLITZKRIEG_COMMAND_LINE_TEST", "1");
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "game-command-line-test", .root_module = module });
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "main" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    const test_step = b.step("test-game-command-line", "Run portable game command-line tests");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addGameFrameTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    // BkMemory and its operator new/delete first: SDLApplication.cpp routes SDL through bk_mem_*.
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src/Game"));
    // Debug.cpp reaches PlatformABI/platform_c.h by its path from Sources/src,
    // which nothing in this module put on the include path.
    module.addIncludePath(b.path("Sources/src"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Platform/SDLApplication.cpp", "Sources/src/Platform/Debug.cpp", "Sources/src/Game/GameFrame.cpp", "Sources/src/Game/MouseCapture.cpp", "Sources/src/Game/SysKeys.cpp", "Sources/src/PlatformABI/PlatformClient.cpp", "Sources/src/Platform/System.cpp", "tools/zig/game_frame_test.cpp" }, .flags = &.{ "-std=c++17" } });
    linkSdlImport(module, target, sdl_dynamic);
    // Debug.cpp speaks through the platform client, which lives in the
    // shared runtime; without it the module never linked at all.
    module.linkLibrary(platform_runtime);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => {
            module.linkSystemLibrary("c++", .{});
            // SDLApplication reaches AppKit through the Objective-C runtime
            // (the Dock icon, the system pointer size), as the game does.
            module.linkSystemLibrary("objc", .{});
        },
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "game-frame-test", .root_module = module });
    auditBkMemoryImports(test_exe);
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    // The splash's renderer brings up Mesa, whose blocks BkMemory lists as foreign on stderr.
    captureStdErrForFailure(test_run);
    test_run.setCwd(b.path("."));
    test_run.step.dependOn(&sdl_dynamic.step);
    test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    test_run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const sdl_runtime_dir = if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib";
    addPathDir(test_run, rootPath(b, sdl_runtime_dir));
    if (target.result.os.tag != .windows) test_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const test_step = b.step("test-game-frame", "Run the portable SDL game-frame contract test");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addGameSystemKeysTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Game"));
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Game/SysKeys.cpp", "tools/zig/game_system_keys_test.cpp" }, .flags = &.{ "-std=c++17" } });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "game-system-keys-test", .root_module = module });
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    const test_step = b.step("test-game-system-keys", "Run the portable game system-key policy test");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addGameMouseCaptureTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Game"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Game/MouseCapture.cpp", "tools/zig/game_mouse_capture_test.cpp" }, .flags = &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "game-mouse-capture-test", .root_module = module });
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    const test_step = b.step("test-game-mouse-capture", "Run the portable mouse-confinement policy test");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addGameLoopTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src/Game"));
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addIncludePath(b.path("Sources/src/GFXGPU"));
    // Debug.cpp reaches PlatformABI/platform_c.h by its path from Sources/src,
    // which nothing in this module put on the include path.
    module.addIncludePath(b.path("Sources/src"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Platform/SDLApplication.cpp", "Sources/src/Platform/Debug.cpp", "Sources/src/Game/SysKeys.cpp", "Sources/src/Game/GameFrame.cpp", "Sources/src/Game/MouseCapture.cpp", "Sources/src/PlatformABI/PlatformClient.cpp", "Sources/src/Platform/System.cpp", "tools/zig/game_loop_test.cpp" }, .flags = &.{ "-std=c++17" } });
    linkSdlImport(module, target, sdl_dynamic);
    // Debug.cpp speaks through the platform client, which lives in the
    // shared runtime; without it the module never linked at all.
    module.linkLibrary(platform_runtime);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => {
            module.linkSystemLibrary("c++", .{});
            // SDLApplication reaches AppKit through the Objective-C runtime
            // (the Dock icon, the system pointer size), as the game does.
            module.linkSystemLibrary("objc", .{});
        },
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "game-loop-test", .root_module = module });
    auditBkMemoryImports(test_exe);
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    test_run.step.dependOn(&sdl_dynamic.step);
    test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    test_run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const sdl_runtime_dir = if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib";
    addPathDir(test_run, rootPath(b, sdl_runtime_dir));
    if (target.result.os.tag != .windows) test_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const test_step = b.step("test-game-loop", "Run the deterministic game loop policy test");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addSdlApplicationTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{
        .target = target,
        .optimize = .debug,
        .link_libc = false,
    });
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src"));
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/Platform/SDLApplication.cpp",
            "Sources/src/Platform/Debug.cpp",
            "Sources/src/PlatformABI/PlatformClient.cpp",
            "Sources/src/Platform/System.cpp",
            "tools/zig/platform_window_test.cpp",
        },
        .flags = &.{"-std=c++17"},
    });
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);
    if (target.result.os.tag == .windows) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
    } else if (target.result.os.tag == .linux) {
        linkLinuxTestCxxRuntime(module, target);
    } else if (target.result.os.tag == .macos) {
        module.linkSystemLibrary("c++", .{});
        // SDLApplication reaches AppKit through the Objective-C runtime
        // (the Dock icon, the system pointer size), as the game does.
        module.linkSystemLibrary("objc", .{});
    }
    const test_exe = b.addExecutable(.{ .name = "platform-window-test", .root_module = module });
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    test_run.setCwd(b.path("."));
    test_run.step.dependOn(&platform_runtime.step);
    test_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    test_run.step.dependOn(&sdl_dynamic.step);
    test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    test_run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const sdl_runtime_dir = if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib";
    addPathDir(test_run, rootPath(b, sdl_runtime_dir));
    if (target.result.os.tag != .windows) test_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const test_step = b.step("test-platform-window", "Run SDL application window lifecycle tests");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

fn addInputCodesTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Input"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Input/InputCodes.cpp", "tools/zig/input_codes_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-codes-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-codes", "Run portable legacy input code mapping tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformInputTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Input"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Input/InputCodes.cpp", "tools/zig/platform_input_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-input-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-platform-input", "Run portable keyboard and text event contract tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addInputStateFixtureTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Input"));
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Input/InputCodes.cpp", "tools/zig/input_state_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => { addMsvcIncludePaths(b, module, toolchain); addMsvcLibraryPaths(b, module, toolchain); linkMsvcRuntime(module, .debug); },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-state-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-state", "Run event-fed keyboard and mouse state contract tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

/// The wheel and trackpad-swipe translation (Platform/WheelScroll.h): std-only
/// C++, no SDL and no engine module. Built on the platform-client test's
/// recipe, the C++ test test-platform-foundation already runs on every CI
/// job: libc except under MSVC, Zig's libc++ only for MinGW, the host
/// libstdc++ headers and soname on Linux (linkCxxRuntime) - never
/// linkSystemLibrary("stdc++"), which pulls Zig's libc++ headers in beside them.
fn addWheelScrollTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    platform: build_support.PlatformTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    addLinuxCxxIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{"tools/zig/wheel_scroll_test.cpp"}, .flags = &.{"-std=c++17"} });
    linkCxxRuntime(module, target);
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
        linkMsvcRuntime(module, .debug);
    }
    const exe = b.addExecutable(.{ .name = "wheel-scroll-test", .root_module = module });
    if (build_support.usesMsvc(platform)) {
        exe.subsystem = .console;
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-wheel-scroll", "Run the mouse wheel and trackpad swipe translation tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
    return step;
}

/// The Remastered switch's policy (Sources/src/Main/Remastered.h): the option,
/// multiplayer and replays, with the global vars the game sets. Built the way
/// addWheelScrollTest builds its header-only test. The sun turn's rules
/// (Sources/src/Main/SunTurn.h, which reads the same option) are tested the
/// same way from a source of their own.
fn addRemasteredTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    platform: build_support.PlatformTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    source: []const u8,
    exe_name: []const u8,
    step_name: []const u8,
    description: []const u8,
) *std.Build.Step {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    addLinuxCxxIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{source}, .flags = &.{"-std=c++17"} });
    linkCxxRuntime(module, target);
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
        linkMsvcRuntime(module, .debug);
    }
    const exe = b.addExecutable(.{ .name = exe_name, .root_module = module });
    if (build_support.usesMsvc(platform)) {
        exe.subsystem = .console;
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step(step_name, description);
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
    return step;
}

/// The fastest path's A* (Sources/src/AILogic/fastest_path.zig), linked into AILogic. A pure
/// function over static buffers: no allocator, no libc. ReleaseSafe in every build, so a debug
/// install measures the search at the speed players get, with its bounds checks kept.
fn addFastestPathLib(b: *std.Build, target: std.Build.ResolvedTarget) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/src/AILogic/fastest_path.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
        .pic = true,
    });
    return b.addLibrary(.{ .name = "FastestPath", .linkage = .static, .root_module = module });
}

/// The A* on fixture grids (road against field, a wall, an unreachable or blocked goal, the
/// bound radius, the step limit, the budget, determinism): the Zig tests in fastest_path.zig.
fn addFastestPathTest(b: *std.Build, target: std.Build.ResolvedTarget, test_mode: build_support.TestMode) void {
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/src/AILogic/fastest_path.zig"),
        .target = target,
        .optimize = .Debug,
    });
    const tests = b.addTest(.{ .root_module = module });
    const run = b.addRunArtifact(tests);
    const step = b.step("test-fastest-path", "Run the fastest path's A* tests on fixture grids (Remastered pathing)");
    step.dependOn(&tests.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

/// The replay core (Sources/src/Main/ReplayCore.h): a Zig test over the
/// header's C ABI wrapper (tools/zig/replay_core_abi.cpp), linked the way
/// addRemasteredTest links its header-only test.
fn addReplayCoreTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    platform: build_support.PlatformTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) *std.Build.Step {
    const module = b.createModule(.{ .root_source_file = b.path("tools/zig/replay_core_test.zig"), .target = target, .optimize = .debug, .link_libc = !build_support.usesMsvc(platform), .link_libcpp = build_support.needsBundledLibcpp(platform) });
    addLinuxCxxIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{"tools/zig/replay_core_abi.cpp"}, .flags = &.{"-std=c++17"} });
    linkCxxRuntime(module, target);
    if (build_support.usesMsvc(platform)) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
        linkMsvcRuntime(module, .debug);
    }
    const tests = b.addTest(.{ .name = "replay-core-test", .root_module = module });
    const run = b.addRunArtifact(tests);
    run.setCwd(b.path("."));
    const step = b.step("test-replay-core", "Run the replay core's tests: the state hash period, StartRandomState and StateHashes written and read back, old replays without them, a load's rewind of the hashes, and playback's comparison");
    step.dependOn(&tests.step);
    if (test_mode == .run) step.dependOn(&run.step);
    return step;
}

fn addInputHeaderAuditTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Input"));
    module.addCMacro("BK_INPUT_EVENT_ONLY", "1");
    module.addCSourceFiles(.{ .files = &.{ "tools/zig/input_headers_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-headers-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-headers", "Compile the portable Input header boundary audit");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addInputTextRepeatTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Input/InputCodes.cpp", "tools/zig/input_text_repeat_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-text-repeat-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-text-repeat", "Run deterministic Input text, repeat, and focus tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addInputControllerTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addCSourceFiles(.{ .files = &.{ "tools/zig/input_controller_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-controller-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-controller", "Run deterministic Input controller mapping tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addInputBindingsTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addCSourceFiles(.{ .files = &.{ "tools/zig/input_bindings_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-bindings-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-bindings", "Run deterministic Input binding and emulation tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformClipboardTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{"tools/zig/platform_clipboard_test.cpp"}, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-clipboard-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-platform-clipboard", "Run controller and clipboard contract tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformControllerTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = false });
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(b.path("Sources/src"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{ .files = &.{
        "Sources/src/Platform/SDLApplication.cpp",
        "Sources/src/Platform/Debug.cpp",
        // Debug.cpp speaks through the platform client in the shared runtime, and
        // SDLApplication forwards clipboard calls to System.cpp.
        "Sources/src/PlatformABI/PlatformClient.cpp",
        "Sources/src/Platform/System.cpp",
        "tools/zig/platform_controller_test.cpp",
    }, .flags = &.{"-std=c++17"} });
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-controller-test", .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.step.dependOn(&sdl_dynamic.step);
    run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    run.step.dependOn(&platform_runtime.step);
    run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    addPathDir(run, rootPath(b, if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib"));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const step = b.step("test-platform-controller", "Run virtual controller name and lifetime tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformAudioTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addCSourceFiles(.{ .files = &.{"tools/zig/platform_audio_test.cpp"}, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-audio-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-platform-audio", "Run portable audio initialization contract tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addAudioLifecycleFixtureTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addCSourceFiles(.{ .files = &.{"tools/zig/audio_lifecycle_fixture.cpp"}, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "audio-lifecycle-fixture", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-audio-lifecycle", "Run the miniaudio allocator and null-device lifecycle fixture");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addAudioWorkerTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    addProjectIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{
        "Sources/src/Platform/Clock.cpp",
        "Sources/src/Platform/Sync.cpp",
        "Sources/src/Misc/Thread.cpp",
        "tools/zig/audio_worker_test.cpp",
    }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "audio-worker-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-audio-worker", "Run portable audio completion worker tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addAudioStreamTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    addProjectIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{
        "Sources/src/Platform/Clock.cpp",
        "Sources/src/Platform/Sync.cpp",
        "tools/zig/audio_stream_test.cpp",
    }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "audio-stream-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-audio-stream", "Run portable audio stream lifetime tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addInputAudioGateTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{"tools/zig/input_audio_gate.cpp"}, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "input-audio-gate", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-input-audio-gate", "Run the portable input and audio lifecycle gate");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addRuntimeHeadersTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const header_names = [_][]const u8{
        "AILogic", "Anim", "Common", "Formats",      "Game",  "GameTT", "Image", "Input",
        "Main",    "Misc", "Net",    "RandomMapGen", "Scene", "SFX",    "UI",
    };
    const step = b.step("test-runtime-headers", "Compile each playable runtime StdAfx header independently");
    for (header_names, 0..) |header_name, index| {
        _ = header_name;
        const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = true });
        module.addIncludePath(b.path("Sources/src"));
        module.addIncludePath(b.path("Sources/src/Misc"));
        module.addIncludePath(b.path("Sources/src/StreamIO"));
        module.addIncludePath(b.path("Sources/src/Formats"));
        if (target.result.os.tag == .linux) addLinuxCxxIncludePaths(b, module);
        if (target.result.os.tag == .windows) addMsvcIncludePaths(b, module, toolchain);
        const index_flag = b.fmt("-DRUNTIME_HEADER_INDEX={d}", .{index});
        module.addCSourceFiles(.{
            .files = &.{"tools/zig/runtime_headers_test.cpp"},
            .flags = if (target.result.os.tag == .windows)
                &(cppflags_debug.* ++ .{index_flag})
            else
                &.{ "-std=c++17", index_flag },
        });
        const object = b.addObject(.{ .name = b.fmt("runtime-header-{d}", .{index}), .root_module = module });
        step.dependOn(&object.step);
    }
    _ = test_mode;
}

fn addPlatformSocketTypesTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{"tools/zig/platform_socket_types_test.cpp"}, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-socket-types-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-platform-socket-types", "Run portable socket ABI contract tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformNetworkTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Platform/SocketWin32.cpp", "Sources/src/Platform/SocketPosix.cpp", "tools/zig/platform_network_test.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
            module.linkSystemLibrary("ws2_32", .{});
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "platform-network-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    const step = b.step("test-platform-network", "Run portable TCP and UDP socket tests");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addNetLowestTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Net"));
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/Platform/SocketPosix.cpp",
            "Sources/src/Platform/Debug.cpp",
            "Sources/src/Net/NetLowest.cpp",
            "Sources/src/Net/Streams.cpp",
            "tools/zig/netlowest_test.cpp",
        },
        .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"},
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
            module.linkSystemLibrary("ws2_32", .{});
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    // Debug.cpp speaks through the platform client, which lives in the shared runtime. On Windows
    // that DLL also exports the sockets, so SocketWin32.cpp (empty elsewhere) is not compiled here:
    // lld-link rejects a second copy.
    module.addCSourceFile(.{ .file = b.path("Sources/src/PlatformABI/PlatformClient.cpp"), .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    module.linkLibrary(platform_runtime);
    const exe = b.addExecutable(.{ .name = "netlowest-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    addPathDir(run, rootPath(b, "zig-out/bin"));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const step = b.step("test-netlowest", "Run NetLowest loopback UDP fixture");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addNetworkWorkersTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Net"));
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/Platform/Debug.cpp",
            "Sources/src/Platform/Sync.cpp",
            "Sources/src/Platform/SocketPosix.cpp",
            "Sources/src/Misc/Thread.cpp",
            "Sources/src/Net/NetLowest.cpp",
            "Sources/src/Net/Streams.cpp",
            "tools/zig/network_workers_test.cpp",
        },
        .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"},
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
            module.linkSystemLibrary("ws2_32", .{});
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    // Debug.cpp speaks through the platform client, which lives in the shared runtime. On Windows
    // that DLL also exports the sockets and the clock, so SocketWin32.cpp (empty elsewhere) and,
    // there, Clock.cpp are not compiled here: lld-link rejects a second copy.
    if (target.result.os.tag != .windows) module.addCSourceFile(.{ .file = b.path("Sources/src/Platform/Clock.cpp"), .flags = &.{"-std=c++17"} });
    module.addCSourceFile(.{ .file = b.path("Sources/src/PlatformABI/PlatformClient.cpp"), .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    module.linkLibrary(platform_runtime);
    const exe = b.addExecutable(.{ .name = "network-workers-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    addPathDir(run, rootPath(b, "zig-out/bin"));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const step = b.step("test-network-workers", "Run network worker cancellation and restart cycles");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addPlatformSocketAbiTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = target.result.os.tag != .windows });
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(b.path("Sources/src"));
    module.addCSourceFile(.{ .file = b.path("tools/zig/platform_socket_abi_test.cpp"), .flags = &.{"-std=c++17"} });
    module.linkLibrary(platform_runtime);
    if (target.result.os.tag == .windows) {
        addMsvcIncludePaths(b, module, toolchain);
        addMsvcLibraryPaths(b, module, toolchain);
    } else if (target.result.os.tag == .linux) {
        module.linkSystemLibrary("stdc++", .{});
    } else if (target.result.os.tag == .macos) {
        module.linkSystemLibrary("c++", .{});
    }
    const exe = b.addExecutable(.{ .name = "platform-socket-abi-test", .root_module = module });
    auditBkMemoryImports(exe);
    if (target.result.os.tag == .windows) {
        exe.subsystem = .console;
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    addPathDir(run, rootPath(b, "zig-out/bin"));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const step = b.step("test-platform-socket-abi", "Run the shared ABI generational socket contract");
    step.dependOn(&platform_runtime.step);
    step.dependOn(&exe.step);
    if (test_mode == .run) {
        run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
        step.dependOn(&run.step);
    }
}

fn addNetworkSystemGateTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = false });
    linkEngineCxxRuntimeFlags(b, module, .debug, if (target.result.os.tag == .windows) cppflags_debug else &.{});
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src/Platform"));
    module.addCSourceFiles(.{ .files = &.{ "tools/zig/network_system_gate.cpp", "Sources/src/Platform/SocketWin32.cpp", "Sources/src/Platform/SocketPosix.cpp", "Sources/src/Platform/System.cpp" }, .flags = if (target.result.os.tag == .windows) &(cppflags_debug.* ++ .{"-std=c++17"}) else &.{"-std=c++17"} });
    linkSdlImport(module, target, sdl_dynamic);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            module.linkSystemLibrary("ws2_32", .{});
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "network-system-gate", .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.step.dependOn(&sdl_dynamic.step);
    run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const runtimeDir = if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib";
    addPathDir(run, rootPath(b, runtimeDir));
    if (target.result.os.tag != .windows) run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const step = b.step("test-network-system-gate", "Run the portable network and system services gate");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addGameBootstrapSmoke(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    dependency_target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    gfx_gpu_zig: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    test_mode: build_support.TestMode,
) void {
    // The smoke links GfxGpu, a Zig static library: on MSVC that library
    // already brings Zig's libc, and linkEngineCxxRuntime's linkMsvcRuntime
    // would name a second CRT (duplicate _cexit, measured). new_delete.cpp and
    // the BkMemory import are added directly instead, without the MSVC CRT, so
    // the smoke's own allocations still go through the shared allocator.
    const module = b.createModule(.{ .target = dependency_target, .optimize = optimize, .link_libc = true });
    module.addIncludePath(b.path("Sources/src/BkMemory"));
    module.addCSourceFile(.{ .file = b.path("Sources/src/BkMemory/new_delete.cpp"), .flags = &.{ "-std=c++17", "-fsized-deallocation", "-faligned-allocation" } });
    module.linkLibrary(bk_memory_artifact.?);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src"));
    module.addIncludePath(b.path("Sources/src/GFXGPU"));
    // new_delete.cpp is added by hand above, so the native libstdc++ headers are too.
    if (target.result.os.tag == .linux) addLinuxCxxIncludePaths(b, module);
    module.addCSourceFiles(.{ .files = &.{ "Sources/src/Platform/SDLApplication.cpp", "Sources/src/Platform/Debug.cpp", "Sources/src/PlatformABI/PlatformClient.cpp", "Sources/src/Platform/System.cpp", "tools/zig/game_bootstrap_smoke.cpp" }, .flags = &.{"-std=c++17"} });
    module.linkLibrary(gfx_gpu_zig);
    module.linkLibrary(platform_runtime);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => {
            linkLinuxTestCxxRuntime(module, target);
            // GfxGpuZig is a shared library on Linux and does not re-export SDL to the
            // C++ sources here, so they link the one dynamic SDL3 the game ships.
            linkSdlImport(module, target, sdl_dynamic);
        },
        .macos => module.linkSystemLibrary("c++", .{}),
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "game-bootstrap-smoke", .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    // SDL's GTK backend warns about the locale on stderr, which is no failure of the smoke,
    // whose checks are its exit code.
    captureStdErrForFailure(run);
    run.setCwd(b.path("."));
    run.step.dependOn(&platform_runtime.step);
    run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    const step = b.step("test-game-bootstrap", "Run the SDL and GfxGpu game bootstrap smoke test");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addMapFileTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    streamio_zig: *std.Build.Step.Compile,
    options_bridge: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    test_mode: build_support.TestMode,
) void {
    // Shaped exactly like addInputModuleTest (build.zig:3449-3462), the
    // established way to build a C++ test that links the engine statics: no
    // link_libc, the engine's cppflags on Windows only, plain C++17 elsewhere.
    // Asking Zig for libc here got a second CRT on Windows (duplicate _cexit,
    // _invalid_parameter_noinfo, _wctype) and a second C++ standard library on
    // Linux (ambiguous std::integral_constant) - the same trap plan 1 hit with
    // the overlay spike.
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Formats"));
    module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addCSourceFiles(.{
        .files = &.{ "tools/zig/data_only_startup.cpp", "tools/zig/map_file_test.cpp" },
        // The engine's own cppflags on every target, not just Windows: this
        // test includes MapInfo_Types.h and the Common headers under it, which
        // need the PortableCrt force-include for __forceinline and the warning
        // suppressions the engine compiles itself with. A lighter test like
        // input_module_test gets away with plain C++17 because it only touches
        // the shallow headers.
        .flags = cppflagsForOptimize(optimize),
    });
    // The include and runtime recipe of gfxgpu-factory-test (build.zig:1940-1947),
    // which is the C++ executable this repository already runs on Linux CI.
    // linkSystemLibrary("stdc++") is what must not happen: Zig's Linux C++
    // driver then injects its own libc++ headers ahead of the native ones, and
    // two standard libraries in one translation unit is the
    // "std_abs.h: declaration conflicts with target of using declaration"
    // failure. addLinuxCxxIncludePaths exists to put the native libstdc++
    // headers in as ordinary include paths instead, keeping one ABI across the
    // engine modules.
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    module.linkLibrary(map_file);
    module.linkLibrary(randommapgen);
    module.linkLibrary(formats);
    module.linkLibrary(misc);
    module.linkLibrary(platform_runtime);
    // Misc's System.cpp reaches SDL for the clipboard and the error box. The
    // tier never opens a window; this is a link dependency, not a device one.
    linkSdlImport(module, target, sdl_dynamic);
    const exe = b.addExecutable(.{ .name = "map-file-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };

    // The test loads StreamIO by path at run time, so it is told where the
    // staged shared library is rather than relying on the loader's search path.
    // Zig installs a .dll next to the executables and a .dylib/.so under lib.
    const module_root = if (target.result.os.tag == .windows)
        rootPath(b, "zig-out/bin")
    else
        rootPath(b, "zig-out/lib");
    // Everything this tier writes goes under zig-out/local-test, which a bare
    // checkout does not have. The engine has no portable mkdir, and the Zig
    // StreamIO's CreateStorage does not create the path the way the legacy
    // Win32 CFileSystem did, so the build installs a file there and the
    // directory arrives with it.
    //
    // Mind the prose here: tools/zig/build_hermeticity_test.zig token-matches
    // this whole file against a list of shell and build-tool names, several of
    // which are also ordinary English verbs. A comment that happens to use one
    // fails the audit on every target, which is how this note came to be
    // written twice.
    const scratch = b.addWriteFiles();
    const scratch_keep = scratch.add(".keep", "scratch for the map file tier\n");
    const scratch_install = b.addInstallFileWithDir(scratch_keep, .{ .custom = "local-test" }, ".keep");
    const streamio_install = b.addInstallArtifact(streamio_zig, .{});
    // StreamIO imports StreamIOOptionsAbi and PlatformRuntime. ELF and Mach-O
    // find them by the rpath they carry; Windows has no rpath, so every one of
    // them has to be installed and on the PATH or the load fails with nothing
    // but "the file is there".
    const options_install = b.addInstallArtifact(options_bridge, .{});
    const sdl_install = b.addInstallArtifact(sdl_dynamic, .{});
    const platform_install = b.addInstallArtifact(platform_runtime, .{});
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.setCwd(b.path("."));
    run.addArg(module_root);
    run.step.dependOn(&streamio_install.step);
    run.step.dependOn(&sdl_install.step);
    run.step.dependOn(&scratch_install.step);
    run.step.dependOn(&platform_install.step);
    run.step.dependOn(&options_install.step);
    // On Windows a DLL's imports resolve from the executable's directory and
    // PATH, and this executable runs out of the build cache - so the installed
    // runtime DLLs have to be findable. Without this the process died before
    // main with exit code 53, which is STATUS_DLL_NOT_FOUND (0xC0000135)
    // truncated the way Zig reports Windows crash codes. ELF and Mach-O carry
    // loader-relative rpaths and do not need it.
    addPathDir(run, rootPath(b, "zig-out/bin"));
    const step = b.step("test-map-files", "Read and rewrite the shipped maps; check they are unchanged");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);

    const run_all = b.addRunArtifact(exe);
    setLeakReportStrict(run_all);
    run_all.setCwd(b.path("."));
    run_all.addArg(module_root);
    run_all.addArg("--all");
    run_all.step.dependOn(&streamio_install.step);
    run_all.step.dependOn(&sdl_install.step);
    run_all.step.dependOn(&scratch_install.step);
    run_all.step.dependOn(&platform_install.step);
    run_all.step.dependOn(&options_install.step);
    addPathDir(run_all, rootPath(b, "zig-out/bin"));
    const step_all = b.step("test-map-files-all", "Sweep every shipped map, not just the CI sample");
    step_all.dependOn(&exe.step);
    if (test_mode == .run) step_all.dependOn(&run_all.step);

    // 04-13 (D-25 item 4): one record edit of each M2 collection a shipped map
    // has, undone, must write the unedited file byte for byte. Local, like
    // test-map-files-all: not in the default test step or CI.
    const run_m2_sweep = b.addRunArtifact(exe);
    setLeakReportStrict(run_m2_sweep);
    run_m2_sweep.setCwd(b.path("."));
    run_m2_sweep.addArg(module_root);
    run_m2_sweep.addArg("--m2-sweep");
    run_m2_sweep.step.dependOn(&streamio_install.step);
    run_m2_sweep.step.dependOn(&sdl_install.step);
    run_m2_sweep.step.dependOn(&scratch_install.step);
    run_m2_sweep.step.dependOn(&platform_install.step);
    run_m2_sweep.step.dependOn(&options_install.step);
    addPathDir(run_m2_sweep, rootPath(b, "zig-out/bin"));
    const step_m2_sweep = b.step("test-map-files-m2-sweep", "Edit every M2 collection of every Data/Maps map, undo it, and compare the bytes");
    step_m2_sweep.dependOn(&exe.step);
    if (test_mode == .run) step_m2_sweep.dependOn(&run_m2_sweep.step);
}

const BkFont = struct {
    /// Installs bk-font and every engine library it loads at run time.
    install: *std.Build.Step,
    tool: *std.Build.Step.Compile,
};

/// Points a test run's user root (Platform/Paths.cpp: XDG_DATA_HOME on macOS
/// and Linux, BK_USER_ROOT on Windows) under zig-out/local-test, so loading
/// StreamIO never creates folders in the user's own profile.
fn setUserRootsForTest(run: *std.Build.Step.Run, name: []const u8) void {
    const b = run.step.owner;
    const root = rootPath(b, b.fmt("zig-out/local-test/{s}", .{name}));
    run.setEnvironmentVariable("XDG_DATA_HOME", root);
    run.setEnvironmentVariable("BK_USER_ROOT", root);
    // The tools pin their messages in English here; the language of the machine must not decide a test.
    run.setEnvironmentVariable("BK_LANG", "en");
}

/// Points the Game's profiles folder (profiles, saves, screenshots, active.cfg: StreamIO/ProfilePaths.h,
/// BK_PROFILES_ROOT) under zig-out/local-test. Without it a Game started by a test, from the editor's test
/// launch or from a harness, writes them into the install, whose profiles folder is the player's own.
fn setProfilesRootForTest(run: *std.Build.Step.Run, name: []const u8) void {
    const b = run.step.owner;
    run.setEnvironmentVariable("BK_PROFILES_ROOT", rootPath(b, b.fmt("zig-out/local-test/{s}/profiles", .{name})));
}

/// BK_MODS_ROOT (StreamIO/ModsPaths.h) for a tier that writes mods: the Game, the editors and their
/// bridge look for mods in zig-out/local-test/<name>/mods instead of the install's mods folder, which
/// is the player's. Twenty folders of test exports left there once pushed the Game's Detach All MODs
/// row down its Load Mod list.
fn setModsRootForTest(run: *std.Build.Step.Run, name: []const u8) void {
    const b = run.step.owner;
    run.setEnvironmentVariable("BK_MODS_ROOT", rootPath(b, b.fmt("zig-out/local-test/{s}/mods", .{name})));
}

/// Where the Map Editor tiers' fixture mod is staged (install_fixture_mod), apart from the install.
const fixture_mods_root = "zig-out/local-test/editor-fixture-mods";

/// BK_MODS_ROOT for a run that needs the fixture mod: the folder it is staged in, and no other mod.
fn setFixtureModsRoot(run: *std.Build.Step.Run) void {
    run.setEnvironmentVariable("BK_MODS_ROOT", rootPath(run.step.owner, fixture_mods_root));
}

/// The C ABI of the bk-* string tables (tools/zig/bk_l10n.h) as a static library for the C++ tools
/// bk-font, bk-map and bk-sprite, so they choose the language and read tools/zig/lang/<code>.lang
/// the way the Zig tools do (M002 S07, D062). Zig code, no C++ runtime: nothing here allocates
/// through the CRT's operator new.
/// CoreFoundation for a module that compiles tools/zig/bk_l10n.zig on macOS, where its OsLocales
/// asks CFLocaleCopyPreferredLanguages for the user's languages.
fn linkOsLocale(module: *std.Build.Module) void {
    if (module.resolved_target) |module_target| {
        if (module_target.result.os.tag == .macos) module.linkFramework("CoreFoundation", .{});
    }
}

fn addBkL10nC(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_l10n_c.zig"),
        .target = target,
        .optimize = optimize,
        // Not on Windows: the C++ tools that link it bring the engine's CRT (bk_l10n_c.zig EnvMap).
        .link_libc = target.result.os.tag != .windows,
    });
    // CoreFoundation answers the macOS user's preferred languages (bk_l10n.OsLocales).
    if (target.result.os.tag == .macos) module.linkFramework("CoreFoundation", .{});
    return b.addLibrary(.{ .name = "bk-l10n", .root_module = module, .linkage = .static });
}

fn addBkFont(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    formats: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    image: *std.Build.Step.Compile,
    streamio_zig: *std.Build.Step.Compile,
    options_bridge: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    test_mode: build_support.TestMode,
) BkFont {
    // bk-font (Phase 8, D-12..D-15): FontGen.exe's job on the FontAtlas
    // library. A C++ console program on the engine libraries (D-03), built
    // with map-file-test's recipe; the SFontFormat and TGA writers are the
    // engine's own, loaded at run time from StreamIO and Image.
    const font_atlas_files = &.{ "Sources/src/FontAtlas/FontAtlas.cpp", "Sources/src/FontAtlas/Shaper.cpp", "tools/zig/data_only_startup.cpp", "tools/zig/tool_host.cpp" };
    // Cluster glyphs (M002 D058) are shaped with HarfBuzz inside FontAtlas.
    const harfbuzz = addHarfBuzz(b, target, optimize, toolchain, .dll);
    const l10n_c = addBkL10nC(b, target, optimize);
    const tool_module = b.createModule(.{ .target = target, .optimize = optimize });
    const test_module = b.createModule(.{ .target = target, .optimize = optimize });
    for ([_]*std.Build.Module{ tool_module, test_module }, [_][]const u8{ "tools/zig/bk_font.cpp", "tools/zig/bk_font_test.cpp" }) |module, main_file| {
        linkEngineCxxRuntimeEngine(b, module, optimize);
        addProjectIncludePaths(b, module);
        module.addIncludePath(b.path("Sources/src/Image"));
        module.addIncludePath(b.path("vendor/harfbuzz/src"));
        module.linkLibrary(harfbuzz);
        module.linkLibrary(l10n_c);
        module.addCSourceFiles(.{ .files = font_atlas_files, .flags = cppflagsForOptimize(optimize) });
        module.addCSourceFiles(.{ .files = &.{main_file}, .flags = cppflagsForOptimize(optimize) });
        addMsvcIncludePaths(b, module, toolchain);
        addLinuxCxxIncludePaths(b, module);
        addMsvcLibraryPaths(b, module, toolchain);
        addMacosSysrootPaths(b, module, target);
        module.linkLibrary(formats);
        module.linkLibrary(misc);
        module.linkLibrary(platform_runtime);
        // Misc's System.cpp reaches SDL; nothing here opens a window.
        linkSdlImport(module, target, sdl_dynamic);
    }
    // Loader-relative library paths, so the installed tool runs from any
    // directory: beside the libraries (a game install), zig-out/bin with them
    // in zig-out/lib, or one level below them (a Tools/ folder in the game).
    for ([_][]const u8{ "", "/../lib", "/.." }) |suffix| {
        switch (target.result.os.tag) {
            .linux => tool_module.addRPathSpecial(b.fmt("$ORIGIN{s}", .{suffix})),
            .macos => tool_module.addRPathSpecial(b.fmt("@loader_path{s}", .{suffix})),
            else => {},
        }
    }
    const tool = b.addExecutable(.{ .name = "bk-font", .root_module = tool_module });
    tool.subsystem = .console;
    if (target.result.os.tag == .windows) tool.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_exe = b.addExecutable(.{ .name = "bk-font-test", .root_module = test_module });
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };

    // The tool imports BkMemory and PlatformRuntime, StreamIO imports
    // StreamIOOptionsAbi and Image takes SDL: all of them are installed with
    // the tool (see addMapFileTest).
    const install = b.step("bk-font", "Build and install the bk-font font generator and the engine libraries it loads");
    for ([_]*std.Build.Step.Compile{ tool, bk_memory_artifact.?, streamio_zig, image, options_bridge, platform_runtime, sdl_dynamic }) |artifact| {
        install.dependOn(&b.addInstallArtifact(artifact, .{}).step);
    }

    // The fixture font through the installed tool into zig-out/local-test,
    // then the test reads that back with the engine's readers and checks it
    // and a set of in-process builds against D-14.
    const module_root = if (target.result.os.tag == .windows)
        rootPath(b, "zig-out/bin")
    else
        rootPath(b, "zig-out/lib");
    const fixture = rootPath(b, "tools/zig/fixtures/fonts/ProggyClean.ttf");
    const output = rootPath(b, "zig-out/local-test/bk-font/proggyclean-13");
    const generate = b.addRunArtifact(tool);
    setLeakReportStrict(generate);
    setUserRootsForTest(generate, "bk-font-user");
    generate.setCwd(b.path("."));
    generate.addArgs(&.{ "--ttf", fixture, "--height", "13", "--charset", "ansi", "--out", output, "--force", "--modules", module_root });
    generate.step.dependOn(install);
    addPathDir(generate, rootPath(b, "zig-out/bin"));
    discardToolStdOut(generate);
    const check = b.addRunArtifact(test_exe);
    setLeakReportStrict(check);
    setUserRootsForTest(check, "bk-font-user");
    check.setCwd(b.path("."));
    check.addArgs(&.{ module_root, fixture, output });
    check.step.dependOn(&generate.step);
    // The language-mod fonts (M002 D058): Cyrillic by --set, thirty Han by
    // --chars, three Hindi clusters by --clusters, each from its vendored Noto
    // face, written by the installed tool and read back by the test.
    const unicode_root = rootPath(b, "zig-out/local-test/bk-font/unicode");
    const unicode_runs = [_]struct { out: []const u8, ttf: []const u8, height: []const u8, args: []const []const u8 }{
        .{ .out = "cyrillic", .ttf = "vendor/fonts/NotoSans-Regular.ttf", .height = "20", .args = &.{ "--set", "cyrillic", "--charset", "russian" } },
        .{ .out = "han30", .ttf = "vendor/fonts/NotoSansSC-Regular.otf", .height = "24", .args = &.{ "--chars", "tools/zig/fixtures/fonts/han30.txt" } },
        .{ .out = "hindi", .ttf = "vendor/fonts/NotoSansDevanagari-Regular.ttf", .height = "24", .args = &.{ "--clusters", "tools/zig/fixtures/fonts/hindi-clusters.txt" } },
    };
    check.setEnvironmentVariable("BK_FONT_TEST_UNICODE", unicode_root);
    for (unicode_runs) |run_def| {
        const unicode_generate = b.addRunArtifact(tool);
        setLeakReportStrict(unicode_generate);
        setUserRootsForTest(unicode_generate, "bk-font-user");
        unicode_generate.setCwd(b.path("."));
        unicode_generate.addArgs(&.{ "--ttf", rootPath(b, run_def.ttf), "--height", run_def.height, "--out", b.fmt("{s}/{s}", .{ unicode_root, run_def.out }), "--force", "--modules", module_root });
        for (run_def.args) |arg| unicode_generate.addArg(if (std.mem.startsWith(u8, arg, "tools/")) rootPath(b, arg) else arg);
        unicode_generate.step.dependOn(install);
        addPathDir(unicode_generate, rootPath(b, "zig-out/bin"));
        discardToolStdOut(unicode_generate);
        check.step.dependOn(&unicode_generate.step);
    }
    addPathDir(check, rootPath(b, "zig-out/bin"));
    const step = b.step("test-bk-font", "Generate a font with bk-font and check it with the engine's readers (D-14)");
    step.dependOn(&test_exe.step);
    step.dependOn(install);
    if (test_mode == .run) step.dependOn(&check.step);
    return .{ .install = install, .tool = tool };
}

const BkMap = struct {
    /// Installs bk-map and every engine library it loads at run time.
    install: *std.Build.Step,
    tool: *std.Build.Step.Compile,
};

fn addBkMap(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    map_file: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    image: *std.Build.Step.Compile,
    streamio_zig: *std.Build.Step.Compile,
    options_bridge: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    test_mode: build_support.TestMode,
) BkMap {
    // bk-map (Phase 8, D-16..D-19): bzmconvertor's to-bzm/to-xml and obj2mod
    // legs and imagedefrag's minimap creator, a C++ console program on the
    // engine libraries (D-03) built with bk-font's recipe. Maps go through
    // MapFile (the Map Editor's reader and writer), the minimap through
    // RandomMapGen's CreateMiniMapImage with Main's object database.
    const l10n_c = addBkL10nC(b, target, optimize);
    const tool_module = b.createModule(.{ .target = target, .optimize = optimize });
    const test_module = b.createModule(.{ .target = target, .optimize = optimize });
    const tool_files = &.{ "tools/zig/bk_map.cpp", "tools/zig/bk_map_obj2mod.cpp", "tools/zig/tool_host.cpp", "tools/zig/data_only_startup.cpp" };
    const test_files = &.{ "tools/zig/bk_map_test.cpp", "tools/zig/tool_host.cpp", "tools/zig/data_only_startup.cpp" };
    for ([_]*std.Build.Module{ tool_module, test_module }, [_][]const []const u8{ tool_files, test_files }) |module, files| {
        linkEngineCxxRuntimeEngine(b, module, optimize);
        addProjectIncludePaths(b, module);
        module.addIncludePath(b.path("Sources/src/Formats"));
        module.addIncludePath(b.path("Sources/src/RandomMapGen"));
        module.addIncludePath(b.path("Sources/src/Common"));
        module.addIncludePath(b.path("Sources/src/Main"));
        module.addIncludePath(b.path("Sources/src/Image"));
        module.addCSourceFiles(.{ .files = files, .flags = cppflagsForOptimize(optimize) });
        addMsvcIncludePaths(b, module, toolchain);
        addLinuxCxxIncludePaths(b, module);
        addMsvcLibraryPaths(b, module, toolchain);
        addMacosSysrootPaths(b, module, target);
        // The object database is Main's; Main brings Lua and zlib with it and,
        // on Windows, the system imports addEngineHostedTool lists.
        if (target.result.os.tag == .windows) {
            linkComSupport(module, optimize);
            for ([_][]const u8{ "version", "winmm", "odbc32", "odbccp32", "shlwapi", "advapi32", "user32", "gdi32", "shell32" }) |name| {
                module.linkSystemLibrary(name, .{});
            }
        }
        module.linkLibrary(map_file);
        module.linkLibrary(main_lib);
        module.linkLibrary(randommapgen);
        module.linkLibrary(l10n_c);
        module.linkLibrary(formats);
        module.linkLibrary(misc);
        module.linkLibrary(lualib);
        module.linkLibrary(zlib);
        module.linkLibrary(platform_runtime);
        // Misc's System.cpp reaches SDL; nothing here opens a window.
        linkSdlImport(module, target, sdl_dynamic);
    }
    // Loader-relative library paths, as bk-font: beside the libraries, in
    // zig-out/bin with them in zig-out/lib, or in the game's Tools/ folder.
    for ([_][]const u8{ "", "/../lib", "/.." }) |suffix| {
        switch (target.result.os.tag) {
            .linux => tool_module.addRPathSpecial(b.fmt("$ORIGIN{s}", .{suffix})),
            .macos => tool_module.addRPathSpecial(b.fmt("@loader_path{s}", .{suffix})),
            else => {},
        }
    }
    const tool = b.addExecutable(.{ .name = "bk-map", .root_module = tool_module });
    const test_exe = b.addExecutable(.{ .name = "bk-map-test", .root_module = test_module });
    for ([_]*std.Build.Step.Compile{ tool, test_exe }) |exe| {
        exe.subsystem = .console;
        if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
        // The engine modules it loads resolve RTTI and the host globals from
        // the executable, as they do from Game.
        if (target.result.os.tag == .linux) exe.rdynamic = true;
    }
    const install = b.step("bk-map", "Build and install the bk-map map converter and the engine libraries it loads");
    for ([_]*std.Build.Step.Compile{ tool, bk_memory_artifact.?, streamio_zig, image, options_bridge, platform_runtime, sdl_dynamic }) |artifact| {
        install.dependOn(&b.addInstallArtifact(artifact, .{}).step);
    }

    // The tracked maps through the installed tool into zig-out/local-test:
    // Data/Maps/Allies (eight maps in nested folders, the directory mirror
    // included) and Data/Maps/Tutorial (six, four of them with reinforcement
    // groups whose saved order the formats leave open) to .xml and back to
    // .bzm, the two shipped .xml maps to .bzm (directory mode) and one back
    // to .xml (one file), a minimap, and the obj2mod fixture. bk-map-test then
    // judges what they wrote with MapEquivalence, byte comparisons and the
    // engine's own readers.
    const module_root = if (target.result.os.tag == .windows)
        rootPath(b, "zig-out/bin")
    else
        rootPath(b, "zig-out/lib");
    const work = "zig-out/local-test/bk-map";
    const fixtures = "tools/zig/fixtures/small-tools/obj2mod";
    const BkMapRun = struct {
        args: []const []const u8,
        after: ?usize = null,
        stdout: ?[]const u8 = null,
        stderr: ?[]const u8 = null,
    };
    const runs = [_]BkMapRun{
        .{ .args = &.{ "to-xml", "Data/Maps/Allies", "--out", work ++ "/Allies/xml", "--force" } },
        .{ .args = &.{ "to-bzm", work ++ "/Allies/xml", "--out", work ++ "/Allies/bzm", "--force" }, .after = 0 },
        .{ .args = &.{ "to-xml", "Data/Maps/Tutorial", "--out", work ++ "/Tutorial/xml", "--force" } },
        .{ .args = &.{ "to-bzm", work ++ "/Tutorial/xml", "--out", work ++ "/Tutorial/bzm", "--force" }, .after = 2 },
        .{ .args = &.{ "to-bzm", "Data/Maps", "--out", work ++ "/shipped-xml", "--force" } },
        .{ .args = &.{ "to-xml", work ++ "/shipped-xml/river3d.bzm", "--out", work ++ "/shipped-xml/back", "--force" }, .after = 4 },
        .{ .args = &.{ "minimap", "Data/Maps/Multiplayer/coldwinter.bzm", "--size", "128", "--out", work ++ "/minimap", "--data", "Data", "--force" } },
        .{ .args = &.{ "obj2mod", fixtures ++ "/tank.obj", work ++ "/obj/tank.mod", fixtures ++ "/tank.skeleton.txt", fixtures ++ "/tank.anim.txt" }, .stdout = b.fmt("Converted OBJ to MOD: {s} -> {s}\n", .{ hostPath(b, fixtures ++ "/tank.obj"), hostPath(b, work ++ "/obj/tank.mod") }) },
        .{ .args = &.{ "validate-obj2mod", fixtures ++ "/tank.obj", fixtures ++ "/tank.skeleton.txt", fixtures ++ "/tank.anim.txt" }, .stdout = "Validation passed: mesh=4 verts, skeleton=2 nodes, animations=1\n" },
        .{ .args = &.{ "validate-obj2mod", fixtures ++ "/tank.obj", fixtures ++ "/two-roots.skeleton.txt" }, .stderr = "bk-map: Validation error: skeleton graph must have exactly 1 root, found 2\n" },
        .{ .args = &.{ "validate-obj2mod", fixtures ++ "/tank.obj", fixtures ++ "/tank.skeleton.txt", fixtures ++ "/bad-action.anim.txt" }, .stderr = "bk-map: Validation error: animation 'Idle' action key 5 is out of range [0, 2)\n" },
        .{ .args = &.{ "validate-obj2mod", fixtures ++ "/bad-face.obj" }, .stderr = b.fmt("bk-map: OBJ face references vertex 9, out of range [1, 4]: {s}\n", .{hostPath(b, fixtures ++ "/bad-face.obj")}) },
    };
    var run_steps: [runs.len]*std.Build.Step.Run = undefined;
    const check = b.addRunArtifact(test_exe);
    setLeakReportStrict(check);
    setUserRootsForTest(check, "bk-map-user");
    check.setCwd(b.path("."));
    check.addArgs(&.{ module_root, "Data", work, "Data/Maps/Allies", "Data/Maps/Tutorial" });
    addPathDir(check, rootPath(b, "zig-out/bin"));
    for (runs, 0..) |spec, i| {
        const run = b.addRunArtifact(tool);
        setUserRootsForTest(run, "bk-map-user");
        run.setCwd(b.path("."));
        run.addArgs(spec.args);
        run.addArgs(if (std.mem.eql(u8, spec.args[0], "validate-obj2mod")) &.{} else &.{ "--modules", module_root });
        run.step.dependOn(install);
        addPathDir(run, rootPath(b, "zig-out/bin"));
        if (spec.after) |index| run.step.dependOn(&run_steps[index].step);
        if (spec.stdout != null or spec.stderr != null) {
            // Judged by its streams, so without the debug leak count's line.
            run.setEnvironmentVariable("BK_MEM_REPORT", "0");
            run.expectExitCode(if (spec.stderr != null) 1 else 0);
            run.expectStdOutEqual(spec.stdout orelse "");
            run.expectStdErrEqual(spec.stderr orelse "");
        } else {
            setLeakReportStrict(run);
            discardToolStdOut(run);
        }
        // The tool reads Data and the fixtures by plain path; a changed map
        // or fixture is a changed run.
        run.has_side_effects = true;
        run_steps[i] = run;
        check.step.dependOn(&run.step);
    }
    const step = b.step("test-bk-map", "Convert the tracked maps with bk-map and judge them with MapEquivalence and the engine's readers");
    step.dependOn(&test_exe.step);
    step.dependOn(install);
    if (test_mode == .run) step.dependOn(&check.step);

    // D-29's opt-in tier: every map of Data/Maps to .xml and back, judged by
    // MapEquivalence. The .xml leg parses about 120 MB of maps, over three
    // minutes in a debug build, so it is a step of its own like
    // test-map-files-all, and leaves the byte cycles (another parse of every
    // map) to the default tier.
    const all_work = work ++ "/all";
    const all_check = b.addRunArtifact(test_exe);
    setLeakReportStrict(all_check);
    setUserRootsForTest(all_check, "bk-map-user");
    all_check.setCwd(b.path("."));
    all_check.addArgs(&.{ module_root, "Data", all_work, "Data/Maps", "--maps-only" });
    addPathDir(all_check, rootPath(b, "zig-out/bin"));
    var previous: ?*std.Build.Step = null;
    for ([_][]const []const u8{
        &.{ "to-xml", "Data/Maps", "--out", all_work ++ "/Maps/xml", "--force" },
        &.{ "to-bzm", all_work ++ "/Maps/xml", "--out", all_work ++ "/Maps/bzm", "--force" },
    }) |args| {
        const run = b.addRunArtifact(tool);
        setLeakReportStrict(run);
        setUserRootsForTest(run, "bk-map-user");
        run.setCwd(b.path("."));
        run.addArgs(args);
        run.addArgs(&.{ "--modules", module_root });
        run.step.dependOn(install);
        addPathDir(run, rootPath(b, "zig-out/bin"));
        if (previous) |step_before| run.step.dependOn(step_before);
        run.has_side_effects = true;
        previous = &run.step;
    }
    all_check.step.dependOn(previous.?);
    const step_all = b.step("test-bk-map-all", "Convert every Data/Maps map with bk-map to .xml and back and judge it with MapEquivalence");
    step_all.dependOn(&test_exe.step);
    if (test_mode == .run) step_all.dependOn(&all_check.step);
    return .{ .install = install, .tool = tool };
}

const BkSprite = struct {
    /// Installs bk-sprite and every engine library it loads at run time.
    install: *std.Build.Step,
    tool: *std.Build.Step.Compile,
    /// bk-views-check and the bk-views-roundtrip runner, for the building views batch.
    check: *std.Build.Step.Compile,
    roundtrip: *std.Build.Step.Compile,
};

fn addBkSprite(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    formats: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    image: *std.Build.Step.Compile,
    streamio_zig: *std.Build.Step.Compile,
    options_bridge: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    bk_views: *std.Build.Step.Compile,
    test_mode: build_support.TestMode,
) BkSprite {
    // bk-sprite (Phase 8, D-20): spcomp's sprite composer, a C++ console
    // program on the engine libraries (D-03) built with bk-font's recipe. The
    // frames are packed by Image's ComposeImages and written by its TGA
    // writer, the .san by Formats' SSpriteAnimationFormat saver; the animation
    // slots come from the Resource Editor exporter's own name table.
    const l10n_c = addBkL10nC(b, target, optimize);
    const tool_module = b.createModule(.{ .target = target, .optimize = optimize });
    const test_module = b.createModule(.{ .target = target, .optimize = optimize });
    // bk-views-check (the building views round trip): the engine's reading of
    // a sprite pack against what bk-views decompose wrote.
    const check_module = b.createModule(.{ .target = target, .optimize = optimize });
    // compose-pack is the Resource Editor's building composer (compose.cpp,
    // image_export.cpp) over RandomMapGen's sprite pack builder.
    const tool_files = &.{ "tools/zig/bk_sprite.cpp", "Sources/src/ResourceModel/anim_names.cpp", "Sources/src/ResourceModel/compose.cpp", "Sources/src/ResourceModel/image_export.cpp", "Sources/src/ResourceModel/grid_projection.cpp", "Sources/src/ResourceModel/items/ai_tiles.cpp", "Sources/src/ResourceModel/mfc_value.cpp", "Sources/src/ResourceModel/xml.cpp", "Sources/src/ResourceModel/variant.cpp", "tools/zig/tool_host.cpp", "tools/zig/data_only_startup.cpp" };
    const test_files = &.{ "tools/zig/bk_sprite_test.cpp", "tools/zig/tool_host.cpp", "tools/zig/data_only_startup.cpp" };
    const check_files = &.{ "tools/zig/bk_views_check.cpp", "tools/zig/tool_host.cpp", "tools/zig/data_only_startup.cpp" };
    for ([_]*std.Build.Module{ tool_module, test_module, check_module }, [_][]const []const u8{ tool_files, test_files, check_files }) |module, files| {
        linkEngineCxxRuntimeEngine(b, module, optimize);
        addProjectIncludePaths(b, module);
        module.addIncludePath(b.path("Sources/src/Image"));
        module.addCSourceFiles(.{ .files = files, .flags = cppflagsForOptimize(optimize) });
        addMsvcIncludePaths(b, module, toolchain);
        addLinuxCxxIncludePaths(b, module);
        addMsvcLibraryPaths(b, module, toolchain);
        addMacosSysrootPaths(b, module, target);
        module.linkLibrary(l10n_c);
        module.linkLibrary(formats);
        module.linkLibrary(misc);
        module.linkLibrary(platform_runtime);
        module.linkLibrary(randommapgen);
        // Misc's System.cpp reaches SDL; nothing here opens a window.
        linkSdlImport(module, target, sdl_dynamic);
    }
    // Loader-relative library paths, as bk-font: beside the libraries, in
    // zig-out/bin with them in zig-out/lib, or in the game's Tools/ folder.
    for ([_][]const u8{ "", "/../lib", "/.." }) |suffix| {
        switch (target.result.os.tag) {
            .linux => tool_module.addRPathSpecial(b.fmt("$ORIGIN{s}", .{suffix})),
            .macos => tool_module.addRPathSpecial(b.fmt("@loader_path{s}", .{suffix})),
            else => {},
        }
    }
    const tool = b.addExecutable(.{ .name = "bk-sprite", .root_module = tool_module });
    const test_exe = b.addExecutable(.{ .name = "bk-sprite-test", .root_module = test_module });
    const check_exe = b.addExecutable(.{ .name = "bk-views-check", .root_module = check_module });
    for ([_]*std.Build.Step.Compile{ tool, test_exe, check_exe }) |exe| {
        exe.subsystem = .console;
        if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
        // The engine modules it loads resolve RTTI and the host globals from
        // the executable, as they do from Game.
        if (target.result.os.tag == .linux) exe.rdynamic = true;
    }
    const install = b.step("bk-sprite", "Build and install the bk-sprite sprite composer and the engine libraries it loads");
    for ([_]*std.Build.Step.Compile{ tool, bk_memory_artifact.?, streamio_zig, image, options_bridge, platform_runtime, sdl_dynamic }) |artifact| {
        install.dependOn(&b.addInstallArtifact(artifact, .{}).step);
    }

    // The fixture description through the installed tool into
    // zig-out/local-test, twice (the outputs must be the same bytes), and
    // three broken descriptions that must fail with their reason. bk-sprite-
    // test then reads what the good runs wrote with the engine's readers.
    const module_root = if (target.result.os.tag == .windows)
        rootPath(b, "zig-out/bin")
    else
        rootPath(b, "zig-out/lib");
    const work = "zig-out/local-test/bk-sprite";
    const fixture = "tools/zig/fixtures/small-tools/sprite";
    const bad = "tools/zig/fixtures/small-tools/sprite-bad";
    const BkSpriteRun = struct {
        args: []const []const u8,
        stderr: ?[]const u8 = null,
    };
    const runs = [_]BkSpriteRun{
        .{ .args = &.{ "compose", fixture, work ++ "/fixture", "--force" } },
        .{ .args = &.{ "compose", fixture, work ++ "/again/fixture", "--force" } },
        .{ .args = &.{ "compose", bad ++ "/unknown", work ++ "/bad" }, .stderr = "bk-sprite: animation \"walk\" is not an animation slot of the sprite format\n" },
        .{ .args = &.{ "compose", bad ++ "/range", work ++ "/bad" }, .stderr = "bk-sprite: frame 2 of dir 0 of animation \"idle\" is not one of its frames 0..1\n" },
        .{ .args = &.{ "compose", bad ++ "/missing", work ++ "/bad" }, .stderr = b.fmt("bk-sprite: cannot open image {s}\n", .{hostPath(b, bad ++ "/missing/death/000.tga")}) },
        // compose-pack refuses a ragged passability grid, and names a missing picture with / on every host.
        .{ .args = &.{ "compose-pack", fixture ++ "/1.tga", fixture ++ "/1.tga", work ++ "/bad", "--zero", "0,0", "--pass", "0101/01", "--locked", "0,0" }, .stderr = "bk-sprite: --pass 0101/01: not rows of hex bytes of one length\n" },
        .{ .args = &.{ "compose-pack", bad ++ "/none.png", bad ++ "/none.png", work ++ "/bad", "--zero", "0,0" }, .stderr = "bk-sprite: composing the pack failed: cannot read the picture " ++ bad ++ "/none.png: the file is missing\n" },
    };
    const check = b.addRunArtifact(test_exe);
    setLeakReportStrict(check);
    setUserRootsForTest(check, "bk-sprite-user");
    check.setCwd(b.path("."));
    check.addArgs(&.{ module_root, fixture, work ++ "/fixture", work ++ "/again/fixture" });
    addPathDir(check, rootPath(b, "zig-out/bin"));
    for (runs) |spec| {
        const run = b.addRunArtifact(tool);
        setUserRootsForTest(run, "bk-sprite-user");
        run.setCwd(b.path("."));
        run.addArgs(spec.args);
        run.addArgs(&.{ "--modules", module_root });
        run.step.dependOn(install);
        addPathDir(run, rootPath(b, "zig-out/bin"));
        if (spec.stderr) |stderr| {
            // Judged by its streams, so without the debug leak count's line.
            run.setEnvironmentVariable("BK_MEM_REPORT", "0");
            run.expectExitCode(1);
            run.expectStdOutEqual("");
            run.expectStdErrEqual(stderr);
        } else {
            setLeakReportStrict(run);
            discardToolStdOut(run);
        }
        // The tool reads the fixtures by plain path; a changed fixture is a
        // changed run.
        run.has_side_effects = true;
        check.step.dependOn(&run.step);
    }
    // The building views round trip (docs/superpowers/plans/
    // 2026-10-25-building-views-01-decompose-camera.md): tracked buildings
    // decomposed by bk-views, checked by the engine's reader, composed back
    // by compose-pack and compared byte for byte with the shipped files.
    const roundtrip = b.addExecutable(.{ .name = "bk-views-roundtrip", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/bk_views_roundtrip.zig"),
        .target = b.graph.host,
        .optimize = .Debug,
    }) });
    const roundtrip_run = b.addRunArtifact(roundtrip);
    setLeakReportStrict(roundtrip_run);
    setUserRootsForTest(roundtrip_run, "bk-views-user");
    roundtrip_run.setCwd(b.path("."));
    roundtrip_run.addArtifactArg(bk_views);
    roundtrip_run.addArtifactArg(tool);
    roundtrip_run.addArtifactArg(check_exe);
    roundtrip_run.addArgs(&.{ module_root, "zig-out/local-test/bk-views/roundtrip" });
    for ([_][]const u8{ "e_ctownhouse01_1", "e_ctownhouse01_2", "e_ctownhouse01_4", "e_house01_1", "e_house01_2", "e_house01_3" }) |variant|
        roundtrip_run.addArg(b.fmt("Data/Buildings/europe/summer/{s}", .{variant}));
    roundtrip_run.step.dependOn(install);
    addPathDir(roundtrip_run, rootPath(b, "zig-out/bin"));
    // It reads Data/ by plain path.
    roundtrip_run.has_side_effects = true;
    const roundtrip_step = b.step("bk-views-roundtrip", "Decompose tracked buildings with bk-views, check them with the engine's reader, compose them back with bk-sprite compose-pack and compare");
    roundtrip_step.dependOn(&roundtrip.step);
    roundtrip_step.dependOn(&check_exe.step);
    roundtrip_step.dependOn(install);
    if (test_mode == .run) roundtrip_step.dependOn(&roundtrip_run.step);
    // The first generated building views (M005 S02, S03): `bk-views side` makes
    // the three other quarter turns of e_ctownhouse01_2 (its side 3 is the view
    // no 2003 picture shows), and the round trip checks every generated pack:
    // the engine's reader, compose-pack again byte for byte, decompose back.
    const side_run = b.addRunArtifact(bk_views);
    setUserRootsForTest(side_run, "bk-views-user");
    side_run.setCwd(b.path("."));
    side_run.addArgs(&.{ "side", "Data/Buildings/europe/summer/e_ctownhouse01_2", "1,2,3", "zig-out/local-test/bk-views/side" });
    _ = side_run.captureStdOut(.{});
    side_run.step.dependOn(install);
    addPathDir(side_run, rootPath(b, "zig-out/bin"));
    // It reads Data/ by plain path.
    side_run.has_side_effects = true;
    const side_check = b.addRunArtifact(roundtrip);
    setLeakReportStrict(side_check);
    setUserRootsForTest(side_check, "bk-views-user");
    side_check.setCwd(b.path("."));
    side_check.addArtifactArg(bk_views);
    side_check.addArtifactArg(tool);
    side_check.addArtifactArg(check_exe);
    side_check.addArgs(&.{ module_root, "zig-out/local-test/bk-views/side-check" });
    for ([_][]const u8{ "1", "2", "3" }) |k| side_check.addArg(b.fmt("zig-out/local-test/bk-views/side/e_ctownhouse01_2_r{s}", .{k}));
    side_check.step.dependOn(&side_run.step);
    addPathDir(side_check, rootPath(b, "zig-out/bin"));
    side_check.has_side_effects = true;
    const side_step = b.step("bk-views-side", "Make the missing side of e_ctownhouse01 and the other turns of e_ctownhouse01_2 with bk-views side and check every pack with the engine's reader, compose-pack and decompose");
    side_step.dependOn(&roundtrip.step);
    side_step.dependOn(&check_exe.step);
    side_step.dependOn(install);
    if (test_mode == .run) side_step.dependOn(&side_check.step);

    const step = b.step("test-bk-sprite", "Compose the fixture sprite with bk-sprite and judge it with the engine's readers");
    step.dependOn(&test_exe.step);
    step.dependOn(install);
    if (test_mode == .run) step.dependOn(&check.step);
    return .{ .install = install, .tool = tool, .check = check_exe, .roundtrip = roundtrip };
}

/// The building views batch (M005 S05, docs/superpowers/evidence/building-views/batch.md): every
/// variant of the inventory (tools/zig/fixtures/bk-views/inventory.json) turned by one, two and
/// three quarter turns with `bk-views side` into zig-out/remastered/Buildings/<region>/summer/
/// <variant>_r<k> (a numbered subfolder dot/01 gives dot/01_r1), every pack through the round trip
/// (bk-views-check, compose-pack again, decompose back), the generated pictures through
/// `bk-views style` and, where the family has another measured side, the variant through
/// `bk-views holdout`; the work goes to zig-out/local-test/building-views/batch/<variant path>.
/// One step per region, each variant its own runs so they spread over the cores; the report step
/// writes the tracked evidence from whatever the groups left there.
fn addBuildingViewsBatch(b: *std.Build, target: std.Build.ResolvedTarget, views: *std.Build.Step.Compile, sprite: BkSprite) void {
    const inventory_path = "tools/zig/fixtures/bk-views/inventory.json";
    b.dependOnFileContents(b.path(inventory_path));
    const bytes = b.root.root_dir.handle.readFileAlloc(b.graph.io, inventory_path, b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const Inventory = struct { families: []const struct { region: []const u8, variants: []const struct { path: []const u8, side: ?u8 = null } } };
    const inventory = std.json.parseFromSliceLeaky(Inventory, b.allocator, bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    // Silent runs judged by their exit code, stderr reported on failure: a run that inherits
    // stderr holds the build's stderr lock, and one that pipes stdout and stderr both reads them
    // through one multi-reader; either way the variants went one at a time on Windows.
    const quiet = struct {
        fn f(run: *std.Build.Step.Run) void {
            run.expectExitCode(0);
            run.has_side_effects = true;
        }
    }.f;
    const module_root = if (target.result.os.tag == .windows) rootPath(b, "zig-out/bin") else rootPath(b, "zig-out/lib");
    const work_root = "zig-out/local-test/building-views/batch";
    const aggregate = b.step("building-views-batch", "Run every building-views-batch-<region> step (longer than one ten-minute foreground command: run the groups one by one) and the report");
    const report_args = [_][]const u8{ "report", inventory_path, "tools/zig/fixtures/bk-views/gate.json", work_root, "docs/superpowers/evidence/building-views" };
    const aggregate_report = b.addRunArtifact(views);
    aggregate_report.setCwd(b.path("."));
    aggregate_report.addArgs(&report_args);
    quiet(aggregate_report);
    for ([_][]const u8{ "africa", "common", "europe", "ussr" }) |region| {
        const group = b.step(b.fmt("building-views-batch-{s}", .{region}), b.fmt("Make the three other quarter turns of every {s} building variant, each also lit by the world's sun at its camera step, into zig-out/remastered/Buildings with bk-views side, check every pack with the engine's reader, compose-pack and decompose, and score them with bk-views style and holdout", .{region}));
        aggregate.dependOn(group);
        aggregate_report.step.dependOn(group);
        for (inventory.families) |family| {
            if (!std.mem.eql(u8, family.region, region)) continue;
            var sides: usize = 0;
            for (family.variants, 0..) |variant, i| {
                const side = variant.side orelse continue;
                sides += @intFromBool(for (family.variants[0..i]) |other| {
                    if (other.side == side) break false;
                } else true);
            }
            for (family.variants) |variant| {
                const name = std.fs.path.basename(variant.path);
                const data = b.fmt("Data/Buildings/{s}", .{variant.path});
                const out = b.fmt("zig-out/remastered/Buildings/{s}", .{std.fs.path.dirname(variant.path).?});
                const work = b.fmt("{s}/{s}", .{ work_root, variant.path });
                const side = b.addRunArtifact(views);
                side.setCwd(b.path("."));
                setUserRootsForTest(side, "bk-views-user");
                // The three turns, and each lit by the sun fixed in the world as
                // the camera step that shows it at facing 0 (M006 round 2).
                side.addArgs(&.{ "side", data, "1,2,3,1l1,2l2,3l3", out, work });
                side.step.dependOn(sprite.install);
                addPathDir(side, rootPath(b, "zig-out/bin"));
                quiet(side);
                const check = b.addRunArtifact(sprite.roundtrip);
                check.setCwd(b.path("."));
                setLeakReportStrict(check);
                setUserRootsForTest(check, "bk-views-user");
                check.addArtifactArg(views);
                check.addArtifactArg(sprite.tool);
                check.addArtifactArg(sprite.check);
                check.addArgs(&.{ module_root, b.fmt("{s}/check", .{work}) });
                const style = b.addRunArtifact(views);
                style.setCwd(b.path("."));
                setUserRootsForTest(style, "bk-views-user");
                style.addArgs(&.{ "style", b.fmt("{s}/style", .{work}), data });
                for (1..4) |k| {
                    check.addArg(b.fmt("{s}/{s}_r{d}", .{ out, name, k }));
                    check.addArg(b.fmt("{s}/{s}_r{d}_l{d}", .{ out, name, k, k }));
                    style.addArg(b.fmt("{s}/{s}.work/{s}_r{d}", .{ work, name, name, k }));
                    style.addArg(b.fmt("{s}/{s}.work/{s}_r{d}_l{d}", .{ work, name, name, k, k }));
                }
                check.step.dependOn(&side.step);
                addPathDir(check, rootPath(b, "zig-out/bin"));
                quiet(check);
                style.step.dependOn(&side.step);
                quiet(style);
                group.dependOn(&check.step);
                group.dependOn(&style.step);
                // The hold-out where the family shows the building from another measured side.
                if (variant.side == null or sides < 2) continue;
                const holdout = b.addRunArtifact(views);
                holdout.setCwd(b.path("."));
                setUserRootsForTest(holdout, "bk-views-user");
                holdout.addArgs(&.{ "holdout", b.fmt("{s}/holdout", .{work}), data });
                quiet(holdout);
                group.dependOn(&holdout.step);
            }
        }
    }
    aggregate.dependOn(&aggregate_report.step);
    const report = b.addRunArtifact(views);
    report.setCwd(b.path("."));
    report.addArgs(&report_args);
    quiet(report);
    b.step("building-views-batch-report", "Write docs/superpowers/evidence/building-views/batch.md and <family>.md with bk-views report from what the building-views-batch-<region> steps left in zig-out/local-test/building-views/batch").dependOn(&report.step);
}

/// The shape models for review (M006 round 4, docs/superpowers/specs/2026-10-25-building-views-design.md):
/// `shapes-models` numbers every object that turns (tools/zig/fixtures/bk-views/shape-ids.json, kept
/// across runs) and writes the vector model of every building variant and simple object, one run per
/// family, to tools/zig/fixtures/bk-views/models; `shapes-review` draws the tracked models, turned to
/// the four sides, into zig-out/review/shapes.pdf.
fn addShapesReview(b: *std.Build, views: *std.Build.Step.Compile) void {
    const ids_path = "tools/zig/fixtures/bk-views/shape-ids.json";
    const models_path = "tools/zig/fixtures/bk-views/models";
    const ids = b.addRunArtifact(views);
    ids.setCwd(b.path("."));
    ids.addArgs(&.{ "ids", ids_path, "Data/Buildings", "Data/Objects/SimpleObjects" });
    ids.expectExitCode(0);
    ids.has_side_effects = true;
    const models_step = b.step("shapes-models", "Number every building variant and simple object in tools/zig/fixtures/bk-views/shape-ids.json and write its vector shape model (named parts: walls, roof sides, chimneys, dormers, towers, low parts, windows, doors, poles) to tools/zig/fixtures/bk-views/models");
    // Every family's variant folders, each family one run: the buildings by
    // the inventory, the simple objects by their folders.
    const io = b.graph.io;
    var families: std.ArrayList([]const []const u8) = .empty;
    const Inventory = struct { families: []const struct { variants: []const struct { path: []const u8 } } };
    b.dependOnFileContents(b.path("tools/zig/fixtures/bk-views/inventory.json"));
    const bytes = b.root.root_dir.handle.readFileAlloc(io, "tools/zig/fixtures/bk-views/inventory.json", b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const inventory = std.json.parseFromSliceLeaky(Inventory, b.allocator, bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    for (inventory.families) |family| {
        var dirs: std.ArrayList([]const u8) = .empty;
        for (family.variants) |v| dirs.append(b.allocator, b.fmt("Data/Buildings/{s}", .{v.path})) catch @panic("OOM");
        families.append(b.allocator, dirs.items) catch @panic("OOM");
    }
    const sorted = struct {
        fn f(bb: *std.Build, path: []const u8) []const []const u8 {
            var dir = bb.root.root_dir.handle.openDir(bb.graph.io, path, .{ .iterate = true }) catch return &.{};
            defer dir.close(bb.graph.io);
            var names: std.ArrayList([]const u8) = .empty;
            var it = dir.iterate();
            while (it.next(bb.graph.io) catch null) |entry| {
                if (entry.kind == .directory) names.append(bb.allocator, bb.allocator.dupe(u8, entry.name) catch @panic("OOM")) catch @panic("OOM");
            }
            std.mem.sort([]const u8, names.items, {}, struct {
                fn less(_: void, x: []const u8, y: []const u8) bool {
                    return std.mem.lessThan(u8, x, y);
                }
            }.less);
            return names.items;
        }
    }.f;
    const has = struct {
        fn f(bb: *std.Build, path: []const u8) bool {
            bb.root.root_dir.handle.access(bb.graph.io, path, .{}) catch return false;
            return true;
        }
    }.f;
    const objects_root = "Data/Objects/SimpleObjects";
    for (sorted(b, objects_root)) |region| for (sorted(b, b.fmt("{s}/{s}", .{ objects_root, region }))) |season| {
        for (sorted(b, b.fmt("{s}/{s}/{s}", .{ objects_root, region, season }))) |family| {
            const family_path = b.fmt("{s}/{s}/{s}/{s}", .{ objects_root, region, season, family });
            var dirs: std.ArrayList([]const u8) = .empty;
            if (has(b, b.fmt("{s}/1.san", .{family_path}))) {
                dirs.append(b.allocator, family_path) catch @panic("OOM");
            } else for (sorted(b, family_path)) |sub| {
                if (has(b, b.fmt("{s}/{s}/1.san", .{ family_path, sub }))) dirs.append(b.allocator, b.fmt("{s}/{s}", .{ family_path, sub })) catch @panic("OOM");
            }
            if (dirs.items.len > 0) families.append(b.allocator, dirs.items) catch @panic("OOM");
        }
    };
    for (families.items) |dirs| {
        const run = b.addRunArtifact(views);
        run.setCwd(b.path("."));
        setUserRootsForTest(run, "bk-views-user");
        run.addArgs(&.{ "models", models_path, ids_path });
        run.addArgs(dirs);
        run.expectExitCode(0);
        run.has_side_effects = true;
        run.step.dependOn(&ids.step);
        models_step.dependOn(&run.step);
    }
    const review = b.addRunArtifact(views);
    review.setCwd(b.path("."));
    review.addArgs(&.{ "review", "zig-out/review/shapes.pdf", ids_path, models_path, "Data/Buildings", objects_root });
    review.expectExitCode(0);
    review.has_side_effects = true;
    b.step("shapes-review", "Draw every tracked shape model (tools/zig/fixtures/bk-views/models) with its 2003 picture and turned to the four sides, labelled <number>.N, .E, .S, .W, into zig-out/review/shapes.pdf").dependOn(&review.step);
}

/// The full 3D objects (docs/superpowers/specs/2026-10-29-full-3d-objects-design.md): every object of
/// tools/zig/fixtures/bk-views/shape-ids.json (each has a tracked mesh) drawn turned with bk-views side,
/// every state rendered from its textured model, into the places the batch and objects-relight use
/// (zig-out/remastered/Buildings and /Objects), each pack checked by the engine's reader as the batch
/// does; and the models themselves (.mod a state, .dds and .tga atlases, paint maps, review pictures)
/// written by bk-views model3d into zig-out/full3d/models/<number>. One step a region
/// (`full3d-<region>`), each object its own runs, so they spread over the cores and every output is
/// the object's alone; `full3d-review` lays out what they wrote in zig-out/review/full3d.pdf with
/// full3d.csv and full3d-ranked.csv, and `full3d` runs them all.
///
/// Every run is cached by zig build, so install-all can make the turns on every pull: each writes into
/// its own cache folder and names what it read in a dep file (`--deps=`: the object's family's Data
/// folders and its mesh and shape fixtures), and bk-views and bk-sprite are inputs too, so a run comes
/// again only when one of those changed. The steps install from the cache folders. The work folders
/// (pictures and source maps, 11 GiB for all objects) are dropped (`--no-work`): nothing reads them.
/// Returns the step that installs the checked turns into the mod of camera-turn-mod.
///
/// A building whose kit views are tracked (tools/zig/fixtures/bk-views/kit-views, rendered outside the
/// repo from its Blender kit model, tools/blender/README.md) shows those in the mod: `bk-views kit` lays
/// them over the object's turns, every turn under every light, each state's picture composed from the kit
/// view with the view's own shadow and the ground picture the turn had, and each one's shadow alone, in a
/// cached run of its own after the object's `side` run; the round trip checks every one of those packs
/// through the engine's reader and against its kit view, and the mod takes that folder in place of the
/// turns. `kit-views` runs them alone. zig-out/remastered/Buildings keeps the turns as `side` drew them.
/// The shadows an object's turn k casts under light index l apart from the pictures it shows there (`bk-views
/// side`'s `<k>s<l>`): its full 3D model flattened on the ground along the Game's sun, as a vehicle's, every turn
/// under every light but turn 0 at light 0 (the 2003 picture with its own shadow). The light index is the camera's
/// step plus the turn the mission's sun stands at (Sources/src/Main/SunTurn.h), so a building at its own facing f
/// shows turn f + s at step s under any of the four, and so does a prop, which shows turn s there.
const facing_shadows = "0s1,0s2,0s3,1s0,1s1,1s2,1s3,2s0,2s1,2s2,2s3,3s0,3s1,3s2,3s3";
/// A prop's: its three turns under every light. Its turn 0 is its 2003 picture, whose shadow alone `side` cannot
/// always compose (ussr/summer/villagefence/09 at light 1: the shadow falls behind the picture, and bk-sprite
/// packs no picture of it); at step 0 under a turned sun the Game lays the shadow of the turn the prop is with
/// the world turned back by the sun (CMOObject::ApplyCameraTurn).
const prop_shadows = "1s0,1s1,1s2,1s3,2s0,2s1,2s2,2s3,3s0,3s1,3s2,3s3";
/// The turns of an object lit by the sun as light index l has it (`<k>l<l>`). A building's are its kit views, which
/// `bk-views kit` lays for every turn and light, so `side` draws only the three a building of facing 0 showed
/// before the sun turned (the winter pictures and the folders kit starts from). A prop has no kit views: `side`
/// draws its three turns under each of the three lights. Turn 0 under a light is the 2003 picture relit
/// (`objects-relight`), which `side` does not draw.
const building_lit = "1l1,2l2,3l3";
const prop_lit = "1l1,1l2,1l3,2l1,2l2,2l3,3l1,3l2,3l3";

fn addFull3d(b: *std.Build, target: std.Build.ResolvedTarget, views: *std.Build.Step.Compile, sprite: BkSprite) *std.Build.Step {
    const ids_path = "tools/zig/fixtures/bk-views/shape-ids.json";
    b.dependOnFileContents(b.path(ids_path));
    // Which objects have a hand model is read below.
    b.dependOnDirectoryMetadata(b.path("tools/zig/fixtures/bk-views/hand-models"));
    const Ids = struct { ids: []const struct { id: u32, path: []const u8 } };
    const ids_bytes = b.root.root_dir.handle.readFileAlloc(b.graph.io, ids_path, b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const ids = std.json.parseFromSliceLeaky(Ids, b.allocator, ids_bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    const module_root = if (target.result.os.tag == .windows) rootPath(b, "zig-out/bin") else rootPath(b, "zig-out/lib");
    // bk-sprite as sprite.install puts it in zig-out/bin, beside the libraries it loads. Its
    // artifact's path is not used: Zig resolves it to one of the artifact's installed copies,
    // and install-all also copies it beside ResourceEditor in the staged game, which
    // install-game rewrites while these runs go, so their cache missed at random.
    const sprite_bin = b.fmt("zig-out/bin/bk-sprite{s}", .{target.result.exeFileExt()});
    const review = b.addRunArtifact(views);
    review.setCwd(b.path("."));
    review.addArgs(&.{ "full3d-review", "zig-out/review/full3d.pdf", "zig-out/full3d/models" });
    review.expectExitCode(0);
    review.has_side_effects = true;
    const all = b.step("full3d", "Run every full3d-<region> step and full3d-review (longer than one ten-minute foreground command: run the regions one by one)");
    // The buildings whose kit views are tracked, by their path under Data/Buildings.
    const kit_root = "tools/zig/fixtures/bk-views/kit-views";
    b.dependOnFileContents(b.path(kit_root ++ "/index.json"));
    const KitIndex = []const struct { path: []const u8 };
    const kit_bytes = b.root.root_dir.handle.readFileAlloc(b.graph.io, kit_root ++ "/index.json", b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const kit_index = std.json.parseFromSliceLeaky(KitIndex, b.allocator, kit_bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    var kit_found: usize = 0;
    const kit_step = b.step("kit-views", "Lay the kit views of every building of tools/zig/fixtures/bk-views/kit-views over its turns with bk-views kit (after its full3d side run), check every pack against its kit view through the engine's reader, and install them into the mod zig-out/remastered/mods/remastered_views (part of full3d-mod, camera-turn-mod and install-all)");
    const mod = b.step("full3d-mod", "Install the turns of every object the full3d-<region> steps make, each pack checked by the engine's reader, into the mod zig-out/remastered/mods/remastered_views (part of camera-turn-mod and install-all)");
    // The objects whose kit views are tracked, by their path under Data/Objects: the rocks (terra objects) and
    // the market stalls and heaps of sand (props). Such a prop is one of shape-ids.json: its kit views lie over the turns `side`
    // draws of it, as a building's do, in the regions' loop. A rock comes after that loop.
    const object_root = "tools/zig/fixtures/bk-views/kit-objects";
    b.dependOnFileContents(b.path(object_root ++ "/index.json"));
    const object_bytes = b.root.root_dir.handle.readFileAlloc(b.graph.io, object_root ++ "/index.json", b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const object_index = std.json.parseFromSliceLeaky(KitIndex, b.allocator, object_bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    const object_step = b.step("kit-objects", "Lay the kit views of every object of tools/zig/fixtures/bk-views/kit-objects with bk-views kit (a rock's over its own folder as its turns with --own-turns, a prop's, such as a market stall or a heap of sand, over its full3d turns), check every pack against its kit view through the engine's reader, and install them into the mod zig-out/remastered/mods/remastered_views (part of kit-views, full3d-mod, camera-turn-mod and install-all)");
    for ([_][]const u8{ "africa", "common", "europe", "ussr" }) |region| {
        const group = b.step(b.fmt("full3d-{s}", .{region}), b.fmt("Render the turns of every {s} building and object (each state from its own textured model, each turn also lit by the world's sun) with bk-views side into zig-out/remastered, check every pack with the engine's reader, and write the models with bk-views model3d to zig-out/full3d/models", .{region}));
        all.dependOn(group);
        for (ids.ids) |e| {
            const under = if (std.mem.startsWith(u8, e.path, "Buildings/")) e.path["Buildings/".len..] else e.path["Objects/SimpleObjects/".len..];
            if (!std.mem.startsWith(u8, under, region) or under[region.len] != '/') continue;
            const data = b.fmt("Data/{s}", .{e.path});
            const parent = std.fs.path.dirname(e.path).?;
            const name = std.fs.path.basename(e.path);
            const side = b.addRunArtifact(views);
            side.setCwd(b.path("."));
            setUserRootsForTest(side, "bk-views-user");
            // A building may stand at its own facing f (the Map Editor's Q and E)
            // and shows turn f + s at camera step s, casting the shadow of that
            // turn under the world's sun (`facing_shadows`). A prop shows turn s at
            // step s. Both under the light the step and the mission's sun give.
            const building = std.mem.startsWith(u8, e.path, "Buildings/");
            const kit_path: ?[]const u8 = for (kit_index) |k| {
                if (building and std.ascii.eqlIgnoreCase(k.path, under)) break k.path;
            } else null;
            // A prop with a kit model (a market stall): the mod shows the model at every step and under
            // every light, and the turns `side` projects from its 2003 picture nowhere (a stall is cloth on
            // a frame; the picture's stripes lay smeared over the blocks' tops, review 2026-12-03).
            const object_path: ?[]const u8 = for (object_index) |o| {
                if (!building and std.ascii.eqlIgnoreCase(o.path, e.path["Objects/".len..])) break o.path;
            } else null;
            // A model written by hand also replaces the 2003 picture at turn 0,
            // in a folder named as the variant's own that the mod lays over it.
            const hand_json = b.fmt("tools/zig/fixtures/bk-views/hand-models/{s}.json", .{name});
            const handmade = if (b.root.root_dir.handle.access(b.graph.io, hand_json, .{})) |_| true else |_| false;
            side.addArgs(&.{ "side", data, b.fmt("{s}1,2,3,{s},{s}", .{ if (handmade) "0," else "", if (building) building_lit else prop_lit, if (building) facing_shadows else prop_shadows }) });
            side.addArg("--mirror=tools/zig/views-mirror.txt");
            side.addFileInput(b.path("tools/zig/views-mirror.txt"));
            // A state's file added to the model is no input of the last run's dep file.
            if (handmade) for ([_][]const u8{ "1w.png", "2.json", "2.png", "2w.png", "3.json", "3.png", "3w.png" }) |part| {
                const optional = b.fmt("tools/zig/fixtures/bk-views/hand-models/{s}_{s}", .{ name, part });
                if (b.root.root_dir.handle.access(b.graph.io, optional, .{})) |_| side.addFileInput(b.path(optional)) else |_| {}
            };
            const turns = side.addOutputDirectoryArg(name);
            side.addArg("--no-work");
            _ = side.addPrefixedDepFileOutputArg("--deps=", "deps.d");
            // bk-sprite composes every pack; the engine libraries it loads are not inputs.
            side.addFileInput(b.path(sprite_bin));
            side.step.dependOn(sprite.install);
            addPathDir(side, rootPath(b, "zig-out/bin"));
            side.expectExitCode(0);
            const check = b.addRunArtifact(sprite.roundtrip);
            check.setCwd(b.path("."));
            setLeakReportStrict(check);
            setUserRootsForTest(check, "bk-views-user");
            check.addArtifactArg(views);
            check.addArg(rootPath(b, sprite_bin));
            check.addFileInput(b.path(sprite_bin));
            check.addArtifactArg(sprite.check);
            check.addArgs(&.{ module_root, b.fmt("zig-out/local-test/full3d/check/{s}", .{e.path}) });
            check.step.dependOn(sprite.install);
            // The turns' paths name the side run's cache folder, so the check comes again
            // exactly when the turns did.
            if (handmade) check.addDirectoryArg(turns.path(b, name));
            for (1..4) |k| {
                check.addDirectoryArg(turns.path(b, b.fmt("{s}_r{d}", .{ name, k })));
                for (1..4) |l| {
                    if (!building or l == k) check.addDirectoryArg(turns.path(b, b.fmt("{s}_r{d}_l{d}", .{ name, k, l })));
                }
            }
            for (0..4) |k| for (0..4) |s| {
                if (k + s > 0 and (building or k > 0)) check.addDirectoryArg(turns.path(b, b.fmt("{s}_r{d}_s{d}", .{ name, k, s })));
            };
            addPathDir(check, rootPath(b, "zig-out/bin"));
            check.expectExitCode(0);
            const remastered = b.addInstallDirectory(.{ .source_dir = turns, .install_dir = .prefix, .install_subdir = b.fmt("remastered/{s}", .{parent}) });
            remastered.step.dependOn(&check.step);
            group.dependOn(&remastered.step);
            // What the mod shows of the object: its turns, or its kit views laid over them.
            var shown = turns;
            var shown_checked = &check.step;
            if (kit_path != null) kit_found += 1;
            const kit_views: ?[]const u8 = if (kit_path) |path| b.fmt("{s}/{s}", .{ kit_root, path }) else if (object_path) |path| b.fmt("{s}/{s}", .{ object_root, path }) else null;
            if (kit_views) |kit_dir| {
                const kit = b.addRunArtifact(views);
                kit.setCwd(b.path("."));
                setUserRootsForTest(kit, "bk-views-user");
                kit.addArgs(&.{ "kit", kit_dir, data });
                kit.addDirectoryArg(turns);
                shown = kit.addOutputDirectoryArg(name);
                _ = kit.addPrefixedDepFileOutputArg("--deps=", "deps.d");
                kit.addFileInput(b.path(sprite_bin));
                kit.step.dependOn(sprite.install);
                addPathDir(kit, rootPath(b, "zig-out/bin"));
                kit.expectExitCode(0);
                const kit_check = b.addRunArtifact(sprite.roundtrip);
                kit_check.setCwd(b.path("."));
                setLeakReportStrict(kit_check);
                setUserRootsForTest(kit_check, "bk-views-user");
                kit_check.addArtifactArg(views);
                kit_check.addArg(rootPath(b, sprite_bin));
                kit_check.addFileInput(b.path(sprite_bin));
                kit_check.addArtifactArg(sprite.check);
                kit_check.addArgs(&.{ module_root, b.fmt("zig-out/local-test/full3d/kit-check/{s}", .{e.path}), b.fmt("--kit={s}", .{kit_dir}) });
                kit_check.step.dependOn(sprite.install);
                // The kit folders' paths name the kit run's cache folder, which changes with
                // the kit views and with the turns under them. Every folder kit lays a view in:
                // each turn under each light, and each one's shadow alone.
                for (0..4) |k| for (0..4) |l| {
                    kit_check.addDirectoryArg(shown.path(b, if (l != 0) b.fmt("{s}_r{d}_l{d}", .{ name, k, l }) else if (k != 0) b.fmt("{s}_r{d}", .{ name, k }) else name));
                    if (k + l != 0) kit_check.addDirectoryArg(shown.path(b, b.fmt("{s}_r{d}_s{d}", .{ name, k, l })));
                };
                addPathDir(kit_check, rootPath(b, "zig-out/bin"));
                kit_check.expectExitCode(0);
                kit_check.step.dependOn(&check.step);
                shown_checked = &kit_check.step;
            }
            // The mod's data folder spells the top folders as the Game's Data does.
            const top = std.mem.indexOfScalar(u8, parent, '/').?;
            const in_mod = b.addInstallDirectory(.{ .source_dir = shown, .install_dir = .prefix, .install_subdir = b.fmt("remastered/mods/remastered_views/data/{s}{s}", .{ if (std.mem.eql(u8, parent[0..top], "Buildings")) "buildings" else "objects", parent[top..] }) });
            in_mod.step.dependOn(shown_checked);
            mod.dependOn(&in_mod.step);
            if (kit_path != null) kit_step.dependOn(&in_mod.step);
            if (object_path != null) object_step.dependOn(&in_mod.step);
            const model = b.addRunArtifact(views);
            model.setCwd(b.path("."));
            setUserRootsForTest(model, "bk-views-user");
            model.addArg("model3d");
            const models = model.addOutputDirectoryArg("models");
            model.addArg(data);
            _ = model.addPrefixedDepFileOutputArg("--deps=", "deps.d");
            model.expectExitCode(0);
            const install_model = b.addInstallDirectory(.{ .source_dir = models, .install_dir = .prefix, .install_subdir = "full3d/models" });
            group.dependOn(&install_model.step);
            review.step.dependOn(&install_model.step);
        }
    }
    // A kit view of a building without a tracked mesh has no turns to lie over.
    if (kit_found != kit_index.len) for (kit_index) |k| {
        const known = for (ids.ids) |e| {
            if (std.mem.startsWith(u8, e.path, "Buildings/") and std.ascii.eqlIgnoreCase(k.path, e.path["Buildings/".len..])) break true;
        } else false;
        if (!known) std.debug.panic("{s}/{s}: no building of {s} has this path", .{ kit_root, k.path, ids_path });
    };
    // A rock: `side` draws no turns of it, so `bk-views kit --own-turns` starts each turn from the object's own
    // folder; the Game then stands such a terra object in the scene as an object (CMOObject::Create).
    for (object_index) |o| {
        const turned = for (ids.ids) |e| {
            if (std.mem.startsWith(u8, e.path, "Objects/") and std.ascii.eqlIgnoreCase(o.path, e.path["Objects/".len..])) break true;
        } else false;
        if (turned) continue;
        const data = b.fmt("Data/Objects/{s}", .{o.path});
        const parent = std.fs.path.dirname(o.path).?;
        const name = std.fs.path.basename(o.path);
        const kit_dir = b.fmt("{s}/{s}", .{ object_root, o.path });
        const kit = b.addRunArtifact(views);
        kit.setCwd(b.path("."));
        setUserRootsForTest(kit, "bk-views-user");
        kit.addArgs(&.{ "kit", kit_dir, data, "--own-turns" });
        const shown = kit.addOutputDirectoryArg(name);
        _ = kit.addPrefixedDepFileOutputArg("--deps=", "deps.d");
        kit.addFileInput(b.path(sprite_bin));
        kit.step.dependOn(sprite.install);
        addPathDir(kit, rootPath(b, "zig-out/bin"));
        kit.expectExitCode(0);
        const kit_check = b.addRunArtifact(sprite.roundtrip);
        kit_check.setCwd(b.path("."));
        setLeakReportStrict(kit_check);
        setUserRootsForTest(kit_check, "bk-views-user");
        kit_check.addArtifactArg(views);
        kit_check.addArg(rootPath(b, sprite_bin));
        kit_check.addFileInput(b.path(sprite_bin));
        kit_check.addArtifactArg(sprite.check);
        kit_check.addArgs(&.{ module_root, b.fmt("zig-out/local-test/full3d/kit-check/Objects/{s}", .{o.path}), b.fmt("--kit={s}", .{kit_dir}) });
        kit_check.step.dependOn(sprite.install);
        for (0..4) |k| for (0..4) |l| {
            kit_check.addDirectoryArg(shown.path(b, if (l != 0) b.fmt("{s}_r{d}_l{d}", .{ name, k, l }) else if (k != 0) b.fmt("{s}_r{d}", .{ name, k }) else name));
            if (k + l != 0) kit_check.addDirectoryArg(shown.path(b, b.fmt("{s}_r{d}_s{d}", .{ name, k, l })));
        };
        addPathDir(kit_check, rootPath(b, "zig-out/bin"));
        kit_check.expectExitCode(0);
        const in_mod = b.addInstallDirectory(.{ .source_dir = shown, .install_dir = .prefix, .install_subdir = b.fmt("remastered/mods/remastered_views/data/objects/{s}", .{parent}) });
        in_mod.step.dependOn(&kit_check.step);
        object_step.dependOn(&in_mod.step);
    }
    // The 2003 packs painted over or cut by program (the little winter fir with snow, the bridge slabs
    // without their painted bank): each folder of the index is laid by `bk-views repaint` and installed
    // beside the 2003 folder's place in the mod under the suffix the Game looks for (CameraTurn.h:
    // RemasteredPath, BareSpanPath). The pack's `.san` is the 2003 one, so no pack is composed.
    const repaint_root = "tools/zig/fixtures/bk-views/repaint";
    b.dependOnFileContents(b.path(repaint_root ++ "/index.json"));
    const RepaintIndex = []const struct { path: []const u8, suffix: []const u8 };
    const repaint_bytes = b.root.root_dir.handle.readFileAlloc(b.graph.io, repaint_root ++ "/index.json", b.allocator, .limited(8 * 1024 * 1024)) catch |err| @panic(@errorName(err));
    const repaint_index = std.json.parseFromSliceLeaky(RepaintIndex, b.allocator, repaint_bytes, .{ .ignore_unknown_fields = true }) catch |err| @panic(@errorName(err));
    const repaint_step = b.step("repainted-packs", "Lay the pictures of tools/zig/fixtures/bk-views/repaint over their 2003 packs with bk-views repaint (the little winter fir with snow as <fir>_rm, shown in Remastered mode; the bridge slabs without their painted bank as <variant>_bare, shown at the turned camera steps) and install them into the mod zig-out/remastered/mods/remastered_views (part of full3d-mod, camera-turn-mod and install-all)");
    for (repaint_index) |r| {
        const parent = std.fs.path.dirname(r.path).?;
        const name = b.fmt("{s}{s}", .{ std.fs.path.basename(r.path), r.suffix });
        const lay = b.addRunArtifact(views);
        lay.setCwd(b.path("."));
        setUserRootsForTest(lay, "bk-views-user");
        lay.addArgs(&.{ "repaint", b.fmt("Data/{s}", .{r.path}), b.fmt("{s}/{s}", .{ repaint_root, r.path }) });
        const laid = lay.addOutputDirectoryArg(name);
        _ = lay.addPrefixedDepFileOutputArg("--deps=", "deps.d");
        lay.expectExitCode(0);
        // The mod's data folder spells the top folders as the Game's Data does.
        const top = std.mem.indexOfScalar(u8, parent, '/').?;
        const in_mod = b.addInstallDirectory(.{ .source_dir = laid, .install_dir = .prefix, .install_subdir = b.fmt("remastered/mods/remastered_views/data/{s}{s}/{s}", .{ if (std.mem.eql(u8, parent[0..top], "Bridges")) "bridges" else "objects", parent[top..], name }) });
        repaint_step.dependOn(&in_mod.step);
        // A flora picture is shown at the turned steps lit by the sun fixed in the world (`1_l<k>`,
        // objects-relight); the repainted one is relit the same way, into the same folder.
        if (std.mem.startsWith(u8, r.path, "Objects/")) {
            const relight = b.addRunArtifact(views);
            relight.setCwd(b.path("."));
            setUserRootsForTest(relight, "bk-views-user");
            relight.addArg("relight");
            relight.addDirectoryArg(laid);
            const relit = relight.addOutputDirectoryArg(name);
            relight.addFileInput(b.path(sprite_bin));
            relight.step.dependOn(sprite.install);
            addPathDir(relight, rootPath(b, "zig-out/bin"));
            relight.expectExitCode(0);
            const relit_in_mod = b.addInstallDirectory(.{ .source_dir = relit, .install_dir = .prefix, .install_subdir = b.fmt("remastered/mods/remastered_views/data/objects{s}/{s}", .{ parent[top..], name }) });
            repaint_step.dependOn(&relit_in_mod.step);
        }
    }
    mod.dependOn(repaint_step);
    mod.dependOn(object_step);
    kit_step.dependOn(object_step);
    b.step("full3d-review", "Lay out every model bk-views model3d wrote to zig-out/full3d/models (the full3d-<region> steps) in zig-out/review/full3d.pdf, with full3d.csv and the ranked needs-paint and needs-mesh-fix lists in full3d-ranked.csv").dependOn(&review.step);
    all.dependOn(&review.step);
    return mod;
}

/// A build-root-relative path with the host's separators, as a tool prints it.
/// The replacement runs only on a Windows host (this file compiles for the
/// host, so Linux never analyses the branch); replaceOwned allocates the
/// result, because b.dupe's slice is const there.
fn hostPath(b: *std.Build, path: []const u8) []const u8 {
    const copy = b.dupe(path);
    if (std.fs.path.sep == '\\') return std.mem.replaceOwned(u8, b.allocator, copy, "/", "\\") catch @panic("OOM");
    return copy;
}

fn addEditorBridgeTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    // install-game stages every shared library the engine needs - StreamIO,
    // StreamIOOptionsAbi, PlatformRuntime, SDL3 and the rest - so the run step
    // installs none of them itself. The map file tier has to; it runs from the
    // build cache and there is nothing staged for it.
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
    // 03-08 Task 1: the fixture mod TestModsListSetAndClear needs, staged
    // beside the test binary - never a dependency of install_exe/install-game
    // itself (see its own doc comment at the call site).
    install_fixture_mod_step: *std.Build.Step,
) void {
    // The recipe of gfxgpu-factory-test, which is the C++ executable this
    // repository already runs on Linux CI. See the note in addMapFileTest.
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Formats"));
    module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{
        .files = &.{"tools/zig/editor_bridge_test.cpp"},
        .flags = cppflagsForOptimize(optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    // This executable hosts the same engine the game does, so on Windows it
    // needs the same imports the game executable links. Discovering them one
    // missing symbol at a time costs a CI round each: COM through _com_util and
    // _variant_t (Platform/LegacyVariant.h via Initialization.cpp) brought
    // VariantClear, _com_issue_error, CoCreateGuid and SysAllocString; the
    // version information in Misc brought GetFileVersionInfoSizeA,
    // GetFileVersionInfoA and VerQueryValueA. The list is addGame's, minus the
    // splash-screen resources, which a test has no window to show.
    if (target.result.os.tag == .windows) {
        linkComSupport(module, optimize);
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        module.linkSystemLibrary("shlwapi", .{});
        module.linkSystemLibrary("advapi32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("gdi32", .{});
        module.linkSystemLibrary("shell32", .{});
    }
    module.linkLibrary(editor_bridge);
    module.linkLibrary(map_file);
    module.linkLibrary(main_lib);
    module.linkLibrary(randommapgen);
    module.linkLibrary(formats);
    module.linkLibrary(misc);
    // Main brings Lua (the Script class) and zlib with it, the way addGame does.
    module.linkLibrary(lualib);
    module.linkLibrary(zlib);
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);

    const exe = b.addExecutable(.{ .name = "editor-bridge-test", .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    // Engine modules resolve RTTI and the host globals from the executable,
    // as they do from Game and MapEditor.
    if (target.result.os.tag == .linux) exe.rdynamic = true;
    // Loader-relative, because this binary runs from the installation and not
    // from the build cache its link-time rpath points at.
    switch (target.result.os.tag) {
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }

    // Staged beside Game rather than added to the shipped file list: every
    // engine module derives its roots from the running executable's location,
    // so this has to live in the installation it starts - but a test binary has
    // no business in a release layout or a package, so it is installed on its
    // own and stage.zig never hears about it.
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});

    const run = b.addRunArtifact(exe);
    // The engine logs its modules and maps on stderr; a pass keeps them, a failure shows them.
    captureStdErrForFailure(run);
    setLeakReportStrict(run);
    // Run from the installation, and tell it so: cwd is what the engine's
    // relative data names resolve against.
    run.setCwd(b.path(stage_root));
    run.addArg(".");
    // Where the test may write. Shipped Data is read-only for every tier: a run
    // that is killed halfway must not leave a map behind in the installation.
    run.addArg(rootPath(b, "zig-out/local-test"));
    // CI runs the list in slices side by side (kShardStarts in the test); 0 is
    // the whole list.
    const shard = b.option(u32, "editor-bridge-shard", "test-editor-bridge: run only slice k (from 1) of the full list, for CI jobs side by side (default 0, the whole list)") orelse 0;
    if (shard > 0) run.addArgs(&.{ "--shard", b.fmt("{d}", .{shard}) });
    // It reads the staged Data and engine, neither a file input of this step,
    // so a cached pass would say nothing about the installation now (the
    // same reason map-editor-smoke and test-map-editor-engine set this).
    run.has_side_effects = true;
    run.step.dependOn(install_exe);
    run.step.dependOn(install_fixture_mod_step);
    setFixtureModsRoot(run);
    const step = b.step("test-editor-bridge", "Open maps through the engine and check what it saves");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);

    // 04-13 (D-25 item 4): bridges, fences, entrenchments and the cascade
    // delete on every Data/Maps map, undone, must save the unedited bytes.
    // Local only, like test-map-files-m2-sweep: not in the default test step
    // or CI.
    const run_m2_sweep = b.addRunArtifact(exe);
    captureStdErrForFailure(run_m2_sweep);
    setLeakReportStrict(run_m2_sweep);
    run_m2_sweep.setCwd(b.path(stage_root));
    run_m2_sweep.addArg(".");
    run_m2_sweep.addArg(rootPath(b, "zig-out/local-test"));
    run_m2_sweep.addArg("--m2-sweep");
    run_m2_sweep.has_side_effects = true;
    run_m2_sweep.step.dependOn(install_exe);
    run_m2_sweep.step.dependOn(install_fixture_mod_step);
    setFixtureModsRoot(run_m2_sweep);
    const step_m2_sweep = b.step("test-editor-bridge-m2-sweep", "Draw, delete and undo bridges, fences, entrenchments and cascades on every Data/Maps map through the engine and compare the bytes");
    step_m2_sweep.dependOn(&exe.step);
    if (test_mode == .run) step_m2_sweep.dependOn(&run_m2_sweep.step);

    // 05-05: the players, the unit creation and Check Map's fixes through the engine,
    // alone (the full tier above runs them too, among everything else).
    const run_m3_players = b.addRunArtifact(exe);
    captureStdErrForFailure(run_m3_players);
    setLeakReportStrict(run_m3_players);
    run_m3_players.setCwd(b.path(stage_root));
    run_m3_players.addArg(".");
    run_m3_players.addArg(rootPath(b, "zig-out/local-test"));
    run_m3_players.addArg("--m3-players-only");
    run_m3_players.has_side_effects = true;
    run_m3_players.step.dependOn(install_exe);
    const step_m3_players = b.step("test-editor-bridge-m3-players", "Add and delete players, edit the unit creation and apply Check Map's fixes through the engine and compare the bytes");
    step_m3_players.dependOn(&exe.step);
    if (test_mode == .run) step_m3_players.dependOn(&run_m3_players.step);

    // 05-07: the Minimap panel's reads and Create Minimap Images through the engine,
    // alone (the full tier above runs them too, among everything else).
    const run_m3_minimap = b.addRunArtifact(exe);
    captureStdErrForFailure(run_m3_minimap);
    setLeakReportStrict(run_m3_minimap);
    run_m3_minimap.setCwd(b.path(stage_root));
    run_m3_minimap.addArg(".");
    run_m3_minimap.addArg(rootPath(b, "zig-out/local-test"));
    run_m3_minimap.addArg("--m3-minimap-only");
    run_m3_minimap.has_side_effects = true;
    run_m3_minimap.step.dependOn(install_exe);
    const step_m3_minimap = b.step("test-editor-bridge-m3-minimap", "Read the minimap's tiles, colours and markers and create its pictures through the engine and check them");
    step_m3_minimap.dependOn(&exe.step);
    if (test_mode == .run) step_m3_minimap.dependOn(&run_m3_minimap.step);

    // 05-08: Create Random Map through the engine's own generator, alone (the full
    // tier above runs it too, among everything else): the refusals, the seed, the
    // output folders, the mod stamp and the generated map's open.
    const run_m3_rmg = b.addRunArtifact(exe);
    captureStdErrForFailure(run_m3_rmg);
    setLeakReportStrict(run_m3_rmg);
    run_m3_rmg.setCwd(b.path(stage_root));
    run_m3_rmg.addArg(".");
    run_m3_rmg.addArg(rootPath(b, "zig-out/local-test"));
    run_m3_rmg.addArg("--m3-rmg-only");
    run_m3_rmg.has_side_effects = true;
    run_m3_rmg.step.dependOn(install_exe);
    run_m3_rmg.step.dependOn(install_fixture_mod_step);
    setFixtureModsRoot(run_m3_rmg);
    const step_m3_rmg = b.step("test-editor-bridge-m3-rmg", "Generate random maps through the engine with seeds and check the files, the refusals and the mod stamp");
    step_m3_rmg.dependOn(&exe.step);
    if (test_mode == .run) step_m3_rmg.dependOn(&run_m3_rmg.step);

    // 05-06: the Layers menu's probe (what each layer does in this renderer) and the
    // layer entries through the engine, alone (the full tier above runs them too).
    const run_m3_layers = b.addRunArtifact(exe);
    captureStdErrForFailure(run_m3_layers);
    setLeakReportStrict(run_m3_layers);
    run_m3_layers.setCwd(b.path(stage_root));
    run_m3_layers.addArg(".");
    run_m3_layers.addArg(rootPath(b, "zig-out/local-test"));
    run_m3_layers.addArg("--m3-layers-only");
    run_m3_layers.has_side_effects = true;
    run_m3_layers.step.dependOn(install_exe);
    const step_m3_layers = b.step("test-editor-bridge-m3-layers", "Measure what each Layers menu toggle does in the renderer and drive them through the engine");
    step_m3_layers.dependOn(&exe.step);
    if (test_mode == .run) step_m3_layers.dependOn(&run_m3_layers.step);

    // 05-05: the fixture maps the Check Map scenario and the railroad guard's game
    // proof open. `--craft <kind> <file>` writes one under zig-out/local-test
    // (CraftFixture in editor_bridge_test.cpp); the scenario steps depend on this
    // step. The two crafts run one after the other, so two engines never start at once.
    const craft_step = b.step("editor-craft-fixtures", "Craft the Check Map and short-railroad fixture maps under zig-out/local-test");
    const craft_kinds = [_][2][]const u8{
        .{ "short-railroad", "m3-short-railroad.bzm" },
        .{ "check-map", "m3-check-map.bzm" },
    };
    var previous_craft: ?*std.Build.Step = null;
    for (craft_kinds) |entry| {
        const run_craft = b.addRunArtifact(exe);
        captureStdErrForFailure(run_craft);
        setLeakReportStrict(run_craft);
        run_craft.setCwd(b.path(stage_root));
        run_craft.addArg(".");
        run_craft.addArg(rootPath(b, "zig-out/local-test"));
        run_craft.addArg("--craft");
        run_craft.addArg(entry[0]);
        run_craft.addArg(entry[1]);
        run_craft.has_side_effects = true;
        run_craft.step.dependOn(install_exe);
        if (previous_craft) |earlier| run_craft.step.dependOn(earlier);
        previous_craft = &run_craft.step;
        if (test_mode == .run) craft_step.dependOn(&run_craft.step);
    }
}

// S04 T01: the resource bridge's smoke tier. One executable linking the same
// static libraries test-editor-bridge links (the "five engine targets" the
// slice plan names: EditorBridge, MapFile, Main, RandomMapGen, Formats, Misc,
// PlatformRuntime and SDL - a bake of the game's engine), staged beside Game
// so NPlatform::Paths derives the right roots on every runner. On a host
// without a GPU (CI's Linux runner, three of the six) the executable prints
// "skipped: no GPU device" and exits 0 - the same gate editor_bridge_test
// uses, with BK_REQUIRE_ENGINE=1 turning a skip into a failure on the
// runners that do have a device (so a regression there cannot hide as a
// skip). The step gates test_mode == .run, so the configure-only build
// (zig build) compiles the executable but does not run it.
/// The D-11 comparator as a static library, for the engine-hosted tiers that
/// compare an export with a shipped file (test-resource-bridge's round trips).
/// It is compiled apart from them because its Scene sources take their StdAfx.h
/// from the Scene folder, which the tiers' own include order would not give.
fn addResourceComparatorLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    sdl_include: std.Build.LazyPath,
) *std.Build.Step.Compile {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    module.addIncludePath(b.path("Sources/src/StreamIO"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/ResourceModel/comparator.cpp",
            "Sources/src/ResourceModel/dxt_gate.cpp",
            "Sources/src/Image/DxtCodec.cpp",
            "Sources/src/Scene/ParticleSourceData.cpp",
            "Sources/src/Scene/SmokinParticleSourceData.cpp",
            "Sources/src/Scene/Track.cpp",
        },
        .flags = cppflagsForOptimize(optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMacosSysrootPaths(b, module, target);
    return b.addLibrary(.{ .name = "ResourceComparator", .linkage = .static, .root_module = module });
}

/// What differs between the engine-hosted resource tiers that share addResourceBridge's
/// build: the executable and its source, the step, and what the run is handed.
const ResourceBridgeTier = struct {
    exe_name: []const u8,
    source: []const u8,
    step_name: []const u8,
    step_description: []const u8,
    /// The third-party mod's data folder (-Dmod-root), exported as BK_MOD_ROOT to the mod
    /// round-trip tier; null for the bridge tier, whose arguments are the fixture folders.
    mod_root: ?[]const u8 = null,
    mod_roundtrip: bool = false,
};

fn addResourceBridge(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    comparator_lib: *std.Build.Step.Compile,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
    tier: ResourceBridgeTier,
) void {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Formats"));
    module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    module.addIncludePath(b.path("Sources/src/EditorBridge"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{
        .files = &.{tier.source},
        .flags = cppflagsForOptimize(optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    if (target.result.os.tag == .windows) {
        linkComSupport(module, optimize);
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        module.linkSystemLibrary("shlwapi", .{});
        module.linkSystemLibrary("advapi32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("gdi32", .{});
        module.linkSystemLibrary("shell32", .{});
    }
    module.linkLibrary(comparator_lib);
    module.linkLibrary(editor_bridge);
    module.linkLibrary(map_file);
    module.linkLibrary(main_lib);
    module.linkLibrary(randommapgen);
    module.linkLibrary(formats);
    module.linkLibrary(misc);
    module.linkLibrary(lualib);
    module.linkLibrary(zlib);
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);

    const exe = b.addExecutable(.{ .name = tier.exe_name, .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    // Linux loader pitfalls the Map Editor already solved (AGENTS.md):
    // rdynamic so engine modules resolve host RTTI and $ORIGIN rpath so the
    // staged binary finds libStreamIO etc. beside itself.
    if (target.result.os.tag == .linux) exe.rdynamic = true;
    switch (target.result.os.tag) {
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }

    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});

    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    run.setCwd(b.path(stage_root));
    // The bridge's diagnostics (the preview-clock stall detector, the preview
    // timer trace) are BK_DEBUG_LOG-gated in a release build; a tier built
    // with --release must still print them when it stalls, as
    // resource-editor-game-reads-it does.
    run.setEnvironmentVariable("BK_DEBUG_LOG", "1");
    // A C ABI block left at exit is printed with its stack (bk_memory.zig's
    // Traced): the Linux runner's one such leak never showed anywhere else.
    run.setEnvironmentVariable("BK_MEM_TRACE_CABI", "1");
    run.addArg(".");
    if (tier.mod_roundtrip) {
        // The tracked mini-mod's data folder, then the scratch root. The real mod, when there
        // is one, reaches the run as BK_MOD_ROOT (the build option -Dmod-root sets it here;
        // an environment variable already set passes through).
        run.addArg(rootPath(b, "tools/zig/fixtures/mod-roundtrip/data"));
        run.addArg(rootPath(b, "zig-out/local-test/mod-roundtrip"));
        if (tier.mod_root) |mod_root| run.setEnvironmentVariable("BK_MOD_ROOT", mod_root);
    } else {
        // T02: the Project+Tree sub-step needs the 21 fixture folders. The source
        // dir of the fixture tree is handed as argv[2]; the test writes its
        // temporary round-trip copies under argv[3] (zig-out/local-test/...).
        run.addArg(rootPath(b, "tools/zig/fixtures/resource_editor"));
        run.addArg(rootPath(b, "zig-out/local-test/resource_editor/t02"));
        // CI runs the bridge tier in slices side by side (kShardStarts in the
        // test); 0 is the whole run.
        const shard = b.option(u32, "resource-bridge-shard", "test-resource-bridge: run only slice k (from 1), for CI jobs side by side (default 0, the whole run)") orelse 0;
        if (shard > 0) run.addArgs(&.{ "--shard", b.fmt("{d}", .{shard}) });
    }
    // Reads the staged Data and modules, neither a file input of this step:
    // a cached pass would say nothing about the installation now.
    run.has_side_effects = true;
    run.step.dependOn(install_exe);
    const step = b.step(tier.step_name, tier.step_description);
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

/// The static libraries MapEditor's executables link: the engine
/// addEditorBridgeTest hosts, with the bridge in front.
const MapEditorEngine = struct {
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
};

/// What addMapEditor hands back: the MapEditor executable (the package
/// steps stage its exact binary) and view.zig's test step, which
/// test-map-editor-view depends on.
const MapEditorBuild = struct {
    exe: *std.Build.Step.Compile,
    view_test_step: *std.Build.Step,
};

fn addMapEditor(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_imgui_module: *std.Build.Module,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
    // 03-08 Task 1: the fixture mod the -mod=EditorTestMod host-check run
    // below needs - never a dependency of install_exe/install-map-editor.
    install_fixture_mod_step: *std.Build.Step,
) MapEditorBuild {
    const engine: MapEditorEngine = .{
        .editor_bridge = editor_bridge,
        .map_file = map_file,
        .formats = formats,
        .randommapgen = randommapgen,
        .misc = misc,
        .main_lib = main_lib,
        .lualib = lualib,
        .zlib = zlib,
        .platform_runtime = platform_runtime,
        .sdl_dynamic = sdl_dynamic,
    };
    const app_kit = editorAppKit(b, target, optimize, toolchain, editor_imgui_module, sdl_include);
    const sdl_module = app_kit.sdl;
    const kit_module = app_kit.kit;
    // The editor core for the app's target. The core tier's module
    // (test-editor-core) is built for the host only. The core imports the
    // kit so later S02 tasks can re-point core submodules at the kit.
    const core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/core/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "editor_kit", .module = kit_module }},
    });
    const stage_suffix = stage_root["zig-out/".len..];

    // view.zig's own tests (WINDOWS.md 2): real SDL events through the view's
    // wiring, the tools editing the core's fake bridge and the camera a fake
    // of the bridge's. The app's SDL module gives the event types and
    // constants; no SDL function is referenced, so none is linked. The core
    // is this target's, and editor_imgui a stand-in nothing the tests reach
    // uses. No engine, GPU or staged installation.
    const view_imgui_stub = b.createModule(.{
        .root_source_file = b.path("Sources/editor/app/testing/imgui_stub.zig"),
        .target = target,
        .optimize = .debug,
    });
    // The core reaches the kit's l10n, which imports editor_imgui, so the
    // kit and core of this test are built on the stand-in too: the real
    // editor-imgui archive would otherwise be linked (SDL, HarfBuzz and C++).
    const view_app_kit = editorAppKit(b, target, .debug, toolchain, view_imgui_stub, sdl_include);
    const view_core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/core/root.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "editor_kit", .module = view_app_kit.kit }},
    });
    const view_test_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/app/view.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "sdl3", .module = view_app_kit.sdl },
            .{ .name = "editor_core", .module = view_core_module },
            .{ .name = "editor_kit", .module = view_app_kit.kit },
            .{ .name = "editor_imgui", .module = view_imgui_stub },
        },
    });
    const view_tests = b.addTest(.{ .name = "map-editor-view-test", .root_module = view_test_module });
    const view_tests_run = b.addRunArtifact(view_tests);
    const view_test_step = b.step("test-map-editor-view-events", "Run view.zig's SDL event-wiring tests against fake bridges");
    view_test_step.dependOn(&view_tests.step);
    if (test_mode == .run) view_test_step.dependOn(&view_tests_run.step);

    const module = mapEditorModule(b, "Sources/editor/app/main.zig", target, optimize, toolchain, sdl_module, editor_imgui_module, core_module, kit_module, engine);
    const exe = b.addExecutable(.{ .name = "MapEditor", .root_module = module });
    // .windows: the packaged, player-facing binary opens no console on a
    // normal double-click (crt.attachParentConsole in main.zig keeps its
    // automated modes printing).
    configureMapEditorExecutable(exe, target, .windows);

    // Beside Game, because the engine's roots are the installation it runs in.
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});
    const install_step = b.step("install-map-editor", "Install MapEditor into the game installation");
    install_step.dependOn(install_exe);
    // The bundled Noto faces and their licence beside the executable (D078); kit/fonts.zig reads
    // them from <exe dir>/Fonts/ or BK_FONT_DIR, and every step that runs the installed editor
    // goes through install_exe.
    const install_fonts = b.addInstallDirectory(.{
        .source_dir = b.path("vendor/fonts"),
        .install_dir = .{ .custom = stage_suffix },
        .install_subdir = "Fonts",
        .include_extensions = &.{ ".ttf", ".otf", ".txt" },
    });
    install_fonts.step.dependOn(install_game_step);
    install_step.dependOn(&install_fonts.step);
    install_exe.dependOn(&install_fonts.step);

    // Launched from zig-out, not the installation: MapEditor finds its
    // modules, Data, SeasonData and Shaders beside its own executable
    // whatever the working directory is (a Windows shortcut, the Start menu
    // or Explorer start it elsewhere), and a relative map on the command line
    // is relative to where it was launched - here the stage path from zig-out,
    // in the engine's backslash form after it. Not the build root: on macOS
    // every Mach-O the build links carries Zig's cwd-relative build-cache
    // rpaths ahead of @executable_path, so from there
    // dyld loads a second libSDL3/libPlatformRuntime out of the cache
    // (03-16-SUMMARY.md) - a build-root-only quirk this check is not about.
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    run.setCwd(b.path("zig-out"));
    run.addArgs(&.{ "--check", b.fmt("{s}\\Data\\Maps\\Multiplayer\\coldwinter.bzm", .{stage_suffix}), rootPath(b, "zig-out/local-test/map-editor-check.tga") });
    run.step.dependOn(install_exe);
    const check_step = b.step("map-editor-host-check", "Start MapEditor on a shipped map and check ImGui draws over the engine's frame");
    // Only builds and installs the step in .compile mode, as test-editor-bridge
    // (addEditorBridgeTest) does - never runs a GPU-needing executable when the
    // caller only wants to know it compiles.
    check_step.dependOn(install_exe);
    // The same map as an absolute path in the host's own form, as a person
    // types it or a shell expands it: forward slashes on macOS, which the
    // engine's file layer does not split on until MapEditor converts them.
    // Also launched from outside the installation, like `run` above; the
    // -mod= run below keeps the launch from inside it covered.
    const absolute_run = b.addRunArtifact(exe);
    setLeakReportStrict(absolute_run);
    captureStdErrForFailure(absolute_run);
    absolute_run.setCwd(b.path("zig-out"));
    absolute_run.addArgs(&.{ "--check", rootPath(b, b.fmt("{s}/Data/Maps/Multiplayer/coldwinter.bzm", .{stage_root})), rootPath(b, "zig-out/local-test/map-editor-check-absolute.tga") });
    absolute_run.step.dependOn(install_exe);
    // After the relative run, so two engines never start at once.
    absolute_run.step.dependOn(&run.step);

    // 03-08 Task 1: -mod=EditorTestMod loads the fixture mod's data like the
    // game and the host check's own acceptance criterion greps this line.
    const mod_run = b.addRunArtifact(exe);
    setLeakReportStrict(mod_run);
    captureStdErrForFailure(mod_run);
    mod_run.setCwd(b.path(stage_root));
    mod_run.addArgs(&.{ "-mod=EditorTestMod", "--check", "Data\\Maps\\Multiplayer\\coldwinter.bzm", rootPath(b, "zig-out/local-test/map-editor-check-mod.tga") });
    mod_run.step.dependOn(install_exe);
    mod_run.step.dependOn(install_fixture_mod_step);
    setFixtureModsRoot(mod_run);
    // After the absolute-path run, so two engines never start at once.
    mod_run.step.dependOn(&absolute_run.step);
    if (test_mode == .run) {
        check_step.dependOn(&run.step);
        check_step.dependOn(&absolute_run.step);
        check_step.dependOn(&mod_run.step);
    }

    // The planted-leak proof (D083): the same invocation as `run`, twice, the
    // second with BK_ZIG_PLANT_LEAK=64; BkMemory's exit count must grow by
    // 64 +/- 8. The tiers run in count mode because of C++ leaks, so a
    // count delta is the only signal a Zig-side leak shows.
    const leak_delta_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/leak_delta_check.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const leak_delta_check = b.addExecutable(.{ .name = "leak-delta-check", .root_module = leak_delta_module });
    const planted_run = b.addRunArtifact(leak_delta_check);
    planted_run.setCwd(b.path("zig-out"));
    // The count jitters by a block or two between runs, so plant 64 and accept
    // a delta of 64 +/- 8.
    planted_run.addArgs(&.{ "--plant", "64", "--slack", "8" });
    planted_run.addArg(rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename })));
    planted_run.addArgs(&.{ "--check", b.fmt("{s}\\Data\\Maps\\Multiplayer\\coldwinter.bzm", .{stage_suffix}), rootPath(b, "zig-out/local-test/map-editor-check-planted.tga") });
    planted_run.has_side_effects = true;
    planted_run.step.dependOn(install_exe);
    const planted_step = b.step("map-editor-planted-leak", "Prove a planted Zig leak in MapEditor raises BkMemory's exit leak count by the planted 64 blocks");
    planted_step.dependOn(&planted_run.step);

    // The interactive loop itself, hidden and driven by smoke.zig's scripted
    // SDL events: paint, place, select, drag, turn, delete, undo all of it,
    // Save As and reopen.
    const smoke_run = b.addRunArtifact(exe);
    setLeakReportStrict(smoke_run);
    captureStdErrForFailure(smoke_run);
    smoke_run.setCwd(b.path(stage_root));
    smoke_run.addArgs(&.{ "--smoke", "Data\\Maps\\Multiplayer\\coldwinter.bzm", rootPath(b, "zig-out/local-test/map-editor-smoke.bzm") });
    // What it reads - the staged Data and engine - is not a file input of the
    // step, so a cached pass would say nothing about the installation now.
    smoke_run.has_side_effects = true;
    smoke_run.step.dependOn(install_exe);
    // D-26 (revised 2026-09-29): the script's last steps switch to the
    // fixture mod and back, closing the map - staged here, never a
    // dependency of install-map-editor.
    smoke_run.step.dependOn(install_fixture_mod_step);
    setFixtureModsRoot(smoke_run);
    const smoke_step = b.step("map-editor-smoke", "Run MapEditor's interactive loop hidden under a scripted smoke on a shipped map");
    smoke_step.dependOn(&smoke_run.step);

    // The spec's editor-app tier (03-12-PLAN.md), one local command: paint,
    // place, save as a new map, shoot and compare the frame against a local
    // (never committed) reference, test-launch the game and wait for it to
    // exit 0, then quit. `--hidden`, like `--smoke`: the same loop, not a
    // person watching it. It starts a second engine process end to end, like
    // map-editor-game-reads-it. CI runs it on the two GPU runners (Windows,
    // macos-14) through map-editor-m3-auto, which depends on it (05-REVIEW WR-D05).
    const auto_dir = rootPath(b, "zig-out/local-test/map-editor-auto");
    const auto_saveas_path = b.fmt("{s}/auto.bzm", .{auto_dir});
    // Coordinates match smoke.zig's own script exactly (ground_a/
    // ground_between/ground_b, place_at): the same shipped map, the same
    // screen-centre-relative convention, so both scripts paint/place on the
    // same known-clear ground. BK_EDITOR_AUTO_GAME becomes the test game's
    // own BK_AUTO_UI: a shot (for a person to look at, unmeasured) then exit.
    const auto_run = b.addRunArtifact(exe);
    setLeakReportStrict(auto_run);
    captureStdErrForFailure(auto_run);
    auto_run.setCwd(b.path(stage_root));
    auto_run.addArgs(&.{ "--hidden", "Data\\Maps\\Multiplayer\\coldwinter.bzm" });
    auto_run.setEnvironmentVariable("BK_EDITOR_AUTO_DIR", auto_dir);
    setProfilesRootForTest(auto_run, "map-editor-auto-user");
    auto_run.setEnvironmentVariable("BK_EDITOR_AUTO", b.fmt(
        "3:key=2,4:press=c-120x-160,5:drag=c-95x-160,6:drag=c-70x-160,7:release=c-70x-160,8:key=3,9:click=c-40x-120,10:saveas={s},11:shot=edited,12:compare=edited,13:test,14:waitgame=240,15:exit",
        .{auto_saveas_path},
    ));
    auto_run.setEnvironmentVariable("BK_EDITOR_AUTO_GAME", "400:shot,440:exit");
    // What it reads - the staged Data and engine - is not a file input of the
    // step, so a cached pass would say nothing about the installation now.
    auto_run.has_side_effects = true;
    auto_run.step.dependOn(install_exe);
    // After the smoke run, so two engines never start at once.
    auto_run.step.dependOn(&smoke_run.step);
    // Test in game (the schedule's own `test` action) leaves the game's own
    // screenshot dump in the stage root it ran from (main.zig's own
    // deleteAutoshots comment, --game-reads-it's analogous cleanup) - swept
    // up so a repeat run is not mistaken for a stale leftover. A Zig
    // artifact process (addRunArtifact), not an external interpreter -
    // build_hermeticity_test.zig forbids this file spawning one of those.
    const delete_matching_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/delete_matching_files.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const delete_matching = b.addExecutable(.{ .name = "delete-matching-files", .root_module = delete_matching_module });
    const cleanup_autoshots = b.addRunArtifact(delete_matching);
    cleanup_autoshots.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_autoshots.step.dependOn(&auto_run.step);
    const auto_step = b.step("map-editor-auto", "Run BK_EDITOR_AUTO's editor-app scenario on a shipped map");
    auto_step.dependOn(&cleanup_autoshots.step);

    // Phase 4's M2 scenario (04-03): the same loop and the same shipped map,
    // scripted with the named commands and predicates (do=/expect=) instead
    // of coordinates, so each M2 plan appends its own segment here. The
    // schedule is a Zig array of entries joined with commas (research Q5) -
    // frames ascending, one entry per line, so a later plan's segment is a
    // block of lines and never an edit of one long string. No `test` action:
    // the M2 game-reads-it checks belong to the plans that add them.
    const auto_m2_dir = rootPath(b, "zig-out/local-test/map-editor-auto-m2");
    // 04-13: the copy-along leg's second folder, and the Lua fixture named
    // relative to the editor's working directory (the stage root): a do=
    // argument is at most 64 characters, which an absolute path is not.
    const auto_m2_along_dir = rootPath(b, "zig-out/local-test/map-editor-auto-m2-along");
    const auto_m2_fixture = fixture: {
        var up: std.ArrayListUnmanaged(u8) = .empty;
        for (0..std.mem.count(u8, stage_root, "/") + 1) |_| up.appendSlice(b.allocator, "../") catch @panic("OOM");
        up.appendSlice(b.allocator, "tools/zig/fixtures/m2_script.lua") catch @panic("OOM");
        break :fixture up.items;
    };
    const auto_m2_entries = [_][]const u8{
        // 04-03: camera anchors, the tracer. coldwinter already holds anchors
        // for players 0-3, so the segment works on player 4 and the neutral
        // anchor, both unset there: set player 4 at the view centre, undo it
        // (unset again), redo it, set the neutral one, go to player 0's
        // anchor, clear the neutral one, then save and shoot the markers.
        "3:do=camera_player:4",
        "4:expect=anchor_set:4",
        "5:expect=undo_depth:1",
        "6:key=Z+ctrl",
        "8:expect=anchor_unset:4",
        "9:key=Y+ctrl",
        "11:expect=anchor_set:4",
        "12:expect=undo_depth:1",
        "13:do=camera_neutral",
        "14:expect=anchor_set:neutral",
        "15:expect=undo_depth:2",
        "16:do=camera_goto:0",
        "17:do=camera_clear:neutral",
        "18:expect=anchor_unset:neutral",
        "19:expect=undo_depth:3",
        // 04-03 Task 3: the gestures and keys reach Select, which ignores them
        // (a tool that takes no right button or double click is not even
        // handed them), so nothing new is recorded. `text=` has no focused
        // field to reach here; it only proves the event is pushed and drawn
        // past without a failure.
        "20:tool=select",
        "21:rclick=c0x0",
        "22:dblclick=c10x10",
        "23:key=INSERT",
        "24:key=ESCAPE",
        "25:text=Area1",
        "27:expect=undo_depth:3",
        // 04-05: Roads & Rivers, on the empty snow above the view centre (the
        // camera stands at player 0's anchor after camera_goto:0). A road of
        // three clicks finished by a double click; a drag of its second
        // point, undone; Insert after that point (4 points), undone; then a
        // river of three clicks finished by Enter and a right-drag of 50
        // pixels down on its second point (opacity 1 -> 0.5); the markers
        // shot. These drags keep their press, motions and release in one
        // frame as 04-05 wrote them; since 04-06 a scripted press is held
        // across frames until its release (View.holdScripted), so a drag may
        // also span frames.
        "28:tool=roads_rivers",
        "29:do=vso_kind:road",
        "30:do=vso_width:3",
        "31:do=vso_opacity:100",
        "32:click=c-100x-250",
        "33:click=c50x-200",
        "34:dblclick=c200x-250",
        "36:expect=vso_delta:road:1",
        "37:expect=vso_points:road:3",
        "38:expect=undo_depth:4",
        "39:press=c50x-200",
        "39:drag=c50x-175",
        "39:drag=c50x-150",
        "39:release=c50x-150",
        "41:expect=undo_depth:5",
        "42:key=Z+ctrl",
        "44:expect=vso_delta:road:1",
        "45:expect=undo_depth:4",
        "46:key=INSERT",
        "48:expect=vso_points:road:4",
        "49:key=Z+ctrl",
        "51:expect=vso_points:road:3",
        "52:do=vso_kind:river",
        "53:click=c-260x-320",
        "54:click=c-230x-250",
        "55:click=c-250x-170",
        "56:key=ENTER",
        "58:expect=vso_delta:river:1",
        "59:rpress=c-230x-250",
        "59:rdrag=c-230x-225",
        "59:rdrag=c-230x-200",
        "59:rrelease=c-230x-200",
        "61:expect=undo_depth:6",
        // 04-13: in the width mode All the panel's width re-widths the selected
        // line (the river just finished) as one undo step (the MFC editor's
        // CW_ALL); undone, and the panel back to single and 3 tiles.
        "62:do=vso_width_mode:all",
        "62:do=vso_width:5",
        "63:expect=undo_depth:7",
        "63:key=Z+ctrl",
        "65:expect=undo_depth:6",
        "65:do=vso_width_mode:single",
        "65:do=vso_width:3",
        "66:shot=m2_roads",
        "66:compare=m2_roads",
        // 04-06: the Bridge tool (key 5) with W_WoodenBig_Heavy_01, dragged
        // along the world's x axis (down and to the right on screen, 2:1) over
        // the empty snow right of the view centre, between the new road and
        // the tanks below (the engine refuses a span on another object), the
        // press, the motions and the release in separate
        // frames (a scripted press is held until its release since 04-06):
        // one new bridges entry, selected; E rotates it to _02, Enter makes it
        // built during play; two undos and two redos walk both back and
        // forth; the bridge, its outline and its mark shot.
        "67:tool=bridge",
        "68:do=bridge_desc:W_WoodenBig_Heavy_01",
        "70:press=c-20x-190",
        "71:drag=c100x-130",
        "72:drag=c200x-80",
        "73:release=c260x-50",
        "75:expect=bridge_delta:1",
        "76:expect=undo_depth:7",
        "77:key=E",
        "79:expect=undo_depth:8",
        "80:key=ENTER",
        "82:expect=bridge_built",
        "83:expect=undo_depth:9",
        "84:key=Z+ctrl",
        "86:key=Z+ctrl",
        "88:expect=undo_depth:7",
        "89:key=Y+ctrl",
        "91:key=Y+ctrl",
        "93:expect=bridge_built",
        "94:expect=bridge_delta:1",
        "96:shot=m2_bridges",
        "96:compare=m2_bridges",
        // 04-07: the Fence tool (key 6) with W_FactoryFence, dragged along the
        // world's x axis on the snow between the bridge and the tanks: the
        // ghost is shot while the button is held (a scripted press is held
        // across frames), the release places one run as one undo step, undo
        // and redo walk it back and forth, the run is shot.
        "97:tool=fence",
        "98:do=fence_desc:W_FactoryFence",
        "100:press=c80x-65",
        "101:drag=c140x-35",
        "102:drag=c200x-5",
        "103:shot=m2_fence_ghost",
        "103:compare=m2_fence_ghost",
        "104:drag=c240x15",
        "105:release=c240x15",
        "107:expect=fence_delta:6",
        "108:expect=undo_depth:10",
        "109:key=Z+ctrl",
        "111:expect=fence_delta:0",
        "112:expect=undo_depth:9",
        "113:key=Y+ctrl",
        "115:expect=fence_delta:6",
        "116:expect=undo_depth:10",
        "118:shot=m2_fences",
        "118:compare=m2_fences",
        // 04-08: the Entrenchment tool (key 7) for player 0, an L of three
        // clicks on the snow left of the view centre, below the river: two
        // clicks, the pointer moved to the third point (the preview is shot
        // there), then the double click's own first click adds that point and
        // commits one entrenchment as one undo step; undo and redo walk it
        // back and forth; the trench is shot, selected.
        "119:tool=entrenchment",
        "120:do=trench_player:0",
        "121:click=c-330x-60",
        "122:click=c-170x-10",
        "123:drag=c-150x80",
        "125:shot=m2_trench_preview",
        "125:compare=m2_trench_preview",
        "126:dblclick=c-150x80",
        "128:expect=trench_delta:1",
        "129:expect=undo_depth:11",
        "130:key=Z+ctrl",
        "132:expect=trench_delta:0",
        "133:expect=undo_depth:10",
        "134:key=Y+ctrl",
        "136:expect=trench_delta:1",
        "137:expect=undo_depth:11",
        "139:shot=m2_trench",
        "139:compare=m2_trench",
        // 04-09: script IDs and reinforcement groups (coldwinter holds no
        // group, so New from 0 takes group 0). The Select tool clicks a tank of
        // the rows below the fence; the script_id command gives it 4244 and the
        // predicate reads it back; a new group takes 4244; Select objects
        // outlines the tank (shot); hiding the group hides that one object (the
        // status bar counts it, the Groups window is shot with the hidden tank);
        // unhiding, Remove and Delete are each one step and are undone; three
        // more undos walk everything back (group script ID, group, script ID),
        // and the window is shot again.
        "140:tool=select",
        "141:click=c-200x150",
        "143:do=script_id:4244",
        "144:expect=script_id:4244",
        "145:expect=undo_depth:12",
        "146:do=group_new:0",
        "147:expect=groups_delta:1",
        "148:expect=undo_depth:13",
        "149:do=group_add_id:0:4244",
        "150:expect=group_has:0:4244",
        "151:expect=undo_depth:14",
        "152:do=group_select:0",
        "154:shot=m2_groups_marked",
        "154:compare=m2_groups_marked",
        "155:do=group_hide:0:1",
        "156:expect=hidden_count:1",
        "157:do=groups_window:1",
        "160:shot=m2_groups_hidden",
        "160:compare=m2_groups_hidden",
        "161:do=group_hide:0:0",
        "162:expect=hidden_count:0",
        "163:do=group_remove_id:0:4244",
        "164:expect=undo_depth:15",
        "165:do=group_delete:0",
        "166:expect=groups_delta:0",
        "167:expect=undo_depth:16",
        "168:key=Z+ctrl",
        "170:expect=groups_delta:1",
        "171:key=Z+ctrl",
        "173:expect=group_has:0:4244",
        "174:expect=undo_depth:14",
        "175:key=Z+ctrl",
        "177:key=Z+ctrl",
        "179:key=Z+ctrl",
        "181:expect=groups_delta:0",
        "182:expect=undo_depth:11",
        "185:shot=m2_groups",
        "185:compare=m2_groups",
        // 04-10: script areas (key 8) and the script file. A rectangle named
        // m2_area is dragged, a circle named m2_ring after it (the drag's press,
        // motions and release in separate frames); the map now holds two areas
        // more. A click inside the rectangle selects it and a drag from its
        // centre handle moves it (one undo step, undone by the key); Rename gives
        // it m2_zone and the second undo takes that back. The map's script file is
        // named m2_script (a predicate reads it back), the Script window is opened
        // and everything is shot.
        "186:tool=script_areas",
        "187:do=area_shape:rect",
        "188:do=area_name:m2_area",
        "190:press=c120x120",
        "191:drag=c190x160",
        "192:drag=c260x200",
        "193:release=c260x200",
        "195:expect=area_named:m2_area",
        "196:expect=areas_delta:1",
        "197:expect=undo_depth:12",
        "198:do=area_shape:circle",
        "199:do=area_name:m2_ring",
        "201:press=c-120x210",
        "202:drag=c-90x225",
        "203:release=c-60x240",
        "205:expect=area_named:m2_ring",
        "206:expect=areas_delta:2",
        "207:expect=undo_depth:13",
        "208:click=c190x160",
        "210:press=c190x160",
        "211:drag=c205x170",
        "212:drag=c220x180",
        "213:release=c220x180",
        "215:expect=undo_depth:14",
        "216:key=Z+ctrl",
        "218:expect=undo_depth:13",
        "219:do=area_rename:0:m2_zone",
        "220:expect=area_named:m2_zone",
        "221:expect=undo_depth:14",
        "222:key=Z+ctrl",
        "224:expect=area_named:m2_area",
        "225:expect=undo_depth:13",
        "226:do=script_file:m2_script",
        "227:expect=script_file:m2_script",
        "228:expect=undo_depth:14",
        "229:do=script_dialog:1",
        "232:shot=m2_areas",
        "232:compare=m2_areas",
        "233:do=script_dialog:0",
        "233:do=groups_window:0",
        // 04-11: start commands. The Select tool clicks the tank the 04-09 segment
        // used; Unit > Add start command (the named command) makes a STOP command
        // for it, selected in the Start Commands window (coldwinter holds none, so
        // it is command 0); its type becomes MOVE_TO and its number 2.5, and the
        // view centre its target (a point; the red line from the tank to it is
        // shot with the window closed, then the window with it open); undo and
        // redo walk the target back and forth; Set target puts the Start Target
        // tool in hand for one click and it hands the Select tool back.
        "234:tool=select",
        "235:click=c-200x150",
        "237:do=startcmd_add",
        "238:expect=startcmds_delta:1",
        "239:expect=startcmd_units:0:1",
        "240:expect=undo_depth:15",
        "241:do=startcmd_type:MOVE_TO",
        "242:expect=startcmd_is:0:MOVE_TO",
        "243:expect=undo_depth:16",
        "244:do=startcmd_number:2.5",
        "245:expect=undo_depth:17",
        "246:do=startcmd_target_here",
        "247:expect=startcmd_target:0:pos",
        "248:expect=undo_depth:18",
        "250:shot=m2_startcmds",
        "250:compare=m2_startcmds",
        "251:do=startcmds_window:1",
        "254:shot=m2_startcmds_panel",
        "254:compare=m2_startcmds_panel",
        "255:do=startcmds_window:0",
        "256:key=Z+ctrl",
        "258:expect=undo_depth:17",
        "259:key=Y+ctrl",
        "261:expect=undo_depth:18",
        "262:expect=startcmd_target:0:pos",
        "264:do=startcmd_target_begin",
        "266:click=c300x60",
        "268:expect=undo_depth:19",
        "269:key=Z+ctrl",
        "271:expect=undo_depth:18",
        // 04-11: reserve positions. The Place tool puts a towed gun and a truck of
        // player 0 (the first towed gun the catalogue offers, found through the bridge,
        // and Sdkfz_8, a carrier whose 24000 towing force beats its weight) on the snow
        // left of the view centre; Unit > Artillery positions
        // mode (the named command) puts the Reserve Positions tool in hand; a click on
        // the gun, a click on the truck and a click on the ground form the choice,
        // Enter commits it as one position; undo and redo walk it back and forth and
        // the gun -> truck -> place line is shot. A placed unit is drawn above the
        // ground point it stands on, so the picking clicks land a little above the
        // points the placing clicks used.
        "273:tool=place",
        "274:do=placer_role:towed",
        "275:click=c-230x-140",
        "277:do=placer_name:Sdkfz_8",
        "278:click=c-130x-120",
        "280:expect=undo_depth:20",
        "281:do=reserve_mode",
        "282:click=c-230x-180",
        "284:expect=reserve_pending:gun",
        "285:click=c-130x-165",
        "287:expect=reserve_pending:truck",
        "288:click=c0x-200",
        "290:expect=reserve_pending:place",
        "291:key=ENTER",
        "293:expect=reserve_delta:1",
        "294:expect=undo_depth:21",
        "295:expect=reserve_pending:none",
        "296:key=Z+ctrl",
        "298:expect=reserve_delta:0",
        "299:key=Y+ctrl",
        "301:expect=reserve_delta:1",
        "303:shot=m2_reserve",
        "303:compare=m2_reserve",
        // 04-12: the AI general. The AI General tool on side 1 (coldwinter has two sides):
        // a click on open ground makes a defence parcel, a click inside it a reinforce
        // point, the undo key takes the point away and redo brings it back, Enter switches
        // the parcel to reinforce, a mobile script ID is added through the named command,
        // and the parcel, its arrow, the point and the panel are shot; then four undos take
        // the script ID, the type, the point and the parcel away again (the side count never
        // moves on an existing side).
        "304:tool=ai_general",
        "305:do=ai_side:1",
        "306:click=c80x-150",
        "308:expect=parcels:1:1",
        "309:expect=undo_depth:22",
        "310:click=c160x-150",
        "312:expect=undo_depth:23",
        "313:key=Z+ctrl",
        "315:expect=undo_depth:22",
        "316:key=Y+ctrl",
        "318:expect=undo_depth:23",
        "319:key=ENTER",
        "321:expect=undo_depth:24",
        "322:do=ai_mobile_add:4245",
        "323:expect=mobile_has:1:4245",
        "324:expect=undo_depth:25",
        "327:shot=m2_ai_general",
        "327:compare=m2_ai_general",
        "328:key=Z+ctrl",
        "330:key=Z+ctrl",
        "332:key=Z+ctrl",
        "334:key=Z+ctrl",
        "336:expect=parcels:1:0",
        "337:expect=undo_depth:21",
        b.fmt("339:saveas={s}/m2.bzm", .{auto_m2_dir}),
        "340:shot=m2_anchor",
        "340:compare=m2_anchor",
        // 04-13, the exit run (D-25.6): the saved user map gets its script the
        // way the Script dialog's Choose other gives one, without the file
        // picker (script_choose copies the fixture beside m2.bzm and names it),
        // is saved and shot; Save As into another folder asks to bring the
        // script along and the answer copies it (the copy-along question on a
        // user map); Test in game from there copies it beside the test map and
        // the test game's own BK_MAP_TRACE report says it ran the script.
        "341:do=script_file:none",
        "342:expect=script_file:none",
        b.fmt("343:do=script_choose:{s}", .{auto_m2_fixture}),
        "344:expect=script_file:m2_script",
        "344:expect=script_beside:m2_script",
        "345:expect=undo_depth:23",
        "346:save",
        "348:shot=m2_final",
        "348:compare=m2_final",
        b.fmt("350:saveas={s}/m2_along.bzm", .{auto_m2_along_dir}),
        "353:do=script_copy_along_yes",
        "354:expect=script_beside:m2_script",
        "354:expect=script_file:m2_script",
        "355:test",
        "356:waitgame=240",
        "357:expect=test_game_script:m2_script",
        "358:exit",
    };
    const auto_m2_run = b.addRunArtifact(exe);
    setLeakReportStrict(auto_m2_run);
    captureStdErrForFailure(auto_m2_run);
    auto_m2_run.setCwd(b.path(stage_root));
    auto_m2_run.addArgs(&.{ "--hidden", "Data\\Maps\\Multiplayer\\coldwinter.bzm" });
    auto_m2_run.setEnvironmentVariable("BK_EDITOR_AUTO_DIR", auto_m2_dir);
    setProfilesRootForTest(auto_m2_run, "map-editor-auto-m2-user");
    auto_m2_run.setEnvironmentVariable("BK_EDITOR_AUTO", std.mem.join(b.allocator, ",", &auto_m2_entries) catch @panic("OOM"));
    // 04-13: the test game's own schedule (a shot, then exit) and its
    // BK_MAP_TRACE, which the test_game_script predicate reads.
    auto_m2_run.setEnvironmentVariable("BK_EDITOR_AUTO_GAME", "400:shot,440:exit");
    auto_m2_run.setEnvironmentVariable("BK_EDITOR_AUTO_GAME_TRACE", "1");
    // What it reads - the staged Data and engine - is not a file input of the
    // step, so a cached pass would say nothing about the installation now.
    auto_m2_run.has_side_effects = true;
    auto_m2_run.step.dependOn(install_exe);
    // After map-editor-auto (which itself runs after the smoke), so two
    // engines never start at once: this Zig has no ordering-only edge
    // (Build.Step has no mustRunAfter), so the M1 scenario runs first.
    auto_m2_run.step.dependOn(&cleanup_autoshots.step);
    // 04-13: a script left beside m2.bzm or m2_along.bzm by an earlier run
    // would turn Choose other into its Replace it? question and let the
    // copy-along check pass on a stale file, so both go first.
    for ([_][]const u8{ auto_m2_dir, auto_m2_along_dir }) |folder| {
        const stale_scripts = b.addRunArtifact(delete_matching);
        stale_scripts.addArgs(&.{ folder, "m2_script", ".lua" });
        auto_m2_run.step.dependOn(&stale_scripts.step);
    }
    const cleanup_autoshots_m2 = b.addRunArtifact(delete_matching);
    cleanup_autoshots_m2.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_autoshots_m2.step.dependOn(&auto_m2_run.step);
    const auto_m2_step = b.step("map-editor-auto-m2", "Run BK_EDITOR_AUTO's M2 scenario (named commands and predicates) on a shipped map");
    auto_m2_step.dependOn(&cleanup_autoshots_m2.step);

    // Phase 5's M3 scenario (05-01, D-37/D-40.7): the same loop once more -
    // every M3 plan appends its own segment of named commands and predicates
    // to the array below. This plan's segment: the title (F15) and status
    // bar (V6) expect their own predicates, the brush combo's range (V4),
    // New Map (F1) and Save as BZM (F8). No `test` action and no
    // BK_EDITOR_AUTO_GAME: the game-reads-it checks belong to the plans that
    // add them.
    const auto_m3_dir = rootPath(b, "zig-out/local-test/map-editor-m3-auto");
    // The climb from the staged game root (the editor's cwd) up to zig-out/, one "../" per
    // component of stage_root: the save_bzm paths below are relative to that cwd, and a hand-written
    // count of two landed the maps in zig-out/game/<os>/local-test, outside the scratch folder
    // BK_EDITOR_AUTO_DIR names (05-REVIEW WR-D01). A do= argument is at most 64 characters.
    const auto_m3_up = climb: {
        var up: std.ArrayListUnmanaged(u8) = .empty;
        for (0..std.mem.count(u8, stage_root, "/")) |_| up.appendSlice(b.allocator, "../") catch @panic("OOM");
        break :climb up.items;
    };
    // The Check Map fixture the scenario opens (05-05): crafted by the bridge test's
    // `--craft` before the scenario starts.
    const auto_m3_check_map = rootPath(b, "zig-out/local-test/m3-check-map.bzm");
    // The shipped map the Layers frames open again mid-scenario (05-06): the staged copy's OS path.
    const auto_m3_coldwinter = rootPath(b, b.fmt("{s}/Data/Maps/Multiplayer/coldwinter.bzm", .{stage_root}));
    const auto_m3_arnheim = rootPath(b, b.fmt("{s}/Data/Maps/Multiplayer/arnheim.bzm", .{stage_root}));
    const craft_fixtures_step = &(b.top_level_steps.get("editor-craft-fixtures") orelse @panic("editor-craft-fixtures is defined by addEditorBridgeTest")).step;
    const auto_m3_entries = [_][]const u8{
        // The shipped map from the command line is open by now: the title
        // names it (F15), the status bar carries the MFC's own VIS/SCRIPT
        // pair and object line (V6).
        "3:expect=title:coldwinter",
        "5:expect=status:VIS:",
        "7:expect=status:SCRIPT",
        // The brush combo's own range (V4): 1 and 16 are both taken, and
        // neither is an edit - there is nothing to undo.
        "10:do=brush_size:1",
        "12:do=brush_size:16",
        "14:expect=undo_depth:0",
        // New Map (F1): the dialog's fields as one command; the title
        // follows to the never-saved name (F15).
        "18:do=map_new:8x8:summer:M3Auto",
        "25:expect=title:M3Auto",
        "27:expect=status:VIS:",
        // Save as BZM (F8): the command's own path argument delivers the
        // Save As; the relative path is from the staged game root (the
        // run's cwd), the same ground `saveas=` uses.
        b.fmt("32:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3.bzm", .{auto_m3_up}),
        // Saved: the title names the file it became, clean of the star.
        "40:expect=title:m3.bzm",
        "42:expect=title:8x8",
        // The new map's world replaces coldwinter's: the camera goes home
        // (zoom 0, re-synced), so the scripted cells below name real cells
        // of the 8x8 map.
        "44:key=HOME",
        // The Heights tool (D-18) on the fresh 8x8: a raise drag is one undo
        // step; a level drag (the mode is a named command, the gesture is
        // the same left drag) is one more. Generate hills (TR10): one
        // command, one undo step.
        "50:tool=heights",
        "52:press=c0x0",
        "54:drag=c10x0",
        "56:release=c10x0",
        "58:expect=undo_depth:1",
        "60:do=heights_mode:click_average",
        "62:press=c-20x0",
        "64:drag=c-40x0",
        "66:release=c-40x0",
        "68:expect=undo_depth:2",
        "72:do=heights_generate:hills:0.3:-3:3",
        "74:expect=undo_depth:3",
        // Update Map (M8/D-20) and Fill Entire Map (M1/D-22): one explicit
        // undoable command each - and the fill's tile 0 is answered by the
        // tile properties (TR2) after it.
        "78:do=map_update",
        "80:expect=undo_depth:4",
        "84:do=map_fill:0",
        "86:expect=undo_depth:5",
        // The two toggles (M9/M10): settings, never undo steps.
        "90:do=instant_update",
        "92:do=fit_grid",
        "94:expect=undo_depth:5",
        // Tile properties (TR2): tile 0 answers its name - the MFC's `> 0`
        // guard is not copied.
        "98:do=tile_info:0",
        "100:expect=status:0:",
        // The object filters (D-31, O2/O3/O4): the combo selects a shipped
        // filter (Data/Editor/filter.xml), the palette's count follows
        // (predicate over the filtered catalogue); Ctrl+click's assign puts
        // it in quick-toggle slot 0, unchecking and rechecking the slot
        // gates and ungates the same rows; the composer opens and closes by
        // its command.
        "120:do=filter_select:Buildings",
        "122:expect=palette_count:194",
        "124:do=filter_assign:0",
        "126:do=filter_select:none",
        "128:expect=palette_count:1068",
        "130:do=filter_toggle:0",
        "132:expect=palette_count:194",
        "134:do=filter_toggle:0",
        "136:expect=palette_count:1068",
        "138:do=filters_composer",
        "140:do=filters_composer",
        // The Fields tool (D-21, TR14-TR18): the field-set combo from the
        // storage scan, a scripted polygon, one apply - one undo step - and
        // undo back to the saved bytes (dirty 0). The vertices go through
        // the vertex commands (world points): the synthetic pointer's
        // ground answer barely moves per screen pixel at this zoom, so
        // clicks would collapse into one deduped point. The save first
        // marks the pre-fields document clean, the way the MFC's dialog
        // flow ran on a saved map.
        b.fmt("150:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3.bzm", .{auto_m3_up}),
        "152:do=fields_set:scenarios\\fieldsets\\summer\\field00",
        "154:tool=fields",
        "156:do=fields_vertex_add:64:64",
        "158:do=fields_vertex_add:192:64",
        "160:do=fields_vertex_add:192:192",
        "162:do=fields_vertex_add:64:192",
        "164:do=fields_apply",
        "166:expect=dirty:1",
        "168:key=Z+ctrl",
        "170:expect=dirty:0",
        // Multi-selection (D-25, O9-O12/O14/O16): two squads placed - the
        // placer selects each one it places - and the Selector takes over.
        // Undo depths run on from the fields segment's 5.
        "180:do=placer_name:US_sniper",
        "182:tool=place",
        "184:click=c-40x-60",
        "186:click=c0x-60",
        "188:expect=undo_depth:7",
        "189:expect=objects:2",
        // The screen rubber band (O10): a drag that starts on empty ground
        // draws the band, and its release selects every object whose
        // picture's centre it holds - the engine's own rectangle pick.
        "190:tool=select",
        "191:press=c-90x-150",
        "192:drag=c-20x-80",
        "193:drag=c50x-20",
        "194:release=c50x-20",
        "196:expect=selection_count:2",
        // The group move (O12): a drag FROM a selected object - on its
        // drawn picture, which the generated hills lift above the ground
        // point the placer clicked - moves the whole selection as ONE undo
        // step.
        "198:press=c-42x-102",
        "199:drag=c-32x-97",
        "200:drag=c-22x-92",
        "201:release=c-22x-92",
        "202:expect=undo_depth:8",
        "203:expect=selection_count:2",
        // Right-click alone deselects (O14); the Ctrl band's tile rectangle
        // re-selects both (O11: the scripted pointer has no Ctrl, so the
        // band's own read runs as a command).
        "204:rclick=c60x60",
        "206:expect=selection_count:0",
        "208:do=band_select:0-0-255-255",
        "210:expect=selection_count:2",
        // Delete takes the whole selection as one step (O16), and one undo
        // brings both back; the redo deletes them again, so the frames
        // below stage their own objects.
        "212:key=Delete",
        "214:expect=selection_count:0",
        "216:expect=undo_depth:9",
        "217:expect=objects:0",
        "218:key=Z+ctrl",
        "220:expect=undo_depth:8",
        "222:expect=objects:2",
        "224:key=Y+ctrl",
        "226:expect=undo_depth:9",
        "228:expect=objects:0",
        // The Properties window (D-26, O15/O17/O19): a fresh squad placed and
        // selected by the placer's own click; the player and health fields
        // commit as ONE undo step each.
        "230:do=placer_name:US_sniper",
        "231:tool=place",
        "232:click=c-40x-60",
        "233:expect=selection_count:1",
        "234:do=props_open:1",
        "236:do=props_set:player=1",
        "238:expect=undo_depth:11",
        "240:do=props_set:health=50",
        "242:expect=hp:@0:50",
        "244:expect=undo_depth:12",
        // Links (D-27, O13/O21): a house with rest slots (A_H01_1: 40)
        // placed off to the side, the band selects the pair (@0 the squad,
        // placed first, so the lower link ID; @1 the house), the garrison
        // follows CheckForInserting's rules as ONE step; undo and redo walk
        // it, and the units list's unlink takes it back.
        "250:do=placer_name:A_H01_1",
        "252:click=c160x-120",
        "254:do=band_select:0-0-255-255",
        "256:expect=selection_count:2",
        "258:do=link_make:@0=@1",
        "259:expect=link_with:@0=@1",
        "260:expect=undo_depth:14",
        "262:key=Z+ctrl",
        "264:expect=undo_depth:13",
        "265:expect=link_with:@0=0",
        "266:key=Y+ctrl",
        "268:expect=undo_depth:14",
        "269:expect=link_with:@0=@1",
        "274:do=link_unlink:@0",
        "276:expect=undo_depth:15",
        "277:expect=link_with:@0=0",
        // The direction wheel (D-28, O6) with nothing selected: a turn sets
        // the placement angle and edits nothing - Q/E stay beside it.
        "280:tool=select",
        "281:rclick=c60x60",
        "282:expect=selection_count:0",
        "283:do=wheel_turn:90",
        "284:expect=placer_angle:90",
        "286:do=wheel_turn:180",
        "288:expect=placer_angle:180",
        "290:expect=undo_depth:15",
        // The wheel with a selection (O6) turns it BY THE DELTA (the user's
        // ruling of 2026-10-03; 05-04 first turned it TO the wheel's angle):
        // a T-34 placed at the placer's 180 and left selected; the wheel is
        // set to 90 with nothing selected (the placer only), the T-34 is
        // selected again, and the wheel goes from 90 to 135 - a turn of +45,
        // so the T-34 faces 225, not the 135 a set-to-angle wheel would give.
        // ONE undo step, the undo turns it back to 180, the redo to 225; a
        // wheel turned to where it already stands turns nothing.
        "291:do=placer_name:T-34",
        "292:tool=place",
        "293:click=c-30x-30",
        "294:expect=selection_count:1",
        "295:expect=angle:@0:180",
        "296:expect=undo_depth:16",
        "297:tool=select",
        "298:rclick=c60x60",
        "299:expect=selection_count:0",
        "300:do=wheel_turn:90",
        "301:expect=placer_angle:90",
        "302:click=c-10x-78",
        "303:expect=selection_count:1",
        "304:expect=angle:@0:180",
        "305:do=wheel_turn:135",
        "306:expect=placer_angle:135",
        "307:expect=angle:@0:225",
        "308:expect=undo_depth:17",
        "309:key=Z+ctrl",
        "310:expect=angle:@0:180",
        "311:expect=undo_depth:16",
        "312:key=Y+ctrl",
        "313:expect=angle:@0:225",
        "314:expect=undo_depth:17",
        "315:do=wheel_turn:135",
        "316:expect=angle:@0:225",
        "317:expect=undo_depth:17",
        // The Damage tool (D-29, MT1) by its real clicks on the T-34's drawn
        // hull (the hills lift it above the point it was placed at): 25%, a
        // left click damages it ONE step, a right click heals it ONE step;
        // then the command form's hit and repair, ONE step each.
        "320:do=damage_percent:25",
        "321:tool=damage",
        "322:click=c-10x-78",
        "324:expect=hp:@0:75",
        "325:expect=undo_depth:18",
        "326:rclick=c-10x-78",
        "328:expect=hp:@0:100",
        "329:expect=undo_depth:19",
        "330:do=damage:@0:damage",
        "331:expect=hp:@0:75",
        "332:do=damage:@0:repair",
        "333:expect=hp:@0:100",
        "334:expect=undo_depth:21",
        // Players (D-30, M4): the new map has the two default entries; two
        // players are added before the neutral (one undo step each), the
        // unit creation of player 0 takes a relax time and an appear point
        // (one step each), and deleting player 0 turns the T-34 - its
        // object - over to the neutral, which is entry 2 of the 3 left.
        // Undo and redo walk it, the owner following.
        "336:expect=players:2",
        "338:do=player_add:0",
        "340:do=player_add:1",
        "342:expect=players:4",
        "344:expect=undo_depth:23",
        "346:do=unit_creation_player:0",
        "348:do=unit_creation_set:relax=77",
        "350:expect=unit_creation_is:relax=77",
        "352:expect=undo_depth:24",
        "354:do=appear_point_here",
        "356:expect=undo_depth:25",
        "358:expect=player_is:@0:0",
        "360:do=player_delete:0",
        "362:expect=players:3",
        "364:expect=player_is:@0:2",
        "366:expect=undo_depth:26",
        "368:key=Z+ctrl",
        "370:expect=players:4",
        "372:expect=player_is:@0:0",
        "374:key=Y+ctrl",
        "376:expect=players:3",
        "378:expect=player_is:@0:2",
        "380:key=Z+ctrl",
        "382:expect=players:4",
        // Check Map (D-33, M7/F4/S1) on a crafted fixture (coldwinter plus six defects:
        // a duplicate object, a link to a host that is not there, an owner of 99, a
        // party partys.xml lacks, an object whose type no database lists, and a road
        // with one control point). The new map is saved first so the open asks
        // nothing. A check edits nothing and writes its log; Save only SAYS the
        // checks failed; Fix all fixes what needs no asking as ONE undo step and
        // `remove` takes the unknown object and the short road too; undo walks both
        // back to the six findings.
        b.fmt("384:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3.bzm", .{auto_m3_up}),
        b.fmt("392:open={s}", .{auto_m3_check_map}),
        "406:do=check_map",
        "408:expect=check_findings:duplicate_object=1",
        "409:expect=check_findings:invalid_link=1",
        "410:expect=check_findings:player_index=1",
        "411:expect=check_findings:unknown_party=1",
        "412:expect=check_findings:unknown_object_type=1",
        "413:expect=check_findings:short_vso=1",
        "414:expect=check_findings:6",
        "416:expect=check_log_has:control",
        "418:expect=undo_depth:0",
        b.fmt("424:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3-checked.bzm", .{auto_m3_up}),
        "434:expect=status:checks",
        "436:expect=check_findings:6",
        "438:do=check_jump:0",
        "440:do=check_map_fix_all",
        "442:expect=check_findings:2",
        "444:expect=undo_depth:1",
        "446:do=check_map_fix_all:remove",
        "448:expect=check_findings:0",
        "450:expect=undo_depth:2",
        "452:do=undo",
        "453:do=undo",
        "454:expect=undo_depth:0",
        "456:do=check_map",
        "458:expect=check_findings:6",
        // The Minimap panel (05-07, D-14..D-17, MM1-MM4, M11). The crafted map is
        // saved under a name of its own (Save As: a user map beside which the
        // pictures can go), the panel is shown - nothing in it is an edit, the
        // document stays clean - and a click near its top-left corner moves the
        // camera: the shots before and after differ (the view's ground and the
        // panel's camera frame both moved). Create Minimap Images writes the
        // pictures beside the saved map (an explicit command, never part of
        // Save), the panel switches to Game mode and shows the fresh picture;
        // Editor mode is one click back.
        b.fmt("460:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3-minimap.bzm", .{auto_m3_up}),
        "470:expect=title:m3-minimap.bzm",
        "472:do=minimap_toggle:on",
        "474:expect=minimap_visible:1",
        "476:expect=minimap_mode:editor",
        "480:shot=m3-minimap-before",
        "482:do=minimap_click:8x8",
        "484:expect=minimap_moved",
        "488:shot=m3-minimap-after",
        "490:differ=m3-minimap-before/m3-minimap-after@0.5",
        "492:expect=dirty:0",
        "494:do=minimap_create",
        "498:expect=minimap_files",
        "500:expect=minimap_mode:game",
        "504:shot=m3-minimap-game",
        "506:do=minimap_mode:editor",
        "508:expect=minimap_mode:editor",
        "510:do=minimap_mode:game",
        "512:expect=dirty:0",
        // With the Heights tool active the panel draws the height gradient
        // (D-14: the MFC's grey ramp), not the terrain colours.
        "514:do=minimap_mode:editor",
        "516:tool=heights",
        "524:shot=m3-minimap-heights",
        "526:differ=m3-minimap-after/m3-minimap-heights@0.5",
        "528:tool=select",
        // The Layers menu (05-06, D-32; PARITY L1-L12, L14, L15). Renderer state:
        // nothing here is an edit - the document stays clean and there is nothing to
        // undo. The renderer's own answer (not the editor's memory) is read back after
        // every toggle; the layers whose effect is plain in a picture also differ from
        // the base shot. The starting menu is the MFC's own.
        "544:expect=dirty:0",
        "546:expect=layer:terrain:1",
        "547:expect=layer:terrain_noise:1",
        "548:expect=layer:black_stripes:1",
        "549:expect=layer:units:1",
        "550:expect=layer:objects:1",
        "551:expect=layer:shadows:1",
        "552:expect=layer:haze:1",
        "553:expect=layer:grid:0",
        "554:expect=layer:wireframe:0",
        "555:expect=layer:depth_complexity:0",
        "556:expect=layer:bounding_boxes:0",
        "557:expect=layer:war_fog:0",
        "558:expect=layer:units_passability:0",
        "559:expect=layer:fire_ranges:0",
        "562:shot=m3-layers-base",
        "566:do=layer_toggle:terrain",
        "568:expect=layer:terrain:0",
        "570:shot=m3-layers-terrain",
        "572:differ=m3-layers-base/m3-layers-terrain@5",
        "574:do=layer_toggle:terrain",
        "576:expect=layer:terrain:1",
        "578:do=layer_toggle:grid",
        "580:expect=layer:grid:1",
        "582:shot=m3-layers-grid",
        "584:differ=m3-layers-base/m3-layers-grid@0.05",
        "586:do=layer_toggle:grid",
        "588:expect=layer:grid:0",
        "590:do=layer_toggle:wireframe",
        "592:expect=layer:wireframe:1",
        "594:shot=m3-layers-wireframe",
        "596:differ=m3-layers-base/m3-layers-wireframe@5",
        "598:do=layer_toggle:wireframe",
        "600:expect=layer:wireframe:0",
        "602:do=layer_toggle:terrain_noise",
        "604:expect=layer:terrain_noise:0",
        "606:do=layer_toggle:terrain_noise",
        "608:expect=layer:terrain_noise:1",
        "610:do=layer_toggle:black_stripes",
        "612:expect=layer:black_stripes:0",
        "614:do=layer_toggle:black_stripes",
        "616:expect=layer:black_stripes:1",
        "618:do=layer_toggle:units",
        "620:expect=layer:units:0",
        "622:do=layer_toggle:units",
        "624:expect=layer:units:1",
        "626:do=layer_toggle:objects",
        "628:expect=layer:objects:0",
        "630:do=layer_toggle:objects",
        "632:expect=layer:objects:1",
        "634:do=layer_toggle:bounding_boxes",
        "636:expect=layer:bounding_boxes:1",
        "638:do=layer_toggle:bounding_boxes",
        "640:expect=layer:bounding_boxes:0",
        "642:do=layer_toggle:shadows",
        "644:expect=layer:shadows:0",
        "646:do=layer_toggle:shadows",
        "648:expect=layer:shadows:1",
        "650:do=layer_toggle:haze",
        "652:expect=layer:haze:0",
        "654:do=layer_toggle:haze",
        "656:expect=layer:haze:1",
        "658:do=layer_toggle:war_fog",
        "660:expect=layer:war_fog:1",
        "662:shot=m3-layers-war-fog",
        "664:differ=m3-layers-base/m3-layers-war-fog@5",
        "666:do=layer_toggle:war_fog",
        "668:expect=layer:war_fog:0",
        "670:do=layer_toggle:units_passability",
        "672:expect=layer:units_passability:1",
        "674:shot=m3-layers-units-passability",
        "676:differ=m3-layers-base/m3-layers-units-passability@0.05",
        "678:do=layer_toggle:units_passability",
        "680:expect=layer:units_passability:0",
        // Depth complexity is the one layer the GPU renderer cannot draw (the probe:
        // it paints the frame white): the menu greys it, the editor refuses it, and the
        // renderer keeps it off.
        "682:expect=layer:depth_complexity:0",
        "684:expect=dirty:0",
        "686:expect=undo_depth:0",
        // The desync fix (D-32): layers chosen before an open come back after it and
        // after a New Map - the MFC editor lost the grid and the noise to the new
        // terrain and its war fog to the open.
        "690:do=layer_toggle:grid",
        "692:do=layer_toggle:war_fog",
        "694:do=layer_toggle:terrain_noise",
        "696:do=layer_toggle:bounding_boxes",
        "698:expect=layer:grid:1",
        "699:expect=layer:war_fog:1",
        "700:expect=layer:terrain_noise:0",
        "701:expect=layer:bounding_boxes:1",
        "704:shot=m3-layers-chosen",
        b.fmt("708:open={s}", .{auto_m3_coldwinter}),
        "730:expect=title:coldwinter",
        "732:expect=layer:grid:1",
        "733:expect=layer:war_fog:1",
        "734:expect=layer:terrain_noise:0",
        "735:expect=layer:bounding_boxes:1",
        "736:expect=layer:terrain:1",
        "737:expect=layer:haze:1",
        "740:shot=m3-layers-after-open",
        "744:differ=m3-layers-base/m3-layers-after-open@1",
        "746:do=map_new:4x4:summer:M3Layers",
        "756:expect=title:M3Layers",
        "758:expect=layer:grid:1",
        "759:expect=layer:war_fog:1",
        "760:expect=layer:terrain_noise:0",
        "761:expect=layer:bounding_boxes:1",
        "764:shot=m3-layers-after-new",
        b.fmt("768:do=file_save_bzm:{s}local-test/map-editor-m3-auto/m3-layers.bzm", .{auto_m3_up}),
        "778:expect=title:m3-layers.bzm",
        b.fmt("780:open={s}", .{auto_m3_arnheim}),
        "806:expect=title:arnheim",
        // Unit Fire Ranges (L15), on a map with artillery (arnheim's StuG draws a ballistic
        // area; a rifleman's range is a line the minimap read leaves out): the selected
        // units' ranges follow the selection, a filter's follow the filter, and the mode is
        // asked again after an open (the AI forgot its groups with the map).
        "808:do=band_select:0-0-1023-1023",
        "810:do=fire_range:selected",
        "812:expect=layer:fire_ranges:1",
        "814:expect=fire_areas:1",
        "818:shot=m3-layers-fire",
        "822:do=band_select:0-0-0-0",
        "824:expect=selection_count:0",
        "827:expect=fire_areas:0",
        "829:do=fire_range:filter:All",
        "831:expect=fire_areas:1",
        "833:do=fire_range:filter:Buildings",
        "835:expect=fire_areas:0",
        "837:do=fire_range:filter:All",
        "839:expect=fire_areas:1",
        b.fmt("841:open={s}", .{auto_m3_arnheim}),
        "867:expect=title:arnheim",
        "869:expect=layer:fire_ranges:1",
        "871:expect=fire_areas:1",
        "873:do=fire_range:off",
        "875:expect=layer:fire_ranges:0",
        "877:expect=fire_areas:0",
        "879:do=layer_toggle:grid",
        "881:do=layer_toggle:war_fog",
        "883:do=layer_toggle:terrain_noise",
        "885:do=layer_toggle:bounding_boxes",
        "887:expect=layer:grid:0",
        "888:expect=layer:war_fog:0",
        "889:expect=layer:terrain_noise:1",
        "890:expect=layer:bounding_boxes:0",
        "893:expect=dirty:0",
        // Create Random Map (05-08, F10, D-01..D-05): the dialog opens and closes;
        // a fixed seed generates through the engine's own generator (the command is
        // synchronous - the window waits, D-03) into the run's user maps folder
        // (XDG_DATA_HOME below), the map opens as a normal document, and the seed
        // the generation reports is the one asked for.
        "895:do=rmg_dialog",
        "897:expect=rmg_dialog:1",
        "899:do=rmg_dialog:close",
        "901:expect=rmg_dialog:0",
        "902:do=rmg_set:template:scenarios\\templates\\summer\\template02",
        "903:do=rmg_set:context:scenarios\\chapters\\allies\\france\\context",
        "903:do=rmg_set:graph:0",
        "903:do=rmg_set:setting:any",
        "903:do=rmg_set:angle:0",
        // The setting combo greys out the settings this template cannot be
        // built in (a spring setting on a summer template): the generator would
        // find no terrain piece for them.
        "903:expect=rmg_setting_fits:scenarios\\settings\\spring_germany:0",
        "903:expect=rmg_setting_fits:scenarios\\settings\\summer_france:1",
        "903:do=rmg_set:level:1",
        "903:do=rmg_set:bzm:1",
        "903:do=rmg_set:dds:0",
        "903:do=rmg_set:overwrite:1",
        "903:do=rmg_set:name:m3_auto_rmg",
        "904:do=rmg_set:seed:777",
        "905:do=rmg_generate",
        "907:expect=rmg_seed:777",
        "945:expect=title:m3_auto_rmg.bzm",
        "947:expect=title:8x8",
        "949:expect=dirty:0",
        // The same generation as a person drives it: the dialog open with its fields
        // set one by one (shot), OK - the modal is announced at 0 of 19, the generator
        // runs one frame later with the window waiting, the result modal says the seed
        // (shot) - and Open map opens the file as a normal document.
        "951:do=rmg_dialog",
        "952:do=rmg_set:template:scenarios\\templates\\summer\\template02",
        "952:do=rmg_set:context:scenarios\\chapters\\allies\\france\\context",
        "952:do=rmg_set:graph:2",
        "952:do=rmg_set:angle:3",
        "952:do=rmg_set:level:2",
        "952:do=rmg_set:overwrite:1",
        "952:do=rmg_set:name:m3_auto_rmg_ui",
        "953:do=rmg_set:seed:4242",
        "958:shot=m3-rmg-dialog",
        "960:do=rmg_dialog:ok",
        "960:expect=rmg_phase:announce",
        "962:shot=m3-rmg-progress",
        "985:expect=rmg_phase:done",
        "986:expect=rmg_seed:4242",
        "988:shot=m3-rmg-result",
        "990:do=rmg_dialog:open_map",
        "992:expect=rmg_phase:idle",
        "1030:expect=title:m3_auto_rmg_ui.bzm",
        // Tools > Export lists (T3-T6, D-13): each list lands in the user's logs
        // folder in the MFC's line format (the writers' bytes are in the panels'
        // tests; here the files exist and hold what the shipped data lists).
        "1040:do=export_lists:graphs",
        "1042:expect=export_file:graphs",
        "1044:expect=export_lines:graphs:100",
        "1046:do=export_lists:contexts",
        "1048:expect=export_file:contexts",
        "1050:expect=export_lines:contexts:10",
        "1052:do=export_lists:patches",
        "1054:expect=export_file:patches",
        "1056:expect=export_lines:patches:5",
        "1058:do=export_lists:maps",
        "1060:expect=export_file:maps",
        "1062:expect=export_lines:maps:20",
        "1064:expect=status:created",
        // 05-09 (D-06..D-12): the Containers Composer. A shipped container opens (the
        // MFC's twelve columns and seven patch columns, shot), Check! finds nothing
        // wrong with it; a new container takes a map from the user's maps folder
        // through the copy-in (the YES/NO popup, shot) instead of the MFC's refusal,
        // its patch gets a setting and a direction cleared (undo and redo walk it),
        // and Save As writes it under the user RMG root, where Open reads it back.
        "1066:do=rmgc_window",
        "1068:expect=rmgc_listed:100",
        "1070:do=rmgc_open:common\\road_cross_asph_we_grunt_winter",
        "1072:expect=rmgc_patches:4",
        "1074:expect=rmgc_dirty:0",
        "1076:expect=rmgc_name:road_cross_asph_we_grunt_winter",
        "1078:shot=m3-containers-shipped",
        "1080:do=rmgc_check",
        "1082:expect=rmgc_errors:0",
        "1084:do=rmgc_new",
        "1086:expect=rmgc_patches:0",
        "1088:do=rmgc_import:m3_auto_rmg",
        "1090:expect=rmgc_pending:1",
        "1092:shot=m3-containers-copyin",
        "1094:do=rmgc_import_yes",
        "1096:expect=rmgc_pending:0",
        "1098:expect=rmgc_patches:1",
        "1100:expect=rmgc_dirty:1",
        "1102:do=rmgc_patch_set:0:place:summer_france",
        "1104:expect=rmgc_place:0:summer_france",
        "1106:do=rmgc_patch_set:0:east:0",
        "1108:expect=rmgc_cell:0:east:0",
        "1110:expect=rmgc_cell:0:north:1",
        "1112:do=rmgc_check",
        "1114:expect=rmgc_errors:0",
        "1116:do=rmgc_undo",
        "1118:expect=rmgc_cell:0:east:1",
        "1120:do=rmgc_redo",
        "1122:expect=rmgc_cell:0:east:0",
        "1124:do=rmgc_saveas:m3auto\\mine",
        "1126:expect=rmgc_dirty:0",
        "1128:expect=rmgc_name:m3auto\\mine",
        "1130:do=rmgc_new",
        "1132:do=rmgc_open:m3auto\\mine",
        "1134:expect=rmgc_patches:1",
        "1136:expect=rmgc_place:0:summer_france",
        "1138:expect=rmgc_cell:0:east:0",
        "1140:shot=m3-containers-user",
        // The Graphs Composer: a shipped graph opens on the canvas (shot); a new one is
        // drawn with the canvas gestures (two nodes, one moved, Ctrl+drag links them),
        // the nodes take a container and the link a descriptor and a part count below
        // eight, Check! finds that one thing (shot), Fix all repairs it, and the graph
        // saves under the user RMG root and opens again.
        "1142:do=rmgg_window",
        "1144:do=rmgg_open:winter\\graph_escort2",
        "1146:expect=rmgg_nodes:12",
        "1148:expect=rmgg_links:5",
        "1150:shot=m3-graphs-shipped",
        "1152:do=rmgg_new",
        "1154:expect=rmgg_nodes:0",
        "1156:do=rmgg_drag:0:0:31:31",
        "1158:do=rmgg_drag:48:0:79:31",
        "1160:expect=rmgg_nodes:2",
        "1162:do=rmgg_drag:10:10:12:10",
        "1164:expect=rmgg_dirty:1",
        "1166:do=rmgg_ctrl_drag:10:10:60:10",
        "1168:expect=rmgg_links:1",
        "1170:do=rmgg_node:0:winter\\army_s",
        "1172:do=rmgg_node:1:winter\\army_s",
        "1174:expect=rmgg_node_container:0:army_s",
        "1176:do=rmgg_link:0:desc:terrain\\sets\\2\\roads3d\\road_grunt",
        "1178:do=rmgg_link:0:parts:6",
        "1180:expect=rmgg_link_parts:0:6",
        "1182:do=rmgg_check",
        "1184:expect=rmgg_errors:1",
        "1186:shot=m3-graphs-check",
        "1188:do=rmgg_fix_all",
        "1190:expect=rmgg_errors:0",
        "1192:expect=rmgg_link_parts:0:8",
        "1194:do=rmgg_saveas:m3auto\\graph_mine",
        "1196:expect=rmgg_dirty:0",
        "1198:do=rmgg_new",
        "1200:do=rmgg_open:m3auto\\graph_mine",
        "1202:expect=rmgg_nodes:2",
        "1204:expect=rmgg_links:1",
        "1206:expect=rmgg_link_parts:0:8",
        "1208:expect=rmgg_node_container:1:army_s",
        "1210:shot=m3-graphs-user",
        // The Fields Composer (05-10): a shipped field set opens and its three tabs
        // show (shots), a shell and tiles and an object are edited with their weights,
        // Check! is clean on that and finds a tile past the tileset when one is added
        // (shot), Fix all removes it, and the set saves under the user RMG root and
        // opens again with the heights as set.
        "1214:do=rmgf_window",
        "1216:do=rmgf_open:summer\\field07",
        "1218:expect=rmgf_shells:terrain:3",
        "1220:expect=rmgf_shells:objects:5",
        "1222:expect=rmgf_listed:20",
        "1224:do=rmgf_tab:terrain",
        "1226:do=rmgf_shell_pick:terrain:0",
        "1228:shot=m3-fields-terrain",
        "1230:do=rmgf_tab:objects",
        "1232:do=rmgf_filter:Buildings",
        "1234:expect=rmgf_avail:20",
        "1236:do=rmgf_shell_pick:objects:1",
        "1238:shot=m3-fields-objects",
        "1240:do=rmgf_tab:heights",
        "1242:do=rmgf_set:height:3",
        "1244:expect=rmgf_value:height:3.00",
        "1246:do=rmgf_set:pattern_min:6",
        "1248:expect=rmgf_value:pattern_max:6",
        "1250:shot=m3-fields-heights",
        "1252:do=rmgf_shell_add:terrain",
        "1254:expect=rmgf_shells:terrain:4",
        "1256:do=rmgf_tile_add:3:2",
        "1258:do=rmgf_tile_weight:3:0:5",
        "1260:do=rmgf_shell_set:terrain:3:width:4",
        "1262:do=rmgf_object_add:0:_Birch",
        "1264:expect=rmgf_dirty:1",
        "1266:do=rmgf_check",
        "1268:expect=rmgf_errors:0",
        "1270:do=rmgf_tile_add:3:4000",
        "1272:do=rmgf_check",
        "1274:expect=rmgf_errors:1",
        "1276:do=rmgf_tab:terrain",
        "1278:shot=m3-fields-check",
        "1280:do=rmgf_fix_all",
        "1282:expect=rmgf_errors:0",
        "1284:expect=rmgf_tiles:3:1",
        "1286:do=rmgf_saveas:m3auto\\field_mine",
        "1288:expect=rmgf_dirty:0",
        "1290:do=rmgf_new",
        "1292:expect=rmgf_shells:terrain:0",
        "1294:do=rmgf_open:m3auto\\field_mine",
        "1296:expect=rmgf_shells:terrain:4",
        "1298:expect=rmgf_tiles:3:1",
        "1300:expect=rmgf_value:height:3.00",
        "1302:expect=rmgf_value:pattern_max:6",
        "1304:shot=m3-fields-user",
        // The Templates Composer (05-10): a shipped template opens (shot), a weight, a
        // vso, the default field, a third player with its unit creation and its appear
        // point, the game type and the script are edited, Check! runs (shot), and the
        // template saves under the user RMG root - the Template entry with its
        // QuickLoadMapInfo beside it - and opens again as edited.
        "1310:do=rmgt_window",
        "1312:do=rmgt_open:winter\\template04",
        "1314:expect=rmgt_graphs:8",
        "1316:expect=rmgt_fields:4",
        "1318:expect=rmgt_vsos:1",
        "1320:expect=rmgt_players:2",
        "1322:expect=rmgt_listed:40",
        "1324:shot=m3-templates-shipped",
        "1326:do=rmgt_weight_set:graphs:0:5",
        "1328:expect=rmgt_weight:graphs:0:5",
        "1330:do=rmgt_vso_set:0:3:50",
        "1332:expect=rmgt_vso_is:0:3:50",
        "1334:do=rmgt_default_field:1",
        "1336:expect=rmgt_default:1",
        "1338:do=rmgt_player_add:1",
        "1340:expect=rmgt_players:3",
        "1342:expect=rmgt_sides:0112",
        "1344:do=rmgt_units_set:2:party=German",
        "1346:do=rmgt_units_set:2:relax=77",
        "1348:expect=rmgt_unit:2:relax=77",
        "1350:do=rmgt_appear_add:2:1024:2048",
        "1352:expect=rmgt_appear:2:1",
        "1354:do=rmgt_game_type:2:1",
        "1356:expect=rmgt_game_type_is:2:1",
        "1358:do=rmgt_popup:units",
        "1360:shot=m3-templates-units",
        "1362:do=rmgt_popup:diplomacy",
        "1364:shot=m3-templates-diplomacy",
        "1366:do=rmgt_popup:none",
        "1368:do=rmgt_check",
        "1370:shot=m3-templates-check",
        "1372:do=rmgt_saveas:m3auto\\template_mine",
        "1374:expect=rmgt_dirty:0",
        "1376:do=rmgt_new",
        "1378:expect=rmgt_graphs:0",
        "1380:do=rmgt_open:m3auto\\template_mine",
        "1382:expect=rmgt_graphs:8",
        "1384:expect=rmgt_players:3",
        "1386:expect=rmgt_weight:graphs:0:5",
        "1388:expect=rmgt_vso_is:0:3:50",
        "1390:expect=rmgt_default:1",
        "1392:expect=rmgt_unit:2:party=German",
        "1394:expect=rmgt_game_type_is:2:1",
        "1396:shot=m3-templates-user",
        // The app shell (05-11, D-34): Tools > Options holds the game's extra command line
        // and the default save format (the window opens with its fields, a command commits
        // each as OK would), the View menu hides and shows the docked panels, the status
        // bar and the floating windows and Reset layout puts it all back, Help shows the
        // keys and tools and About the product, and a map dropped on the window opens
        // through the unsaved-changes guard while a file that is not a map is ignored.
        "1402:do=options_show",
        "1404:expect=panel_visible:options:1",
        "1406:shot=m3-options",
        "1408:do=options_set_gameparams:-nosound+-windowed",
        "1409:expect=game_parameters:-nosound+-windowed",
        "1410:do=options_set_format:xml",
        "1411:expect=default_format:xml",
        "1412:do=options_set_format:bzm",
        "1413:expect=default_format:bzm",
        "1414:do=options_set_gameparams",
        "1415:expect=game_parameters",
        "1416:do=options_show:off",
        "1418:expect=panel_visible:options:0",
        "1420:do=view_panel:sounds:off",
        "1421:expect=panel_visible:sounds:0",
        "1422:do=view_panel:status_bar:off",
        "1423:expect=panel_visible:status_bar:0",
        "1424:do=view_panel:tools:off",
        "1425:expect=panel_visible:tools:0",
        "1426:do=view_panel:containers_composer:on",
        "1427:expect=panel_visible:containers_composer:1",
        "1430:shot=m3-view-hidden",
        "1432:do=view_panel:containers_composer:off",
        "1433:expect=panel_visible:containers_composer:0",
        "1434:do=layout_reset",
        "1438:expect=layout_default:1",
        "1439:expect=panel_visible:sounds:1",
        "1439:expect=panel_visible:status_bar:1",
        "1439:expect=panel_visible:tools:1",
        "1442:shot=m3-view-reset",
        "1444:do=help_keys",
        "1448:shot=m3-help-keys",
        "1450:do=help_keys:off",
        "1451:do=about_show",
        "1455:shot=m3-about",
        "1457:do=about_show:off",
        // The direction wheel takes the pointer over its whole dial (05-11): the placer's angle is
        // set to 90, a press on the LOWER half of the dial (the dial's rim is x 224-263, y 274-313
        // in this layout) turns it to about 270 - before, only the upper frame-high strip answered.
        "1457:tool=select",
        "1458:do=wheel_turn:90",
        "1459:expect=placer_angle:90",
        "1460:press=244x308",
        "1462:release=244x308",
        "1464:expect=placer_angle:270:20",
        "1466:expect=dirty:0",
        "1468:do=drop_file:Data/Maps/Multiplayer/arnheim.txt",
        "1470:expect=status:drop:",
        "1472:do=drop_file:Data/Maps/Multiplayer/arnheim.bzm",
        "1510:expect=title:arnheim",
        // The Place tool's ghost (PARITY O7, 05-11): with every floating window put away the map
        // is free to point at; the engine's own half-opaque visual of the chosen object follows the
        // pointer (the shots), turned by the wheel and by E (read back from the engine itself),
        // and it is gone with the tool.
        "1512:do=view_panel:containers_composer:off",
        "1512:do=view_panel:graphs_composer:off",
        "1512:do=view_panel:fields_composer:off",
        "1512:do=view_panel:templates_composer:off",
        "1512:do=view_panel:filters_composer:off",
        "1512:do=view_panel:check_map:off",
        "1512:do=view_panel:heights:off",
        "1512:do=view_panel:fields:off",
        "1512:do=view_panel:minimap:off",
        "1512:do=view_panel:properties_window:off",
        "1512:do=view_panel:groups:off",
        "1512:do=view_panel:start_commands:off",
        "1512:do=view_panel:script:off",
        "1512:do=view_panel:unit_creation:off",
        "1514:tool=place",
        "1515:do=placer_name:T-34",
        // The pointer goes to the map a frame before the click: ImGui's capture flags are
        // those of the frame before the events, and the last pointer step (the dial) left them on.
        "1516:drag=640x500",
        "1518:click=640x500",
        "1522:expect=place_ghost:1",
        "1524:do=wheel_turn:90",
        "1526:expect=place_ghost:1:90:1",
        "1528:shot=m3-place-ghost-90",
        "1530:key=e",
        "1532:expect=place_ghost:1:112:2",
        "1534:do=wheel_turn:270",
        "1536:expect=place_ghost:1:270:1",
        "1538:shot=m3-place-ghost-270",
        "1540:tool=select",
        "1542:expect=place_ghost:0",
        "1550:exit",
    };
    const auto_m3_run = b.addRunArtifact(exe);
    setLeakReportStrict(auto_m3_run);
    captureStdErrForFailure(auto_m3_run);
    auto_m3_run.setCwd(b.path(stage_root));
    auto_m3_run.addArgs(&.{ "--hidden", "Data\\Maps\\Multiplayer\\coldwinter.bzm" });
    auto_m3_run.setEnvironmentVariable("BK_EDITOR_AUTO_DIR", auto_m3_dir);
    // The user root of this run (Platform/Paths.cpp honours XDG_DATA_HOME on macOS and
    // Linux, BK_USER_ROOT on Windows): the generated random map and the exported lists land
    // here and not in the person's own maps and logs folders.
    auto_m3_run.setEnvironmentVariable("XDG_DATA_HOME", rootPath(b, "zig-out/local-test/map-editor-m3-auto-user"));
    auto_m3_run.setEnvironmentVariable("BK_USER_ROOT", rootPath(b, "zig-out/local-test/map-editor-m3-auto-user"));
    setProfilesRootForTest(auto_m3_run, "map-editor-m3-auto-user");
    auto_m3_run.setEnvironmentVariable("BK_EDITOR_AUTO", std.mem.join(b.allocator, ",", &auto_m3_entries) catch @panic("OOM"));
    auto_m3_run.has_side_effects = true;
    auto_m3_run.step.dependOn(install_exe);
    // After the M2 scenario (which itself runs after M1's), so two engines
    // never start at once.
    auto_m3_run.step.dependOn(&cleanup_autoshots_m2.step);
    auto_m3_run.step.dependOn(craft_fixtures_step);
    const cleanup_autoshots_m3 = b.addRunArtifact(delete_matching);
    cleanup_autoshots_m3.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_autoshots_m3.step.dependOn(&auto_m3_run.step);
    const auto_m3_step = b.step("map-editor-m3-auto", "Run BK_EDITOR_AUTO's M3 scenario (named commands and predicates) on a shipped map");
    auto_m3_step.dependOn(&cleanup_autoshots_m3.step);

    // Task 1's headless test-launch proof (D-01..D-09): the editor places a
    // unit and the real Game plays it, no person watching. It starts a second
    // engine process end to end. CI runs it on the two GPU runners (Windows,
    // macos-14) through map-editor-game-reads-it-m3, which depends on it, so
    // D-33's railroad crash has a regression gate (05-REVIEW WR-D05).
    const game_reads_it_run = b.addRunArtifact(exe);
    setLeakReportStrict(game_reads_it_run);
    captureStdErrForFailure(game_reads_it_run);
    game_reads_it_run.setCwd(b.path(stage_root));
    setProfilesRootForTest(game_reads_it_run, "map-editor-game-reads-it-user");
    game_reads_it_run.addArgs(&.{ "--game-reads-it", "Data\\Maps\\Multiplayer\\coldwinter.bzm", rootPath(b, "zig-out/local-test/map-editor-game-reads-it.log") });
    // What it reads (the staged Data and Game) and the second process it
    // starts are not file inputs of this step, so a cached pass would say
    // nothing about the installation now.
    game_reads_it_run.has_side_effects = true;
    game_reads_it_run.step.dependOn(install_exe);
    const game_reads_it_step = b.step("map-editor-game-reads-it", "Test-launch a unit the editor placed and prove the real Game plays it (D-01..D-09)");
    game_reads_it_step.dependOn(&game_reads_it_run.step);

    // Phase 4's M2 game-reads-it scenario (04-04): the same shape - edit
    // through the core Editor on the real bridge, save the test copy, play it
    // with the real Game - but the assertions are on the game's own
    // BK_MAP_TRACE report of what it consumed (the camera anchor here; each
    // later M2 plan adds its edit to game_reads_m2.zig). After its M1 sibling, so
    // two games never start at once.
    const game_reads_it_m2_run = b.addRunArtifact(exe);
    setLeakReportStrict(game_reads_it_m2_run);
    captureStdErrForFailure(game_reads_it_m2_run);
    game_reads_it_m2_run.setCwd(b.path(stage_root));
    setProfilesRootForTest(game_reads_it_m2_run, "map-editor-game-reads-it-m2-user");
    game_reads_it_m2_run.addArgs(&.{ "--game-reads-it-m2", "Data\\Maps\\Multiplayer\\coldwinter.bzm", rootPath(b, "zig-out/local-test/map-editor-game-reads-it-m2.log") });
    game_reads_it_m2_run.has_side_effects = true;
    game_reads_it_m2_run.step.dependOn(install_exe);
    game_reads_it_m2_run.step.dependOn(&game_reads_it_run.step);
    // The games' own screenshot dumps stay in the stage root they ran from;
    // swept even when the scenario's own sweep was skipped by an early return.
    const cleanup_autoshots_game_reads_m2 = b.addRunArtifact(delete_matching);
    cleanup_autoshots_game_reads_m2.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_autoshots_game_reads_m2.step.dependOn(&game_reads_it_m2_run.step);
    const game_reads_it_m2_step = b.step("map-editor-game-reads-it-m2", "Test-launch M2 edits and prove from the game's own BK_MAP_TRACE report that it read them (D-22, D-25)");
    game_reads_it_m2_step.dependOn(&cleanup_autoshots_game_reads_m2.step);

    // Phase 5's M3 game-reads-it scenario (05-05, D-37's game tier): the real Game
    // loads a map whose railroads hold fewer than two control points - the record
    // that crashed CRailroadGraphConstructor - and an ordinary map after it, and
    // both exit 0 (game_reads_m3.zig). The fixture map is crafted by the bridge
    // test's `--craft` first. After its siblings, so two games never start at once.
    const game_reads_it_m3_run = b.addRunArtifact(exe);
    setLeakReportStrict(game_reads_it_m3_run);
    captureStdErrForFailure(game_reads_it_m3_run);
    game_reads_it_m3_run.setCwd(b.path(stage_root));
    game_reads_it_m3_run.addArgs(&.{ "--game-reads-it-m3", rootPath(b, "zig-out/local-test/m3-short-railroad.bzm"), rootPath(b, "zig-out/local-test/map-editor-game-reads-it-m3.log") });
    // The authored leg writes its template, graph, container and field set under the
    // user RMG root and generates a map into the user maps folder: a scratch user root
    // (Platform/Paths.cpp honours XDG_DATA_HOME on macOS and Linux and BK_USER_ROOT on Windows).
    game_reads_it_m3_run.setEnvironmentVariable("XDG_DATA_HOME", rootPath(b, "zig-out/local-test/map-editor-game-reads-it-m3-user"));
    game_reads_it_m3_run.setEnvironmentVariable("BK_USER_ROOT", rootPath(b, "zig-out/local-test/map-editor-game-reads-it-m3-user"));
    setProfilesRootForTest(game_reads_it_m3_run, "map-editor-game-reads-it-m3-user");
    game_reads_it_m3_run.has_side_effects = true;
    game_reads_it_m3_run.step.dependOn(install_exe);
    game_reads_it_m3_run.step.dependOn(&game_reads_it_m2_run.step);
    game_reads_it_m3_run.step.dependOn(craft_fixtures_step);
    const cleanup_autoshots_game_reads_m3 = b.addRunArtifact(delete_matching);
    cleanup_autoshots_game_reads_m3.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_autoshots_game_reads_m3.step.dependOn(&game_reads_it_m3_run.step);
    const game_reads_it_m3_step = b.step("map-editor-game-reads-it-m3", "Load a map whose railroads hold fewer than two control points in the real Game and prove it exits cleanly (05-05, D-33)");
    game_reads_it_m3_step.dependOn(&cleanup_autoshots_game_reads_m3.step);

    // M002 S05 D066: the installed Map Editor in each of the ten languages draws its main window,
    // Tools palette and Settings dialog; tools/zig/map_editor_l10n_auto.zig measures the captured
    // frames against hb-view's rasters of the tables' texts (and the fit of the palette and the
    // dialog), and the missing-key case. It needs a GPU device and hb-view (D069) and fails without
    // them. The exe's install brings the Fonts/ it loads. Like elk-l10n-auto, it shares
    // tools/zig/l10n_auto_common.zig.
    const l10n_auto_measure = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_measure.zig"),
        .target = target,
        .optimize = .debug,
    });
    const l10n_auto_common = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_auto_common.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_measure", .module = l10n_auto_measure }},
    });
    const l10n_auto_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/map_editor_l10n_auto.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_auto_common", .module = l10n_auto_common }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, l10n_auto_module, toolchain);
    }
    const l10n_auto_tests = b.addTest(.{ .root_module = l10n_auto_module });
    const l10n_auto_run = b.addRunArtifact(l10n_auto_tests);
    setLeakReportStrict(l10n_auto_run);
    l10n_auto_run.setCwd(b.path("."));
    l10n_auto_run.setEnvironmentVariable("BK_MAP_EDITOR_EXE", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename })));
    // Reads the staged installation and the tables, writes its frames under zig-out/local-test.
    l10n_auto_run.has_side_effects = true;
    l10n_auto_run.step.dependOn(install_exe);
    const l10n_auto_step = b.step("map-editor-l10n-auto", "Start the installed Map Editor hidden in each of the ten languages (ui_language in a scratch mapeditor.cfg), capture its main window with the menu bar, the Tools palette and the Settings dialog, and measure every label by code against hb-view's raster of the table's text (Hindi headline and i matra, the regional Han face for zh-Hans and ja, a frame that differs from English for the Latin languages) and the fit of the palette and the dialog, then a table missing one key: one l10n: missing line and the label drawn in English (M002 S05, D066)");
    l10n_auto_step.dependOn(&l10n_auto_tests.step);
    l10n_auto_step.dependOn(install_exe);
    if (test_mode == .run) l10n_auto_step.dependOn(&l10n_auto_run.step);

    // The engine tier of the core: c_bridge_test.zig, linked exactly as
    // MapEditor is and staged beside it, because on Windows the engine's roots
    // are the running executable's directory (SDL_GetBasePath). A Run step
    // runs an artifact's installed copy once it has been installed.
    const engine_test_module = mapEditorModule(b, "Sources/editor/app/c_bridge_test.zig", target, optimize, toolchain, sdl_module, editor_imgui_module, core_module, kit_module, engine);
    const engine_test = b.addTest(.{ .name = "map-editor-engine-test", .root_module = engine_test_module });
    // .console: a CI/local test tool, never packaged - its output is read
    // straight off the console it always had.
    configureMapEditorExecutable(engine_test, target, .console);
    const install_engine_test = installBesideGame(b, engine_test, stage_root, install_game_step, .{});
    const engine_test_run = b.addRunArtifact(engine_test);
    // A plain run, not the build's test protocol: in server mode the test
    // runner ends with std.process.exit, which on Windows skips the CRT's exit
    // (crt.zig's exit says why), so the engine statics linked into the test
    // were never destroyed and BkMemory counted them as leaks. In terminal
    // mode a passing run returns from main, through c_bridge_test.zig's
    // crtMain into the CRT's exit; a failing one still exits 1.
    engine_test_run.stdio = .infer_from_args;
    // Terminal mode prints a line per test; a pass keeps them, and the engine's commentary, to itself.
    captureStdErrForFailure(engine_test_run);
    setLeakReportStrict(engine_test_run);
    engine_test_run.setCwd(b.path(stage_root));
    // What it reads - the staged Data and engine - is not a file input of the
    // step, so a cached pass would say nothing about the installation now.
    engine_test_run.has_side_effects = true;
    engine_test_run.step.dependOn(install_engine_test);
    const engine_test_step = b.step("test-map-editor-engine", "Drive the real engine through the editor core's commands and check it agrees");
    engine_test_step.dependOn(install_engine_test);
    if (test_mode == .run) engine_test_step.dependOn(&engine_test_run.step);

    // Returned so the package steps (package-game, package-game-editors) can
    // add --map-editor with this exact artifact's emitted binary: passing the
    // Compile step rather than a hand-built path keeps the package's stage
    // command dependent on this build, not on whatever happened to be on disk
    // from a previous run.
    return .{ .exe = exe, .view_test_step = view_test_step };
}

/// Translates C headers into a Zig module. Zig 0.17 has no `@cImport`, so every
/// Zig file that used one imports a module made here instead. One module per
/// header set keeps the types identical for everything that imports it: the
/// kit's `Host.session` and the map app's `RealBridge.session` must name the
/// same opaque type. Like `editorAppKit`'s SDL translation, the step may see
/// libc headers but the module it makes does not link libc.
fn addTranslatedHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    headers: []const []const u8,
    include_paths: []const std.Build.LazyPath,
) *std.Build.Module {
    var text: std.ArrayList(u8) = .empty;
    for (headers) |header| text.appendSlice(b.allocator, b.fmt("#include \"{s}\"\n", .{header})) catch @panic("OOM");
    const root = b.addWriteFiles().add(b.fmt("{s}.h", .{headers[0]}), text.items);
    const translate = b.addTranslateC(.{ .root_source_file = root, .target = target, .optimize = optimize });
    for (include_paths) |path| translate.addIncludePath(path);
    if (build_target_msvc) {
        translate.addSystemIncludePath(.{ .cwd_relative = toolchain.msvc_include });
        translate.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/ucrt", .{toolchain.windows_sdk_include}) });
        translate.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/shared", .{toolchain.windows_sdk_include}) });
        translate.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/um", .{toolchain.windows_sdk_include}) });
        translate.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/winrt", .{toolchain.windows_sdk_include}) });
    }
    if (target.result.os.tag == .windows) translate.defineCMacro("SIZE_MAX", "18446744073709551615ULL");
    const module = translate.createModule();
    module.link_libc = false;
    return module;
}

/// bridge.h, the engine's C ABI, for the editor kit's host.
fn editorBridgeC(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, toolchain: ToolchainIncludes) *std.Build.Module {
    return addTranslatedHeaders(b, target, optimize, toolchain, &.{"bridge.h"}, &.{b.path("Sources/src/EditorBridge")});
}

/// resource_bridge.h (which includes bridge.h), the BkRes* half of the C ABI.
fn resourceBridgeC(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, toolchain: ToolchainIncludes) *std.Build.Module {
    return addTranslatedHeaders(b, target, optimize, toolchain, &.{"resource_bridge.h"}, &.{b.path("Sources/src/EditorBridge")});
}

/// The SDL and editor-kit modules an editor app is built against, for the
/// app's target: MapEditor and ResourceEditor share them.
const EditorAppKit = struct {
    sdl: *std.Build.Module,
    kit: *std.Build.Module,
};

fn editorAppKit(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_imgui_module: *std.Build.Module,
    sdl_include: std.Build.LazyPath,
) EditorAppKit {
    // SDL is not the overlay spike's sdl3 module: that links libc, and on MSVC
    // Zig's libc is its static release CRT, which the Windows job measured
    // colliding with the engine's debug DLL CRT (duplicate _cexit, _wctype,
    // __pctype_func and _invalid_parameter_noinfo: libucrt.lib against
    // ucrtd.lib). The app takes the headers and library of the SDL the engine
    // links instead.
    //
    // Translated as vendor/zig-sdl3 translates it, in a translate-c step of
    // its own: a compilation without libc has no libc headers on MSVC ("libc
    // headers not available"), and Zig 0.16's translate-c rejected the `ui64`
    // suffix of MSVC's SIZE_MAX, which SDL_stdinc.h uses, so SIZE_MAX is
    // defined plainly.
    // The translation step may use libc headers; the module it makes must not
    // link libc, or the collision above comes back.
    const sdl_header = b.addWriteFiles().add("sdl3.h", "#include <SDL3/SDL.h>\n");
    const sdl_translate = b.addTranslateC(.{ .root_source_file = sdl_header, .target = target, .optimize = optimize });
    sdl_translate.addIncludePath(sdl_include);
    if (target.result.os.tag == .windows) sdl_translate.defineCMacro("SIZE_MAX", "18446744073709551615ULL");
    const sdl_c = sdl_translate.createModule();
    sdl_c.link_libc = false;
    const sdl_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/app/sdl3.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "sdl_c", .module = sdl_c }},
    });
    // The editor kit for the app's target. The host-only kit module
    // (test-editor-kit) is built separately for the test tier.
    const kit_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/kit/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "sdl3", .module = sdl_module },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
            .{ .name = "bridge_c", .module = editorBridgeC(b, target, optimize, toolchain) },
            .{ .name = "l10n_languages", .module = b.createModule(.{ .root_source_file = b.path("tools/zig/l10n_languages.zig"), .target = target, .optimize = optimize }) },
        },
    });
    // bridge.h, for kit/host.zig's translation.
    kit_module.addIncludePath(b.path("Sources/src/EditorBridge"));
    // kit/l10n.zig's tables, on the process's one heap; every app on this kit links BkMemory itself.
    linkBkMemoryAllocator(b, kit_module, true);
    addMsvcIncludePaths(b, kit_module, toolchain);
    addMsvcLibraryPaths(b, kit_module, toolchain);
    return .{ .sdl = sdl_module, .kit = kit_module };
}

/// Phase 7 (D-01, D-02): ELK, the localisation kit, its own executable on the
/// ELK core and the kit, with no engine. It links SDL and BkMemory (the
/// allocator audit's rule) and editor-imgui, and is installed beside Game so
/// the staged libSDL3 and BkMemory are found through its rpath, as the
/// editors' are.
fn addElk(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_imgui_module: *std.Build.Module,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
) void {
    const app_kit = editorAppKit(b, target, optimize, toolchain, editor_imgui_module, sdl_include);
    // The core for the app's target; test-elk-core builds its own for the host.
    // Help > About's version is the game's (`game_version`).
    const elk_build = b.addOptions();
    elk_build.addOption([]const u8, "version", b.fmt("{d}.{d}.{d}", .{ game_version.major, game_version.minor, game_version.patch }));
    const core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/elk/core/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "xml", .module = b.createModule(.{ .root_source_file = b.path("Sources/src/StreamIOZig/xml.zig"), .target = target, .optimize = optimize }) },
            .{ .name = "zip", .module = b.createModule(.{ .root_source_file = b.path("Sources/src/StreamIOZig/zip.zig"), .target = target, .optimize = optimize }) },
        },
    });
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/elk/app/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "sdl3", .module = app_kit.sdl },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
            .{ .name = "editor_kit", .module = app_kit.kit },
            .{ .name = "elk_core", .module = core_module },
            .{ .name = "elk_help", .module = b.createModule(.{ .root_source_file = b.path("Sources/editor/elk/help/help.zig"), .target = target, .optimize = optimize }) },
            .{ .name = "elk_build", .module = elk_build.createModule() },
        },
    });
    // The Map and Resource Editors' CRT: on MSVC the DLL CRT of the build's
    // mode (linkMsvcRuntime), which hunspell is compiled for and crt.zig's debug
    // report hooks need; Zig's libc, the static release CRT, had neither
    // (main run 39086936588: RuntimeLibrary mismatch, then _CrtSetReportMode).
    addMsvcLibraryPaths(b, module, toolchain);
    linkMsvcRuntime(module, optimize);
    // imm32 for ImGui's IME; user32 and shell32 for ELK's own clipboard, window
    // and ShellExecute calls, which Zig's libc used to bring along.
    if (target.result.os.tag == .windows) {
        module.linkSystemLibrary("imm32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("shell32", .{});
    }
    linkSdlImport(module, target, sdl_dynamic);
    linkBkMemoryAllocator(b, module, false);
    module.linkLibrary(addHunspell(b, target, optimize, toolchain, .dll));
    const exe = b.addExecutable(.{ .name = "ELK", .root_module = module });
    switch (target.result.os.tag) {
        // No console on a double-click; the scripted modes attach to the
        // parent's (crt.attachParentConsole).
        // The CRT's own entry, which calls the C main the app exports.
        .windows => {
            exe.subsystem = .windows;
            exe.entry = .{ .symbol_name = "mainCRTStartup" };
        },
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }

    const stage_suffix = stage_root["zig-out/".len..];
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});
    const install_step = b.step("install-elk", "Install ELK, the localisation kit, into the game installation");
    install_step.dependOn(install_exe);
    // The bundled Noto faces and their licence beside the executable (D078);
    // kit/fonts.zig reads them from <exe dir>/Fonts/ or BK_FONT_DIR.
    const install_fonts = b.addInstallDirectory(.{
        .source_dir = b.path("vendor/fonts"),
        .install_dir = .{ .custom = stage_suffix },
        .install_subdir = "Fonts",
        .include_extensions = &.{ ".ttf", ".otf", ".txt" },
    });
    install_fonts.step.dependOn(install_game_step);
    install_step.dependOn(&install_fonts.step);
    // Every step that runs the installed ELK has the faces beside it.
    install_exe.dependOn(&install_fonts.step);

    // The installed ELK on scratch copies of the tracked Data/ELK, in a
    // hidden window: the tree, the edit boxes, the state buttons and the
    // save points of D-15, the autosave through a killed frame loop
    // included, each proved on disk. Launched from zig-out like the editors'
    // host checks; it needs a GPU device, so it is not part of `test`.
    const smoke_run = b.addSystemCommand(&.{rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename }))});
    setLeakReportStrict(smoke_run);
    captureStdErrForFailure(smoke_run);
    smoke_run.setCwd(b.path("zig-out"));
    smoke_run.addArgs(&.{ "--smoke", rootPath(b, "Data/ELK"), rootPath(b, "zig-out/local-test/elk/app-smoke") });
    // Reads Data/ELK and writes its scratch copy, neither a declared input.
    smoke_run.has_side_effects = true;
    smoke_run.step.dependOn(install_exe);
    const smoke_step = b.step("elk-smoke", "Start the installed ELK hidden on scratch copies of Data/ELK and drive the tree, the edit boxes, the state buttons and every save point, the 30-second autosave through a killed frame loop included, the filters, Find, ELK Statistic, the pak export to a mod (by filter too) and into a scratch game folder with Run Game, spell check with a generated dictionary, the spreadsheet export and import (xlsx, csv, the legacy desc.xls), the short layout started from its .upd files with Help, and the D-14 worker: the progress modal mid-run and its Cancel, a cancelled import leaving every file whole; Import from Game into a new database and Import from PAK/UPD of usa01.pak, cancelled, whole and repeated");
    smoke_step.dependOn(install_exe);
    if (test_mode == .run) smoke_step.dependOn(&smoke_run.step);

    // M002 S04 D066: the installed ELK in each of the ten languages draws its main window, File
    // menu and help; tools/zig/elk_l10n_auto.zig measures the captured frames against hb-view's
    // rasters of the tables' texts, and the missing-key case. It needs a GPU device and hb-view
    // (D069) and fails without them. The exe's install brings the Fonts/ it loads.
    const l10n_auto_measure = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_measure.zig"),
        .target = target,
        .optimize = .debug,
    });
    // What this tier and map-editor-l10n-auto share: the log parser, the thresholds and the checks.
    const l10n_auto_common = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_auto_common.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_measure", .module = l10n_auto_measure }},
    });
    const l10n_auto_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/elk_l10n_auto.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "elk", .module = core_module },
            .{ .name = "l10n_auto_common", .module = l10n_auto_common },
        },
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, l10n_auto_module, toolchain);
    }
    const l10n_auto_tests = b.addTest(.{ .root_module = l10n_auto_module });
    const l10n_auto_run = b.addRunArtifact(l10n_auto_tests);
    l10n_auto_run.setCwd(b.path("."));
    l10n_auto_run.setEnvironmentVariable("BK_ELK_EXE", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename })));
    // Reads Data/ELK and the tables, writes its frames under zig-out/local-test.
    l10n_auto_run.has_side_effects = true;
    l10n_auto_run.step.dependOn(install_exe);
    const l10n_auto_step = b.step("elk-l10n-auto", "Start the installed ELK hidden in each of the ten languages (ui_language in a scratch elk.cfg), capture its main window, File menu and help window, and measure every label by code against hb-view's raster of the table's text (Hindi headline and i matra, the regional Han face for zh-Hans and ja, a frame that differs from English for the Latin languages), then a table missing one key: one l10n: missing line and the label drawn in English (M002 S04, D066)");
    l10n_auto_step.dependOn(&l10n_auto_tests.step);
    l10n_auto_step.dependOn(install_exe);
    if (test_mode == .run) l10n_auto_step.dependOn(&l10n_auto_run.step);
}

/// M001 S05: ResourceEditor, built and installed the way addMapEditor builds
/// MapEditor - the same engine libraries, kit, CRT, entry and rpath, beside
/// Game in the installation - but on the resource core and the BkRes* half
/// of the bridge instead of the map's. Returns the executable so the package
/// steps stage this exact binary.
fn addResourceEditor(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_imgui_module: *std.Build.Module,
    comparator_lib: *std.Build.Step.Compile,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    /// bk-views and bk-sprite, beside the editor for the Building editor's Sides view (M005 S08).
    views_tools: []const *std.Build.Step.Compile,
    test_mode: build_support.TestMode,
) *std.Build.Step.Compile {
    const engine: MapEditorEngine = .{
        .editor_bridge = editor_bridge,
        .map_file = map_file,
        .formats = formats,
        .randommapgen = randommapgen,
        .misc = misc,
        .main_lib = main_lib,
        .lualib = lualib,
        .zlib = zlib,
        .platform_runtime = platform_runtime,
        .sdl_dynamic = sdl_dynamic,
    };
    const app_kit = editorAppKit(b, target, optimize, toolchain, editor_imgui_module, sdl_include);
    // The resource core for the app's target; test-resource-core builds its
    // own for the host only, against the host kit.
    const resource_core_module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/resource_core/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "editor_kit", .module = app_kit.kit }},
    });
    const module = b.createModule(.{
        .root_source_file = b.path("Sources/editor/resource_app/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "sdl3", .module = app_kit.sdl },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
            .{ .name = "editor_kit", .module = app_kit.kit },
            .{ .name = "resource_core", .module = resource_core_module },
            .{ .name = "resource_bridge_c", .module = resourceBridgeC(b, target, optimize, toolchain) },
            .{ .name = "bk_views_pack", .module = b.createModule(.{ .root_source_file = b.path("tools/zig/bk_views_pack.zig"), .target = target, .optimize = optimize }) },
        },
    });
    // resource_bridge.h (and the bridge.h it includes), for the app's translation.
    module.addIncludePath(b.path("Sources/src/EditorBridge"));
    linkEditorEngine(b, module, target, optimize, toolchain, engine);
    // main.zig allocates through the one BkMemory allocator; linkEditorEngine
    // already linked the library.
    linkBkMemoryAllocator(b, module, true);
    // The particle and effect exporters read the Scene module's structs, which the
    // data-only comparator library compiles in.
    module.linkLibrary(comparator_lib);
    const exe = b.addExecutable(.{ .name = "ResourceEditor", .root_module = module });
    // .windows like MapEditor: no console on a double-click; the automated
    // modes attach to the parent's (crt.attachParentConsole).
    configureMapEditorExecutable(exe, target, .windows);

    const stage_suffix = stage_root["zig-out/".len..];
    // Beside Game and MapEditor: the engine's roots are the installation.
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});
    // Generate sides runs bk-views beside the editor, which runs bk-sprite beside
    // itself; there bk-sprite finds the engine libraries on every host.
    for (views_tools) |tool| {
        const install_tool = installBesideGame(b, tool, stage_root, install_game_step, .{ .pdb_dir = .disabled });
        install_exe.dependOn(install_tool);
    }
    const install_step = b.step("install-resource-editor", "Install ResourceEditor into the game installation");
    install_step.dependOn(install_exe);
    // The bundled Noto faces and their licence beside the executable (D078);
    // kit/fonts.zig reads them from <exe dir>/Fonts/ or BK_FONT_DIR.
    const install_fonts = b.addInstallDirectory(.{
        .source_dir = b.path("vendor/fonts"),
        .install_dir = .{ .custom = stage_suffix },
        .install_subdir = "Fonts",
        .include_extensions = &.{ ".ttf", ".otf", ".txt" },
    });
    install_fonts.step.dependOn(install_game_step);
    install_step.dependOn(&install_fonts.step);
    // Every step that runs the installed Resource Editor has the faces beside it.
    install_exe.dependOn(&install_fonts.step);

    // Launched from zig-out like map-editor-host-check, for the same reason:
    // the editor finds its installation beside its own executable, whatever
    // the working directory.
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    run.setCwd(b.path("zig-out"));
    // The tracked picture the docks half shows in the thumbnail list.
    run.addArgs(&.{ "--check", "wpn", rootPath(b, "zig-out/local-test/resource_editor/resource-editor-check.tga"), rootPath(b, "tools/zig/fixtures/resource_editor/spt/sprite-1frame.tga") });
    // Reads the staged installation, not a file input of this step.
    run.has_side_effects = true;
    run.step.dependOn(install_exe);
    const check_step = b.step("resource-editor-host-check", "Start ResourceEditor hidden on a new project and check ImGui draws over the engine's frame");
    check_step.dependOn(install_exe);
    if (test_mode == .run) check_step.dependOn(&run.step);

    // The planted-leak proof (D083), as map-editor-planted-leak: the host
    // check twice, the second with BK_ZIG_PLANT_LEAK=64, and BkMemory's exit
    // count must grow by 64 +/- 8.
    const leak_delta_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/leak_delta_check.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const leak_delta_check = b.addExecutable(.{ .name = "leak-delta-check", .root_module = leak_delta_module });
    const planted_run = b.addRunArtifact(leak_delta_check);
    planted_run.setCwd(b.path("zig-out"));
    // The host's engine threads move the clean count by a block or two between
    // runs, so plant 64 and accept a delta of 64 +/- 8.
    planted_run.addArgs(&.{ "--plant", "64", "--slack", "8" });
    planted_run.addArg(rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename })));
    planted_run.addArgs(&.{ "--check", "wpn", rootPath(b, "zig-out/local-test/resource_editor/resource-editor-check-planted.tga"), rootPath(b, "tools/zig/fixtures/resource_editor/spt/sprite-1frame.tga") });
    planted_run.has_side_effects = true;
    planted_run.step.dependOn(install_exe);
    const planted_step = b.step("resource-editor-planted-leak", "Prove a planted Zig leak in ResourceEditor raises BkMemory's exit leak count by the planted 64 blocks");
    planted_step.dependOn(&planted_run.step);

    // The batch mode's command line on the 21 tracked project fixtures,
    // copied under zig-out/local-test: -os re-saves each byte for byte and
    // the engine's reader reopens it, an export batch reports its project
    // and the missing gamma.cfg, the shipped Data folder is refused.
    const batch_run = b.addRunArtifact(exe);
    setLeakReportStrict(batch_run);
    captureStdErrForFailure(batch_run);
    batch_run.setCwd(b.path("zig-out"));
    batch_run.addArgs(&.{ "--batch-check", rootPath(b, "tools/zig/fixtures/resource_editor"), rootPath(b, "zig-out/local-test/resource_editor/batch") });
    batch_run.has_side_effects = true;
    batch_run.step.dependOn(install_exe);
    const batch_step = b.step("resource-editor-batch", "Run ResourceEditor --batch over copies of the 21 project fixtures and read the results back with the engine's reader");
    batch_step.dependOn(install_exe);
    if (test_mode == .run) batch_step.dependOn(&batch_run.step);

    // The project half of the smoke: a copy of the tracked .unt opened,
    // edited, saved, undone, saved and compared byte for byte (scenario.zig).
    const smoke_run = b.addRunArtifact(exe);
    setLeakReportStrict(smoke_run);
    captureStdErrForFailure(smoke_run);
    smoke_run.setCwd(b.path("zig-out"));
    smoke_run.addArgs(&.{ "--smoke-edit", rootPath(b, "tools/zig/fixtures/resource_editor/unt/project.unt"), rootPath(b, "zig-out/local-test/resource_editor/smoke") });
    smoke_run.has_side_effects = true;
    smoke_run.step.dependOn(install_exe);
    const smoke_step = b.step("resource-editor-smoke", "Run ResourceEditor's scripted new/save/reopen and edit/undo/save byte-compare on tracked project fixtures");
    smoke_step.dependOn(install_exe);
    // The kind-level new/save/reopen first (main.zig --smoke), then the edit one.
    const smoke_kind_run = b.addRunArtifact(exe);
    setLeakReportStrict(smoke_kind_run);
    captureStdErrForFailure(smoke_kind_run);
    smoke_kind_run.setCwd(b.path("zig-out"));
    smoke_kind_run.addArgs(&.{ "--smoke", "unt", rootPath(b, "zig-out/local-test/resource_editor/smoke-new/smoke.unt") });
    smoke_kind_run.has_side_effects = true;
    smoke_kind_run.step.dependOn(install_exe);
    smoke_run.step.dependOn(&smoke_kind_run.step);
    if (test_mode == .run) smoke_step.dependOn(&smoke_run.step);

    // BK_EDITOR_AUTO's schedules over the resource command registry, one step per editor so each stays
    // inside a foreground command's 10 minutes: the core frames (new, open, edit, undo, save, export, pack,
    // import, the exported mod played in the real Game), then each editor's blocks on copies of the tracked
    // fixtures, with captured frames measured by code. Every step runs after the smoke, so two engines never
    // start at once, and has its own scratch folder; the aggregate chains them in order.
    const delete_matching_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/delete_matching_files.zig"),
        .target = portable_host,
        .optimize = .debug,
    });
    const delete_matching = b.addExecutable(.{ .name = "delete-matching-files", .root_module = delete_matching_module });
    const auto_step = b.step("resource-editor-auto", "Run BK_EDITOR_AUTO's ResourceEditor scenario over the resource command registry: every per-editor resource-editor-auto-* step, in order");
    auto_step.dependOn(install_exe);
    // The Building scenario's kit views (its frames 439 on; tools/blender/README.md): the turns of the hand
    // model E_House01_1 as camera-turn-mod draws them, and its kit views laid over them in a scratch mod, both
    // beside the scenario's scratch folder. Made by the bk-views staged beside the editor, which finds
    // bk-sprite and the engine libraries there, as the editor's own Generate sides does.
    const kit_scratch = "zig-out/local-test/resource_editor/kit-views";
    const staged_views = rootPath(b, b.fmt("{s}/bk-views{s}", .{ stage_root, exe.rootModuleTarget().exeFileExt() }));
    const bld_kit_side = b.addSystemCommand(&.{ staged_views, "side", "Data/Buildings/europe/summer/e_house01_1", "0,1,2,3,1l1,2l2,3l3", kit_scratch ++ "/turned", kit_scratch ++ "/work" });
    bld_kit_side.setCwd(b.path("."));
    setUserRootsForTest(bld_kit_side, "bk-views-user");
    bld_kit_side.expectExitCode(0);
    bld_kit_side.has_side_effects = true;
    bld_kit_side.step.dependOn(install_exe);
    const bld_kit = b.addSystemCommand(&.{ staged_views, "kit", "tools/zig/fixtures/bk-views/kit-views/europe/summer/e_house01_1", "Data/Buildings/europe/summer/e_house01_1", kit_scratch ++ "/turned", kit_scratch ++ "/mod/data/buildings/europe/summer" });
    bld_kit.setCwd(b.path("."));
    setUserRootsForTest(bld_kit, "bk-views-user");
    bld_kit.expectExitCode(0);
    bld_kit.has_side_effects = true;
    bld_kit.step.dependOn(&bld_kit_side.step);
    // The aggregate's chain, so two engines never start at once.
    var chain: ?*std.Build.Step = null;
    inline for (resource_auto_steps) |auto| {
        const needs_kit = comptime std.mem.eql(u8, auto.name, "bld");
        const alone = addResourceAutoRun(b, exe, delete_matching, stage_root, install_exe, &smoke_run.step, auto, if (needs_kit) &bld_kit.step else null);
        const step_name = "resource-editor-auto-" ++ auto.name;
        const per_step = b.step(step_name, auto.about);
        per_step.dependOn(install_exe);
        if (test_mode == .run) per_step.dependOn(alone);
        // The aggregate's own run of the same scenario, ordered after the one before it; a step run alone
        // does not pull the others in.
        // The chained Building run also waits for its kit views: a step that only joins the two.
        var before = chain;
        if (needs_kit) {
            const both = b.addWriteFiles();
            if (chain) |previous| both.step.dependOn(previous);
            both.step.dependOn(&bld_kit.step);
            before = &both.step;
        }
        const chained = addResourceAutoRun(b, exe, delete_matching, stage_root, install_exe, &smoke_run.step, auto, before);
        chain = chained;
        if (test_mode == .run) auto_step.dependOn(chained);
    }

    // A full 3D model in the Unit editor (docs/superpowers/specs/2026-10-29-full-3d-objects-design.md):
    // bk-views model3d writes e_wb/01's model (.mod, atlas) beside the scratch folder, and the editor shows it
    // in the unit fixture's place, from the default camera and from the side, with its parts as locators.
    const full3d_model = b.addRunArtifact(views_tools[0]);
    full3d_model.setCwd(b.path("."));
    setUserRootsForTest(full3d_model, "bk-views-user");
    full3d_model.addArgs(&.{ "model3d", "zig-out/local-test/resource_editor/full3d-model", "Data/Buildings/europe/summer/e_wb/01", "Data/Objects/SimpleObjects/ussr/summer/ukrainewell/01" });
    full3d_model.expectExitCode(0);
    full3d_model.has_side_effects = true;
    const full3d_step = b.step("resource-editor-full3d", "Write the full 3D models of e_wb/01 (intact and its two damage states) and of the prop ukrainewell/01 with bk-views model3d and show them in the Unit editor's preview, from the default camera and from the side, their parts picked as locators");
    full3d_step.dependOn(install_exe);
    if (test_mode == .run) full3d_step.dependOn(addResourceAutoRun(b, exe, delete_matching, stage_root, install_exe, &smoke_run.step, resource_auto_full3d, &full3d_model.step));

    // resource-editor-game-reads-it: the exports of the object-side kinds played by the real Game. After the
    // smoke so two engines never start at once; its own scratch folder holds result.log, one KIND= line per
    // kind, and the user data (profile, settings) lives apart from it so the run never touches the player's own.
    const game_reads_dir = rootPath(b, "zig-out/local-test/resource-editor-game-reads-it");
    const game_reads_run = b.addRunArtifact(exe);
    setLeakReportStrict(game_reads_run);
    captureStdErrForFailure(game_reads_run);
    game_reads_run.setCwd(b.path(stage_root));
    game_reads_run.addArgs(&.{ "--auto", rootPath(b, "tools/zig/fixtures/resource_editor"), game_reads_dir });
    game_reads_run.setEnvironmentVariable("BK_EDITOR_AUTO", resource_game_reads_it ++ std.fmt.comptimePrint("{d}:exit", .{resource_game_reads_it_exit_frame}));
    game_reads_run.setEnvironmentVariable("XDG_DATA_HOME", rootPath(b, "zig-out/local-test/resource-editor-game-reads-it-user"));
    game_reads_run.setEnvironmentVariable("BK_USER_ROOT", rootPath(b, "zig-out/local-test/resource-editor-game-reads-it-user"));
    setProfilesRootForTest(game_reads_run, "resource-editor-game-reads-it-user");
    setModsRootForTest(game_reads_run, "resource-editor-game-reads-it-user");
    game_reads_run.setEnvironmentVariable("BK_DEBUG_LOG", "1");
    game_reads_run.has_side_effects = true;
    game_reads_run.step.dependOn(install_exe);
    game_reads_run.step.dependOn(&smoke_run.step);
    const cleanup_game_reads = b.addRunArtifact(delete_matching);
    cleanup_game_reads.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup_game_reads.step.dependOn(&game_reads_run.step);
    const game_reads_step = b.step("resource-editor-game-reads-it", "Export one resource per object-side kind into a mod, play shipped maps with it in the real Game and prove from BK_MOD_TRACE that it read each exported file (result.log)");
    game_reads_step.dependOn(install_exe);
    if (test_mode == .run) game_reads_step.dependOn(&cleanup_game_reads.step);

    // M002 S06 D066: the installed Resource Editor in each of the ten languages draws its main window
    // and menu bar; tools/zig/resource_editor_l10n_auto.zig measures the captured frames against
    // hb-view's rasters of the tables' texts, and the missing-key case. It needs a GPU device and
    // hb-view (D069) and fails without them. The exe's install brings the Fonts/ it loads. After the
    // smoke so two engines never start at once; not part of the aggregate resource-editor-auto.
    const l10n_auto_measure = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_measure.zig"),
        .target = target,
        .optimize = .debug,
    });
    const l10n_auto_common = b.createModule(.{
        .root_source_file = b.path("tools/zig/l10n_auto_common.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_measure", .module = l10n_auto_measure }},
    });
    const l10n_auto_module = b.createModule(.{
        .root_source_file = b.path("tools/zig/resource_editor_l10n_auto.zig"),
        .target = target,
        .optimize = .debug,
        .imports = &.{.{ .name = "l10n_auto_common", .module = l10n_auto_common }},
    });
    if (target.result.abi == .msvc) {
        addMsvcLibraryPaths(b, l10n_auto_module, toolchain);
    }
    const l10n_auto_tests = b.addTest(.{ .root_module = l10n_auto_module });
    const l10n_auto_run = b.addRunArtifact(l10n_auto_tests);
    setLeakReportStrict(l10n_auto_run);
    l10n_auto_run.setCwd(b.path("."));
    l10n_auto_run.setEnvironmentVariable("BK_RESOURCE_EDITOR_EXE", rootPath(b, b.fmt("{s}/{s}", .{ stage_root, exe.out_filename })));
    // Reads the tables and the fixtures, writes its frames under zig-out/local-test.
    l10n_auto_run.has_side_effects = true;
    l10n_auto_run.step.dependOn(install_exe);
    l10n_auto_run.step.dependOn(&smoke_run.step);
    const l10n_auto_step = b.step("resource-editor-l10n-auto", "Start the installed Resource Editor hidden in each of the ten languages (ui_language in a scratch resourceeditor.cfg), capture its main window with the menu bar, and measure every label by code against hb-view's raster of the table's text (Hindi headline and i matra, the regional Han face for zh-Hans and ja, a frame that differs from English for the Latin languages), then a table missing one key: one l10n: missing line and the label drawn in English (M002 S06, D066)");
    l10n_auto_step.dependOn(&l10n_auto_tests.step);
    l10n_auto_step.dependOn(install_exe);
    if (test_mode == .run) l10n_auto_step.dependOn(&l10n_auto_run.step);
    return exe;
}

/// One per-editor step of resource-editor-auto: the editor's schedule (a preview_on or mod_dir prefix where an
/// earlier block would have set it, an exit after the last frame) in its own scratch folder, then the sweep of
/// the game's autoshot dumps. `after` orders it behind the previous step of the aggregate.
fn addResourceAutoRun(
    b: *std.Build,
    exe: *std.Build.Step.Compile,
    delete_matching: *std.Build.Step.Compile,
    stage_root: []const u8,
    install_step: *std.Build.Step,
    smoke_step: *std.Build.Step,
    comptime auto: ResourceAutoStep,
    after: ?*std.Build.Step,
) *std.Build.Step {
    const auto_dir = rootPath(b, "zig-out/local-test/resource_editor/auto-" ++ auto.name);
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    run.setCwd(b.path(stage_root));
    run.addArgs(&.{ "--auto", rootPath(b, "tools/zig/fixtures/resource_editor"), auto_dir });
    run.setEnvironmentVariable("BK_EDITOR_AUTO", auto.prefix ++ auto.schedule ++ std.fmt.comptimePrint("{d}:exit", .{auto.exit_frame}));
    setProfilesRootForTest(run, b.fmt("resource-editor-auto-{s}-user", .{auto.name}));
    setModsRootForTest(run, b.fmt("resource-editor-auto-{s}-user", .{auto.name}));
    run.has_side_effects = true;
    run.step.dependOn(install_step);
    run.step.dependOn(smoke_step);
    if (after) |previous| run.step.dependOn(previous);
    // The game's own screenshot dump (BK_AUTO_UI's shot) lands in the stage
    // root it ran from: swept up like map-editor-auto does.
    const cleanup = b.addRunArtifact(delete_matching);
    cleanup.addArgs(&.{ stage_root, "autoshot_", ".rgba" });
    cleanup.step.dependOn(&run.step);
    return &cleanup.step;
}

const ResourceAutoStep = struct {
    name: []const u8,
    about: []const u8,
    /// Entries at frame 1 that an earlier editor's block would have set up.
    prefix: []const u8 = "",
    schedule: []const u8,
    /// One past the schedule's last frame.
    exit_frame: u32,
};

/// The sprite block's do=preview_on stayed on for every later block of the old single run.
const resource_auto_preview_on = "1:do=preview_on,";

/// resource-editor-game-reads-it's schedule: per kind the tracked fixture is opened and exported into one mod
/// (do=gri_copy, do=export, do=gri_mirror: where each kind lands and which shipped resource it replaces is a row
/// of tools/zig/fixtures/resource_editor/game-reads-it.auto), then the real Game plays a multiplayer map with
/// that mod and BK_MOD_TRACE, and expect=mod_read asks its log whether the exported file was opened from the mod.
/// The maps are the shipped ones that load the replaced resources at their start; each is the only map to prove
/// its kinds. The kinds the Game cannot be driven to load follow: for each the engine's own reader, through
/// expect=reader_read, finds the chunk in the exported file, and result.log says why the Game was not used
/// (PROOF=reader REASON=...). The gui screen is the exception at the end: the Game shows it, no map needed.
const resource_game_reads_it =
    "1:do=mod_dir:{mods}/reseditor_auto_gri," ++
    // coldwinter loads one weapon, infantry, unit, object and fence of the exports.
    "2:do=gri_copy:wpn," ++
    "3:expect=kind:wpn," ++
    "3:expect=dirty:false," ++
    "4:do=export," ++
    "5:expect=exported," ++
    "5:do=gri_mirror:wpn," ++
    "6:do=gri_copy:unt," ++
    "7:expect=kind:unt," ++
    "7:expect=dirty:false," ++
    "8:do=export," ++
    "9:expect=exported," ++
    "9:do=gri_mirror:unt," ++
    "10:do=gri_copy:msh," ++
    "11:expect=kind:msh," ++
    "11:expect=dirty:false," ++
    "12:do=export," ++
    "13:expect=exported," ++
    "13:do=gri_mirror:msh," ++
    "14:do=gri_copy:obt," ++
    "15:expect=kind:obt," ++
    "15:expect=dirty:false," ++
    "16:do=export," ++
    "17:expect=exported," ++
    "17:do=gri_mirror:obt," ++
    "18:do=gri_copy:fnc," ++
    "19:expect=kind:fnc," ++
    "19:expect=dirty:false," ++
    "20:do=export," ++
    "21:expect=exported," ++
    "21:do=gri_mirror:fnc," ++
    "23:do=run_game:coldwinter," ++
    "24:waitgame=240," ++
    "24:expect=game_log_clean," ++
    "24:expect=mod_read:wpn," ++
    "24:expect=mod_read:unt," ++
    "24:expect=mod_read:msh," ++
    "24:expect=mod_read:obt," ++
    "24:expect=mod_read:fnc," ++
    // lastchance loads a building, a squad and a mine.
    "25:do=gri_copy:bld," ++
    "26:expect=kind:bld," ++
    "26:expect=dirty:false," ++
    "27:do=export," ++
    "28:expect=exported," ++
    "28:do=gri_mirror:bld," ++
    "29:do=gri_copy:scp," ++
    "30:expect=kind:scp," ++
    "30:expect=dirty:false," ++
    "31:do=export," ++
    "32:expect=exported," ++
    "32:do=gri_mirror:scp," ++
    "33:do=gri_copy:mcp," ++
    "34:expect=kind:mcp," ++
    "34:expect=dirty:false," ++
    "35:do=export," ++
    "36:expect=exported," ++
    "36:do=gri_mirror:mcp," ++
    "38:do=run_game:lastchance," ++
    "39:waitgame=240," ++
    "39:expect=game_log_clean," ++
    "39:expect=mod_read:bld," ++
    "39:expect=mod_read:scp," ++
    "39:expect=mod_read:mcp," ++
    // arnheim loads the bridge.
    "40:do=gri_copy:bdg," ++
    "41:expect=kind:bdg," ++
    "41:expect=dirty:false," ++
    "42:do=export," ++
    "43:expect=exported," ++
    "43:do=gri_mirror:bdg," ++
    "45:do=run_game:arnheim," ++
    "46:waitgame=240," ++
    "46:expect=game_log_clean," ++
    "46:expect=mod_read:bdg," ++
    // The kinds the Game cannot be driven to load: the engine reader finds the exported file's chunk.
    "48:do=gri_copy:pcp," ++
    "49:expect=kind:pcp," ++
    "49:expect=dirty:false," ++
    "50:do=export," ++
    "51:expect=exported," ++
    "51:expect=reader_read:pcp," ++
    "52:do=gri_copy:eff," ++
    "53:expect=kind:eff," ++
    "53:expect=dirty:false," ++
    "54:do=export," ++
    "55:expect=exported," ++
    "55:expect=reader_read:eff," ++
    "56:do=gri_copy:trc," ++
    "57:expect=kind:trc," ++
    "57:expect=dirty:false," ++
    "58:do=export," ++
    "59:expect=exported," ++
    "59:expect=reader_read:trc," ++
    "60:do=gri_copy:til," ++
    "61:expect=kind:til," ++
    "61:expect=dirty:false," ++
    "62:do=export," ++
    "63:expect=exported," ++
    "63:expect=reader_read:til," ++
    "64:do=gri_copy:3rd," ++
    "65:expect=kind:3rd," ++
    "65:expect=dirty:false," ++
    "66:do=export," ++
    "67:expect=exported," ++
    "67:expect=reader_read:3rd," ++
    "68:do=gri_copy:3rv," ++
    "69:expect=kind:3rv," ++
    "69:expect=dirty:false," ++
    "70:do=export," ++
    "71:expect=exported," ++
    "71:expect=reader_read:3rv," ++
    "72:do=gri_copy:chc," ++
    "73:expect=kind:chc," ++
    "73:expect=dirty:false," ++
    "74:do=export," ++
    "75:expect=exported," ++
    "75:expect=reader_read:chc," ++
    "76:do=gri_copy:cgc," ++
    "77:expect=kind:cgc," ++
    "77:expect=dirty:false," ++
    "78:do=export," ++
    "79:expect=exported," ++
    "79:expect=reader_read:cgc," ++
    "80:do=gri_copy:mdc," ++
    "81:expect=kind:mdc," ++
    "81:expect=dirty:false," ++
    "82:do=export," ++
    "83:expect=exported," ++
    "83:expect=reader_read:mdc," ++
    "84:do=gri_copy:spt," ++
    "84:do=copy:{fix}/spt/sprite-1frame.tga>{dir}/src/spt/gri_spt/frames/s.tga," ++
    "85:expect=kind:spt," ++
    "85:do=set_prop:Directory=frames\\," ++
    "85:do=frame:s," ++
    "86:expect=dirty:true," ++
    "86:save," ++
    "87:do=export," ++
    "88:expect=exported," ++
    "88:expect=reader_read:spt," ++
    "89:do=gri_copy:mip," ++
    "89:do=copy_tree:{fix}/mip/final-map>{dir}/src/mip/gri_mip," ++
    "90:open={dir}/src/mip/gri_mip/project.mip," ++
    "91:expect=kind:mip," ++
    "91:do=export," ++
    "92:expect=exported," ++
    "92:expect=reader_read:mip," ++
    "93:do=copy:{data}/UI/MainMenu.xml>{dir}/src/gui/MainMenu.gui," ++
    "94:open={dir}/src/gui/MainMenu.gui," ++
    "95:expect=kind:gui," ++
    "95:do=export," ++
    "96:expect=exported," ++
    "96:do=run_game," ++
    "97:waitgame=240," ++
    "97:expect=game_log_clean," ++
    "97:expect=mod_read:gui," ++
    "";

const resource_game_reads_it_exit_frame = 98;

/// The per-editor steps in run order.
const resource_auto_steps = [_]ResourceAutoStep{
    .{ .name = "core", .about = "Run BK_EDITOR_AUTO's core frames: new, open, edit, undo, save, export, pack, import and the exported mod in the Game", .schedule = resource_auto_core, .exit_frame = 60 },
    .{ .name = "wpn", .about = "Run BK_EDITOR_AUTO's S06 stats sub-editors: Weapon, Mine, Trench and Squad (one step, each is short)", .schedule = resource_auto_wpn, .exit_frame = 132 },
    .{ .name = "spt", .about = "Run BK_EDITOR_AUTO's Sprite (.spt) scenario", .schedule = resource_auto_spt, .exit_frame = 168 },
    .{ .name = "unt", .about = "Run BK_EDITOR_AUTO's Infantry (.unt) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_unt, .exit_frame = 187 },
    .{ .name = "msh", .about = "Run BK_EDITOR_AUTO's Unit (.msh) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_msh, .exit_frame = 232 },
    .{ .name = "obt", .about = "Run BK_EDITOR_AUTO's Object (.obt) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_obt, .exit_frame = 286 },
    .{ .name = "fnc", .about = "Run BK_EDITOR_AUTO's Fence (.fnc) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_fnc, .exit_frame = 331 },
    .{ .name = "bld", .about = "Run BK_EDITOR_AUTO's Building (.bld) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_bld, .exit_frame = 449 },
    .{ .name = "bdg", .about = "Run BK_EDITOR_AUTO's Bridge (.bdg) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_bdg, .exit_frame = 459 },
    .{ .name = "pcp", .about = "Run BK_EDITOR_AUTO's Particle (.pcp) scenario, the Function window's pointer path included", .prefix = resource_auto_preview_on, .schedule = resource_auto_pcp, .exit_frame = 539 },
    .{ .name = "eff", .about = "Run BK_EDITOR_AUTO's Effect (.eff) scenario", .prefix = resource_auto_preview_on ++ "2:do=mod_dir:{mods}/reseditor_auto12,3:do=copy:{fix}/pcp/project.pcp>{dir}/particle-2key/project.pcp,4:open={dir}/particle-2key/project.pcp,5:expect=kind:pcp,6:do=export,6:expect=exported,", .schedule = resource_auto_eff, .exit_frame = 558 },
    .{ .name = "til", .about = "Run BK_EDITOR_AUTO's Terrain (.til) scenario", .schedule = resource_auto_til, .exit_frame = 40 },
    .{ .name = "3rd", .about = "Run BK_EDITOR_AUTO's 3D Road (.3rd) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_3rd, .exit_frame = 60 },
    .{ .name = "3rv", .about = "Run BK_EDITOR_AUTO's 3D River (.3rv) scenario", .prefix = resource_auto_preview_on, .schedule = resource_auto_3rv, .exit_frame = 60 },
    .{ .name = "mip", .about = "Run BK_EDITOR_AUTO's Mission (.mip) scenario: the generated map image, a click-placed objective, undo and redo, export with the .bzm", .schedule = resource_auto_mip, .exit_frame = 17 },
    .{ .name = "chc", .about = "Run BK_EDITOR_AUTO's Chapter (.chc) scenario: a click-placed mission, Show crosses drag, undo and redo, export", .schedule = resource_auto_chc, .exit_frame = 23 },
    .{ .name = "cgc", .about = "Run BK_EDITOR_AUTO's Campaign (.cgc) scenario: a click-placed chapter, Show crosses drag, undo and redo, export", .schedule = resource_auto_cgc, .exit_frame = 23 },
    .{ .name = "mdc", .about = "Run BK_EDITOR_AUTO's Medal (.mdc) scenario: the picture shown and measured, export", .schedule = resource_auto_mdc, .exit_frame = 9 },
    .{ .name = "gui", .about = "Run BK_EDITOR_AUTO's GUI screen (.gui) scenario: a template dragged onto MainMenu, moved, resized, aligned, undone, redone, saved, exported and shown by the Game, with its frame measured", .schedule = resource_auto_gui, .exit_frame = 48 },
};

/// The old single schedule's order. Nothing but the per-step constants' concatenation may stand here: the
/// comptime check below keeps the table above equal to it, so a block cannot be dropped or reordered.
const resource_auto_all = resource_auto_core ++ resource_auto_wpn ++ resource_auto_spt ++ resource_auto_unt ++
    resource_auto_msh ++ resource_auto_obt ++ resource_auto_fnc ++ resource_auto_bld ++ resource_auto_bdg ++
    resource_auto_pcp ++ resource_auto_eff ++ resource_auto_til ++ resource_auto_3rd ++ resource_auto_3rv ++
    resource_auto_mip ++ resource_auto_chc ++ resource_auto_cgc ++ resource_auto_mdc ++ resource_auto_gui;

comptime {
    @setEvalBranchQuota(2_000_000);
    var joined: []const u8 = "";
    for (resource_auto_steps) |step| joined = joined ++ step.schedule;
    if (!std.mem.eql(u8, joined, resource_auto_all)) @compileError("resource_auto_steps no longer concatenate to the whole schedule");
}

// Each per-editor schedule below is a block of the old single string (scenario.zig): one entry per line,
// frames ascending, so a later slice appends a block rather than editing one long string. {dir}, {fix}
// and {mods} are the scratch folder, the fixtures folder and the installation's mods folder.

/// The core frames: new, open, edit, undo, save, export, pack, import and the exported mod in the real Game.
const resource_auto_core =
    // A new project of another kind first: it draws, and is untitled.
    "1:do=new:wpn," ++
    "2:expect=kind:wpn," ++
    "3:expect=untitled," ++
    "4:shot=new," ++
    "5:expect=shot_lit:new," ++
    // A copy of the tracked .unt opened: its tree and inspector change the frame.
    "6:do=copy:{fix}/unt/project.unt>{dir}/work/project.unt," ++
    "7:open={dir}/work/project.unt," ++
    "8:expect=kind:unt," ++
    "9:expect=nodes_min:2," ++
    "10:expect=dirty:false," ++
    "11:shot=opened," ++
    "12:differ=new/opened@0.05," ++
    // Edit, save, undo, save: one property, one undo step, the file follows.
    "13:do=set_prop:Armor=9," ++
    "14:expect=prop:Armor=9," ++
    "15:expect=dirty:true," ++
    "16:shot=edited," ++
    "17:expect=shot_lit:edited," ++
    "18:save," ++
    "19:expect=dirty:false," ++
    "20:do=undo," ++
    "21:expect=prop:Armor=4," ++
    "22:expect=dirty:true," ++
    "23:save," ++
    "24:expect=dirty:false," ++
    // The infantry exporter (S07) writes this project into the mod folder; a
    // tracked file stands in for further data so Compress to PAK, which the
    // engine's own PAK reader reads back, and Run Blitzkrieg have a mod.
    "25:do=mod_dir:{mods}/reseditor_auto," ++
    "26:do=export," ++
    "26:expect=exported," ++
    "27:do=copy:{fix}/unt/mesh-2x2x2.obj>{mods}/reseditor_auto/data/x/m.obj," ++
    "28:do=pack:{dir}/auto.pak," ++
    "29:expect=file:{dir}/auto.pak," ++
    "30:do=import:unt," ++
    "31:expect=untitled," ++
    "32:expect=dirty:true," ++
    "33:shot=imported," ++
    "34:expect=shot_lit:imported," ++
    // View menu (A-13, A-16, A-17) on the imported project: the background
    // colour paints the frame (pixel count of that colour from none to many),
    // Collapse all and Expand all move the open items read back from the tree,
    // and hiding the tree and the inspector changes the frame.
    "35:expect=shot_colour:imported/336699/max/0," ++
    "36:do=background:336699," ++
    "37:expect=background:336699," ++
    "38:shot=bg_on," ++
    "39:expect=shot_colour:bg_on/336699/min/20000," ++
    "40:do=expand_all," ++
    "41:expect=expanded_min:1," ++
    "42:do=collapse_all," ++
    "43:expect=expanded:0," ++
    "44:do=expand_toggle," ++
    "45:expect=expanded:0," ++
    "46:do=expand_toggle," ++
    "47:expect=expanded_min:1," ++
    "48:do=view:tree:off," ++
    "49:do=view:inspector:off," ++
    "50:expect=view:tree=off," ++
    "51:shot=panels_off," ++
    "52:differ=bg_on/panels_off@1," ++
    "53:do=view:tree:on," ++
    "54:do=view:inspector:on," ++
    "55:do=view:status_bar:off," ++
    "56:expect=view:status_bar=off," ++
    "57:do=view:status_bar:on," ++
    // The exported mod played in the real Game.
    "58:do=run_game," ++
    "59:waitgame=240,";

/// S06's four stats sub-editors (Weapon, Mine, Trench, Squad) share one mod folder and one run.
const resource_auto_wpn =
    // S06: the four stats sub-editors, one block each on a copy of the tracked
    // project, a mod folder of their own (the Game has left the first one).
    // Per kind: open, the kind's tool, undo, redo, save, export. Squad, trench
    // and mine also shoot the frame (the preview) and differ it from the last.
    "40:do=mod_dir:{mods}/reseditor_auto_s06," ++
    // Weapon (WeaponFrm): a shoot type inserted into the tree. MFC draws no
    // preview for it (D015), so no shot.
    "41:do=copy:{fix}/wpn/project.wpn>{dir}/wpn/project.wpn," ++
    "42:open={dir}/wpn/project.wpn," ++
    "43:expect=kind:wpn," ++
    "44:expect=dirty:false," ++
    "45:do=tree:add_shoot_type," ++
    "46:expect=dirty:true," ++
    "47:do=undo," ++
    "48:expect=dirty:false," ++
    "49:do=redo," ++
    "50:expect=dirty:true," ++
    "51:save," ++
    "52:do=export," ++
    "53:expect=exported," ++
    // The weapon frame stands in for the unit one the mine is differed from when run alone.
    "54:shot=weapon," ++
    // Mine (MineFrm): the weight, then the preview of the compose.
    "60:do=copy:{fix}/mcp/project.mcp>{dir}/mcp/project.mcp," ++
    "61:do=copy:{fix}/mcp/1.tga>{dir}/mcp/1.tga," ++
    "62:do=copy:{fix}/mcp/1s.tga>{dir}/mcp/1s.tga," ++
    "63:open={dir}/mcp/project.mcp," ++
    "64:expect=kind:mcp," ++
    "65:shot=mine," ++
    "66:expect=shot_lit:mine," ++
    "67:differ=weapon/mine@0.02," ++
    "68:do=set_prop:Weight=11," ++
    "69:expect=prop:Weight=11," ++
    "70:do=undo," ++
    "71:expect=prop:Weight=10," ++
    "72:do=redo," ++
    "73:expect=prop:Weight=11," ++
    "74:save," ++
    "75:do=export," ++
    "76:expect=exported," ++
    // Trench (TrenchFrm): a source added to a side, then the preview.
    "80:do=copy:{fix}/trc/project.trc>{dir}/trc/project.trc," ++
    "81:do=copy:{fix}/trc/1.tga>{dir}/trc/1.tga," ++
    "82:do=copy:{fix}/trc/1w.tga>{dir}/trc/1w.tga," ++
    "83:do=copy:{fix}/trc/1a.tga>{dir}/trc/1a.tga," ++
    "84:open={dir}/trc/project.trc," ++
    "85:expect=kind:trc," ++
    "86:shot=trench," ++
    "87:expect=shot_lit:trench," ++
    "88:differ=mine/trench@0.05," ++
    "89:do=tree:add_source," ++
    "90:expect=dirty:true," ++
    "91:do=undo," ++
    "92:expect=dirty:false," ++
    "93:do=redo," ++
    "94:expect=dirty:true," ++
    "95:save," ++
    "96:do=export," ++
    "97:expect=exported," ++
    // Squad (SquadFrm): a member dragged, the zero point, the direction arrow,
    // each one undo step, then the formation overlay's frame.
    "100:do=copy:{fix}/scp/project.scp>{dir}/scp/project.scp," ++
    "101:do=copy:{fix}/scp/sprite-1frame.tga>{dir}/scp/sprite-1frame.tga," ++
    "102:open={dir}/scp/project.scp," ++
    "103:expect=kind:scp," ++
    "104:do=squad_drag:0/25/-15," ++
    "105:expect=slot:0=moved," ++
    "106:do=undo," ++
    "107:expect=slot:0=home," ++
    "108:do=redo," ++
    "109:expect=slot:0=moved," ++
    "110:do=squad_zero:5/5," ++
    "111:do=squad_dir:1.0," ++
    "112:expect=direction:1.0," ++
    "113:do=squad_arrow:5/15," ++
    "114:expect=squad_dir:0," ++
    "115:do=squad_arrow:15/5," ++
    "116:expect=squad_dir:-1.5707964," ++
    "117:do=undo," ++
    "118:expect=squad_dir:0," ++
    "119:do=undo," ++
    "120:expect=squad_dir:1.0," ++
    "121:do=undo," ++
    "122:do=undo," ++
    "123:do=redo," ++
    "124:do=redo," ++
    "125:expect=direction:1.0," ++
    "126:shot=squad," ++
    "127:expect=shot_lit:squad," ++
    "128:differ=trench/squad@0.05," ++
    "129:save," ++
    "130:do=export," ++
    "131:expect=exported,";

/// S07 Sprite: Run and Stop of the preview measured, thumbnails, export.
const resource_auto_spt =
    // S07 Sprite (SpriteFrm): the frame folder pointed at, a thumbnail
    // double-click, saved and exported (1.san + DDS), then Run and Stop of the
    // preview measured: the running frames differ, the stopped ones are equal.
    // The sprite plays once (bCycled false, as MFC exports it), three frames of
    // 125 ms: the first shot is the frame Run draws (its first picture), the
    // second comes after the whole animation and holds its last picture, so the
    // two differ however slowly the runner draws.
    "139:do=preview_on," ++
    "140:do=mod_dir:{mods}/reseditor_auto_s07," ++
    "141:do=copy:{fix}/spt/project.spt>{dir}/spt/project.spt," ++
    "142:do=copy:{fix}/spt/sprite-1frame.tga>{dir}/spt/frames/sprite-1frame.tga," ++
    "142:do=copy:{fix}/mcp/art-16x16.tga>{dir}/spt/frames/art-16x16.tga," ++
    "143:open={dir}/spt/project.spt," ++
    "144:expect=kind:spt," ++
    "145:do=set_prop:Directory=frames\\," ++
    "146:do=frame:sprite-1frame," ++
    "146:do=frame:art-16x16," ++
    "147:expect=dirty:true," ++
    "148:save," ++
    "149:do=export," ++
    "150:expect=exported," ++
    "151:do=preview_run," ++
    "151:shot=sprite_a," ++
    "153:do=pause:600," ++
    "153:shot=sprite_b," ++
    "154:differ=sprite_a/sprite_b@0.001," ++
    "155:do=preview_stop," ++
    "156:do=pause:100," ++
    "157:shot=sprite_c," ++
    "158:do=pause:200," ++
    "158:shot=sprite_d," ++
    "158:expect=shot_same:sprite_c/sprite_d," ++
    "159:expect=shot_lit:sprite_d," ++
    "160:do=undo," ++
    "161:expect=dirty:true," ++
    "162:do=redo," ++
    "163:expect=dirty:false," ++
    "164:do=delete_frame," ++
    "165:expect=dirty:true," ++
    "166:do=undo," ++
    "167:expect=dirty:false,";

/// S07 Infantry (.unt): season directory, export, Run and Stop of the preview.
const resource_auto_unt =
    // S07 Infantry (AnimationFrm): a season directory set, exported (1.xml,
    // 1[b][w|a].san + DDS), Run and Stop of the preview, undo and redo.
    "170:do=mod_dir:{mods}/reseditor_auto_s07," ++
    "171:do=copy:{fix}/unt/project.unt>{dir}/unt/project.unt," ++
    "172:open={dir}/unt/project.unt," ++
    "173:expect=kind:unt," ++
    "174:do=set_prop:Directory=frames\\," ++
    "174:do=copy:{fix}/spt/sprite-1frame.tga>{dir}/unt/frames/sprite-1frame.tga," ++
    "174:do=frame:sprite-1frame," ++
    "175:save," ++
    "176:do=export," ++
    "177:expect=exported," ++
    "178:do=preview_run," ++
    "179:do=pause:150," ++
    "180:shot=infantry," ++
    "181:expect=shot_lit:infantry," ++
    "182:do=preview_stop," ++
    "183:do=undo," ++
    "184:expect=dirty:true," ++
    "185:do=redo," ++
    "186:expect=dirty:false,";

/// S08 Unit: Common value, the three model variants, locators, export and the real Game.
const resource_auto_msh =
    // S08 Unit (MeshFrm): a copy of the tracked fixture unit (its models and
    // pictures beside it) opened, a Common value edited, undone and redone, the
    // three model variants of the preview shot and differed, the locators shown
    // and one picked at its screen point (the tree selects its node), then
    // saved, exported (1.xml, the .mod copies) and played in the real Game.
    "190:do=mod_dir:{mods}/reseditor_auto_s08," ++
    "191:do=copy:{fix}/msh/project.msh>{dir}/msh/project.msh," ++
    "191:do=copy:{fix}/msh/1.mod>{dir}/msh/1.mod," ++
    "191:do=copy:{fix}/msh/2.mod>{dir}/msh/2.mod," ++
    "191:do=copy:{fix}/msh/3.mod>{dir}/msh/3.mod," ++
    "191:do=copy:{fix}/msh/1.tga>{dir}/msh/1.tga," ++
    "191:do=copy:{fix}/msh/1w.tga>{dir}/msh/1w.tga," ++
    "191:do=copy:{fix}/msh/1a.tga>{dir}/msh/1a.tga," ++
    "191:do=copy:{fix}/msh/2.tga>{dir}/msh/2.tga," ++
    "191:do=copy:{fix}/msh/2w.tga>{dir}/msh/2w.tga," ++
    "191:do=copy:{fix}/msh/2a.tga>{dir}/msh/2a.tga," ++
    "191:do=copy:{fix}/msh/icon.tga>{dir}/msh/icon.tga," ++
    "191:do=copy:{fix}/msh/name.txt>{dir}/msh/name.txt," ++
    "191:do=copy:{fix}/msh/desc.txt>{dir}/msh/desc.txt," ++
    "192:open={dir}/msh/project.msh," ++
    "193:expect=kind:msh," ++
    "194:expect=nodes_min:20," ++
    "195:expect=dirty:false," ++
    "196:do=set_prop:Health=120," ++
    "197:expect=prop:Health=120," ++
    "198:expect=dirty:true," ++
    "199:do=undo," ++
    "200:expect=prop:Health=100," ++
    "201:do=redo," ++
    "202:expect=prop:Health=120," ++
    "203:do=preview_run," ++
    "204:do=pause:200," ++
    "205:do=mesh_variant:0," ++
    "206:do=pause:150," ++
    "206:shot=unit_combat," ++
    "207:expect=shot_lit:unit_combat," ++
    "208:do=mesh_variant:1," ++
    "209:do=pause:150," ++
    "209:shot=unit_install," ++
    "210:expect=shot_lit:unit_install," ++
    "211:do=mesh_variant:2," ++
    "212:do=pause:150," ++
    "212:shot=unit_transportable," ++
    "213:expect=shot_lit:unit_transportable," ++
    "214:differ=unit_combat/unit_transportable@0.1," ++
    "214:differ=unit_combat/unit_install@0.005," ++
    "215:do=mesh_variant:0," ++
    "216:do=locators:1," ++
    "217:do=pause:150," ++
    "217:shot=unit_locators," ++
    "218:differ=unit_combat/unit_locators@0.001," ++
    "219:do=pick_locator:LMainGun," ++
    "220:expect=selected:LMainGun," ++
    "221:do=pick_locator:Turret," ++
    "222:expect=selected:Turret," ++
    "223:expect=dirty:true," ++
    "224:save," ++
    "225:expect=dirty:false," ++
    "226:do=export," ++
    "227:expect=exported," ++
    "228:expect=file:{mods}/reseditor_auto_s08/data/units/technics/msh/1.xml," ++
    "228:expect=file:{mods}/reseditor_auto_s08/data/units/technics/msh/1.mod," ++
    "229:do=preview_stop," ++
    "230:do=run_game," ++
    "231:waitgame=240,";

/// A full 3D model (bk-views model3d's e_wb/01, written to full3d-model beside the scratch folder) in the
/// unit fixture's place: its intact .mod as the combat model and its damage states' as the other two, its
/// summer atlases as the pictures; then a prop's (ukrainewell/01) as a second project. The preview shows
/// the model lit, from the default camera and from the side (the horizontal camera), its parts the skeleton's nodes
/// picked by name at their screen points, its heavier damage state (3.mod) lit and unlike the intact one, and the prop lit,
/// a part of it picked by name.
const resource_auto_full3d: ResourceAutoStep = .{
    .name = "full3d",
    .about = "Run BK_EDITOR_AUTO's full 3D model scenario",
    .prefix = resource_auto_preview_on,
    .schedule = "2:do=mod_dir:{mods}/reseditor_auto_full3d," ++
        "3:do=copy:{fix}/msh/project.msh>{dir}/m3d/project.msh," ++
        "3:do=copy:{dir}/../full3d-model/111/1.mod>{dir}/m3d/1.mod," ++
        "3:do=copy:{dir}/../full3d-model/111/2.mod>{dir}/m3d/2.mod," ++
        "3:do=copy:{dir}/../full3d-model/111/3.mod>{dir}/m3d/3.mod," ++
        "3:do=copy:{dir}/../full3d-model/111/1.tga>{dir}/m3d/1.tga," ++
        "3:do=copy:{dir}/../full3d-model/111/1.tga>{dir}/m3d/1w.tga," ++
        "3:do=copy:{dir}/../full3d-model/111/1.tga>{dir}/m3d/1a.tga," ++
        "3:do=copy:{dir}/../full3d-model/111/2.tga>{dir}/m3d/2.tga," ++
        "3:do=copy:{dir}/../full3d-model/111/2.tga>{dir}/m3d/2w.tga," ++
        "3:do=copy:{dir}/../full3d-model/111/2.tga>{dir}/m3d/2a.tga," ++
        "3:do=copy:{fix}/msh/icon.tga>{dir}/m3d/icon.tga," ++
        "3:do=copy:{fix}/msh/name.txt>{dir}/m3d/name.txt," ++
        "3:do=copy:{fix}/msh/desc.txt>{dir}/m3d/desc.txt," ++
        "3:do=copy:{fix}/msh/project.msh>{dir}/m3p/project.msh," ++
        "3:do=copy:{dir}/../full3d-model/382/1.mod>{dir}/m3p/1.mod," ++
        "3:do=copy:{dir}/../full3d-model/382/1.mod>{dir}/m3p/2.mod," ++
        "3:do=copy:{dir}/../full3d-model/382/1.mod>{dir}/m3p/3.mod," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/1.tga," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/1w.tga," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/1a.tga," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/2.tga," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/2w.tga," ++
        "3:do=copy:{dir}/../full3d-model/382/1.tga>{dir}/m3p/2a.tga," ++
        "3:do=copy:{fix}/msh/icon.tga>{dir}/m3p/icon.tga," ++
        "3:do=copy:{fix}/msh/name.txt>{dir}/m3p/name.txt," ++
        "3:do=copy:{fix}/msh/desc.txt>{dir}/m3p/desc.txt," ++
        "4:open={dir}/m3d/project.msh," ++
        "5:expect=kind:msh," ++
        "6:do=preview_run," ++
        "7:do=pause:200," ++
        "8:do=mesh_variant:0," ++
        "9:do=pause:150," ++
        "9:shot=model_n," ++
        "10:expect=shot_lit:model_n," ++
        "11:do=camera," ++
        "12:do=pause:150," ++
        "12:shot=model_side," ++
        "13:expect=shot_lit:model_side," ++
        "14:differ=model_n/model_side@0.01," ++
        "15:do=camera," ++
        "16:do=locators:1," ++
        "17:do=pause:150," ++
        "17:shot=model_parts," ++
        "18:differ=model_n/model_parts@0.001," ++
        "19:do=pick_locator:body.roof," ++
        "20:expect=selected:body.roof," ++
        "21:do=pick_locator:chimney.wall," ++
        "22:expect=selected:chimney.wall," ++
        "23:do=locators:0," ++
        "24:do=mesh_variant:2," ++
        "25:do=pause:150," ++
        "25:shot=model_damaged," ++
        "26:expect=shot_lit:model_damaged," ++
        "27:differ=model_n/model_damaged@0.01," ++
        "28:do=preview_stop," ++
        "29:open={dir}/m3p/project.msh," ++
        "30:expect=kind:msh," ++
        "31:do=preview_run," ++
        "32:do=pause:200," ++
        "33:do=mesh_variant:0," ++
        "34:do=pause:150," ++
        "34:shot=prop_n," ++
        "35:expect=shot_lit:prop_n," ++
        "36:differ=model_n/prop_n@0.01," ++
        "37:do=locators:1," ++
        "38:do=pause:150," ++
        "39:do=pick_locator:body.roof," ++
        "40:expect=selected:body.roof," ++
        "41:do=preview_stop,",
    .exit_frame = 42,
};

/// S09 Object: locked, transparency and one-way grid edits measured in the shots.
const resource_auto_obt =
    // S09 Object (ObjectFrm): a copy of the tracked fixture and its art opened, a locked tile, a
    // transparency tile and a one-way line drawn, the zero point moved, each checked in the stored
    // grid before and after, then undone and redone, saved and exported. The preview shots are
    // measured: a locked tile is 0xff0000, transparency value 3 is 0x606000 (GridFrm's colours).
    "240:do=mod_dir:{mods}/reseditor_auto_s09o," ++
    "241:do=copy:{fix}/obt/project.obt>{dir}/obt/project.obt," ++
    "241:do=copy:{fix}/obt/1.tga>{dir}/obt/1.tga," ++
    "241:do=copy:{fix}/obt/1s.tga>{dir}/obt/1s.tga," ++
    "241:do=copy:{fix}/obt/1w.tga>{dir}/obt/1w.tga," ++
    "241:do=copy:{fix}/obt/1ws.tga>{dir}/obt/1ws.tga," ++
    "241:do=copy:{fix}/obt/1a.tga>{dir}/obt/1a.tga," ++
    "241:do=copy:{fix}/obt/1as.tga>{dir}/obt/1as.tga," ++
    "242:open={dir}/obt/project.obt," ++
    "243:expect=kind:obt," ++
    "243:expect=nodes_min:2," ++
    "244:expect=dirty:false," ++
    "244:expect=grid_cell:5/5=0," ++
    "244:expect=trans_cell:6/4=0," ++
    "244:expect=lines:2," ++
    "246:shot=obt_base," ++
    "247:expect=shot_colour:obt_base/ff0000/max/1750," ++
    "247:expect=shot_colour:obt_base/606000/max/0," ++
    "248:do=grid_cell:5/5/1," ++
    "249:expect=grid_cell:5/5=1," ++
    "249:expect=dirty:true," ++
    "250:do=grid_trans:6/4/3," ++
    "251:expect=trans_cell:6/4=3," ++
    "252:do=trans_line:4/8/7/8," ++
    "253:expect=lines:3," ++
    "256:shot=obt_drawn," ++
    "257:expect=shot_colour:obt_drawn/ff0000/min/1850," ++
    "257:expect=shot_colour:obt_drawn/606000/min/150," ++
    "258:do=grid_zero:3/3," ++
    "259:expect=zero_tile:3/3," ++
    "260:do=undo," ++
    "261:expect=zero_tile:0/0," ++
    "262:do=undo," ++
    "263:expect=lines:2," ++
    "264:do=undo," ++
    "265:expect=trans_cell:6/4=0," ++
    "266:do=undo," ++
    "267:expect=grid_cell:5/5=0," ++
    "268:expect=dirty:false," ++
    "270:shot=obt_undone," ++
    "271:expect=shot_colour:obt_undone/ff0000/max/1750," ++
    "271:expect=shot_colour:obt_undone/606000/max/0," ++
    "271:differ=obt_drawn/obt_undone@0.01," ++
    "272:do=redo," ++
    "272:do=redo," ++
    "272:do=redo," ++
    "272:do=redo," ++
    "276:expect=grid_cell:5/5=1," ++
    "276:expect=trans_cell:6/4=3," ++
    "276:expect=lines:3," ++
    "276:expect=zero_tile:3/3," ++
    "277:save," ++
    "278:expect=dirty:false," ++
    "279:do=export," ++
    "280:expect=exported," ++
    "281:expect=file:{mods}/reseditor_auto_s09o/data/objects/obt/1.xml," ++
    "281:expect=file:{mods}/reseditor_auto_s09o/data/objects/obt/1_c.dds," ++
    "284:shot=obt_saved," ++
    "285:expect=shot_lit:obt_saved,";

/// S09 Fence: the first segment's grid and the sprite's tile.
const resource_auto_fnc =
    // S09 Fence (FenceFrm): the first segment's locked tile and transparency tile drawn, the sprite
    // centred on a tile, each checked before and after, undone, redone, saved and exported.
    "290:do=mod_dir:{mods}/reseditor_auto_s09f," ++
    "291:do=copy:{fix}/fnc/project.fnc>{dir}/fnc/project.fnc," ++
    "291:do=copy:{fix}/fnc/fences/art-16x16.tga>{dir}/fnc/fences/art-16x16.tga," ++
    "291:do=copy:{fix}/fnc/fences/art-16x16s.tga>{dir}/fnc/fences/art-16x16s.tga," ++
    "291:do=copy:{fix}/fnc/fences/ne-left.tga>{dir}/fnc/fences/ne-left.tga," ++
    "291:do=copy:{fix}/fnc/fences/ne-lefts.tga>{dir}/fnc/fences/ne-lefts.tga," ++
    "291:do=copy:{fix}/fnc/fences/nw.tga>{dir}/fnc/fences/nw.tga," ++
    "291:do=copy:{fix}/fnc/fences/nws.tga>{dir}/fnc/fences/nws.tga," ++
    "291:do=copy:{fix}/fnc/fences/sw.tga>{dir}/fnc/fences/sw.tga," ++
    "291:do=copy:{fix}/fnc/fences/sws.tga>{dir}/fnc/fences/sws.tga," ++
    "291:do=copy:{fix}/fnc/fences/se.tga>{dir}/fnc/fences/se.tga," ++
    "291:do=copy:{fix}/fnc/fences/ses.tga>{dir}/fnc/fences/ses.tga," ++
    "292:open={dir}/fnc/project.fnc," ++
    "293:expect=kind:fnc," ++
    "293:expect=nodes_min:2," ++
    "294:expect=dirty:false," ++
    "294:expect=grid_cell:19/17=0," ++
    "294:expect=trans_cell:18/19=0," ++
    "294:expect=sprite_tile:16/16," ++
    "296:shot=fnc_base," ++
    "297:expect=shot_colour:fnc_base/ff0000/max/0," ++
    "297:expect=shot_colour:fnc_base/808000/max/0," ++
    "298:do=grid_cell:19/17/1," ++
    "299:expect=grid_cell:19/17=1," ++
    "299:expect=dirty:true," ++
    "300:do=grid_trans:18/19/4," ++
    "301:expect=trans_cell:18/19=4," ++
    "302:do=fence_centre:20/20," ++
    "303:expect=sprite_tile:20/20," ++
    "306:shot=fnc_drawn," ++
    "307:expect=shot_colour:fnc_drawn/ff0000/min/200," ++
    "307:expect=shot_colour:fnc_drawn/808000/min/150," ++
    "308:do=undo," ++
    "309:expect=sprite_tile:16/16," ++
    "310:do=undo," ++
    "311:expect=trans_cell:18/19=0," ++
    "312:do=undo," ++
    "313:expect=grid_cell:19/17=0," ++
    "314:expect=dirty:false," ++
    "316:shot=fnc_undone," ++
    "317:expect=shot_colour:fnc_undone/ff0000/max/0," ++
    "317:expect=shot_colour:fnc_undone/808000/max/0," ++
    "317:differ=fnc_drawn/fnc_undone@0.01," ++
    "318:do=redo," ++
    "319:do=redo," ++
    "320:do=redo," ++
    "321:expect=grid_cell:19/17=1," ++
    "321:expect=trans_cell:18/19=4," ++
    "321:expect=sprite_tile:20/20," ++
    "322:save," ++
    "323:expect=dirty:false," ++
    "324:do=export," ++
    "325:expect=exported," ++
    "326:expect=file:{mods}/reseditor_auto_s09f/data/fences/fnc/1.xml," ++
    "326:expect=file:{mods}/reseditor_auto_s09f/data/fences/fnc/1_c.dds," ++
    "329:shot=fnc_saved," ++
    "330:expect=shot_lit:fnc_saved,";

/// S10 Building: grid, entrance, zero point and the point families.
const resource_auto_bld =
    // S10 Building (BuildFrm): a copy of the tracked fixture and its art opened, locked and
    // transparency tiles, the entrance and the zero point set, one point of each family placed
    // (the directed explosions generated), one turned, then undone, redone, saved and exported.
    // The shots are measured: a locked tile is 0xff0000, transparency value 3 is 0x606000, the
    // entrance 0x00ff00, the active fire point 0xff8000, the active directed explosion 0xff00ff,
    // the active point's cone edges and direction line 0xffff00.
    "340:do=mod_dir:{mods}/reseditor_auto_s10," ++
    "341:do=copy:{fix}/bld/project.bld>{dir}/bld/project.bld," ++
    "341:do=copy:{fix}/bld/1.tga>{dir}/bld/1.tga," ++
    "341:do=copy:{fix}/bld/1s.tga>{dir}/bld/1s.tga," ++
    "341:do=copy:{fix}/bld/1w.tga>{dir}/bld/1w.tga," ++
    "341:do=copy:{fix}/bld/1ws.tga>{dir}/bld/1ws.tga," ++
    "341:do=copy:{fix}/bld/2.tga>{dir}/bld/2.tga," ++
    "341:do=copy:{fix}/bld/2g.tga>{dir}/bld/2g.tga," ++
    "341:do=copy:{fix}/bld/2s.tga>{dir}/bld/2s.tga," ++
    "341:do=copy:{fix}/bld/2w.tga>{dir}/bld/2w.tga," ++
    "341:do=copy:{fix}/bld/2wg.tga>{dir}/bld/2wg.tga," ++
    "341:do=copy:{fix}/bld/2ws.tga>{dir}/bld/2ws.tga," ++
    "341:do=copy:{fix}/bld/3.tga>{dir}/bld/3.tga," ++
    "341:do=copy:{fix}/bld/3g.tga>{dir}/bld/3g.tga," ++
    "341:do=copy:{fix}/bld/3s.tga>{dir}/bld/3s.tga," ++
    "341:do=copy:{fix}/bld/3w.tga>{dir}/bld/3w.tga," ++
    "341:do=copy:{fix}/bld/3wg.tga>{dir}/bld/3wg.tga," ++
    "341:do=copy:{fix}/bld/3ws.tga>{dir}/bld/3ws.tga," ++
    "341:do=copy:{fix}/bld/art-16x16.tga>{dir}/bld/art-16x16.tga," ++
    "342:open={dir}/bld/project.bld," ++
    "343:expect=kind:bld," ++
    "343:expect=nodes_min:2," ++
    "344:expect=dirty:false," ++
    "346:shot=bld_base," ++
    "347:expect=shot_colour:bld_base/ff0000/max/20," ++
    "347:expect=shot_colour:bld_base/606000/max/0," ++
    "347:expect=shot_colour:bld_base/c0c0c0/max/16000," ++
    "348:do=grid_cell:28/28/1," ++
    "348:do=grid_cell:29/28/1," ++
    "349:do=grid_trans:30/28/3," ++
    "350:do=entrance:31/31," ++
    "351:do=grid_zero:30/30," ++
    "352:expect=grid_cell:28/28=1," ++
    "352:expect=trans_cell:30/28=3," ++
    "352:expect=entrance_tile:31/31," ++
    "352:expect=zero_tile:30/30," ++
    "352:expect=dirty:true," ++
    "355:shot=bld_tiles," ++
    "356:expect=shot_colour:bld_tiles/ff0000/min/380," ++
    "356:expect=shot_colour:bld_tiles/606000/min/150," ++
    "357:do=point:shoot/33/30," ++
    "358:expect=points:shoot=1," ++
    "359:do=point:fire/35/30," ++
    "360:expect=points:fire=1," ++
    "362:shot=bld_fire," ++
    "363:expect=shot_colour:bld_fire/ff8000/min/40," ++
    "364:do=point:smoke/33/33," ++
    "365:expect=points:smoke=1," ++
    "366:do=generate_points:smoke," ++
    "367:expect=points:smoke=2," ++
    "368:do=point_select:smoke/0," ++
    "370:shot=bld_dir," ++
    "371:expect=shot_colour:bld_dir/c0c0c0/min/20000," ++
    "372:do=point_select:shoot/0," ++
    "373:do=point_angle:0/90," ++
    "374:do=point_cone:0/40," ++
    "375:expect=point:shoot/0=90/40," ++
    "376:do=point_move:0/34/31," ++
    "378:shot=bld_points," ++
    "379:expect=shot_colour:bld_points/ffff00/min/25," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "380:do=undo," ++
    "382:expect=points:shoot=0," ++
    "382:expect=points:fire=0," ++
    "382:expect=points:smoke=0," ++
    "382:expect=grid_cell:28/28=0," ++
    "382:expect=dirty:false," ++
    "384:shot=bld_undone," ++
    "385:expect=shot_colour:bld_undone/ff0000/max/20," ++
    "385:expect=shot_colour:bld_undone/606000/max/0," ++
    "385:expect=shot_colour:bld_undone/ff8000/max/0," ++
    "385:expect=shot_colour:bld_undone/c0c0c0/max/16000," ++
    "385:expect=shot_colour:bld_undone/ffff00/max/0," ++
    "385:differ=bld_tiles/bld_undone@0.01," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "386:do=redo," ++
    "390:expect=points:shoot=1," ++
    "390:expect=points:fire=1," ++
    "390:expect=points:smoke=2," ++
    "390:expect=point:shoot/0=90/40," ++
    "391:save," ++
    "392:expect=dirty:false," ++
    "393:do=export," ++
    "394:expect=exported," ++
    "397:shot=bld_saved," ++
    "398:expect=shot_lit:bld_saved," ++
    // M005 S08: the Sides window on a scratch copy of a shipped building with winter packs, its three
    // turns generated by bk-views beside the editor, then one turn's damaged picture imported from a
    // tracked PNG through bk-sprite compose-pack. Measured on the shots: every cell's picture holds side
    // pixels (not its ground colour 0x2e3a6e), and the imported picture's 0x10e0a0 is drawn.
    "399:do=sides_open:ussr/summer/shed01," ++
    "400:expect=sides_missing:3," ++
    "401:do=sides_generate," ++
    "402:expect=sides_missing:0," ++
    "403:shot=bld_sides," ++
    "404:expect=shot_sides:bld_sides/400," ++
    "405:do=sides_look:3ws," ++
    "406:shot=bld_sides_shadow," ++
    "407:expect=shot_sides:bld_sides_shadow/40," ++
    "408:do=sides_look:2," ++
    "408:do=sides_import:2/{fix}/bld/side-import.png," ++
    "409:shot=bld_sides_import," ++
    "410:expect=shot_colour:bld_sides_import/10e0a0/min/2000," ++
    // The compare (2026-10-31): the shipped 2003 shed beside the generated turns, its
    // cell measured like the others, then the selected cell mirrored — the mirror
    // must hold exactly as many side pixels as the upright display, since it is a
    // pure transform of the same picture.
    "411:do=sides_compare:ussr/summer/shed01," ++
    "412:shot=bld_sides_compare," ++
    "413:expect=shot_compare:bld_sides_compare/400," ++
    "414:do=sides_mirror," ++
    "415:shot=bld_sides_mirror," ++
    "416:expect=shot_compare_mirror:bld_sides_mirror/bld_sides_compare," ++
    // A 3D model in the Sides window: attached from the tracked hand model, every state drawn by bk-views at the
    // four camera angles. Measured on the shots: the four cells are four pictures, a state's cells differ from
    // the intact ones, a replaced atlas changes every cell, a wrong size is refused, and an atlas of a winter
    // the 2003 variant never had brings that state in.
    "417:do=sides_open:europe/summer/e_house01_1," ++
    "418:expect=sides_missing:3," ++
    "419:do=sides_quick," ++
    "420:do=sides_model:{fix}/../bk-views/hand-models/e_house01_1.json," ++
    "421:do=sides_generate," ++
    "422:expect=sides_missing:0," ++
    "422:do=sides_look:1," ++
    "423:shot=bld_model," ++
    // Windows's renderer drew this cell with 2000+ side pixels; Linux's
    // lavapipe gives 1945 (frame 424's expect failed on CI 2026-11-07). The
    // measure only has to tell a drawn side from a missing one, so the floor
    // stays well under every renderer's count.
    "424:expect=shot_sides:bld_model/1500," ++
    "425:expect=shot_sides_apart:bld_model/1000," ++
    "426:do=sides_look:3," ++
    "427:shot=bld_model_state," ++
    "428:expect=shot_sides_changed:bld_model_state/bld_model/1000," ++
    "429:do=sides_look:1," ++
    "430:do=sides_refuse_atlas:{fix}/bld/side-import.png," ++
    "431:expect=sides_missing:0," ++
    "432:do=sides_atlas:{fix}/bld/model-atlas.png," ++
    "433:shot=bld_model_atlas," ++
    // 2000 asked more than Linux's renderer draws in a cell (see frame 424).
    "434:expect=shot_sides_changed:bld_model_atlas/bld_model/1000," ++
    "435:do=sides_look:1w," ++
    "436:expect=sides_missing:4," ++
    "437:do=sides_atlas:{fix}/bld/model-atlas.png," ++
    "438:expect=sides_missing:0," ++
    // Kit views in the Sides window (tools/blender/README.md): the building E_House01_1 of a scratch mod that
    // bk-views kit made beside this scratch folder (the step's own runs, as camera-turn-mod makes the mod), opened
    // as it lies. Measured on the shots: its four cells are drawn, four different pictures, and each differs
    // from the same cell of the turns bk-views side drew, which the kit views replaced, turn 0 included.
    "439:do=sides_folder:{dir}/../kit-views/turned/e_house01_1," ++
    "440:do=sides_look:1," ++
    "441:expect=sides_missing:0," ++
    "442:shot=bld_kit_before," ++
    "443:do=sides_folder:{dir}/../kit-views/mod/data/buildings/europe/summer/e_house01_1," ++
    "444:expect=sides_missing:0," ++
    "445:shot=bld_kit," ++
    "446:expect=shot_sides:bld_kit/1500," ++
    "447:expect=shot_sides_apart:bld_kit/1000," ++
    "448:expect=shot_sides_changed:bld_kit/bld_kit_before/1000,";

/// S11 Bridge: span marks, grid and the fire and smoke points.
const resource_auto_bdg =
    // S11 Bridge (BridgeFrm): a copy of the tracked fixture and its art opened, two locked tiles of the
    // active span part, the four span marks, a fire and a smoke point placed, all undone and redone, then
    // saved and exported. The shots are measured: the red bridge line and the locked tiles are 0xff0000,
    // the span-mark crosses 0x00ffff, the active fire point 0xff8000, the active smoke point 0xc0c0c0.
    "410:do=mod_dir:{mods}/reseditor_auto_s11," ++
    "411:do=copy:{fix}/bdg/1-begin-back.tga>{dir}/bdg/1-begin-back.tga," ++
    "411:do=copy:{fix}/bdg/1-begin-backs.tga>{dir}/bdg/1-begin-backs.tga," ++
    "411:do=copy:{fix}/bdg/1-begin-front.tga>{dir}/bdg/1-begin-front.tga," ++
    "411:do=copy:{fix}/bdg/1-begin-fronts.tga>{dir}/bdg/1-begin-fronts.tga," ++
    "411:do=copy:{fix}/bdg/1-begin-slab.tga>{dir}/bdg/1-begin-slab.tga," ++
    "411:do=copy:{fix}/bdg/1-begin-slabs.tga>{dir}/bdg/1-begin-slabs.tga," ++
    "411:do=copy:{fix}/bdg/1-center-back.tga>{dir}/bdg/1-center-back.tga," ++
    "411:do=copy:{fix}/bdg/1-center-backs.tga>{dir}/bdg/1-center-backs.tga," ++
    "411:do=copy:{fix}/bdg/1-center-front.tga>{dir}/bdg/1-center-front.tga," ++
    "411:do=copy:{fix}/bdg/1-center-fronts.tga>{dir}/bdg/1-center-fronts.tga," ++
    "411:do=copy:{fix}/bdg/1-center-slab.tga>{dir}/bdg/1-center-slab.tga," ++
    "411:do=copy:{fix}/bdg/1-center-slabs.tga>{dir}/bdg/1-center-slabs.tga," ++
    "411:do=copy:{fix}/bdg/1-end-back.tga>{dir}/bdg/1-end-back.tga," ++
    "411:do=copy:{fix}/bdg/1-end-backs.tga>{dir}/bdg/1-end-backs.tga," ++
    "411:do=copy:{fix}/bdg/1-end-front.tga>{dir}/bdg/1-end-front.tga," ++
    "411:do=copy:{fix}/bdg/1-end-fronts.tga>{dir}/bdg/1-end-fronts.tga," ++
    "411:do=copy:{fix}/bdg/1-end-slab.tga>{dir}/bdg/1-end-slab.tga," ++
    "411:do=copy:{fix}/bdg/1-end-slabs.tga>{dir}/bdg/1-end-slabs.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-back.tga>{dir}/bdg/2-begin-back.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-backs.tga>{dir}/bdg/2-begin-backs.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-front.tga>{dir}/bdg/2-begin-front.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-fronts.tga>{dir}/bdg/2-begin-fronts.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-slab.tga>{dir}/bdg/2-begin-slab.tga," ++
    "411:do=copy:{fix}/bdg/2-begin-slabs.tga>{dir}/bdg/2-begin-slabs.tga," ++
    "411:do=copy:{fix}/bdg/2-center-back.tga>{dir}/bdg/2-center-back.tga," ++
    "411:do=copy:{fix}/bdg/2-center-backs.tga>{dir}/bdg/2-center-backs.tga," ++
    "411:do=copy:{fix}/bdg/2-center-front.tga>{dir}/bdg/2-center-front.tga," ++
    "411:do=copy:{fix}/bdg/2-center-fronts.tga>{dir}/bdg/2-center-fronts.tga," ++
    "411:do=copy:{fix}/bdg/2-center-slab.tga>{dir}/bdg/2-center-slab.tga," ++
    "411:do=copy:{fix}/bdg/2-center-slabs.tga>{dir}/bdg/2-center-slabs.tga," ++
    "411:do=copy:{fix}/bdg/2-end-back.tga>{dir}/bdg/2-end-back.tga," ++
    "411:do=copy:{fix}/bdg/2-end-backs.tga>{dir}/bdg/2-end-backs.tga," ++
    "411:do=copy:{fix}/bdg/2-end-front.tga>{dir}/bdg/2-end-front.tga," ++
    "411:do=copy:{fix}/bdg/2-end-fronts.tga>{dir}/bdg/2-end-fronts.tga," ++
    "411:do=copy:{fix}/bdg/2-end-slab.tga>{dir}/bdg/2-end-slab.tga," ++
    "411:do=copy:{fix}/bdg/2-end-slabs.tga>{dir}/bdg/2-end-slabs.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-back.tga>{dir}/bdg/3-begin-back.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-backs.tga>{dir}/bdg/3-begin-backs.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-front.tga>{dir}/bdg/3-begin-front.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-fronts.tga>{dir}/bdg/3-begin-fronts.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-slab.tga>{dir}/bdg/3-begin-slab.tga," ++
    "411:do=copy:{fix}/bdg/3-begin-slabs.tga>{dir}/bdg/3-begin-slabs.tga," ++
    "411:do=copy:{fix}/bdg/3-center-back.tga>{dir}/bdg/3-center-back.tga," ++
    "411:do=copy:{fix}/bdg/3-center-backs.tga>{dir}/bdg/3-center-backs.tga," ++
    "411:do=copy:{fix}/bdg/3-center-front.tga>{dir}/bdg/3-center-front.tga," ++
    "411:do=copy:{fix}/bdg/3-center-fronts.tga>{dir}/bdg/3-center-fronts.tga," ++
    "411:do=copy:{fix}/bdg/3-center-slab.tga>{dir}/bdg/3-center-slab.tga," ++
    "411:do=copy:{fix}/bdg/3-center-slabs.tga>{dir}/bdg/3-center-slabs.tga," ++
    "411:do=copy:{fix}/bdg/3-end-back.tga>{dir}/bdg/3-end-back.tga," ++
    "411:do=copy:{fix}/bdg/3-end-backs.tga>{dir}/bdg/3-end-backs.tga," ++
    "411:do=copy:{fix}/bdg/3-end-front.tga>{dir}/bdg/3-end-front.tga," ++
    "411:do=copy:{fix}/bdg/3-end-fronts.tga>{dir}/bdg/3-end-fronts.tga," ++
    "411:do=copy:{fix}/bdg/3-end-slab.tga>{dir}/bdg/3-end-slab.tga," ++
    "411:do=copy:{fix}/bdg/3-end-slabs.tga>{dir}/bdg/3-end-slabs.tga," ++
    "411:do=copy:{fix}/bdg/art-16x16.tga>{dir}/bdg/art-16x16.tga," ++
    "411:do=copy:{fix}/bdg/project.bdg>{dir}/bdg/project.bdg," ++
    "412:open={dir}/bdg/project.bdg," ++
    "413:expect=kind:bdg," ++
    "413:expect=nodes_min:2," ++
    "414:expect=dirty:false," ++
    "416:shot=bdg_base," ++
    "417:expect=shot_colour:bdg_base/ff0000/max/300," ++
    "417:expect=shot_mark_cross:bdg_base/begin/min/24," ++
    "417:expect=shot_colour:bdg_base/ff8000/max/0," ++
    "417:expect=span_mark:begin=home," ++
    "417:expect=span_mark:front=home," ++
    "418:do=grid_cell:10/10/1," ++
    "418:do=grid_cell:11/10/1," ++
    "419:expect=grid_cell:10/10=1," ++
    "419:expect=dirty:true," ++
    "421:shot=bdg_tiles," ++
    "422:expect=shot_colour:bdg_tiles/ff0000/min/550," ++
    "423:do=span_mark:begin/17/17," ++
    "423:do=span_mark:end/20/17," ++
    "424:do=span_mark:front/18/19," ++
    "424:do=span_mark:back/18/15," ++
    "425:expect=span_mark:begin=moved," ++
    "425:expect=span_mark:end=moved," ++
    "425:expect=span_mark:front=moved," ++
    "425:expect=span_mark:back=moved," ++
    "427:shot=bdg_marks," ++
    "428:expect=shot_mark_cross:bdg_marks/begin/min/24," ++
    "428:expect=shot_mark_cross:bdg_marks/end/min/24," ++
    "428:expect=shot_mark_cross:bdg_marks/front/min/24," ++
    "428:expect=shot_mark_cross:bdg_marks/back/min/24," ++
    "428:expect=shot_mark_cross:bdg_base/end/max/0," ++
    "428:expect=shot_mark_cross:bdg_base/back/max/0," ++
    "429:do=point:fire/13/10," ++
    "430:expect=points:fire=2," ++
    "431:shot=bdg_fire," ++
    "432:expect=shot_colour:bdg_fire/ff8000/min/40," ++
    "433:do=point:smoke/12/13," ++
    "434:expect=points:smoke=2," ++
    "436:shot=bdg_points," ++
    "437:differ=bdg_fire/bdg_points@0.0001," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "440:do=undo," ++
    "442:expect=points:fire=1," ++
    "442:expect=points:smoke=1," ++
    "442:expect=grid_cell:10/10=0," ++
    "442:expect=span_mark:begin=home," ++
    "442:expect=span_mark:front=home," ++
    "442:expect=dirty:false," ++
    "444:shot=bdg_undone," ++
    "445:expect=shot_colour:bdg_undone/ff0000/max/300," ++
    "445:expect=shot_mark_cross:bdg_undone/begin/min/24," ++
    "445:expect=shot_colour:bdg_undone/ff8000/max/0," ++
    "445:differ=bdg_tiles/bdg_undone@0.01," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "446:do=redo," ++
    "450:expect=points:fire=2," ++
    "450:expect=points:smoke=2," ++
    "450:expect=grid_cell:11/10=1," ++
    "450:expect=span_mark:end=moved," ++
    "451:save," ++
    "452:expect=dirty:false," ++
    "453:do=export," ++
    "454:expect=exported," ++
    "455:expect=file:{mods}/reseditor_auto_s11/data/bridges/bdg/1.xml," ++
    "455:expect=file:{mods}/reseditor_auto_s11/data/bridges/bdg/1_c.dds," ++
    "457:shot=bdg_saved," ++
    "458:expect=shot_lit:bdg_saved,";

/// S12 Particle (with S13's source toggle and the Function window's pointer path).
const resource_auto_pcp =
    // S12 Particle (ParticleFrm) and Effect (EffectFrm): a copy of the tracked .pcp opened, its Opacity
    // curve edited in the Function window's editor (add, move, delete, Reset all, each undone and redone with
    // the keys read back through the bridge; the zoom steps), saved and exported, then Run, Stop and Camera
    // of the preview measured (the running frames differ, the stopped ones are equal, the horizontal camera
    // draws another frame) and the curve edited again. A shipped particle imports; the .eff imports not
    // (MFC has no reverse path); an .eff exports next to its source and its Run names the missing source.
    "480:do=mod_dir:{mods}/reseditor_auto12," ++
    "481:do=copy:{fix}/pcp/project.pcp>{dir}/particle-2key/project.pcp," ++
    "482:open={dir}/particle-2key/project.pcp," ++
    "483:expect=kind:pcp," ++
    "483:expect=nodes_min:5," ++
    "484:do=curve:Opacity," ++
    "484:expect=keys:1," ++
    "485:do=keyframe:add/0.5/200," ++
    "485:expect=keys:2," ++
    "485:expect=key:1=0.5/200," ++
    "485:expect=dirty:true," ++
    "486:do=keyframe:add/0.8/50," ++
    "486:expect=keys:3," ++
    "486:expect=key:2=0.8/50," ++
    "487:do=undo," ++
    "487:expect=keys:2," ++
    "488:do=redo," ++
    "488:expect=keys:3," ++
    "488:expect=key:2=0.8/50," ++
    "489:do=keyframe:move/1/0.4/120," ++
    "489:expect=keys:3," ++
    "489:expect=key:1=0.4/120," ++
    "490:do=undo," ++
    "490:expect=key:1=0.5/200," ++
    "491:do=redo," ++
    "491:expect=key:1=0.4/120," ++
    "492:do=keyframe:delete/2," ++
    "492:expect=keys:2," ++
    "493:do=undo," ++
    "493:expect=keys:3," ++
    "494:do=redo," ++
    "494:expect=keys:2," ++
    "495:do=keyframe:add/0.9/30," ++
    "495:expect=keys:3," ++
    "496:do=keyframe:reset," ++
    "496:expect=keys:1," ++
    "497:do=undo," ++
    "497:expect=keys:3," ++
    "498:do=redo," ++
    "498:expect=keys:1," ++
    "499:do=undo," ++
    "499:expect=keys:3," ++
    "500:do=keyframe:zoomy_out," ++
    "500:expect=zoom:29/20," ++
    "500:do=keyframe:zoomy_in," ++
    "500:expect=zoom:29/25," ++
    "500:do=keyframe:zoomy_in," ++
    "500:expect=zoom:29/50," ++
    "500:expect=keys:3," ++
    "500:expect=dirty:true," ++
    "501:save," ++
    "501:expect=dirty:false," ++
    "502:do=export," ++
    "502:expect=exported," ++
    "502:expect=file:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "503:shot=pcp_idle," ++
    "504:do=curve:Life," ++
    "504:do=keyframe:zoomx_in," ++
    "504:expect=zoom:29/25," ++
    "504:do=keyframe:zoomx_out," ++
    "504:do=keyframe:zoomx_out," ++
    "504:expect=zoom:29/25," ++
    "504:do=curve:Opacity," ++
    "505:do=particle_info," ++
    "505:expect=particle_info:present," ++
    // S13 T02: the Particle source toggle. The mode the bridge reads equals the flag each export writes, in
    // both directions, and undo and redo flip it back and forth; the project ends simple, as it began.
    "506:expect=source_mode:simple," ++
    "506:do=export," ++
    "506:expect=export_simple:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "507:do=source_mode:complex," ++
    "507:expect=source_mode:complex," ++
    "507:do=export," ++
    "507:expect=export_complex:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "508:do=undo," ++
    "508:expect=source_mode:simple," ++
    "508:do=export," ++
    "508:expect=export_simple:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "509:do=redo," ++
    "509:expect=source_mode:complex," ++
    "509:do=export," ++
    "509:expect=export_complex:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "509:do=source_mode:simple," ++
    "509:expect=source_mode:simple," ++
    "509:do=export," ++
    "509:expect=export_simple:{mods}/reseditor_auto12/data/effects/particles/particle-2key.xml," ++
    "510:do=preview_run," ++
    "512:do=pause:300," ++
    "512:shot=pcp_run_a," ++
    "513:do=pause:400," ++
    "513:shot=pcp_run_b," ++
    "513:differ=pcp_run_a/pcp_run_b@0.05," ++
    "514:do=preview_stop," ++
    "515:do=pause:100," ++
    "516:shot=pcp_stop_c," ++
    "517:do=pause:300," ++
    "517:shot=pcp_stop_d," ++
    "517:expect=shot_same:pcp_stop_c/pcp_stop_d," ++
    "517:expect=shot_lit:pcp_stop_d," ++
    "518:do=camera," ++
    "518:expect=camera:horizontal," ++
    "519:do=pause:100," ++
    "519:shot=pcp_cam_h," ++
    "519:differ=pcp_stop_d/pcp_cam_h@0.02," ++
    "520:do=camera," ++
    "520:expect=camera:default," ++
    "521:do=pause:100," ++
    "521:shot=pcp_cam_d," ++
    "521:differ=pcp_cam_h/pcp_cam_d@0.02," ++
    "522:do=keyframe:move/0/0/255," ++
    "522:expect=key:0=0/255," ++
    "523:do=preview_run," ++
    "524:do=pause:300," ++
    "524:shot=pcp_edit," ++
    "524:expect=shot_lit:pcp_edit," ++
    "524:differ=pcp_idle/pcp_edit@0.05," ++
    "525:do=preview_stop," ++
    // S13 T04: the same Opacity curve edited through the displayed Function window with real pointer and key
    // events (Ctrl+F opens it): a click on empty graph space adds a key, a drag over four frames moves it, a click
    // then the Delete key removes it. Each gesture reads the stored keys back through the bridge, then undoes and
    // redoes them; the widget's key handle is measured in the captured frame at its drawn place.
    "525:do=function_open," ++
    "525:expect=keys:3," ++
    "526:do=curve_click:0.6/150," ++
    "526:expect=keys:4," ++
    "527:shot=pcp_fn_add," ++
    "527:expect=shot_curve_handle:pcp_fn_add/2," ++
    "528:do=curve_drag:2/0.65/90," ++
    "528:expect=keys:4," ++
    "529:shot=pcp_fn_drag," ++
    "529:expect=shot_curve_handle:pcp_fn_drag/2," ++
    "530:do=curve_delete:2," ++
    "530:expect=keys:3," ++
    "531:shot=pcp_fn_delete," ++
    "531:expect=shot_lit:pcp_fn_delete," ++
    "532:do=function_close," ++
    "533:do=import_file:pcp/{data}/Effects/Particles/flame.xml," ++
    "534:expect=kind:pcp," ++
    "534:expect=nodes_min:5," ++
    "534:expect=untitled," ++
    "534:do=copy:{fix}/pcp/project.pcp>{dir}/imported/seed.pcp," ++
    "535:saveas={dir}/imported/project.pcp," ++
    "536:do=export," ++
    "536:expect=exported," ++
    "536:expect=file:{mods}/reseditor_auto12/data/effects/particles/imported.xml," ++
    "537:do=import_refused:eff/{data}/Effects/Particles/flame.xml,";

/// S12 Effect (with S13's whole-number position and the Direction dock).
const resource_auto_eff =
    "539:do=copy:{fix}/eff/project.eff>{dir}/eff-1/project.eff," ++
    "540:open={dir}/eff-1/project.eff," ++
    "541:expect=kind:eff," ++
    "541:expect=nodes_min:5," ++
    "542:do=export," ++
    "542:expect=exported," ++
    "543:do=preview_refused:particle-2key," ++
    // S13 T03: the Effect editor. A child's X position is a whole number: the edit reads back, is one undo
    // step and exports; the Direction dock's needle is view state (45 degrees on open, turned to 90 and back,
    // never dirty, never undone).
    "544:expect=effect_angle:0," ++
    "544:do=set_prop:X_position=120," ++
    "544:expect=prop:X_position=120," ++
    "544:expect=dirty:true," ++
    "544:do=effect_direction:90," ++
    "544:expect=effect_angle:90," ++
    "544:do=undo," ++
    "544:expect=prop:X_position=0," ++
    "544:expect=effect_angle:90," ++
    "544:do=redo," ++
    "544:expect=prop:X_position=120," ++
    "544:do=set_prop:X_position=7.9," ++
    "544:expect=prop:X_position=7," ++
    "544:do=effect_direction:0," ++
    "544:expect=effect_angle:0," ++
    "544:do=export," ++
    "544:expect=exported," ++
    "545:expect=file:{mods}/reseditor_auto12/data/effects/effects/eff-1.xml,";


/// S13 Terrain (.til, TileSetFrm): a copy of the tracked fixture opened, a tile added by the thumbnail
/// double-click and undone and redone with the item count asserted, the T08 terrains import, then the
/// export (tileset xml and its DDS atlas). The tileset has no preview (its GameWnd is hidden in MFC).
const resource_auto_til =
    "1:do=mod_dir:{mods}/reseditor_auto13_til," ++
    "2:do=copy:{fix}/til/project.til>{dir}/til/project.til," ++
    "2:do=copy:{fix}/til/art-16x16.tga>{dir}/til/art-16x16.tga," ++
    "3:open={dir}/til/project.til," ++
    "4:expect=kind:til," ++
    "4:expect=dirty:false," ++
    "4:expect=nodes_min:20," ++
    "5:do=tile_add:Added.tga," ++
    "6:expect=nodes:22," ++
    "6:expect=dirty:true," ++
    "7:do=undo," ++
    "8:expect=nodes:21," ++
    "9:do=redo," ++
    "10:expect=nodes:22," ++
    "11:do=copy:{fix}/til/import/terrains.xml>{dir}/til/import/terrains.xml," ++
    "11:do=copy:{fix}/til/import/terrains.tga>{dir}/til/import/terrains.tga," ++
    "12:do=tile_import:terrains/{dir}/til/import/terrains.xml," ++
    "13:expect=nodes:26," ++
    "13:expect=dirty:true," ++
    "14:do=export," ++
    "15:expect=exported," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/1.xml," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/1_c.dds," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/1_h.dds," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/1_l.dds," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/crosset.xml," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/terrain/sets/til/crosset_c.dds," ++
    "15:expect=file:{mods}/reseditor_auto13_til/data/mod.xml,";

/// S13 3D Road (.3rd, 3DRoadFrm): a property edit undone and redone, the preview on the maps\road3d terrain
/// (it shows without playing), the wireframe on and off with the frames measured, the export and the import
/// of a shipped road description (a single file).
const resource_auto_3rd =
    "1:do=mod_dir:{mods}/reseditor_auto13_3rd," ++
    "2:do=copy:{fix}/3rd/project.3rd>{dir}/3rd/project.3rd," ++
    "2:do=copy:{fix}/3rd/art-16x16.tga>{dir}/3rd/art-16x16.tga," ++
    "3:open={dir}/3rd/project.3rd," ++
    "4:expect=kind:3rd," ++
    "4:expect=dirty:false," ++
    "5:do=set_prop:Passability_coefficient=0.75," ++
    "6:expect=prop:Passability_coefficient=0.75," ++
    "6:expect=dirty:true," ++
    "7:do=undo," ++
    "8:do=redo," ++
    "9:expect=prop:Passability_coefficient=0.75," ++
    "10:do=export," ++
    "10:expect=exported," ++
    "11:do=preview_run," ++
    "13:do=pause:200," ++
    "14:shot=road_solid," ++
    "14:expect=shot_lit:road_solid," ++
    "15:do=wireframe:on," ++
    "16:do=pause:200," ++
    "17:shot=road_wire," ++
    "17:expect=shot_lit:road_wire," ++
    "17:differ=road_solid/road_wire@0.005," ++
    "18:do=wireframe:off," ++
    "19:do=pause:200," ++
    "20:shot=road_solid_again," ++
    "20:differ=road_wire/road_solid_again@0.005," ++
    "21:do=import_file:3rd/{data}/Terrain/sets/1/Roads3D/rail_road_grass.xml," ++
    "22:expect=kind:3rd," ++
    "22:saveas={dir}/3rd/imported.3rd," ++
    "23:do=export," ++
    "23:expect=exported,";

/// S13 3D River (.3rv, 3DRiverFrm): the preview on the maps\river3d terrain, Run twice a pause apart (the
/// water animates), Stop, the wireframe, the export and the import of a shipped river description.
/// The water is a low-contrast texture blended over the bottom, so its scroll moves a pixel by a few
/// levels only: on a GPU hardly any pixel passed the default 24-level tolerance (4 of 1024000), and
/// the run stood or fell by chance. The differ counts pixels that move by more than 4 levels instead
/// (about 5% of the frame on Direct3D 12, none while the preview is stopped).
const resource_auto_3rv =
    "1:do=mod_dir:{mods}/reseditor_auto13_3rv," ++
    "2:do=copy:{fix}/3rv/project.3rv>{dir}/3rv/project.3rv," ++
    "2:do=copy:{fix}/3rv/art-16x16.tga>{dir}/3rv/art-16x16.tga," ++
    "3:open={dir}/3rv/project.3rv," ++
    "4:expect=kind:3rv," ++
    "4:expect=dirty:false," ++
    "5:do=export," ++
    "5:expect=exported," ++
    "6:do=preview_run," ++
    "8:do=pause:200," ++
    "9:shot=river_a," ++
    "9:expect=shot_lit:river_a," ++
    "10:do=pause:1500," ++
    "11:shot=river_b," ++
    "11:differ=river_a/river_b@1/4," ++
    "12:do=preview_stop," ++
    "13:do=pause:100," ++
    "14:shot=river_c," ++
    "15:do=pause:300," ++
    "15:shot=river_d," ++
    "15:expect=shot_same:river_c/river_d," ++
    "16:do=wireframe:on," ++
    "17:do=pause:200," ++
    "18:shot=river_wire," ++
    "18:differ=river_d/river_wire@0.005," ++
    "19:do=wireframe:off," ++
    "20:do=import_file:3rv/{data}/Terrain/sets/1/Rivers/water.xml," ++
    "21:expect=kind:3rv," ++
    "22:saveas={dir}/3rv/imported.3rv," ++
    "23:do=export," ++
    "23:expect=exported,";

// The Mission, Chapter, Campaign and Medal image frames (S14): each opens a copy of its tracked fixture, shows the
// Image window, places or drags a cross with real pointer events, captures the frame and measures the cross's colour
// at the picture pixel by code (before, after, undone, redone), then saves and exports. mip starts with a map.tga
// and no map_h.dds, so selecting makes the minimap from the final map and the picture the window shows must be
// that map_h.dds, not the map.tga (D032, CMissionFrame).

const resource_auto_mip =
    "1:do=mod_dir:{dir}/mod," ++
    "2:do=copy:{fix}/mip/final-map/project.mip>{dir}/mip/project.mip," ++
    "2:do=copy:{fix}/mip/final-map/map.tga>{dir}/mip/map.tga," ++
    "2:do=copy:{fix}/mip/final-map/header.txt>{dir}/mip/header.txt," ++
    "2:do=copy:{fix}/mip/final-map/subheader.txt>{dir}/mip/subheader.txt," ++
    "2:do=copy:{fix}/mip/final-map/desc.txt>{dir}/mip/desc.txt," ++
    "2:do=copy:{fix}/mip/final-map/obj1h.txt>{dir}/mip/obj1h.txt," ++
    "2:do=copy:{fix}/mip/final-map/obj1t.txt>{dir}/mip/obj1t.txt," ++
    "2:do=copy:{fix}/mip/final-map/sub/obj2h.txt>{dir}/mip/sub/obj2h.txt," ++
    "2:do=copy:{fix}/mip/final-map/sub/obj2t.txt>{dir}/mip/sub/obj2t.txt," ++
    "3:open={dir}/mip/project.mip," ++
    "4:expect=kind:mip," ++
    "4:expect=dirty:false," ++
    "5:do=image_open," ++
    "6:do=image_select," ++
    "6:expect=file:{dir}/mip/map_h.dds," ++
    "7:shot=mip_a," ++
    "7:expect=shot_picture:mip_a," ++
    "7:expect=shot_minimap:mip_a," ++
    "7:expect=shot_marker:mip_a/200/150/off," ++
    "8:do=image_click:200/150," ++
    "9:shot=mip_b," ++
    "9:expect=shot_marker:mip_b/200/150/on," ++
    "9:expect=cross:200/150," ++
    "9:expect=dirty:true," ++
    "10:do=undo," ++
    "11:shot=mip_c," ++
    "11:expect=shot_marker:mip_c/200/150/off," ++
    "11:expect=cross:40/30," ++
    "12:do=redo," ++
    "13:shot=mip_d," ++
    "13:expect=shot_marker:mip_d/200/150/on," ++
    "13:expect=cross:200/150," ++
    "14:do=copy:{data}/Maps/road3d.xml>{dir}/mod/data/maps/road3d.xml," ++
    "15:save," ++
    "16:do=export," ++
    "16:expect=exported," ++
    "16:expect=file:{dir}/mod/data/maps/road3d.bzm," ++
    "16:expect=file:{dir}/mod/data/scenarios/mip/map_h.dds,";

const resource_auto_chc =
    "1:do=mod_dir:{mods}/reseditor_auto15_chc," ++
    "2:do=copy:{fix}/chc/project.chc>{dir}/chc/project.chc," ++
    "2:do=copy:{fix}/chc/header.txt>{dir}/chc/header.txt," ++
    "2:do=copy:{fix}/chc/subheader.txt>{dir}/chc/subheader.txt," ++
    "2:do=copy:{fix}/chc/desc.txt>{dir}/chc/desc.txt," ++
    "2:do=copy:{fix}/chc/map.tga>{dir}/chc/map.tga," ++
    "2:do=copy:{fix}/chc/script.lua>{dir}/chc/script.lua," ++
    "2:do=copy:{fix}/chc/context.xml>{dir}/chc/context.xml," ++
    "2:do=copy:{fix}/chc/art-16x16.tga>{dir}/chc/art-16x16.tga," ++
    "3:open={dir}/chc/project.chc," ++
    "4:expect=kind:chc," ++
    "4:expect=dirty:false," ++
    "5:do=image_open," ++
    "6:do=image_select," ++
    "7:shot=chc_a," ++
    "7:expect=shot_picture:chc_a," ++
    "7:expect=shot_marker:chc_a/10/6/off," ++
    "8:do=image_click:10/6," ++
    "9:shot=chc_b," ++
    "9:expect=shot_marker:chc_b/10/6/on," ++
    "9:expect=cross:10/6," ++
    "9:expect=dirty:true," ++
    "10:do=undo," ++
    "11:shot=chc_c," ++
    "11:expect=shot_marker:chc_c/10/6/off," ++
    "11:expect=cross:40/30," ++
    "12:do=redo," ++
    "13:shot=chc_d," ++
    "13:expect=shot_marker:chc_d/10/6/on," ++
    "13:expect=cross:10/6," ++
    "14:do=image_crosses:on," ++
    "15:do=image_drag_cross:5/3," ++
    "16:shot=chc_e," ++
    "16:expect=shot_marker:chc_e/15/9/on," ++
    "16:expect=shot_marker:chc_e/10/6/off," ++
    "16:expect=cross:15/9," ++
    "17:do=undo," ++
    "18:shot=chc_f," ++
    "18:expect=shot_marker:chc_f/15/9/off," ++
    "18:expect=shot_marker:chc_f/10/6/on," ++
    "18:expect=cross:10/6," ++
    "19:do=redo," ++
    "20:shot=chc_g," ++
    "20:expect=shot_marker:chc_g/15/9/on," ++
    "20:expect=cross:15/9," ++
    "21:save," ++
    "22:do=export," ++
    "22:expect=exported,";

const resource_auto_cgc =
    "1:do=mod_dir:{mods}/reseditor_auto16_cgc," ++
    "2:do=copy:{fix}/cgc/project.cgc>{dir}/cgc/project.cgc," ++
    "2:do=copy:{fix}/cgc/header.txt>{dir}/cgc/header.txt," ++
    "2:do=copy:{fix}/cgc/subheader.txt>{dir}/cgc/subheader.txt," ++
    "2:do=copy:{fix}/cgc/map.tga>{dir}/cgc/map.tga," ++
    "2:do=copy:{fix}/cgc/art-16x16.tga>{dir}/cgc/art-16x16.tga," ++
    "3:open={dir}/cgc/project.cgc," ++
    "4:expect=kind:cgc," ++
    "4:expect=dirty:false," ++
    "5:do=image_open," ++
    "6:do=image_select," ++
    "7:shot=cgc_a," ++
    "7:expect=shot_picture:cgc_a," ++
    "7:expect=shot_marker:cgc_a/10/6/off," ++
    "8:do=image_click:10/6," ++
    "9:shot=cgc_b," ++
    "9:expect=shot_marker:cgc_b/10/6/on," ++
    "9:expect=cross:10/6," ++
    "9:expect=dirty:true," ++
    "10:do=undo," ++
    "11:shot=cgc_c," ++
    "11:expect=shot_marker:cgc_c/10/6/off," ++
    "11:expect=cross:50/60," ++
    "12:do=redo," ++
    "13:shot=cgc_d," ++
    "13:expect=shot_marker:cgc_d/10/6/on," ++
    "13:expect=cross:10/6," ++
    "14:do=image_crosses:on," ++
    "15:do=image_drag_cross:5/3," ++
    "16:shot=cgc_e," ++
    "16:expect=shot_marker:cgc_e/15/9/on," ++
    "16:expect=shot_marker:cgc_e/10/6/off," ++
    "16:expect=cross:15/9," ++
    "17:do=undo," ++
    "18:shot=cgc_f," ++
    "18:expect=shot_marker:cgc_f/15/9/off," ++
    "18:expect=shot_marker:cgc_f/10/6/on," ++
    "18:expect=cross:10/6," ++
    "19:do=redo," ++
    "20:shot=cgc_g," ++
    "20:expect=shot_marker:cgc_g/15/9/on," ++
    "20:expect=cross:15/9," ++
    "21:save," ++
    "22:do=export," ++
    "22:expect=exported,";

const resource_auto_mdc =
    "1:do=mod_dir:{mods}/reseditor_auto17_mdc," ++
    "2:do=copy:{fix}/mdc/project.mdc>{dir}/mdc/project.mdc," ++
    "2:do=copy:{fix}/mdc/name.txt>{dir}/mdc/name.txt," ++
    "2:do=copy:{fix}/mdc/desc.txt>{dir}/mdc/desc.txt," ++
    "2:do=copy:{fix}/mdc/medal.tga>{dir}/mdc/medal.tga," ++
    "2:do=copy:{fix}/mdc/art-16x16.tga>{dir}/mdc/art-16x16.tga," ++
    "3:open={dir}/mdc/project.mdc," ++
    "4:expect=kind:mdc," ++
    "4:expect=dirty:false," ++
    "5:do=image_open," ++
    "7:shot=mdc_a," ++
    "7:expect=shot_picture:mdc_a," ++
    "8:do=export," ++
    "8:expect=exported,";


/// A module of MapEditor's, with everything its executables link. The union
/// of two recipes: the engine half is addEditorBridgeTest's (the same static
/// libraries, imports and CRT), the ImGui half the overlay spike's (the
/// editor_imgui module, the MSVC library paths).
fn mapEditorModule(
    b: *std.Build,
    root_source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    sdl_module: *std.Build.Module,
    editor_imgui_module: *std.Build.Module,
    core_module: *std.Build.Module,
    kit_module: *std.Build.Module,
    engine: MapEditorEngine,
) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path(root_source),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "sdl3", .module = sdl_module },
            .{ .name = "editor_imgui", .module = editor_imgui_module },
            .{ .name = "editor_core", .module = core_module },
            .{ .name = "editor_kit", .module = kit_module },
        },
    });
    // bridge.h, for c_bridge.zig's @cImport.
    module.addIncludePath(b.path("Sources/src/EditorBridge"));
    // The M2 test script (04-10): game_reads_m2.zig embeds it, so the scenario
    // needs no path to the source tree at run time.
    module.addAnonymousImport("m2_script_lua", .{ .root_source_file = b.path("tools/zig/fixtures/m2_script.lua") });
    linkEditorEngine(b, module, target, optimize, toolchain, engine);
    // main.zig, single_instance.zig and c_bridge.zig allocate through the one
    // BkMemory allocator; linkEditorEngine already linked the library.
    linkBkMemoryAllocator(b, module, true);
    return module;
}

/// What an editor executable links to host the engine, MapEditor's and
/// ResourceEditor's alike: the CRT the engine's statics want, the Windows
/// import libraries, the engine static libraries and SDL.
fn linkEditorEngine(
    b: *std.Build,
    module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    engine: MapEditorEngine,
) void {
    addMsvcIncludePaths(b, module, toolchain);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    // The engine's statics are built against the debug CRT in Debug, so the
    // executable links the one they want, as editor-bridge-test does; no
    // link_libc, which would have Zig bring a second CRT.
    linkEngineCxxRuntimeEngine(b, module, optimize);
    if (target.result.os.tag == .windows) {
        // addEditorBridgeTest's import list: the engine the game hosts.
        linkComSupport(module, optimize);
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        module.linkSystemLibrary("shlwapi", .{});
        module.linkSystemLibrary("advapi32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("gdi32", .{});
        module.linkSystemLibrary("shell32", .{});
        // ImGui's default IME hook (imgui.cpp Platform_SetImeDataFn_DefaultImpl).
        module.linkSystemLibrary("imm32", .{});
    }
    module.linkLibrary(engine.editor_bridge);
    module.linkLibrary(engine.map_file);
    module.linkLibrary(engine.main_lib);
    module.linkLibrary(engine.randommapgen);
    module.linkLibrary(engine.formats);
    module.linkLibrary(engine.misc);
    module.linkLibrary(engine.lualib);
    module.linkLibrary(engine.zlib);
    module.linkLibrary(engine.platform_runtime);
    linkSdlImport(module, target, engine.sdl_dynamic);
}

/// Entry, symbols and rpath of a MapEditor executable, the test included.
fn configureMapEditorExecutable(exe: *std.Build.Step.Compile, target: std.Build.ResolvedTarget, subsystem: std.zig.Subsystem) void {
    if (target.result.os.tag == .windows) {
        // MapEditor ships `.windows` (no console window on a normal
        // double-click); map-editor-engine-test stays `.console` (a CI/local
        // tool, never packaged - Sources/editor/app/crt.zig's
        // attachParentConsole is what keeps MapEditor's own automated modes
        // printing under `.windows`). Either way the entry stays the CRT's
        // own, below.
        exe.subsystem = subsystem;
        // The CRT's entry, so the CRT is initialised and the engine statics'
        // constructors run; the root exports the C main it calls (crt.zig).
        exe.entry = .{ .symbol_name = "mainCRTStartup" };
    }
    // Engine modules resolve RTTI and the coalesced host globals (the host's
    // g_pGlobalSingleton copy wins) from the executable, as they do from Game.
    if (target.result.os.tag == .macos or target.result.os.tag == .linux) exe.rdynamic = true;
    // Loader-relative: it runs from the installation, not the build cache.
    switch (target.result.os.tag) {
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }
}

fn addRandomMissionsTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
    sweep: []const u8,
    repeat: u32,
) void {
    addEngineHostedTool(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main_lib, lualib, zlib, platform_runtime, sdl_dynamic, sdl_include, stage_root, install_game_step, test_mode, "random-missions-test", "tools/zig/random_missions_test.cpp", "test-random-missions", "Generate every random mission a chapter can offer and open it in the engine", if (repeat > 1) &.{ sweep, b.fmt("repeat={d}", .{repeat}) } else &.{sweep});
}

// 05-08 (D-04/D-40.5): the Create Random Map determinism harness - the editor's own
// generation path, a fixed seed, the .bzm bytes compared. The data-only tier, like the
// random missions.
fn addRmgDeterminismTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
) void {
    addEngineHostedTool(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main_lib, lualib, zlib, platform_runtime, sdl_dynamic, sdl_include, stage_root, install_game_step, test_mode, "rmg-determinism-test", "tools/zig/rmg_determinism_test.cpp", "test-rmg-determinism", "Generate a random map twice from a fixed seed through the editor and compare the files byte for byte", &.{});
}

// 05-09 (D-07/D-40.4): the composer round trip - every shipped container and graph read
// through the editor's composer records, written back under a scratch name in a scratch
// user RMG root, read again and compared, the bytes of a second write the same. The
// data-only tier, like the random missions.
fn addComposerRoundtripTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
) void {
    addEngineHostedTool(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main_lib, lualib, zlib, platform_runtime, sdl_dynamic, sdl_include, stage_root, install_game_step, test_mode, "composer-roundtrip-test", "tools/zig/composer_roundtrip_test.cpp", "test-rmg-composer-roundtrip", "Read, write and re-read every shipped RMG container and graph through the composers' records and compare them and their bytes", &.{});
}

// M001 S01 T05: the ResourceEditor preview-scene spike - a GPU-hosted
// capture harness that proves BkEditorStart -> camera -> BkEditorCaptureFrame
// writes a usable TGA; the three per-kind captures (mesh / sprite / particle)
// and the runbook live beside the harness so S04 inherits a measured camera.
// Skips honestly where there is no GPU, like every other engine-hosted tier.
fn addPreviewSceneSpike(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
) void {
    addEngineHostedTool(b, target, optimize, toolchain, editor_bridge, map_file, formats, randommapgen, misc, main_lib, lualib, zlib, platform_runtime, sdl_dynamic, sdl_include, stage_root, install_game_step, test_mode, "preview-scene-spike", "tools/zig/preview_scene_spike.cpp", "preview-scene-spike", "ResourceEditor preview-scene spike: capture mesh/sprite/particle frames and measure non-black-non-magenta pixels (skips with exit 0 on a GPU-less runner)", &.{});
}

// Both engine-hosted C++ tools of the editor's data-only tier (the random missions and
// the Create Random Map determinism harness) are linked, staged and run the same way:
// beside Game in the installation, on the engine the editor bridge starts, writing only
// under zig-out/local-test. `tool` is the executable's name, `source` its one
// translation unit, `step_name` and `step_description` the build step, and
// `extra_args` what follows the installation and scratch arguments.
fn addEngineHostedTool(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    // install-game stages every shared library the engine needs - StreamIO,
    // StreamIOOptionsAbi, PlatformRuntime, SDL3 and the rest - so the run step
    // installs none of them itself. The map file tier has to; it runs from the
    // build cache and there is nothing staged for it.
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
    tool: []const u8,
    source: []const u8,
    step_name: []const u8,
    step_description: []const u8,
    extra_args: []const []const u8,
) void {
    // The recipe of gfxgpu-factory-test, which is the C++ executable this
    // repository already runs on Linux CI. See the note in addMapFileTest.
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Formats"));
    module.addIncludePath(b.path("Sources/src/RandomMapGen"));
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{
        .files = &.{source},
        .flags = cppflagsForOptimize(optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    // This executable hosts the same engine the game does, so on Windows it
    // needs the same imports the game executable links. Discovering them one
    // missing symbol at a time costs a CI round each: COM through _com_util and
    // _variant_t (Platform/LegacyVariant.h via Initialization.cpp) brought
    // VariantClear, _com_issue_error, CoCreateGuid and SysAllocString; the
    // version information in Misc brought GetFileVersionInfoSizeA,
    // GetFileVersionInfoA and VerQueryValueA. The list is addGame's, minus the
    // splash-screen resources, which a test has no window to show.
    if (target.result.os.tag == .windows) {
        linkComSupport(module, optimize);
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        module.linkSystemLibrary("shlwapi", .{});
        module.linkSystemLibrary("advapi32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("gdi32", .{});
        module.linkSystemLibrary("shell32", .{});
    }
    module.linkLibrary(editor_bridge);
    module.linkLibrary(map_file);
    module.linkLibrary(main_lib);
    module.linkLibrary(randommapgen);
    module.linkLibrary(formats);
    module.linkLibrary(misc);
    // Main brings Lua (the Script class) and zlib with it, the way addGame does.
    module.linkLibrary(lualib);
    module.linkLibrary(zlib);
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);

    const exe = b.addExecutable(.{ .name = tool, .root_module = module });
    auditBkMemoryImports(exe);
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    // Engine modules resolve RTTI and the host globals from the executable,
    // as they do from Game and MapEditor.
    if (target.result.os.tag == .linux) exe.rdynamic = true;
    // Loader-relative, because this binary runs from the installation and not
    // from the build cache its link-time rpath points at.
    switch (target.result.os.tag) {
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }

    // Staged beside Game rather than added to the shipped file list: every
    // engine module derives its roots from the running executable's location,
    // so this has to live in the installation it starts - but a test binary has
    // no business in a release layout or a package, so it is installed on its
    // own and stage.zig never hears about it.
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});

    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    // Run from the installation, and tell it so: cwd is what the engine's
    // relative data names resolve against.
    run.setCwd(b.path(stage_root));
    run.addArg(".");
    // Where the test may write. Shipped Data is read-only for every tier: a run
    // that is killed halfway must not leave a map behind in the installation.
    run.addArg(rootPath(b, "zig-out/local-test"));
    for (extra_args) |arg| run.addArg(arg);
    run.step.dependOn(install_exe);
    const step = b.step(step_name, step_description);
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

fn addSdlEventTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    platform_runtime: *std.Build.Step.Compile,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = false });
    // BkMemory and its operator new/delete first: SDLApplication.cpp routes SDL through bk_mem_*.
    linkEngineCxxRuntime(b, module, .debug);
    module.addIncludePath(sdl_include);
    module.addIncludePath(b.path("Sources/src"));
    module.addCSourceFiles(.{
        // SDLApplication forwards clipboard calls to System.cpp.
        .files = &.{ "Sources/src/Platform/SDLApplication.cpp", "Sources/src/Platform/System.cpp", "Sources/src/Platform/Debug.cpp", "Sources/src/PlatformABI/PlatformClient.cpp", "tools/zig/platform_event_test.cpp" },
        .flags = &.{"-std=c++17"},
    });
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
        },
        .linux => linkLinuxTestCxxRuntime(module, target),
        .macos => {
            // The CI runner links against the SDK (-Dsystem_framework_path and friends), which
            // has to be on the search path for objc and c++ to resolve.
            addMacosSysrootPaths(b, module, target);
            module.linkSystemLibrary("c++", .{});
            // SDLApplication::SetAppIcon, as in the game executable.
            module.linkSystemLibrary("objc", .{});
        },
        else => {},
    }
    const test_exe = b.addExecutable(.{ .name = "platform-event-test", .root_module = module });
    auditBkMemoryImports(test_exe);
    test_exe.subsystem = .console;
    if (target.result.os.tag == .windows) test_exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const test_run = b.addRunArtifact(test_exe);
    setLeakReportStrict(test_run);
    // A text event over the buffer is truncated on purpose and reported once through DebugWrite.
    captureStdErrForFailure(test_run);
    test_run.setCwd(b.path("."));
    test_run.step.dependOn(&platform_runtime.step);
    test_run.step.dependOn(&b.addInstallArtifact(platform_runtime, .{}).step);
    test_run.step.dependOn(&sdl_dynamic.step);
    test_run.step.dependOn(&b.addInstallArtifact(sdl_dynamic, .{}).step);
    test_run.step.dependOn(&b.addInstallArtifact(bk_memory_artifact.?, .{}).step);
    const sdl_runtime_dir = if (target.result.os.tag == .windows) "zig-out/bin" else "zig-out/lib";
    addPathDir(test_run, rootPath(b, sdl_runtime_dir));
    if (target.result.os.tag != .windows) test_run.setEnvironmentVariable("LD_LIBRARY_PATH", rootPath(b, "zig-out/lib"));
    const test_step = b.step("test-platform-events", "Run SDL event translation tests");
    test_step.dependOn(&test_exe.step);
    if (test_mode == .run) test_step.dependOn(&test_run.step);
}

// The portable ResourceModel library: the tree items, factory, project XML and
// variant. Every standalone ResourceModel test executable compiles this list, so
// a new item source is added here once.
const resource_model_sources = [_][]const u8{
    "Sources/src/ResourceModel/variant.cpp",
    "Sources/src/ResourceModel/tree_item.cpp",
    "Sources/src/ResourceModel/key_frame_tree_item.cpp",
    "Sources/src/ResourceModel/factory.cpp",
    "Sources/src/ResourceModel/future_blob.cpp",
    "Sources/src/ResourceModel/xml.cpp",
    "Sources/src/ResourceModel/project.cpp",
    "Sources/src/ResourceModel/mfc_value.cpp",
    "Sources/src/ResourceModel/editor_env.cpp",
    "Sources/src/ResourceModel/localization.cpp",
    "Sources/src/ResourceModel/localization_item.cpp",
    "Sources/src/ResourceModel/combos.cpp",
    "Sources/src/ResourceModel/items/stats_item.cpp",
    "Sources/src/ResourceModel/items/ai_tiles.cpp",
    "Sources/src/ResourceModel/items/weapon/weapon.cpp",
    "Sources/src/ResourceModel/items/mine/mine.cpp",
    "Sources/src/ResourceModel/items/trench/trench.cpp",
    "Sources/src/ResourceModel/items/squad/squad.cpp",
    "Sources/src/ResourceModel/items/sprite/sprite.cpp",
    "Sources/src/ResourceModel/items/infantry/infantry.cpp",
    "Sources/src/ResourceModel/items/mesh/mesh.cpp",
    "Sources/src/ResourceModel/items/object/object.cpp",
    "Sources/src/ResourceModel/items/fence/fence.cpp",
    "Sources/src/ResourceModel/items/building/building.cpp",
    "Sources/src/ResourceModel/items/bridge/bridge.cpp",
    "Sources/src/ResourceModel/items/particle/particle.cpp",
    "Sources/src/ResourceModel/items/effect/effect.cpp",
    "Sources/src/ResourceModel/items/tileset/tileset.cpp",
    "Sources/src/ResourceModel/items/road3d/road3d.cpp",
    "Sources/src/ResourceModel/items/river3d/river3d.cpp",
    "Sources/src/ResourceModel/items/mission/mission.cpp",
    "Sources/src/ResourceModel/items/chapter/chapter.cpp",
    "Sources/src/ResourceModel/items/campaign/campaign.cpp",
    "Sources/src/ResourceModel/items/medal/medal.cpp",
    "Sources/src/ResourceModel/items/gui/gui.cpp",
};

// Scaffold-shape smoke for Sources/src/ResourceModel/. Compiles the new
// portable library and the one-fixture round-trip harness as a standalone
// C++17 translation unit set (no engine, no MFC, no SDL). This is the T01
// verification surface - it proves the files compile standalone and the wpn
// fixture round-trips byte-identically. T06 adds the sweep over every repo
// fixture as test-resource-model.
fn addResourceModelScaffoldTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    const flags: []const []const u8 = if (target.result.os.tag == .windows)
        &(cppflags_debug.* ++ .{"-std=c++17"})
    else
        &.{"-std=c++17"};
    module.addCSourceFiles(.{
        .files = &(resource_model_sources ++ .{"tools/zig/resource_model_scaffold_test.cpp"}),
        .flags = flags,
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => {
            addMacosSysrootPaths(b, module, target);
            module.linkSystemLibrary("c++", .{});
        },
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "resource-model-scaffold-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    // Fixtures live at repo-root-relative paths; the test defaults to the wpn
    // fixture and the CI run step passes no args so that default lands.
    run.setCwd(b.path("."));
    // The fixture is a file input, not a step input; the test is cheap and
    // the sweep is where the fixture matrix lives (T06).
    run.has_side_effects = true;
    const step = b.step("resource-model-scaffold-test", "Load and save the wpn fixture through Sources/src/ResourceModel and prove the bytes round-trip");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

// S03 fidelity test (reopened slice, D-04/D-07): every port item class against
// the MFC inventory tools/zig/mfc_item_inventory.py generates from
// Sources/src/editor, load/save of every TestProjects and fixture project
// (byte-identical, content-equal, typed, edit reaches the file) and an
// insert of every item type. Known gaps are listed in
// tools/zig/fixtures/resource_editor/resource-model-xfail.txt; T02-T05 empty it.
fn addResourceModelFidelityTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    const flags: []const []const u8 = if (target.result.os.tag == .windows)
        &(cppflags_debug.* ++ .{"-std=c++17"})
    else
        &.{"-std=c++17"};
    module.addCSourceFiles(.{
        .files = &(resource_model_sources ++ .{"tools/zig/resource_model_test.cpp"}),
        .flags = flags,
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => {
            addMacosSysrootPaths(b, module, target);
            module.linkSystemLibrary("c++", .{});
        },
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "resource-model-fidelity-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    // The inventory, the xfail list and the projects are repo-root-relative;
    // the copies and fidelity.log go to zig-out/local-test/resource_model.
    run.setCwd(b.path("."));
    run.has_side_effects = true;
    const step = b.step("test-resource-model-fidelity", "Port item classes vs the generated MFC inventory, load/save of every TestProjects and fixture project, insert of every item type");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

// T04 test: reference, combo and localization lists of Sources/src/ResourceModel
// over tools/zig/fixtures/resource_editor/references_root.
fn addResourceModelReferencesTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    const flags: []const []const u8 = if (target.result.os.tag == .windows)
        &(cppflags_debug.* ++ .{"-std=c++17"})
    else
        &.{"-std=c++17"};
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/ResourceModel/references.cpp",
            "Sources/src/ResourceModel/combos.cpp",
            "Sources/src/ResourceModel/editor_env.cpp",
            "Sources/src/ResourceModel/localization.cpp",
            "tools/zig/resource_model_references_test.cpp",
        },
        .flags = flags,
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => {
            addMacosSysrootPaths(b, module, target);
            module.linkSystemLibrary("c++", .{});
        },
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "resource-model-references-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    // Fixtures live at repo-root-relative paths; the test defaults to the wpn
    // fixture and the CI run step passes no args so that default lands.
    run.setCwd(b.path("."));
    // The fixture is a file input, not a step input; the test is cheap and
    // the sweep is where the fixture matrix lives (T06).
    run.has_side_effects = true;
    const step = b.step("test-resource-model-references", "Enumerate every EReferenceType list, the AI-class and player-sides combos and the localization read over the tracked references_root fixture");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

// S09 T01: the AI-tile grid math of the Object, Fence, Building and Bridge editors,
// headless like the other test-resource-model members.
fn addResourceModelGridProjectionTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    test_mode: build_support.TestMode,
    toolchain: ToolchainIncludes,
) void {
    const module = b.createModule(.{ .target = target, .optimize = .debug });
    const flags: []const []const u8 = if (target.result.os.tag == .windows)
        &(cppflags_debug.* ++ .{"-std=c++17"})
    else
        &.{"-std=c++17"};
    module.addCSourceFiles(.{
        .files = &.{
            "Sources/src/ResourceModel/grid_projection.cpp",
            "Sources/src/ResourceModel/items/ai_tiles.cpp",
            "Sources/src/ResourceModel/mfc_value.cpp",
            "Sources/src/ResourceModel/variant.cpp",
            "Sources/src/ResourceModel/xml.cpp",
            "tools/zig/resource_grid_projection_test.cpp",
        },
        .flags = flags,
    });
    switch (target.result.os.tag) {
        .windows => {
            addMsvcIncludePaths(b, module, toolchain);
            addMsvcLibraryPaths(b, module, toolchain);
            linkMsvcRuntime(module, .debug);
        },
        .linux => module.linkSystemLibrary("stdc++", .{}),
        .macos => {
            addMacosSysrootPaths(b, module, target);
            module.linkSystemLibrary("c++", .{});
        },
        else => {},
    }
    const exe = b.addExecutable(.{ .name = "resource-grid-projection-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    run.has_side_effects = true;
    const step = b.step("test-resource-grid-projection", "S09 T01: GridProjection tile and screen math, tile-list and grid helpers and one-way line tiles, headless");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

// S03 T06 (D-11): the comparator over exported game data. Stats files are
// read by the engine's own StreamIO tree and each struct's operator&, so this
// is an engine-hosted executable like test-resource-bridge, but data-only: it
// loads StreamIO and nothing that needs a window or a GPU, so it never skips.
// It proves the comparator on the shipped Data (copied to zig-out/local-test),
// plants a one-ulp float, a dropped and an unknown field, and reports the
// golden comparison as pending until win-home has produced the goldens.
fn addResourceModelComparatorTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    toolchain: ToolchainIncludes,
    editor_bridge: *std.Build.Step.Compile,
    map_file: *std.Build.Step.Compile,
    formats: *std.Build.Step.Compile,
    randommapgen: *std.Build.Step.Compile,
    misc: *std.Build.Step.Compile,
    main_lib: *std.Build.Step.Compile,
    lualib: *std.Build.Step.Compile,
    zlib: *std.Build.Step.Compile,
    platform_runtime: *std.Build.Step.Compile,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
    stage_root: []const u8,
    install_game_step: *std.Build.Step,
    test_mode: build_support.TestMode,
) void {
    const module = b.createModule(.{ .target = target, .optimize = optimize });
    // Misc and zlib route their allocations through bk_mem_*, so the exe links
    // BkMemory and its operator new/delete like every engine-hosted tool.
    linkEngineCxxRuntimeEngine(b, module, optimize);
    addProjectIncludePaths(b, module);
    module.addIncludePath(b.path("Sources/src/Common"));
    module.addIncludePath(b.path("Sources/src/Main"));
    module.addIncludePath(b.path("Sources/src/Image"));
    module.addIncludePath(b.path("Sources/src/GFX"));
    // The Scene sources compiled in below take their StdAfx.h from Scene,
    // which names the StreamIO headers bare, as the Scene module's own build
    // resolves them.
    module.addIncludePath(b.path("Sources/src/StreamIO"));
    module.addIncludePath(sdl_include);
    module.addCSourceFiles(.{
        // The particle structs live in the Scene module, which a data-only
        // host does not load; their readers are compiled in instead. xml.cpp
        // comes with the EditorBridge archive. The DXT gate decodes with NDxt,
        // which lives in the Image module the host does not load either.
        .files = &.{
            "Sources/src/ResourceModel/comparator.cpp",
            "Sources/src/ResourceModel/dxt_gate.cpp",
            "Sources/src/Image/DxtCodec.cpp",
            "Sources/src/Scene/ParticleSourceData.cpp",
            "Sources/src/Scene/SmokinParticleSourceData.cpp",
            "Sources/src/Scene/Track.cpp",
            "tools/zig/resource_model_comparator_test.cpp",
            "Sources/src/ResourceModel/ui_screen_test.cpp",
        },
        .flags = cppflagsForOptimize(optimize),
    });
    addMsvcIncludePaths(b, module, toolchain);
    addLinuxCxxIncludePaths(b, module);
    addMsvcLibraryPaths(b, module, toolchain);
    addMacosSysrootPaths(b, module, target);
    if (target.result.os.tag == .windows) {
        linkComSupport(module, optimize);
        module.linkSystemLibrary("version", .{});
        module.linkSystemLibrary("winmm", .{});
        module.linkSystemLibrary("odbc32", .{});
        module.linkSystemLibrary("odbccp32", .{});
        module.linkSystemLibrary("shlwapi", .{});
        module.linkSystemLibrary("advapi32", .{});
        module.linkSystemLibrary("user32", .{});
        module.linkSystemLibrary("gdi32", .{});
        module.linkSystemLibrary("shell32", .{});
    }
    module.linkLibrary(editor_bridge);
    module.linkLibrary(map_file);
    module.linkLibrary(main_lib);
    module.linkLibrary(randommapgen);
    module.linkLibrary(formats);
    module.linkLibrary(misc);
    module.linkLibrary(lualib);
    module.linkLibrary(zlib);
    module.linkLibrary(platform_runtime);
    linkSdlImport(module, target, sdl_dynamic);

    const exe = b.addExecutable(.{ .name = "resource-model-comparator-test", .root_module = module });
    exe.subsystem = .console;
    if (target.result.os.tag == .windows) exe.entry = .{ .symbol_name = "mainCRTStartup" };
    // rdynamic and a loader-relative rpath, as for every executable that loads
    // engine modules (AGENTS.md).
    if (target.result.os.tag == .linux) exe.rdynamic = true;
    switch (target.result.os.tag) {
        .macos => exe.root_module.addRPathSpecial("@executable_path"),
        .linux => exe.root_module.addRPathSpecial("$ORIGIN"),
        else => {},
    }
    const install_exe = installBesideGame(b, exe, stage_root, install_game_step, .{});

    const run = b.addRunArtifact(exe);
    setLeakReportStrict(run);
    captureStdErrForFailure(run);
    run.setCwd(b.path(stage_root));
    run.addArg(".");
    run.addArg(rootPath(b, "zig-out/local-test"));
    // The tracked Data and fixtures, read in place and copied before any edit.
    run.addArg(rootPath(b, "Data"));
    run.addArg(rootPath(b, "tools/zig/fixtures/resource_editor"));
    run.has_side_effects = true;
    run.step.dependOn(install_exe);
    const step = b.step("test-resource-model-comparator", "D-11 comparator: shipped stats read by the engine's own readers equal themselves, planted float/dropped/unknown/byte/DXT changes fail, goldens reported pending");
    step.dependOn(&exe.step);
    if (test_mode == .run) step.dependOn(&run.step);
}

// The S03 aggregate: the slice's "test-resource-model is green" is this one
// invocation. The scaffold, references and fidelity tiers need no engine; the
// comparator (D-11) hosts the engine's StreamIO data-only, without a window
// or a GPU, so it runs wherever the engine builds.
fn addResourceModelAggregateStep(b: *std.Build) void {
    const step = b.step("test-resource-model", "Aggregate ResourceModel sweep: scaffold round trip, references/combos/localization lists, MFC fidelity, and the D-11 comparator over exported game data");
    const scaffold = &(b.top_level_steps.get("resource-model-scaffold-test") orelse @panic("resource-model-scaffold-test is defined by addResourceModelScaffoldTest")).step;
    const references = &(b.top_level_steps.get("test-resource-model-references") orelse @panic("test-resource-model-references is defined by addResourceModelReferencesTest")).step;
    const comparator = &(b.top_level_steps.get("test-resource-model-comparator") orelse @panic("test-resource-model-comparator is defined by addResourceModelComparatorTest")).step;
    const fidelity = &(b.top_level_steps.get("test-resource-model-fidelity") orelse @panic("test-resource-model-fidelity is defined by addResourceModelFidelityTest")).step;
    step.dependOn(&(b.top_level_steps.get("audit-windows-minmax") orelse @panic("audit-windows-minmax is defined in build()")).step);
    step.dependOn(scaffold);
    step.dependOn(references);
    step.dependOn(&(b.top_level_steps.get("test-resource-grid-projection") orelse @panic("test-resource-grid-projection is defined by addResourceModelGridProjectionTest")).step);
    step.dependOn(comparator);
    step.dependOn(fidelity);
}

// S03 T06 top-level aggregate: the S16 full-sweep gate pulls this in. Every
// resource-side tier that needs no window or GPU: the ResourceModel sweep (its
// comparator hosts the engine data-only), the
// project-XML round trip, the DXT tolerance measurement and the fixture
// generator's own tests. The engine-hosted resource tiers (test-resource-bridge,
// preview-scene-spike) stay separate steps, like the Map Editor's.
fn addResourcesAllAggregateStep(b: *std.Build) void {
    const step = b.step("test-resources-all", "Aggregate every resource-side tier that needs no window or GPU: test-resource-model, test-resource-xml-roundtrip, test-dxt-tolerance and test-resource-editor-fixtures");
    for ([_][]const u8{ "test-resource-model", "test-resource-xml-roundtrip", "test-dxt-tolerance", "test-resource-editor-fixtures" }) |name| {
        const member = b.top_level_steps.get(name) orelse std.debug.panic("{s} must be registered before test-resources-all", .{name});
        step.dependOn(&member.step);
    }
}

fn linkSdlRuntime(
    module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    sdl_dynamic: *std.Build.Step.Compile,
    sdl_include: std.Build.LazyPath,
) void {
    module.addIncludePath(sdl_include);
    linkSdlImport(module, target, sdl_dynamic);
}

fn linkSdlImport(
    module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    sdl_dynamic: *std.Build.Step.Compile,
) void {
    switch (target.result.os.tag) {
        .windows => module.addObjectFile(sdl_dynamic.getEmittedImplib()),
        else => module.linkLibrary(sdl_dynamic),
    }
}

// The winter ("w") and Africa ("a") unit textures Data lacks, derived from the
// summer ones by tools/zig/season_textures.zig. A build output, not a source:
// generated into the cache (one stored .pak of 1428 files, ~70 MB, about 2 s;
// one file rather than 1428 because the package's zip has little of its
// 65,535-entry limit left), staged beside Data as SeasonData by stage-game and
// mounted over Data by the engine (Sources/src/StreamIO/SeasonData.h). Nothing
// is written into Data, which -Dcopy-data=false stages as a link into this
// repository.
fn addSeasonData(b: *std.Build, tool: *std.Build.Step.Compile) std.Build.LazyPath {
    const run = b.addRunArtifact(tool);
    setLeakReportStrict(run);
    run.setName("generate SeasonData");
    run.addDirectoryArg(b.path("Data"));
    run.addArg("--out");
    const out = run.addOutputDirectoryArg("SeasonData");
    run.addArgs(&.{ "--pak", "SeasonTextures.pak" });
    // A directory argument is hashed by its path only, so what the tool reads
    // goes into the cache key explicitly, and the output is regenerated
    // exactly when that changes.
    const inputs = seasonDataInputs(b) catch |err| std.debug.panic("SeasonData inputs: {s}", .{@errorName(err)});
    for (inputs.sources) |source| run.addFileInput(b.path(source));
    run.addFileInput(b.addWriteFiles().add("season-data-inputs.txt", inputs.listing));
    return out;
}

const SeasonDataInputs = struct {
    /// The summer textures, whose bytes decide the generated files'.
    sources: []const []const u8,
    /// Every mesh and season texture name the plan looks at, one per line: a
    /// folder that gains a hand-painted 1w, or a new unit, changes it.
    listing: []const u8,
};

// Found at configure time, the way shaderSourceFiles finds the shaders:
// walking Data/Units takes a few milliseconds.
fn seasonDataInputs(b: *std.Build) !SeasonDataInputs {
    const io = b.graph.io;
    // Declared before the existence check, so a sparse checkout that later gains Data/Units
    // reruns the configuration. Declaring a missing directory fails the configuration, so the
    // nearest existing parent stands in for it: Data, or the build root when the checkout has no
    // Data at all (the MinGW job's). The declaration is not recursive, so Data/Units and every
    // walked subdirectory are declared too once they exist.
    const has_data = if (b.root.root_dir.handle.access(io, "Data", .{})) true else |_| false;
    b.dependOnDirectoryContents(b.path(if (has_data) "Data" else "."));
    var dir = b.root.root_dir.handle.openDir(io, "Data/Units", .{ .iterate = true }) catch |err| switch (err) {
        // CI's sparse checkouts for the jobs that never stage the game (the
        // Linux, MinGW and Intel macOS ones) leave out Data/Units. Staging
        // without it fails in the generation step itself, which reads it.
        error.FileNotFound => return .{ .sources = &.{}, .listing = "" },
        else => return err,
    };
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path("Data/Units"));
    var walker = try dir.walk(b.allocator);
    defer walker.deinit();
    var names: std.ArrayList([]const u8) = .empty;
    var sources: std.ArrayList([]const u8) = .empty;
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            b.dependOnDirectoryContents(b.path(b.fmt("Data/Units/{s}", .{entry.path})));
            continue;
        }
        if (entry.kind != .file) continue;
        const lower = try std.ascii.allocLowerString(b.allocator, entry.basename);
        if (!season_textures_plan.isPlanName(lower)) continue;
        // Forward slashes, so the listing is the same on every host.
        const relative = try std.mem.replaceOwned(u8, b.allocator, entry.path, "\\", "/");
        const path = b.fmt("Data/Units/{s}", .{relative});
        try names.append(b.allocator, path);
        if (season_textures_plan.isSummerSource(lower)) try sources.append(b.allocator, path);
    }
    const Sort = struct {
        fn less(_: void, left: []const u8, right: []const u8) bool {
            return std.mem.order(u8, left, right) == .lt;
        }
    };
    // The walk's order is the filesystem's; the key must not be.
    std.mem.sort([]const u8, names.items, {}, Sort.less);
    std.mem.sort([]const u8, sources.items, {}, Sort.less);
    return .{ .sources = sources.items, .listing = try std.mem.join(b.allocator, "\n", names.items) };
}

// Every file the shader driver reads: the manifest plus the .hlsl sources beside
// it, including the shared headers the entry points include.
fn shaderSourceFiles(b: *std.Build) ![]const []const u8 {
    const directory = "Sources/src/GFXGPU/shaders";
    var sources: std.ArrayList([]const u8) = .empty;
    try sources.append(b.allocator, b.fmt("{s}/manifest.json", .{directory}));
    // A new shader changes this listing, so the configure cache must notice it.
    b.dependOnDirectoryContents(b.path(directory));
    var dir = try b.root.root_dir.handle.openDir(b.graph.io, directory, .{ .iterate = true });
    defer dir.close(b.graph.io);
    var iterator = dir.iterate();
    while (try iterator.next(b.graph.io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".hlsl")) continue;
        try sources.append(b.allocator, b.fmt("{s}/{s}", .{ directory, entry.name }));
    }
    return sources.items;
}

fn linkMsvcRuntime(module: *std.Build.Module, optimize: std.builtin.OptimizeMode) void {
    if (module.resolved_target) |module_target| linkCxxRuntime(module, module_target);
    if (!build_target_msvc) {
        // A Windows module that is not MSVC is MinGW, and Zig supplies both the
        // CRT and the C++ standard library for it. Call sites lean on this helper
        // for a module to compile at all, so returning bare here left them
        // without even <stdio.h>. Non-Windows modules keep their previous
        // behaviour of being configured by their own call sites.
        if (module.resolved_target) |module_target| {
            if (module_target.result.os.tag == .windows) {
                module.link_libc = true;
                module.link_libcpp = true;
            }
        }
        return;
    }
    if (module.resolved_target.?.result.os.tag != .windows) {
        module.link_libc = true;
        return;
    }
    switch (optimize) {
        .debug => {
            module.linkSystemLibrary("ucrtd", .{});
            module.linkSystemLibrary("msvcrtd", .{});
            module.linkSystemLibrary("msvcprtd", .{});
            module.linkSystemLibrary("vcruntimed", .{});
        },
        .safe, .fast, .small => {
            module.linkSystemLibrary("ucrt", .{});
            module.linkSystemLibrary("msvcrt", .{});
            module.linkSystemLibrary("msvcprt", .{});
            module.linkSystemLibrary("vcruntime", .{});
        },
    }
    module.linkSystemLibrary("oldnames", .{});
    module.linkSystemLibrary("kernel32", .{});
    module.linkSystemLibrary("ntdll", .{});
}

fn linkComSupport(module: *std.Build.Module, optimize: std.builtin.OptimizeMode) void {
    switch (optimize) {
        .debug => module.linkSystemLibrary("comsuppwd", .{}),
        .safe, .fast, .small => module.linkSystemLibrary("comsuppw", .{}),
    }
    module.linkSystemLibrary("oleaut32", .{});
    module.linkSystemLibrary("ole32", .{});
    module.linkSystemLibrary("uuid", .{});
}

/// The GUI screen (.gui): MainMenu opened as a project, exported and shown by the Game as the baseline; a
/// template dragged onto the canvas, moved, resized, a shipped label moved and the two aligned, each by pointer
/// events, undone to the placed state and redone, saved and reopened, exported and shown by the Game again. The two
/// Game frames must differ at the moved label's old and new rect and at the placed button, and nowhere else.
const resource_auto_gui =
    "1:do=mod_dir:{mods}/reseditor_auto_gui," ++
    "1:do=game_shot_clear," ++
    "2:do=copy:{data}/UI/MainMenu.xml>{dir}/gui/MainMenu.gui," ++
    "3:open={dir}/gui/MainMenu.gui," ++
    "4:expect=kind:gui," ++
    "4:expect=dirty:false," ++
    "5:do=gui_open," ++
    "5:do=gui_snapshot:start," ++
    "6:do=export," ++
    "6:expect=exported," ++
    "6:expect=file:{mods}/reseditor_auto_gui/data/ui/MainMenu.xml," ++
    "7:do=run_game," ++
    "8:waitgame=240," ++
    "9:expect=game_log_clean," ++
    "9:do=game_shot:base," ++
    "10:do=gui_place:Buttons/Button00/700/640," ++
    "11:expect=gui_rect:primary/700/640/771/733/3," ++
    "11:expect=dirty:true," ++
    "11:do=gui_snapshot:placed," ++
    "11:shot=gui_a," ++
    "12:do=gui_drag:20/-10," ++
    "13:expect=gui_rect:primary/720/630/791/723/3," ++
    "13:shot=gui_b," ++
    "13:differ=gui_a/gui_b@0.01," ++
    "14:do=gui_resize:right_bottom/30/20," ++
    "15:expect=gui_rect:primary/720/630/821/743/3," ++
    "16:do=gui_pick:el21000," ++
    "17:do=gui_mark:old=el21000," ++
    "18:do=gui_drag:300/0," ++
    "19:do=gui_mark:new=el21000," ++
    "20:do=gui_pick:last/add," ++
    "21:do=gui_align:left," ++
    "22:expect=gui_rect:last/310/630/411/743/3," ++
    "22:do=gui_mark:placed=last," ++
    "22:do=gui_snapshot:final," ++
    "22:expect=gui_same:placed=differs," ++
    "23:do=undo," ++
    "24:do=undo," ++
    "25:do=undo," ++
    "26:do=undo," ++
    "27:expect=gui_same:placed=same," ++
    "27:expect=gui_same:final=differs," ++
    "28:do=redo," ++
    "29:do=redo," ++
    "30:do=redo," ++
    "31:do=redo," ++
    "32:expect=gui_same:final=same," ++
    "33:save," ++
    "34:expect=dirty:false," ++
    "34:do=close," ++
    "35:open={dir}/gui/MainMenu.gui," ++
    "36:do=gui_open," ++
    "36:expect=gui_same:final=same," ++
    "37:do=export," ++
    "37:expect=exported," ++
    "38:do=run_game," ++
    "39:waitgame=240," ++
    "40:expect=game_log_clean," ++
    "40:do=game_shot:edited," ++
    "41:expect=game_frames:base/edited/old/new/placed,";
