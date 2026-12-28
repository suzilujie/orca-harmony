import { encodeUtf8 } from './e2ee-codec';
import {
  PairedE2EEV2AuthReply,
  PairedE2EEV2ClientHandshake,
  PairedE2EEV2SealAuthOptions,
  PairedE2EEV2TokenCredential
} from './e2ee-v2-handshake';

/**
 * 单条 socket 的 E2EE v2 物理信道（physical channel）：hello -> ready -> auth -> 加密帧。
 * 对应主机端 paired-e2ee-v2-physical-channel.ts 的状态机与失败路径：
 * - ready 必须是明文文本帧，主机公钥不匹配立即报错；
 * - 认证等待期解密失败立即报错，就绪后容忍孤立坏帧、连续 5 帧失败判定失步；
 * - 出站帧只在真正发送时封帧，发送异常按“已尝试”返回 true，避免调用方重试烧掉计数。
 * 与主机端差异：解码二进制帧为同步（鸿蒙 WebSocket 回调给 ArrayBuffer），不保留异步队列。
 */

const MAX_CONSECUTIVE_DECRYPT_FAILURES = 5;
const SOFT_CAP_BYTES = 8 * 1024 * 1024;
const MAX_QUEUED_BYTES = 64 * 1024 * 1024;
const MAX_QUEUED_FRAMES = 4096;
const DRAIN_POLL_MS = 25;
// 与主机端一致的保守单帧估算：封帧后的文本 Base64 与二进制帧统一按 负载 + 82 字节计。
const FRAME_OVERHEAD_BYTES = 82;

export type PairedE2EEV2ChannelState = 'awaiting-ready' | 'awaiting-authenticated' | 'ready';

export interface PairedE2EEV2Socket {
  readonly OPEN: number;
  readyState: number;
  bufferedAmount: number;
  send: (frame: string | Uint8Array) => void;
}

export interface PairedE2EEV2InflatedFrame {
  kind: 'text' | 'binary';
  text?: string;
  bytes?: Uint8Array;
}

export interface PairedE2EEV2PhysicalChannelArgs {
  handshake: PairedE2EEV2ClientHandshake;
  socket: PairedE2EEV2Socket;
  credential: PairedE2EEV2TokenCredential;
  clientCapabilities?: string[];
  decodeBinary: (raw: ArrayBuffer) => Uint8Array | null;
  inflateFrame?: (frame: Uint8Array) => PairedE2EEV2InflatedFrame | null;
  onReadyAccepted?: () => void;
  onAuthenticated: () => void;
  onText: (plaintext: string) => void;
  onBinary: (plaintext: Uint8Array) => void;
  onError: (error: Error) => void;
}

interface OutboundItem {
  kind: 'text' | 'binary';
  text: string;
  bytes: Uint8Array;
  attempted: boolean;
}

export class PairedE2EEHostKeyMismatchError extends Error {
  constructor() {
    super('Remote Orca runtime identity does not match the pinned host key. Generate a new pairing code and re-pair this client.');
    this.name = 'PairedE2EEHostKeyMismatchError';
  }
}

export class PairedE2EEAuthenticationError extends Error {
  readonly code?: string;
  readonly deviceId?: string;

  constructor(code?: string, deviceId?: string) {
    super(code ? `E2EE device authentication rejected (${code})` : 'E2EE device authentication rejected');
    this.name = 'PairedE2EEAuthenticationError';
    this.code = code;
    this.deviceId = deviceId;
  }
}

export class PairedE2EEV2PhysicalChannel {
  private readonly args: PairedE2EEV2PhysicalChannelArgs;
  private state: PairedE2EEV2ChannelState = 'awaiting-ready';
  private authSent = false;
  private disposed = false;
  private consecutiveDecryptFailures = 0;
  private readonly outboundQueue: OutboundItem[] = [];
  private queuedBytesTotal = 0;
  private drainTimer: number | null = null;

  constructor(args: PairedE2EEV2PhysicalChannelArgs) {
    if (args.handshake.framing !== 'v2') {
      throw new Error('E2EE v2 physical channel needs a v2 handshake');
    }
    this.args = args;
  }

  getState(): PairedE2EEV2ChannelState {
    return this.state;
  }

  start(): void {
    this.args.socket.send(this.args.handshake.helloText());
  }

  handleMessage(raw: string | ArrayBuffer): void {
    if (this.disposed) {
      return;
    }
    try {
      this.processMessage(raw);
    } catch (error) {
      this.args.onError(asError(error));
    }
  }

  sendText(plaintext: string): boolean {
    if (this.state !== 'ready') {
      return false;
    }
    return this.enqueueItem(createTextItem(plaintext));
  }

  /** 与认证帧同批流水发送：仅认证帧已发出且等待回执，或已就绪时允许。 */
  sendEarlyText(plaintext: string): boolean {
    if ((this.state !== 'awaiting-authenticated' || !this.authSent) && this.state !== 'ready') {
      return false;
    }
    return this.enqueueItem(createTextItem(plaintext));
  }

  sendBinary(plaintext: Uint8Array): boolean {
    if (this.state !== 'ready') {
      return false;
    }
    return this.enqueueItem(createBinaryItem(plaintext));
  }

  queuedBytes(): number {
    return this.queuedBytesTotal;
  }

  getTranscriptHashB64(): string | null {
    return this.args.handshake.transcriptHashB64();
  }

  getAuthKind(): 'token' {
    return this.args.credential.kind;
  }

  /** 主动排出因 socket 背压暂存的帧；socket 不可写时丢弃积压。 */
  flushOutbound(): void {
    if (this.disposed) {
      return;
    }
    if (!this.isWritable()) {
      this.clearOutboundQueue();
      return;
    }
    while (this.outboundQueue.length > 0 && this.canSendNow()) {
      const item = this.outboundQueue.shift();
      if (item === undefined) {
        break;
      }
      this.queuedBytesTotal -= outboundItemBytes(item);
      if (!this.sendItem(item)) {
        this.clearOutboundQueue();
        return;
      }
    }
    if (this.outboundQueue.length > 0) {
      this.scheduleDrain();
    }
  }

  dispose(): void {
    this.disposed = true;
    this.authSent = false;
    this.consecutiveDecryptFailures = 0;
    if (this.drainTimer !== null) {
      clearTimeout(this.drainTimer);
      this.drainTimer = null;
    }
    this.clearOutboundQueue();
  }

  private processMessage(raw: string | ArrayBuffer): void {
    if (this.state === 'awaiting-ready') {
      this.acceptReady(raw);
      return;
    }
    const channel = this.args.handshake.channel;
    if (typeof raw === 'string') {
      this.finishOpenedMessage(channel.openText(raw));
      return;
    }
    const decoded = this.args.decodeBinary(raw);
    if (decoded === null) {
      this.finishOpenedMessage(null);
      return;
    }
    this.finishOpenedMessage(channel.openBinary(decoded));
  }

  private acceptReady(raw: string | ArrayBuffer): void {
    if (typeof raw !== 'string') {
      throw new Error('Expected plaintext E2EE v2 ready');
    }
    const verdict = this.args.handshake.acceptReadyText(raw);
    if (verdict !== 'accepted') {
      if (verdict === 'host_key_mismatch') {
        throw new PairedE2EEHostKeyMismatchError();
      }
      throw new Error('Invalid E2EE v2 ready');
    }
    this.state = 'awaiting-authenticated';
    this.sendAuth();
  }

  private sendAuth(): void {
    const options: PairedE2EEV2SealAuthOptions = {};
    if (this.args.clientCapabilities !== undefined) {
      options.clientCapabilities = this.args.clientCapabilities;
    }
    try {
      const frame = this.args.handshake.sealAuth(this.args.credential, options);
      this.args.socket.send(frame);
      this.authSent = true;
      if (this.args.onReadyAccepted !== undefined) {
        this.args.onReadyAccepted();
      }
    } catch (error) {
      this.args.onError(asError(error));
    }
  }

  private finishOpenedMessage(plaintext: string | Uint8Array | null): void {
    if (plaintext === null) {
      if (this.state === 'awaiting-authenticated') {
        throw new Error('E2EE v2 authentication decryption failed');
      }
      this.consecutiveDecryptFailures += 1;
      if (this.consecutiveDecryptFailures >= MAX_CONSECUTIVE_DECRYPT_FAILURES) {
        throw new Error('Too many E2EE v2 decryption failures');
      }
      return;
    }
    this.consecutiveDecryptFailures = 0;
    if (this.state === 'awaiting-authenticated') {
      const reply: PairedE2EEV2AuthReply | null =
        typeof plaintext === 'string' ? this.args.handshake.classifyAuthReply(plaintext) : null;
      if (reply !== null && reply.kind === 'rejected') {
        throw new PairedE2EEAuthenticationError(
          reply.errorCode !== null ? reply.errorCode : undefined,
          reply.errorDeviceId
        );
      }
      if (reply === null || reply.kind !== 'authenticated') {
        throw new Error('Invalid E2EE v2 authenticated response');
      }
      this.state = 'ready';
      this.args.onAuthenticated();
      return;
    }
    if (typeof plaintext === 'string') {
      this.args.onText(plaintext);
      return;
    }
    const inflated: PairedE2EEV2InflatedFrame | null = this.args.inflateFrame !== undefined
      ? this.args.inflateFrame(plaintext)
      : null;
    if (inflated !== null && inflated.kind === 'text') {
      this.args.onText(inflated.text !== undefined ? inflated.text : '');
      return;
    }
    if (inflated !== null && inflated.kind === 'binary' && inflated.bytes !== undefined) {
      this.args.onBinary(inflated.bytes);
      return;
    }
    this.args.onBinary(plaintext);
  }

  private enqueueItem(item: OutboundItem): boolean {
    if (this.disposed) {
      return false;
    }
    const bytes = outboundItemBytes(item);
    if (this.outboundQueue.length === 0 && this.canSendNow()) {
      const sent = this.sendItem(item);
      return sent || item.attempted;
    }
    if (this.queuedBytesTotal + bytes > MAX_QUEUED_BYTES || this.outboundQueue.length >= MAX_QUEUED_FRAMES) {
      this.args.onError(new Error('E2EE v2 outbound buffer overflow'));
      return false;
    }
    this.outboundQueue.push(item);
    this.queuedBytesTotal += bytes;
    this.scheduleDrain();
    return true;
  }

  private sendItem(item: OutboundItem): boolean {
    try {
      const frame = item.kind === 'text'
        ? this.args.handshake.channel.sealText(item.text)
        : this.args.handshake.channel.sealBinary(item.bytes);
      item.attempted = true;
      this.args.socket.send(frame);
      return true;
    } catch (error) {
      this.args.onError(asError(error));
      return false;
    }
  }

  private canSendNow(): boolean {
    return this.isWritable() && bufferedAmountOf(this.args.socket) <= SOFT_CAP_BYTES;
  }

  private isWritable(): boolean {
    return this.args.socket.readyState === this.args.socket.OPEN;
  }

  private scheduleDrain(): void {
    if (this.drainTimer !== null || this.disposed) {
      return;
    }
    this.drainTimer = setTimeout(() => {
      this.drainTimer = null;
      this.flushOutbound();
    }, DRAIN_POLL_MS);
  }

  private clearOutboundQueue(): void {
    this.outboundQueue.length = 0;
    this.queuedBytesTotal = 0;
  }
}

function createTextItem(plaintext: string): OutboundItem {
  const item: OutboundItem = {
    kind: 'text',
    text: plaintext,
    bytes: new Uint8Array(0),
    attempted: false
  };
  return item;
}

function createBinaryItem(bytes: Uint8Array): OutboundItem {
  const item: OutboundItem = {
    kind: 'binary',
    text: '',
    bytes: bytes,
    attempted: false
  };
  return item;
}

function outboundItemBytes(item: OutboundItem): number {
  const payloadLength = item.kind === 'text' ? encodeUtf8(item.text).length : item.bytes.length;
  return payloadLength + FRAME_OVERHEAD_BYTES;
}

function bufferedAmountOf(socket: PairedE2EEV2Socket): number {
  const value = socket.bufferedAmount;
  return Number.isFinite(value) ? value : 0;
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
