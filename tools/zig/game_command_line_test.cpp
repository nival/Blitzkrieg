#include "../../Sources/src/Game/GameMain.h"

#include <cstdio>

#define CHECK(condition) \
	do { \
		if ( !(condition) ) { \
			std::fprintf( stderr, "game command-line check failed: %s\\n", #condition ); \
			return 1; \
		} \
	} while ( false )

static NPlatform::Arguments Args(const char *const *argv, int argc)
{
	return NPlatform::Arguments{ argc, argv };
}

int main()
{
	{
		const char *argv[] = { "Game", "-fullscreen", "-freq144", "-mp", "-cycled", "-fps60", "-autosave30", "-x64-startup-smoke" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 8 ) );
		CHECK( options.fullscreenMode == NGame::EFullscreenMode::fullscreen );
		CHECK( options.frequency == 144 && options.multiplayer && options.cycledLaunch );
		CHECK( options.guaranteeFps == 60 && options.autoSavePeriod == 30 && options.startupSmoke );
	}
	{
		const char *argv[] = { "Game", "-startup-smoke", "-windowed" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 3 ) );
		CHECK( options.startupSmoke && !options.parseError );
	}
	{
		const char *argv[] = { "Game", "\"maps/My Map.xml\"", "-reference-scene", "capture.rgba", "-reference-resolution", "1280", "720", "-mod=\"My Mod\"", "-movie\"Movies\"", "-password\"secret value\"" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 10 ) );
		CHECK( options.mapName == "maps/My Map.xml" );
		CHECK( options.referenceScene && options.referenceScenePath == "capture.rgba" );
		CHECK( options.referenceWidth == 1280 && options.referenceHeight == 720 );
		CHECK( options.modName == "My Mod" && options.movieDirectory == "Movies" );
		CHECK( options.passwordRequired && options.password == "secret value" );
	}
	{
		const char *argv[] = { "Game", "-connect127.0.0.1", "-host", "-namePlayer", "-roomLobby", "-datadirC:\\Data", "-unknown" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 7 ) );
		CHECK( options.connectAddress == "127.0.0.1" && options.hostPort == -1 );
		CHECK( options.playerName == "Player" && options.roomName == "Lobby" );
		CHECK( options.dataDirectory == "C:\\Data" && options.unknownArguments.size() == 1 );
	}
	{
		const char *argv[] = { "Game", nullptr, "", "   ", "\"\"", "\"  \"", "\"maps/My Map.xml\"" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 7 ) );
		CHECK( options.mapName == "maps/My Map.xml" );
		CHECK( options.unknownArguments.empty() );
	}
	{
		const char *argv[] = { "Game", u8"\"maps/世界 Map.xml\"" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 2 ) );
		CHECK( options.mapName == u8"maps/世界 Map.xml" );
	}
	{
		const char *argv[] = { "Game", "-renderer=sdl_gpu", "-fullscreen", "-datadir\"C:\\Game Data\"", "-help" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 5 ) );
		CHECK( options.fullscreenMode == NGame::EFullscreenMode::fullscreen );
		CHECK( options.dataDirectory == "C:\\Game Data" );
		CHECK( options.renderer == "sdl_gpu" && options.showHelp && !options.parseError );
		CHECK( NGame::CommandLineExitCode( options ) == 0 );
	}
	{
		const char *argv[] = { "Game", "-renderer=unsupported", "-error" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 3 ) );
		CHECK( options.parseError );
		CHECK( options.unknownArguments.size() == 1 && options.unknownArguments[0] == "-error" );
		CHECK( NGame::CommandLineExitCode( options ) == 2 );
	}
	{
		const char *argv[] = { "Game", "-mod=AchtungPanzer2", "-mode=1024x768" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 3 ) );
		CHECK( options.modName == "AchtungPanzer2" && options.mode == "1024x768x32" && !options.parseError );
	}
	{
		const char *argv[] = { "Game", "-mod=None" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 2 ) );
		CHECK( options.modName == "None" && !options.parseError );
	}
	{
		// The old spelling, and -mod with no name, are refused rather than read.
		const char *old[] = { "Game", "-modAchtungPanzer2" };
		const NGame::CommandLineOptions oldOptions = NGame::ParseCommandLine( Args( old, 2 ) );
		CHECK( oldOptions.parseError && oldOptions.modInvalid && oldOptions.modName.empty() );
		CHECK( oldOptions.modError == "-modAchtungPanzer2" && NGame::CommandLineExitCode( oldOptions ) == 2 );
		const char *bare[] = { "Game", "-mod=" };
		const NGame::CommandLineOptions bareOptions = NGame::ParseCommandLine( Args( bare, 2 ) );
		CHECK( bareOptions.parseError && bareOptions.modInvalid );
	}
	{
		const char *argv[] = { "Game" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 1 ) );
		CHECK( options.mapName.empty() && options.saveFile.empty() );
		CHECK( options.screenWidth == 1024 && options.screenHeight == 768 );
		CHECK( !options.editorTest );
	}
	{
		const char *argv[] = { "Game", "-editor-test", "-profile=MapEditorTest", "-mod=None", "-windowed", "mapeditor_test.bzm" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 6 ) );
		CHECK( options.editorTest && !options.parseError );
		CHECK( options.modName == "None" );
		CHECK( options.mapName == "mapeditor_test.bzm" );
		CHECK( options.fullscreenMode == NGame::EFullscreenMode::windowed );
	}
	{
		// -remastered=on / off for the session, plain -remastered on, the last
		// one given wins, nothing without the switch; any other value is
		// refused rather than read as off.
		const char *on[] = { "Game", "-remastered=on", "-mod=remastered_views", "kit_views_01.xml" };
		const NGame::CommandLineOptions onOptions = NGame::ParseCommandLine( Args( on, 4 ) );
		CHECK( onOptions.remastered == 1 && !onOptions.parseError );
		CHECK( onOptions.modName == "remastered_views" && onOptions.mapName == "kit_views_01.xml" );
		const char *off[] = { "Game", "-remastered", "-Remastered=OFF" };
		const NGame::CommandLineOptions offOptions = NGame::ParseCommandLine( Args( off, 3 ) );
		CHECK( offOptions.remastered == 0 && !offOptions.parseError );
		const char *plain[] = { "Game", "-remastered=off", "-remastered" };
		const NGame::CommandLineOptions plainOptions = NGame::ParseCommandLine( Args( plain, 3 ) );
		CHECK( plainOptions.remastered == 1 && !plainOptions.parseError );
		const char *none[] = { "Game", "-windowed" };
		CHECK( NGame::ParseCommandLine( Args( none, 2 ) ).remastered == -1 );
		const char *bad[] = { "Game", "-remastered=maybe" };
		const NGame::CommandLineOptions badOptions = NGame::ParseCommandLine( Args( bad, 2 ) );
		CHECK( badOptions.parseError && badOptions.remasteredInvalid && badOptions.remastered == -1 );
		CHECK( badOptions.remasteredError == "-remastered=maybe" && NGame::CommandLineExitCode( badOptions ) == 2 );
		const char *empty[] = { "Game", "-remastered=" };
		CHECK( NGame::ParseCommandLine( Args( empty, 2 ) ).remasteredInvalid );
		const char *glued[] = { "Game", "-remasteredon" };
		const NGame::CommandLineOptions gluedOptions = NGame::ParseCommandLine( Args( glued, 2 ) );
		CHECK( gluedOptions.parseError && gluedOptions.remastered == -1 && gluedOptions.unknownArguments.size() == 1 );
	}
	{
		const char *argv[] = { "Game", "-editor-testx" };
		const NGame::CommandLineOptions options = NGame::ParseCommandLine( Args( argv, 2 ) );
		CHECK( options.parseError );
		CHECK( options.unknownArguments.size() == 1 && options.unknownArguments[0] == "-editor-testx" );
	}
	return 0;
}
