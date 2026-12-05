#ifndef __GFX_H__
#define __GFX_H__
#if _MSC_VER > 1000
#pragma once
#endif // _MSC_VER > 1000
#include "GFXPlatform.h"
#include "GFXTypes.h"
enum
{
	GFX_BASE_VALUE			= 0x10030000,
	GFX_GFX             = GFX_BASE_VALUE + 1,
	GFX_TEXTURE_MANAGER = GFX_BASE_VALUE + 2,
	GFX_MESH_MANAGER    = GFX_BASE_VALUE + 3,
	GFX_FONT_MANAGER    = GFX_BASE_VALUE + 4,
	GFX_TEXTURE         = GFX_BASE_VALUE + 5,
	GFX_CUBE_TEXTURE    = GFX_BASE_VALUE + 6,
	GFX_VOLUME_TEXTURE  = GFX_BASE_VALUE + 7,
	GFX_SURFACE         = GFX_BASE_VALUE + 8,
	GFX_VERTICES        = GFX_BASE_VALUE + 9,
	GFX_INDICES         = GFX_BASE_VALUE + 10,
	GFX_MESH            = GFX_BASE_VALUE + 11,
	GFX_FONT            = GFX_BASE_VALUE + 12,
	GFX_TEXT            = GFX_BASE_VALUE + 13,
	GFX_RT_TEXTURE			= GFX_BASE_VALUE + 14
};
interface IGFXVertices : public ISharedResource
{
	virtual void* STDCALL Lock() = 0;
	virtual void STDCALL Unlock() = 0;
};
interface IGFXIndices : public ISharedResource
{
	virtual void* STDCALL Lock() = 0;
	virtual void STDCALL Unlock() = 0;
	virtual void STDCALL SetNumUsedVertices( int nNumUsedVertices ) = 0;
};
interface IGFXMesh : public ISharedResource
{
	virtual const SGFXBoundSphere& STDCALL GetBS() = 0;
	virtual const SGFXAABB& STDCALL GetAABB() = 0;
	virtual bool STDCALL IsHit( const CVec2 &vPos, const SHMatrix *matrices ) = 0;
};
interface IMeshManager : public ISharedManager
{
	enum { tidTypeID = GFX_MESH_MANAGER };
	virtual IGFXMesh* STDCALL GetMesh( const char *pszName ) = 0;
};
interface IGFXBaseTexture : public ISharedResource
{
};
interface IGFXTexture : public IGFXBaseTexture
{
  virtual bool STDCALL Lock( int nLevel, SSurfaceLockInfo *pLockInfo ) = 0;
  virtual bool STDCALL Unlock( int nLevel ) = 0;
  virtual bool STDCALL AddDirtyRect( const RECT *pRect ) = 0;
	virtual int STDCALL GetSizeX( int nLevel ) const = 0;
	virtual int STDCALL GetSizeY( int nLevel ) const = 0;
	virtual EGFXPixelFormat STDCALL GetFormat() const = 0;
};
interface IGFXRTexture : public IGFXBaseTexture
{
	virtual int STDCALL GetSizeX( int nLevel ) const = 0;
	virtual int STDCALL GetSizeY( int nLevel ) const = 0;
	virtual EGFXPixelFormat STDCALL GetFormat() const = 0;
};
interface IGFXSurface : public IRefCount
{
  virtual bool STDCALL Lock( SSurfaceLockInfo *pLockInfo ) = 0;
  virtual bool STDCALL Unlock() = 0;
	virtual int STDCALL GetSizeX() const = 0;
	virtual int STDCALL GetSizeY() const = 0;
	virtual EGFXPixelFormat STDCALL GetFormat() const = 0;
};
interface ITextureManager : public ISharedManager
{
	enum { tidTypeID = GFX_TEXTURE_MANAGER };
	enum ETextureQuality
	{
		TEXTURE_QUALITY_COMPRESSED	= 1,
		TEXTURE_QUALITY_LOW					= 2,
		TEXTURE_QUALITY_HIGH				= 3,
		// Prefers "_u.dds" streams (a high-resolution texture pack) and falls
		// back to the "_h.dds" originals while no such pack is installed.
		TEXTURE_QUALITY_ULTRA				= 4,
	};
	virtual IGFXTexture* STDCALL GetTexture( const char *pszName ) = 0;
	virtual const char* STDCALL GetTextureName( IGFXTexture *pTexture ) = 0;
	virtual void STDCALL SetQuality( const ETextureQuality eQuality ) = 0;
};
interface IGFXFont : public ISharedResource
{
  virtual int STDCALL GetHeight() const = 0;
  virtual int STDCALL GetLineSpace() const = 0;
  virtual int STDCALL GetAscent() const = 0;
  virtual int STDCALL GetDescent() const = 0;
	virtual const struct SFontFormat& STDCALL GetFormat() const = 0;
  virtual int STDCALL GetTextWidth( const char *pszString, int nCounter = 2000000000 ) const = 0;
  virtual int STDCALL GetTextWidth( const WORD *pszString, int nCounter = 2000000000 ) const = 0;
};
interface IGFXText : public IRefCount
{
	virtual void STDCALL SetFont( IGFXFont *pFont ) = 0;
	virtual void STDCALL SetText( interface IText *pText ) = 0;
	virtual interface IText* STDCALL GetText() = 0;
	virtual void STDCALL SetWidth( int nWidth ) = 0;
	virtual void STDCALL SetColor( DWORD color ) = 0;
	virtual void STDCALL EnableRedLine( bool bEnable ) = 0;
	virtual void STDCALL SetRedLine( const int nRedLineIndention ) = 0;
	virtual void STDCALL SetChanged() = 0;
	virtual void STDCALL SetScale( float fScale ) = 0;
	virtual float STDCALL GetScale() const = 0;
	virtual int STDCALL GetNumLines() const = 0;
	virtual int STDCALL GetLineSpace() const = 0;
	virtual int STDCALL GetWidth( int nNumCharacters = -1 ) const = 0;
};
interface IFontManager : public ISharedManager
{
	enum { tidTypeID = GFX_FONT_MANAGER };
	virtual IGFXFont* STDCALL GetFont( const char *pszName ) = 0;
	// Reads every cached font again from the data storage, in place: screens that already
	// hold a font object draw the new one's glyphs (a language switch, ApplyLanguage).
	virtual void STDCALL Reload() {}
};
interface IGFX : public IRefCount
{
	enum { tidTypeID = GFX_GFX };
	virtual bool STDCALL Init( const char *pszAdapterName, GFXNativeWindow window ) = 0;
	virtual bool STDCALL Done() = 0;
	virtual void Clear() = 0;
	virtual bool STDCALL SetMode( int nSizeX, int nSizeY, int nBpp, int nStencilBPP, EGFXFullscreen eFullscreen, int nFreq = 0 ) = 0;
	virtual EGFXVideoCard STDCALL GetVideoCard() = 0;

	virtual void STDCALL MoveTo( int nX, int nY ) = 0;
	
	virtual RECT STDCALL GetScreenRect() const = 0;
	virtual int STDCALL GetScreenBPP() const = 0;
	virtual const char* STDCALL GetAdapterName() const = 0;
	virtual const struct SGFXDisplayMode* STDCALL GetDisplayModes() const = 0;
	
	virtual void STDCALL PushViewport() = 0;
	virtual bool STDCALL PopViewport() = 0;
	virtual bool STDCALL ChangeViewport( int nX, int nY, int nWidth, int nHeight, float fMinZ, float fMaxZ ) = 0;
	virtual bool STDCALL ChangeViewport( int nWidth, int nHeight ) = 0;
	virtual bool STDCALL SetWorldTransforms( const int nStartIndex, const SHMatrix *pMatrices, const int nNumMatrices ) = 0;
	virtual bool STDCALL SetViewTransform( const SHMatrix &matrix ) = 0;
	virtual bool STDCALL SetProjectionTransform( const SHMatrix &matrix ) = 0;
	virtual bool STDCALL SetTextureTransform( int nIndex, const SHMatrix &matrix ) = 0;
	virtual bool STDCALL SetupDirectTransform() = 0;
	virtual bool STDCALL RestoreTransform() = 0;
	virtual const SHMatrix& STDCALL GetViewMatrix() const = 0;
	virtual const SHMatrix& STDCALL GetBillboardMatrix() const = 0;
	virtual const SHMatrix& STDCALL GetInverseViewMatrix() const = 0;
	virtual const SHMatrix& STDCALL GetProjectionMatrix() const = 0;
	virtual const SHMatrix& STDCALL GetViewportMatrix() const = 0;
	virtual void STDCALL GetViewVolume( SPlane *pPlanes ) const = 0;
	virtual void STDCALL GetViewVolumeCrosses( const CVec2 &vPoint, CVec3 *pvNear, CVec3 *pvFar ) = 0;
	virtual void STDCALL SetLight( int nIndex, const SGFXLightDirectional &light ) = 0;
	virtual void STDCALL SetLight( int nIndex, const SGFXLightPoint &light ) = 0;
	virtual void STDCALL SetLight( int nIndex, const SGFXLightSpot &light ) = 0;
	virtual void STDCALL EnableLight( int nIndex, bool bEnable ) = 0;
	virtual void STDCALL SetMaterial( const SGFXMaterial &material ) = 0;
	
	virtual bool STDCALL SetTexture( int nStage, IGFXBaseTexture *pTexture ) = 0;

	virtual bool STDCALL SetWireframe( bool bWireframe ) = 0;
	virtual bool STDCALL SetCullMode( EGFXCull cull ) = 0;
	virtual bool STDCALL SetDepthBufferMode( EGFXDepthBuffer depth, EGFXCmpFunction cmp = GFXCMP_DEFAULT ) = 0;
	virtual bool STDCALL EnableLighting( bool bLighting ) = 0;
	virtual bool STDCALL EnableSpecular( bool bEnable ) = 0;

	virtual bool STDCALL SetFont( IGFXFont *pFont ) = 0;

	virtual bool STDCALL IsActive() = 0;
	virtual bool STDCALL BeginScene() = 0;
	virtual bool STDCALL EndScene() = 0;
	// false while a scene is open or a render target is bound — presenting a
	// frame from such a context would nest BeginScene or draw into the target
	virtual bool STDCALL IsSafeToPresent() const = 0;
	virtual bool STDCALL Clear( int nNumRects, RECT *pRects, DWORD dwFlags, DWORD dwColor = 0, float fDepth = 1.0f, DWORD dwStencil = 0 ) = 0;
	virtual bool STDCALL Flip() = 0;
	virtual bool STDCALL SetRenderTarget( IGFXRTexture *pRT ) = 0;
	
	virtual void STDCALL SetOptimizedBuffers( bool bEnable ) = 0;
	virtual IGFXVertices* STDCALL CreateVertices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type, EGFXDynamic eDynamic, IGFXVertices *pVertices = 0 ) = 0;
	virtual IGFXIndices* STDCALL CreateIndices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type, EGFXDynamic eDynamic, IGFXIndices *pIndices = 0 ) = 0;
	virtual bool STDCALL BeginSolidVertexBlock( int nNumElements, DWORD dwFormat, EGFXDynamic eDynamic ) = 0;
	virtual bool STDCALL EndSolidVertexBlock() = 0;
	virtual bool STDCALL BeginSolidIndexBlock( int nNumElements, DWORD dwFormat, EGFXDynamic eDynamic ) = 0;
	virtual bool STDCALL EndSolidIndexBlock() = 0;
	virtual void* STDCALL GetTempVertices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type ) = 0;
	virtual void* STDCALL GetTempIndices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type ) = 0;

	virtual IGFXTexture* STDCALL CreateTexture( int nSizeX, int nSizeY, int nNumMipLevels, EGFXPixelFormat format, EGFXDynamic eDynamic, IGFXTexture *pTexture = 0 ) = 0;
	virtual IGFXRTexture* STDCALL CreateRTexture( int nSizeX, int nSizeY ) = 0;
	virtual bool STDCALL UpdateTexture( IGFXTexture *pSrc, IGFXTexture *pDst, bool bAsync = true ) = 0;
	
	virtual bool STDCALL Draw( IGFXVertices *pVertices, IGFXIndices *pIndices ) = 0;
	virtual bool STDCALL DrawTemp() = 0;
	virtual bool STDCALL DrawMesh( IGFXMesh *pMesh, const SHMatrix *matrices, int nNumMatrices ) = 0;
	virtual bool STDCALL DrawStringA( const char *pszString, int nX, int nY, DWORD dwColor = 0xFFFFFFFF ) = 0;
	virtual bool STDCALL DrawString( const wchar_t *pszString, int nX, int nY, DWORD dwColor = 0xFFFFFFFF ) = 0;
	virtual bool STDCALL DrawText( IGFXText *pText, const RECT &rect, int nY, DWORD dwFlags = FNT_FORMAT_LEFT ) = 0;
	virtual bool STDCALL DrawRects( const SGFXRect2 *pRects, int nNumRects, bool bSolid = true ) = 0;
	
	virtual bool STDCALL SetGammaRamp( const SGFXGammaRamp &ramp, bool bCalibrate ) = 0;
	virtual bool STDCALL GetGammaRamp( const SGFXGammaRamp *pRamp ) = 0;
	virtual void STDCALL SetGammaCorrectionValues( const float fBrightness, const float fContrast, const float fGamma ) = 0;
	virtual void STDCALL GetGammaCorrectionValues( float *pfBrightness, float *pfContrast, float *pfGamma ) = 0;

	virtual bool STDCALL TakeScreenShot( interface IImage *pImage ) = 0;
	
	virtual int STDCALL GetNumPassedVertices() const = 0;
	virtual int STDCALL GetNumPassedPrimitives() const = 0;
	
	virtual bool STDCALL SetShadingEffect( int nEffect ) = 0;

	// Appended, so no slot above moves.
	// A callback the renderer runs every frame after the scene and before
	// present, with that frame's command buffer and colour target (SDL GPU
	// objects, as void*). Null removes it. False when the renderer has no such
	// hook (the legacy D3D engine).
	virtual bool STDCALL SetOverlay( void (*pfnOverlay)( void *pUser, void *pCommandBuffer, void *pTarget, unsigned int nWidth, unsigned int nHeight ), void *pUser ) = 0;
	// The SDL GPU device and the colour format the overlay draws in, for a
	// caller that renders into the frame itself (the editor's ImGui).
	virtual bool STDCALL GetGpuDevice( void **ppDevice, unsigned int *pnFormat ) = 0;
	// The screen becomes the window's current size in points, and nothing else
	// changes: unlike SetMode it never moves, sizes or shows the window, never
	// picks a display and presents nothing. For a caller whose window is sized
	// by its user (the editor). False when the renderer cannot (the legacy D3D
	// engine), or inside a frame.
	virtual bool STDCALL FollowWindowSize() = 0;
	// TakeScreenShot reads the scene, which the overlay is not in. These read
	// the frame as it was presented: CaptureNextFrame( true ) keeps the next
	// frame presented - the scene with the overlay over it - and
	// ReadCapturedFrame copies that frame into pImage, which has to be the
	// screen's size. CaptureNextFrame( false ) withdraws a request no frame
	// has taken yet. False when the renderer cannot (the legacy D3D engine),
	// inside a frame, or, for the read, before a frame was kept.
	virtual bool STDCALL CaptureNextFrame( bool bCapture ) = 0;
	virtual bool STDCALL ReadCapturedFrame( interface IImage *pImage ) = 0;
	// Keeps the scene as it is drawn so far in this frame as the frame's
	// ground, for the draws that follow under shading effects 306 and 307: a
	// standing cliff's picture (stage 0) with its twin (stage 1), whose land
	// then shows that ground instead of its painted grass (the Remastered
	// views; the Scene asks once the terrain's tiles and roads are drawn, and
	// in a frame that shows such a land once more before the units, when the
	// shadows lie on the ground). A later copy replaces the earlier one.
	// False when the renderer cannot (the legacy D3D engine), and such a draw
	// is then effect 3's.
	virtual bool STDCALL CopyGround() = 0;
};
#endif // __GFX_H__
