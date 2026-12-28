/**
 * 配对邀请转换（pairing offer adapter）：把解析出的 PairingOffer 变成可存的 PairedHost。
 * 目前只接局域网直连：endpoint 必须以 ws:// 或 wss:// 开头；带 relay 邀请的配对码暂未接会话层，返回明确错误。
 */

import { PairingOffer } from '../pairing/pairing-code';
import { PairedHost } from '../store/pairing-store';

export interface PairingOfferOutcome {
  host: PairedHost | null;
  error: string | null;
}

export function hostFromPairingOffer(offer: PairingOffer, nowMs?: number): PairingOfferOutcome {
  if (offer.relay !== undefined) {
    return { host: null, error: '中继邀请码暂未接入会话层，请使用局域网直连配对码' };
  }
  if (!offer.endpoint.startsWith('ws://') && !offer.endpoint.startsWith('wss://')) {
    return { host: null, error: '配对码中的 endpoint 不是 ws:// 或 wss:// 地址' };
  }
  const savedAt = nowMs !== undefined ? nowMs : Date.now();
  const host: PairedHost = {
    endpoint: offer.endpoint,
    deviceToken: offer.deviceToken,
    hostPublicKeyB64: offer.publicKeyB64,
    pairedDeviceId: offer.pairedDeviceId !== undefined ? offer.pairedDeviceId : '',
    savedAt: savedAt
  };
  return { host: host, error: null };
}
