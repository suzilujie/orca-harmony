/**
 * 默认中继 socket 工厂：包装 HarmonyWebSocket，并支持升级请求头。
 */

import { HarmonyWebSocket } from '../network/harmony-websocket';
import {
  RelayLinkSocket,
  RelayLinkSocketFactory,
  RelaySocketEvents
} from './relay-socket-types';

export function createHarmonyRelaySocket(
  url: string,
  headers: Record<string, string>,
  events: RelaySocketEvents
): RelayLinkSocket {
  return new HarmonyWebSocket(url, events, headers);
}

export { RelayLinkSocket, RelayLinkSocketFactory, RelaySocketEvents } from './relay-socket-types';
