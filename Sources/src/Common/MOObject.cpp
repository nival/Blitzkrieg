#include "StdAfx.h"
#include "../Platform/LegacyText.h"

#include "MOObject.h"

#include "../Common/Actions.h"
#include "../Common/Icons.h"
#include "../GameTT/iMission.h"
#include "../Formats/fmtTerrain.h"
#include "PlayEffect.h"
#include "../Main/ScenarioTracker.h"
#include "../UI/UI.h"
#include "../Main/CameraTurn.h"
#include "../Main/TurnTrace.h"
#include "TurnPreload.h"
#include "../AILogic/aiconsts.h"
int CMOObject::nLastMarkerID = 0;
static bool HasTurns( const std::string &szPath, const int nTurn );
bool CMOObject::Create( IRefCount *pAIObjLocal, const SGDBObjectDesc *pDescLocal, int nSeason, int nFrameIndex, 
											  float fNewHP, interface IVisObjBuilder *pVOB, IObjectsDB *pGDB )
{
	bDead = false;
	pDesc = pDescLocal;
	pRPG = NGDB::GetRPGStats<SHPObjectRPGStats>( pGDB, pDesc );
	NI_ASSERT_TF( pRPG != 0, NStr::Format("Can't find RPG stats for object \"%s\"", pDesc->szKey.c_str()), return 0 );
	if ( pRPG == 0 )
		return false;
	if ( pDesc->eGameType == SGVOGT_FLAG )
	{
		szFlagSide = pDesc->szKey.substr( 5 );
		nLastMarkerID++;
		nMarkerID = nLastMarkerID;
	}
	else
		szFlagSide = "";
	switch ( pDesc->eGameType ) 
	{
		case SGVOGT_OBJECT:
			{
				const char *pszName = nSeason == 1 ? "\\1w" : "\\1";
				pVisObj = pVOB->BuildObject( (pDesc->szPath + pszName).c_str(), 0, pDesc->eVisType );
				if ( pVisObj )									// try to create normal object (take season into account)
					pShadow = pVOB->BuildObject( (pDesc->szPath + pszName + "s").c_str(), 0, SGVOT_SPRITE );
				else														// try to create summer (default) object, if correct one failed
				{
					const char *pszName = "\\1";
					pVisObj = pVOB->BuildObject( (pDesc->szPath + pszName).c_str(), 0, pDesc->eVisType );
					if ( pVisObj )
						pShadow = pVOB->BuildObject( (pDesc->szPath + pszName + "s").c_str(), 0, SGVOT_SPRITE );
				}
			}
			break;
		case SGVOGT_EFFECT:
			pVisObj = pVOB->BuildObject( pDesc->szPath.c_str(), 0, pDesc->eVisType );
			break;
		case SGVOGT_PROJECTILE:
			pVisObj = pVOB->BuildObject( pDesc->szPath.c_str(), 0, pDesc->eVisType );
			break;
		case SGVOGT_ENTRENCHMENT:
			{
				const SEntrenchmentRPGStats::SSegmentRPGStats &segment = static_cast<const SEntrenchmentRPGStats*>( pRPG.GetPtr() )->GetSegmentStats( nFrameIndex );
				const char *pszName = nSeason == 1 ? "\\1w" : "\\1";
				pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\" + segment.szModel).c_str(), (pDesc->szPath + pszName).c_str(), pDesc->eVisType );
			}
			break;
		case SGVOGT_TANK_PIT:
			pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\1").c_str(), (pDesc->szPath + "\\1" + GetSeasonApp2(nSeason)).c_str(), pDesc->eVisType );
			break;
		case SGVOGT_MINE:
			pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\" + static_cast_gdb<const SMineRPGStats*>(pRPG)->szFlagModel).c_str(), 0, pDesc->eVisType );
			break;
		case SGVOGT_BRIDGE:
			{
				const SBridgeRPGStats::SSegmentRPGStats &segment = static_cast_gdb<const SBridgeRPGStats*>(pRPG)->GetSegmentStats( nFrameIndex );
				if ( segment.szModel.empty() || segment.nFrameIndex == -1 ) 
					return false;
				pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\" + segment.szModel).c_str(), 0, SGVOT_SPRITE );
				if ( pVisObj == 0 )				// bridge have no this part... skip it
					return false;
				if ( fNewHP < 0 )					// special case - "blueprint" of the bridge
					pVisObj->SetOpacity( 0x80 );
				pShadow = pVOB->BuildObject( (pDesc->szPath + "\\" + segment.szModel + "s").c_str(), 0, SGVOT_SPRITE );
				nFrameIndex = segment.nFrameIndex;
			}
			break;
		case SGVOGT_FENCE:
			pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\1").c_str(), 0, pDesc->eVisType );
			if ( pVisObj ) 
				pShadow = pVOB->BuildObject( (pDesc->szPath + "\\1s").c_str(), 0, SGVOT_SPRITE );
			break;
		case SGVOGT_TERRAOBJ:
			pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\1").c_str(), 0, pDesc->eVisType );
			// A terra object lies flat on the ground: its picture is drawn under
			// everything and turns with the ground. A rock is no such thing (review
			// 2026-11-30: "the rocks need its own models, they are just flipped to
			// the side"): where the data holds its turns (`<folder>_r<k>`, the views
			// of its model, bk-views kit) it stands in the scene as an object does,
			// with a depth, and casts the model's shadow.
			if ( pVisObj && pDesc->eVisType == SGVOT_SPRITE && HasTurns( pDesc->szPath, 1 ) )
			{
				bStands = true;
				pShadow = pVOB->BuildObject( (pDesc->szPath + "\\1s").c_str(), 0, SGVOT_SPRITE );
			}
			break;
		default:
			pVisObj = pVOB->BuildObject( (pDesc->szPath + "\\1").c_str(), 0, pDesc->eVisType );
	}
	NI_ASSERT_T( pVisObj != 0, NStr::Format("Can't create object \"%s\" from path \"%s\"", pDesc->szKey.c_str(), pDesc->szPath.c_str()) );
	if ( pDesc->eVisType == SGVOT_SPRITE )
	{
		ISpriteAnimation *pAnim = static_cast<ISpriteAnimation*>( static_cast_ptr<IObjVisObj*>(pVisObj)->GetAnimation() );
		pAnim->SetFrameIndex( nFrameIndex );
		if ( pShadow )
		{
			pAnim = static_cast<ISpriteAnimation*>( static_cast_ptr<IObjVisObj*>(pShadow)->GetAnimation() );
			pAnim->SetFrameIndex( nFrameIndex );
		}
	}	
	pAIObj = pAIObjLocal;
	UpdateModelWithHP( fNewHP / pRPG->fMaxHP, pVOB );
	fHP = fNewHP / pRPG->fMaxHP;
	FillActions();
	this->nSeason = nSeason;
	nCameraTurn = NCameraTurn::Step();
	nOwnFrame = pDesc->eGameType == SGVOGT_FENCE ? nFrameIndex : -1;
	szShownOwn = pDesc->szPath;
	ApplyCameraTurn();
	return true;
}
// The frame of a fence segment at camera step nStep: the segment at the same
// place among the same kind (centre, left, right or centre damaged) of the
// direction DrawnTurn( its direction, nStep ). The four directions, North-east,
// North-west, South-west and South-east, are the fence's quarter turns
// (x, y) -> (-y, x), as a building's sides are, so its direction is its own
// facing.
static int TurnedFenceFrame( const SFenceRPGStats *pStats, const int nFrame, const int nStep )
{
	const int nDirs = pStats->dirs.size();
	for ( int d = 0; d < nDirs; ++d )
	{
		const SFenceRPGStats::SDir &from = pStats->dirs[d];
		const SFenceRPGStats::SDir &to = pStats->dirs[NCameraTurn::DrawnTurn( d, nStep ) % nDirs];
		const std::vector<int> *froms[4] = { &from.centers, &from.ldamages, &from.rdamages, &from.cdamages };
		const std::vector<int> *tos[4] = { &to.centers, &to.ldamages, &to.rdamages, &to.cdamages };
		for ( int k = 0; k < 4; ++k )
		{
			for ( int j = 0; j < froms[k]->size(); ++j )
			{
				if ( pStats->stats[(*froms[k])[j]].nIndex != nFrame )
					continue;
				return tos[k]->empty() ? nFrame : pStats->stats[(*tos[k])[j % tos[k]->size()]].nIndex;
			}
		}
	}
	return nFrame;
}
// The middle of the footprint of a fence's segment (sprite index nFrame) from
// its zero cross, AI units: the footprint starts at the zero cross less its
// origin, as the AI lays it (StaticObject.cpp).
static CVec2 FenceFootprintMiddle( const SFenceRPGStats *pStats, const int nFrame )
{
	for ( int i = 0; i < pStats->stats.size(); ++i )
	{
		const SFenceRPGStats::SSegmentRPGStats &segment = pStats->stats[i];
		if ( segment.nIndex == nFrame )
			return CVec2( segment.passability.GetSizeX() * SAIConsts::TILE_SIZE / 2.0f - segment.vOrigin.x,
										segment.passability.GetSizeY() * SAIConsts::TILE_SIZE / 2.0f - segment.vOrigin.y );
	}
	return VNULL2;
}
// Whether bk-views drew the prop's turns (`<folder>_r<k>`), and whether a
// stream is in the data: asked once a mission (NTurnPreload).
static bool HasTurns( const std::string &szPath, const int nTurn )
{
	NTurnTrace::CScope scope( "probe", true );
	return NCameraTurn::ModelPath( szPath, nTurn, NTurnPreload::Exists ) != szPath;
}
static bool StreamExists( const std::string &szName )
{
	NTurnTrace::CScope scope( "probe", true );
	return NTurnPreload::Exists( szName );
}
// Moves its picture to stand vShift (world units) from its place, the shift
// before taken off; an object not in the scene yet is only placed. Its shadow
// has a shift of its own (ShiftShadow, ApplyCameraTurn).
void CMOObject::ShiftPicture( const CVec3 &vShift )
{
	if ( vShift == vTurnShift )
		return;
	const CVec3 vPos = pVisObj->GetPosition() - vTurnShift + vShift;
	vTurnShift = vShift;
	IScene *pScene = GetSingleton<IScene>();
	if ( !pScene->MoveObject( pVisObj, vPos ) )
		pVisObj->SetPosition( vPos );
}
// The same for its shadow: under the 2003 sun it lies at its place.
void CMOObject::ShiftShadow( const CVec3 &vShift )
{
	if ( pShadow == 0 || vShift == vShadowShift )
		return;
	const CVec3 vPos = pShadow->GetPosition() - vShadowShift + vShift;
	vShadowShift = vShift;
	IScene *pScene = GetSingleton<IScene>();
	if ( !pScene->MoveObject( pShadow, vPos ) )
		pShadow->SetPosition( vPos );
}
// A fence segment's shadow laid as the shadow its picture casts
// (bShadowCast, ISpriteVisObj::SetGroundCast) stands on a line of the world:
// the middle line of the segment's own footprint, where the segment stands
// now. Set at the turn and again whenever the segment is placed: a segment is
// made, turned and only then placed, so the shadow of a fence that engineers
// build while the view is turned was thrown from the map's corner until the
// next turn of the camera or the sun (found by the automated review of pull
// requests 11 and 12).
void CMOObject::PlaceFenceCast()
{
	if ( !bShadowCast || pDesc->eGameType != SGVOGT_FENCE )
		return;
	ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() );
	if ( pShadowSprite == 0 )
		return;
	const SFenceRPGStats *pStats = static_cast_gdb<const SFenceRPGStats*>( pRPG );
	const SFenceRPGStats::SSegmentRPGStats *pOwn = 0;
	for ( int i = 0; i < pStats->stats.size(); ++i )
	{
		if ( pStats->stats[i].nIndex == nOwnFrame )
			pOwn = &pStats->stats[i];
	}
	const CVec2 vMiddle = FenceFootprintMiddle( pStats, nOwnFrame );
	const bool bAlongX = pOwn != 0 && pOwn->passability.GetSizeX() > pOwn->passability.GetSizeY();
	CVec3 vBase, vAlong;
	AI2Vis( &vBase, vMiddle.x, vMiddle.y, 0 );
	AI2Vis( &vAlong, bAlongX ? 1.0f : 0, bAlongX ? 0 : 1.0f, 0 );
	Normalize( &vAlong );
	pShadowSprite->SetGroundCast( true, pVisObj->GetPosition() - vTurnShift + vBase, vAlong );
}
// What stands a fence's segment of sprite index nFrame, drawn turned by nStep
// quarter turns, on the footprint of its own segment nOwnFrame (world units):
// a 2003 segment's zero cross lies at one end of its footprint (the first
// cell), so the turned one is moved by what puts its footprint's middle on the
// own one's.
static CVec3 FenceShift( const SFenceRPGStats *pStats, const int nOwnFrame, const int nFrame, const int nStep )
{
	CVec3 vShift( VNULL3 );
	if ( nStep != 0 )
	{
		const CVec2 vOwn = FenceFootprintMiddle( pStats, nOwnFrame );
		CVec2 vDrawn = FenceFootprintMiddle( pStats, nFrame );
		for ( int i = 0; i < nStep; ++i )
			vDrawn = CVec2( vDrawn.y, -vDrawn.x );					// turned back, (x, y) -> (y, -x)
		AI2Vis( &vShift, vOwn.x - vDrawn.x, vOwn.y - vDrawn.y, 0 );
	}
	return vShift;
}
// Draws it for the camera step (Remastered, Main/CameraTurn.h), each kind by
// the shortest path (docs/superpowers/specs/2026-10-26-camera-turn-design.md,
// S03), with no new pictures:
// - a terra object lies flat on the ground: its picture turns as the ground
//   does, and so does its shadow;
// - an object (flora, a prop) on a footprint a quarter turn keeps (square or
//   none) is its own picture, as M005 turns thin and small buildings; on a
//   longer rectangle its picture is mirrored at an odd step, which lays it on
//   the turned footprint (its shadow kept, as M005's mirrored sprites keep it);
// - a prop whose turns bk-views drew (`<folder>_r<k>`) shows its shape turned,
//   not mirrored (M006 round 3);
// - a fence segment shows the segment of its direction turned by the step.
// The sun stays in the world (M006 round 2), at its turn of the mission
// (SunTurn.h): what an object shows of it goes by the light index, the step
// plus the sun's turn (with the sun where 2003 had it, the step). The shadow
// an object casts is the step-0 shadow of the object as it stands in the world
// turned back by the sun's turn (its own picture's or segment's under the 2003
// sun; a prop of four sides, a prop bk-views turned and a fence have that
// turn's), at its place, laid on the ground turned with it by the light index,
// as a terra object is; an object (flora, a prop) shows its picture lit by
// that light where the data holds one (ShowPicture).
// At step 0 under the 2003 sun each is drawn as in 2003.
void CMOObject::ApplyCameraTurn()
{
	ISpriteVisObj *pSprite = dynamic_cast<ISpriteVisObj*>( pVisObj.GetPtr() );
	if ( pSprite == 0 || pRPG == 0 )
		return;
	const int nLight = NCameraTurn::LightIndex( nCameraTurn );
	switch ( DrawnType() )
	{
		case SGVOGT_TERRAOBJ:
			pSprite->SetScreenTurn( nCameraTurn, false );
			if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() ) )
				pShadowSprite->SetScreenTurn( nLight, false );
			break;
		case SGVOGT_OBJECT:
			if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() ) )
			{
				pShadowSprite->SetScreenTurn( nLight, false );
				// A tree or a bush is round about its upright. Where its picture
				// hides most of its 2003 shadow (a bush: the sprite is a sliver
				// beside it), the shadow laid turned is the one that picture casts
				// (ISpriteVisObj::SetRoundCast), not the sliver turned and filled.
				pShadowSprite->SetRoundCast( NCameraTurn::IsFlora( pDesc->szPath ), NCameraTurn::FloraBodyBehind( pDesc->szPath ) );
			}
			if ( NCameraTurn::IsFourSided( pDesc->szPath ) )
			{
				// A prop the 2003 data shows from four sides as variants `01` to
				// `04`, each the one before turned by (x, y) -> (-y, x) (bench,
				// France fence, the wooden columns), draws its variant of
				// turn DrawnTurn( its own facing, step ), as a building does, and
				// casts the shadow of the variant it is with the world turned back
				// by the sun's turn (its own facing's under the 2003 sun).
				const int nOwnTurn = NCameraTurn::FacingCounts() ? nFacing : 0;
				const int nTurn = NCameraTurn::DrawnTurn( nOwnTurn, nCameraTurn );
				if ( nTurn == nShownTurn && nLight == nShownLight )
					break;
				nShownTurn = nTurn;
				ShowPicture( NCameraTurn::FourSidedPath( pDesc->szPath, nTurn ) );
				IVisObjBuilder *pVOB = GetSingleton<IVisObjBuilder>();
				if ( pShadow )
				{
					const std::string szShadowSide = NCameraTurn::FourSidedPath( pDesc->szPath, NCameraTurn::LaidShadowTurn( nTurn, nLight ) );
					if ( !pVOB->ChangeObject( pShadow, ( szShadowSide + ( nSeason == 1 ? "\\1ws" : "\\1s" ) ).c_str(), 0, SGVOT_SPRITE ) )
						pVOB->ChangeObject( pShadow, ( szShadowSide + "\\1s" ).c_str(), 0, SGVOT_SPRITE );
					szShownShadow = szShadowSide == pDesc->szPath ? "" : szShadowSide;
				}
				const NTimer::STime currTime = GetSingleton<IGameTimer>()->GetGameTime();
				pVisObj->Update( currTime, true );
				if ( pShadow )
					pShadow->Update( currTime, true );
			}
			else if ( ( nCameraTurn != 0 && HasTurns( pDesc->szPath, nCameraTurn ) ) || bStands )
			{
				// A standing terra object (a rock, Create) comes this way at step 0
				// too: under a turned sun it shows turn 0 lit by that light
				// (`<folder>_r0_l<l>`), where a prop shows its 2003 picture.
				// A prop whose turns bk-views drew (`<folder>_r<k>`, every prop's
				// full 3D model): its shape turned, never its picture mirrored
				// (M006 round 3), lit by the world's sun where `_r<k>_l<l>` is
				// there. That pack holds the shadow the model casts under that
				// light, drawn as it lies: the 2003 shadow turned with the ground
				// is another shape's (the artist's picture), and the hull its fill
				// closes stood off the model as a dark slab.
				// A rock stands turned by its own facing too (its map Direction, the
				// Map Editor's Q and E), as a building does: its model's views hold
				// every turn under every light.
				const int nTurn = bStands ? NCameraTurn::DrawnTurn( NCameraTurn::FacingCounts() ? nFacing : 0, nCameraTurn ) : nCameraTurn;
				const std::string szModel = NCameraTurn::LitModelPath( pDesc->szPath, nTurn, nLight, NTurnPreload::Exists );
				// Its shadow alone (`_r<k>_s<l>`, the model flattened on the ground
				// along the Game's sun, as a vehicle's) is taken before it. Where
				// the data holds neither, the step-0 shadow of the turn it is with
				// the world turned back by the sun's turn (its own 2003 shadow
				// under the 2003 sun), laid on the ground turned by the light index.
				const std::string szCast = NCameraTurn::ShadowModelPath( pDesc->szPath, nTurn, nLight, NTurnPreload::Exists );
				const bool bSunLit = szModel != NCameraTurn::ModelPath( pDesc->szPath, nTurn, NTurnPreload::Exists );
				const bool bAsItLies = !szCast.empty() || bSunLit;
				const std::string szShadowFolder = !szCast.empty() ? szCast : bSunLit ? szModel :
					NCameraTurn::ModelPath( pDesc->szPath, NCameraTurn::LaidShadowTurn( nTurn, nLight ), NTurnPreload::Exists );
				ShowShadow( szShadowFolder );
				if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() ) )
					pShadowSprite->SetScreenTurn( bAsItLies ? 0 : nLight, false );
				pSprite->SetScreenTurn( 0, false );
				if ( nTurn == nShownTurn && nLight == nShownLight )
					break;
				nShownTurn = nTurn;
				ShowPicture( szModel );
				pVisObj->Update( GetSingleton<IGameTimer>()->GetGameTime(), true );
			}
			else
			{
				const CArray2D<BYTE> &passability = static_cast_gdb<const SStaticObjectRPGStats*>( pRPG )->GetPassability();
				const bool bRectangle = passability.GetSizeX() != passability.GetSizeY() && passability.GetSizeX() * passability.GetSizeY() != 0;
				// Its own picture (step 0, or a prop bk-views drew no turns of).
				// Under a turned sun its shadow is the one cast alone for its turn
				// 0 under that light where the data holds it (a prop bk-views
				// turned, at step 0), else the step-0 shadow of the turn it is
				// with the world turned back by the sun's turn (its own where the
				// data holds no turns), laid turned by the light index.
				const std::string szCast = NCameraTurn::ShadowModelPath( pDesc->szPath, 0, nLight, NTurnPreload::Exists );
				ShowShadow( !szCast.empty() ? szCast : NCameraTurn::ModelPath( pDesc->szPath, NCameraTurn::LaidShadowTurn( 0, nLight ), NTurnPreload::Exists ) );
				if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() ) )
					pShadowSprite->SetScreenTurn( szCast.empty() ? nLight : 0, false );
				pSprite->SetScreenTurn( 0, bRectangle && ( nCameraTurn & 1 ) != 0 );
				// A fir whose boughs reach the ground has its zero cross at their
				// front edge, and its body behind it (NCameraTurn::FloraBodyBehind).
				// Drawn at the cross at every step, the body turned about the
				// cross with the camera and wandered over the ground against the
				// fences and houses beside it (review 2026-12-07: "tree positions
				// are still not fine"). The picture, and with it the shadow, moves
				// by what keeps the body on its step-0 ground point: nothing at
				// step 0, nothing for a kind that stands on its cross.
				const CVec3 vBodyShift = NCameraTurn::BodyShift( NCameraTurn::IsFlora( pDesc->szPath ) ? NCameraTurn::FloraBodyBehind( pDesc->szPath ) : 0, nCameraTurn );
				ShiftPicture( vBodyShift );
				ShiftShadow( vBodyShift );
				// A flora kind with a Remastered picture (`<folder>_rm`,
				// NCameraTurn::RemasteredPath: the little winter fir with snow on
				// its boughs) shows it at every step and under every light while
				// the option is on, the 2003 picture again once it is off. It is
				// the 2003 picture's canvas and outline, so the shadow, the round
				// cast and the body's shift above stay as they are.
				const bool bFlora = NCameraTurn::IsFlora( pDesc->szPath );
				const std::string szOwn = bFlora ? NCameraTurn::RemasteredPath( pDesc->szPath, NTurnPreload::Exists ) : pDesc->szPath;
				if ( nLight != nShownLight || nShownTurn != 0 || ( bFlora && szOwn != szShownOwn ) )
				{
					nShownTurn = 0;
					szShownOwn = szOwn;
					if ( szOwn != pDesc->szPath )
					{
						ShowPicture( szOwn );
						pVisObj->Update( GetSingleton<IGameTimer>()->GetGameTime(), true );
						break;
					}
					// A prop with a kit model (a market stall, bk-views kit) shows the
					// model's turn 0 lit by a turned sun (`<folder>_r0_l<l>`), as at every
					// other step, and not its 2003 picture relit (`1_l<l>`): the stall is
					// one object at all four steps. No other prop has that folder.
					ShowPicture( NCameraTurn::LitModelPath( pDesc->szPath, 0, nLight, NTurnPreload::Exists ) );
					pVisObj->Update( GetSingleton<IGameTimer>()->GetGameTime(), true );
				}
			}
			break;
		case SGVOGT_FENCE:
			{
				ISpriteAnimation *pAnim = static_cast<ISpriteAnimation*>( static_cast<IObjVisObj*>( pSprite )->GetAnimation() );
				if ( nOwnFrame < 0 )
					nOwnFrame = pAnim->GetFrameIndex();
				const SFenceRPGStats *pStats = static_cast_gdb<const SFenceRPGStats*>( pRPG );
				const int nFrame = TurnedFenceFrame( pStats, nOwnFrame, nCameraTurn );
				// The segment drawn stands on its own footprint seen turned
				// (FenceShift).
				ShiftPicture( FenceShift( pStats, nOwnFrame, nFrame, nCameraTurn ) );
				const NTimer::STime currTime = GetSingleton<IGameTimer>()->GetGameTime();
				if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow.GetPtr() ) )
				{
					// Its shadow under light index 0 (the sun where the picture's
					// painter had it): the 2003 shadow of the segment drawn, at its
					// place. Under any other light the shadow the drawn picture casts
					// (ISpriteVisObj::SetGroundCast): the segment taken as upright on
					// the middle line of its own footprint, thrown on the ground by
					// the scene's sun, as a vehicle's is. The 2003 shadow of another
					// segment laid turned would not do: a wall along world x hides
					// its shadow at step 0, so its 2003 shadow is the sliver beside
					// its end, and a row of them turned lay as a row of blobs beside
					// the wall (review 2026-11-30: "The shadow should be a single
					// shadow").
					const bool bCast = nLight != 0;
					if ( bCast != bShadowCast )
					{
						IVisObjBuilder *pVOB = GetSingleton<IVisObjBuilder>();
						if ( pVOB->ChangeObject( pShadow, ( pDesc->szPath + ( bCast ? "\\1" : "\\1s" ) ).c_str(), 0, SGVOT_SPRITE ) )
							bShadowCast = bCast;
					}
					int nShadowFrame = nFrame;
					if ( bShadowCast )
					{
						pShadowSprite->SetScreenTurn( 0, false );
						PlaceFenceCast();
						ShiftShadow( vTurnShift );
					}
					else
					{
						const int nShadowTurn = NCameraTurn::LaidShadowTurn( nCameraTurn, nLight );
						nShadowFrame = TurnedFenceFrame( pStats, nOwnFrame, nShadowTurn );
						pShadowSprite->SetGroundCast( false, VNULL3, VNULL3 );
						pShadowSprite->SetScreenTurn( nLight, false );
						ShiftShadow( FenceShift( pStats, nOwnFrame, nShadowFrame, nShadowTurn ) );
					}
					ISpriteAnimation *pShadowAnim = static_cast<ISpriteAnimation*>( static_cast_ptr<IObjVisObj*>(pShadow)->GetAnimation() );
					if ( pShadowAnim->GetFrameIndex() != nShadowFrame )
						pShadowAnim->SetFrameIndex( nShadowFrame );
					pShadow->Update( currTime, true );
				}
				if ( nFrame == pAnim->GetFrameIndex() )
					break;
				pAnim->SetFrameIndex( nFrame );
				pVisObj->Update( currTime, true );
			}
			break;
	}
}
// Shows the picture of szFolder (a prop's or its side's folder), its season's
// where the data holds it, lit by the world's sun as the light index has it
// (the camera's step plus the sun's turn): `<pack>_l<light>` (bk-views relight,
// M006 round 2) where the data holds it, else the 2003 picture.
void CMOObject::ShowPicture( const std::string &szFolder )
{
	IVisObjBuilder *pVOB = GetSingleton<IVisObjBuilder>();
	const int nLight = NCameraTurn::LightIndex( nCameraTurn );
	const std::string szLit = NStr::Format( "_l%d", nLight );
	const std::string szPacks[2] = { szFolder + ( nSeason == 1 ? "\\1w" : "\\1" ), szFolder + "\\1" };
	for ( int i = 0; i < 2; ++i )
	{
		if ( nLight != 0 && StreamExists( szPacks[i] + szLit + ".san" ) &&
				 pVOB->ChangeObject( pVisObj, ( szPacks[i] + szLit ).c_str(), 0, SGVOT_SPRITE ) )
		{
			NTurnPreload::NoteDrawn( szPacks[i] + szLit );
			break;
		}
		if ( pVOB->ChangeObject( pVisObj, szPacks[i].c_str(), 0, SGVOT_SPRITE ) )
		{
			NTurnPreload::NoteDrawn( szPacks[i] );
			break;
		}
	}
	nShownLight = nLight;
}
// Casts the shadow of szFolder (a prop's own folder or a turn of it), its
// season's where the data holds it; a folder without one keeps the shadow it
// has.
void CMOObject::ShowShadow( const std::string &szFolder )
{
	if ( pShadow == 0 || szFolder == ( szShownShadow.empty() ? pDesc->szPath : szShownShadow ) )
		return;
	IVisObjBuilder *pVOB = GetSingleton<IVisObjBuilder>();
	if ( !( nSeason == 1 && pVOB->ChangeObject( pShadow, ( szFolder + "\\1ws" ).c_str(), 0, SGVOT_SPRITE ) ) &&
			 !pVOB->ChangeObject( pShadow, ( szFolder + "\\1s" ).c_str(), 0, SGVOT_SPRITE ) )
		return;
	szShownShadow = szFolder == pDesc->szPath ? "" : szFolder;
	pShadow->Update( GetSingleton<IGameTimer>()->GetGameTime(), true );
}
// The packs ShowPicture takes for szFolder under light index nLight.
static void PreloadPicture( const std::string &szFolder, const int nSeason, const int nLight )
{
	const std::string szPacks[2] = { szFolder + ( nSeason == 1 ? "\\1w" : "\\1" ), szFolder + "\\1" };
	for ( int i = 0; i < 2; ++i )
	{
		if ( nLight != 0 && StreamExists( szPacks[i] + NStr::Format( "_l%d", nLight ) + ".san" ) &&
				 NTurnPreload::Warm( szPacks[i] + NStr::Format( "_l%d", nLight ) ) )
			break;
		if ( NTurnPreload::Warm( szPacks[i] ) )
			break;
	}
}
// Brings the picture a flora or prop shows at camera step nStep into the
// shared caches (NTurnPreload), as ApplyCameraTurn picks it. Terra objects
// and fences show their own packs at every step, and step 0 is the picture
// it was made with.
void CMOObject::PreloadCameraTurn( const int nStep )
{
	if ( DrawnType() != SGVOGT_OBJECT || pRPG == 0 || nStep == 0 )
		return;
	const int nLight = NCameraTurn::LightIndex( nStep );
	if ( NCameraTurn::IsFourSided( pDesc->szPath ) )
		PreloadPicture( NCameraTurn::FourSidedPath( pDesc->szPath, NCameraTurn::DrawnTurn( NCameraTurn::FacingCounts() ? nFacing : 0, nStep ) ), nSeason, nLight );
	else if ( HasTurns( pDesc->szPath, nStep ) )
	{
		// A rock's turn there is its own facing's too (ApplyCameraTurn).
		const int nTurn = bStands ? NCameraTurn::DrawnTurn( NCameraTurn::FacingCounts() ? nFacing : 0, nStep ) : nStep;
		const std::string szModel = NCameraTurn::LitModelPath( pDesc->szPath, nTurn, nLight, NTurnPreload::Exists );
		PreloadPicture( szModel, nSeason, nLight );
		// Its shadow there (ShowShadow): its shadow alone, else the turn's own
		// where it is lit by the world's sun, else the laid turn's.
		const std::string szCast = NCameraTurn::ShadowModelPath( pDesc->szPath, nTurn, nLight, NTurnPreload::Exists );
		const std::string szLaid = NCameraTurn::ModelPath( pDesc->szPath, NCameraTurn::LaidShadowTurn( nTurn, nLight ), NTurnPreload::Exists );
		const std::string szShadowFolder = !szCast.empty() ? szCast : szModel != NCameraTurn::ModelPath( pDesc->szPath, nTurn, NTurnPreload::Exists ) ? szModel :
			szLaid != pDesc->szPath ? szLaid : "";
		if ( !szShadowFolder.empty() && !( nSeason == 1 && NTurnPreload::Warm( szShadowFolder + "\\1ws" ) ) )
			NTurnPreload::Warm( szShadowFolder + "\\1s" );
	}
	else
		PreloadPicture( NCameraTurn::IsFlora( pDesc->szPath ) ? NCameraTurn::RemasteredPath( pDesc->szPath, NTurnPreload::Exists ) : pDesc->szPath, nSeason, nLight );
}
void CMOObject::SetCameraTurn( const int nTurn, IVisObjBuilder *pVOB )
{
	nCameraTurn = nTurn;
	ApplyCameraTurn();
}
void CMOObject::Visit( IMapObjVisitor *pVisitor )
{
	pVisitor->VisitSprite( pVisObj, DrawnType(), pDesc->eVisType );
	if ( pShadow ) 
		pVisitor->VisitSprite( pShadow, SGVOGT_SHADOW, SGVOT_SPRITE );
}
int CMOObject::operator&( IStructureSaver &ss )
{
	CSaverAccessor saver = &ss;
	saver.AddTypedSuper( 1, static_cast<SMapObject*>(this) );
	saver.Add( 2, &bDead );
	saver.Add( 3, &szFlagSide );
	if ( !szFlagSide.empty() )
		saver.Add( 4, &nMarkerID );
	// A fence saved at a turned step shows a turned segment, anything saved
	// under a turned sun its light and that sun's shadow; at the 2003 view under
	// the 2003 sun nothing new is written.
	if ( saver.IsReading() || nCameraTurn != 0 || nFacing != 0 || nShownLight != 0 || !szShownShadow.empty() || !( vShadowShift == VNULL3 ) || bShadowCast || bStands )
	{
		saver.Add( 5, &nCameraTurn );
		saver.Add( 6, &nOwnFrame );
		saver.Add( 7, &nSeason );
		saver.Add( 8, &nShownTurn );
		saver.Add( 9, &nFacing );
		saver.Add( 10, &vTurnShift );
		saver.Add( 11, &nShownLight );
		saver.Add( 12, &szShownShadow );
		saver.Add( 13, &vShadowShift );
		saver.Add( 14, &bShadowCast );
		saver.Add( 15, &bStands );
	}
	if ( saver.IsReading() ) 
		FillActions();
	return 0;
}
bool CMOObject::AddAction( int nAction )
{
	if ( nAction > 63 ) 
		return false;
	const int nIndex = nAction >> 5;
	actions[nIndex] |= 1UL << ( nAction - nIndex*32 );
	return true;
}
void CMOObject::FillActions()
{
	actions[0] = actions[1] = 0;
}
// A prop's wDir is its map Direction, which the AI passes on (the 2003 AI
// passed 0): a prop of four sides draws the side of its facing by it
// (ApplyCameraTurn); every prop's sprites stay at direction 0, as 2003 had
// them.
void CMOObject::SetPlacement( const CVec3 &vPos, const WORD &wDir )
{
	const WORD wSpriteDir = DrawnType() == SGVOGT_OBJECT ? 0 : wDir;
	pVisObj->SetPlacement( vPos + vTurnShift, wSpriteDir );
	if ( pShadow )
		pShadow->SetPlacement( vPos + vShadowShift, wSpriteDir );
	PlaceFenceCast();
	if ( DrawnType() == SGVOGT_OBJECT && NCameraTurn::Facing( wDir ) != nFacing )
	{
		nFacing = NCameraTurn::Facing( wDir );
		ApplyCameraTurn();
	}
	if ( !szFlagSide.empty() )
	{
		IUIScreen *pUIScreen = GetSingleton<IScene>()->GetMissionScreen();
		if ( pUIScreen )
		{
			if ( IUIMiniMap *pUIMiniMap = checked_cast<IUIMiniMap*>( pUIScreen->GetChildByID( 20000 ) ) )
			{
				pUIMiniMap->AddMarker( szFlagSide + "Flag", CVec2(vPos.x, vPos.y), true, nMarkerID, GetSingleton<IGameTimer>()->GetAbsTime(), 0, false );
			}
		}
	}
}
void CMOObject::GetPlacement( CVec3 *pvPos, WORD *pwDir )
{
	*pvPos = pVisObj->GetPosition() - vTurnShift;
	*pwDir = pVisObj->GetDirection();
}
void CMOObject::GetStatus( struct SMissionStatusObject *pStatus ) const
{
	pStatus->nScenarioIndex = -1;
	pStatus->dwIconsStatus = 0;
	pStatus->dwPlayer = -1;
	pStatus->params[0] = PackParams( MINT(fHP * pRPG->fMaxHP), MINT(pRPG->fMaxHP) );
	pStatus->params[1] = 0;
	pStatus->params[2] = 0;
	pStatus->params[3] = 0;
	if ( IText *pName = GetLocalName() ) 
		NPlatform::CopyWordStringToWide( pStatus->pszName, sizeof(pStatus->pszName) / sizeof(pStatus->pszName[0]), pName->GetString() );
	else
	{
		static std::wstring szName;
		NStr::ToUnicode( &szName, pDesc->szKey );
		NPlatform::CopyWideToWide( pStatus->pszName, sizeof(pStatus->pszName) / sizeof(pStatus->pszName[0]), szName.c_str() );
	}
	Zero( pStatus->weaponstats );
	Zero( pStatus->armors );
}
void CMOObject::GetActions( CUserActions *pActions, EActionsType eActions ) const
{
	if ( const CUserActions *pUserActions = pRPG->GetUserActions(eActions == IMapObj::ACTIONS_BY) ) 
		*pActions = *pUserActions;
	else if ( eActions == IMapObj::ACTIONS_WITH ) 
	{
		pActions->SetAction( USER_ACTION_ATTACK );
		pActions->SetAction( USER_ACTION_MOVE );
		pActions->SetAction( USER_ACTION_UNKNOWN );
		if ( pDesc->eGameType == SGVOGT_BRIDGE ) 
		{
			if ( fHP < 0 ) 
				pActions->SetAction( USER_ACTION_ENGINEER_BUILD_BRIDGE );
			else if ( fHP < 1 ) 
				pActions->SetAction( USER_ACTION_ENGINEER_REPAIR_BUILDING );
		}
	}
}
// A prop's placement.dir is its map Direction, as for SetPlacement: the Map
// Editor's turn of a prop of four sides redraws its side here.
void CMOObject::AIUpdatePlacement( const SAINotifyPlacement &placement, const NTimer::STime &currTime, IScene *pScene )
{
	CVec3 vPos;
	AI2Vis( &vPos, placement.center.x, placement.center.y, placement.z );
	if ( DrawnType() == SGVOGT_OBJECT )
	{
		pVisObj->SetDirection( 0 );
		if ( NCameraTurn::Facing( placement.dir ) != nFacing )
		{
			nFacing = NCameraTurn::Facing( placement.dir );
			ApplyCameraTurn();
		}
	}
	else
		pVisObj->SetDirection( placement.dir );
	pScene->MoveObject( pVisObj, vPos + vTurnShift );
	pVisObj->Update( currTime, true );
	PlaceFenceCast();
	if ( pShadow )
	{
		pScene->MoveObject( pShadow, vPos + vShadowShift );
		pShadow->Update( currTime, true );
	}
}
inline int GetObjectDamageState( float fHP )
{
	if ( fHP > 0.5f )
		return 0;
	else if ( fHP > 0.0f )
		return 1;
	else
		return 2;
}
void CMOObject::UpdateModelWithHP( const float fNewHP, IVisObjBuilder *pVOB )
{
	if ( (fHP == -1) && (fNewHP == 1) )		// bridge segment was built
		pVisObj->SetOpacity( 0xff );
	const int nOldState = GetObjectDamageState( fHP );
	const int nNewState = GetObjectDamageState( fNewHP );
	if ( nNewState != nOldState )
	{
		if ( (pDesc->eVisType == SGVOT_SPRITE) && (pDesc->eGameType == SGVOGT_BUILDING) )
		{
			pVOB->ChangeObject( pVisObj, NStr::Format( "%s\\%d", pDesc->szPath.c_str(), nNewState + 1 ), 0, SGVOT_SPRITE );
			if ( pShadow )
				pVOB->ChangeObject( pShadow, NStr::Format( "%s\\%ds", pDesc->szPath.c_str(), nNewState + 1 ), 0, SGVOT_SPRITE );
		}
	}
}
bool CMOObject::AIUpdateRPGStats( const SAINotifyRPGStats &stats, IVisObjBuilder *pVOB, IScene * pScene )
{
	const float fNewHP = stats.fHitPoints / pRPG->fMaxHP;
	UpdateModelWithHP( fNewHP, pVOB );
	if ( fHP != fNewHP ) 
	{
		ISceneIconBar *pBar = static_cast<ISceneIconBar*>( static_cast_ptr<IObjVisObj*>(pVisObj)->GetIcon( ICON_HP_BAR ) );
		if ( pBar )
		{
			pBar->SetLength( fHP );
			if ( fHP >= 0.5f )
			{
				const DWORD r = DWORD( ( 1.0f - fHP ) * 510.0f );
				pBar->SetColor( 0xff00ff00 | (r << 16) );
			}
			else
			{
				const DWORD g = DWORD( fHP * 510.0f );
				pBar->SetColor( 0xffff0000 | (g << 8) );
			}
		}
	}
	fHP = fNewHP;
	return fNewHP > 0;
}
void CMOObject::AIUpdateHit( const struct SAINotifyHitInfo &hit, const NTimer::STime &currTime, IScene *pScene, IVisObjBuilder *pVOB )
{
	if ( hit.wShell >= hit.pWeapon->shells.size() )
		return;
	const SWeaponRPGStats::SShell &shell = hit.pWeapon->shells[hit.wShell];
	const CVec3 &vPos = pVisObj->GetPosition();
	PlayEffect( *GetHitEffect(hit, shell), vPos, currTime, false, pScene, pVOB, 0, SFX_MIX_IF_TIME_EQUALS, SAM_ADD_N_FORGET, ESCT_COMBAT );
}
int CMOObject::AIUpdateActions( const struct SAINotifyAction &action, const NTimer::STime &currTime, IVisObjBuilder *pVOB, IScene *pScene, interface IClientAckManager *pAckManager )
{
	switch ( action.typeID ) 
	{
		case ACTION_NOTIFY_SILENT_DEATH:
			if ( (pDesc->eGameType == SGVOGT_OBJECT) || (pDesc->eGameType == SGVOGT_FENCE) )
			{
				if ( pRPG && pVisObj ) 
				{
					const SStaticObjectRPGStats *pRPGStats = static_cast_gdb<const SStaticObjectRPGStats*>( pRPG );
					const NTimer::STime timeEffect = Min( action.time, currTime );
					const NTimer::STime timePassed = currTime - timeEffect;
					PlayEffect( pRPGStats->szEffectDeath, pVisObj->GetPosition(), timeEffect, false, pScene, pVOB, timePassed );
				}
			}
			bDead = true;
			break;
		case ACTION_NOTIFY_DIE:
			if ( !bDead && ((pDesc->eGameType == SGVOGT_OBJECT) || (pDesc->eGameType == SGVOGT_FENCE)) )
			{
				if ( pRPG && pVisObj ) 
				{
					const SStaticObjectRPGStats *pRPGStats = static_cast_gdb<const SStaticObjectRPGStats*>( pRPG );
					const NTimer::STime timeEffect = Min( action.time, currTime );
					const NTimer::STime timePassed = currTime - timeEffect;
					PlayEffect( pRPGStats->szEffectExplosion, pVisObj->GetPosition(), timeEffect, false, pScene, pVOB, timePassed );
				}
			}
			break;
		case ACTION_NOTIFY_CHANGE_FRAME_INDEX:
			{
				// A fence's new segment (it was damaged) as the camera step shows it.
				if ( pDesc->eGameType == SGVOGT_FENCE )
				{
					nOwnFrame = action.nParam;
					ApplyCameraTurn();
					break;
				}
				const int nFrame = action.nParam;
				static_cast<ISpriteAnimation*>(static_cast_ptr<IObjVisObj*>(pVisObj)->GetAnimation())->SetFrameIndex( nFrame );
				pVisObj->Update( currTime, true );
				if ( pShadow ) 
				{
					static_cast<ISpriteAnimation*>(static_cast_ptr<IObjVisObj*>(pShadow)->GetAnimation())->SetFrameIndex( nFrame );
					pShadow->Update( currTime, true );
				}
			}
			break;
		case ACTION_NOTIFY_SIDE_CHANGED:
			for ( CPtr<IPlayerScenarioInfoIterator> pIt = GetSingleton<IScenarioTracker>()->CreatePlayerScenarioInfoIterator();
				    !pIt->IsEnd(); pIt->Next() )
			{
				IPlayerScenarioInfo *pPlayer = pIt->Get();
				if ( pPlayer->GetDiplomacySide() == action.nParam ) 
				{
					IPlayerScenarioInfo *pUserPlayer = GetSingleton<IScenarioTracker>()->GetUserPlayer();
					std::string szFlagName = pPlayer->GetGeneralSide();
					NStr::ToLower( szFlagName );
					if ( IUIMiniMap *pUIMiniMap = checked_cast<IUIMiniMap*>( pScene->GetMissionScreen()->GetChildByID( 20000 ) ) )
					{
						WORD wCircleColor;
						std::string szSoundName;
						if ( action.nParam == pUserPlayer->GetDiplomacySide() )
						{
							wCircleColor = 0xF0F0;
							szSoundName = "Int_completed";
						}
						else if ( action.nParam == 2 )
						{
							wCircleColor = 0xF00F;
							szSoundName = IsFriend() ? "Int_failed" : "Int_information";
						}
						else
						{
							wCircleColor = 0xFF00;
							szSoundName = IsNeutral() ? "Int_failed" : "Int_flag_captured";
						}
						CVec3 vPos;
						WORD wDir;
						GetPlacement( &vPos, &wDir );
						pUIMiniMap->RemoveMarker( nMarkerID );
						pUIMiniMap->AddMarker( szFlagName + "Flag", CVec2( vPos.x, vPos.y ), true, nMarkerID, GetSingleton<IGameTimer>()->GetAbsTime(), 0, false );
						pUIMiniMap->AddCircle( CVec2( vPos.x, vPos.y ), fWorldCellSize * 16.0f, MMC_STYLE_MIXED, wCircleColor, GetSingleton<IGameTimer>()->GetAbsTime(), 5000, false, 0 );
						pUIMiniMap->AddCircle( CVec2( vPos.x, vPos.y ), fWorldCellSize * 8.0f, MMC_STYLE_MIXED, wCircleColor, GetSingleton<IGameTimer>()->GetAbsTime(), 5000, false, 0 );
						pScene->AddSound( szSoundName.c_str(), VNULL3, SFX_INTERFACE, SAM_ADD_N_FORGET );
					}
					if ( action.nParam == 2 )
						SetDiplomacy( EDI_NEUTRAL );
					else if ( action.nParam == pUserPlayer->GetDiplomacySide() )
						SetDiplomacy( EDI_FRIEND );
					else
						SetDiplomacy( EDI_ENEMY );
					szFlagName = "Flag_" + szFlagName;
					if ( const SGDBObjectDesc *pNewDesc = GetSingleton<IObjectsDB>()->GetDesc(szFlagName.c_str()) )
					{
						const std::string szFlagFileName = pNewDesc->szPath + "\\1";
						if ( pVOB->ChangeObject(pVisObj, szFlagFileName.c_str(), 0, SGVOT_SPRITE) )
						{
							pDesc = pNewDesc;
							pRPG = NGDB::GetRPGStats<SObjectBaseRPGStats>( pDesc );
							pVisObj->Update( currTime, true );
							if ( pShadow )
							{
								pVOB->ChangeObject( pShadow, (szFlagFileName + "s").c_str(), 0, SGVOT_SPRITE );
								pShadow->Update( currTime, true );
							}
						}
					}
					break;
				}
			}
			break;
	}
	if ( (pDesc->eGameType == SGVOGT_FENCE) && ((action.typeID == ACTION_NOTIFY_SILENT_DEATH) || (action.typeID == ACTION_NOTIFY_DIE)) ) 
	{
		pScene->RemoveObject( pVisObj );
		pScene->AddObject( pVisObj, SGVOGT_TERRAOBJ, pDesc );
	}

	return 0;
}
