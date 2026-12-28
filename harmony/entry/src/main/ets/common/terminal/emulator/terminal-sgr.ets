/**
 * SGR（Select Graphic Rendition）解析：把 CSI ... m 的参数串应用到当前样式。
 * 支持标准 16 色、256 色、24 位真彩、粗体/暗淡/斜体/下划线/反显/删除线，
 * 以及分号形式（38;5;n / 38;2;r;g;b）和冒号形式（38:5:n / 38:2::r:g:b）扩展色。
 */

import {
  STYLE_FLAG_BOLD,
  STYLE_FLAG_DIM,
  STYLE_FLAG_INVERSE,
  STYLE_FLAG_ITALIC,
  STYLE_FLAG_STRIKETHROUGH,
  STYLE_FLAG_UNDERLINE,
  TERMINAL_COLOR_DEFAULT,
  TERMINAL_DEFAULT_STYLE,
  TerminalStyle,
  terminalRgbColor
} from './terminal-types';

interface ExtendedColorResult {
  color: number;
  consumed: number;
}

function applySimpleCode(code: number, fgHolder: number[], bgHolder: number[], flagsHolder: number[]): void {
  if (code === 0) {
    fgHolder[0] = TERMINAL_COLOR_DEFAULT;
    bgHolder[0] = TERMINAL_COLOR_DEFAULT;
    flagsHolder[0] = 0;
  } else if (code === 1) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_BOLD;
  } else if (code === 2) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_DIM;
  } else if (code === 3) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_ITALIC;
  } else if (code === 4) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_UNDERLINE;
  } else if (code === 7) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_INVERSE;
  } else if (code === 9) {
    flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_STRIKETHROUGH;
  } else if (code === 21) {
    flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_BOLD;
  } else if (code === 22) {
    flagsHolder[0] = flagsHolder[0] & ~(STYLE_FLAG_BOLD | STYLE_FLAG_DIM);
  } else if (code === 23) {
    flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_ITALIC;
  } else if (code === 24) {
    flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_UNDERLINE;
  } else if (code === 27) {
    flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_INVERSE;
  } else if (code === 29) {
    flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_STRIKETHROUGH;
  } else if (code >= 30 && code <= 37) {
    fgHolder[0] = code - 30;
  } else if (code === 39) {
    fgHolder[0] = TERMINAL_COLOR_DEFAULT;
  } else if (code >= 40 && code <= 47) {
    bgHolder[0] = code - 40;
  } else if (code === 49) {
    bgHolder[0] = TERMINAL_COLOR_DEFAULT;
  } else if (code >= 90 && code <= 97) {
    fgHolder[0] = 8 + (code - 90);
  } else if (code >= 100 && code <= 107) {
    bgHolder[0] = 8 + (code - 100);
  }
}

function clampByte(value: number): number {
  return Math.max(0, Math.min(255, Math.floor(value)));
}

function clampPaletteIndex(value: number): number {
  return Math.max(0, Math.min(255, Math.floor(value)));
}

/** 读取分号形式的扩展色：起点为 38/48/58 的位置，返回颜色与消耗的后续 token 数。 */
function readSemicolonExtended(tokens: string[], start: number): ExtendedColorResult | null {
  if (start + 1 >= tokens.length) {
    return null;
  }
  const mode = parseInt(tokens[start + 1], 10);
  if (mode === 5) {
    if (start + 2 >= tokens.length) {
      return null;
    }
    const index = parseInt(tokens[start + 2], 10);
    if (!Number.isFinite(index)) {
      return null;
    }
    return { color: clampPaletteIndex(index), consumed: 2 };
  }
  if (mode === 2) {
    if (start + 4 >= tokens.length) {
      return null;
    }
    const r = parseInt(tokens[start + 2], 10);
    const g = parseInt(tokens[start + 3], 10);
    const b = parseInt(tokens[start + 4], 10);
    if (!Number.isFinite(r) || !Number.isFinite(g) || !Number.isFinite(b)) {
      return null;
    }
    return { color: terminalRgbColor(clampByte(r), clampByte(g), clampByte(b)), consumed: 4 };
  }
  return null;
}

function parseColonToken(token: string, fgHolder: number[], bgHolder: number[], flagsHolder: number[]): void {
  const parts = token.split(':');
  const code = parseInt(parts[0], 10);
  if (!Number.isFinite(code)) {
    return;
  }
  if (code === 4 && parts.length >= 2) {
    const style = parseInt(parts[1], 10);
    if (style === 0) {
      flagsHolder[0] = flagsHolder[0] & ~STYLE_FLAG_UNDERLINE;
    } else {
      flagsHolder[0] = flagsHolder[0] | STYLE_FLAG_UNDERLINE;
    }
    return;
  }
  if ((code === 38 || code === 48 || code === 58) && parts.length >= 3) {
    const mode = parseInt(parts[1], 10);
    let color = -1;
    if (mode === 5) {
      const index = parseInt(parts[2], 10);
      if (Number.isFinite(index)) {
        color = clampPaletteIndex(index);
      }
    } else if (mode === 2) {
      // 38:2:colorspace:r:g:b 或 38:2:r:g:b
      const offset = parts.length >= 6 ? 3 : 2;
      if (parts.length >= offset + 3) {
        const r = parseInt(parts[offset], 10);
        const g = parseInt(parts[offset + 1], 10);
        const b = parseInt(parts[offset + 2], 10);
        if (Number.isFinite(r) && Number.isFinite(g) && Number.isFinite(b)) {
          color = terminalRgbColor(clampByte(r), clampByte(g), clampByte(b));
        }
      }
    }
    if (color >= 0) {
      if (code === 38) {
        fgHolder[0] = color;
      } else if (code === 48) {
        bgHolder[0] = color;
      }
    }
    return;
  }
  applySimpleCode(code, fgHolder, bgHolder, flagsHolder);
}

/** 用 CSI m 的参数串（不含 'CSI' 与 'm'）算出新样式。 */
export function applyTerminalSgr(current: TerminalStyle, paramString: string): TerminalStyle {
  if (paramString.length === 0) {
    return TERMINAL_DEFAULT_STYLE;
  }
  const tokens = paramString.split(';');
  const fgHolder: number[] = [current.fg];
  const bgHolder: number[] = [current.bg];
  const flagsHolder: number[] = [current.flags];
  let index = 0;
  while (index < tokens.length) {
    const token = tokens[index];
    if (token.indexOf(':') >= 0) {
      parseColonToken(token, fgHolder, bgHolder, flagsHolder);
      index += 1;
      continue;
    }
    const code = token.length === 0 ? 0 : parseInt(token, 10);
    if (!Number.isFinite(code)) {
      index += 1;
      continue;
    }
    if (code === 38 || code === 48 || code === 58) {
      const extended = readSemicolonExtended(tokens, index);
      if (extended !== null) {
        if (code === 38) {
          fgHolder[0] = extended.color;
        } else if (code === 48) {
          bgHolder[0] = extended.color;
        }
        index += extended.consumed + 1;
        continue;
      }
      index += 1;
      continue;
    }
    applySimpleCode(code, fgHolder, bgHolder, flagsHolder);
    index += 1;
  }
  return new TerminalStyle(fgHolder[0], bgHolder[0], flagsHolder[0]);
}
