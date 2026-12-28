/**
 * VT/ANSI 终端仿真器（terminal emulator）：C0 控制字符、ESC 序列、CSI、OSC、DCS 忽略态，
 * 以及 SGR、光标、擦除、插入/删除、滚动区域、备用屏幕与状态查询。解析状态跨 feed 调用保留，
 * 允许一帧输出在网络分片处被切开；快照（serialized）直接喂给同一个 feed 即可重建屏幕。
 */

import { TerminalScreen } from './terminal-screen';
import { applyTerminalSgr } from './terminal-sgr';
import {
  TERMINAL_DEFAULT_STYLE,
  TerminalCell,
  TerminalModes,
  terminalCharWidth
} from './terminal-types';

export interface TerminalEmulatorOptions {
  cols?: number;
  rows?: number;
  scrollbackLimit?: number;
  onTitleChange?: (title: string) => void;
  onResponse?: (data: string) => void;
  onBell?: () => void;
}

interface CsiParameters {
  marker: string;
  raw: string;
  params: number[];
}

const STATE_GROUND = 0;
const STATE_ESCAPE = 1;
const STATE_CSI = 2;
const STATE_OSC = 3;
const STATE_OSC_ESCAPE = 4;
const STATE_STRING = 5;
const STATE_STRING_ESCAPE = 6;

function parseCsiParameters(buffer: string): CsiParameters {
  let marker = '';
  let raw = buffer;
  if (buffer.length > 0) {
    const first = buffer.charAt(0);
    if (first === '?' || first === '>' || first === '<' || first === '=') {
      marker = first;
      raw = buffer.substring(1);
    }
  }
  const params: number[] = [];
  if (raw.length === 0) {
    return { marker: marker, raw: raw, params: params };
  }
  const tokens = raw.split(';');
  for (let i = 0; i < tokens.length; i++) {
    const value = tokens[i].length === 0 ? 0 : parseInt(tokens[i], 10);
    params.push(Number.isFinite(value) ? value : 0);
  }
  return { marker: marker, raw: raw, params: params };
}

function paramOr(params: number[], index: number, fallback: number): number {
  if (index >= params.length) {
    return fallback;
  }
  const value = params[index];
  return value === 0 ? fallback : value;
}

export class TerminalEmulator {
  readonly screen: TerminalScreen;
  private readonly options: TerminalEmulatorOptions;
  private state: number = STATE_GROUND;
  private csiBuffer: string = '';
  private csiIntermediates: string = '';
  private escIntermediates: string = '';
  private oscBuffer: string = '';
  private title: string = '';

  constructor(options?: TerminalEmulatorOptions) {
    this.options = options !== undefined ? options : {};
    const cols = this.options.cols !== undefined ? this.options.cols : 80;
    const rows = this.options.rows !== undefined ? this.options.rows : 24;
    const limit = this.options.scrollbackLimit !== undefined ? this.options.scrollbackLimit : 1000;
    this.screen = new TerminalScreen(cols, rows, limit);
  }

  getCols(): number {
    return this.screen.cols;
  }

  getRows(): number {
    return this.screen.rows;
  }

  getTitle(): string {
    return this.title;
  }

  getModes(): TerminalModes {
    return this.screen.modes;
  }

  /** RIS 等价重置：清屏、清模式、清标题并复位解析状态。 */
  reset(): void {
    this.screen.reset();
    this.state = STATE_GROUND;
    this.csiBuffer = '';
    this.csiIntermediates = '';
    this.escIntermediates = '';
    this.oscBuffer = '';
    if (this.title.length > 0) {
      this.title = '';
      this.notifyTitle();
    }
  }

  resize(cols: number, rows: number): void {
    this.screen.resize(cols, rows);
  }

  feed(data: string): void {
    let index = 0;
    while (index < data.length) {
      const unit = data.charCodeAt(index);
      let codePoint = unit;
      let char = data.charAt(index);
      if (unit >= 0xd800 && unit <= 0xdbff && index + 1 < data.length) {
        const low = data.charCodeAt(index + 1);
        if (low >= 0xdc00 && low <= 0xdfff) {
          codePoint = (unit - 0xd800) * 0x400 + (low - 0xdc00) + 0x10000;
          char = String.fromCodePoint(codePoint);
          index += 1;
        }
      }
      this.consume(codePoint, char);
      index += 1;
    }
  }

  private consume(codePoint: number, char: string): void {
    if (this.state === STATE_GROUND) {
      if (codePoint === 0x1b) {
        this.state = STATE_ESCAPE;
        this.escIntermediates = '';
      } else if (codePoint < 0x20) {
        this.executeControl(codePoint);
      } else if (codePoint !== 0x7f) {
        const width = terminalCharWidth(codePoint);
        this.screen.putChar(char, width, this.screen.currentStyle);
      }
      return;
    }
    if (this.state === STATE_ESCAPE) {
      this.consumeEscape(codePoint, char);
      return;
    }
    if (this.state === STATE_CSI) {
      this.consumeCsi(codePoint, char);
      return;
    }
    if (this.state === STATE_OSC) {
      if (codePoint === 0x07) {
        this.handleOsc();
        this.state = STATE_GROUND;
      } else if (codePoint === 0x1b) {
        this.state = STATE_OSC_ESCAPE;
      } else if (codePoint >= 0x20) {
        this.oscBuffer += char;
      }
      return;
    }
    if (this.state === STATE_OSC_ESCAPE) {
      if (codePoint === 0x5c) {
        this.handleOsc();
        this.state = STATE_GROUND;
      } else if (codePoint !== 0x1b) {
        this.state = STATE_OSC;
      }
      return;
    }
    if (this.state === STATE_STRING) {
      if (codePoint === 0x1b) {
        this.state = STATE_STRING_ESCAPE;
      } else if (codePoint === 0x07) {
        this.state = STATE_GROUND;
      }
      return;
    }
    if (this.state === STATE_STRING_ESCAPE) {
      if (codePoint === 0x5c) {
        this.state = STATE_GROUND;
      } else if (codePoint !== 0x1b) {
        this.state = STATE_STRING;
      }
    }
  }

  private consumeEscape(codePoint: number, char: string): void {
    if (codePoint === 0x1b) {
      this.escIntermediates = '';
      return;
    }
    if (codePoint === 0x5b) {
      this.state = STATE_CSI;
      this.csiBuffer = '';
      this.csiIntermediates = '';
      return;
    }
    if (codePoint === 0x5d) {
      this.state = STATE_OSC;
      this.oscBuffer = '';
      return;
    }
    if (codePoint === 0x50 || codePoint === 0x5f || codePoint === 0x5e || codePoint === 0x58) {
      // DCS / APC / PM / SOS 一律忽略到 ST。
      this.state = STATE_STRING;
      return;
    }
    if (codePoint >= 0x20 && codePoint <= 0x2f) {
      this.escIntermediates += char;
      return;
    }
    if (codePoint < 0x20) {
      this.executeControl(codePoint);
      return;
    }
    const intermediates = this.escIntermediates;
    this.state = STATE_GROUND;
    this.escIntermediates = '';
    this.dispatchEscape(char, intermediates);
  }

  private consumeCsi(codePoint: number, char: string): void {
    if (codePoint === 0x1b) {
      this.state = STATE_ESCAPE;
      this.escIntermediates = '';
      return;
    }
    if (codePoint === 0x18 || codePoint === 0x1a) {
      this.state = STATE_GROUND;
      return;
    }
    if (codePoint < 0x20) {
      this.executeControl(codePoint);
      return;
    }
    if (codePoint >= 0x20 && codePoint <= 0x2f) {
      this.csiIntermediates += char;
      return;
    }
    if (codePoint >= 0x30 && codePoint <= 0x3f) {
      this.csiBuffer += char;
      return;
    }
    if (codePoint >= 0x40 && codePoint <= 0x7e) {
      const intermediates = this.csiIntermediates;
      const buffer = this.csiBuffer;
      this.state = STATE_GROUND;
      this.csiIntermediates = '';
      this.csiBuffer = '';
      this.dispatchCsi(char, buffer, intermediates);
    }
  }

  private executeControl(codePoint: number): void {
    if (codePoint === 0x07) {
      if (this.options.onBell !== undefined) {
        this.options.onBell();
      }
    } else if (codePoint === 0x08) {
      this.screen.backspace();
    } else if (codePoint === 0x09) {
      this.screen.tab();
    } else if (codePoint === 0x0a || codePoint === 0x0b || codePoint === 0x0c) {
      if (this.screen.modes.newlineMode) {
        this.screen.carriageReturn();
      }
      this.screen.lineFeed();
    } else if (codePoint === 0x0d) {
      this.screen.carriageReturn();
    }
  }

  private dispatchEscape(finalChar: string, intermediates: string): void {
    if (intermediates === '#') {
      if (finalChar === '8') {
        this.fillAlignmentPattern();
      }
      return;
    }
    if (intermediates.length > 0) {
      return;
    }
    if (finalChar === '7') {
      this.screen.saveCursor();
    } else if (finalChar === '8') {
      this.screen.restoreCursor();
    } else if (finalChar === 'D') {
      this.screen.lineFeed();
    } else if (finalChar === 'E') {
      this.screen.carriageReturn();
      this.screen.lineFeed();
    } else if (finalChar === 'H') {
      this.screen.setTabStop();
    } else if (finalChar === 'M') {
      this.screen.reverseIndex();
    } else if (finalChar === 'c') {
      this.reset();
    } else if (finalChar === '=') {
      this.screen.modes.applicationKeypad = true;
    } else if (finalChar === '>') {
      this.screen.modes.applicationKeypad = false;
    }
  }

  private fillAlignmentPattern(): void {
    const lines = this.screen.getActiveLines();
    for (let r = 0; r < this.screen.rows; r++) {
      const line = lines[r];
      for (let c = 0; c < this.screen.cols; c++) {
        line.cells[c] = new TerminalCell('E', TERMINAL_DEFAULT_STYLE, 1);
      }
    }
    this.screen.cursorRow = 0;
    this.screen.cursorCol = 0;
    this.screen.pendingWrap = false;
    this.screen.scrollTop = 0;
    this.screen.scrollBottom = this.screen.rows - 1;
  }

  private dispatchCsi(finalChar: string, buffer: string, intermediates: string): void {
    if (intermediates.length > 0) {
      if (finalChar === 'p' && intermediates === '!') {
        this.softReset();
      }
      return;
    }
    const parsed = parseCsiParameters(buffer);
    const params = parsed.params;
    const marker = parsed.marker;
    if (marker === '?') {
      if (finalChar === 'h') {
        this.handlePrivateModes(params, true);
      } else if (finalChar === 'l') {
        this.handlePrivateModes(params, false);
      }
      return;
    }
    if (marker.length > 0) {
      if (marker === '>' && finalChar === 'c') {
        this.emitResponse('\x1b[>0;10;1c');
      }
      return;
    }
    if (finalChar === 'm') {
      this.screen.currentStyle = applyTerminalSgr(this.screen.currentStyle, parsed.raw);
    } else if (finalChar === 'A') {
      this.screen.moveCursor(-paramOr(params, 0, 1), 0);
    } else if (finalChar === 'B') {
      this.screen.moveCursor(paramOr(params, 0, 1), 0);
    } else if (finalChar === 'C') {
      this.screen.moveCursor(0, paramOr(params, 0, 1));
    } else if (finalChar === 'D') {
      this.screen.moveCursor(0, -paramOr(params, 0, 1));
    } else if (finalChar === 'E') {
      this.screen.moveCursor(paramOr(params, 0, 1), 0);
      this.screen.carriageReturn();
    } else if (finalChar === 'F') {
      this.screen.moveCursor(-paramOr(params, 0, 1), 0);
      this.screen.carriageReturn();
    } else if (finalChar === 'G' || finalChar === '`') {
      this.screen.setCursorCol(paramOr(params, 0, 1));
    } else if (finalChar === 'd') {
      this.screen.setCursorRow(paramOr(params, 0, 1));
    } else if (finalChar === 'H' || finalChar === 'f') {
      this.screen.setCursorPosition(paramOr(params, 0, 1), paramOr(params, 1, 1));
    } else if (finalChar === 'J') {
      this.screen.eraseInDisplay(paramOr(params, 0, 0));
    } else if (finalChar === 'K') {
      this.screen.eraseInLine(paramOr(params, 0, 0));
    } else if (finalChar === 'L') {
      this.screen.insertLines(paramOr(params, 0, 1));
    } else if (finalChar === 'M') {
      this.screen.deleteLines(paramOr(params, 0, 1));
    } else if (finalChar === 'P') {
      this.screen.deleteChars(paramOr(params, 0, 1));
    } else if (finalChar === '@') {
      this.screen.insertChars(paramOr(params, 0, 1));
    } else if (finalChar === 'X') {
      this.screen.eraseChars(paramOr(params, 0, 1));
    } else if (finalChar === 'S') {
      this.screen.scrollUp(paramOr(params, 0, 1));
    } else if (finalChar === 'T') {
      this.screen.scrollDown(paramOr(params, 0, 1));
    } else if (finalChar === 'g') {
      this.screen.clearTabStops(paramOr(params, 0, 0));
    } else if (finalChar === 'r') {
      this.screen.setScrollRegion(paramOr(params, 0, 1), paramOr(params, 1, this.screen.rows));
    } else if (finalChar === 's') {
      this.screen.saveCursor();
    } else if (finalChar === 'u') {
      this.screen.restoreCursor();
    } else if (finalChar === 'h' || finalChar === 'l') {
      this.handleStandardModes(params, finalChar === 'h');
    } else if (finalChar === 'c') {
      if (params.length === 0 || params[0] === 0) {
        this.emitResponse('\x1b[?1;2c');
      }
    } else if (finalChar === 'n') {
      this.handleDeviceStatusReport(params);
    }
  }

  private handleDeviceStatusReport(params: number[]): void {
    const code = params.length > 0 ? params[0] : 0;
    if (code === 5) {
      this.emitResponse('\x1b[0n');
    } else if (code === 6) {
      let row = this.screen.cursorRow + 1;
      if (this.screen.modes.originMode) {
        row = this.screen.cursorRow - this.screen.scrollTop + 1;
      }
      const col = this.screen.cursorCol + 1;
      this.emitResponse('\x1b[' + row.toString() + ';' + col.toString() + 'R');
    }
  }

  private handleStandardModes(params: number[], enabled: boolean): void {
    for (let i = 0; i < params.length; i++) {
      const mode = params[i];
      if (mode === 4) {
        this.screen.modes.insertMode = enabled;
      } else if (mode === 20) {
        this.screen.modes.newlineMode = enabled;
      }
    }
  }

  private handlePrivateModes(params: number[], enabled: boolean): void {
    for (let i = 0; i < params.length; i++) {
      const mode = params[i];
      if (mode === 1) {
        this.screen.modes.appCursorKeys = enabled;
      } else if (mode === 6) {
        this.screen.modes.originMode = enabled;
        if (enabled) {
          this.screen.setCursorPosition(1, 1);
        }
      } else if (mode === 7) {
        this.screen.modes.autoWrap = enabled;
      } else if (mode === 25) {
        this.screen.modes.cursorVisible = enabled;
      } else if (mode === 47) {
        if (enabled) {
          this.screen.enterAlternateScreen(false, false);
        } else {
          this.screen.exitAlternateScreen(false, false);
        }
      } else if (mode === 1047) {
        if (enabled) {
          this.screen.enterAlternateScreen(true, false);
        } else {
          this.screen.exitAlternateScreen(true, false);
        }
      } else if (mode === 1048) {
        if (enabled) {
          this.screen.saveCursor();
        } else {
          this.screen.restoreCursor();
        }
      } else if (mode === 1049) {
        if (enabled) {
          this.screen.enterAlternateScreen(true, true);
        } else {
          this.screen.exitAlternateScreen(false, true);
        }
      } else if (mode === 1000) {
        this.screen.modes.mouseTracking = enabled ? 2 : 0;
      } else if (mode === 1002) {
        this.screen.modes.mouseTracking = enabled ? 3 : 0;
      } else if (mode === 1003) {
        this.screen.modes.mouseTracking = enabled ? 4 : 0;
      } else if (mode === 1006) {
        this.screen.modes.mouseSgr = enabled;
      } else if (mode === 2004) {
        this.screen.modes.bracketedPaste = enabled;
      }
    }
  }

  private handleOsc(): void {
    const buffer = this.oscBuffer;
    this.oscBuffer = '';
    const separator = buffer.indexOf(';');
    if (separator < 0) {
      return;
    }
    const command = buffer.substring(0, separator);
    if (command === '0' || command === '1' || command === '2') {
      this.title = buffer.substring(separator + 1);
      this.notifyTitle();
    }
  }

  private notifyTitle(): void {
    if (this.options.onTitleChange !== undefined) {
      this.options.onTitleChange(this.title);
    }
  }

  private emitResponse(data: string): void {
    if (this.options.onResponse !== undefined) {
      this.options.onResponse(data);
    }
  }

  private softReset(): void {
    const modes = this.screen.modes;
    const keepAlt = modes.alternateScreen;
    modes.reset();
    modes.alternateScreen = keepAlt;
    this.screen.currentStyle = TERMINAL_DEFAULT_STYLE;
    this.screen.cursorRow = 0;
    this.screen.cursorCol = 0;
    this.screen.pendingWrap = false;
    this.screen.scrollTop = 0;
    this.screen.scrollBottom = this.screen.rows - 1;
  }
}
