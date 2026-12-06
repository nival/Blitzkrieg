#ifndef __SPRITEVISOBJ_H__
#define __SPRITEVISOBJ_H__
#pragma ONCE
#include "ObjVisObj.h"
#include "../Main/CameraTurn.h"
inline DWORD SetOpacity( DWORD original, BYTE opacity ) { return ( DWORD( opacity ) << 24 )  | (original & 0x00ffffff); }
inline DWORD SetColor( DWORD original, DWORD color ) { return ( color & 0x00ffffff ) | ( original & 0xff000000 ); }
class CSpriteVisObj : public CTObjVisObj< CTRefCount<ISpriteVisObj> >
{
	OBJECT_SERVICE_METHODS( CSpriteVisObj );
	DECLARE_SERIALIZE;
	CPtr<ISpriteAnimation> pAnim;					// animation system
	NTimer::STime nNextIdle;              // next idle time
	static DWORD dwIdleData;              // idle animation data
	CPtr<IGFXTexture> pTexture;						// texture
	CPtr<IGFXTexture> pLand;							// its twin, where it is a standing cliff's picture (SBasicSpriteInfo::pLandTexture; not saved)
	SSpriteInfo info;											// temp sprite info
	SComplexSpriteInfo info2;							// temp complex sprite info
	bool bComplexSprite;
	int nViewTurn;												// the camera step its facing is drawn for (not saved)
	SComplexSpriteInfo fillInfo;					// a turned shadow's part its object hid at step 0 (not saved)
	IGFXTexture *pFillTexture;						// the texture and frame fillInfo and castInfo were made for (compared only)
	int nFillFrame;
	bool bRoundCast;											// its object is round about its upright (SetRoundCast; not saved)
	float fRoundBehind;										// how far behind its zero cross its body stands (SetRoundCast; not saved)
	SComplexSpriteInfo castInfo;					// a round object's picture, drawn as the shadow it casts (not saved)
	CPtr<IGFXTexture> pCastTexture;				// that picture's pack
	virtual void RepositionIcons();
	void RepositionIconsLocal( DWORD placement );
	void RetrieveSpriteInfo();
	void RetrieveShadowFill();
	void VisitShadowFill( ISceneVisitor *pVisitor, const int nType );
	bool VisitRoundCast( ISceneVisitor *pVisitor, const int nType );
	virtual ~CSpriteVisObj() {  }
public:
	CSpriteVisObj();
	bool Init( IGFXTexture *_pTexture, ISpriteAnimation *_pAnimation );
	virtual bool STDCALL Update( const NTimer::STime &time, bool bForced = false );
	virtual void STDCALL SetScale( float sx, float sy, float sz );
	virtual void STDCALL SetDirection( const int _nDirection )
	{
		SetDir( _nDirection );
		pAnim->SetDirection( NCameraTurn::ViewDirection( GetDir(), nViewTurn ) );
	}
	// Both kinds of sprite keep their place with their picture's data (a pack's
	// in info2): an object whose picture is changed as it is made (a prop, a
	// tree or a rock under a turned sun, CMOObject::ShowPicture) has its data
	// read before it is placed, and the scene's own Update at the same game
	// time reads nothing again. With info alone moved, such an object was
	// drawn at the map's origin until the camera turned.
	virtual void STDCALL SetPosition( const CVec3 &_pos ) { SetPos( _pos ); info.pos = _pos; info2.pos = _pos; }
	virtual void STDCALL SetPlacement( const CVec3 &pos, const int nDir ) { SetPosition( pos ); SetDirection( nDir ); }
	virtual void STDCALL SetOpacity( BYTE opacity ) 
	{ 
		info.color = ::SetOpacity( info.color, opacity );
		info2.color = ::SetOpacity( info2.color, opacity );
	}
	virtual void STDCALL SetColor( DWORD color ) 
	{ 
		info.color = ::SetColor( info.color, color );
		info2.color = ::SetColor( info2.color, color );
	}
	virtual void STDCALL SetSpecular( DWORD color ) 
	{ 
		info.specular = ::SetColor( info.specular, color ); 
		info2.specular = ::SetColor( info2.specular, color ); 
	}
	virtual void STDCALL SetAnimation( const int nAnim ) 
	{ 
		pAnim->SetAnimation( nAnim ); 
	}
	virtual IAnimation* STDCALL GetAnimation() { return pAnim; }
	virtual bool STDCALL IsHit( const SHMatrix &matTransform, const CVec2 &point, CVec2 *pShift );
	virtual bool STDCALL IsHit( const SHMatrix &matTransform, const RECT &rect );
	virtual bool STDCALL Draw( IGFX *pGFX );
	virtual void STDCALL Visit( ISceneVisitor *pVisitor, int nType = -1 );
	virtual const SSpriteInfo* STDCALL GetSpriteInfo() const { return &info; }
	virtual IGFXTexture* STDCALL GetTexture() const { return pTexture; }
	virtual void STDCALL SetScreenTurn( const int nFlatTurn, const bool bMirror )
	{
		info.nFlatTurn = info2.nFlatTurn = BYTE( nFlatTurn & 3 );
		info.bMirror = info2.bMirror = bMirror;
	}
	virtual void STDCALL SetGroundCast( const bool bCast, const CVec3 &vBase, const CVec3 &vAlong )
	{
		info.bCast = info2.bCast = bCast;
		info.vCastBase = info2.vCastBase = vBase;
		info.vCastAlong = info2.vCastAlong = vAlong;
	}
	virtual void STDCALL SetRoundCast( const bool bRound, const float fBehind ) { bRoundCast = bRound; fRoundBehind = fBehind; }
};
#endif // __SPRITEVISOBJ_H__
