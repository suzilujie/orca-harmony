/**
 * 配对邀请转换（pairing offer adapter）：把解析出的 PairingOffer 变成可存的 PairedHost。
 * 带 relay 的配对码走云端中继模式：保存中继端点并把邀请令牌作为临时 relayInvite 交给会话层；
 * 不带 relay 的配对码保持局域网直连，endpoint 必须以 ws:// 或 wss:// 开头。
 */

import { PairingOffer } from '../pairing/pairing-code';
import { PairedHost, PairedRelayEndpoint, RelayInviteRecord } from '../store/pairing-store';

export interface PairingOfferOutcome {
  host: PairedHost | null;
  error: string | null;
}

export function hostFromPairingOffer(offer: PairingOffer, nowMs?: number): PairingOfferOutcome {
  const savedAt = nowMs !== undefined ? nowMs : Date.now();
  const pairedDeviceId = offer.pairedDeviceId !== undefined ? offer.pairedDeviceId : '';
  if (offer.relay !== undefined) {
    const relay: PairedRelayEndpoint = {
      relayHostId: offer.relay.relayHostId,
      cellUrl: offer.relay.cellUrl,
      directorUrl: offer.relay.directorUrl,
      assignmentEpoch: offer.relay.assignmentEpoch
    };
    const invite: RelayInviteRecord = {
      token: offer.relay.inviteToken,
      expiresAt: offer.relay.inviteExpiresAt
    };
    const relayHost: PairedHost = {
      endpoint: offer.endpoint,
      deviceToken: offer.deviceToken,
      hostPublicKeyB64: offer.publicKeyB64,
      pairedDeviceId: pairedDeviceId,
      savedAt: savedAt,
      relay: relay,
      relayInvite: invite
    };
    return { host: relayHost, error: null };
  }
  if (!offer.endpoint.startsWith('ws://') && !offer.endpoint.startsWith('wss://')) {
    return { host: null, error: '配对码中的 endpoint 不是 ws:// 或 wss:// 地址' };
  }
  const host: PairedHost = {
    endpoint: offer.endpoint,
    deviceToken: offer.deviceToken,
    hostPublicKeyB64: offer.publicKeyB64,
    pairedDeviceId: pairedDeviceId,
    savedAt: savedAt
  };
  return { host: host, error: null };
}
