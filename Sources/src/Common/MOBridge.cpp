#include "StdAfx.h"

#include "MOBridge.h"

#include "../GameTT/iMission.h"
#include "Actions.h"
#include "PlayEffect.h"
#include "../Formats/fmtTerrain.h"
#include "../Main/CameraTurn.h"
inline int GetBridgeDamageState( float fHP )
{
	if ( fHP > 0.5f )
		return 0;
	else if ( fHP > 0.0f )
		return 1;
	else
		return 2;
}
// The live spans, the newest first. The Game's world and the Map Editor's make
// and drop them on the one thread that draws.
static CMOBridgeSpan *pLiveSpans = 0;
CMOBridgeSpan::CMOBridgeSpan()
	: nSpanType( 0 ), nCameraTurn( 0 ), nShownLight( 0 ), nOwnSpan( 0 ), vPlacement( VNULL3 ), wPlacementDir( 0 ), bPlaced( false ), bRecall( false ), pNextLive( pLiveSpans ), pPrevLive( 0 )
{
	if ( pLiveSpans )
		pLiveSpans->pPrevLive = this;
	pLiveSpans = this;
}
CMOBridgeSpan::~CMOBridgeSpan()
{
	if ( pPrevLive )
		pPrevLive->pNextLive = pNextLive;
	else
		pLiveSpans = pNextLive;
	if ( pNextLive )
		pNextLive->pPrevLive = pPrevLive;
}
bool CMOBridgeSpan::Create( IRefCount *_pAIObj, const SGDBObjectDesc *pDesc, int nSeason, int nFrameIndex, float fHP, interface IVisObjBuilder *pVOB, IObjectsDB *pGDB )
{
	const SBridgeRPGStats *pRPG = NGDB::GetRPGStats<SBridgeRPGStats>( pGDB, pDesc );
	if ( pRPG->IsBeginIndex(nFrameIndex) ) 
		nSpanType = 0;
	else if ( pRPG->IsLineIndex(nFrameIndex) ) 
		nSpanType = 1;
	else if ( pRPG->IsEndIndex(nFrameIndex) ) 
		nSpanType = 2;
	const SBridgeRPGStats::SSpan &span = pRPG->GetSpanStats( nFrameIndex );
	pSlab = CreateObject<SMapObject>( MISSION_MO_OBJECT );
	if ( pSlab->Create(0, pDesc, nSeason, span.nSlab, fHP, pVOB, pGDB) == false ) 
		pSlab = 0;
	if ( pSlab && pSlab->pVisObj ) 
		checked_cast<IObjVisObj*>(pSlab->pVisObj.GetPtr())->SetPriority( 90 );

	pBackGirder = CreateObject<SMapObject>( MISSION_MO_OBJECT );
	if ( pBackGirder->Create(0, pDesc, nSeason, span.nBackGirder, fHP, pVOB, pGDB) == false )
		pBackGirder = 0;

	pFrontGirder = CreateObject<SMapObject>( MISSION_MO_OBJECT );
	if ( pFrontGirder->Create(0, pDesc, nSeason, span.nFrontGirder, fHP, pVOB, pGDB) == false )
		pFrontGirder = 0;
	pAIObj = _pAIObj;
	nIndex = nFrameIndex;
	nOwnSpan = nFrameIndex;
	nCameraTurn = NCameraTurn::Step();
	return pSlab != 0;
}
int CMOBridgeSpan::operator&( IStructureSaver &ss )
{
	CSaverAccessor saver = &ss;
	saver.AddTypedSuper( 1, static_cast<SBridgeSpanObject*>(this) );
	saver.Add( 2, &nSpanType );
	// A span saved at a turned step or under a turned sun: at the 2003 view
	// under the 2003 sun nothing new is written.
	if ( saver.IsReading() || nCameraTurn != 0 || nShownLight != 0 )
	{
		saver.Add( 3, &nCameraTurn );
		saver.Add( 4, &nOwnSpan );
		saver.Add( 5, &vPlacement );
		saver.Add( 6, &wPlacementDir );
		// A save from before the sun turned holds none: the step's.
		if ( saver.IsReading() )
			nShownLight = nCameraTurn;
		saver.Add( 7, &nShownLight );
		// Read from a save of the 2003 view, the span holds neither its
		// placement nor its span (Recall).
		if ( saver.IsReading() )
		{
			bPlaced = nCameraTurn != 0 || nShownLight != 0;
			bRecall = !bPlaced;
		}
	}
	return 0;
}
int CMOBridgeSpan::GetSpanStatsIndex( const int nDamageState ) const
{
	const SBridgeRPGStats *pRPGStats = static_cast<const SBridgeRPGStats *>( GetRPG() );
	switch ( nSpanType ) 
	{
		case 0: return pRPGStats->GetRandomBeginIndex( -1, nDamageState );
		case 1: return pRPGStats->GetRandomLineIndex( -1, nDamageState );
		case 2: return pRPGStats->GetRandomEndIndex( -1, nDamageState );
	}
	return -1;
}
const SBridgeRPGStats::SSpan& CMOBridgeSpan::GetSpanStats( const int nDamageState ) const
{
	const SBridgeRPGStats *pRPGStats = static_cast<const SBridgeRPGStats *>( GetRPG() );
	return pRPGStats->GetSpanStats( GetSpanStatsIndex(nDamageState), nDamageState );
}
void CMOBridgeSpan::SetPlacement( const CVec3 &vPos, const WORD &wDir )
{
	vPlacement = vPos;
	wPlacementDir = wDir;
	bPlaced = true;
	bRecall = false;
	const SBridgeRPGStats *pRPGStats = static_cast<const SBridgeRPGStats *>( GetRPG() );
	const SBridgeRPGStats::SSpan &span = pRPGStats->GetSpanStats( nIndex, GetBridgeDamageState(pSlab->fHP) );
	pSlab->SetPlacement( vPos, wDir );
	if ( pBackGirder )
		pBackGirder->SetPlacement( vPos + pRPGStats->GetSegmentStats(span.nBackGirder).vRelPos, wDir );
	if ( pFrontGirder )
		pFrontGirder->SetPlacement( vPos + pRPGStats->GetSegmentStats(span.nFrontGirder).vRelPos, wDir );
	if ( nCameraTurn != 0 || NCameraTurn::LightIndex( nCameraTurn ) != 0 )
	{
		ApplyCameraTurn( GetSingleton<IGameTimer>()->GetGameTime(), GetSingleton<IVisObjBuilder>() );
		// A line span laid in a turned view after the begin or the end span
		// beside it: those are laid again, now against it (JunctionShift).
		for ( CMOBridgeSpan *pSpan = nSpanType == 1 ? pLiveSpans : 0; pSpan != 0; pSpan = pSpan->pNextLive )
		{
			if ( pSpan != this && pSpan->nSpanType != 1 && ( pSpan->bPlaced || pSpan->bRecall ) && pSpan->pSlab != 0 && pSpan->GetDesc() == GetDesc() )
				pSpan->ApplyCameraTurn( GetSingleton<IGameTimer>()->GetGameTime(), GetSingleton<IVisObjBuilder>() );
		}
	}
}
void CMOBridgeSpan::GetPlacement( CVec3 *pvPos, WORD *pwDir )
{
	if ( pSlab ) 
		pSlab->GetPlacement( pvPos, pwDir );
}
const SGDBObjectDesc* CMOBridgeSpan::GetDesc() const { return pSlab->GetDesc(); }
const SHPObjectRPGStats* CMOBridgeSpan::GetRPG() const { return pSlab->GetRPG(); }
IRefCount* CMOBridgeSpan::GetAIObj() { return pAIObj; }
IRefCount* CMOBridgeSpan::GetParentAIObj() { return 0; }
bool CMOBridgeSpan::CanSelect() const { return false; }
void CMOBridgeSpan::GetStatus( struct SMissionStatusObject *pStatus ) const
{
	pSlab->GetStatus( pStatus );
}
void CMOBridgeSpan::GetActions( CUserActions *pActions, EActionsType eActions ) const
{
	pSlab->GetActions( pActions, eActions );
}
void CMOBridgeSpan::AIUpdatePlacement( const struct SAINotifyPlacement &placement, const NTimer::STime &currTime, IScene *pScene )
{
	pSlab->AIUpdatePlacement( placement, currTime, pScene );
	if ( pBackGirder ) 
		pBackGirder->AIUpdatePlacement( placement, currTime, pScene );
	if ( pFrontGirder ) 
		pFrontGirder->AIUpdatePlacement( placement, currTime, pScene );
}
template <class TAnim>
TAnim* GetAnim( IVisObj *pVisObj )
{
	return static_cast<TAnim*>( static_cast<IObjVisObj*>(pVisObj)->GetAnimation() );
}
void ChangeModel( SMapObject *pMO, const SGDBObjectDesc *pDesc, const SBridgeRPGStats::SSegmentRPGStats &segment, 
								  const float fNewHP, const NTimer::STime &currTime, IVisObjBuilder *pVOB )
{
	if ( pMO == 0 ) 
		return;
	const std::string szPartName = pDesc->szPath + "\\" + segment.szModel;
	pVOB->ChangeObject( pMO->pVisObj, szPartName.c_str(), 0, SGVOT_SPRITE );
	GetAnim<ISpriteAnimation>(pMO->pVisObj)->SetFrameIndex( segment.nFrameIndex );
	if ( fNewHP == 1 ) 
		pMO->pVisObj->SetOpacity( 0xff );
	pMO->pVisObj->Update( currTime, true );
	if ( pMO->pShadow ) 
	{
		if ( pVOB->ChangeObject(pMO->pShadow , (szPartName + "s").c_str(), 0, SGVOT_SPRITE) != false )
		{
			GetAnim<ISpriteAnimation>(pMO->pShadow)->SetFrameIndex( segment.nFrameIndex );
			pMO->pShadow->Update( currTime, true );
		}
		else
		{
			GetSingleton<IScene>()->RemoveObject( pMO->pShadow );
			pMO->pShadow = 0;
		}
	}
}
void CMOBridgeSpan::UpdateModelWithHP( const float fNewHP, const NTimer::STime &currTime, IVisObjBuilder *pVOB ) const
{
	const int nOldState = GetBridgeDamageState( pSlab->fHP );
	const int nNewState = GetBridgeDamageState( fNewHP );
	if ( nNewState != nOldState )
	{
		const SBridgeRPGStats *pRPGStats = static_cast<const SBridgeRPGStats *>( GetRPG() );
		nOwnSpan = GetSpanStatsIndex( nNewState );
		const SBridgeRPGStats::SSpan &span = pRPGStats->GetSpanStats( nOwnSpan, nNewState );
		ChangeModel( pSlab, pSlab->GetDesc(), pRPGStats->GetSegmentStats(span.nSlab), fNewHP, currTime, pVOB );
		ChangeModel( pBackGirder, pSlab->GetDesc(), pRPGStats->GetSegmentStats(span.nBackGirder), fNewHP, currTime, pVOB );
		ChangeModel( pFrontGirder, pSlab->GetDesc(), pRPGStats->GetSegmentStats(span.nFrontGirder), fNewHP, currTime, pVOB );
	}
	// The girders are picked as the span too (each maps to it), and the cursor
	// offers what the first picked part's HP allows: a girder left at the HP it
	// was made with offered no repair on a damaged bridge wherever it is drawn
	// over the deck, which a turned step does over much of a span.
	pSlab->fHP = fNewHP;
	if ( pBackGirder )
		pBackGirder->fHP = fNewHP;
	if ( pFrontGirder )
		pFrontGirder->fHP = fNewHP;
	if ( ( nCameraTurn != 0 || NCameraTurn::LightIndex( nCameraTurn ) != 0 ) && nNewState != nOldState )
		ApplyCameraTurn( currTime, pVOB );
}
bool CMOBridgeSpan::AIUpdateRPGStats( const struct SAINotifyRPGStats &stats, IVisObjBuilder *pVOB, IScene *pScene )
{
	UpdateModelWithHP( stats.fHitPoints / GetRPG()->fMaxHP, GetSingleton<IGameTimer>()->GetGameTime(), pVOB );
	return true;
}
void CMOBridgeSpan::AIUpdateHit( const struct SAINotifyHitInfo &hit, const NTimer::STime &currTime, IScene *pScene, IVisObjBuilder *pVOB )
{
	if ( const std::string *pEffectName = GetHitEffect(hit, hit.pWeapon->shells[hit.wShell]) ) 
	{
		CVec3 vPos = hit.explCoord;
		AI2Vis( &vPos );
		PlayEffect( *pEffectName, vPos, currTime, false, pScene, pVOB, 0, SFX_MIX_IF_TIME_EQUALS, SAM_ADD_N_FORGET, ESCT_COMBAT );
	}
}
void CMOBridgeSpan::Visit( IMapObjVisitor *pVisitor )
{
	pSlab->Visit( pVisitor );
	if ( pBackGirder ) 
		pBackGirder->Visit( pVisitor );
	if ( pFrontGirder ) 
		pFrontGirder->Visit( pVisitor );
}
// The footprint of a span's slab about the span's point (AI units, a tile
// is 32), turned by nStep quarter turns (x, y) -> (-y, x).
static CTRect<float> SpanFootprint( const SBridgeRPGStats *pRPG, const SBridgeRPGStats::SSpan &span, const int nStep )
{
	const SBridgeRPGStats::SSegmentRPGStats &slab = pRPG->GetSegmentStats( span.nSlab );
	CVec2 a( -slab.vOrigin.x, -slab.vOrigin.y );
	CVec2 b( slab.passability.GetSizeX() * 32.0f - slab.vOrigin.x, slab.passability.GetSizeY() * 32.0f - slab.vOrigin.y );
	for ( int k = 0; k < nStep; ++k )
	{
		a = CVec2( -a.y, a.x );
		b = CVec2( -b.y, b.x );
	}
	return CTRect<float>( Min( a.x, b.x ), Min( a.y, b.y ), Max( a.x, b.x ), Max( a.y, b.y ) );
}
static float Overlap( const CTRect<float> &a, const CTRect<float> &b )
{
	const float fWidth = Min( a.x2, b.x2 ) - Max( a.x1, b.x1 ), fHeight = Min( a.y2, b.y2 ) - Max( a.y1, b.y1 );
	if ( fWidth <= 0 || fHeight <= 0 )
		return 0;
	const float fBoth = fWidth * fHeight;
	return fBoth / ( a.Width() * a.Height() + b.Width() * b.Height() - fBoth );
}
// One part of the span drawn as the segment of the bridge kind at pDesc, at
// vPos (its shadow: ApplyCameraTurn).
static void DrawSegment( SMapObject *pMO, const SGDBObjectDesc *pDesc, const SBridgeRPGStats::SSegmentRPGStats &segment,
												 const CVec3 &vPos, const WORD wDir, const NTimer::STime &currTime, IVisObjBuilder *pVOB, const int nStep )
{
	if ( pMO == 0 )
		return;
	// Placed first: a sprite pack keeps the place it had when its picture was
	// last taken (Update), and the scene does not update a static object.
	pMO->SetPlacement( vPos, wDir );
	// At a turned step the pack without the bank painted for the 2003 view's
	// river, where the data holds it (NCameraTurn::BareSpanPath).
	const std::string szPartName = NCameraTurn::BareSpanPath( pDesc->szPath, segment.szModel, nStep ) + "\\" + segment.szModel;
	pVOB->ChangeObject( pMO->pVisObj, szPartName.c_str(), 0, SGVOT_SPRITE );
	GetAnim<ISpriteAnimation>( pMO->pVisObj )->SetFrameIndex( segment.nFrameIndex );
	pMO->pVisObj->Update( currTime, true );
}
// The span of the 2003 data that shows span nOwnSpan (damage state nState) of
// the bridge kind at *ppDesc turned by nStep quarter turns: at an odd step one
// of the kind's variant along the other axis (`_01` runs along x, `_02` along
// y), at the half turn one of its own. A line span (bLine) is shown by a line
// span, a begin or an end span by a begin or an end span: the one whose
// footprint best covers the own one's turned by the step, however little that
// is. A begin span's turned picture is up to three tiles longer or shorter
// than its own: under a floor of a half over all the spans, 72 of the 648
// shipped spans, states and steps found none and kept their own pictures,
// lying across the river (the winter asphalt bridge's begin span along x at
// step 3: 0.47 of the end span along y that shows it). *ppDesc, *ppRPG and
// *pnSpan take it; where the data holds no such span (a kind without its
// other variant) they keep the own span and false comes back.
static bool TurnedSpan( const SGDBObjectDesc **ppDesc, const SBridgeRPGStats **ppRPG, int *pnSpan, const int nOwnSpan, const int nState, const int nStep, const bool bLine )
{
	*pnSpan = nOwnSpan;
	if ( nStep == 0 )
		return true;
	const SGDBObjectDesc *pDesc = *ppDesc;
	const SBridgeRPGStats *pRPG = *ppRPG;
	const CTRect<float> rcOwn = SpanFootprint( pRPG, pRPG->GetSpanStats( nOwnSpan, nState ), nStep );
	const SGDBObjectDesc *pTurnedDesc = pDesc;
	const int nLength = pDesc->szKey.size();
	if ( ( nStep & 1 ) != 0 )
	{
		pTurnedDesc = 0;
		if ( nLength > 3 && pDesc->szKey.compare( nLength - 3, 2, "_0" ) == 0 && ( pDesc->szKey[nLength - 1] == '1' || pDesc->szKey[nLength - 1] == '2' ) )
			pTurnedDesc = GetSingleton<IObjectsDB>()->GetDesc( ( pDesc->szKey.substr( 0, nLength - 1 ) + ( pDesc->szKey[nLength - 1] == '1' ? "2" : "1" ) ).c_str() );
	}
	const SBridgeRPGStats *pTurnedRPG = pTurnedDesc ? NGDB::GetRPGStats<SBridgeRPGStats>( GetSingleton<IObjectsDB>(), pTurnedDesc ) : 0;
	if ( pTurnedRPG == 0 )
		return false;
	const SBridgeRPGStats::SDamageState &turned = pTurnedRPG->states[nState];
	std::vector<int> spans( bLine ? turned.lines : turned.begins );
	if ( !bLine )
		spans.insert( spans.end(), turned.ends.begin(), turned.ends.end() );
	float fBest = 0;
	bool bFound = false;
	for ( int i = 0; i < spans.size(); ++i )
	{
		if ( spans[i] < 0 || spans[i] >= turned.spans.size() )
			continue;
		const float fOverlap = Overlap( rcOwn, SpanFootprint( pTurnedRPG, turned.spans[spans[i]], 0 ) );
		if ( fOverlap > fBest )
		{
			fBest = fOverlap;
			*ppDesc = pTurnedDesc;
			*ppRPG = pTurnedRPG;
			*pnSpan = spans[i];
			bFound = true;
		}
	}
	return bFound;
}
// A save made in the 2003 view under the 2003 sun holds nothing of the turn
// (operator&), and a span read from it was never placed here: where the AI put
// it its slab stands, and the span its pictures show is the one it was made
// as, or the one of its damage state whose slab its slab shows (a destroyed
// line span is one of up to four, drawn by chance when it fell; their slabs'
// frames differ in every shipped kind). Without this the bridges of a loaded
// game left their rivers at the first turn of the camera, every span drawn as
// the kind's first at the map's corner.
void CMOBridgeSpan::Recall() const
{
	if ( !bRecall || pSlab == 0 )
		return;
	bRecall = false;
	pSlab->GetPlacement( &vPlacement, &wPlacementDir );
	bPlaced = true;
	nOwnSpan = nIndex;
	const int nState = GetBridgeDamageState( pSlab->fHP );
	if ( nState == 0 )
		return;
	const SBridgeRPGStats *pRPG = static_cast<const SBridgeRPGStats*>( GetRPG() );
	const SBridgeRPGStats::SDamageState &state = pRPG->states[nState];
	const std::vector<int> &spans = nSpanType == 0 ? state.begins : ( nSpanType == 1 ? state.lines : state.ends );
	const int nFrame = pSlab->pVisObj ? GetAnim<ISpriteAnimation>( pSlab->pVisObj )->GetFrameIndex() : -1;
	bool bFound = false;
	for ( int i = 0; i < spans.size(); ++i )
	{
		if ( spans[i] < 0 || spans[i] >= state.spans.size() )
			continue;
		const bool bShown = pRPG->GetSegmentStats( state.spans[spans[i]].nSlab ).nFrameIndex == nFrame;
		if ( !bFound || bShown )
			nOwnSpan = spans[i];
		bFound = true;
		if ( bShown )
			break;
	}
}
// How far the span drawn for this begin or end span turned by nStep is moved
// along the bridge, in the drawn span's own frame (world units, what
// NCameraTurn::ViewOffset turns back): as far as its slab would stop short of
// the line span beside it, and not at all where it reaches it. The two
// variants' slabs end at different distances from the span's point (the
// winter asphalt bridge: 16 AI units past it along x, 2 along y). The Map
// Editor lays a line span's edge on the begin span's point, and there both
// variants fit; the first USSR mission's bridge has its begin and end spans
// 15 and 16 units further out, where the slabs along x still meet and the
// ones along y, drawn for it at steps 1 and 3, left 13 to 16 units of river
// between them. A bridge of a begin and an end span at one point has no line
// span and stays as it is (the spec's S04 and S08), and so does every span
// at step 0.
CVec3 CMOBridgeSpan::JunctionShift( const SBridgeRPGStats::SSpan &own, const SBridgeRPGStats *pDrawnRPG, const SBridgeRPGStats::SSpan &drawn, const int nStep ) const
{
	if ( nStep == 0 )
		return VNULL3;
	const SBridgeRPGStats *pOwnRPG = static_cast<const SBridgeRPGStats*>( GetRPG() );
	// Along the own bridge, about the span's point: the junction is the slab's
	// edge nearer the point, the line span lies beyond it.
	const bool bAlongX = pOwnRPG->direction == SBridgeRPGStats::HORIZONTAL;
	const CTRect<float> rcOwn = SpanFootprint( pOwnRPG, own, 0 );
	const float fLow = bAlongX ? rcOwn.x1 : rcOwn.y1, fHigh = bAlongX ? rcOwn.x2 : rcOwn.y2;
	const bool bHigh = fabs( fHigh ) < fabs( fLow );
	const float fOwnReach = bHigh ? fHigh : -fLow;
	// The line span beside it: of its kind, on its line, its near edge within
	// a tile and a half of the own slab's junction edge; the nearest such.
	// fEdge: from the span's point to that edge.
	bool bFound = false;
	float fEdge = 0, fNearest = 0;
	for ( const CMOBridgeSpan *pSpan = pLiveSpans; pSpan != 0; pSpan = pSpan->pNextLive )
	{
		if ( pSpan == this || pSpan->nSpanType != 1 || pSpan->pSlab == 0 || pSpan->GetDesc() != GetDesc() )
			continue;
		pSpan->Recall();
		if ( !pSpan->bPlaced )
			continue;
		CVec3 vTo = pSpan->vPlacement - vPlacement;
		Vis2AIFast( &vTo );
		const float fAlong = bAlongX ? vTo.x : vTo.y, fAcross = bAlongX ? vTo.y : vTo.x;
		if ( fabs( fAcross ) > 8.0f || ( bHigh ? fAlong <= 0 : fAlong >= 0 ) )
			continue;
		const CTRect<float> rcLine = SpanFootprint( pOwnRPG, pOwnRPG->GetSpanStats( pSpan->nOwnSpan, GetBridgeDamageState( pSpan->pSlab->fHP ) ), 0 );
		const float fTo = bHigh ? fAlong + ( bAlongX ? rcLine.x1 : rcLine.y1 ) : -( fAlong + ( bAlongX ? rcLine.x2 : rcLine.y2 ) );
		if ( fabs( fTo - fOwnReach ) > 48.0f || ( bFound && fabs( fAlong ) >= fNearest ) )
			continue;
		bFound = true;
		fNearest = fabs( fAlong );
		fEdge = fTo;
	}
	if ( !bFound )
		return VNULL3;
	// In the drawn span's frame the junction is on the side the own slab's is
	// on, turned by the step; the drawn slab reaches so far toward it.
	const bool bDrawnAlongX = pDrawnRPG->direction == SBridgeRPGStats::HORIZONTAL;
	const CTRect<float> rcTurned = SpanFootprint( pOwnRPG, own, nStep ), rcDrawn = SpanFootprint( pDrawnRPG, drawn, 0 );
	const bool bDrawnHigh = bDrawnAlongX ? fabs( rcTurned.x2 ) < fabs( rcTurned.x1 ) : fabs( rcTurned.y2 ) < fabs( rcTurned.y1 );
	const float fDrawnReach = bDrawnAlongX ? ( bDrawnHigh ? rcDrawn.x2 : -rcDrawn.x1 ) : ( bDrawnHigh ? rcDrawn.y2 : -rcDrawn.y1 );
	const float fGap = fEdge - fDrawnReach;
	if ( fGap <= 0 )
		return VNULL3;
	return bDrawnAlongX ? CVec3( AI2VisX( bDrawnHigh ? fGap : -fGap ), 0, 0 ) : CVec3( 0, AI2VisY( bDrawnHigh ? fGap : -fGap ), 0 );
}
// Draws the span for the camera step (Remastered, docs/superpowers/specs/
// 2026-10-26-camera-turn-design.md, S04) with the 2003 pictures of the span
// that shows it turned (TurnedSpan). Its back girder, slab and front
// girder stand at that span's places turned back by the step, so the girder
// that is far now is drawn behind the slab; a begin or an end span whose slab
// would stop short of the line span beside it is moved along the bridge until
// it reaches it (JunctionShift). Where the data holds no such span, the span
// keeps its 2003 pictures at its turned place. The sun stays in the
// world (M006 round 2), at its turn of the mission (Main/SunTurn.h): each
// part's shadow is the 2003 shadow of the span that shows it as it stands in
// the world turned back by the sun's turn (its own span's under the 2003
// sun), at that span's place, laid on the ground turned by the light index.
// Where the 2003 data holds no such span, the shadow stays the 2003 sun's:
// its own span's, turned with the ground by the step. At step 0 under the
// 2003 sun it is drawn as in 2003.
void CMOBridgeSpan::ApplyCameraTurn( const NTimer::STime &currTime, IVisObjBuilder *pVOB ) const
{
	Recall();
	const SGDBObjectDesc *pDesc = GetDesc();
	const SBridgeRPGStats *pRPG = static_cast<const SBridgeRPGStats*>( GetRPG() );
	const SGDBObjectDesc *pOwnDesc = pDesc;
	const SBridgeRPGStats *pOwnRPG = pRPG;
	const int nState = GetBridgeDamageState( pSlab->fHP );
	const bool bLine = nSpanType == 1;
	const SBridgeRPGStats::SSpan &own = pOwnRPG->GetSpanStats( nOwnSpan, nState );
	int nSpan = nOwnSpan;
	const bool bTurned = TurnedSpan( &pDesc, &pRPG, &nSpan, nOwnSpan, nState, nCameraTurn, bLine );
	const SBridgeRPGStats::SSpan &span = pRPG->GetSpanStats( nSpan, nState );
	const CVec3 vShift = bTurned && !bLine ? JunctionShift( own, pRPG, span, nCameraTurn ) : VNULL3;
	const SMapObject *parts[3] = { pSlab, pBackGirder, pFrontGirder };
	const int segments[3] = { span.nSlab, span.nBackGirder, span.nFrontGirder };
	for ( int i = 0; i < 3; ++i )
	{
		const SBridgeRPGStats::SSegmentRPGStats &segment = pRPG->GetSegmentStats( segments[i] );
		DrawSegment( const_cast<SMapObject*>( parts[i] ), pDesc, segment, vPlacement + NCameraTurn::ViewOffset( segment.vRelPos + vShift, nCameraTurn ), wPlacementDir, currTime, pVOB, nCameraTurn );
	}
	// The shadows: the span that casts them (NCameraTurn::LaidShadowTurn), its
	// parts' places turned as its shadow is laid, and the turn it is laid by.
	const int nLight = NCameraTurn::LightIndex( nCameraTurn );
	const SGDBObjectDesc *pCastDesc = pOwnDesc;
	const SBridgeRPGStats *pCastRPG = pOwnRPG;
	int nCastSpan = nOwnSpan;
	int nCastTurn = NCameraTurn::LaidShadowTurn( nCameraTurn, nLight ), nLaidTurn = nLight;
	const bool bCast = TurnedSpan( &pCastDesc, &pCastRPG, &nCastSpan, nOwnSpan, nState, nCastTurn, bLine );
	if ( !bCast )
	{
		nCastTurn = 0;
		nLaidTurn = nCameraTurn;
	}
	const SBridgeRPGStats::SSpan &cast = pCastRPG->GetSpanStats( nCastSpan, nState );
	const CVec3 vCastShift = bCast && !bLine ? JunctionShift( own, pCastRPG, cast, nCastTurn ) : VNULL3;
	const int castSegments[3] = { cast.nSlab, cast.nBackGirder, cast.nFrontGirder };
	for ( int i = 0; i < 3; ++i )
	{
		if ( parts[i] == 0 || parts[i]->pShadow == 0 )
			continue;
		IVisObj *pShadow = parts[i]->pShadow;
		const SBridgeRPGStats::SSegmentRPGStats &segment = pCastRPG->GetSegmentStats( castSegments[i] );
		const bool bShadow = pVOB->ChangeObject( pShadow, ( pCastDesc->szPath + "\\" + segment.szModel + "s" ).c_str(), 0, SGVOT_SPRITE );
		pShadow->SetPlacement( vPlacement + NCameraTurn::ViewOffset( segment.vRelPos + vCastShift, nCastTurn ), wPlacementDir );
		if ( bShadow )
		{
			GetAnim<ISpriteAnimation>( pShadow )->SetFrameIndex( segment.nFrameIndex );
			if ( ISpriteVisObj *pShadowSprite = dynamic_cast<ISpriteVisObj*>( pShadow ) )
				pShadowSprite->SetScreenTurn( nLaidTurn, false );
			pShadow->Update( currTime, true );
		}
		// Half, as the world gives every shadow when it joins the scene
		// (CWorldBase::AddToScene): at full the girders' shadows lay on the
		// river as black blots, and stayed so back at step 0.
		pShadow->SetOpacity( bShadow ? 0x80 : 0 );
	}
	nShownLight = nLight;
}
void CMOBridgeSpan::SetCameraTurn( const int nTurn, IVisObjBuilder *pVOB )
{
	if ( nTurn == nCameraTurn && NCameraTurn::LightIndex( nTurn ) == nShownLight )
		return;
	nCameraTurn = nTurn;
	ApplyCameraTurn( GetSingleton<IGameTimer>()->GetGameTime(), pVOB );
}
