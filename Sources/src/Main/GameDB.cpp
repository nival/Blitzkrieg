#include "StdAfx.h"

#include "GameDB.h"
#include <float.h>

#include "../Formats/fmtTerrain.h"
#include "RPGStats.h"
#include "GameStats.h"
#include "../zlib/zlib.h"
struct SAIPrice
{
	int nType;														// RPG Type
	float fPrice;													// AI Price
	int operator&( IDataTree &ss )
	{
		CTreeAccessor saver = &ss;
		saver.Add( "Type", &nType );
		saver.Add( "Price", &fPrice );
		return 0;
	}
};
class CObjectsDB : public IObjectsDB
{
	OBJECT_NORMAL_METHODS( CObjectsDB );
	typedef std::unordered_map<const IGDBObject*, const SCommonRPGStats*, SDefaultPtrHash> CObjectsRPGMap;
	typedef std::unordered_map<std::string, SCommonRPGStats*> CAddStatsMap;
	typedef std::unordered_map<std::string, SBasicGameStats*> CGameStatsMap;
	typedef std::unordered_map<int, SAIExpLevel> CAIExpLevelsMap;
	typedef std::unordered_map<std::string, const SAIExpLevel*> CAIExpLevelsByNameMap;
	typedef std::unordered_map<std::string, const SGDBObjectDesc*> CObjDescMap;
	std::vector<SGDBObjectDesc> objects;	// all object entries
	CObjDescMap objmap;										// objects map
	CObjectsRPGMap rpgs;									// RPG stats
	CAddStatsMap addstats;								// additional stats
	CGameStatsMap gamestats;							// game stats
	std::vector<SAIPrice> aiPrices;				// AI prices
	CAIExpLevelsMap aiExpLevels;					// AI exp levels
	SAIExpLevel defaultExpLevel;
	
	CAIExpLevelsByNameMap aiExpLevelsByName;	//
	void AddObject( const std::string &szFullName, EObjVisType eVisType, EObjGameType eGameType );
	void LoadAIPrices();
	void LoadRepairCostAdjust();
	const IGDBObject* GetExpLevelsByName( const std::string &szName ) { return aiExpLevelsByName[szName]; }
	void LoadAsXML( SWin32Time timeXML );
public:
	CObjectsDB() { }
	~CObjectsDB();
	virtual const char* STDCALL GetName() { return "ObjectsDB"; }
	virtual const char* STDCALL GetParentName() { return "Game"; }
	virtual const IGDBObject* STDCALL Get( const char *pszName, const char *pszParentName );
	virtual const SGDBObjectDesc* STDCALL GetDesc( int nIndex ) const { return &( objects[nIndex] ); }
	virtual const SGDBObjectDesc* STDCALL GetDesc( const char *pszName ) const 
	{ 
		std::unordered_map<std::string, const SGDBObjectDesc*>::const_iterator pos = objmap.find( pszName );
		return pos != objmap.end() ? pos->second : 0; 
	}
	virtual int STDCALL GetIndex( const SGDBObjectDesc *pObject ) const
	{
		return ( (pObject == 0) ? -1 : ( pObject - &( objects[0] ) ) );
	}
	
	virtual int STDCALL GetIndex( const char *pszName ) const
	{
		return GetIndex( GetDesc( pszName ) );
	}

	virtual int STDCALL GetNumDescs() const { return objects.size(); }
	virtual const SGDBObjectDesc* STDCALL GetAllDescs() const { return &( objects[0] ); }
	virtual const IGDBObject* STDCALL GetRPGStats( const IGDBObject *pObject );
	virtual const IGDBObject* STDCALL GetAddStats( const char *pszName, EAddStatsType type );
	virtual const IGDBObject* STDCALL GetGameStats( const char *pszName, EGameStatsType type );
	virtual const IGDBObject* STDCALL GetExpLevels( const int nUnitType ) const;
	virtual bool STDCALL LoadDB();
};
IObjectsDB* STDCALL CreateObjectsDB()
{
	return new CObjectsDB();
}
CObjectsDB::~CObjectsDB()
{
	ClearComplexContainer( rpgs );
	ClearComplexContainer( addstats );
	ClearComplexContainer( gamestats );
}
void CObjectsDB::LoadAsXML( SWin32Time timeXML )
{
	IDataStorage *pStorage = GetSingleton<IDataStorage>();
	{
		CPtr<IDataStream> pStream = pStorage->OpenStream( "objects.xml", STREAM_ACCESS_READ );
		CTreeAccessor tree = CreateDataTreeSaver( pStream, IDataTree::READ, "ObjectDB" );
		tree.Add( "Objects", &objects );
	}
	const std::string szGDBFileName = std::string( pStorage->GetName() ) + "objects.gdb";
	if ( CPtr<IDataStream> pStream = CreateFileStream(szGDBFileName.c_str(), STREAM_ACCESS_WRITE) )
	{
		CPtr<IStructureSaver> pSS = CreateStructureSaver( pStream, IStructureSaver::WRITE );
		CSaverAccessor saver = pSS;
		saver.Add( 1, &timeXML );
		saver.Add( 2, &objects );
	}
}
bool CObjectsDB::LoadDB()
{
	objects.clear();
	objmap.clear();
	ClearComplexContainer( rpgs );
	ClearComplexContainer( addstats );
	ClearComplexContainer( gamestats );
	aiPrices.clear();
	aiExpLevels.clear();
	aiExpLevelsByName.clear();
	IDataStorage *pStorage = GetSingleton<IDataStorage>();
	SStorageElementStats statsXML, statsGDB;
	Zero( statsXML );
	pStorage->GetStreamStats( "objects.xml", &statsXML );
	Zero( statsGDB );
	pStorage->GetStreamStats( "objects.gdb", &statsGDB );
	if ( (statsXML.nSize == 0) && (statsGDB.nSize == 0) ) 
		return false;
	if ( (statsXML.nSize > 0) && (statsGDB.nSize > 0) )
	{
		if ( CPtr<IDataStream> pStream = pStorage->OpenStream("objects.gdb", STREAM_ACCESS_READ) )
		{
			SWin32Time timeXML;
			CPtr<IStructureSaver> pSS = CreateStructureSaver( pStream, IStructureSaver::READ );
			CSaverAccessor saver = pSS;
			saver.Add( 1, &timeXML );
			if ( statsXML.mtime != timeXML )
			{
				saver = 0;
				pSS = 0;
				pStream = 0;
				LoadAsXML( statsXML.mtime );
			}
			else
				saver.Add( 2, &objects );
		}
	}
	else
		LoadAsXML( statsXML.mtime );
	{
		std::vector<SGDBObjectDesc> modobjects;
		if ( CPtr<IDataStream> pMODStream = GetSingleton<IDataStorage>()->OpenStream("modobjects.xml", STREAM_ACCESS_READ) )
		{
			CTreeAccessor tree = CreateDataTreeSaver( pMODStream, IDataTree::READ, "ObjectDB" );
			tree.Add( "Objects", &modobjects );
		}
		objects.reserve( objects.size() + modobjects.size() );
		objmap.clear();
		for ( std::vector<SGDBObjectDesc>::iterator it = objects.begin(); it != objects.end(); ++it )
		{
			NStr::ToLower( it->szPath );
			objmap.insert( CObjDescMap::value_type(it->szKey, &(*it)) );
		}
		for ( std::vector<SGDBObjectDesc>::iterator it = modobjects.begin(); it != modobjects.end(); ++it )
		{
			if ( objmap.find(it->szKey) == objmap.end() ) 
			{
				objects.push_back( *it );

				SGDBObjectDesc &desc = objects.back();
				NStr::ToLower( desc.szPath );
				objmap.insert( CObjDescMap::value_type(desc.szKey, &desc) );
			}
			else
			{
				NI_ASSERT_T( objmap.find(it->szKey) != objmap.end(), NStr::Format("Object \"%s\" already registered in objects DB", it->szKey.c_str()) );
			}
		}
	}
	LoadAIPrices();
	LoadRepairCostAdjust();

	return true;
}
class CGDBAutoMagic
{
	typedef std::unordered_map<int, std::string> CIntToStrMap;
	typedef std::unordered_map<std::string, int> CStrToIntMap;
	CIntToStrMap vistostr;
	CStrToIntMap strtovis;
	CIntToStrMap gametostr;
	CStrToIntMap strtogame;
public:
	CGDBAutoMagic()
	{
		vistostr[SGVOT_UNKNOWN	] = "unknown";
		vistostr[SGVOT_SPRITE		] = "sprite";
		vistostr[SGVOT_MESH			] = "mesh";
		vistostr[SGVOT_EFFECT		] = "effect";
		vistostr[SGVOT_NONVISUAL] = "nonvisual";
		for ( CIntToStrMap::const_iterator it = vistostr.begin(); it != vistostr.end(); ++it )
			strtovis[it->second] = it->first;
		gametostr[SGVOGT_UNKNOWN			] = "unknown";
		gametostr[SGVOGT_UNIT					] = "unit";
		gametostr[SGVOGT_BUILDING			] = "building";
		gametostr[SGVOGT_FORTIFICATION] = "fortification";
		gametostr[SGVOGT_OBJECT				] = "object";
		gametostr[SGVOGT_FENCE				] = "fence";
		gametostr[SGVOGT_ENTRENCHMENT	] = "entrenchment";
		gametostr[SGVOGT_TANK_PIT			] = "tank_pit";
		gametostr[SGVOGT_TERRAOBJ			] = "terraobj";
		gametostr[SGVOGT_EFFECT				] = "effect";
		gametostr[SGVOGT_PROJECTILE		] = "projectile";
		gametostr[SGVOGT_MINE					] = "mine";
		gametostr[SGVOGT_BRIDGE				] = "bridge";
		gametostr[SGVOGT_SQUAD				] = "squad";
		gametostr[SGVOGT_SOUND				] = "sound";
		gametostr[SGVOGT_FLAG					] = "flag";
		for ( CIntToStrMap::const_iterator it = gametostr.begin(); it != gametostr.end(); ++it )
			strtogame[it->second] = it->first;
	}
	EObjVisType GetVisType( const std::string &type ) { return EObjVisType( strtovis[type] ); }
	const std::string& GetVisType( EObjVisType type ) { return vistostr[type]; }
	EObjGameType GetGameType( const std::string &type ) { return EObjGameType( strtogame[type] ); }
	const std::string& GetGameType( EObjGameType type ) { return gametostr[type]; }
};
static CGDBAutoMagic automagic;
int SGDBObjectDesc::operator&( IDataTree &ss )
{
	CTreeAccessor saver = &ss;
	saver.Add( "name", &szKey );
	saver.Add( "path", &szPath );
	if ( saver.IsReading() )
	{
		std::string szString;
		saver.Add( "type", &szString );
		eVisType = automagic.GetVisType( szString );
		saver.Add( "game_type", &szString );
		eGameType = automagic.GetGameType( szString );
	}
	else
	{
		std::string szString = automagic.GetVisType( eVisType );
		saver.Add( "type", &szString );
		szString = automagic.GetGameType( eGameType );
		saver.Add( "game_type", &szString );
	}
	return 0;
}
int SGDBObjectDesc::operator&( IStructureSaver &ss )
{
	CSaverAccessor saver = &ss;
	saver.Add( 1, &szKey );
	saver.Add( 2, &szPath );
	saver.Add( 3, &eVisType );
	saver.Add( 4, &eGameType );
	return 0;
}
const IGDBObject* CObjectsDB::Get( const char *pszName, const char *pszParentName )
{
	if ( NStr::CompareAsciiNoCase(pszParentName, "Desc") == 0 )
		return GetDesc( pszName );
	else if ( NStr::CompareAsciiNoCase(pszName, "Weapon") == 0 )
		return GetAddStats( pszParentName, IObjectsDB::WEAPON );
	else if ( NStr::CompareAsciiNoCase(pszName, "Ack") == 0 )
		return GetAddStats( pszParentName, IObjectsDB::ACKS );	
	else if ( NStr::CompareAsciiNoCase(pszName, "AIExpLevel") == 0 )
		return GetExpLevelsByName( pszParentName );
	else if ( NStr::CompareAsciiNoCase(pszName, "Mission") == 0 )
		return GetGameStats( pszParentName, IObjectsDB::MISSION );	
	else if ( NStr::CompareAsciiNoCase(pszName, "Chapter") == 0 )
		return GetGameStats( pszParentName, IObjectsDB::CHAPTER );	
	else if ( NStr::CompareAsciiNoCase(pszName, "Campaign") == 0 )
		return GetGameStats( pszParentName, IObjectsDB::CAMPAIGN );	
	else if ( NStr::CompareAsciiNoCase(pszName, "Medal") == 0 )
		return GetGameStats( pszParentName, IObjectsDB::MEDAL );	
	else
	{		
		const SGDBObjectDesc *pDesc = static_cast<const SGDBObjectDesc*>( GetDesc( pszParentName ) );
		return pDesc != 0 ? GetRPGStats( pDesc ) : 0;
	}
	NI_ASSERT_TF( 0, NStr::Format("Can't find GDB object \"%s\" of parent \"%s\"", pszName, pszParentName), return 0 );
	return 0;
}
template <class TYPE>
TYPE* ReadRPGStats( const SGDBObjectDesc *pObj, const char *pszStatsName, const char *pszAdd = "\\1.xml" )
{
	const std::string szFileName = pObj->szPath + pszAdd;
	CPtr<IDataStream> pStream = GetSingleton<IDataStorage>()->OpenStream( szFileName.c_str(), STREAM_ACCESS_READ );
	if ( pStream != 0 )
	{
		TYPE *pRPG = new TYPE();
		CTreeAccessor tree = CreateDataTreeSaver( pStream, IDataTree::READ );
		if ( tree == 0 )
		{
			// CreateDataTreeSaver comes back null when the XML cannot be parsed -
			// the same mechanism the UTF-8 BOM fix in xml.zig addressed for four
			// Achtung Panzer 2 unit files. tree.Add() below would dereference that
			// null tree; any other unparsable unit XML hits the same crash. Trace
			// the file and hand back null the way a missing file already does -
			// callers handle it.
			delete pRPG;
			NStr::DebugTrace( "ReadRPGStats: failed to parse \"%s\"\n", szFileName.c_str() );
			return 0;
		}
		tree.Add( pszStatsName, pRPG );
		return pRPG;
	}
	else
		return 0;
}
const IGDBObject* CObjectsDB::GetRPGStats( const IGDBObject *pGDBObject )
{
	CObjectsRPGMap::iterator pos = rpgs.find( pGDBObject );
	if ( pos != rpgs.end() )
		return pos->second;
#if defined(_M_IX86)
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _PC_24, 0xfffff );
#else
	// x64 SSE has no x87 precision control; only DN/EM/RC bits are valid here
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _RC_NEAR | _DN_SAVE, _MCW_EM | _MCW_RC | _MCW_DN );
#endif
	const SGDBObjectDesc *pObj = static_cast<const SGDBObjectDesc*>( pGDBObject );
	SCommonRPGStats *pRPG = 0;
	const char *pszStatsName = "desc";
	switch ( pObj->eGameType )
	{
		case SGVOGT_UNIT:
			if ( pObj->eVisType == SGVOT_MESH )
				pRPG = ReadRPGStats<SMechUnitRPGStats>( pObj, "RPG" );
			else if ( pObj->eVisType == SGVOT_SPRITE )
				pRPG = ReadRPGStats<SInfantryRPGStats>( pObj, "RPG" );
			else
			{
				NI_ASSERT_SLOW_TF( false, NStr::Format("Unknown stats type for \"%s\"", pObj->szKey.c_str()), return 0 );
			}
			break;
		case SGVOGT_TANK_PIT:
			pRPG = ReadRPGStats<SMechUnitRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_BUILDING:
		case SGVOGT_FORTIFICATION:
			pRPG = ReadRPGStats<SBuildingRPGStats>( pObj, "desc" );
			break;
		case SGVOGT_FENCE:
			pRPG = ReadRPGStats<SFenceRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_ENTRENCHMENT:
			pRPG = ReadRPGStats<SEntrenchmentRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_BRIDGE:
			pRPG = ReadRPGStats<SBridgeRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_MINE:
			pRPG = ReadRPGStats<SMineRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_SQUAD:
			pRPG = ReadRPGStats<SSquadRPGStats>( pObj, "RPG" );
			break;
		case SGVOGT_TERRAOBJ:
			/*
			if ( pObj->eVisType == SGVOT_MESH ) 
				pRPG = ReadRPGStats<STerraObjSetRPGStats>( pObj, "RPG" );
			else
			*/
				pRPG = ReadRPGStats<SObjectRPGStats>( pObj, "desc" );
			break;
		case SGVOGT_SOUND:
			pRPG = ReadRPGStats<SSoundRPGStats>( pObj, "RPG", ".xml" );
			break;
		default:
			pRPG = ReadRPGStats<SObjectRPGStats>( pObj, "desc" );
	}
	if ( pRPG == 0 )
	{
		// Callers (e.g. CSoundScene::AddSound) handle a null result; crashing on
		// a missing/unreadable stats file helps nobody. The trace names the
		// asset so the underlying read failure can be fixed. No assert either:
		// shipped maps name objects with no stats file (dessau.bzm's Logs08),
		// and a debug build stopped on every one of them.
		NStr::DebugTrace( "GetRPGStats: failed to read RPG stats for \"%s\" (path \"%s\", game type %d)\n",
											pObj->szKey.c_str(), pObj->szPath.c_str(), int(pObj->eGameType) );
		return 0;
	}
	pRPG->szParentName = pObj->szKey;
	pRPG->RetrieveShortcuts( this );
	pRPG->Validate();
#if defined(_M_IX86)
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _PC_24, 0xfffff );
#else
	// x64 SSE has no x87 precision control; only DN/EM/RC bits are valid here
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _RC_NEAR | _DN_SAVE, _MCW_EM | _MCW_RC | _MCW_DN );
#endif
	pRPG->ToAIUnits();
	rpgs[pGDBObject] = pRPG;
	pRPG->GetCheckSum();
	return pRPG;
}
template <class TYPE>
TYPE* GetAddStatsLocal( const char *pszName, const char *pszPath, const char *pszEntry )
{
	TYPE *pStats = new TYPE();
	CPtr<IDataStream> pStream = GetSingleton<IDataStorage>()->OpenStream( (std::string(pszPath) + pszName + ".xml").c_str(), STREAM_ACCESS_READ );
	if ( pStream != 0 )
	{
		CTreeAccessor tree = CreateDataTreeSaver( pStream, IDataTree::READ );
		tree.Add( pszEntry, pStats );
	}
	return pStats;
}
const IGDBObject* CObjectsDB::GetAddStats( const char *pszName, IObjectsDB::EAddStatsType type )
{
	CAddStatsMap::const_iterator pos = addstats.find( pszName );
	if ( pos != addstats.end() )
		return pos->second;
#if defined(_M_IX86)
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _PC_24, 0xfffff );
#else
	// x64 SSE has no x87 precision control; only DN/EM/RC bits are valid here
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _RC_NEAR | _DN_SAVE, _MCW_EM | _MCW_RC | _MCW_DN );
#endif
	SCommonRPGStats *pStats = 0;
	switch ( type )
	{
		case IObjectsDB::WEAPON:
			pStats = GetAddStatsLocal<SWeaponRPGStats>( pszName, "weapons\\", "RPG" );
			break;
		case IObjectsDB::ACKS:
			pStats = GetAddStatsLocal<SAckRPGStats>( pszName, "", "RPG" );
		default:
			NI_ASSERT_TF( pStats != 0, NStr::Format("Can't find add stats \"%s\" of type %d", pszName, type), return 0 );
	}
	if ( pStats == 0 )
		return 0;
#if defined(_M_IX86)
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _PC_24, 0xfffff );
#else
	// x64 SSE has no x87 precision control; only DN/EM/RC bits are valid here
	_control87( _EM_INVALID | _EM_ZERODIVIDE | _EM_OVERFLOW | _EM_UNDERFLOW | _EM_INEXACT | _EM_DENORMAL | _RC_NEAR | _DN_SAVE, _MCW_EM | _MCW_RC | _MCW_DN );
#endif
	pStats->ToAIUnits();
	pStats->szParentName = pszName;
	addstats[pszName] = pStats;
	return pStats;
}
template <class TYPE>
TYPE* GetGameStatsLocal( const std::string &szName )
{
	CPtr<IDataStream> pStream = GetSingleton<IDataStorage>()->OpenStream( (szName + ".xml").c_str(), STREAM_ACCESS_READ );
	if ( pStream != 0 )
	{
		TYPE *pStats = new TYPE();
		CTreeAccessor tree = CreateDataTreeSaver( pStream, IDataTree::READ );
		tree.Add( "RPG", pStats );
		return pStats;
	}
	else
		return 0;
}
const IGDBObject* CObjectsDB::GetGameStats( const char *pszName, EGameStatsType type )
{
	std::string szName = pszName;
	NStr::ToLower( szName );
	// BASIC stats are not kept (below): each call reads them anew, and the
	// caller owns and frees them (a list's rows, GameTT/CustomList.cpp). So a
	// BASIC call never takes what the map holds under the name: that is the
	// database's own mission, chapter or campaign. Handed out, the tutorial
	// list freed the stats of a tutorial played before, and the next fill of
	// the list, the next start of that tutorial or the exit read freed memory
	// (review 2026-12-04: finishing the second tutorial after the first crashed).
	if ( type != IObjectsDB::BASIC )
	{
		CGameStatsMap::iterator pos = gamestats.find( szName );
		if ( pos != gamestats.end() )
			return pos->second;
	}
	SBasicGameStats *pStats = 0;
	switch ( type ) 
	{
		case IObjectsDB::MISSION:
			pStats = GetGameStatsLocal<SMissionStats>( szName );
			break;
		case IObjectsDB::CHAPTER:
			pStats = GetGameStatsLocal<SChapterStats>( szName );
			break;
		case IObjectsDB::CAMPAIGN:
			pStats = GetGameStatsLocal<SCampaignStats>( szName );
			break;
		case IObjectsDB::MEDAL:
			pStats = GetGameStatsLocal<SMedalStats>( szName );
			break;
		case IObjectsDB::BASIC:
			pStats = GetGameStatsLocal<SBasicGameStats>( szName );
			break;
		default:
			NI_ASSERT_TF( pStats != 0, NStr::Format("Can't find game stats \"%s\" of type %d", pszName, type), return 0 );
	}
	if ( pStats == 0 )
		return 0;
	pStats->RetrieveShortcuts( this );
	pStats->szParentName = szName;
	if ( type != IObjectsDB::BASIC ) 
		gamestats[szName] = pStats;
	return pStats;
}
const IGDBObject* CObjectsDB::GetExpLevels( const int nUnitType ) const
{
	CAIExpLevelsMap::const_iterator pos = aiExpLevels.find( nUnitType );
	return pos !=  aiExpLevels.end() ? &( pos->second ) : &defaultExpLevel;
}
void CObjectsDB::LoadAIPrices()
{
	CPtr<IDataStream> pStream = GetSingleton<IDataStorage>()->OpenStream( "units\\aiprices.xml", STREAM_ACCESS_READ );
	if ( pStream ) 
	{
		CTreeAccessor saver = CreateDataTreeSaver( pStream, IDataTree::READ );
		saver.Add( "Prices", &aiPrices );
		for ( std::vector<SAIPrice>::const_iterator it = aiPrices.begin(); it != aiPrices.end(); ++it )
		{
			const std::string szVarName = NStr::Format( "AIPrice.%x", it->nType );
			SetGlobalVar( szVarName.c_str(), it->fPrice );
		}
		std::vector<SAIExpLevel> explevels;
		saver.Add( "ExpLevels", &explevels );
		for ( std::vector<SAIExpLevel>::const_iterator it = explevels.begin(); it != explevels.end(); ++it )
			aiExpLevels[it->eType] = *it;
		for ( CAIExpLevelsMap::const_iterator it = aiExpLevels.begin(); it != aiExpLevels.end(); ++it )
			aiExpLevelsByName[it->second.szTypeName] = &( it->second );
	}
}
void CObjectsDB::LoadRepairCostAdjust()
{
	CTableAccessor constsTbl = NDB::OpenDataTable( "consts.xml" );
	const float fRepairCostAdjust = constsTbl.GetFloat( "AI", "Engineers.RepairCostAdjust", 100.0f );
	SetGlobalVar( "RepairCostAdjust", fRepairCostAdjust );
}
void CObjectsDB::AddObject( const std::string &szFullName, EObjVisType eVisType, EObjGameType eGameType )
{
	objects.push_back( SGDBObjectDesc() );
	SGDBObjectDesc &desc = objects.back();
	desc.szKey = szFullName.substr( 0, szFullName.rfind('\\') );
	desc.szPath = desc.szKey + "\\";
	desc.eVisType = eVisType;
	desc.eGameType = eGameType;
	objmap[desc.szKey] = &desc;
}
