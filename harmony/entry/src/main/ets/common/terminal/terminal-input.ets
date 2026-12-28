/**
 * 终端输入编码（terminal input encoding）：把输入框文本、特殊按键与粘贴内容编码成终端字节串。
 * 方向键/Home/End 受 DECCKM（appCursorKeys）影响；粘贴受 bracketed paste（?2004）影响。
 * 编码结果交给上层发送（下一步接入 terminal.send），这里不直接碰 RPC。
 */

import { TerminalModes } from './emulator/terminal-types';

export interface TerminalInputModes {
  appCursorKeys: boolean;
  applicationKeypad: boolean;
  bracketedPaste: boolean;
}

export function inputModesFrom(modes: TerminalModes): TerminalInputModes {
  const inputModes: TerminalInputModes = {
    appCursorKeys: modes.appCursorKeys,
    applicationKeypad: modes.applicationKeypad,
    bracketedPaste: modes.bracketedPaste
  };
  return inputModes;
}

export const DEFAULT_TERMINAL_INPUT_MODES: TerminalInputModes = {
  appCursorKeys: false,
  applicationKeypad: false,
  bracketedPaste: false
};

const BRACKETED_PASTE_START = '\x1b[200~';
const BRACKETED_PASTE_END = '\x1b[201~';

/** 编码特殊按键；未知键返回空串。 */
export function encodeTerminalSpecialKey(key: string, modes: TerminalInputModes): string {
  if (key === 'escape') {
    return '\x1b';
  }
  if (key === 'tab') {
    return '\t';
  }
  if (key === 'shiftTab') {
    return '\x1b[Z';
  }
  if (key === 'enter') {
    return '\r';
  }
  if (key === 'backspace') {
    return '\x7f';
  }
  if (key === 'insert') {
    return '\x1b[2~';
  }
  if (key === 'delete') {
    return '\x1b[3~';
  }
  if (key === 'pageUp') {
    return '\x1b[5~';
  }
  if (key === 'pageDown') {
    return '\x1b[6~';
  }
  if (key === 'up') {
    return modes.appCursorKeys ? '\x1bOA' : '\x1b[A';
  }
  if (key === 'down') {
    return modes.appCursorKeys ? '\x1bOB' : '\x1b[B';
  }
  if (key === 'right') {
    return modes.appCursorKeys ? '\x1bOC' : '\x1b[C';
  }
  if (key === 'left') {
    return modes.appCursorKeys ? '\x1bOD' : '\x1b[D';
  }
  if (key === 'home') {
    return modes.appCursorKeys ? '\x1bOH' : '\x1b[H';
  }
  if (key === 'end') {
    return modes.appCursorKeys ? '\x1bOF' : '\x1b[F';
  }
  if (key === 'f1') {
    return modes.appCursorKeys ? '\x1bOP' : '\x1bOP';
  }
  if (key === 'f2') {
    return modes.appCursorKeys ? '\x1bOQ' : '\x1bOQ';
  }
  if (key === 'f3') {
    return modes.appCursorKeys ? '\x1bOR' : '\x1bOR';
  }
  if (key === 'f4') {
    return modes.appCursorKeys ? '\x1bOS' : '\x1bOS';
  }
  return encodeControlKey(key);
}

/** ctrl+a..ctrl+z 等控制键；输入形如 ctrlA 或 ctrl+c。 */
export function encodeControlKey(key: string): string {
  if (!key.startsWith('ctrl')) {
    return '';
  }
  let rest = key.substring(4);
  if (rest.startsWith('+') || rest.startsWith('-')) {
    rest = rest.substring(1);
  }
  if (rest.length !== 1) {
    return '';
  }
  const lower = rest.toLowerCase();
  const code = lower.charCodeAt(0);
  if (lower >= 'a' && lower <= 'z') {
    return String.fromCharCode(code - 96);
  }
  if (rest === '[') {
    return '\x1b';
  }
  if (rest === '\\') {
    return '\x1c';
  }
  if (rest === ']') {
    return '\x1d';
  }
  if (rest === '^') {
    return '\x1e';
  }
  if (rest === '_') {
    return '\x1f';
  }
  return '';
}

/** 输入框原样文本：只做 CRLF 归一为 CR，不加回车。 */
export function encodeTerminalText(text: string): string {
  return text.replace(/\r\n/g, '\r').replace(/\n/g, '\r');
}

/** 提交一行：把换行归一后补一个 CR（已有结尾 CR 则不重复补）。 */
export function encodeTerminalSubmit(text: string): string {
  const normalized = encodeTerminalText(text);
  return normalized.endsWith('\r') ? normalized : normalized + '\r';
}

/** 粘贴：bracketed paste 模式用 200~/201~ 包裹并保持原文换行；否则把换行换成 CR。 */
export function encodeTerminalPaste(text: string, bracketedPaste: boolean): string {
  if (bracketedPaste) {
    return BRACKETED_PASTE_START + text.replace(/\r\n/g, '\n') + BRACKETED_PASTE_END;
  }
  return text.replace(/\r\n/g, '\r').replace(/\r/g, '\r').replace(/\n/g, '\r');
}

/** 把控制字节转成可读预览，供页面状态栏显示；超过 maxLength 截断。 */
export function formatTerminalInputPreview(data: string, maxLength: number = 48): string {
  let out = '';
  for (let i = 0; i < data.length; i++) {
    const code = data.charCodeAt(i);
    if (code === 0x1b) {
      out += 'ESC ';
    } else if (code === 0x0d) {
      out += 'CR ';
    } else if (code === 0x0a) {
      out += 'LF ';
    } else if (code === 0x09) {
      out += 'TAB ';
    } else if (code === 0x7f) {
      out += 'BS ';
    } else if (code < 0x20) {
      out += '^' + String.fromCharCode(code + 64) + ' ';
    } else {
      out += data.charAt(i);
    }
    if (out.length >= maxLength) {
      return out.substring(0, maxLength) + '…';
    }
  }
  return out;
}
