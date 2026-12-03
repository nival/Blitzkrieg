#ifndef BLITZKRIEG_GAME_MAIN_H
#define BLITZKRIEG_GAME_MAIN_H

#include <string>
#include <vector>

namespace NPlatform
{
struct Arguments
{
	int argc;
	const char *const *argv;
};
}

namespace NGame
{
enum class EFullscreenMode
{
	windowed,
	fullscreen,
};

struct CommandLineOptions
{
	int screenWidth = 1024;
	int screenHeight = 768;
	int screenBpp = 16;
	int stencilBpp = 0;
	int frequency = 0;
	EFullscreenMode fullscreenMode = EFullscreenMode::windowed;
	// Which display the game window lands on: either a 1-based ordinal
	// (-monitor1 = primary, -monitor2 = second, matching the options screen's
	// "Monitor2" naming) or part of the display's name, because the index order
	// changes as monitors are plugged in.
	std::string monitor;
	// -mode=WxH / -mode=WxHxBPP / -mode=auto: the resolution, normalized the
	// same way the GFX.Mode option stores it. Empty when not given.
	std::string mode;
	// Set instead of `mode` (and parseError also set) when -mode's value
	// doesn't parse as WxH / WxHxBPP / auto, or has a nonpositive dimension,
	// or is missing entirely. modeError holds the raw offending text (empty
	// when the value itself was empty, e.g. "-mode" or "-mode=") - check
	// modeInvalid, not modeError.empty(), to tell "no -mode error" from
	// "-mode was given an empty value".
	bool modeInvalid = false;
	std::string modeError;
	// Set (with parseError) for a -mod that is not -mod=<folder>: the old
	// -mod<folder> spelling, or -mod with nothing after it. modError holds
	// the argument as given.
	bool modInvalid = false;
	std::string modError;
	// -remastered=on / -remastered=off (plain -remastered is on): the
	// Remastered gameplay option for this session, whatever the profile's
	// option says; -1 without the switch. Any other value sets
	// remasteredInvalid (with parseError), remasteredError the argument as
	// given.
	int remastered = -1;
	bool remasteredInvalid = false;
	std::string remasteredError;
	bool useDxt = false;
	bool multiplayer = false;
	bool cycledLaunch = false;
	int guaranteeFps = -1;
	int autoSavePeriod = 0;
	std::string movieDirectory;
	std::string connectAddress;
	int hostPort = 0;
	bool passwordRequired = false;
	bool startupSmoke = false;
	bool referenceScene = false;
	std::string referenceScenePath;
	int referenceWidth = 0;
	int referenceHeight = 0;
	std::string password;
	std::string mapName;
	std::string bindName = "bind.cfg";
	std::string saveFile;
	std::string modName;								// -mod=<folder>, or "None" for the standard game
	std::string dataDirectory;
	std::string saveHistoryFile;
	std::string loadHistoryFile;
	std::string playerName;
	std::string roomName;
	bool showScriptErrors = false;
	bool cheats = false;
	bool oneSave = false;
	bool showHelp = false;
	bool parseError = false;
	// -editor-test: launched by the Map Editor's Test in game. Session-only
	// profile (never remembers active.cfg, never migrates legacy saves),
	// forces windowed even if a later -fullscreen argument or the profile's
	// own setting says otherwise, and disables cloud sync and the
	// first-visit help screen for the run.
	bool editorTest = false;
	std::string renderer = "sdl_gpu";
	std::vector<std::string> unknownArguments;
};

CommandLineOptions ParseCommandLine(const NPlatform::Arguments &arguments);
int CommandLineExitCode(const CommandLineOptions &options);
// Prints usage (on -help) or an error naming the bad argument followed by
// usage (on a parse error) to stdout/stderr respectively. Call once, right
// alongside CommandLineExitCode, before any engine/window init.
void ReportCommandLine(const CommandLineOptions &options);
}

struct BkGameLaunchInfo
{
	NPlatform::Arguments arguments{};
	NGame::CommandLineOptions options{};
};

int RunGame(const BkGameLaunchInfo &launch);
int GameMain(const NPlatform::Arguments &arguments);

#endif
