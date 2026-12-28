/**
 * 终端仿真基础类型（terminal types）：单元格、样式、颜色、模式开关与字符宽度。
 * 颜色编码：-1 默认色；0..255 为 256 色索引（0..15 基础/高亮，16..231 立方体，232..255 灰阶）；
 * 0x1000000 | (r<<16|g<<8|b) 为真彩。样式对象不可变，修改 SGR 时新建对象，单元格只持有引用。
 */

export const TERMINAL_COLOR_DEFAULT: number = -1;
export const TERMINAL_RGB_FLAG: number = 0x1000000;

export const STYLE_FLAG_BOLD: number = 1;
export const STYLE_FLAG_DIM: number = 2;
export const STYLE_FLAG_ITALIC: number = 4;
export const STYLE_FLAG_UNDERLINE: number = 8;
export const STYLE_FLAG_INVERSE: number = 16;
export const STYLE_FLAG_STRIKETHROUGH: number = 32;

export function terminalRgbColor(r: number, g: number, b: number): number {
  return TERMINAL_RGB_FLAG | ((r & 0xff) << 16) | ((g & 0xff) << 8) | (b & 0xff);
}

export class TerminalStyle {
  readonly fg: number;
  readonly bg: number;
  readonly flags: number;

  constructor(fg: number, bg: number, flags: number) {
    this.fg = fg;
    this.bg = bg;
    this.flags = flags;
  }

  hasFlag(flag: number): boolean {
    return (this.flags & flag) !== 0;
  }

  withFg(fg: number): TerminalStyle {
    return new TerminalStyle(fg, this.bg, this.flags);
  }

  withBg(bg: number): TerminalStyle {
    return new TerminalStyle(this.fg, bg, this.flags);
  }

  withFlags(flags: number): TerminalStyle {
    return new TerminalStyle(this.fg, this.bg, flags);
  }
}

export const TERMINAL_DEFAULT_STYLE: TerminalStyle = new TerminalStyle(
  TERMINAL_COLOR_DEFAULT, TERMINAL_COLOR_DEFAULT, 0
);

export function sameTerminalStyle(a: TerminalStyle, b: TerminalStyle): boolean {
  return a.fg === b.fg && a.bg === b.bg && a.flags === b.flags;
}

const ANSI_16_HEX: string[] = [
  '#000000', '#cd0000', '#00cd00', '#cdcd00', '#0000ee', '#cd00cd', '#00cdcd', '#e5e5e5',
  '#7f7f7f', '#ff0000', '#00ff00', '#ffff00', '#5c5cff', '#ff00ff', '#00ffff', '#ffffff'
];

const CUBE_LEVELS: number[] = [0, 95, 135, 175, 215, 255];

function byteToHex(value: number): string {
  const hex = Math.max(0, Math.min(255, Math.floor(value))).toString(16);
  return hex.length === 1 ? '0' + hex : hex;
}

/** 把内部颜色编码转成 ArkUI 可用的 #rrggbb；默认色用调用方给的 fallback。 */
export function terminalColorToHex(color: number, fallback: string): string {
  if (color < 0) {
    return fallback;
  }
  if ((color & TERMINAL_RGB_FLAG) !== 0) {
    const rgb = color & 0xffffff;
    return '#' + byteToHex((rgb >> 16) & 0xff) + byteToHex((rgb >> 8) & 0xff) + byteToHex(rgb & 0xff);
  }
  if (color < 16) {
    return ANSI_16_HEX[color];
  }
  if (color < 232) {
    const cube = color - 16;
    const r = CUBE_LEVELS[Math.floor(cube / 36)];
    const g = CUBE_LEVELS[Math.floor((cube % 36) / 6)];
    const b = CUBE_LEVELS[cube % 6];
    return '#' + byteToHex(r) + byteToHex(g) + byteToHex(b);
  }
  const gray = 8 + (Math.min(255, color) - 232) * 10;
  const hex = byteToHex(gray);
  return '#' + hex + hex + hex;
}

/** 一个字符单元格；宽字符 width=2，其右侧占位格 width=0（char 为空串）。 */
export class TerminalCell {
  char: string;
  style: TerminalStyle;
  width: number;

  constructor(char: string, style: TerminalStyle, width: number) {
    this.char = char;
    this.style = style;
    this.width = width;
  }

  static blank(style: TerminalStyle): TerminalCell {
    return new TerminalCell(' ', style, 1);
  }

  static continuation(style: TerminalStyle): TerminalCell {
    return new TerminalCell('', style, 0);
  }

  isWideLead(): boolean {
    return this.width === 2;
  }

  isContinuation(): boolean {
    return this.width === 0;
  }
}

export class TerminalLine {
  cells: TerminalCell[];
  /** 该行因自动换行延续到下一行（滚动回看可用来做重排，当前仅记录）。 */
  wrapped: boolean;

  constructor(cols: number, style: TerminalStyle) {
    this.cells = [];
    this.wrapped = false;
    for (let i = 0; i < cols; i++) {
      this.cells.push(TerminalCell.blank(style));
    }
  }
}

export class TerminalModes {
  autoWrap: boolean = true;
  originMode: boolean = false;
  insertMode: boolean = false;
  newlineMode: boolean = false;
  appCursorKeys: boolean = false;
  applicationKeypad: boolean = false;
  bracketedPaste: boolean = false;
  cursorVisible: boolean = true;
  /** 0 关；1 X10；2 VT200；3 button-event；4 any-event。 */
  mouseTracking: number = 0;
  mouseSgr: boolean = false;
  alternateScreen: boolean = false;

  reset(): void {
    this.autoWrap = true;
    this.originMode = false;
    this.insertMode = false;
    this.newlineMode = false;
    this.appCursorKeys = false;
    this.applicationKeypad = false;
    this.bracketedPaste = false;
    this.cursorVisible = true;
    this.mouseTracking = 0;
    this.mouseSgr = false;
    this.alternateScreen = false;
  }
}

export class SavedTerminalCursor {
  row: number = 0;
  col: number = 0;
  style: TerminalStyle = TERMINAL_DEFAULT_STYLE;
  autoWrap: boolean = true;
  originMode: boolean = false;

  copy(row: number, col: number, style: TerminalStyle, autoWrap: boolean, originMode: boolean): void {
    this.row = row;
    this.col = col;
    this.style = style;
    this.autoWrap = autoWrap;
    this.originMode = originMode;
  }
}

// East Asian Wide / Fullwidth 与常见 emoji 区段；0 表示组合符等零宽字符。
function isWideCodePoint(cp: number): boolean {
  return (cp >= 0x1100 && cp <= 0x115f) ||
    cp === 0x2329 || cp === 0x232a ||
    (cp >= 0x2e80 && cp <= 0x303e) ||
    (cp >= 0x3041 && cp <= 0x33ff) ||
    (cp >= 0x3400 && cp <= 0x4dbf) ||
    (cp >= 0x4e00 && cp <= 0x9fff) ||
    (cp >= 0xa000 && cp <= 0xa4cf) ||
    (cp >= 0xac00 && cp <= 0xd7a3) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe30 && cp <= 0xfe4f) ||
    (cp >= 0xff00 && cp <= 0xff60) ||
    (cp >= 0xffe0 && cp <= 0xffe6) ||
    (cp >= 0x1f300 && cp <= 0x1faff) ||
    (cp >= 0x20000 && cp <= 0x3fffd);
}

function isCombiningCodePoint(cp: number): boolean {
  return (cp >= 0x0300 && cp <= 0x036f) ||
    (cp >= 0x1ab0 && cp <= 0x1aff) ||
    (cp >= 0x1dc0 && cp <= 0x1dff) ||
    (cp >= 0x20d0 && cp <= 0x20ff) ||
    (cp >= 0xfe20 && cp <= 0xfe2f) ||
    cp === 0x200b || cp === 0x200c || cp === 0x200d || cp === 0xfeff;
}

export function terminalCharWidth(codePoint: number): number {
  if (codePoint < 0x20 || (codePoint >= 0x7f && codePoint < 0xa0)) {
    return 0;
  }
  if (isCombiningCodePoint(codePoint)) {
    return 0;
  }
  if (isWideCodePoint(codePoint)) {
    return 2;
  }
  return 1;
}
