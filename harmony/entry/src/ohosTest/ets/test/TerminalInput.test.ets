import { describe, it, expect } from '@ohos/hypium';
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
} from '../../../main/ets/common/terminal/terminal-input';
import { TerminalModes } from '../../../main/ets/common/terminal/emulator/terminal-types';

function appCursorModes(): TerminalInputModes {
  const modes: TerminalInputModes = {
    appCursorKeys: true,
    applicationKeypad: false,
    bracketedPaste: true
  };
  return modes;
}

export default function terminalInputTest() {
  describe('TerminalInput', () => {
    it('encodes_arrow_home_end_by_cursor_key_mode', 0, () => {
      const normal = DEFAULT_TERMINAL_INPUT_MODES;
      const app = appCursorModes();
      expect(encodeTerminalSpecialKey('up', normal)).assertEqual('\x1b[A');
      expect(encodeTerminalSpecialKey('down', normal)).assertEqual('\x1b[B');
      expect(encodeTerminalSpecialKey('right', normal)).assertEqual('\x1b[C');
      expect(encodeTerminalSpecialKey('left', normal)).assertEqual('\x1b[D');
      expect(encodeTerminalSpecialKey('home', normal)).assertEqual('\x1b[H');
      expect(encodeTerminalSpecialKey('end', normal)).assertEqual('\x1b[F');
      expect(encodeTerminalSpecialKey('up', app)).assertEqual('\x1bOA');
      expect(encodeTerminalSpecialKey('down', app)).assertEqual('\x1bOB');
      expect(encodeTerminalSpecialKey('right', app)).assertEqual('\x1bOC');
      expect(encodeTerminalSpecialKey('left', app)).assertEqual('\x1bOD');
      expect(encodeTerminalSpecialKey('home', app)).assertEqual('\x1bOH');
      expect(encodeTerminalSpecialKey('end', app)).assertEqual('\x1bOF');
      expect(encodeTerminalSpecialKey('f1', app)).assertEqual('\x1bOP');
    });

    it('encodes_special_keys_and_control_characters', 0, () => {
      const modes = DEFAULT_TERMINAL_INPUT_MODES;
      expect(encodeTerminalSpecialKey('escape', modes)).assertEqual('\x1b');
      expect(encodeTerminalSpecialKey('tab', modes)).assertEqual('\t');
      expect(encodeTerminalSpecialKey('shiftTab', modes)).assertEqual('\x1b[Z');
      expect(encodeTerminalSpecialKey('enter', modes)).assertEqual('\r');
      expect(encodeTerminalSpecialKey('backspace', modes)).assertEqual('\x7f');
      expect(encodeTerminalSpecialKey('insert', modes)).assertEqual('\x1b[2~');
      expect(encodeTerminalSpecialKey('delete', modes)).assertEqual('\x1b[3~');
      expect(encodeTerminalSpecialKey('pageUp', modes)).assertEqual('\x1b[5~');
      expect(encodeTerminalSpecialKey('pageDown', modes)).assertEqual('\x1b[6~');
      expect(encodeTerminalSpecialKey('unknown', modes)).assertEqual('');
      expect(encodeControlKey('ctrlC')).assertEqual('\x03');
      expect(encodeControlKey('ctrl+c')).assertEqual('\x03');
      expect(encodeControlKey('ctrl+d')).assertEqual('\x04');
      expect(encodeControlKey('ctrlL')).assertEqual('\x0c');
      expect(encodeControlKey('ctrlZ')).assertEqual('\x1a');
      expect(encodeControlKey('ctrl[')).assertEqual('\x1b');
      expect(encodeControlKey('ctrl\\')).assertEqual('\x1c');
      expect(encodeControlKey('ctrl]')).assertEqual('\x1d');
      expect(encodeControlKey('ctrl^')).assertEqual('\x1e');
      expect(encodeControlKey('ctrl_')).assertEqual('\x1f');
      expect(encodeControlKey('ctrl1')).assertEqual('');
      expect(encodeControlKey('esc')).assertEqual('');
    });

    it('encodes_text_submit_and_paste', 0, () => {
      expect(encodeTerminalText('ls -la')).assertEqual('ls -la');
      expect(encodeTerminalText('a\r\nb\nc\rd')).assertEqual('a\rb\rc\rd');
      expect(encodeTerminalSubmit('')).assertEqual('\r');
      expect(encodeTerminalSubmit('ls')).assertEqual('ls\r');
      expect(encodeTerminalSubmit('ls\r')).assertEqual('ls\r');
      expect(encodeTerminalPaste('a\r\nb', false)).assertEqual('a\rb');
      expect(encodeTerminalPaste('a\nb', false)).assertEqual('a\rb');
      expect(encodeTerminalPaste('a\r\nb', true)).assertEqual('\x1b[200~a\nb\x1b[201~');
      expect(encodeTerminalPaste('', true)).assertEqual('\x1b[200~\x1b[201~');
    });

    it('reads_modes_and_formats_input_preview', 0, () => {
      const modes = new TerminalModes();
      modes.appCursorKeys = true;
      modes.bracketedPaste = true;
      const inputModes = inputModesFrom(modes);
      expect(inputModes.appCursorKeys).assertTrue();
      expect(inputModes.bracketedPaste).assertTrue();
      expect(formatTerminalInputPreview('\x1b[A')).assertEqual('ESC [A');
      expect(formatTerminalInputPreview('ls\r')).assertEqual('lsCR ');
      expect(formatTerminalInputPreview('\t\x7f\x03')).assertEqual('TAB BS ^C ');
      const longText = 'abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz';
      const preview = formatTerminalInputPreview(longText, 10);
      expect(preview.endsWith('…')).assertTrue();
      expect(preview.length <= 11).assertTrue();
    });
  });
}
