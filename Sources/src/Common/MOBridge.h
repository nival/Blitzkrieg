#ifndef __MOBRIDGE_H__
#define __MOBRIDGE_H__
#pragma ONCE
#include "MapObject.h"
class CMOBridgeSpan : public CTRefCount<SBridgeSpanObject>
{
	OBJECT_SERVICE_METHODS( CMOBridgeSpan );
	DECLARE_SERIALIZE;
	int nSpanType;												// 0 - begin, 1 - center, 2 - end
	// The Remastered camera turn (Main/CameraTurn.h); saved only while not 0.
	int nCameraTurn;											// the camera's quarter turn it is drawn for
	mutable int nShownLight;							// the light index its shadows are laid for (NCameraTurn::LightIndex)
	mutable int nOwnSpan;									// the span of its damage state its 2003 pictures show
	mutable CVec3 vPlacement;							// where the AI put it
	mutable WORD wPlacementDir;
	mutable bool bPlaced;									// vPlacement holds it
	mutable bool bRecall;									// read from a save of the 2003 view: placement and span still to be recalled
	// The live spans (MOBridge.cpp): a begin or an end span finds the line span
	// beside it there.
	CMOBridgeSpan *pNextLive;
	CMOBridgeSpan *pPrevLive;
	const SBridgeRPGStats::SSpan& GetSpanStats( const int nDamageState = 0 ) const;
	int GetSpanStatsIndex( const int nDamageState = 0 ) const;
	void UpdateModelWithHP( const float fNewHP, const NTimer::STime &currTime, IVisObjBuilder *pVOB ) const;
	void Recall() const;
	CVec3 JunctionShift( const SBridgeRPGStats::SSpan &own, const SBridgeRPGStats *pDrawnRPG, const SBridgeRPGStats::SSpan &drawn, const int nStep ) const;
	void ApplyCameraTurn( const NTimer::STime &currTime, IVisObjBuilder *pVOB ) const;
public:
	CMOBridgeSpan();
	virtual ~CMOBridgeSpan();
	virtual void STDCALL SetCameraTurn( const int nTurn, IVisObjBuilder *pVOB );
	virtual bool STDCALL Create( IRefCount *pAIObj, const SGDBObjectDesc *pDesc, int nSeason, int nFrameIndex, float fHP, interface IVisObjBuilder *pVOB, IObjectsDB *pGDB );
	virtual void STDCALL SetPlacement( const CVec3 &vPos, const WORD &wDir );
	virtual void STDCALL GetPlacement( CVec3 *pvPos, WORD *pwDir );
	virtual const SGDBObjectDesc* STDCALL GetDesc() const;
	virtual const SHPObjectRPGStats* STDCALL GetRPG() const;
	virtual IRefCount* STDCALL GetAIObj();
	virtual IRefCount* STDCALL GetParentAIObj();
	virtual bool STDCALL CanSelect() const;
	virtual void STDCALL GetStatus( struct SMissionStatusObject *pStatus ) const;
	virtual void STDCALL GetActions( CUserActions *pActions, EActionsType eActions ) const;
	virtual void STDCALL AIUpdatePlacement( const struct SAINotifyPlacement &placement, const NTimer::STime &currTime, IScene *pScene );
	virtual bool STDCALL AIUpdateRPGStats( const struct SAINotifyRPGStats &stats, IVisObjBuilder *pVOB, IScene * pScene );
	virtual void STDCALL AIUpdateHit( const struct SAINotifyHitInfo &hit, const NTimer::STime &currTime, IScene *pScene, IVisObjBuilder *pVOB );
	virtual int STDCALL AIUpdateActions( const struct SAINotifyAction &action, const NTimer::STime &currTime, IVisObjBuilder *pVOB, IScene *pScene, interface IClientAckManager *pAckManager ) { return 0; }
	virtual void STDCALL Visit( IMapObjVisitor *pVisitor );
};
#endif // __MOBRIDGE_H__
