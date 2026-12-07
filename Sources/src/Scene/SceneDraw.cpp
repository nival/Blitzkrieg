#include "StdAfx.h"

#include "SceneInternal.h"

#include <float.h>

#include "MeshVisObj.h"
#include "FrameSelection.h"
#include "../GFX/GFXHelper.h"
#include "DrawVisitor.h"
#include "FastSinCos.h"
#include "../Formats/fmtMap.h"
#include "../Misc/Win32Random.h"
#include "../Platform/Debug.h"
#include "../Platform/Clock.h"
#include "SoundScene.h"
#include "SceneScreenScale.h"
#include "../Main/CameraTurn.h"
#include "../Main/TurnTrace.h"
#define MESH_SHADOW_DENSITY 0.5f
// The terra-object shadow pass (effect 111) draws pre-baked shadow sprites
// whose alpha carries per-texel detail (frond gaps, dither). At a fractional
// gameplay zoom the point sampler duplicates texels unevenly and that detail
// clumps into grey blotches, so for that pass alone the renderer switches to
// linear filtering (GraphicsEngineGpu::SetTexture keys on effect 111 plus the
// zoom) and the sprite packers below inset each square's texture rect half a
// texel so the linear kernel stays inside its own atlas frame. The flag marks
// the pass; at whole-number zooms nothing changes.
static bool g_bShadowSpritePass = false;
// A frame whose ground the renderer has kept (IGFX::CopyGround, CScene::Draw)
// draws a picture with a twin (SBasicSpriteInfo::pLandTexture, a standing
// cliff's) twice. 1, the ground pass (CScene::DrawLands, shading effect 307):
// its land alone, as the kept ground, before anything is laid on the ground,
// so the land covers the river behind the cliff and takes shadows and marks
// as the ground does. 2, the objects' passes (effect 306): the picture
// without that land, but for the land before the cliff's wall, which hides
// what stands beyond the wall; that land is the ground kept a second time,
// with the shadows, tracks and marks on it. 0: any other pass, and a frame
// without its ground, where the picture shows its land as painted. Review
// 2026-12-05: "Is it possible to just take the texture of the patches so we
// do not see a difference."
static int g_nLandPass = 0;
extern bool g_bLandTwinSeen;						// SpriteVisObj.cpp
template <class TYPE>
class CRawBuffer
{
	TYPE *pData;													// data pointer
	int nSize;														// data size <= capacity
	int nCapacity;												// total buffer capacity
public:
	CRawBuffer() : pData( 0 ), nSize( 0 ), nCapacity( 0 ) {  }
	~CRawBuffer() { if ( pData ) ::operator delete(pData); }
	int size() const { return nSize; }
	int capacity() const { return nCapacity; }
	bool empty() const { return nSize == 0; }
	void reserve( const int _nCapacity )
	{
		if ( nCapacity < _nCapacity ) 
		{
			TYPE *pNewData = reinterpret_cast<TYPE*>(::operator new(_nCapacity * sizeof(TYPE)));
			if ( nSize > 0 ) 
				memcpy( pNewData, pData, nSize * sizeof(TYPE) );
			if ( pData ) 
				::operator delete(pData);
			pData = pNewData;
			nCapacity = _nCapacity;
		}
	}
	void resize( const int _nSize )
	{
		reserve( _nSize );
		nSize = _nSize;
	}
	TYPE& operator[]( const int nIndex )
	{
		NI_ASSERT_SLOW_T( nIndex >= 0 && nIndex < nSize, NStr::Format("Can't access %d element in RAW buffer of range [0..%d]", nIndex, nSize) );
		return pData[nIndex];
	}
	const TYPE& operator[]( const int nIndex ) const
	{
		NI_ASSERT_SLOW_T( nIndex >= 0 && nIndex < nSize, NStr::Format("Can't access %d element in RAW buffer of range [0..%d]", nIndex, nSize) );
		return pData[nIndex];
	}
	const TYPE* begin() const { return pData; }
	const TYPE* end() const { return pData + nSize; }
	TYPE* begin() { return pData; }
	TYPE* end() { return pData + nSize; }
	typedef TYPE value_type;
};
template <class TYPE>
__forceinline bool DrawTemp( IGFX *pGFX, const CRawBuffer<TYPE> &vertices, const CRawBuffer<WORD> &indices, 
										         EGFXPrimitiveType eGFXPT = GFXPT_TRIANGLELIST )
{
	if ( vertices.empty() || indices.empty() ) 
		return false;
	NI_ASSERT_SLOW_TF( vertices.size() < 65536, NStr::Format("Can't draw more then 65536 vertices, but %d sent to render", vertices.size()), return false );
	CTempBufferLock<TYPE> verts = pGFX->GetTempVertices( vertices.size(), TYPE::format, eGFXPT );
	memcpy( verts.GetBuffer(), &(vertices[0]), vertices.size() * sizeof(TYPE) );
	CTempBufferLock<WORD> inds = pGFX->GetTempIndices( indices.size(), GFXIF_INDEX16, eGFXPT );
	memcpy( inds.GetBuffer(), &(indices[0]), indices.size() * sizeof(WORD) );
	return pGFX->DrawTemp();
}
template <class TContainer>
__forceinline typename TContainer::value_type* Resize2Fit( TContainer &data, const int nAdd )
{
	const int nOldSize = data.size();
	data.resize( nOldSize + nAdd );
	return &( data[nOldSize] );
}
const float fCircleWidth = 10.0f;
const int nNumSegments = 64;
const float fAngleStep = FP_2PI / nNumSegments;

void DrawCircle( IGFX *pGFX, const CVec3 &vCenter3D, const float fR, const DWORD dwColor )
{
	CTempBufferLock<SGFXLineVertex> vertices = pGFX->GetTempVertices( (nNumSegments + 1) * 2, SGFXLineVertex::format, GFXPT_TRIANGLESTRIP );
	
	float fCurrAngle = 0.0f;
	for ( int i = 0; i < nNumSegments; ++i )
	{
		vertices[2*i].Setup( vCenter3D.x + (fR - fCircleWidth) * Cos(fCurrAngle), 
												 vCenter3D.y + (fR - fCircleWidth) * Sin(fCurrAngle), 
												 vCenter3D.z, dwColor );
		vertices[2*i + 1].Setup( vCenter3D.x + fR * Cos(fCurrAngle), vCenter3D.y + fR * Sin(fCurrAngle), 
														 vCenter3D.z, dwColor );
		fCurrAngle += fAngleStep;
	}
	vertices[2*nNumSegments].Setup( vCenter3D.x + (fR - fCircleWidth), vCenter3D.y, vCenter3D.z, dwColor );
	vertices[2*nNumSegments + 1].Setup( vCenter3D.x + fR, vCenter3D.y, vCenter3D.z, dwColor );

	pGFX->DrawTemp();
}
void DrawArea( IGFX *pGFX, const SShootArea &area, bool bFill )
{
	const float fCircleWidth = 10.0f;
	if ( area.fMaxR < 3.0f * fCircleWidth )
		return;

	const float fMinR = area.fMinR < fCircleWidth ? 0.0f : area.fMinR;
	const DWORD dwColor = area.GetColor();

	DrawCircle( pGFX, area.vCenter3D, area.fMaxR, dwColor );
	if ( fMinR > 0.0f )
		DrawCircle( pGFX, area.vCenter3D, area.fMinR, dwColor );

	if ( area.wStartAngle != area.wFinishAngle && bFill )
	{
		float fStartAngle = float( area.wStartAngle ) / 65535.0f * FP_2PI + PI * 0.5;
		float fEndAngle = float( area.wFinishAngle ) / 65535.0f * FP_2PI + PI * 0.5;
		if ( fEndAngle < fStartAngle )
			fEndAngle += FP_2PI;

		float fCurrAngle = fStartAngle;
		float fNextAngle = fCurrAngle - fmod( fCurrAngle, fAngleStep ) + fAngleStep;
		std::list<float> rays;
		rays.push_back( fmod( fCurrAngle, FP_2PI - 0.001 ) );
		while ( fNextAngle < fEndAngle )
		{
			fCurrAngle = fNextAngle;
			rays.push_back( fmod( fCurrAngle, FP_2PI - 0.001 ) );
			fNextAngle += fAngleStep;
		}
		rays.push_back( fmod( fEndAngle, FP_2PI - 0.001 ) );
		CTempBufferLock<SGFXLineVertex> vertices = pGFX->GetTempVertices( rays.size() * 2, SGFXLineVertex::format, GFXPT_TRIANGLESTRIP );
		int idx = 0;
		for ( std::list<float>::const_iterator it = rays.begin(); it != rays.end(); ++it, ++idx )
		{
			vertices[2*idx].Setup( area.vCenter3D.x + fMinR * Cos(*it), 
													   area.vCenter3D.y + area.fMinR * Sin(*it), 
													   area.vCenter3D.z, dwColor);
			vertices[2*idx + 1].Setup( area.vCenter3D.x + (area.fMaxR - fCircleWidth) * Cos(*it), 
															   area.vCenter3D.y + (area.fMaxR - fCircleWidth) * Sin(*it), 
															   area.vCenter3D.z, dwColor );			
		}
		pGFX->DrawTemp();
	}
}
void DrawMeshes( CMeshVisList &meshes, IGFX *pGFX, bool bEnableBBs, const SGFXLightDirectional &sunlight )
{
	if ( meshes.empty() ) 
		return;
	pGFX->EnableLighting( true );
	pGFX->SetLight( 0, sunlight );
	pGFX->EnableLight( 0, true );
	pGFX->SetShadingEffect( 8 );
	for ( CMeshVisList::iterator it = meshes.begin(); it != meshes.end(); ++it )
		(*it)->Draw( pGFX );
	pGFX->EnableLighting( false );
	if ( bEnableBBs )
	{
		pGFX->SetTexture( 0, 0 );
		for ( CMeshVisList::iterator it = meshes.begin(); it != meshes.end(); ++it )
			(*it)->DrawBB( pGFX );
	}
}
void DrawMeshesChecked( CMeshVisList &meshes, IGFX *pGFX, bool bEnableBBs, const SGFXLightDirectional &sunlight, const SPlane *pvViewVolumePlanes )
{
	if ( meshes.empty() ) 
		return;
	pGFX->EnableLighting( true );
	pGFX->SetLight( 0, sunlight );
	pGFX->EnableLight( 0, true );
	pGFX->SetShadingEffect( 8 );
	for ( CMeshVisList::iterator it = meshes.begin(); it != meshes.end(); ++it )
	{
		const DWORD dwClipFlags = (*it)->CheckForViewVolume( pvViewVolumePlanes );
		if ( dwClipFlags != GFXCP_OUT )
			(*it)->Draw( pGFX );
	}
	pGFX->EnableLighting( false );
	if ( bEnableBBs )
	{
		pGFX->SetTexture( 0, 0 );
		for ( CMeshVisList::iterator it = meshes.begin(); it != meshes.end(); ++it )
		{
			const DWORD dwClipFlags = (*it)->CheckForViewVolume( pvViewVolumePlanes );
			if ( dwClipFlags != GFXCP_OUT )
				(*it)->DrawBB( pGFX );
		}
	}
}
static CObj<CDrawVisitor> pDrawVisitor;
static void SetupScreenDirectTransform( IGFX *pGFX, const SHMatrix &matScreenProjection, const bool bUseScreenProjection )
{
	if ( bUseScreenProjection )
		pGFX->SetProjectionTransform( matScreenProjection );
	pGFX->SetupDirectTransform();
}
static void RestoreGameplayDirectTransform( IGFX *pGFX, const SHMatrix &matGameplayProjection, const bool bUseGameplayProjection )
{
	pGFX->RestoreTransform();
	if ( bUseGameplayProjection )
		pGFX->SetProjectionTransform( matGameplayProjection );
}
// BK_PERF probe for the visibility pass. Set by FormVisibilityLists, read by
// the reporter below - both live in this file, so no plumbing is needed.
static int g_nBkPerfVisiblePatches = 0;
// Reports, once a second, how much the visibility pass allocated and how full
// it left the draw lists. The draw lists are vectors owned by the one
// persistent visitor and only cleared - never freed - between frames, so their
// push_backs stop allocating as soon as capacity has settled; the same goes
// for the patch list and for the per-texture particle buckets. What is left
// paying one heap allocation per element is the two std::list trace
// collections, so they alone make up the steady-state allocation count.
// uiObjects is a deque, which allocates per block rather than per element, so
// it is reported but left out of the allocation total.
static void ReportVisibilityLists( const CDrawVisitor *pVisitor )
{
	static DWORD dwLastReport = 0;
	const DWORD dwNow = NPlatform::MonotonicMilliseconds();
	if ( NPlatform::MillisecondsElapsed( dwLastReport, dwNow ) < 1000 )
		return;
	dwLastReport = dwNow;
	int nParticles = 0;
	for ( CParticlesVisMap::const_iterator it = pVisitor->particles.begin(); it != pVisitor->particles.end(); ++it )
		nParticles += int( it->second.size() );
	const int nAllocs = int( pVisitor->traces.size() + pVisitor->gunTraces.size() );
	fprintf( stderr, "BK_PERF: formVis allocs=%d patches=%d"
		" sprites=%d buildings=%d units=%d effects=%d flashes=%d meshes=%d aviation=%d"
		" terra=%d shadows=%d particles=%d textes=%d traces=%d gunTraces=%d icons=%d uiObjects=%d\n",
		nAllocs, g_nBkPerfVisiblePatches,
		int( pVisitor->sprites.size() ), int( pVisitor->spriteBuildings.size() ), int( pVisitor->spriteUnits.size() ),
		int( pVisitor->spriteEffects.size() ), int( pVisitor->spriteFlashes.size() ), int( pVisitor->meshes.size() ),
		int( pVisitor->aviation.size() ), int( pVisitor->terraObjects.size() ), int( pVisitor->shadowObjects.size() ),
		nParticles, int( pVisitor->textes.size() ), int( pVisitor->traces.size() ), int( pVisitor->gunTraces.size() ),
		int( pVisitor->icons.size() ), int( pVisitor->uiObjects.size() ) );
	fflush( stderr );
}
void CScene::Draw( ICamera *pCamera )
{
	_control87( _RC_NEAR, _MCW_RC );

	CTRect<short> rcScreenRect = pGFX->GetScreenRect();
	const CTRect<float> rcGameplayScreen = pGFX->GetScreenRect();
	const SHMatrix matScreenProjection = pGFX->GetProjectionMatrix();
	SHMatrix matGameplayProjection;
	const bool bScaleGameplayProjection = NSceneScreenScale::CreateGameplayProjectionMatrix( &matGameplayProjection, rcGameplayScreen );
	if ( bScaleGameplayProjection )
		pGFX->SetProjectionTransform( matGameplayProjection );
	static int nLastGameplayScreenWidth = 0;
	static int nLastGameplayScreenHeight = 0;
	static bool bLastScaleGameplayProjection = false;
	static float fLastPlayerZoom = 1.0f;
	// Defense-in-depth for the per-step ResetPosition in
	// CInterfaceMission::ApplyZoomStep: this frame-rate check also catches zoom
	// changes made outside that path (resolution+zoom combinations, future
	// wheel/script zoom), so stale meshes cannot survive either way.
	const float fPlayerZoom = NSceneScreenScale::GetPlayerZoom( rcGameplayScreen );
	// A camera turn (NCameraTurn) lays the terrain's patches out anew as well.
	static int nLastCameraTurn = 0;
	const int nCameraTurn = NCameraTurn::Step();
	// The world's sun at its turn of the mission (Main/SunTurn.h; the season's
	// own direction where 2003 had it): vehicles, guns and aircraft cast their
	// shadows along it, as the buildings' pictures have theirs.
	SGFXLightDirectional sun = sunlight;
	NCameraTurn::TurnSun( &sun.vDir.x, &sun.vDir.y, NCameraTurn::SunTurn() );
	if ( pTerrain && ( nLastGameplayScreenWidth != rcScreenRect.Width() || nLastGameplayScreenHeight != rcScreenRect.Height() ||
		                 bLastScaleGameplayProjection != bScaleGameplayProjection || fabsf( fPlayerZoom - fLastPlayerZoom ) > 0.001f ||
		                 nLastCameraTurn != nCameraTurn ) )
	{
		pTerrain->ResetPosition();
		nLastGameplayScreenWidth = rcScreenRect.Width();
		nLastGameplayScreenHeight = rcScreenRect.Height();
		bLastScaleGameplayProjection = bScaleGameplayProjection;
		fLastPlayerZoom = fPlayerZoom;
		nLastCameraTurn = nCameraTurn;
	}
	pCamera->Update();
	pGFX->SetViewTransform( pCamera->GetPlacement() );
	UpdateTransformMatrix();
	CVec3 vecZ1, vecZ2;
	matTransform.RotateHVector( &vecZ1, CVec3(0, 0, 0) );
	matTransform.RotateHVector( &vecZ2, CVec3(0, 0, 2.0f/FP_SQRT_3) );
	fZBias = vecZ2.z - vecZ1.z;
	// The ground step that goes up the screen, turned with the camera: a
	// sprite's depth offsets are measured along it.
	CVec3 vScreenUp( -FP_SQRT_2, FP_SQRT_2, 0 );
	if ( nCameraTurn != 0 )
		vScreenUp = CQuat( NCameraTurn::YawOffset( nCameraTurn ), V3_AXIS_Z ).Rotate( vScreenUp );
	matTransform.RotateHVector( &vecZ2, vScreenUp );
	fZBias2 = vecZ2.z - vecZ1.z;
	if ( bEnableDepthComplexity )
		pGFX->SetShadingEffect( 300 );
	bool bGroundKept = false;
	bool bLandDrawn = false;
	if ( bEnableTerrain && pTerrain )
	{
		NTurnTrace::CScope scope( "terrain" );
		if ( bScaleGameplayProjection )
			pGFX->SetProjectionTransform( matScreenProjection );
		pGFX->SetupDirectTransform();
		pTerrain->Draw( pCamera );
		pGFX->RestoreTransform();
		if ( bScaleGameplayProjection )
			pGFX->SetProjectionTransform( matGameplayProjection );
		// The ground as the terrain's tiles and roads make it, before the
		// rivers are laid on it: what the land raised behind a standing cliff
		// shows (g_nLandPass). Nothing is kept while no picture has had a twin
		// (the 2003 data has none).
		// BK_NO_RIVERS leaves the rivers out, so that a shot with objects and
		// units switched off is that ground: what a harness holds the land
		// against.
		static const bool bNoRivers = getenv( "BK_NO_RIVERS" ) != 0;
		pTerrain->DrawVectorObjects( true, false );
		bGroundKept = g_bLandTwinSeen && pGFX->CopyGround();
		pTerrain->DrawVectorObjects( false, !bNoRivers );
		pTerrain->DrawMarkers();
	}
	if ( pDrawVisitor == 0 )
		pDrawVisitor = new CDrawVisitor( GetGlobalVar("particlesdepth", 20.0f) );
	pDrawVisitor->Clear();
	SPlane vViewVolumePlanes[6];
	{
		pGFX->GetViewVolume( vViewVolumePlanes );
		pDrawVisitor->Init( pCamera, matTransform, rcScreenRect, &(vViewVolumePlanes[0]) );
		pDrawVisitor->SetSunThrow( CVec3( -sun.vDir.x / sun.vDir.z, -sun.vDir.y / sun.vDir.z, 0 ) );
	}
	// BK_PERF: the visibility pass walks every patch in view and refills the
	// draw lists, so it gets its own column in the phase breakdown printed by
	// CInterfaceScreenBase::Step. Published through a global var rather than a
	// direct symbol because Scene and Common are separate modules; the string
	// round-trip only happens while BK_PERF is set.
	static const bool bPerf = getenv( "BK_PERF" ) != 0;
	LARGE_INTEGER pfVisFreq, pfVis0, pfVis1;
	if ( bPerf ) { QueryPerformanceFrequency( &pfVisFreq ); QueryPerformanceCounter( &pfVis0 ); }
	FormVisibilityLists( pCamera, pDrawVisitor );
	if ( bPerf )
	{
		QueryPerformanceCounter( &pfVis1 );
		SetGlobalVar( "Perf.FormVisMs", float( ( pfVis1.QuadPart - pfVis0.QuadPart ) * 1000.0 / double( pfVisFreq.QuadPart ) ) );
		ReportVisibilityLists( pDrawVisitor );
	}
	pDrawVisitor->Sort();
	if ( bEnableObjects )
	{
		SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
		if ( bGroundKept )
		{
			// The standing cliffs' land first (g_nLandPass 1): it is ground.
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetShadingEffect( 3 );
			g_nLandPass = 1;
			bLandDrawn = DrawLands( pDrawVisitor->spriteBuildings );
			bLandDrawn = DrawLands( pDrawVisitor->sprites ) || bLandDrawn;
			g_nLandPass = 0;
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		}
		if ( !pDrawVisitor->terraObjects.empty() )
		{
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetShadingEffect( 3 );
			DrawTerraObjects( pDrawVisitor->terraObjects );
		}
		RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
		/*
		if ( !pDrawVisitor->meshTerraObjects.empty() ) 
		{
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			DrawMeshes( pDrawVisitor->meshTerraObjects, pGFX, false, sunlight );
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		}
		*/
		{
		  pGFX->SetShadingEffect( 9 );
			pGFX->SetTexture( 0, 0 );
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetCullMode( GFXC_NONE );
			for ( CShootAreasList::iterator it = areas.begin(); it != areas.end(); ++it )
			{
				bool bIsBallistic = false;
				for ( std::list<SShootArea>::iterator innerIter = it->areas.begin(); innerIter != it->areas.end(); ++innerIter )
				{
					if ( innerIter->eType == SShootArea::ESAT_BALLISTIC )
						bIsBallistic = true;
				}

				for ( std::list<SShootArea>::iterator innerIter = it->areas.begin(); innerIter != it->areas.end(); ++innerIter )
					DrawArea( pGFX, *innerIter, innerIter->eType != SShootArea::ESAT_LINE || !bIsBallistic );
			}
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );
			pGFX->SetCullMode( GFXC_CW );
		}
		if ( bDrawArrow || !clickMarkers.empty() || !posMarkers.empty() )
		{
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetShadingEffect( 3 );
			pGFX->SetWorldTransforms( 0, &MONE, 1 );
			pGFX->SetTexture( 0, 0 );
			DrawMarkers();
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );			
		}
		if ( pTerrain != 0 && pCamera != 0 && bEnableShowBorder )
		{
			pGFX->SetTexture( 0, 0 );
			pGFX->SetShadingEffect( 2 );
			pTerrain->DrawBorder( 0x00000000, 32, false );
		}
		if ( !pDrawVisitor->traces.empty() )
		{
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetShadingEffect( 20 );
			pGFX->SetWorldTransforms( 0, &MONE, 1 );
			pGFX->SetTexture( 0, 0 );
			DrawMechTraces( pDrawVisitor->traces );
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		}
		if ( bEnableShadows )
		{
			pGFX->SetShadingEffect( 110 );
			if ( !pDrawVisitor->shadowObjects.empty() )
			{
				SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
				pGFX->SetShadingEffect( 111 );
				g_bShadowSpritePass = true;
				DrawTerraObjects( pDrawVisitor->shadowObjects );
				g_bShadowSpritePass = false;
				RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
			}
			if ( !pDrawVisitor->meshes.empty() )
			{
				pGFX->SetShadingEffect( 112 );
				SHMatrix matShadow;
				Identity( &matShadow );
				matShadow._13 = -sun.vDir.x / sun.vDir.z;
				matShadow._23 = -sun.vDir.y / sun.vDir.z;
				matShadow._33 = 0;
				pGFX->EnableSpecular( false );
				pGFX->EnableLighting( true );
				pGFX->EnableLight( 0, false );
				SGFXMaterial material;
				Zero( material );
				material.vDiffuse.a = MESH_SHADOW_DENSITY;
				pGFX->SetMaterial( material );
				pGFX->SetTexture( 0, 0 );
				for ( CMeshVisList::iterator it = pDrawVisitor->meshes.begin(); it != pDrawVisitor->meshes.end(); ++it )
				{
					CVisObjDescMap::const_iterator pos = objdescs.find( *it );
					if ( (pos->second.gametype != SGVOGT_ENTRENCHMENT) && (pos->second.gametype != SGVOGT_TANK_PIT) )
						(*it)->DrawShadow( pGFX, 0, sun.vDir );
				}
				pGFX->EnableLighting( false );
			}
			pGFX->SetShadingEffect( 113 );
		}
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		// The ground once more, now with all that lies on it (the terra
		// objects, the marks, the tracks, the shadows): the land before a
		// cliff's wall is painted again over the units and objects beyond the
		// wall (g_nLandPass 2), and from the first copy it lost every shadow
		// that falls on it. Only in a frame that shows such a land.
		if ( bLandDrawn )
			pGFX->CopyGround();
	}
	if ( bEnableUnits )
	{
		if ( !pDrawVisitor->spriteUnits.empty() )
		{
			SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
			pGFX->SetShadingEffect( 3 );
			DrawSprites( pDrawVisitor->spriteUnits );
			RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
		}
		DrawMeshes( pDrawVisitor->meshes, pGFX, bEnableBBs, sun );
	}
	if ( bEnableObjects )
	{
		SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
		g_nLandPass = bGroundKept ? 2 : 0;
		if ( !pDrawVisitor->spriteBuildings.empty() )
		{
			pGFX->SetShadingEffect( 3 );
			DrawSprites( pDrawVisitor->spriteBuildings );
		}
		if ( !pDrawVisitor->sprites.empty() )
		{
			pGFX->SetShadingEffect( 3 );
			// Far to near in a turned view or under a turned sun; the 2003 view
			// keeps the 2003 order, pixel for pixel.
			DrawSprites( pDrawVisitor->sprites, NRemastered::Enabled() && ( nCameraTurn != 0 || NCameraTurn::SunTurn() != 0 ) );
		}
		g_nLandPass = 0;
		if ( !pDrawVisitor->icons.empty() )
		{
			pGFX->SetDepthBufferMode( GFXDB_NONE );
			pGFX->SetShadingEffect( 14 );
			DrawSprites( pDrawVisitor->icons );
			pGFX->SetShadingEffect( 11 );
			pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		}
		if ( !pDrawVisitor->textes.empty() )
		{
			// stable_sort keeps the submission order inside one font, which is what
			// std::list::sort used to guarantee here.
			std::stable_sort( pDrawVisitor->textes.begin(), pDrawVisitor->textes.end(), SSortByFont() );
			for ( CTextVisList::iterator it = pDrawVisitor->textes.begin(); it != pDrawVisitor->textes.end(); ++it )
			{
				pGFX->SetFont( it->pFont );
				pGFX->DrawStringA( it->pszText, it->vScreenPos.x, it->vScreenPos.y, it->color );
			}
		}
		RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
	}
	if ( bEnableShadows && !pDrawVisitor->aviation.empty() )
	{
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->SetShadingEffect( 110 );
		{
			pGFX->SetShadingEffect( 112 );
			SHMatrix matShadow;
			Identity( &matShadow );
			matShadow._13 = -sun.vDir.x / sun.vDir.z;
			matShadow._23 = -sun.vDir.y / sun.vDir.z;
			matShadow._33 = 0;
			pGFX->EnableSpecular( false );
			pGFX->EnableLighting( true );
			pGFX->EnableLight( 0, false );
			SGFXMaterial material;
			Zero( material );
			material.vDiffuse.a = MESH_SHADOW_DENSITY;
			pGFX->SetMaterial( material );
			pGFX->SetTexture( 0, 0 );
			for ( CMeshVisList::iterator it = pDrawVisitor->aviation.begin(); it != pDrawVisitor->aviation.end(); ++it )
				(*it)->DrawShadow( pGFX, &matShadow, sun.vDir );
			pGFX->EnableLighting( false );
		}
		pGFX->SetShadingEffect( 113 );
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
	}
	if ( !pDrawVisitor->gunTraces.empty() )
	{
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->SetShadingEffect( 3 );
		pGFX->SetWorldTransforms( 0, &MONE, 1 );
		pGFX->SetTexture( 0, 0 );
		DrawGunTraces( pDrawVisitor->gunTraces );
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
	}
	if ( bEnableEffects )
	{
		DrawRain();
		DrawSnow();
		DrawSand();
	}
	if ( bEnableEffects )
	{
		if ( pDrawVisitor->HasParticles() )
		{
			SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
			pGFX->SetShadingEffect( 12 );
			for ( CParticlesVisMap::const_iterator it = pDrawVisitor->particles.begin(); it != pDrawVisitor->particles.end(); ++it )
			{
				if ( it->second.empty() )
					continue;
				pGFX->SetTexture( 0, it->first );
				DrawParticles( it->second );
			}
			pGFX->SetShadingEffect( 11 );
			RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
		}
		if ( !pDrawVisitor->spriteEffects.empty() )
		{
			SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
			pGFX->SetShadingEffect( 3 );
			DrawSprites( pDrawVisitor->spriteEffects );
			RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
		}
	}
	if ( !pDrawVisitor->boldLines.empty() )
	{
		const int nNumLines = pDrawVisitor->boldLines.size();
		CTempBufferLock<SGFXLineVertex> vertices = pGFX->GetTempVertices( nNumLines * 4, SGFXLineVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( nNumLines * 6, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		int nLine = 0;
		for ( CBoldLineVisList::iterator it = pDrawVisitor->boldLines.begin(); it != pDrawVisitor->boldLines.end(); ++it, ++nLine )
		{
			vertices[nLine*4 + 0].Setup( it->corners[0], it->color );
			vertices[nLine*4 + 1].Setup( it->corners[1], it->color );
			vertices[nLine*4 + 2].Setup( it->corners[2], it->color );
			vertices[nLine*4 + 3].Setup( it->corners[3], it->color );
			indices[nLine*6 + 0] = 0;
			indices[nLine*6 + 1] = 1;
			indices[nLine*6 + 2] = 2;
			indices[nLine*6 + 3] = 0;
			indices[nLine*6 + 4] = 2;
			indices[nLine*6 + 5] = 3;
		}
		pGFX->SetWorldTransforms( 0, &MONE, 1 );
		pGFX->SetShadingEffect( 3 );
		pGFX->SetTexture( 0, 0 );
		pGFX->DrawTemp();
	}
	pGFX->SetWorldTransforms( 0, &MONE, 1 );
	for ( std::list<STemporalMesh>::iterator it = tempmeshes.begin(); it != tempmeshes.end(); )
	{
		pGFX->SetTexture( 0, it->pTexture );
		pGFX->SetShadingEffect( it->nShadingEffect );
		pGFX->Draw( it->pVertices, it->pIndices );
		if ( it->bTemporal )
			it = tempmeshes.erase( it );
		else
			++it;
	}
	for ( std::list<SMeshPair2>::iterator it = meshpairs2.begin(); it != meshpairs2.end(); )
	{
		pGFX->SetTexture( 0, it->pTexture );
		pGFX->SetShadingEffect( it->nShadingEffect );
		CTempBufferLock<BYTE> vertices = pGFX->GetTempVertices( it->nNumVertices, it->dwVertexFormat, it->ePrimitiveType );
		vertices = it->vertices;
		if ( !it->indices.empty() ) 
		{
			CTempBufferLock<WORD> indices = pGFX->GetTempIndices( it->indices.size(), GFXIF_INDEX16, it->ePrimitiveType );
			indices = it->indices;
		}
		pGFX->DrawTemp();
		if ( it->bTemporary ) 
			it = meshpairs2.erase( it );
		else
			++it;
	}
	if ( !pDrawVisitor->spriteFlashes.empty() )
	{
		SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
		pGFX->SetShadingEffect( 16 );
		pGFX->SetShadingEffect( 22 );
		DrawSprites( pDrawVisitor->spriteFlashes );
		pGFX->SetShadingEffect( 23 );
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
	}
	if ( bEnableHaze )
	{
		SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 4, SGFXLVertex::format, GFXPT_TRIANGLELIST );
		vertices[0].Setup( rcScreenRect.x1, rcScreenRect.y1, 0, 1, dwHazeColorTop, 0xff000000, 0, 0 );
		vertices[1].Setup( rcScreenRect.x2, rcScreenRect.y1, 0, 1, dwHazeColorTop, 0xff000000, 0, 0 );
		vertices[2].Setup( rcScreenRect.x1, rcScreenRect.y1 + rcScreenRect.Height()*fHazeHeight, 0, 1, dwHazeColorBottom, 0xff000000, 0, 0 );
		vertices[3].Setup( rcScreenRect.x2, rcScreenRect.y1 + rcScreenRect.Height()*fHazeHeight, 0, 1, dwHazeColorBottom, 0xff000000, 0, 0 );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 6, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		indices[0] = 0;
		indices[1] = 2;
		indices[2] = 1;
		indices[3] = 1;
		indices[4] = 2;
		indices[5] = 3;
		pGFX->SetTexture( 0, 0 );
		pGFX->SetShadingEffect( 15 );
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->DrawTemp();
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
	}
	if ( bEnableWarFog && pTerrain )
		pTerrain->DrawWarFog();
	if ( bEnableUnits )
		DrawMeshesChecked( pDrawVisitor->aviation, pGFX, bEnableBBs, sun, &(vViewVolumePlanes[0]) );
	// The aircraft's own icons, over them: drawn with the other icons (as in
	// 2003) a plane painted over its health bar wherever the two met.
	if ( bEnableObjects && !pDrawVisitor->aircraftIcons.empty() )
	{
		SetupScreenDirectTransform( pGFX, matScreenProjection, bScaleGameplayProjection );
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->SetShadingEffect( 14 );
		DrawSprites( pDrawVisitor->aircraftIcons );
		pGFX->SetShadingEffect( 11 );
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
		RestoreGameplayDirectTransform( pGFX, matGameplayProjection, bScaleGameplayProjection );
	}
	if ( bScaleGameplayProjection )
		pGFX->SetProjectionTransform( matScreenProjection );
	pGFX->SetupDirectTransform();
	pGFX->SetDepthBufferMode( GFXDB_NONE );
	if ( pFrameSelection->IsActive() )
		pFrameSelection->Draw( pGFX );
	if ( !squads.empty() ) 
	{
		CVec2 vPos( 5, 5 );
		pGFX->SetShadingEffect( 3 );
		for ( CSquadVisObjList::iterator it = squads.begin(); it != squads.end(); ++it )
		{
			(*it)->SetPosition( vPos );
			(*it)->Draw( pGFX );
			vPos.y += 35;
		}
	}
	if ( !pDrawVisitor->uiObjects.empty() && bShowUI ) 
	{
		pGFX->SetShadingEffect( 3 );
		for ( CDrawVisitor::CUIObjectsList::const_iterator it = pDrawVisitor->uiObjects.begin(); it != pDrawVisitor->uiObjects.end(); ++it )
		{
			switch ( it->eType ) 
			{
				case SUIObject::TYPE_RECTS:
					pGFX->SetTexture( 0, it->pTexture );
					if ( it->nShadingEffect != -1 )
					{
						// The UI rect path draws under 305, the UI-only clone
						// of effect 3 with a linear sampler (effects.zig):
						// every VisitUIRects caller records 3, but 3 is shared
						// with the world sprite passes and must stay point
						// there. VisitUIRects's inward half-texel UV inset is
						// what makes linear safe against atlas bleed on this
						// path.
						pGFX->SetShadingEffect( it->nShadingEffect == 3 ? 305 : it->nShadingEffect );
					}
					pGFX->DrawRects( &(it->rects[0]), it->rects.size() );
					break;
				case SUIObject::TYPE_TEXT:
					if ( it->dwColor != 0 )
					  it->pText->SetColor( it->dwColor );
					pGFX->SetShadingEffect( 3 );
					pGFX->DrawText( it->pText, it->rcRect, it->nY, it->dwFlags );
					break;
				case SUIObject::TYPE_CUSTOM:
					it->pElement->Draw( pGFX );
					break;
			}
		}
	}
	/*
	if ( !uiScreens.empty() && bShowUI )
	{
		pGFX->SetShadingEffect( 3 );
		for ( std::list< CPtr<IUIScreen> >::iterator it = uiScreens.begin(); it != uiScreens.end(); ++it )
			(*it)->Draw( pGFX );
	}
	*/
	if ( tooltip.bHasText )
	{
		pGFX->SetTexture( 0, 0 );
		SGFXRect2 gfxRect;
		gfxRect.rect.Set( tooltip.rcRect.x1, tooltip.rcRect.y1, tooltip.rcRect.x2, tooltip.rcRect.y2 );
		gfxRect.rect.Inflate( tooltip.nPadding, tooltip.nPadding );
		gfxRect.maps.SetEmpty();
		gfxRect.fZ = 0;
		// Semi-transparent, on the plate the constants name rather than a flat black:
		// three quarters opaque (TOOLTIP_DEFAULT_GROUND_COLOR) lets the screen behind
		// the hint show through, while at just over half alpha the unit card, its bars
		// and its numbers read straight through the amber text. A mod sets its own
		// with Scene.Colors.ToolTip.Ground.Color.
		gfxRect.color = tooltip.dwGroundColor;
		pGFX->DrawRects( &gfxRect, 1, true );
		// Two lines, one inside the other: at this size a single hairline is
		// thinner than the letters it encloses and the box loses its edge.
		gfxRect.color = tooltip.dwBorderColor;
		for ( int nLine = 0; nLine < tooltip.nFrameWidth; ++nLine )
		{
			pGFX->DrawRects( &gfxRect, 1, false );
			gfxRect.rect.Deflate( 1, 1 );
		}
		pGFX->DrawText( tooltip.pText, tooltip.rcRect, 0, FNT_FORMAT_CENTER );
	}
	if ( !alwaysObjects.empty() )
	{
		const NTimer::STime currTime = pTimer->GetGameTime();
		for ( CSceneObjectsList::iterator it = alwaysObjects.begin(); it != alwaysObjects.end(); )
		{
			if ( (*it)->Update(currTime) == false )
				it = alwaysObjects.erase( it );
			else
			{
				(*it)->Draw( pGFX );
				++it;
			}
		}
	}
	if ( pCursor )
	{
		pCursor->GetPos();
		pCursor->Draw( pGFX );
	}
	if ( bEnableDepthComplexity )
	{
		pGFX->SetShadingEffect( 301 );
		SGFXRect2 rect;
		rect.rect = pGFX->GetScreenRect();
		rect.fZ = 0;
		for ( int i=0; i<20; ++i )
		{
			pGFX->SetShadingEffect( 310 + i );
			pGFX->DrawRects( &rect, 1 );
		}
		pGFX->SetShadingEffect( 302 );
	}
	pGFX->SetDepthBufferMode( GFXDB_USE_Z );
	pGFX->RestoreTransform();
	pDrawVisitor->Clear();
}
class CSpritesSortFunctional
{
public:
	const bool operator()( const SBasicSpriteInfo *pSp1, const SBasicSpriteInfo *pSp2 ) const
	{
		if ( (pSp1->dwCheckFlags & 0xffff0000) == (pSp2->dwCheckFlags & 0xffff0000) ) 
			return pSp1->pTexture == pSp2->pTexture ? pSp1->relpos.z > pSp2->relpos.z : pSp1->pTexture < pSp2->pTexture;
		else
			return (pSp1->dwCheckFlags & 0xffff0000) < (pSp2->dwCheckFlags & 0xffff0000);
	}
};
// The objects' pictures in a turned view (Remastered, a camera step or a sun
// turn other than 0): by priority, then the farther first, whatever its
// picture. A picture is blended over what is drawn and
// writes depth wherever it is not clear, its soft edge and the faint pixels
// around a winter tree's twigs too, so an object behind a tree that was drawn
// after it (CSpritesSortFunctional draws picture by picture) lost every pixel
// under them: of a container behind a double tree three quarters, four in ten
// of them under twigs in earnest (review 2026-12-07, the first USSR mission
// at step 1). Far to near, the tree lies over the container. The pictures of
// one kind are no longer drawn in one go.
class CSpritesFarFirstFunctional
{
public:
	const bool operator()( const SBasicSpriteInfo *pSp1, const SBasicSpriteInfo *pSp2 ) const
	{
		if ( (pSp1->dwCheckFlags & 0xffff0000) != (pSp2->dwCheckFlags & 0xffff0000) )
			return (pSp1->dwCheckFlags & 0xffff0000) < (pSp2->dwCheckFlags & 0xffff0000);
		if ( pSp1->relpos.z != pSp2->relpos.z )
			return pSp1->relpos.z > pSp2->relpos.z;
		return pSp1->pTexture < pSp2->pTexture;
	}
};
static struct SSpritesPackToDraw
{
	std::vector<const SSpriteInfo*> sprites;
	IGFXTexture *pTexture;
} sprites2Draw;
static struct SComplexSpritesPackToDraw
{
	std::vector<const SComplexSpriteInfo*> sprites;
	IGFXTexture *pTexture;
} complexsprites2Draw;

template <class TYPE>
inline void Reserve2Draw( TYPE &sprites, const int nNumElements )
{
	sprites.sprites.resize( 0 );
	sprites.sprites.reserve( nNumElements );
	sprites.pTexture = 0;
}
inline void ReserveSprites2Draw( const int nNumElements )
{
	Reserve2Draw( sprites2Draw, nNumElements );
	Reserve2Draw( complexsprites2Draw, nNumElements );
}
template <class TDepthCalculator>
void DrawSprites( CSpriteVisList &sprites, const TDepthCalculator &calculator,
								  const CTRect<float> &rcScreen, IGFX *pGFX, const bool bFarFirst = false )
{
	const int nNumSprites = sprites.size();
	// stable_sort: sprites that compare equal have to keep the order the scene
	// handed them over in, or equally-deep sprites swap and the overdraw flips.
	if ( bFarFirst )
		std::stable_sort( sprites.begin(), sprites.end(), CSpritesFarFirstFunctional() );
	else
		std::stable_sort( sprites.begin(), sprites.end(), CSpritesSortFunctional() );
	ReserveSprites2Draw( nNumSprites );
	for ( CSpriteVisList::const_iterator it = sprites.begin(); it != sprites.end(); ++it )
	{
		if ( bFarFirst )
		{
			// Far to near holds across the two kinds of pack as well: the one
			// gathered of the other kind is drawn before this picture joins its own.
			if ( (*it)->type != SBasicSpriteInfo::TYPE_NORMAL_SPRITE && !sprites2Draw.sprites.empty() )
			{
				DrawSingleSpritesPack( sprites2Draw.sprites, calculator, rcScreen, pGFX );
				Reserve2Draw( sprites2Draw, nNumSprites );
			}
			if ( (*it)->type != SBasicSpriteInfo::TYPE_COMPLEX_SPRITE && !complexsprites2Draw.sprites.empty() )
			{
				DrawComplexSpritesPack( complexsprites2Draw.sprites, calculator, rcScreen, pGFX );
				Reserve2Draw( complexsprites2Draw, nNumSprites );
			}
		}
		switch ( (*it)->type )
		{
			case SBasicSpriteInfo::TYPE_NORMAL_SPRITE:
				if ( (*it)->pTexture != sprites2Draw.pTexture )
				{
					if ( !sprites2Draw.sprites.empty() ) 
					{
						DrawSingleSpritesPack( sprites2Draw.sprites, calculator, rcScreen, pGFX );
						Reserve2Draw( sprites2Draw, nNumSprites );
					}
					sprites2Draw.pTexture = (*it)->pTexture;
				}
				sprites2Draw.sprites.push_back( static_cast<const SSpriteInfo*>(*it) );
				break;
			case SBasicSpriteInfo::TYPE_COMPLEX_SPRITE:
				if ( (*it)->pTexture != complexsprites2Draw.pTexture ) 
				{
					if ( !complexsprites2Draw.sprites.empty() ) 
					{
						DrawComplexSpritesPack( complexsprites2Draw.sprites, calculator, rcScreen, pGFX );
						Reserve2Draw( complexsprites2Draw, nNumSprites );
					}
					complexsprites2Draw.pTexture = (*it)->pTexture;
				}
				complexsprites2Draw.sprites.push_back( static_cast<const SComplexSpriteInfo*>(*it) );
				break;
		}
	}
	if ( !sprites2Draw.sprites.empty() ) 
		DrawSingleSpritesPack( sprites2Draw.sprites, calculator, rcScreen, pGFX );
	if ( !complexsprites2Draw.sprites.empty() ) 
		DrawComplexSpritesPack( complexsprites2Draw.sprites, calculator, rcScreen, pGFX );
}
#ifdef _USE_HWTL
typedef SGFXLVertex SSpriteVertex;
#else
typedef SGFXTLVertex SSpriteVertex;
#endif // _USE_HWTL
static CRawBuffer<SSpriteVertex> drawvertices;
static CRawBuffer<WORD> drawindices;
// The squares gathered of the packs that share pFirst's picture, drawn: with
// its twin where it has one and the pass has the frame's ground (g_nLandPass:
// effect 307 or 306, clones of the objects' own 3 it goes back to).
static bool DrawPackTemp( IGFX *pGFX, const SBasicSpriteInfo *pFirst )
{
	if ( g_nLandPass == 0 || pFirst->pLandTexture == 0 )
		return DrawTemp( pGFX, drawvertices, drawindices );
	pGFX->SetTexture( 1, pFirst->pLandTexture );
	pGFX->SetShadingEffect( g_nLandPass == 1 ? 307 : 306 );
	const bool bDrawn = DrawTemp( pGFX, drawvertices, drawindices );
	pGFX->SetShadingEffect( 3 );
	pGFX->SetTexture( 1, 0 );
	return bDrawn;
}
class CNormalDepthCalculator
{
	const float fZBias;
	const float fZBias2;
	const float fSpriteScale;
public:
	CNormalDepthCalculator( const float _fZBias, const float _fZBias2, const float _fSpriteScale ) : fZBias( _fZBias ), fZBias2( _fZBias2 ), fSpriteScale( _fSpriteScale ) {  }
	const float GetZ1( const SSpriteInfo *pInfo ) const 
	{ 
		return pInfo->relpos.z - fZBias*(pInfo->rect.y2 - pInfo->fDepthLeft)*fSpriteScale + fZBias2*pInfo->fDepthLeft*fSpriteScale;
	}
	const float GetZ2( const SSpriteInfo *pInfo ) const 
	{ 
		return pInfo->relpos.z - fZBias*(pInfo->rect.y1 - pInfo->fDepthLeft)*fSpriteScale + fZBias2*pInfo->fDepthLeft*fSpriteScale;
	}
	const float GetZ3( const SSpriteInfo *pInfo ) const 
	{ 
		return pInfo->relpos.z - fZBias*(pInfo->rect.y2 - pInfo->fDepthRight)*fSpriteScale + fZBias2*pInfo->fDepthRight*fSpriteScale;
	}
	const float GetZ4( const SSpriteInfo *pInfo ) const 
	{ 
		return pInfo->relpos.z - fZBias*(pInfo->rect.y1 - pInfo->fDepthRight)*fSpriteScale + fZBias2*pInfo->fDepthRight*fSpriteScale;
	}
	const float GetZ1( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const 
	{ 
		return pInfo->relpos.z - fZBias*(square.vLeftTop.y + square.fDepthLeft + square.fSize)*fSpriteScale + fZBias2*square.fDepthLeft*fSpriteScale;
	}
	const float GetZ2( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const 
	{ 
		return pInfo->relpos.z - fZBias*(square.vLeftTop.y + square.fDepthLeft)*fSpriteScale + fZBias2*square.fDepthLeft*fSpriteScale;
	}
	const float GetZ3( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const 
	{ 
		return pInfo->relpos.z - fZBias*(square.vLeftTop.y + square.fDepthRight + square.fSize)*fSpriteScale + fZBias2*square.fDepthRight*fSpriteScale;
	}
	const float GetZ4( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const 
	{ 
		return pInfo->relpos.z - fZBias*(square.vLeftTop.y + square.fDepthRight)*fSpriteScale + fZBias2*square.fDepthRight*fSpriteScale;
	}
};
class CTerrainDepthCalculator
{
public:
	const float GetZ1( const SSpriteInfo *pInfo ) const { return 0.999999f; }
	const float GetZ2( const SSpriteInfo *pInfo ) const { return 0.999999f; }
	const float GetZ3( const SSpriteInfo *pInfo ) const { return 0.999999f; }
	const float GetZ4( const SSpriteInfo *pInfo ) const { return 0.999999f; }
	const float GetZ1( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const { return 0.999999f; }
	const float GetZ2( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const { return 0.999999f; }
	const float GetZ3( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const { return 0.999999f; }
	const float GetZ4( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square ) const { return 0.999999f; }
};
inline const DWORD GetFlags( const float x1, const float y1, const float x2, const float y2, const float x, const float y )
{
	const float t1 = x - x1, t2 = y - y1, t3 = x2 - x - 1.0f, t4 = y2 - y - 1.0f;
	return (  FP_BITS_CONST(t1) >> 31 ) |
				 (( FP_BITS_CONST(t2) >> 30 ) & 2 ) |
				 (( FP_BITS_CONST(t3) >> 29 ) & 4 ) |
				 (( FP_BITS_CONST(t4) >> 28 ) & 8 );
}

inline const DWORD CheckForRect( const CTRect<float> &rect, const float x, const float y )
{
	return GetFlags( rect.x1, rect.y1, rect.x2, rect.y2, x, y );
}
// The Remastered camera turn (SBasicSpriteInfo's bMirror and nFlatTurn)
// moves a square's four vertices, set up as the 2003 view draws them (0 and 1
// on the left, 2 and 3 on the right). Mirrored about the zero cross's column
// (as bk-views mirrors a 2003 picture), the left and right vertices trade
// places, so the square keeps its winding and each vertex its depth; then the
// corners turn as flat ground about the zero cross. Along an axis the turn
// reverses (a mirror, a half turn) point sampling picks the texel one further
// along the square for every pixel, which leaves a foreign column at one edge
// and drops one at the other: the mapping goes back one texel there (twice the
// half-texel shift; measured on a mirrored bench, pixel for pixel the 2003
// picture mirrored). At an odd step, where the square is stretched 2:1, the
// mapping is pulled half a texel inside the square instead.
inline void TurnSquare( SSpriteVertex *pVertices, const SBasicSpriteInfo *pInfo, const float fScrDiff,
												const float fTexDiffX, const float fTexDiffY )
{
	bool bReverseX = false, bReverseY = false;
	if ( pInfo->bMirror )
	{
		std::swap( pVertices[0], pVertices[2] );
		std::swap( pVertices[1], pVertices[3] );
		for ( int i = 0; i < 4; ++i )
			pVertices[i].x = 2.0f * ( pInfo->relpos.x + fScrDiff ) + 1.0f - pVertices[i].x;
		bReverseX = true;
	}
	for ( int i = 0; i < 4 && pInfo->nFlatTurn != 0; ++i )
	{
		float fX = pVertices[i].x - fScrDiff - pInfo->relpos.x - 0.5f;
		float fY = pVertices[i].y - fScrDiff - pInfo->relpos.y - 0.5f;
		pInfo->TurnOffset( &fX, &fY );
		pVertices[i].x = pInfo->relpos.x + 0.5f + fX + fScrDiff;
		pVertices[i].y = pInfo->relpos.y + 0.5f + fY + fScrDiff;
	}
	if ( pInfo->nFlatTurn == 2 )
	{
		bReverseX = !bReverseX;
		bReverseY = true;
	}
	if ( ( pInfo->nFlatTurn & 1 ) == 0 )
	{
		for ( int i = 0; i < 4; ++i )
		{
			if ( bReverseX )
				pVertices[i].tu += 2.0f * fTexDiffX;
			if ( bReverseY )
				pVertices[i].tv += 2.0f * fTexDiffY;
		}
		return;
	}
	const float fMinU = Min( pVertices[0].tu, pVertices[2].tu ), fMaxU = Max( pVertices[0].tu, pVertices[2].tu );
	const float fMinV = Min( pVertices[0].tv, pVertices[1].tv ), fMaxV = Max( pVertices[0].tv, pVertices[1].tv );
	for ( int i = 0; i < 4; ++i )
	{
		pVertices[i].tu = pVertices[i].tu == fMinU ? fMinU - 2.0f * fTexDiffX : fMaxU;
		pVertices[i].tv = pVertices[i].tv == fMinV ? fMinV - 2.0f * fTexDiffY : fMaxV;
	}
}
// A shadow cast from a picture (SBasicSpriteInfo's bCast): the square's
// corners go where the frame's map lays them (the draw visitor's fCast), and
// it is drawn black whatever the picture's colours are. A map that turns the
// square over trades its left and right vertices, which keeps the winding.
// The texture mapping is pulled half a texel inside the square, as for a
// square stretched by a quarter turn, so a sheared edge samples no neighbour
// of the atlas.
inline void CastSquare( SSpriteVertex *pVertices, const SBasicSpriteInfo *pInfo, const float fScrDiff,
												const float fTexDiffX, const float fTexDiffY )
{
	for ( int i = 0; i < 4; ++i )
	{
		float fX = pVertices[i].x - fScrDiff, fY = pVertices[i].y - fScrDiff;
		pInfo->CastPoint( &fX, &fY );
		pVertices[i].x = fX + fScrDiff;
		pVertices[i].y = fY + fScrDiff;
		pVertices[i].color = pVertices[i].color & 0xff000000;
	}
	const float fMinU = Min( pVertices[0].tu, pVertices[2].tu ), fMaxU = Max( pVertices[0].tu, pVertices[2].tu );
	const float fMinV = Min( pVertices[0].tv, pVertices[1].tv ), fMaxV = Max( pVertices[0].tv, pVertices[1].tv );
	for ( int i = 0; i < 4; ++i )
	{
		pVertices[i].tu = pVertices[i].tu == fMinU ? fMinU - 2.0f * fTexDiffX : fMaxU;
		pVertices[i].tv = pVertices[i].tv == fMinV ? fMinV - 2.0f * fTexDiffY : fMaxV;
	}
	if ( pInfo->fCast[0] * pInfo->fCast[3] - pInfo->fCast[1] * pInfo->fCast[2] < 0 )
	{
		std::swap( pVertices[0], pVertices[2] );
		std::swap( pVertices[1], pVertices[3] );
	}
}
template <class TDepthCalculator>
int AddSquare( const SComplexSpriteInfo *pInfo, const SSpritesPack::SSprite::SSquare &square, const WORD wCurrVertex,
							 const TDepthCalculator &calculator, const CTRect<float> &rcScreen,
							 const float fTexDiffX, const float fTexDiffY, const float fScrDiff, const float fSpriteScale,
							 const float fTexInsetX, const float fTexInsetY )
{
	const float fX1 = MINT( pInfo->relpos.x + square.vLeftTop.x * fSpriteScale ) + fScrDiff;
	const float fX2 = MINT( pInfo->relpos.x + ( square.vLeftTop.x + square.fSize ) * fSpriteScale ) + fScrDiff;
	const float fY1 = MINT( pInfo->relpos.y + square.vLeftTop.y * fSpriteScale ) + fScrDiff;
	const float fY2 = MINT( pInfo->relpos.y + ( square.vLeftTop.y + square.fSize ) * fSpriteScale ) + fScrDiff;
	if ( (pInfo->dwCheckFlags & 1) && !pInfo->bMirror && pInfo->nFlatTurn == 0 && !pInfo->bCast ) 
	{
		const DWORD dwPoint1 = CheckForRect( rcScreen, fX1, fY2 );
		const DWORD dwPoint2 = CheckForRect( rcScreen, fX1, fY1 );
		const DWORD dwPoint3 = CheckForRect( rcScreen, fX2, fY2 );
		const DWORD dwPoint4 = CheckForRect( rcScreen, fX2, fY1 );
		if ( (dwPoint1 & dwPoint2 & dwPoint3 & dwPoint4) != 0 ) 
			return 0;
	}
	const float fZ1 = calculator.GetZ1( pInfo, square );
	const float fZ2 = calculator.GetZ2( pInfo, square );
	const float fZ3 = calculator.GetZ3( pInfo, square );
	const float fZ4 = calculator.GetZ4( pInfo, square );
	// The inset shrinks the mapping toward the frame's interior; mirrored
	// frames (x1 > x2) flip its sign with the mapping direction.
	const float fInsX = square.rcMaps.x2 >= square.rcMaps.x1 ? fTexInsetX : -fTexInsetX;
	const float fInsY = square.rcMaps.y2 >= square.rcMaps.y1 ? fTexInsetY : -fTexInsetY;
	const float fMapX1 = square.rcMaps.x1 + fTexDiffX + fInsX;
	const float fMapY1 = square.rcMaps.y1 + fTexDiffY + fInsY;
	const float fMapX2 = square.rcMaps.x2 + fTexDiffX - fInsX;
	const float fMapY2 = square.rcMaps.y2 + fTexDiffY - fInsY;
	SSpriteVertex *pVertices = Resize2Fit( drawvertices, 4 );
	pVertices->Setup( fX1, fY2, fZ1, 1, pInfo->color, pInfo->specular, fMapX1, fMapY2 );
	++pVertices;
	pVertices->Setup( fX1, fY1, fZ2, 1, pInfo->color, pInfo->specular, fMapX1, fMapY1 );
	++pVertices;
	pVertices->Setup( fX2, fY2, fZ3, 1, pInfo->color, pInfo->specular, fMapX2, fMapY2 );
	++pVertices;
	pVertices->Setup( fX2, fY1, fZ4, 1, pInfo->color, pInfo->specular, fMapX2, fMapY1 );
	++pVertices;
	if ( pInfo->bMirror || pInfo->nFlatTurn != 0 )
		TurnSquare( pVertices - 4, pInfo, fScrDiff, fTexDiffX, fTexDiffY );
	if ( pInfo->bCast )
		CastSquare( pVertices - 4, pInfo, fScrDiff, fTexDiffX, fTexDiffY );
	WORD *pIndices = Resize2Fit( drawindices, 6 );
	*pIndices++ = wCurrVertex + 2;
	*pIndices++ = wCurrVertex + 1;
	*pIndices++ = wCurrVertex + 0;
	*pIndices++ = wCurrVertex + 1;
	*pIndices++ = wCurrVertex + 2;
	*pIndices++ = wCurrVertex + 3;
	return 4;
}
template <class TDepthCalculator>
int AddSquare( const SSpriteInfo *pInfo, const WORD wCurrVertex,
							 const TDepthCalculator &calculator, const CTRect<float> &rcScreen,
							 const float fTexDiffX, const float fTexDiffY, const float fScrDiff, const float fSpriteScale,
							 const float fTexInsetX, const float fTexInsetY )
{
	const float fX1 = MINT( pInfo->relpos.x + pInfo->rect.x1 * fSpriteScale ) + fScrDiff;
	const float fX2 = MINT( pInfo->relpos.x + pInfo->rect.x2 * fSpriteScale ) + fScrDiff;
	const float fY1 = MINT( pInfo->relpos.y + pInfo->rect.y1 * fSpriteScale ) + fScrDiff;
	const float fY2 = MINT( pInfo->relpos.y + pInfo->rect.y2 * fSpriteScale ) + fScrDiff;
	if ( (pInfo->dwCheckFlags & 1) && !pInfo->bMirror && pInfo->nFlatTurn == 0 && !pInfo->bCast ) 
	{
		const DWORD dwPoint1 = CheckForRect( rcScreen, fX1, fY2 );
		const DWORD dwPoint2 = CheckForRect( rcScreen, fX1, fY1 );
		const DWORD dwPoint3 = CheckForRect( rcScreen, fX2, fY2 );
		const DWORD dwPoint4 = CheckForRect( rcScreen, fX2, fY1 );
		if ( (dwPoint1 & dwPoint2 & dwPoint3 & dwPoint4) != 0 ) 
			return 0;
	}
	const float fZ1 = calculator.GetZ1( pInfo );
	const float fZ2 = calculator.GetZ2( pInfo );
	const float fZ3 = calculator.GetZ3( pInfo );
	const float fZ4 = calculator.GetZ4( pInfo );
	const float fInsX = pInfo->maps.x2 >= pInfo->maps.x1 ? fTexInsetX : -fTexInsetX;
	const float fInsY = pInfo->maps.y2 >= pInfo->maps.y1 ? fTexInsetY : -fTexInsetY;
	const float fMapX1 = pInfo->maps.x1 + fTexDiffX + fInsX;
	const float fMapY1 = pInfo->maps.y1 + fTexDiffY + fInsY;
	const float fMapX2 = pInfo->maps.x2 + fTexDiffX - fInsX;
	const float fMapY2 = pInfo->maps.y2 + fTexDiffY - fInsY;
	SSpriteVertex *pVertices = Resize2Fit( drawvertices, 4 );
	pVertices->Setup( fX1, fY2, fZ1, 1, pInfo->color, pInfo->specular, fMapX1, fMapY2 );
	++pVertices;
	pVertices->Setup( fX1, fY1, fZ2, 1, pInfo->color, pInfo->specular, fMapX1, fMapY1 );
	++pVertices;
	pVertices->Setup( fX2, fY2, fZ3, 1, pInfo->color, pInfo->specular, fMapX2, fMapY2 );
	++pVertices;
	pVertices->Setup( fX2, fY1, fZ4, 1, pInfo->color, pInfo->specular, fMapX2, fMapY1 );
	++pVertices;
	if ( pInfo->bMirror || pInfo->nFlatTurn != 0 )
		TurnSquare( pVertices - 4, pInfo, fScrDiff, fTexDiffX, fTexDiffY );
	if ( pInfo->bCast )
		CastSquare( pVertices - 4, pInfo, fScrDiff, fTexDiffX, fTexDiffY );
	WORD *pIndices = Resize2Fit( drawindices, 6 );
	*pIndices++ = wCurrVertex + 2;
	*pIndices++ = wCurrVertex + 1;
	*pIndices++ = wCurrVertex + 0;
	*pIndices++ = wCurrVertex + 1;
	*pIndices++ = wCurrVertex + 2;
	*pIndices++ = wCurrVertex + 3;
	return 4;
}
template <class TDepthCalculator>
bool DrawSingleSpritesPack( const std::vector<const SSpriteInfo*> &sprites, const TDepthCalculator &calculator, 
													  const CTRect<float> &rcScreen, IGFX *pGFX )
{
	if ( sprites.empty() )
		return false;
	const int nNumSprites = sprites.size();
	const float fSpriteScale = NSceneScreenScale::GetGameplayScale( rcScreen );
	const bool bFractionalScale = fabsf( fSpriteScale - floorf( fSpriteScale + 0.5f ) ) > 0.001f;
	float fTexDiffX = 0, fTexDiffY = 0, fScrDiff = -0.5f;
	float fTexInsetX = 0, fTexInsetY = 0;
	if ( sprites[0]->pTexture != 0 )
	{
		const float fTexelX = 1.0f / float( sprites[0]->pTexture->GetSizeX(0) );
		const float fTexelY = 1.0f / float( sprites[0]->pTexture->GetSizeY(0) );
		fScrDiff = -0.5f;
		if ( g_bShadowSpritePass && bFractionalScale )
		{
			// Linear filtering (see g_bShadowSpritePass): no half-texel shift,
			// a half-texel inset instead, so interpolation cannot reach the
			// neighbouring atlas frame.
			fTexInsetX = 0.5f * fTexelX;
			fTexInsetY = 0.5f * fTexelY;
		}
		else
		{
			// Point sampling. The half-texel shift is authored for a 1:1
			// texel-to-pixel mapping; at a zoom of s the first pixel of a
			// frame samples s times less of the texture, so an unscaled shift
			// underflows into the neighbouring atlas frame and draws a thin
			// line of foreign texels along every square border. Dividing by
			// the zoom keeps the first and last samples inside the frame; the
			// 0.4995 (instead of 0.5) absorbs the rounding jitter of the
			// integer-snapped quad edges without changing which texel any
			// whole-number zoom picks.
			fTexDiffX = -0.4995f * fTexelX / fSpriteScale;
			fTexDiffY = -0.4995f * fTexelY / fSpriteScale;
		}
	}
	WORD wCurrVertex = 0;
	DWORD dwSpecularCheck = 0;;
	drawvertices.resize( 0 );
	drawvertices.reserve( nNumSprites * 4 );
	drawindices.resize( 0 );
	drawindices.reserve( nNumSprites * 6 );
	_control87( _RC_CHOP, _MCW_RC );
	for ( std::vector<const SSpriteInfo*>::const_iterator it = sprites.begin(); it != sprites.end(); ++it )
	{
		wCurrVertex += AddSquare( *it, wCurrVertex, calculator, rcScreen, fTexDiffX, fTexDiffY, fScrDiff, fSpriteScale, fTexInsetX, fTexInsetY );
		dwSpecularCheck |= (*it)->specular;
	}
	_control87( _RC_NEAR, _MCW_RC );
	pGFX->EnableSpecular( dwSpecularCheck != 0xff000000 );
	pGFX->SetTexture( 0, sprites[0]->pTexture );
	// BK_SPRITE_TRACE reports what a sprite pack actually draws. The effect
	// sprites come out as a flat quad measuring a constant grey near 140 at
	// about 0.78 alpha, and a constant means the texture sample never varies:
	// either no texture is bound, so the quad shows only the vertex colour, or
	// the mapping rect collapsed onto a single texel. This tells the two apart
	// without another round of guessing.
	{
		static const char *pszSpriteTrace = getenv( "BK_SPRITE_TRACE" );
		if ( pszSpriteTrace != 0 )
		{
			static int nCalls = 0;
			if ( ( nCalls++ % 120 ) == 0 )
			{
				const SSpriteInfo *pFirst = sprites[0];
				NPlatform::TraceWriteFormat( "BK_SPRITE_TRACE: single pack=%d texture=%p maps=(%.4f,%.4f)-(%.4f,%.4f) color=%08x\n",
					nNumSprites, (const void *)pFirst->pTexture,
					pFirst->maps.x1, pFirst->maps.y1, pFirst->maps.x2, pFirst->maps.y2, pFirst->color );
			}
		}
	}
	return DrawTemp( pGFX, drawvertices, drawindices );
}
template <class TDepthCalculator>
bool DrawComplexSpritesPack( const std::vector<const SComplexSpriteInfo*> &sprites, const TDepthCalculator &calculator,
														 const CTRect<float> &rcScreen, IGFX *pGFX )
{
	if ( sprites.empty() )
		return false;
	const int nNumSprites = sprites.size();
	const float fSpriteScale = NSceneScreenScale::GetGameplayScale( rcScreen );
	const bool bFractionalScale = fabsf( fSpriteScale - floorf( fSpriteScale + 0.5f ) ) > 0.001f;
	float fTexDiffX = 0, fTexDiffY = 0, fScrDiff = -0.5f;
	float fTexInsetX = 0, fTexInsetY = 0;
	if ( sprites[0]->pTexture != 0 )
	{
		// Shift vs inset: same reasoning as DrawSingleSpritesPack above.
		const float fTexelX = 1.0f / float( sprites[0]->pTexture->GetSizeX(0) );
		const float fTexelY = 1.0f / float( sprites[0]->pTexture->GetSizeY(0) );
		fScrDiff = -0.5f;
		if ( g_bShadowSpritePass && bFractionalScale )
		{
			fTexInsetX = 0.5f * fTexelX;
			fTexInsetY = 0.5f * fTexelY;
		}
		else
		{
			fTexDiffX = -0.4995f * fTexelX / fSpriteScale;
			fTexDiffY = -0.4995f * fTexelY / fSpriteScale;
		}
	}
	int nNumSquares = 0;
	for ( std::vector<const SComplexSpriteInfo*>::const_iterator it = sprites.begin(); it != sprites.end(); ++it )
		nNumSquares += (*it)->pSprite->squares.size();
	drawvertices.resize( 0 );
	drawvertices.reserve( nNumSquares * 4 );
	drawindices.resize( 0 );
	drawindices.reserve( nNumSquares * 6 );
	DWORD dwSpecularCheck = 0;
	WORD wCurrVertex = 0;
	_control87( _RC_CHOP, _MCW_RC );
	for ( std::vector<const SComplexSpriteInfo*>::const_iterator sprite = sprites.begin(); sprite != sprites.end(); ++sprite )
	{
		const SComplexSpriteInfo *pInfo = *sprite;
		dwSpecularCheck |= pInfo->specular;
		for ( SSpritesPack::SSprite::CSquaresList::const_iterator it = pInfo->pSprite->squares.begin(); it != pInfo->pSprite->squares.end(); ++it )
		{
			if ( drawvertices.size() > 65000 ) 
			{
				_control87( _RC_NEAR, _MCW_RC );
				pGFX->EnableSpecular( dwSpecularCheck != 0xff000000 );
				pGFX->SetTexture( 0, sprites[0]->pTexture );
				DrawPackTemp( pGFX, sprites[0] );
				_control87( _RC_CHOP, _MCW_RC );
				drawvertices.resize( 0 );
				drawvertices.reserve( nNumSquares * 4 );
				drawindices.resize( 0 );
				drawindices.reserve( nNumSquares * 6 );
			}
			wCurrVertex += AddSquare( *sprite, *it, wCurrVertex, calculator, rcScreen, fTexDiffX, fTexDiffY, fScrDiff, fSpriteScale, fTexInsetX, fTexInsetY );
		}
	}
	_control87( _RC_NEAR, _MCW_RC );
	pGFX->EnableSpecular( dwSpecularCheck != 0xff000000 );
	pGFX->SetTexture( 0, sprites[0]->pTexture );
	{
		static const char *pszSpriteTrace = getenv( "BK_SPRITE_TRACE" );
		if ( pszSpriteTrace != 0 )
		{
			static int nCalls = 0;
			if ( ( nCalls++ % 120 ) == 0 )
			{
				const SComplexSpriteInfo *pFirst = sprites[0];
				const int nSquares = pFirst->pSprite != 0 ? int( pFirst->pSprite->squares.size() ) : -1;
				NPlatform::TraceWriteFormat( "BK_SPRITE_TRACE: complex pack=%d squares=%d texture=%p color=%08x\n",
					nNumSprites, nSquares, (const void *)pFirst->pTexture, pFirst->color );
			}
		}
	}
	return DrawPackTemp( pGFX, sprites[0] );
}
void CScene::DrawSprites( CSpriteVisList &sprites, const bool bFarFirst )
{
	if ( sprites.empty() )
		return;
	const CTRect<float> rcScreen = pGFX->GetScreenRect();
	::DrawSprites( sprites, CNormalDepthCalculator(fZBias, fZBias2, NSceneScreenScale::GetGameplayScale(rcScreen)), rcScreen, pGFX, bFarFirst );
}
// The ground pass of the pictures with a twin among sprites (g_nLandPass 1),
// one picture a draw: they are few, and each is laid where the objects' pass
// lays it again.
bool CScene::DrawLands( CSpriteVisList &sprites )
{
	const CTRect<float> rcScreen = pGFX->GetScreenRect();
	const CNormalDepthCalculator calculator( fZBias, fZBias2, NSceneScreenScale::GetGameplayScale(rcScreen) );
	std::vector<const SComplexSpriteInfo*> one( 1 );
	bool bDrawn = false;
	for ( CSpriteVisList::const_iterator it = sprites.begin(); it != sprites.end(); ++it )
	{
		if ( (*it)->type != SBasicSpriteInfo::TYPE_COMPLEX_SPRITE || (*it)->pLandTexture == 0 )
			continue;
		one[0] = static_cast<const SComplexSpriteInfo*>( *it );
		DrawComplexSpritesPack( one, calculator, rcScreen, pGFX );
		bDrawn = true;
	}
	return bDrawn;
}
void CScene::DrawTerraObjects( CSpriteVisList &sprites )
{
	if ( sprites.empty() )
		return;
	::DrawSprites( sprites, CTerrainDepthCalculator(), pGFX->GetScreenRect(), pGFX );
}
void CScene::DrawParticles( const CParticlesVisList &particles )
{
	if ( particles.empty() )
		return;
	int nNumParticles = particles.size();
	DrawSingleParticlesPack( particles, nNumParticles );
}
inline void FastRotate( float *pfX, float *pfY, const float fX, const float fY, const float fCos, const float fSin )
{
	*pfX = fX*fCos - fY*fSin;
	*pfY = fX*fSin + fY*fCos;
}
void CScene::DrawSingleParticlesPack( const CParticlesVisList &particles, int nNumParticles )
{
	SSpriteVertex *pVertices = (SSpriteVertex*)pGFX->GetTempVertices( nNumParticles * 4, SSpriteVertex::format, GFXPT_TRIANGLELIST );
	WORD *pIndices = (WORD*)pGFX->GetTempIndices( nNumParticles * 6, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
	WORD wCurrVertex = 0;
	bool bSpecularEnable = false;
	float fX, fY;
	const float fSpriteScale = NSceneScreenScale::GetGameplayScale( pGFX->GetScreenRect() );
	for ( CParticlesVisList::const_iterator it = particles.begin(); it != particles.end(); ++it, wCurrVertex += 4 )
	{
		const SParticleInfo &info = *it;
		const int nAngleCalibrated = FSinCosMakeAngleChecked( info.fAngle );
		const float fCos = FCosCalibrated( nAngleCalibrated );
		const float fSin = FSinCalibrated( nAngleCalibrated );
		const float fSize = info.fSize * fSpriteScale;
		FastRotate( &fX, &fY, -fSize, +fSize, fCos, fSin );
		pVertices->Setup( info.vPos.x + fX, info.vPos.y + fY, info.vPos.z - fZBias*fY, 1, 
			                info.color, info.specular, info.maps.x1, info.maps.y2 );
		++pVertices;

		FastRotate( &fX, &fY, -fSize, -fSize, fCos, fSin );
		pVertices->Setup( info.vPos.x + fX, info.vPos.y + fY, info.vPos.z - fZBias*fY, 1, 
			                info.color, info.specular, info.maps.x1, info.maps.y1 );
		++pVertices;

		FastRotate( &fX, &fY, +fSize, +fSize, fCos, fSin );
		pVertices->Setup( info.vPos.x + fX, info.vPos.y + fY, info.vPos.z - fZBias*fY, 1, 
			                info.color, info.specular, info.maps.x2, info.maps.y2 );
		++pVertices;

		FastRotate( &fX, &fY, +fSize, -fSize, fCos, fSin );
		pVertices->Setup( info.vPos.x + fX, info.vPos.y + fY, info.vPos.z - fZBias*fY, 1, 
			                info.color, info.specular, info.maps.x2, info.maps.y1 );
		++pVertices;

		*pIndices++ = wCurrVertex + 2;
		*pIndices++ = wCurrVertex + 1;
		*pIndices++ = wCurrVertex + 0;
		*pIndices++ = wCurrVertex + 1;
		*pIndices++ = wCurrVertex + 2;
		*pIndices++ = wCurrVertex + 3;
		bSpecularEnable |= ( info.specular != 0xff000000 );
	}
	pGFX->EnableSpecular( bSpecularEnable );
	pGFX->DrawTemp();
}
void CScene::DrawMechTraces( const std::list<SMechTrace> &traces )
{
	const int nNumTraces = traces.size();
 
	if ( pTrackTexture == 0 )
		pTrackTexture = GetSingleton<ITextureManager>()->GetTexture("units\\technics\\tanktrack");
	pGFX->SetTexture( 0, pTrackTexture );
	CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( nNumTraces * 4, SGFXLVertex::format, GFXPT_TRIANGLELIST );
	CTempBufferLock<WORD> indices = pGFX->GetTempIndices( nNumTraces * 6, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
	SGFXLVertex *pVertex = vertices.GetBuffer();
	WORD *pIndex = indices.GetBuffer();
	WORD wCurrVertex = 0;
	for ( std::list<SMechTrace>::const_iterator it = traces.begin(); it != traces.end(); ++it, wCurrVertex += 4 )
	{
		const SMechTrace &trace = *it;
		pVertex->Setup( it->vCorners[0], it->dwColor, 0xff000000, CVec2(0, 0) );
		++pVertex;
		pVertex->Setup( it->vCorners[1], it->dwColor, 0xff000000, CVec2(1, 0) );
		++pVertex;
		pVertex->Setup( it->vCorners[2], it->dwColor, 0xff000000, CVec2(0, it->nNumTracks) );
		++pVertex;
		pVertex->Setup( it->vCorners[3], it->dwColor, 0xff000000, CVec2(1, it->nNumTracks) );
		++pVertex;
		*pIndex++ = wCurrVertex + 0;
		*pIndex++ = wCurrVertex + 1;
		*pIndex++ = wCurrVertex + 2;
		*pIndex++ = wCurrVertex + 1;
		*pIndex++ = wCurrVertex + 3;
		*pIndex++ = wCurrVertex + 2;
	}
	pGFX->DrawTemp();
}
void CScene::DrawGunTraces( const std::list<SGunTrace> &traces )
{
	const int nNumTraces = traces.size();

	CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( nNumTraces * 4, SGFXLVertex::format, GFXPT_TRIANGLELIST );
	CTempBufferLock<WORD> indices = pGFX->GetTempIndices( nNumTraces * 6, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
	SGFXLVertex *pVertex = vertices.GetBuffer();
	WORD *pIndex = indices.GetBuffer();
	WORD wCurrVertex = 0;
	for ( std::list<SGunTrace>::const_iterator it = traces.begin(); it != traces.end(); ++it, wCurrVertex += 4 )
	{
		const SGunTrace &trace = *it;
		pVertex->Setup( it->vPoints[0], dwGunTraceColor, 0xff000000, VNULL2 );
		++pVertex;
		pVertex->Setup( it->vPoints[1], dwGunTraceColor, 0xff000000, VNULL2 );
		++pVertex;
		pVertex->Setup( it->vPoints[2], dwGunTraceColor, 0xff000000, VNULL2 );
		++pVertex;
		pVertex->Setup( it->vPoints[3], dwGunTraceColor, 0xff000000, VNULL2 );
		++pVertex;
		*pIndex++ = wCurrVertex + 0;
		*pIndex++ = wCurrVertex + 1;
		*pIndex++ = wCurrVertex + 2;
		*pIndex++ = wCurrVertex + 0;
		*pIndex++ = wCurrVertex + 2;
		*pIndex++ = wCurrVertex + 3;
	}
	pGFX->DrawTemp();
}
void CScene::DrawRain()
{
	if ( rainDrops.size() != 0 )
	{
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 3 * rainDrops.size(), SGFXLVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 3 * rainDrops.size(), GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		int nCounter = 0;
		for ( std::vector<SRainDrop>::const_iterator it = rainDrops.begin(); it != rainDrops.end(); ++it )
		{
			vertices[nCounter].Setup( it->vPos, dwRainTopColor, 0xffffffff, VNULL2 );
			CVec3 vEnd = it->vPos + it->fLength * vRainDir;
			vEnd.x -= 1.5f;
			vertices[nCounter + 1].Setup( vEnd, dwRainBottomColor, 0xffffffff, VNULL2 );
			vEnd.x += 3.0f;
			vertices[nCounter + 2].Setup( vEnd, dwRainBottomColor, 0xffffffff, VNULL2 );
			indices[nCounter] = nCounter;
			indices[nCounter + 1] = nCounter + 1;
			indices[nCounter + 2] = nCounter + 2;
			nCounter += 3;
		}
		pGFX->SetTexture( 0, 0 );
		pGFX->SetShadingEffect( 3 );
		pGFX->SetWorldTransforms( 0, &MONE, 1 );
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->DrawTemp();
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
	}
}
void CScene::DrawMarkers()
{
	if ( bDrawArrow )
	{
		CVec3 vNDir;
		vNDir.x = - vArrowDir.y;
		vNDir.y = vArrowDir.x;
		vNDir.z = vArrowDir.z;
		const float fArrowLen = 20.0f;
		const float fArrowHeadLen = 5.0f;
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 7, SGFXLVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 9, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		vertices[0].Setup( vArrowStart + vNDir, dwArrowColor, 0xff000000, VNULL2 );
		vertices[1].Setup( vArrowStart - vNDir, dwArrowColor, 0xff000000, VNULL2 );
		vertices[2].Setup( vArrowStart + vArrowDir * ( fArrowLen - fArrowHeadLen ) + vNDir, dwArrowColor, 0xff000000, VNULL2 );
		vertices[3].Setup( vArrowStart + vArrowDir * ( fArrowLen - fArrowHeadLen ) - vNDir, dwArrowColor, 0xff000000, VNULL2 );
		vertices[4].Setup( vArrowStart + vArrowDir * ( fArrowLen - fArrowHeadLen ) + vNDir * 2.0f, dwArrowColor, 0xff000000, VNULL2 );
		vertices[5].Setup( vArrowStart + vArrowDir * ( fArrowLen - fArrowHeadLen ) - vNDir * 2.0f, dwArrowColor, 0xff000000, VNULL2 );
		vertices[6].Setup( vArrowStart + vArrowDir * fArrowLen, dwArrowColor, 0xff000000, VNULL2 );
		indices[0] = 0;
		indices[1] = 1;
		indices[2] = 2;
		indices[3] = 1;
		indices[4] = 3;
		indices[5] = 2;
		indices[6] = 4;
		indices[7] = 5;
		indices[8] = 6;
		pGFX->DrawTemp();
	}
	if ( !posMarkers.empty() )
	{
		float fShiftAngle = 0;
		if ( bRotateMarkers )
		{
			CVec2 vDir;
			vDir.Set( vArrowDir.x, vArrowDir.y );
			Normalize( &vDir );
			fShiftAngle = vDir.x < 0 ? -1.0f * acos( vDir.y ) : acos( vDir.y );
			fShiftAngle -= fArrowBegin;
		}
		for ( std::list<CVec3>::iterator it = posMarkers.begin(); it != posMarkers.end(); ++it )
		{
			CVec3 vPos = (*it);
			if ( bRotateMarkers )
			{
				vPos.Set( vPos.x * FCos( fShiftAngle ) + vPos.y * FSin( fShiftAngle ), - vPos.x * FSin( fShiftAngle ) + vPos.y * FCos( fShiftAngle ), vPos.z );
				vPos += vArrowStart;
			}
			const float fInnerRadius = 10;
			const float fOuterRadius = 15;
			const float fCosCoeff = 0.707f; //sqrt(2)/2
			const DWORD dwColor = 0x80000000 | dwMarkerColor;
			CTempBufferLock<SGFXLineVertex> vertices = pGFX->GetTempVertices( 18, SGFXLineVertex::format, GFXPT_TRIANGLESTRIP );
			vertices[0].Setup( vPos.x, vPos.y + fOuterRadius, vPos.z, dwColor );
			vertices[1].Setup( vPos.x, vPos.y + fInnerRadius, vPos.z, dwColor );
			vertices[2].Setup( vPos.x + fOuterRadius * fCosCoeff, vPos.y + fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[3].Setup( vPos.x + fInnerRadius * fCosCoeff, vPos.y + fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[4].Setup( vPos.x + fOuterRadius, vPos.y, vPos.z, dwColor );
			vertices[5].Setup( vPos.x + fInnerRadius, vPos.y, vPos.z, dwColor );
			vertices[6].Setup( vPos.x + fOuterRadius * fCosCoeff, vPos.y - fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[7].Setup( vPos.x + fInnerRadius * fCosCoeff, vPos.y - fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[8].Setup( vPos.x, vPos.y - fOuterRadius, vPos.z, dwColor );
			vertices[9].Setup( vPos.x, vPos.y - fInnerRadius, vPos.z, dwColor );
			vertices[10].Setup( vPos.x - fOuterRadius * fCosCoeff, vPos.y - fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[11].Setup( vPos.x - fInnerRadius * fCosCoeff, vPos.y - fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[12].Setup( vPos.x - fOuterRadius, vPos.y, vPos.z, dwColor );
			vertices[13].Setup( vPos.x - fInnerRadius, vPos.y, vPos.z, dwColor );
			vertices[14].Setup( vPos.x - fOuterRadius * fCosCoeff, vPos.y + fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[15].Setup( vPos.x - fInnerRadius * fCosCoeff, vPos.y + fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[16].Setup( vPos.x, vPos.y + fOuterRadius, vPos.z, dwColor );
			vertices[17].Setup( vPos.x, vPos.y + fInnerRadius, vPos.z, dwColor );
			pGFX->DrawTemp();
		}
	}
	const NTimer::STime nCurrentTime = GetSingleton<IGameTimer>()->GetAbsTime();
	for ( std::list<SClickMarker>::iterator it = clickMarkers.begin(); it != clickMarkers.end(); ) 
	{
		const float fStage = float( nCurrentTime - it->nStartTime ) / nMarkerLifetime;
		if ( fStage > 1 || fStage < 0 )
		{
			it = clickMarkers.erase( it );
		}	
		else
		{
			const float fInnerRadius = 15 * fStage;
			const float fOuterRadius = 20 * fStage;
			const float fCosCoeff = 0.707f; //sqrt(2)/2
			const CVec3 vPos = it->vPos;
			const DWORD dwColor = ( DWORD( 0xff * (1.0 - fStage) ) << 24 ) | dwMarkerColor;
			CTempBufferLock<SGFXLineVertex> vertices = pGFX->GetTempVertices( 18, SGFXLineVertex::format, GFXPT_TRIANGLESTRIP );
			vertices[0].Setup( vPos.x, vPos.y + fOuterRadius, vPos.z, dwColor );
			vertices[1].Setup( vPos.x, vPos.y + fInnerRadius, vPos.z, dwColor );
			vertices[2].Setup( vPos.x + fOuterRadius * fCosCoeff, vPos.y + fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[3].Setup( vPos.x + fInnerRadius * fCosCoeff, vPos.y + fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[4].Setup( vPos.x + fOuterRadius, vPos.y, vPos.z, dwColor );
			vertices[5].Setup( vPos.x + fInnerRadius, vPos.y, vPos.z, dwColor );
			vertices[6].Setup( vPos.x + fOuterRadius * fCosCoeff, vPos.y - fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[7].Setup( vPos.x + fInnerRadius * fCosCoeff, vPos.y - fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[8].Setup( vPos.x, vPos.y - fOuterRadius, vPos.z, dwColor );
			vertices[9].Setup( vPos.x, vPos.y - fInnerRadius, vPos.z, dwColor );
			vertices[10].Setup( vPos.x - fOuterRadius * fCosCoeff, vPos.y - fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[11].Setup( vPos.x - fInnerRadius * fCosCoeff, vPos.y - fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[12].Setup( vPos.x - fOuterRadius, vPos.y, vPos.z, dwColor );
			vertices[13].Setup( vPos.x - fInnerRadius, vPos.y, vPos.z, dwColor );
			vertices[14].Setup( vPos.x - fOuterRadius * fCosCoeff, vPos.y + fOuterRadius * fCosCoeff, vPos.z, dwColor );
			vertices[15].Setup( vPos.x - fInnerRadius * fCosCoeff, vPos.y + fInnerRadius * fCosCoeff, vPos.z, dwColor );
			vertices[16].Setup( vPos.x, vPos.y + fOuterRadius, vPos.z, dwColor );
			vertices[17].Setup( vPos.x, vPos.y + fInnerRadius, vPos.z, dwColor );
			pGFX->DrawTemp();
			++it;
		}
	}
}
void CScene::DrawSnow()
{
	if ( snowFlakes.size() != 0 )
	{
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 3 * snowFlakes.size(), SGFXLVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 3 * snowFlakes.size(), GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		int nCounter = 0;
		for ( std::vector<SSnowFlake>::const_iterator it = snowFlakes.begin(); it != snowFlakes.end(); ++it )
		{
			CVec3 vPos = it->vPos;
			vertices[nCounter].Setup( vPos, dwSnowColor, 0xffffffff, VNULL2 );
			vPos.z -= 3.0f;
			vertices[nCounter + 1].Setup( vPos, dwSnowColor, 0xffffffff, VNULL2 );
			vPos.x += 3.0f;
			vertices[nCounter + 2].Setup( vPos, dwSnowColor, 0xffffffff, VNULL2 );
			indices[nCounter] = nCounter;
			indices[nCounter + 1] = nCounter + 1;
			indices[nCounter + 2] = nCounter + 2;
			nCounter += 3;
		}
		pGFX->SetTexture( 0, 0 );
		pGFX->SetShadingEffect( 3 );
		pGFX->SetWorldTransforms( 0, &MONE, 1 );
		pGFX->SetDepthBufferMode( GFXDB_NONE );
		pGFX->DrawTemp();
		pGFX->SetDepthBufferMode( GFXDB_USE_Z );
	}
}
void CScene::DrawSand()
{
	if ( pSandTexture == 0 )
		pSandTexture = GetSingleton<ITextureManager>()->GetTexture( "effects\\particles\\sanddust" ); 
	int nNumCone = 0;
	for ( std::vector<SSandParticle>::const_iterator it = sandParticles.begin(); it != sandParticles.end(); ++it )
	{
		if ( it->bConeDraw )
			nNumCone++;
	}
	pGFX->SetTexture( 0, pSandTexture );
	pGFX->SetShadingEffect( 3 );
	pGFX->SetWorldTransforms( 0, &MONE, 1 );
	pGFX->SetDepthBufferMode( GFXDB_NONE );
	if ( nNumCone > 0 )
	{
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 4 * nNumCone, SGFXLVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 6 * nNumCone, GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		int nCounter = 0;
		int nIndCounter = 0;
		for ( std::vector<SSandParticle>::const_iterator it = sandParticles.begin(); it != sandParticles.end(); ++it )
		{
			if ( it->bConeDraw )
			{
				CVec3 vPos = it->vPos;
				vertices[nCounter].Setup( vPos, 0xffffffff, 0xff000000, VNULL2 );
				vPos.z += 40.0f;
				vertices[nCounter + 1].Setup( vPos, 0xffffffff, 0xff000000, CVec2(0.0f, 0.9f) );
				vPos.x += 40.0f;
				vertices[nCounter + 2].Setup( vPos, 0xffffffff, 0xff000000, CVec2(1.0f, 0.9f) );
				vPos.z -= 40.0f;
				vertices[nCounter + 3].Setup( vPos, 0xffffffff, 0xff000000, CVec2(1.0f, 0.0f) );
				indices[nIndCounter] = nCounter;
				indices[nIndCounter + 1] = nCounter + 2;
				indices[nIndCounter + 2] = nCounter + 1;
				indices[nIndCounter + 3] = nCounter;
				indices[nIndCounter + 4] = nCounter + 3;
				indices[nIndCounter + 5] = nCounter + 2;
				nCounter += 4;
				nIndCounter += 6;
			}
		}
		pGFX->DrawTemp();
	}
	if ( sandParticles.size() - nNumCone > 0 )
	{
		CTempBufferLock<SGFXLVertex> vertices = pGFX->GetTempVertices( 3 * (sandParticles.size() - nNumCone), SGFXLVertex::format, GFXPT_TRIANGLELIST );
		CTempBufferLock<WORD> indices = pGFX->GetTempIndices( 3 * (sandParticles.size() - nNumCone), GFXIF_INDEX16, GFXPT_TRIANGLELIST );
		int nCounter = 0;
		int nIndCounter = 0;
		for ( std::vector<SSandParticle>::const_iterator it = sandParticles.begin(); it != sandParticles.end(); ++it )
		{
			if ( !(it->bConeDraw) )
			{
				CVec3 vPos = it->vPos;
				vertices[nCounter].Setup( vPos, 0xffffffff, 0xffffffff, CVec2(0.0f, 0.9f) );
				vPos.z += 4.0f;
				vertices[nCounter + 1].Setup( vPos, 0xffffffff, 0xffffffff, CVec2(0.0f, 1.0f) );
				vPos.x += 4.0f;
				vertices[nCounter + 2].Setup( vPos, 0xffffffff, 0xffffffff, CVec2(1.0f, 1.0f) );
				indices[nIndCounter] = nCounter;
				indices[nIndCounter + 1] = nCounter + 2;
				indices[nIndCounter + 2] = nCounter + 1;
				nCounter += 3;
				nIndCounter += 3;
			}
		}
		pGFX->DrawTemp();
	}
	pGFX->SetDepthBufferMode( GFXDB_USE_Z );
}
bool UpdateMechTrace( SMechTrace *pTrace, const NTimer::STime &time )
{
	if ( time > pTrace->deathTime ) 
		return false;
	DWORD col = (DWORD)(pTrace->alpha + (1.0 - (pTrace->deathTime - time) / (float)(pTrace->deathTime - pTrace->birthTime)) * (255.0 - pTrace->alpha));
	pTrace->dwColor &= 0xFF000000;
	pTrace->dwColor |= ( col << 16 ) | ( col << 8 ) | col;
	return true;
}
bool UpdateGunTrace( SGunTrace *pTrace, const NTimer::STime &time, float fTraceLen )
{
	if ( time > pTrace->deathTime ) 
		return false;
	if ( time > pTrace->birthTime )
	{
		const float fTime = (time - pTrace->birthTime) / float(pTrace->deathTime - pTrace->birthTime);
		const float fTail = Clamp( fTime - fTraceLen, 0.0f, 1.0f );
		pTrace->vPoints[0] = pTrace->vStart + pTrace->vDir * fTail;
		pTrace->vPoints[1] = pTrace->vStart + pTrace->vDir * fTime;
		pTrace->vPoints[2] = pTrace->vPoints[1];
		pTrace->vPoints[3] = pTrace->vPoints[0];
		pTrace->vPoints[2].x += 1;
		pTrace->vPoints[3].x += 1;
		pTrace->vPoints[2].y += 1;
		pTrace->vPoints[3].y += 1;
		pTrace->vPoints[2].z += 1;
		pTrace->vPoints[3].z += 1;
	}
	return true;
}
void CScene::UpdateWeather()
{
	NTimer::STime time = GetSingleton<IGameTimer>()->GetAbsTime();
	if ( !bWeatherInitialized )
	{
		snowFlakes.resize( 0 );
		const std::string szSeason = GetGlobalVar( "World.Season", "Summer" );
		if ( strcmp( szSeason.c_str(), "Summer" ) == 0 )
			eCurrSetting = ST_RAIN;
		else if ( strcmp( szSeason.c_str(), "Winter" ) == 0 )
			eCurrSetting = ST_SNOW;
		else if ( strcmp( szSeason.c_str(), "Africa" ) == 0 )
			eCurrSetting = ST_SAND;
		else
			eCurrSetting = ST_SNOW;
		if ( eCurrSetting == ST_SNOW )
			snowFlakes.resize( nMinSnowDensity );
		bWeatherInitialized = true;
	}
	if ( nLastWeatherUpdate != 0 )
	{
		if ( eCurrSetting == ST_RAIN && rainDrops.size() != nRainDensity && (eWeatherCondition == SC_STARTING || eWeatherCondition == SC_ON) )
		{
			rainDrops.resize( Clamp(int(rainDrops.size() + float(time - nLastWeatherUpdate) / fChangeSpeed * nRainDensity), 0, nRainDensity) );
			if ( IsSoundFinished( wAmbientID ) )
			{
				RemoveSound( wAmbientID );
				wAmbientID = AddSound( "Amb_Rain_circle", VNULL3, SFX_MIX_IF_TIME_EQUALS, SAM_LOOPED_NEED_ID );
				eWeatherCondition = SC_ON;
			}
		}
		else if ( eCurrSetting == ST_RAIN && rainDrops.size() != 0 && (eWeatherCondition == SC_FINISHING || eWeatherCondition == SC_NONE) )
		{
			if ( IsSoundFinished( wAmbientID ) && wAmbientID != 0 )
			{
				RemoveSound( wAmbientID );
				wAmbientID = 0;
				eWeatherCondition = SC_NONE;
			}
			rainDrops.resize( Clamp(int(rainDrops.size() - float(time - nLastWeatherUpdate) / fChangeSpeed * nRainDensity), 0, nRainDensity) );
		}
		for ( std::vector<SRainDrop>::iterator it = rainDrops.begin(); it != rainDrops.end(); ++it )
		{
			if ( it->fLength * vRainDir.z < -it->vPos.z || it->vPos.x < viewableTerrainRect.x1 || it->vPos.x > viewableTerrainRect.x2 || it->vPos.y < viewableTerrainRect.y1 || it->vPos.y > viewableTerrainRect.y2 )
				RandomizeRainDrop( *it );
			else
				it->fLength += time - nLastWeatherUpdate;
		}
		if ( eCurrSetting == ST_SNOW && snowFlakes.size() != nMaxSnowDensity && (eWeatherCondition == SC_STARTING || eWeatherCondition == SC_ON) )
		{
			snowFlakes.resize( Clamp(int(snowFlakes.size() + float(time - nLastWeatherUpdate) / fChangeSpeed * (nMaxSnowDensity - nMinSnowDensity)), nMinSnowDensity, nMaxSnowDensity) );
		}
		else if ( eCurrSetting == ST_SNOW && snowFlakes.size() != nMinSnowDensity && (eWeatherCondition == SC_FINISHING || eWeatherCondition == SC_NONE) )
		{
			snowFlakes.resize( Clamp(int(snowFlakes.size() - float(time - nLastWeatherUpdate) / fChangeSpeed * (nMaxSnowDensity - nMinSnowDensity)), nMinSnowDensity, nMaxSnowDensity) );
		}
		CVec3 vSpeed = VNULL3;
		for ( std::vector<SSnowFlake>::iterator it = snowFlakes.begin(); it != snowFlakes.end(); ++it )
		{
			if ( it->vPos.z < 0 || it->vPos.x < viewableTerrainRect.x1 || it->vPos.x > viewableTerrainRect.x2 || it->vPos.y < viewableTerrainRect.y1 || it->vPos.y > viewableTerrainRect.y2 )
				RandomizeSnowFlake( *it );
			vSpeed.z = - fabs( sin( it->fPhase ) ) * fSnowFallingSpeed;
			vSpeed.x = cos( it->fPhase ) * fSnowAmplitude;
			it->fPhase += float(time - nLastWeatherUpdate) * fSnowFrequency;
			it->vPos += float(time - nLastWeatherUpdate) * vSpeed ;
		}
		if ( eCurrSetting == ST_SAND && sandParticles.size() != nSandDensity && (eWeatherCondition == SC_STARTING || eWeatherCondition == SC_ON) )
		{
			sandParticles.resize( Clamp(int(sandParticles.size() + float(time - nLastWeatherUpdate) / fChangeSpeed * nSandDensity), 0, nSandDensity) );
		}
		else if ( eCurrSetting == ST_SAND && sandParticles.size() != 0 && (eWeatherCondition == SC_FINISHING || eWeatherCondition == SC_NONE) )
		{
			sandParticles.resize( Clamp(int(sandParticles.size() - float(time - nLastWeatherUpdate) / fChangeSpeed * nSandDensity), 0, nSandDensity) );
		}
		CVec2 vConeDir;
		float fRangeCoeff;
		if ( vSandCone.x < viewableTerrainRect.x1 || vSandCone.x > viewableTerrainRect.x2 || vSandCone.y < viewableTerrainRect.y1 || vSandCone.y > viewableTerrainRect.y2 || time - nLastConeGenerated > 20000 )
		{
			vSandCone.x = NWin32Random::Random( viewableTerrainRect.x1, viewableTerrainRect.x2 );
			vSandCone.y = NWin32Random::Random( viewableTerrainRect.y1, viewableTerrainRect.y2 );
			const float fAngle = NWin32Random::Random( 0.0f, 2.0f * float(PI) );
			vConeSpeed.x = cos( fAngle );
			vConeSpeed.y = sin( fAngle );
			nLastConeGenerated = time;
			for ( std::vector<SSandParticle>::iterator it = sandParticles.begin(); it != sandParticles.end(); ++it )
				it->bCone = false;
		}
		for ( std::vector<SSandParticle>::iterator it = sandParticles.begin(); it != sandParticles.end(); ++it )
		{
			if ( it->vPos.z > fSandHeight || it->vPos.z < 0 || it->vPos.x < viewableTerrainRect.x1 || it->vPos.x > viewableTerrainRect.x2 || it->vPos.y < viewableTerrainRect.y1 || it->vPos.y > viewableTerrainRect.y2 )
				RandomizeSand( *it );
			if ( it->bCone )
			{
				vConeDir.x = vSandCone.x - it->vPos.x;
				vConeDir.y = vSandCone.y - it->vPos.y;
				fRangeCoeff = 1.0f / (fabs( vConeDir ) - fConeRadius * (it->vPos.z / fSandHeight + 0.1f));
				fRangeCoeff = Clamp( fRangeCoeff, -0.01f, 0.01f ) * 5.0f;
				Normalize( &vConeDir );
				vSpeed.x = fRangeCoeff * vConeDir.x - fabs(fRangeCoeff) * vConeDir.y;
				vSpeed.y = fRangeCoeff * vConeDir.y + fabs(fRangeCoeff) * vConeDir.x;
				vSpeed.z = fRangeCoeff * 0.5f;
				it->vPos += ( float(time - nLastWeatherUpdate) * fSandSpeed ) * vSpeed;
			}
			else
			{
				vConeDir.x = vSandCone.x - it->vPos.x;
				vConeDir.y = vSandCone.y - it->vPos.y;
				fRangeCoeff = 1.0f / (fabs( vConeDir ) - fConeRadius * (it->vPos.z / fSandHeight + 0.1f));
				fRangeCoeff = Clamp( fRangeCoeff, -0.01f, 0.01f );
				Normalize( &vConeDir );
				vSpeed.x = fSandAmplitude * sin(it->vPhase.x) + fRangeCoeff * vConeDir.x - 5.0f * fabs(fRangeCoeff) * vConeDir.y;;
				vSpeed.y = fSandAmplitude * sin(it->vPhase.y) + fRangeCoeff * vConeDir.y + 5.0f * fabs(fRangeCoeff) * vConeDir.x;;
				vSpeed.z = fSandAmplitude * sin(it->vPhase.z) + fRangeCoeff * 0.5f;;
				vSpeed += vSandWind * ( Clamp(0.00001f / fabs2(fRangeCoeff), 0.0f, 1.0f) * 3.0f );
				if ( it->bConeDraw )
					vSpeed.z -= 0.02f;
				it->vPos += ( float(time - nLastWeatherUpdate) * fSandSpeed ) * vSpeed;
				it->vPhase.x += float(time - nLastWeatherUpdate) * fSandFrequency;
				it->vPhase.y += float(time - nLastWeatherUpdate) * fSandFrequency;
				it->vPhase.z += float(time - nLastWeatherUpdate) * fSandFrequency;
			}
		}
		vSandCone += ( float(time - nLastWeatherUpdate) * fSandConeSpeed ) * vConeSpeed;
		if ( wAmbientID != 0 && pSoundScene->GetMode() == ESSM_INGAME )
		{
			switch ( eCurrSetting )
			{
				case ST_RAIN:
					SetSoundPos( wAmbientID, CVec3((viewableTerrainRect.x1 + viewableTerrainRect.x2) * 0.5f, (viewableTerrainRect.y1 + viewableTerrainRect.y2) * 0.5f, 0.0f) );
					if ( nNextRandomSound < time && eWeatherCondition == SC_ON )
					{
						if ( nNextRandomSound != 0 )
							AddSound( "Amb_Rain", CVec3((viewableTerrainRect.x1 + viewableTerrainRect.x2) * 0.5f, (viewableTerrainRect.y1 + viewableTerrainRect.y2) * 0.5f, 0.0f), SFX_MIX_IF_TIME_EQUALS, SAM_ADD_N_FORGET );
						nNextRandomSound = time + NWin32Random::Random( 10 ) * 1000;
					}
					break;
				case ST_SAND:
					SetSoundPos( wAmbientID, CVec3( vSandCone, 0.0f ) );
					break;
				default:
					break;
			}
		}
	}
	nLastWeatherUpdate = time;
}
void CScene::FormVisibilityLists( ICamera *pCamera, ISceneVisitor *pVisitor )
{
	NTimer::STime time = pTimer->GetGameTime();
	// The scratch member, not a fresh list per frame - SelectPatches clears it.
	CPatchesList &patches = visiblePatches;
	SelectPatches( pCamera, areaUnits.GetSizeX(), areaUnits.GetSizeY(), AREA_MAP_CELL_SIZE, &patches );
	g_nBkPerfVisiblePatches = int( patches.size() );		// BK_PERF: visible patches, no longer an allocation each
	const CTRect<short> rcScreen = pGFX->GetScreenRect();
	// The empty case has no rect to derive from. That read was always out of
	// bounds, but a std::list kept its sentinel inside the list object so it
	// only ever returned garbage; begin() on an empty vector is null, which
	// would make the same line a crash. Leave the previous rect standing.
	if ( bWeatherOn && bEnableEffects && !patches.empty() )
	{
		viewableTerrainRect.x1 = patches.begin()->first;
		viewableTerrainRect.y1 = patches.begin()->second;
		viewableTerrainRect.x2 = patches.begin()->first;
		viewableTerrainRect.y2 = patches.begin()->second;
		for ( CPatchesList::const_iterator it = patches.begin(); it != patches.end(); ++it )
		{
			viewableTerrainRect.x1 = Min( viewableTerrainRect.x1, float(it->first) );
			viewableTerrainRect.y1 = Min( viewableTerrainRect.y1, float(it->second) );
			viewableTerrainRect.x2 = Max( viewableTerrainRect.x2, float(it->first) );
			viewableTerrainRect.y2 = Max( viewableTerrainRect.y2, float(it->second) );
		}
		viewableTerrainRect.x2 += 1.0f;
		viewableTerrainRect.y2 += 1.0f;
		viewableTerrainRect.x1 *= fCellSizeY * FP_SQRT_2 * STerrainPatchInfo::nSizeX;
		viewableTerrainRect.x2 *= fCellSizeY * FP_SQRT_2 * STerrainPatchInfo::nSizeX;
		viewableTerrainRect.y1 *= fCellSizeY * FP_SQRT_2 * STerrainPatchInfo::nSizeY;
		viewableTerrainRect.y2 *= fCellSizeY * FP_SQRT_2 * STerrainPatchInfo::nSizeY;
		UpdateWeather();
	}
	for ( CPatchesList::const_iterator pos = patches.begin(); pos != patches.end(); ++pos )
	{
		{
			CObjVisObjArea::CDataList &data = areaUnits[pos->second][pos->first];
			for ( CObjVisObjArea::CDataList::iterator it = data.begin(); it != data.end(); ++it )
			{
				if ( IsVisible(*it) )
				{
					(*it)->Update( time );
					(*it)->Visit( pVisitor, SGVOGT_UNIT );
				}
			}
		}
		{
			CMeshesArea::CDataList &data = meshGraveyardArea[pos->second][pos->first];
			for ( CMeshesArea::CDataList::iterator it = data.begin(); it != data.end(); ++it )
			{
				(*it)->Update( time );
				(*it)->Visit( pVisitor, SGVOGT_UNIT );
			}
		}
		{
			CSpritesArea::CDataList &data = spriteObjectsArea[pos->second][pos->first];
			for ( CSpritesArea::CDataList::iterator it = data.begin(); it != data.end(); ++it )
				(*it)->Visit( pVisitor, SGVOGT_OBJECT );
		}
		{
			CObjVisObjArea::CDataList &data = terraObjectsArea[pos->second][pos->first];
			for ( CObjVisObjArea::CDataList::iterator it = data.begin(); it != data.end(); ++it )
				(*it)->Visit( pVisitor, SGVOGT_TERRAOBJ );
		}
		for ( CObjFixedArea::iterator it( areaCraters.Iterate(pos->first, pos->second) ); !it.IsEnd(); it.Next() )
		{
#ifdef _DO_ASSERT_SLOW
			IObjVisObj *pObj = it;
			NI_ASSERT_SLOW_T( pObj != 0, "NULL object in area craters" );
#endif // _DO_ASSERT_SLOW
			it->Visit( pVisitor, SGVOGT_TERRAOBJ );
		}
		{
			CSpritesArea::CDataList &data = shadowObjectsArea[pos->second][pos->first];
			for ( CSpritesArea::CDataList::iterator it = data.begin(); it != data.end(); ++it )
				(*it)->Visit( pVisitor, SGVOGT_SHADOW );
		}
		{
			CMechTraceArea::CDataList &data = mechTracesArea[pos->second][pos->first];
			for ( CMechTraceArea::CDataList::iterator it = data.begin(); it != data.end(); )
			{
				if ( UpdateMechTrace(&(*it), time) == false )
					it = data.erase( it );
				else
				{
					pVisitor->VisitMechTrace( *it );
					++it;
				}
			}
		}
		{
			CGunTraceArea::CDataList &data = gunTracesArea[pos->second][pos->first];
			for ( CGunTraceArea::CDataList::iterator it = data.begin(); it != data.end(); )
			{
				if ( UpdateGunTrace(&(*it), time, fTraceLen) == false )
					it = data.erase( it );
				else
				{
					pVisitor->VisitGunTrace( *it );
					++it;
				}
			}
		}
	}
	if ( bEnableEffects )
	{
		for ( CPatchesList::const_iterator pos = patches.begin(); pos != patches.end(); ++pos )
		{
			CVisObjArea::CDataList &data = effectsArea[pos->second][pos->first];
			for ( CVisObjArea::CDataList::iterator it = data.begin(); it != data.end();  )
			{
				if ( (*it)->Update( time ) == false )
				{
					objdescs.erase( *it );
					it = data.erase( it );
					continue;
				}
				else
				{
					(*it)->Visit( pVisitor );
					++it;
				}
			}
		}
	}
	for ( CSpritesObjList::iterator it = outboundSprites.begin(); it != outboundSprites.end(); ++it )
	{
		if ( IsVisible(*it) )
		{
			(*it)->Update( time );
			(*it)->Visit( pVisitor, SGVOGT_UNIT );
		}
	}
	for ( CMeshObjList::iterator it = outboundObjects.begin(); it != outboundObjects.end(); ++it )
	{
		(*it)->Update( time );
		(*it)->Visit( pVisitor, -1 );
	}
	for ( CMeshObjList::iterator it = outboundObjects2.begin(); it != outboundObjects2.end(); ++it )
	{
		if ( IsVisible(*it) )
		{
			(*it)->Update( time );
			(*it)->Visit( pVisitor, SGVOGT_UNIT );
		}
	}
	for ( CEffectObjList::iterator it = outboundEffects.begin(); it != outboundEffects.end(); )
	{
		if ( (*it)->Update( time ) == false )
		{
			static const bool bTrace = getenv( "BK_PLANE_TRACE" ) != 0;
			if ( bTrace )
				fprintf( stderr, "BK_PLANE_TRACE: outbound effect %p finished at t=%u pos=(%.0f,%.0f,%.0f), dropped\n", (void*)(*it).GetPtr(), unsigned(time), (*it)->GetPosition().x, (*it)->GetPosition().y, (*it)->GetPosition().z );
			objdescs.erase( *it );
			it = outboundEffects.erase( it );
		}
		else
		{
			(*it)->Visit( pVisitor );
			++it;
		}
	}
	for ( std::list< CPtr<IBoldLineVisObj> >::iterator it = boldLines.begin(); it != boldLines.end(); ++it )
		(*it)->Visit( pVisitor );
	if ( bShowUI ) 
	{
		for ( std::list< CPtr<IUIScreen> >::iterator it = uiScreens.begin(); it != uiScreens.end(); ++it )
			(*it)->Visit( pVisitor );
	}
}
void CScene::SelectPatches( ICamera *pCamera, float fPatchesX, float fPatchesY, float fPatchSize, CPatchesList *pPatches )
{
	// Callers hand in a container they keep across frames, so start from empty
	// here - clear() on a vector keeps the capacity it already grew to.
	pPatches->clear();
	const CVec3 vCamera = pCamera->GetAnchor();
	const float fPatchHalfAxis = fPatchSize * FP_SQRT_2 / 2.0f; //fCellSizeX * STerrainPatchInfo::nSizeX;
	CVec3 vAxisX, vAxisY;
	GetLineEq( 0, 0, 1, 0, &vAxisX.x, &vAxisX.y, &vAxisX.z );
	GetLineEq( 0, 1, 0, 0, &vAxisY.x, &vAxisY.y, &vAxisY.z );
	const RECT rcScreen = pGFX->GetScreenRect();
	const float fWidth = ( rcScreen.right - rcScreen.left ) / 2;
	const float fHeight = rcScreen.bottom - rcScreen.top;					// height * 2 due to camera yaw = 30 degrees
	CVec2 vCameraX( fWidth / FP_SQRT_2, fWidth / FP_SQRT_2 ), vCameraY( -fHeight / FP_SQRT_2, fHeight / FP_SQRT_2 );
	const CVec2 vCameraO( vCamera.x, vCamera.y );
	CTRect<int> rcL0Rect;								// level 0 of roughness rect
	{
		const CVec2 point = vCameraO + vCameraY - vCameraX;
		const float fDist = vAxisY.x*point.x + vAxisY.y*point.y + vAxisY.z;
		rcL0Rect.minx = int( Clamp( fDist / fPatchSize, 0.0f, fPatchesX ) );
	}
	{
		const CVec2 point = vCameraO + vCameraY + vCameraX;
		const float fDist = vAxisX.x*point.x + vAxisX.y*point.y + vAxisX.z;
		rcL0Rect.miny = int( Clamp( fDist / fPatchSize, 0.0f, fPatchesY ) );
	}
	{
		const CVec2 point = vCameraO + vCameraX - vCameraY;
		const float fDist = vAxisY.x*point.x + vAxisY.y*point.y + vAxisY.z;
		rcL0Rect.maxx = int( Clamp( fDist / fPatchSize, 0.0f, fPatchesX ) );
	}
	{
		const CVec2 point = vCameraO - vCameraY - vCameraX;
		const float fDist = vAxisX.x*point.x + vAxisX.y*point.y + vAxisX.z;
		rcL0Rect.maxy = int( Clamp( fDist / fPatchSize, 0.0f, fPatchesY ) );
	}
	rcL0Rect.Normalize();
	if ( NCameraTurn::Step() != 0 )
	{
		// Turned, the screen's corners land elsewhere on the ground: every patch
		// of the square around the anchor that holds the screen at every quarter
		// turn (the sprites outside the screen are dropped when they are drawn).
		const float fReach = ( fWidth + fHeight ) / FP_SQRT_2;
		const int nMinX = int( Clamp( (vCameraO.x - fReach) / fPatchSize, 0.0f, fPatchesX ) );
		const int nMinY = int( Clamp( (vCameraO.y - fReach) / fPatchSize, 0.0f, fPatchesY ) );
		const int nMaxX = Clamp( int( Clamp( (vCameraO.x + fReach) / fPatchSize, 0.0f, fPatchesX ) ) + 3, 0, int(fPatchesX) );
		const int nMaxY = Clamp( int( Clamp( (vCameraO.y + fReach) / fPatchSize, 0.0f, fPatchesY ) ) + 3, 0, int(fPatchesY) );
		for ( int j = nMinY; j < nMaxY; ++j )
		{
			for ( int i = nMinX; i < nMaxX; ++i )
				pPatches->push_back( std::pair<int, int>( i, j ) );
		}
		return;
	}
	CTRect<int> rcL1Rect;								// level 1 of roughness rect
	const CVec3 vTerraOX( 0, 0, 0 );
	const CVec3 vTerraOY( 0, fPatchesY * fPatchSize, 0 );
	{
		const CVec2 vO = vCameraO + vCameraY;
		CVec3 vLine;
		GetLineEq( vO.x, vO.y, vO.x + 1000, vO.y + 1000, &vLine.x, &vLine.y, &vLine.z );
		const int nDist = int( ( vLine.x*vTerraOY.x + vLine.y*vTerraOY.y + vLine.z ) / fPatchHalfAxis );
		rcL1Rect.miny = nDist;
	}
	{
		const CVec2 vO = vCameraO - vCameraY;
		CVec3 vLine;
		GetLineEq( vO.x, vO.y, vO.x + 1000, vO.y + 1000, &vLine.x, &vLine.y, &vLine.z );
		const int nDist = int( ( vLine.x*vTerraOY.x + vLine.y*vTerraOY.y + vLine.z ) / fPatchHalfAxis );
		rcL1Rect.maxy = nDist;
	}
	{
		const CVec2 vO = vCameraO - vCameraX;
		CVec3 vLine;
		GetLineEq( vO.x, vO.y, vO.x - 1000, vO.y + 1000, &vLine.x, &vLine.y, &vLine.z );
		const int nDist = int( ( vLine.x*vTerraOX.x + vLine.y*vTerraOX.y + vLine.z ) / fPatchHalfAxis );
		rcL1Rect.minx = nDist;
	}
	{
		const CVec2 vO = vCameraO + vCameraX;
		CVec3 vLine;
		GetLineEq( vO.x, vO.y, vO.x - 1000, vO.y + 1000, &vLine.x, &vLine.y, &vLine.z );
		const int nDist = int( ( vLine.x*vTerraOX.x + vLine.y*vTerraOX.y + vLine.z ) / fPatchHalfAxis );
		rcL1Rect.maxx = nDist;
	}
	rcL1Rect.Normalize();
	rcL0Rect.x1 = Clamp( rcL0Rect.x1, 0, int(fPatchesX) );
	rcL0Rect.y1 = Clamp( rcL0Rect.y1, 0, int(fPatchesY) );
	rcL0Rect.x2 = Clamp( rcL0Rect.x2 + 3, 0, int(fPatchesX) );
	rcL0Rect.y2 = Clamp( rcL0Rect.y2 + 3, 0, int(fPatchesY) );
	int nVertDist = fPatchesY;
	for ( int j = rcL0Rect.miny; j < rcL0Rect.maxy; ++j )
	{
		for ( int i = rcL0Rect.minx; i < rcL0Rect.maxx; ++i )
		{
			const int nSumY = i + ( nVertDist - j );
			if ( (nSumY < rcL1Rect.miny) || (nSumY > rcL1Rect.maxy + 2) )
				continue;
			const int nSumX = i + j;
			if ( (nSumX < rcL1Rect.minx - 2) || (nSumX > rcL1Rect.maxx + 2) )
				continue;
			pPatches->push_back( std::pair<int, int>( i, j ) );
		}
	}
}
