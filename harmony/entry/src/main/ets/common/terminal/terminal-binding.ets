/**
 * 终端流绑定（terminal stream binding）：把终端订阅流的回调事件喂给视图模型与输出流控。
 * 事件来源有两类：文本帧（subscribed/end）与二进制终端流帧经路由器产出的事件
 * （scrollback、resized、data、metadata、error）。scrollback 视为新快照重建屏幕，resized 调整尺寸，data 追加输出。
 */

import { TerminalViewModel } from './terminal-view-model';
import { TerminalOutputAck } from './terminal-output-ack';

type JsonMap = Record<string, Object | null>;

function asJsonMap(event: Object): JsonMap | null {
  if (event === null || typeof event !== 'object' || Array.isArray(event)) {
    return null;
  }
  return event as JsonMap;
}

function readString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' ? value as string : null;
}

function readNumber(map: JsonMap, key: string): number | null {
  const value = map[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

export class TerminalStreamBinding {
  private readonly viewModel: TerminalViewModel;
  private readonly ack: TerminalOutputAck | null;
  private lastError: string | null = null;

  constructor(viewModel: TerminalViewModel, ack?: TerminalOutputAck | null) {
    this.viewModel = viewModel;
    this.ack = ack !== undefined && ack !== null ? ack : null;
  }

  handleEvent(event: Object): void {
    if (this.ack !== null) {
      this.ack.handleEvent(event);
    }
    const map = asJsonMap(event);
    if (map === null) {
      return;
    }
    const type = readString(map, 'type');
    if (type === 'scrollback') {
      this.applyScrollback(map);
      return;
    }
    if (type === 'resized') {
      const cols = readNumber(map, 'cols');
      const rows = readNumber(map, 'rows');
      if (cols !== null && rows !== null) {
        this.viewModel.resize(cols, rows);
      }
      return;
    }
    if (type === 'data') {
      const chunk = readString(map, 'chunk');
      if (chunk !== null && chunk.length > 0) {
        this.viewModel.feed(chunk);
      }
      return;
    }
    if (type === 'error') {
      const message = readString(map, 'message');
      this.lastError = message !== null ? message : 'terminal stream error';
    }
  }

  getLastError(): string | null {
    return this.lastError;
  }

  private applyScrollback(map: JsonMap): void {
    const serialized = readString(map, 'serialized');
    if (serialized === null) {
      return;
    }
    const cols = readNumber(map, 'cols');
    const rows = readNumber(map, 'rows');
    if (cols !== null && rows !== null) {
      this.viewModel.applySnapshot(serialized, cols, rows);
    } else {
      this.viewModel.applySnapshot(serialized);
    }
  }
}
