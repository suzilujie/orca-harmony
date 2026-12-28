import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { encodeUtf8 } from '../e2ee/e2ee-codec';
import {
  RelayLinkSocket,
  RelaySocketEvents
} from '../relay/relay-socket-types';

/**
 * 鸿蒙 WebSocket 适配层（adapter）：把 @ohos.net.webSocket 包装成中继与 E2EE 物理信道要求的 RelayLinkSocket。
 * 差异：系统 API 没有 readyState 与 bufferedAmount，本类自行维护连接态（0 连接中 / 1 已开 / 2 关闭中 / 3 已关闭），
 * 并用“已交给 send 但 Promise 尚未落定”的字节数近似 bufferedAmount；二进制负载转成 ArrayBuffer 发送。
 * 升级请求头通过 connect(url, { header }) 透传，中继连接用它携带 Authorization 与 x-orca-e2ee-hello。
 */

const STATE_CONNECTING = 0;
const STATE_OPEN = 1;
const STATE_CLOSING = 2;
const STATE_CLOSED = 3;

export class HarmonyWebSocket implements RelayLinkSocket {
  readonly OPEN: number = STATE_OPEN;
  readyState: number = STATE_CONNECTING;
  bufferedAmount: number = 0;
  private readonly endpoint: string;
  private readonly events: RelaySocketEvents;
  private readonly headers: Record<string, string> | null;
  private readonly ws: webSocket.WebSocket;
  private connectResolve: (() => void) | null = null;
  private connectReject: ((error: Error) => void) | null = null;
  private closeNotified: boolean = false;

  constructor(endpoint: string, events: RelaySocketEvents, headers?: Record<string, string>) {
    this.endpoint = endpoint;
    this.events = events;
    this.headers = headers !== undefined ? headers : null;
    this.ws = webSocket.createWebSocket();
    this.registerEvents();
  }

  connect(): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      this.connectResolve = resolve;
      this.connectReject = reject;
      try {
        const request = this.headers !== null && Object.keys(this.headers).length > 0
          ? this.ws.connect(this.endpoint, { header: this.headers })
          : this.ws.connect(this.endpoint);
        request.then((accepted: boolean) => {
          if (!accepted) {
            this.failConnect(new Error('WebSocket connect request rejected'));
          }
        }).catch((error: Object) => {
          this.failConnect(asError(error));
        });
      } catch (error) {
        this.failConnect(asError(error));
      }
    });
  }

  send(frame: string | Uint8Array): void {
    if (this.readyState !== STATE_OPEN) {
      throw new Error('WebSocket is not open');
    }
    const payload: string | ArrayBuffer = typeof frame === 'string' ? frame : toArrayBuffer(frame);
    const byteLength = typeof payload === 'string' ? encodeUtf8(payload).length : payload.byteLength;
    this.bufferedAmount += byteLength;
    try {
      this.ws.send(payload).then((sent: boolean) => {
        this.releaseBuffered(byteLength);
        if (!sent) {
          this.events.onError(new Error('WebSocket send failed'));
        }
      }).catch((error: Object) => {
        this.releaseBuffered(byteLength);
        this.events.onError(asError(error));
      });
    } catch (error) {
      this.releaseBuffered(byteLength);
      throw asError(error);
    }
  }

  close(): void {
    if (this.readyState >= STATE_CLOSING) {
      return;
    }
    this.readyState = STATE_CLOSING;
    try {
      this.ws.close().catch((error: Object) => {
        this.finishClose(3, asError(error).message);
        this.events.onError(asError(error));
      });
    } catch (error) {
      this.finishClose(3, asError(error).message);
      this.events.onError(asError(error));
    }
  }

  private registerEvents(): void {
    this.ws.on('open', (err: BusinessError, value: Object) => {
      if (err) {
        this.failConnect(asError(err));
        return;
      }
      this.readyState = STATE_OPEN;
      this.resolveConnect();
      this.events.onOpen();
    });
    this.ws.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (err) {
        this.events.onError(asError(err));
        return;
      }
      this.events.onMessage(value);
    });
    this.ws.on('close', (err: BusinessError, value: webSocket.CloseResult) => {
      if (err) {
        this.finishClose(3, asError(err).message);
        return;
      }
      this.finishClose(value.code, value.reason);
    });
    this.ws.on('error', (err: BusinessError) => {
      this.failConnect(asError(err));
      this.events.onError(asError(err));
    });
  }

  private finishClose(code: number, reason: string): void {
    this.readyState = STATE_CLOSED;
    this.bufferedAmount = 0;
    this.rejectConnect(new Error('WebSocket closed before open: ' + code + ' ' + reason));
    if (this.closeNotified) {
      return;
    }
    this.closeNotified = true;
    this.events.onClose(code, reason);
  }

  private failConnect(error: Error): void {
    this.rejectConnect(error);
  }

  private resolveConnect(): void {
    const resolve = this.connectResolve;
    this.connectResolve = null;
    this.connectReject = null;
    if (resolve !== null) {
      resolve();
    }
  }

  private rejectConnect(error: Error): void {
    const reject = this.connectReject;
    this.connectResolve = null;
    this.connectReject = null;
    if (reject !== null) {
      reject(error);
    }
  }

  private releaseBuffered(bytes: number): void {
    this.bufferedAmount = Math.max(0, this.bufferedAmount - bytes);
  }
}

function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.length);
  copy.set(bytes);
  return copy.buffer;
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
  const businessError = error as BusinessError;
  if (typeof businessError.message === 'string' && businessError.message.length > 0) {
    return businessError.message;
  }
  if (businessError.code !== undefined) {
    return '错误码 ' + businessError.code.toString();
  }
  return '未知错误';
}
