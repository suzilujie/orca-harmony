/**
 * 中继 socket 类型（relay socket types）：由 HarmonyWebSocket 直接实现，避免 ArkTS 结构类型不兼容。
 */

import { PairedE2EEV2Socket } from '../e2ee/e2ee-v2-physical-channel';

export interface RelaySocketEvents {
  onOpen: () => void;
  onMessage: (data: string | ArrayBuffer) => void;
  onClose: (code: number, reason: string) => void;
  onError: (error: Error) => void;
}

export interface RelayLinkSocket extends PairedE2EEV2Socket {
  connect(): Promise<void>;
  close(): void;
}

export type RelayLinkSocketFactory = (
  url: string,
  headers: Record<string, string>,
  events: RelaySocketEvents
) => RelayLinkSocket;
