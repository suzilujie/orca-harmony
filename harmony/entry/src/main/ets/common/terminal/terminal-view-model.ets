/**
 * 终端视图模型（terminal view model）：把仿真器、滚动回看视口、渲染行切片与输入编码串起来，
 * 页面只负责把可见行画出来并把按键/文本交给这里。滚动偏移以“距底部行数”计量，0 表示跟随底部；
 * 用户上翻后新输出到来时保持当前可见内容（偏移同步增大），快照恢复时回到最底。
 */

import { TerminalEmulator, TerminalEmulatorOptions } from './emulator/terminal-emulator';
import {
  DEFAULT_TERMINAL_INPUT_MODES,
  TerminalInputModes,
  encodeControlKey,
  encodeTerminalPaste,
  encodeTerminalSpecialKey,
  encodeTerminalSubmit,
  encodeTerminalText,
  formatTerminalInputPreview,
  inputModesFrom
} from './terminal-input';
import {
  DEFAULT_TERMINAL_RENDER_THEME,
  TerminalRenderedRow,
  TerminalRenderTheme,
  buildTerminalLineRuns
} from './terminal-render';

export interface TerminalViewModelOptions {
  cols?: number;
  rows?: number;
  scrollbackLimit?: number;
  viewportRows?: number;
  theme?: TerminalRenderTheme;
  inputSink?: (data: string) => void;
}

export type TerminalInputSink = (data: string) => void;

const EMPTY_VIEW_MODEL_OPTIONS: TerminalViewModelOptions = {};

export class TerminalViewModel {
  readonly emulator: TerminalEmulator;
  private readonly theme: TerminalRenderTheme;
  private viewportRows: number;
  private scrollOffset: number = 0;
  private inputSink: TerminalInputSink | null = null;
  private renderListener: (() => void) | null = null;
  private renderVersion: number = 0;
  private lastInput: string = '';
  private inputEventCount: number = 0;

  constructor(options?: TerminalViewModelOptions) {
    const opts: TerminalViewModelOptions = options !== undefined ? options : EMPTY_VIEW_MODEL_OPTIONS;
    this.theme = opts.theme !== undefined ? opts.theme : DEFAULT_TERMINAL_RENDER_THEME;
    this.viewportRows = Math.max(1, opts.viewportRows !== undefined ? opts.viewportRows : 24);
    this.inputSink = opts.inputSink !== undefined ? opts.inputSink : null;
    const emulatorOptions: TerminalEmulatorOptions = {};
    if (opts.cols !== undefined) {
      emulatorOptions.cols = opts.cols;
    }
    if (opts.rows !== undefined) {
      emulatorOptions.rows = opts.rows;
    }
    if (opts.scrollbackLimit !== undefined) {
      emulatorOptions.scrollbackLimit = opts.scrollbackLimit;
    }
    this.emulator = new TerminalEmulator(emulatorOptions);
  }

  setRenderListener(listener: (() => void) | null): void {
    this.renderListener = listener;
  }

  setInputSink(sink: TerminalInputSink | null): void {
    this.inputSink = sink;
  }

  getLastInput(): string {
    return this.lastInput;
  }

  getLastInputPreview(): string {
    return this.lastInput.length > 0 ? formatTerminalInputPreview(this.lastInput) : '';
  }

  getInputEventCount(): number {
    return this.inputEventCount;
  }

  getTitle(): string {
    const title = this.emulator.getTitle();
    return title.length > 0 ? title : '终端';
  }

  getCols(): number {
    return this.emulator.getCols();
  }

  getRows(): number {
    return this.emulator.getRows();
  }

  setViewportRows(rows: number): void {
    const next = Math.max(1, Math.floor(rows));
    if (next === this.viewportRows) {
      return;
    }
    this.viewportRows = next;
    this.clampScrollOffset();
    this.notify();
  }

  /** 追加来自主机的终端输出（ANSI/VT 文本）。 */
  feed(data: string): void {
    if (data.length === 0) {
      return;
    }
    const before = this.followAnchorEnd(this.emulator.screen.getViewportLineCount());
    this.emulator.feed(data);
    const after = this.followAnchorEnd(this.emulator.screen.getViewportLineCount());
    if (this.scrollOffset > 0 && after > before) {
      this.scrollOffset += after - before;
    }
    this.clampScrollOffset();
    this.notify();
  }

  /** 新快照：重置屏幕、喂入 xterm 风格的序列化文本（serialized snapshot），回到最底。 */
  applySnapshot(serialized: string, cols?: number, rows?: number): void {
    if (cols !== undefined && rows !== undefined) {
      this.emulator.resize(cols, rows);
    }
    this.emulator.reset();
    this.emulator.feed(serialized);
    this.scrollOffset = 0;
    this.notify();
  }

  resize(cols: number, rows: number): void {
    this.emulator.resize(cols, rows);
    this.clampScrollOffset();
    this.notify();
  }

  scrollBy(deltaFromBottom: number): void {
    this.scrollOffset += deltaFromBottom;
    this.clampScrollOffset();
    this.notify();
  }

  scrollToBottom(): void {
    if (this.scrollOffset === 0) {
      return;
    }
    this.scrollOffset = 0;
    this.notify();
  }

  isAtBottom(): boolean {
    return this.scrollOffset === 0;
  }

  getScrollOffset(): number {
    return this.scrollOffset;
  }

  getMaxScrollOffset(): number {
    const screen = this.emulator.screen;
    const total = screen.getViewportLineCount();
    const count = Math.min(this.viewportRows, total);
    return Math.max(0, this.followAnchorEnd(total) - count);
  }

  getViewportRows(): number {
    return this.viewportRows;
  }

  /** 当前视口可见的渲染行（最多 viewportRows 行），key 随刷新版本变化。 */
  getVisibleRows(): TerminalRenderedRow[] {
    const screen = this.emulator.screen;
    const total = screen.getViewportLineCount();
    const count = Math.min(this.viewportRows, total);
    // 跟随底部时锚点取“光标所在行 + 1”，屏幕尚未写满时从顶部显示内容，而不是空白的最后几行。
    const anchor = this.followAnchorEnd(total);
    const offset = Math.max(0, Math.min(this.scrollOffset, Math.max(0, anchor - count)));
    const end = Math.max(count, anchor - offset);
    const start = Math.max(0, end - count);
    const cursorIndex = screen.getCursorViewportIndex();
    const cursorVisible = screen.isCursorVisible();
    const version = this.renderVersion;
    const rows: TerminalRenderedRow[] = [];
    for (let i = start; i < end; i++) {
      const line = screen.getViewportLine(i);
      const isCursorLine = cursorVisible && i === cursorIndex;
      const runs = buildTerminalLineRuns(line, isCursorLine ? screen.cursorCol : -1, isCursorLine, this.theme);
      const row: TerminalRenderedRow = {
        key: version.toString() + '-' + i.toString(),
        index: i,
        runs: runs
      };
      rows.push(row);
    }
    return rows;
  }

  getTheme(): TerminalRenderTheme {
    return this.theme;
  }

  // ---- 输入 ----

  sendRawInput(data: string): void {
    if (data.length === 0) {
      return;
    }
    this.lastInput = data;
    this.inputEventCount += 1;
    if (this.inputSink !== null) {
      this.inputSink(data);
    }
    this.notify();
  }

  sendSpecialKey(key: string): void {
    const modes: TerminalInputModes = inputModesFrom(this.emulator.getModes());
    this.sendRawInput(encodeTerminalSpecialKey(key, modes));
  }

  sendControlKey(key: string): void {
    this.sendRawInput(encodeControlKey(key));
  }

  sendText(text: string): void {
    this.sendRawInput(encodeTerminalText(text));
  }

  sendSubmit(text: string): void {
    this.sendRawInput(encodeTerminalSubmit(text));
  }

  sendPaste(text: string): void {
    const modes = inputModesFrom(this.emulator.getModes());
    this.sendRawInput(encodeTerminalPaste(text, modes.bracketedPaste));
  }

  /** 跟随底部时的窗口末尾行（不含）：屏幕未写满窗口取视口高度，否则跟随光标所在行。 */
  private followAnchorEnd(total: number): number {
    const count = Math.min(this.viewportRows, total);
    const cursorIndex = this.emulator.screen.getCursorViewportIndex();
    return Math.min(total, Math.max(count, cursorIndex + 1));
  }

  private clampScrollOffset(): void {
    const max = this.getMaxScrollOffset();
    this.scrollOffset = Math.max(0, Math.min(max, Math.floor(this.scrollOffset)));
  }

  private notify(): void {
    this.renderVersion += 1;
    if (this.renderListener !== null) {
      this.renderListener();
    }
  }
}
