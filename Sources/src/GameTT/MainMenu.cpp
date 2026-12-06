#include "StdAfx.h"

#include "MainMenu.h"

#include "../Main/ScenarioTracker.h"
#include "../Main/iMainCommands.h"
#include "MultiplayerCommandManager.h"
#include "../StreamIO/OptionSystem.h"
#include "../Platform/System.h"
#include "../StreamIO/ProfileNames.h"
static const NInput::SRegisterCommandEntry commands[] = 
{
	{ "show_console"		, MC_SHOW_CONSOLE		},
	{ "inter_cancel_credits", MC_CANCEL_CREDITS},
	{ 0									,	0									}
};
void ResetCampaignStatus()
{
	IGlobalVars *pGV = GetSingleton<IGlobalVars>();
	pGV->RemoveVarsByMatch( "Campaign." );
	pGV->RemoveVarsByMatch( "Chapter." );
	pGV->RemoveVarsByMatch( "Mission." );
	pGV->RemoveVarsByMatch( "Map." );
	pGV->RemoveVarsByMatch( "temp." );
	if ( IDataStorage *pDataStorage = GetSingleton<IDataStorage>() )
	{
		pGV->DumpVars( NStr::Format( "%s%s", pDataStorage->GetName(), "logs\\vars.txt" ) );
	}
	/*
	IScenarioTracker *pScenarioTracker = GetSingleton<IScenarioTracker>();
	pScenarioTracker->Clear();
	
	pScenarioTracker->AddDefaultPlayers();
	
	IOptionSystem *pOptions = GetSingleton<IOptionSystem>();
	const SOptionDesc *pDesc = pOptions->GetDesc( "GamePlay.PlayerName" );
	
	variant_t varPlayerName;
	pOptions->Get( "GamePlay.PlayerName", &varPlayerName );
	std::wstring wszNameFromOptions = (wchar_t*)(bstr_t)varPlayerName;
	IPlayerProfile *pProfile = pScenarioTracker->GetPlayer( pScenarioTracker->GetCurrentPlayer() );
	pProfile->SetPlayerName( wszNameFromOptions.c_str() );
	*/
}
void CICMainMenu::Configure( const char *pszConfig )
{
	if ( pszConfig == 0 )
		return;

	std::vector<std::string> szStrings;
	NStr::SplitString( pszConfig, szStrings, ';' );
	nState = NStr::ToInt( szStrings[0] );
	if ( szStrings.size() > 1 ) 
	{
		nNextIC = NStr::ToInt( szStrings[1] );
		for ( int i = 2; i < szStrings.size(); ++i )
			szNextICConfig += szStrings[i] + ';';
		if ( !szNextICConfig.empty() && szNextICConfig[szNextICConfig.size() - 1] == ';' ) 
			szNextICConfig.resize( szNextICConfig.size() - 1 );
	}
	else
		nNextIC = -1;
}
void CICMainMenu::PostCreate( IMainLoop *pML, CInterfaceMainMenu *pIMM )
{
	if ( GetGlobalVar( "demoversion", 0 ) )
	{
		nState = CInterfaceMainMenu::E_DEMOVERSION_MAIN_MENU;
	}
	pIMM->Create( nState );
	pML->PushInterface( pIMM );
	if ( nNextIC != -1 ) 
		pML->Command( nNextIC, szNextICConfig.c_str() );
}
int CICMainMenu::operator&( IStructureSaver &ss )
{
	CSaverAccessor saver = &ss;
	saver.Add( 1, &nState );
	saver.Add( 2, &nNextIC );
	saver.Add( 3, &szNextICConfig );
	return 0;
}
CInterfaceMainMenu::CInterfaceMainMenu() : CInterfaceInterMission( "InterMission" ), nActiveState( 0 ), nCloudLastState( 0 ), bCloudSkipRequested( false ), bCloudRetryRequested( false ), bCloudHold( false )
{
	mainMenuState.Init( this );
	newGameState.Init( this );
	selectCampaignState.Init( this );
	optionsState.Init( this );
	multiplayerState.Init( this );
	customGameState.Init( this );
	loadGameState.Init( this );
	creditsState.Init( this );
	demoMainMenu.Init( this );
	
	states.push_back( &mainMenuState );
	states.push_back( &newGameState );
	states.push_back( &selectCampaignState );
	states.push_back( &optionsState );
	states.push_back( &multiplayerState );
	states.push_back( &customGameState );
	states.push_back( &loadGameState );
	states.push_back( &creditsState );
	states.push_back( &demoMainMenu );
}
CInterfaceMainMenu::~CInterfaceMainMenu()
{
}
void CInterfaceMainMenu::PlayIntermissionSound()
{
	std::string szInterMissionStreamSound = GetGlobalVar( "InterMissionStreamSound", "" );
	int nTimeToFade = GetGlobalVar( "Sound.TimeToFade", 5000 );
	if ( szInterMissionStreamSound.size() > 0 )
	{
		GetSingleton<IScene>()->SetSoundSceneMode( ESSM_INTERMISSION_INTERFACE );
		GetSingleton<ISFX>()->PlayStream( szInterMissionStreamSound.c_str(), true, nTimeToFade );
	}
}
void CInterfaceMainMenu::OnGetFocus( bool bFocus )
{
	CInterfaceInterMission::OnGetFocus( bFocus );
	if ( GetGlobalVar( "MOD.Active", 0 ) )
	{
		IUIElement * pEl = pUIScreen->GetChildByID( 667 );
		std::string szModInfo = GetGlobalVar( "MOD.Name", "" );
		szModInfo += GetGlobalVar( "MOD.Version", "" );
		const std::wstring wszModInfo = NStr::ToUnicode( szModInfo );
		pEl->SetWindowText( 0, ToWordString( wszModInfo ) );
	}

	if ( bFocus && GetGlobalVar( "EnterMultiplauer.Confirm", 0 ) )
	{
		RemoveGlobalVar( "EnterMultiplauer.Confirm" );
		SetActiveState( CInterfaceMainMenu::E_MULTIPLAYER );
	}
}
bool CInterfaceMainMenu::Init()
{
	ResetCampaignStatus();
	PlayIntermissionSound();
	CInterfaceInterMission::Init();
	commandMsgs.Init( pInput, commands );

	return true;
}
void CInterfaceMainMenu::RefreshCursor()
{
	OnCursorMove( VNULL2 );
	OnCursorMove( pCursor->GetPos() );
}
bool GetFileVersion( const std::string &szFileName, VS_FIXEDFILEINFO *pVersionInfo )
{
	char pszLocalFileName[2048];
	strcpy( pszLocalFileName, szFileName.c_str() );
	DWORD dwLength = 0;
	const int nVersionSize = GetFileVersionInfoSize( pszLocalFileName, &dwLength );
	if ( nVersionSize == 0 ) 
		return false;
	std::vector<BYTE> buffer( nVersionSize );
	if ( GetFileVersionInfo(pszLocalFileName, 0, nVersionSize, &(buffer[0])) == FALSE )
		return false;
	VS_FIXEDFILEINFO *pFFI = 0;
	UINT uLength = 0;
	if ( VerQueryValue(&(buffer[0]), TEXT("\\"), (void**)&pFFI, &uLength) == FALSE )
		return false;
	if ( pFFI == 0 ) 
		return false;
	*pVersionInfo = *pFFI;
	return true;
}
std::string GetMainModuleVersion()
{
#ifdef BLITZKRIEG_VERSION
	return BLITZKRIEG_VERSION;
#else
	const std::string buffer = NPlatform::ExecutablePath() +
#if defined(_WIN32) || defined(_WIN64) || defined(WIN32)
		"Game.exe";
#else
		"Game";
#endif
	VS_FIXEDFILEINFO version;
	if ( GetFileVersion(buffer, &version) != false )
		return NStr::Format( "%d.%d.%d", (version.dwProductVersionMS >> 16) & 0xffff, version.dwProductVersionMS & 0xffff, (version.dwProductVersionLS >> 16) & 0xffff );
	return "\"UNKNOWN\"";
#endif
}
void CInterfaceMainMenu::Create( int nState )
{
	CInterfaceInterMission::StartInterface();
	pUIScreen = CreateObject<IUIScreen>( UI_SCREEN );
	pUIScreen->Load( "ui\\mainmenu" );
	pUIScreen->Reposition( pGFX->GetScreenRect() );
	szShownLanguage = GetGlobalVar( "Text.LanguageLoaded", "Default" );
	SetCopiedTexts();
	pScene->AddUIScreen( pUIScreen );

	if ( nState == 99 )
	{
		GetSingleton<IMainLoop>()->Command( MISSION_COMMAND_CUTSCENE_LIST, 0 );
		SetActiveState( E_OPTIONS );
		PlayIntermissionSound();
		return;
	}
	SetActiveState( nState );
	if ( GetGlobalVar( "X64.StartupSmoke", 0 ) != 0 )
	{
		SetGlobalVar( "X64.StartupSmoke.MainMenu", 1 );
		::OutputDebugStringA( "BK_STARTUP: main menu created\n" );
	}
}
// The version (or copy owner) label and the profile line, from their texts.
void CInterfaceMainMenu::SetCopiedTexts()
{
	const std::string szCopyUserName = GetGlobalVar( "CopyUserName", "" );
	const std::string szVersion = GetMainModuleVersion();
	if ( !szCopyUserName.empty() ) 
	{		
		if ( IUIElement *pElement = pUIScreen->GetChildByID(666) )
		{
			const std::wstring szCopyOwner = NStr::ToUnicode( "Copy Owner: " + szCopyUserName );			
			pElement->SetWindowText( 0, ToWordString( szCopyOwner ) );
		}
	}
	else if ( !szVersion.empty() )
	{
		if ( IUIElement *pElement = pUIScreen->GetChildByID(666) )
		{
			std::wstring wszVersion;
			if ( CPtr<IText> pText = GetSingleton<ITextManager>()->GetDialog( "textes\\strings\\version" ) )
				wszVersion = MakeWideStringFromWordString( pText->GetString() );
			else
				wszVersion = L"Version:";
			wszVersion += L" " + NStr::ToUnicode( szVersion.c_str() );
			pElement->SetWindowText( 0, ToWordString( wszVersion ) );
		}
	}
	// Active profile name in the lower left, opposite the version label
	// (id 21000, the same convention as the settings screen). The name is
	// the profile directory's UTF-8 name (NProfile::DisplayName decodes it).
	const std::string szProfile = GetGlobalVar( "Profile.Name", "" );
	if ( !szProfile.empty() )
	{
		if ( IUIElement *pElement = pUIScreen->GetChildByID( 21000 ) )
		{
			std::wstring wszProfile;
			if ( CPtr<IText> pText = GetSingleton<ITextManager>()->GetDialog( "textes\\strings\\profile" ) )
				wszProfile = MakeWideStringFromWordString( pText->GetString() );
			else
				wszProfile = L"Profile:";
			wszProfile += L" ";
			wszProfile += NProfile::DisplayName( szProfile );
			pElement->SetWindowText( 0, ToWordString( wszProfile ) );
		}
	}
}
// Which text under textes\ui\cloudsync\ a failure maps to. The classified
// outcome leads the failure text ("auth_failed: ..." - the worker's
// contract), so the branch reads the first word; "Cancelled" is the
// player's own skip and reads as offline, and anything unrecognized falls
// back to the generic message rather than a raw error on the menu.
// "unconfigured" is not a run outcome - the main loop publishes it when a
// provider is chosen but the saved credentials do not name it.
static const char *CloudFailureTextKey( const std::string &szError )
{
	if ( szError == "Cancelled" )
		return "offline";
	static const char *pszOutcomes[] = { "unconfigured", "needs_resync", "too_many_deletes", "name_too_long",
		"out_of_sync", "auth_failed", "remote_unreachable", "remote_missing",
		"remote_unwritable", "daemon_gone", "timed_out", "locked", 0 };
	for ( int i = 0; pszOutcomes[i] != 0; ++i )
	{
		const int nLen = strlen( pszOutcomes[i] );
		if ( szError.compare( 0, nLen, pszOutcomes[i] ) == 0 )
			return pszOutcomes[i];
	}
	return "failed";
}
// The lower-left sync indicator (element 21001). The sync itself is owned
// by the main loop, which publishes CloudSync.State/Outcome/Error as
// global vars and honours CloudSync.SkipToOffline and CloudSync.Retry; the
// menu only renders and clicks. While a run is live the label is a button -
// the click is the skip - and once it settles it goes inert and just
// reports, with Retry (element 21002) under the activity bar after a failure.
void CInterfaceMainMenu::RefreshCloudIndicator()
{
	if ( pUIScreen == 0 )
		return;
	IUIElement *pElement = pUIScreen->GetChildByID( 21001 );
	if ( pElement == 0 )
		return;
	const int nState = GetGlobalVar( "CloudSync.State", 0 );
	const bool bRunning = nState >= 1 && nState <= 3;
	// The skip choice outlives the run it cancelled: the eventual settle
	// text ("Cancelled", or whatever a hung transfer dies of later) must
	// not overwrite the player's answer. What clears it: a clean finish,
	// idle, or a settled->running edge - that is a new run's beginning.
	if ( nState == 4 || nState == 0 || ( bRunning && !( nCloudLastState >= 1 && nCloudLastState <= 3 ) ) )
		bCloudSkipRequested = false;
	nCloudLastState = nState;
	// The retry click hides Retry until the main loop answers, which it does
	// in one pass: a begun run publishes State 1 in the same breath as it
	// consumes CloudSync.Retry, so any state but failed is the answer. Still
	// failed with the request consumed is a refusal - Retry comes back, and
	// the refusal's text replaces a skip's "offline", because the retry was
	// the player's newer answer.
	if ( bCloudRetryRequested && ( nState != 5 || GetGlobalVar( "CloudSync.Retry", 0 ) == 0 ) )
	{
		if ( nState == 5 )
			bCloudSkipRequested = false;
		bCloudRetryRequested = false;
	}
	// The hold is the run's: on while it is live, the skip taken or not. The
	// skip only asks the run to stop, and until the main loop reports it
	// settled the transfer may still be writing a save; the entries come back
	// with that settle, a moment after the click (the engine's wait for the
	// stop is bounded). The label answers the click at once. A layout
	// without the indicator (a mod's own main menu) returned above and holds
	// nothing.
	SetCloudHold( bRunning );
	std::string szKey;
	bool bClickable = false;
	switch ( nState )
	{
		case 1:		// starting
		case 3:		// syncing
			szKey = "syncing";
			bClickable = true;
			break;
		case 2:		// pairing
			szKey = "pairing";
			bClickable = true;
			break;
		case 4:		// done
			szKey = GetGlobalVar( "CloudSync.Outcome", 0 ) == 1 ? "paired" : "synced";
			break;
		case 5:		// failed
			szKey = bCloudSkipRequested ? "offline" : CloudFailureTextKey( GetGlobalVar( "CloudSync.Error", "" ) );
			break;
		default:	// idle, or a state this menu does not narrate
			break;
	}
	if ( bCloudSkipRequested && bRunning )
	{
		// The click answers immediately; the cancel settles a moment later
		// and lands on the same text, so nothing flickers.
		szKey = "offline";
		bClickable = false;
	}
	// Retry only where a new run can change the answer: a settled failure,
	// the player's own skip included (retrying it means going online). Not
	// where the text sends the player to Settings for a decision no run can
	// make - missing credentials, lost records, disagreeing copies, a mass
	// delete, a name over budget: another run fails the same way. Never
	// mid-run: the handle is taken, the loop would drop it.
	static const char *pszSettingsOnly[] = { "unconfigured", "needs_resync", "out_of_sync",
		"too_many_deletes", "name_too_long", 0 };
	bool bSettingsOnly = false;
	for ( int i = 0; pszSettingsOnly[i] != 0; ++i )
		bSettingsOnly = bSettingsOnly || szKey == pszSettingsOnly[i];
	if ( IUIElement *pRetry = pUIScreen->GetChildByID( 21002 ) )
	{
		const bool bShowRetry = nState == 5 && !bCloudRetryRequested && !szKey.empty() && !bSettingsOnly;
		if ( bShowRetry != pRetry->IsVisible() )
		{
			if ( bShowRetry )
			{
				std::wstring wszRetry = L"Retry";
				if ( CPtr<IText> pText = GetSingleton<ITextManager>()->GetDialog( "textes\\ui\\cloudsync\\retry" ) )
					wszRetry = MakeWideStringFromWordString( pText->GetString() );
				pRetry->SetWindowText( 0, ToWordString( wszRetry ) );
				pRetry->ShowWindow( UI_SW_SHOW_DONT_MOVE_UP );
			}
			else
				pRetry->ShowWindow( UI_SW_HIDE );
		}
	}
	if ( szKey == szCloudShownKey )
		return;
	szCloudShownKey = szKey;
	if ( szKey.empty() )
	{
		pElement->ShowWindow( UI_SW_HIDE );
		return;
	}
	std::wstring wszText;
	if ( CPtr<IText> pText = GetSingleton<ITextManager>()->GetDialog( ( "textes\\ui\\cloudsync\\" + szKey ).c_str() ) )
		wszText = MakeWideStringFromWordString( pText->GetString() );
	else
		wszText = L"Cloud: " + NStr::ToUnicode( szKey );
	pElement->SetWindowText( 0, ToWordString( wszText ) );
	pElement->EnableWindow( bClickable );
	pElement->ShowWindow( UI_SW_SHOW_DONT_MOVE_UP );
}
// Greys out, or gives back, every menu's profile entries. All the menus at
// once, not only the one on screen: the hold begins and ends with the run,
// wherever the player is at that moment, and a menu entered later must show
// what holds now. Nothing here runs while cloud sync is off - the state never
// leaves idle, so the hold never changes.
void CInterfaceMainMenu::SetCloudHold( bool bHold )
{
	if ( bHold == bCloudHold )
		return;
	bCloudHold = bHold;
	for ( int i = 0; i < states.size(); ++i )
		ApplyCloudHold( states[i] );
	NStr::DebugTrace( "cloud sync: the menu %s its profile entries\n", bHold ? "holds" : "gives back" );
}
void CInterfaceMainMenu::ApplyCloudHold( IUIState *pState )
{
	const int *pEntries = pState->GetProfileEntries();
	if ( pEntries == 0 || pUIScreen == 0 )
		return;
	// Every menu numbers its buttons from 10001 again, and the screen's own
	// GetChildByID answers with the first menu that has the id: an entry is
	// looked up in its own menu.
	IUIElement *pElement = pUIScreen->GetChildByID( pState->GetMenuID() );
	if ( pElement == 0 )
		return;
	IUIContainer *pMenu = checked_cast<IUIContainer*>( pElement );
	for ( ; *pEntries != 0; ++pEntries )
	{
		if ( IUIElement *pEntry = pMenu->GetChildByID( *pEntries ) )
			pEntry->EnableWindow( !bCloudHold );
	}
}
bool CInterfaceMainMenu::IsProfileEntry( int nEventID ) const
{
	const int *pEntries = states[nActiveState]->GetProfileEntries();
	for ( ; pEntries != 0 && *pEntries != 0; ++pEntries )
	{
		if ( *pEntries == nEventID )
			return true;
	}
	return false;
}
bool CInterfaceMainMenu::StepLocal( bool bAppActive )
{
	// The Game reloads the texts at the start of the frame after a language
	// is chosen; the copies are set again here, in that frame.
	const std::string szLanguage = GetGlobalVar( "Text.LanguageLoaded", "Default" );
	if ( szLanguage != szShownLanguage && pUIScreen != 0 )
	{
		szShownLanguage = szLanguage;
		SetCopiedTexts();
		states[nActiveState]->SetTitleText();
		// The indicator sets its text only when its key changes, and Retry
		// only when it is shown: both are made to set it again.
		szCloudShownKey.clear();
		if ( IUIElement *pRetry = pUIScreen->GetChildByID( 21002 ) )
			pRetry->ShowWindow( UI_SW_HIDE );
	}
	RefreshCloudIndicator();
	return CInterfaceInterMission::StepLocal( bAppActive );
}
// The activity bar under the lower-left profile/cloud labels (21000/21001):
// a gold sweep on a dark track while a run is live, nothing otherwise. The
// labels sit 88 and 54 above the bottom edge in the 1024x768 canvas, so the
// track is authored at 24..32 above it, left-aligned with their text.
void CInterfaceMainMenu::DrawAdd()
{
	const int nState = GetGlobalVar( "CloudSync.State", 0 );
	CInterfaceScreenBase::DrawSyncActivityBar( CTRect<float>( 10.0f, 736.0f, 350.0f, 744.0f ), nState >= 1 && nState <= 3 );
}
bool CInterfaceMainMenu::ProcessMessage( const SGameMessage &msg )
{
	if ( msg.nEventID == CMD_END_ACTION1 )
	{
		// Skip to offline. The menu screen is modal (the exit-confirm
		// dialog's ModalFlag), so mouse picking only ever reaches the
		// active state dialog - a click on the lower-left indicator is
		// never consumed by the UI, and the button-up falls through to
		// here carrying its position. Hit-test it against the element's
		// own rect. The main loop owns the handle and does the
		// cancelling; the profile simply stays ahead of the cloud and a
		// later sync converges. Only meaningful mid-run.
		const int nState = GetGlobalVar( "CloudSync.State", 0 );
		const CVec2 vClick = ( msg.nParam & 0x40000000 )
			? CVec2( msg.nParam & 0x7fff, ( msg.nParam >> 15 ) & 0x7fff )
			: pCursor->GetPos();
		if ( nState >= 1 && nState <= 3 && !bCloudSkipRequested && pUIScreen )
		{
			if ( IUIElement *pElement = pUIScreen->GetChildByID( 21001 ) )
			{
				if ( pElement->IsVisible() && pElement->IsInside( vClick ) )
				{
					SetGlobalVar( "CloudSync.SkipToOffline", 1 );
					bCloudSkipRequested = true;
					RefreshCloudIndicator();
					return true;
				}
			}
		}
		// Retry, by the same route. Its visibility already carries every
		// condition (settled failure, not unconfigured, no retry pending);
		// the main loop re-checks the options and owns the new run.
		if ( pUIScreen )
		{
			if ( IUIElement *pRetry = pUIScreen->GetChildByID( 21002 ) )
			{
				if ( pRetry->IsVisible() && pRetry->IsInside( vClick ) )
				{
					SetGlobalVar( "CloudSync.Retry", 1 );
					bCloudRetryRequested = true;
					RefreshCloudIndicator();
					return true;
				}
			}
		}
	}
	if ( CInterfaceInterMission::ProcessMessage( msg ) )
		return true;

	// A held entry's message still arrives without its button: the keyboard's
	// binds post it (Enter is the first entry of every menu), and so does the
	// harness. The state is read again first, so a run that went live since
	// the last step holds already.
	if ( IsProfileEntry( msg.nEventID ) )
	{
		RefreshCloudIndicator();
		if ( bCloudHold )
		{
			NStr::DebugTrace( "cloud sync: menu entry %d held while the sync is live\n", msg.nEventID );
			return true;
		}
	}
	return states[nActiveState]->ProcessMessage( msg );
}
void CInterfaceMainMenu::SetActiveState( int nState )
{
	states[nActiveState]->Hide();
	nActiveState = nState;
	states[nActiveState]->Show();
	// A menu's Show may set its buttons itself (the campaigns'); the hold
	// goes over it.
	if ( bCloudHold )
		ApplyCloudHold( states[nActiveState] );
}
