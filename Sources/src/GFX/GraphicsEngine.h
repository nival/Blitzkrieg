#ifndef __GRAPHICSENGINE_H__
#define __GRAPHICSENGINE_H__
#pragma ONCE
#include "GFX.H"
#include "GeometryBuffer.h"
#include "Font.h"
#include "Shader.h"
#include <unordered_map>
class CStateChangesTracker
{
	struct SState
	{
		DWORD type;													// state ID
		DWORD dwCurrValue;									// current setuped value
		DWORD dwNeedValue;									// value to setup
	};
	std::unordered_map<DWORD, SState> allstates;
	std::list<SState*> changedstates;
public:
	typedef std::list<SState*>::iterator iterator;
	typedef std::list<SState*>::const_iterator const_iterator;
	iterator begin() { return changedstates.begin(); }
	iterator end() { return changedstates.end(); }
	const_iterator begin() const { return changedstates.begin(); }
	const_iterator end() const { return changedstates.end(); }
	void clear() { changedstates.clear(); }
	void SetState( DWORD dwState, DWORD dwValue )
	{
		SState &state = allstates[dwState];
		if ( (state.dwCurrValue != dwValue) && (state.dwNeedValue != dwValue) ) 
		{
			state.type = dwState;
			state.dwNeedValue = dwValue;
			changedstates.push_back( &state );
		}
	}
	void ClearStates()
	{
		for ( std::unordered_map<DWORD, SState>::iterator it = allstates.begin(); it != allstates.end(); ++it )
			it->second.dwNeedValue = it->second.dwCurrValue = -1;
		changedstates.clear();
	}
};
class CGraphicsEngine : public IGFX
{
	OBJECT_NORMAL_METHODS( CGraphicsEngine );
	DECLARE_SERIALIZE;
	HWND hWindow;													// window handle, this engine attached to
	NWin32Helper::com_ptr<IDirect3D8> pD3D;							// main Direct3D object
	NWin32Helper::com_ptr<IDirect3DDevice8> pD3DDevice;	// current D3DDevice
	NWin32Helper::com_ptr<IDirect3DSurface8> pScreenColor;	// frame buffer
	NWin32Helper::com_ptr<IDirect3DSurface8> pScreenDepth;	// depth buffer
	CPtr<IGFXRTexture> pCurrRT;						// current texture-as-render-target
	SAdapterDesc adapter;									// selected adapter description
	D3DDISPLAYMODE displaymode;						// current display mode
	D3DDISPLAYMODE desktopmode;						// windows desctop mode
	D3DPRESENT_PARAMETERS pp;							// presentation parameters
	RECT rcScreen;												// screen placement
	int nStencilBPP;											// current stencil BPP
	int nDepthBPP;												// depth buffer BPP
	float fBrightness;
	float fContrast;
	float fGamma;
	D3DVIEWPORT8 currviewport;
	std::list<D3DVIEWPORT8> viewports;
	SHMatrix matView, matBillboard;				// viewport matrix (WCS => VCS)
	SHMatrix matInvView;									// inverse view matrix
	SHMatrix matProjection;								// projection matrix (VCS => PCS)
	SHMatrix matViewport;									// viewport matrix (NDCS => SCS)
	SHMatrix matPick;											// matrix for pick operations
	bool bDirectTransform;								// are we in direct transform mode?
	SHMatrix matViewDirectStored;					// view matrix, stored before direct transform
	SHMatrix matInvViewDirectStored;			// inverse view matrix, stored before direct transform
	SHMatrix matBillboardDirectStored;		// billboarding matrix, stored before direct transform
	CPtr2<CStaticVB> pSVB;								// solid vertex buffer with static allocator
	CPtr2<CStaticIB> pSIB;								// solid index buffer with static allocator
	std::unordered_map<DWORD, CPtr2<CTempVB> > tempVBs;
	CPtr2<CTempVB> pTVB;
	std::unordered_map<DWORD, CPtr2<CTempIB> > tempIBs;
	CPtr2<CTempIB> pTIB;
	bool bUseOptimizedBuffers;
	typedef std::unordered_multimap< DWORD, CPtr2<CDynamicVB> > CDynamicVBMap;
	typedef std::unordered_multimap< DWORD, CPtr2<CDynamicIB> > CDynamicIBMap;
	CDynamicVBMap dynVBs;
	CDynamicIBMap dynIBs;
	DWORD dwLastTempBufferFormat;
	DWORD dwLastVertexShader;
	CStateChangesTracker sctRS, sctTSS[8];
	std::vector<IGFXBaseTexture*> usedtextures;
	typedef std::unordered_map<int, CShader> CShadersMap;
	CShadersMap shaders;
	CPtr<CFont> pCurrentFont;
	int nCurrFrameNumber;
	int nNumPassedVertices;
	int nNumPassedPrimitives;
	bool bInsideScene = false;
	DWORD dwLastFrameTime;
	void ClearTempData();
	void FreeVideoMemory( const int nUsage, const int nAmount, const bool bClearTempData );
	void SetupShaders();
	bool FindDepthStencilFormat( int nBPP, int nStencil );
	bool FillPresentationParams( int nWidth, int nHeight, int nBPP, int nStencilBPP, EGFXFullscreen eFullscreen, int nFreq );
	bool ResetDevice();
	void DestroyAllObjects();
	void ReCreateAllObjects();
	bool SetViewTransform( const CVec3 &ptX, const CVec3 &ptY, const CVec3 &ptZ, const CVec3 &ptO );
	void SetRenderState( D3DRENDERSTATETYPE state, int nValue );
	void SetTextureStageState( DWORD stage, D3DTEXTURESTAGESTATETYPE type, int value );
	void ApplyRenderStates();
	void ApplyTextureStageStates();
	void ApplyStates() { ApplyRenderStates(); ApplyTextureStageStates(); }
	void ClearStates();
	bool IsFullscreen() const { return pp.Windowed == 0; }
	bool SetupViewport( const D3DVIEWPORT8 &viewport );
	bool SetupLight( int nIndex, const D3DLIGHT8 &light );
	void UpdatePickMatrix();
	HRESULT RenderRange( CVertices *pVertices, CIndices *pIndices );
	HRESULT RenderRange( IDirect3DVertexBuffer8 *pVertices, int nFirstVertex, int nNumVertices, int nVertexSize,
											 IDirect3DIndexBuffer8 *pIndices, int nFirstIndex,
											 int nNumPrimitives, D3DPRIMITIVETYPE d3dptPrimitiveType );
	void ForceFlushTempBuffers();
	void SetVertexShader( DWORD dwFVF );
	struct SVBCreator
	{
		static const char* GetName() { return "vertex"; }
		static int GetElementSize( DWORD dwFormat ) { return GetVertexSize( dwFormat ); }
		static HRESULT CreateBuffer( IDirect3DDevice8 *pD3DDevice, int nSizeInBytes, DWORD dwUsage, DWORD dwFormat, D3DPOOL pool, IDirect3DVertexBuffer8 **ppD3DBuffer )
		{
			return pD3DDevice->CreateVertexBuffer( nSizeInBytes, dwUsage, dwFormat, pool, ppD3DBuffer, 0 );
		}
	};
	struct SIBCreator
	{
		static const char* GetName() { return "index"; }
		static int GetElementSize( DWORD dwFormat ) { return GetIndexSize( dwFormat ); }
		static HRESULT CreateBuffer( IDirect3DDevice8 *pD3DDevice, int nSizeInBytes, DWORD dwUsage, DWORD dwFormat, D3DPOOL pool, IDirect3DIndexBuffer8 **ppD3DBuffer )
		{
			return pD3DDevice->CreateIndexBuffer( nSizeInBytes, dwUsage, D3DFORMAT(dwFormat), pool, ppD3DBuffer, 0 );
		}
	};
	template <class TBuffer, class TD3DBuffer, class TCreator>
	TBuffer* CreateGeometryBuffer( int nNumElements, DWORD dwFormat, EGFXDynamic eDynamic, TBuffer*, TD3DBuffer*, TCreator* )
	{
		int nElementSize = TCreator::GetElementSize( dwFormat );
		nNumElements = TBuffer::GetOptimalSize( nNumElements, nElementSize );
		DWORD dwUsage = eDynamic == GFXD_DYNAMIC ? D3DUSAGE_DYNAMIC : 0; // dynamic
		dwUsage |= adapter.dwBehavior & D3DCREATE_SOFTWARE_VERTEXPROCESSING ? D3DUSAGE_SOFTWAREPROCESSING : 0; // SW T&L
		D3DPOOL pool = adapter.dwBehavior & D3DCREATE_SOFTWARE_VERTEXPROCESSING ? D3DPOOL_SYSTEMMEM : D3DPOOL_DEFAULT;
		dwUsage |= D3DUSAGE_WRITEONLY; // write only!!!
		TD3DBuffer *pD3DBuffer = 0;
		HRESULT dxrval = TCreator::CreateBuffer( pD3DDevice, nElementSize*nNumElements, dwUsage, dwFormat, pool, &pD3DBuffer );
		if ( FAILED(dxrval) ) 
		{
			FreeVideoMemory( nCurrFrameNumber - 5, nElementSize*nNumElements, true );
			dxrval = TCreator::CreateBuffer( pD3DDevice, nElementSize*nNumElements, dwUsage, dwFormat, pool, &pD3DBuffer );
			if ( FAILED(dxrval) ) 
			{
				FreeVideoMemory( nCurrFrameNumber, nElementSize*nNumElements, true );
				dxrval = TCreator::CreateBuffer( pD3DDevice, nElementSize*nNumElements, dwUsage, dwFormat, pool, &pD3DBuffer );
				if ( FAILED(dxrval) ) 
				{
					FreeVideoMemory( nCurrFrameNumber + 1, nElementSize*nNumElements, true );
					dxrval = TCreator::CreateBuffer( pD3DDevice, nElementSize*nNumElements, dwUsage, dwFormat, pool, &pD3DBuffer );
				}
			}
			NI_ASSERTHR_TF( dxrval, NStr::Format("Can't create %s buffer for %d elements with %d format", TCreator::GetName(), nNumElements, dwFormat), return 0 );
		}
		TBuffer *pBuffer = new TBuffer( pD3DBuffer, nElementSize, dwFormat, nNumElements, eDynamic == GFXD_DYNAMIC );
		pD3DBuffer->Release();
		return pBuffer;
	}
	template <class TBuffer, class TD3DBuffer, class TCreator>
	TBuffer* GetDynamicBuffer( int nNumElements, DWORD dwFormat, std::unordered_multimap< DWORD, CPtr2<TBuffer> > &buffers, TD3DBuffer*, TCreator* )
	{
		typedef std::unordered_multimap< DWORD, CPtr2<TBuffer> > CDynBuffersMap;
		typedef std::pair<CDynBuffersMap::iterator, CDynBuffersMap::iterator> CDynBuffersRange;
		CDynBuffersRange range = buffers.equal_range( dwFormat );
		for ( CDynBuffersMap::iterator it = range.first; it != range.second; ++it )
		{
			if ( it->second->HasSolidBlock(nNumElements) )
				return it->second.GetPtr();
		}
		CPtr2<TBuffer> pBuffer = CreateGeometryBuffer( nNumElements, dwFormat, GFXD_DYNAMIC, (TBuffer*)0, (TD3DBuffer*)0, (TCreator*)0 );
		buffers.insert( CDynBuffersMap::value_type(dwFormat, pBuffer) );
		return pBuffer;
	}
public:
	CGraphicsEngine() 
		: fBrightness( 0 ), fContrast( 0 ), fGamma( 0 ), bUseOptimizedBuffers( false ), dwLastTempBufferFormat( 0 ), dwLastVertexShader( 0 ), bDirectTransform( false ) {  }
	CGraphicsEngine( const SAdapterDesc *pAdapter ) 
		: adapter( *pAdapter ), fBrightness( 0 ), fContrast( 0 ), fGamma( 0 ), bUseOptimizedBuffers( false ), dwLastTempBufferFormat( 0 ), dwLastVertexShader( 0 ), bDirectTransform( false ) {  }
	virtual ~CGraphicsEngine() { CGraphicsEngine::Done(); }

	bool STDCALL Init( const char *pszAdapterName, GFXNativeWindow window );
	bool STDCALL Done();
	void Clear();
	bool STDCALL SetMode( int nSizeX, int nSizeY, int nBpp, int nStencilBPP, EGFXFullscreen eFullscreen, int nFreq );
	EGFXVideoCard STDCALL GetVideoCard();

	void STDCALL MoveTo( int nX, int nY );

	RECT STDCALL GetScreenRect() const { return rcScreen; }
	int STDCALL GetScreenBPP() const { return GetBPP( displaymode.Format ); }
	const char* STDCALL GetAdapterName() const { return adapter.szDescription.c_str(); }
	const struct SGFXDisplayMode* STDCALL GetDisplayModes() const;

	void STDCALL PushViewport();
	bool STDCALL PopViewport();
	bool STDCALL ChangeViewport( int nX, int nY, int nWidth, int nHeight, float fMinZ, float fMaxZ );
	bool STDCALL ChangeViewport( int nWidth, int nHeight );
	bool STDCALL SetWorldTransforms( const int nStartIndex, const SHMatrix *pMatrices, const int nNumMatrices );
	bool STDCALL SetViewTransform( const SHMatrix &matrix );
	bool STDCALL SetProjectionTransform( const SHMatrix &matrix );
	bool STDCALL SetTextureTransform( int nIndex, const SHMatrix &matrix );
	bool STDCALL SetupDirectTransform();
	bool STDCALL RestoreTransform();
	const SHMatrix& STDCALL GetViewMatrix() const;
	const SHMatrix& STDCALL GetBillboardMatrix() const;
	const SHMatrix& STDCALL GetInverseViewMatrix() const;
	const SHMatrix& STDCALL GetProjectionMatrix() const;
	const SHMatrix& STDCALL GetViewportMatrix() const;
	void STDCALL GetViewVolume( SPlane *pPlanes ) const;
	void STDCALL GetViewVolumeCrosses( const CVec2 &vPoint, CVec3 *pvNear, CVec3 *pvFar );
	void STDCALL SetLight( int nIndex, const SGFXLightDirectional &light );
	void STDCALL SetLight( int nIndex, const SGFXLightPoint &light );
	void STDCALL SetLight( int nIndex, const SGFXLightSpot &light );
	void STDCALL EnableLight( int nIndex, bool bEnable );
	void STDCALL SetMaterial( const SGFXMaterial &material );

	bool STDCALL SetTexture( int nStage, IGFXBaseTexture *pTexture );

	bool STDCALL SetWireframe( bool bWireframe );
	bool STDCALL SetCullMode( EGFXCull cull );
	bool STDCALL SetDepthBufferMode( EGFXDepthBuffer depth, EGFXCmpFunction cmp );
	bool STDCALL EnableLighting( bool bLighting );
	bool STDCALL EnableSpecular( bool bEnable );

	bool STDCALL SetFont( IGFXFont *pFont );

	bool STDCALL IsActive();
	bool STDCALL BeginScene();
	bool STDCALL EndScene();
	bool STDCALL IsSafeToPresent() const { return !bInsideScene && pCurrRT.GetPtr() == 0; }
	bool STDCALL Clear( int nNumRects, RECT *pRects, DWORD dwFlags, DWORD dwColor, float fDepth, DWORD dwStencil );
	bool STDCALL Flip();
	bool STDCALL SetRenderTarget( IGFXRTexture *pRT );

	void STDCALL SetOptimizedBuffers( bool bEnable );
	IGFXVertices* STDCALL CreateVertices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type, EGFXDynamic eDynamic, IGFXVertices *pVertices = 0 );
	IGFXIndices* STDCALL CreateIndices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type, EGFXDynamic eDynamic, IGFXIndices *pIndices = 0 );
	bool STDCALL BeginSolidVertexBlock( int nNumElements, DWORD dwFormat, EGFXDynamic eDynamic );
	bool STDCALL EndSolidVertexBlock();
	bool STDCALL BeginSolidIndexBlock( int nNumElements, DWORD dwFormat, EGFXDynamic eDynamic );
	bool STDCALL EndSolidIndexBlock();
	void* STDCALL GetTempVertices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type );
	void* STDCALL GetTempIndices( int nNumElements, DWORD dwFormat, EGFXPrimitiveType type );

	IGFXTexture* STDCALL CreateTexture( int nSizeX, int nSizeY, int nNumMipLevels, EGFXPixelFormat format, EGFXDynamic eDynamic, IGFXTexture *pTexture = 0 );
	IGFXRTexture* STDCALL CreateRTexture( int nSizeX, int nSizeY );
	bool STDCALL UpdateTexture( IGFXTexture *pSrc, IGFXTexture *pDst, bool bAsync = true );

	bool STDCALL Draw( IGFXVertices *pVertices, IGFXIndices *pIndices );
	bool STDCALL DrawTemp();
	bool STDCALL DrawMesh( IGFXMesh *pMesh, const SHMatrix *matrices, int nNumMatrices );
	bool STDCALL DrawStringA( const char *pszString, int nX, int nY, DWORD dwColor );
	bool STDCALL DrawString( const wchar_t *pszString, int nX, int nY, DWORD dwColor );
	bool STDCALL DrawText( IGFXText *pText, const RECT &rect, int nY, DWORD dwFlags = FNT_FORMAT_LEFT );
	bool STDCALL DrawRects( const SGFXRect2 *pRects, int nNumRects, bool bSolid );

	bool STDCALL SetGammaRamp( const SGFXGammaRamp &ramp, bool bCalibrate );
	bool STDCALL GetGammaRamp( const SGFXGammaRamp *pRamp );
	void STDCALL SetGammaCorrectionValues( const float fBrightness, const float fContrast, const float fGamma );
	void STDCALL GetGammaCorrectionValues( float *pfBrightness, float *pfContrast, float *pfGamma );

	bool STDCALL TakeScreenShot( interface IImage *pImage );

	int STDCALL GetNumPassedVertices() const { return nNumPassedVertices; }
	int STDCALL GetNumPassedPrimitives() const { return nNumPassedPrimitives; }

	bool STDCALL SetShadingEffect( int nEffect );

	// D3D has no SDL GPU overlay hook and no SDL GPU device to hand out.
	bool STDCALL SetOverlay( void (*)( void*, void*, void*, unsigned int, unsigned int ), void* ) { return false; }
	bool STDCALL CopyGround() { return false; }
	bool STDCALL GetGpuDevice( void **ppDevice, unsigned int *pnFormat ) { if ( ppDevice != 0 ) *ppDevice = 0; if ( pnFormat != 0 ) *pnFormat = 0; return false; }
	bool STDCALL FollowWindowSize() { return false; }
	bool STDCALL CaptureNextFrame( bool ) { return false; }
	bool STDCALL ReadCapturedFrame( IImage * ) { return false; }
};
#endif // __GRAPHICSENGINE_H__
