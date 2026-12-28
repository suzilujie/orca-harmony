import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../e2ee/paired-e2ee-primitives';
import {
  createPairedE2EEV2ClientHandshake,
  PairedE2EEV2ClientHandshake
} from '../e2ee/e2ee-v2-handshake';
import { PairedE2EEV2PhysicalChannel, PairedE2EEV2InflatedFrame } from '../e2ee/e2ee-v2-physical-channel';
import {
  COMPRESSED_FRAMES_CLIENT_CAPABILITY,
  inflateCompressedFrame
} from '../e2ee/e2ee-compressed-frame';
import { agentSessionClientCapabilities } from '../agent/agent-session-capabilities';
import { HarmonyWebSocket } from '../network/harmony-websocket';

/**
 * 局域网直连 E2EE v2 连接：WebSocket 建连（connect）→ physical channel hello/ready/auth。
 * 认证时声明压缩帧与结构化会话能力：前者决定主机是否下发压缩帧，
 * 后者决定主机是否放行 agentSession.* 请求（缺失时会被 clientCapabilityMissing 拒绝）；
 * 本类只负责连接与文本发送，RPC 请求匹配交给 DirectRpcClient；重连、relay、device-key 均不在本阶段。
 */

export interface DirectE2eeConnectionOptions {
  endpoint: string;
  deviceToken: string;
  hostPublicKeyB64: string;
  connectTimeoutMs?: number;
  onText?: (plaintext: string) => void;
  onBinary?: (payload: Uint8Array) => void;
  onClosed?: (code: number, reason: string) => void;
  onError?: (error: Error) => void;
}

const DEFAULT_CONNECT_TIMEOUT_MS = 15000;

export class DirectE2eeConnection {
  private readonly options: DirectE2eeConnectionOptions;
  private readonly handshake: PairedE2EEV2ClientHandshake;
  private readonly socket: HarmonyWebSocket;
  private channel: PairedE2EEV2PhysicalChannel | null = null;
  private authenticated: boolean = false;
  private connectStarted: boolean = false;
  private connectResolve: (() => void) | null = null;
  private connectReject: ((error: Error) => void) | null = null;
  private connectTimer: number | null = null;

  constructor(options: DirectE2eeConnectionOptions) {
    this.options = options;
    this.handshake = createPairedE2EEV2ClientHandshake({
      primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
      hostPublicKeyB64: options.hostPublicKeyB64,
      transport: 'direct',
      // 直连主机在 token 认证里读取 clientCapabilities，用来决定压缩帧下发与是否放行结构化会话。
      v2TokenCapabilities: true
    });
    this.socket = new HarmonyWebSocket(options.endpoint, {
      onOpen: () => {
        if (this.channel !== null) {
          this.channel.start();
        }
      },
      onMessage: (data: string | ArrayBuffer) => {
        if (this.channel !== null) {
          this.channel.handleMessage(data);
        }
      },
      onClose: (code: number, reason: string) => {
        this.handleClose(code, reason);
      },
      onError: (error: Error) => {
        this.handleTransportError(error);
      }
    });
    this.channel = new PairedE2EEV2PhysicalChannel({
      handshake: this.handshake,
      socket: this.socket,
      credential: { kind: 'token', deviceToken: options.deviceToken },
      clientCapabilities: [COMPRESSED_FRAMES_CLIENT_CAPABILITY].concat(agentSessionClientCapabilities()),
      decodeBinary: (raw: ArrayBuffer): Uint8Array | null => new Uint8Array(raw),
      inflateFrame: (frame: Uint8Array): PairedE2EEV2InflatedFrame | null => inflateCompressedFrame(frame),
      onAuthenticated: () => {
        this.handleAuthenticated();
      },
      onText: (plaintext: string) => {
        if (this.options.onText !== undefined) {
          this.options.onText(plaintext);
        }
      },
      onBinary: (payload: Uint8Array) => {
        if (this.options.onBinary !== undefined) {
          this.options.onBinary(payload);
        }
      },
      onError: (error: Error) => {
        this.handleChannelError(error);
      }
    });
  }

  connect(): Promise<void> {
    if (this.connectStarted) {
      return Promise.reject(new Error('E2EE connection already started'));
    }
    this.connectStarted = true;
    return new Promise<void>((resolve, reject) => {
      this.connectResolve = resolve;
      this.connectReject = reject;
      const timeoutMs = this.options.connectTimeoutMs !== undefined
        ? this.options.connectTimeoutMs
        : DEFAULT_CONNECT_TIMEOUT_MS;
      this.connectTimer = setTimeout(() => {
        this.failConnect(new Error('E2EE connection timeout'));
        this.reportError(new Error('E2EE connection timeout'));
        this.close();
      }, timeoutMs);
      try {
        this.socket.connect().catch((error: Object) => {
          this.handleTransportError(asError(error));
        });
      } catch (error) {
        this.handleTransportError(asError(error));
      }
    });
  }

  isAuthenticated(): boolean {
    return this.authenticated;
  }

  sendText(plaintext: string): boolean {
    return this.channel !== null ? this.channel.sendText(plaintext) : false;
  }

  getTranscriptHashB64(): string | null {
    return this.channel !== null ? this.channel.getTranscriptHashB64() : null;
  }

  close(): void {
    this.clearConnectTimer();
    if (this.channel !== null) {
      this.channel.dispose();
    }
    this.socket.close();
    this.failConnect(new Error('Connection closed'));
  }

  private handleAuthenticated(): void {
    this.authenticated = true;
    this.clearConnectTimer();
    const resolve = this.connectResolve;
    this.connectResolve = null;
    this.connectReject = null;
    if (resolve !== null) {
      resolve();
    }
  }

  private handleClose(code: number, reason: string): void {
    this.clearConnectTimer();
    if (!this.authenticated) {
      this.failConnect(new Error('WebSocket closed before authentication: ' + code + ' ' + reason));
    }
    if (this.channel !== null) {
      this.channel.dispose();
    }
    if (this.options.onClosed !== undefined) {
      this.options.onClosed(code, reason);
    }
  }

  private handleTransportError(error: Error): void {
    if (!this.authenticated) {
      this.failConnect(error);
    }
    this.reportError(error);
  }

  private handleChannelError(error: Error): void {
    if (!this.authenticated) {
      this.failConnect(error);
    }
    this.reportError(error);
    if (this.authenticated) {
      this.close();
    }
  }

  private failConnect(error: Error): void {
    this.clearConnectTimer();
    const reject = this.connectReject;
    this.connectResolve = null;
    this.connectReject = null;
    if (reject !== null) {
      reject(error);
    }
  }

  private reportError(error: Error): void {
    if (this.options.onError !== undefined) {
      this.options.onError(error);
    }
  }

  private clearConnectTimer(): void {
    if (this.connectTimer !== null) {
      clearTimeout(this.connectTimer);
      this.connectTimer = null;
    }
  }
}

function asError(error: Object | null): Error {
  if (error instanceof Error) {
    return error;
  }
  return new Error(describeError(error));
}

/** 从非 Error 对象里取可读文案，避免把 `[object Object]` 直接展示给用户 */
function describeError(error: Object | null): string {
  if (error === null) {
    return '未知错误';
  }
  if (typeof error === 'string') {
    return error as string;
  }
  const record = error as Record<string, Object>;
  const message = record['message'];
  if (typeof message === 'string' && (message as string).length > 0) {
    return message as string;
  }
  const code = record['code'];
  if (typeof code === 'number' || typeof code === 'string') {
    return '错误码 ' + code.toString();
  }
  return '未知错误';
}
