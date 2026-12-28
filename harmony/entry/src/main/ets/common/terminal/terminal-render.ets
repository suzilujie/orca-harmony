/**
 * 终端行渲染分组（terminal render runs）：把一行的单元格按最终样式合并成连续文本段，
 * 供 ArkUI 用 Text 片段渲染；颜色解析、反显、光标块反色与宽字符占位跳过都在这里完成。
 */

import {
  STYLE_FLAG_BOLD,
  STYLE_FLAG_ITALIC,
  STYLE_FLAG_INVERSE,
  STYLE_FLAG_STRIKETHROUGH,
  STYLE_FLAG_UNDERLINE,
  TerminalLine,
  TerminalStyle,
  terminalColorToHex
} from './emulator/terminal-types';

export interface TerminalRenderTheme {
  fg: string;
  bg: string;
  cursorFg: string;
  cursorBg: string;
}

export const DEFAULT_TERMINAL_RENDER_THEME: TerminalRenderTheme = {
  fg: '#d4d4d4',
  bg: '#15181c',
  cursorFg: '#15181c',
  cursorBg: '#e6edf3'
};

export interface TerminalRun {
  text: string;
  fg: string;
  bg: string;
  bold: boolean;
  italic: boolean;
  underline: boolean;
  strikethrough: boolean;
}

export interface TerminalRenderedRow {
  key: string;
  index: number;
  runs: TerminalRun[];
}

function resolveFg(style: TerminalStyle, theme: TerminalRenderTheme): string {
  return terminalColorToHex(style.fg, theme.fg);
}

function resolveBg(style: TerminalStyle, theme: TerminalRenderTheme): string {
  return terminalColorToHex(style.bg, theme.bg);
}

/** 把单元格样式解析成最终前景/背景色，处理反显与光标块反色。 */
export function resolveTerminalRunColors(style: TerminalStyle, isCursor: boolean,
  theme: TerminalRenderTheme): TerminalRun {
  let fg = resolveFg(style, theme);
  let bg = resolveBg(style, theme);
  if (style.hasFlag(STYLE_FLAG_INVERSE)) {
    const swap = fg;
    fg = bg;
    bg = swap;
  }
  if (isCursor) {
    fg = theme.cursorFg;
    bg = theme.cursorBg;
  }
  const run: TerminalRun = {
    text: '',
    fg: fg,
    bg: bg,
    bold: style.hasFlag(STYLE_FLAG_BOLD),
    italic: style.hasFlag(STYLE_FLAG_ITALIC),
    underline: style.hasFlag(STYLE_FLAG_UNDERLINE),
    strikethrough: style.hasFlag(STYLE_FLAG_STRIKETHROUGH)
  };
  return run;
}

function sameRunStyle(a: TerminalRun, b: TerminalRun): boolean {
  return a.fg === b.fg && a.bg === b.bg && a.bold === b.bold && a.italic === b.italic &&
    a.underline === b.underline && a.strikethrough === b.strikethrough;
}

/**
 * 生成一行文本段；cursorCol 为 -1 表示该行不画光标。宽字符占位格（width=0）跳过，
 * 组合符已并入前一格 char。尾部空白格保留，保证行背景和行尾光标可见。
 */
export function buildTerminalLineRuns(line: TerminalLine, cursorCol: number, cursorVisible: boolean,
  theme: TerminalRenderTheme): TerminalRun[] {
  const runs: TerminalRun[] = [];
  let current: TerminalRun | null = null;
  for (let c = 0; c < line.cells.length; c++) {
    const cell = line.cells[c];
    if (cell.width === 0) {
      continue;
    }
    const isCursor = cursorVisible && cursorCol >= 0 && c === cursorCol;
    const styled = resolveTerminalRunColors(cell.style, isCursor, theme);
    if (current !== null && sameRunStyle(current, styled)) {
      current.text += cell.char;
    } else {
      current = styled;
      current.text = cell.char;
      runs.push(current);
    }
  }
  return runs;
}
