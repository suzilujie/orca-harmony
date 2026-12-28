/**
 * 配对邀请的 director 解析（pairing invite director resolution）：对应移动端 mobile-relay-invite-director.ts。
 * 用邀请令牌连 director 的 /v1/connect/<relayHostId>，发 relay-auth 后读取严格 relay-moved；
 * 只有 assignmentEpoch 严格更大的 cell 才会被采用，否则抛 RelayDirectorMoveNotNewerError。
 */

import { PairingRelayOffer } from '../pairing/pairing-code';
import {
  RelayMoved,
  parseRelayMovedText,
  relayConnectWebSocketUrl
} from './relay-protocol';
import {
  RelayLinkSocket,
  RelayLinkSocketFactory,
  RelaySocketEvents,
  createHarmonyRelaySocket
} from './relay-socket';

export interface ResolvePairingInviteArgs {
  relay: PairingRelayOffer;
  timeoutMs?: number;
  createSocket?: RelayLinkSocketFactory;
}

interface DirectorAuthFrame {
  type: string;
  v: number;
  mode: string;
  credential: string;
}

const DEFAULT_DIRECTOR_TIMEOUT_MS = 5000;

export class RelayDirectorMoveNotNewerError extends Error {
  readonly cellUrl: string;
  readonly assignmentEpoch: number;
  readonly currentCellUrl: string;
  readonly currentAssignmentEpoch: number;

  constructor(
    cellUrl: string,
    assignmentEpoch: number,
    currentCellUrl: string,
    currentAssignmentEpoch: number
  ) {
    super('relay director move was not strictly newer');
    this.name = 'RelayDirectorMoveNotNewerError';
    this.cellUrl = cellUrl;
    this.assignmentEpoch = assignmentEpoch;
    this.currentCellUrl = currentCellUrl;
    this.currentAssignmentEpoch = currentAssignmentEpoch;
  }
}

export function resolvePairingInviteThroughDirector(args: ResolvePairingInviteArgs): Promise<PairingRelayOffer> {
  return new Promise<PairingRelayOffer>((resolve, reject) => {
    const url = relayConnectWebSocketUrl(args.relay.directorUrl, args.relay.relayHostId);
    const headers: Record<string, string> = {};
    let settled = false;
    let socket: RelayLinkSocket | null = null;
    let timer: number = 0;
    const timeoutMs = args.timeoutMs !== undefined ? args.timeoutMs : DEFAULT_DIRECTOR_TIMEOUT_MS;

    const finish = (error: Error | null, resolved?: PairingRelayOffer): void => {
      if (settled) {
        return;
      }
      settled = true;
      clearTimeout(timer);
      const active = socket;
      if (active !== null) {
        try {
          active.close();
        } catch (closeError) {
          // 关闭失败不影响结果。
        }
      }
      if (error !== null) {
        reject(error);
        return;
      }
      resolve(resolved as PairingRelayOffer);
    };
    timer = setTimeout(() => {
      finish(new Error('relay director resolution timed out'));
    }, timeoutMs);

    const events: RelaySocketEvents = {
      onOpen: (): void => {
        if (settled || socket === null) {
          return;
        }
        const auth: DirectorAuthFrame = {
          type: 'relay-auth',
          v: 1,
          mode: 'connect',
          credential: args.relay.inviteToken
        };
        try {
          socket.send(JSON.stringify(auth));
        } catch (error) {
          finish(asError(error));
        }
      },
      onMessage: (data: string | ArrayBuffer): void => {
        if (settled) {
          return;
        }
        if (typeof data !== 'string') {
          finish(new Error('invalid relay director move'));
          return;
        }
        const moved: RelayMoved | null = parseRelayMovedText(data as string);
        if (moved === null) {
          finish(new Error('invalid relay director move'));
          return;
        }
        if (moved.assignmentEpoch <= args.relay.assignmentEpoch) {
          finish(asError(new RelayDirectorMoveNotNewerError(
            moved.cellUrl,
            moved.assignmentEpoch,
            args.relay.cellUrl,
            args.relay.assignmentEpoch
          )));
          return;
        }
        const updated: PairingRelayOffer = {
          v: args.relay.v,
          directorUrl: args.relay.directorUrl,
          cellUrl: moved.cellUrl,
          assignmentEpoch: moved.assignmentEpoch,
          relayHostId: args.relay.relayHostId,
          inviteToken: args.relay.inviteToken,
          e2eeFraming: args.relay.e2eeFraming,
          inviteExpiresAt: args.relay.inviteExpiresAt
        };
        finish(null, updated);
      },
      onClose: (code: number, reason: string): void => {
        if (!settled) {
          finish(new Error('relay director closed before move: ' + (code !== 0 ? code : 1006)));
        }
      },
      onError: (error: Error): void => {
        if (!settled) {
          finish(new Error('relay director transport error: ' + error.message));
        }
      }
    };

    const factory: RelayLinkSocketFactory = args.createSocket !== undefined
      ? args.createSocket
      : createHarmonyRelaySocket;
    try {
      socket = factory(url, headers, events);
    } catch (error) {
      finish(asError(error));
      return;
    }
    socket.connect().catch((error: Object) => {
      finish(asError(error));
    });
  });
}

function asError(error: Object | null): Error {
  if (error instanceof Error) {
    return error;
  }
  return new Error(String(error));
}
