import { describe, it, expect } from '@ohos/hypium';
import { TerminalEmulator } from '../../../main/ets/common/terminal/emulator/terminal-emulator';
import { TerminalScreen } from '../../../main/ets/common/terminal/emulator/terminal-screen';
import { applyTerminalSgr } from '../../../main/ets/common/terminal/emulator/terminal-sgr';
import {
  STYLE_FLAG_BOLD,
  STYLE_FLAG_DIM,
  STYLE_FLAG_INVERSE,
  STYLE_FLAG_ITALIC,
  STYLE_FLAG_STRIKETHROUGH,
  STYLE_FLAG_UNDERLINE,
  TERMINAL_DEFAULT_STYLE,
  TerminalModes,
  terminalCharWidth,
  terminalColorToHex,
  terminalRgbColor
} from '../../../main/ets/common/terminal/emulator/terminal-types';

function rowText(em: TerminalEmulator, row: number): string {
  const line = em.screen.getLine(row);
  let text = '';
  for (let c = 0; c < line.cells.length; c++) {
    const cell = line.cells[c];
    if (cell.width !== 0) {
      text += cell.char;
    }
  }
  return text.replace(/\s+$/, '');
}

function viewportText(em: TerminalEmulator, index: number): string {
  const line = em.screen.getViewportLine(index);
  let text = '';
  for (let c = 0; c < line.cells.length; c++) {
    if (line.cells[c].width !== 0) {
      text += line.cells[c].char;
    }
  }
  return text.replace(/\s+$/, '');
}

function getModes(em: TerminalEmulator): TerminalModes {
  return em.getModes();
}

export default function terminalEmulatorTest() {
  describe('TerminalEmulator', () => {
    it('prints_ascii_with_crlf_wrap_and_pending_wrap', 0, () => {
      const em = new TerminalEmulator({ cols: 5, rows: 3 });
      em.feed('abcde');
      expect(rowText(em, 0)).assertEqual('abcde');
      expect(em.screen.cursorCol).assertEqual(4);
      expect(em.screen.pendingWrap).assertTrue();
      em.feed('f');
      expect(rowText(em, 0)).assertEqual('abcde');
      expect(rowText(em, 1)).assertEqual('f');
      expect(em.screen.cursorRow).assertEqual(1);
      expect(em.screen.cursorCol).assertEqual(1);
      expect(em.screen.getLine(0).wrapped).assertTrue();
      em.feed('\r\nX');
      expect(rowText(em, 2)).assertEqual('X');
      em.feed('\bY');
      expect(rowText(em, 2)).assertEqual('Y');
      em.feed('\t');
      expect(em.screen.cursorCol).assertEqual(4);

      em.feed('\x1b[?7l');
      em.feed('ZW');
      expect(getModes(em).autoWrap).assertFalse();
      expect(rowText(em, 2)).assertEqual('Y   W');
      expect(em.screen.pendingWrap).assertFalse();
    });

    it('handles_wide_chars_continuations_and_combining_marks', 0, () => {
      const em = new TerminalEmulator({ cols: 6, rows: 3 });
      expect(terminalCharWidth('中'.charCodeAt(0))).assertEqual(2);
      expect(terminalCharWidth('a'.charCodeAt(0))).assertEqual(1);
      expect(terminalCharWidth(0x0301)).assertEqual(0);
      em.feed('中a');
      const line = em.screen.getLine(0);
      expect(line.cells[0].char).assertEqual('中');
      expect(line.cells[0].width).assertEqual(2);
      expect(line.cells[1].isContinuation()).assertTrue();
      expect(line.cells[2].char).assertEqual('a');
      expect(em.screen.cursorCol).assertEqual(3);
      expect(rowText(em, 0)).assertEqual('中a');

      em.feed('e\u0301');
      expect(line.cells[3].char).assertEqual('e\u0301');
      expect(em.screen.cursorCol).assertEqual(4);

      em.feed('中');
      expect(rowText(em, 0)).assertEqual('中ae\u0301中');
      expect(em.screen.cursorCol).assertEqual(5);
      expect(em.screen.pendingWrap).assertTrue();
      em.feed('b');
      expect(rowText(em, 0)).assertEqual('中ae\u0301中');
      expect(rowText(em, 1)).assertEqual('b');

      // 覆盖连续格右半部分时，左半宽字符要一起清掉。
      const em2 = new TerminalEmulator({ cols: 6, rows: 2 });
      em2.feed('中');
      em2.feed('\x1b[1;2H');
      em2.feed('x');
      expect(em2.screen.getLine(0).cells[0].char).assertEqual(' ');
      expect(em2.screen.getLine(0).cells[1].char).assertEqual('x');
    });

    it('applies_sgr_flags_and_colors_including_256_and_rgb', 0, () => {
      const em = new TerminalEmulator({ cols: 40, rows: 2 });
      em.feed('\x1b[1;31;44mA\x1b[0mB');
      const cells = em.screen.getLine(0).cells;
      expect(cells[0].style.flags).assertEqual(STYLE_FLAG_BOLD);
      expect(cells[0].style.fg).assertEqual(1);
      expect(cells[0].style.bg).assertEqual(4);
      expect(cells[1].style.fg).assertEqual(-1);
      expect(cells[1].style.bg).assertEqual(-1);
      expect(cells[1].style.flags).assertEqual(0);

      em.feed('\r\x1b[38;5;208mC\x1b[48;2;1;2;3mD\x1b[0mE');
      expect(cells[0].style.fg).assertEqual(208);
      expect(cells[1].style.fg).assertEqual(208);
      expect(cells[1].style.bg).assertEqual(terminalRgbColor(1, 2, 3));
      expect(cells[2].style.fg).assertEqual(-1);
      expect(cells[2].style.bg).assertEqual(-1);

      em.feed('\r\x1b[38:2::10:20:30mX\x1b[4:3mY\x1b[4:0mZ');
      expect(cells[0].style.fg).assertEqual(terminalRgbColor(10, 20, 30));
      expect(cells[1].style.fg).assertEqual(terminalRgbColor(10, 20, 30));
      expect((cells[1].style.flags & STYLE_FLAG_UNDERLINE) !== 0).assertTrue();
      expect((cells[2].style.flags & STYLE_FLAG_UNDERLINE) !== 0).assertFalse();

      const styled = applyTerminalSgr(TERMINAL_DEFAULT_STYLE,
        '2;3;4;7;9;93;104;38;5;196');
      expect(styled.flags).assertEqual(
        STYLE_FLAG_DIM | STYLE_FLAG_ITALIC | STYLE_FLAG_UNDERLINE | STYLE_FLAG_INVERSE |
        STYLE_FLAG_STRIKETHROUGH);
      expect(styled.fg).assertEqual(196);
      expect(styled.bg).assertEqual(12);
      const cleared = applyTerminalSgr(styled, '22;23;24;27;29;39;49');
      expect(cleared.flags).assertEqual(0);
      expect(cleared.fg).assertEqual(-1);
      expect(cleared.bg).assertEqual(-1);
      expect(applyTerminalSgr(styled, '').flags).assertEqual(0);
      expect(applyTerminalSgr(TERMINAL_DEFAULT_STYLE, '38:5:42').fg).assertEqual(42);
      expect(applyTerminalSgr(TERMINAL_DEFAULT_STYLE, '48:2:255:0:128').bg)
        .assertEqual(terminalRgbColor(255, 0, 128));

      expect(terminalColorToHex(-1, '#abcdef')).assertEqual('#abcdef');
      expect(terminalColorToHex(1, '#000')).assertEqual('#cd0000');
      expect(terminalColorToHex(196, '#000')).assertEqual('#ff0000');
      expect(terminalColorToHex(232, '#000')).assertEqual('#080808');
      expect(terminalColorToHex(terminalRgbColor(1, 2, 3), '#000')).assertEqual('#010203');
    });

    it('moves_cursor_and_erases_display_and_line_with_current_bg', 0, () => {
      const em = new TerminalEmulator({ cols: 10, rows: 4 });
      em.feed('0123456789\r\nABCDEFGHIJ\r\n');
      em.feed('\x1b[2;3HX');
      expect(rowText(em, 1)).assertEqual('ABXDEFGHIJ');
      expect(em.screen.cursorRow).assertEqual(1);
      expect(em.screen.cursorCol).assertEqual(3);
      em.feed('\x1b[1;1H\x1b[2B\x1b[3C');
      expect(em.screen.cursorRow).assertEqual(2);
      expect(em.screen.cursorCol).assertEqual(3);
      em.feed('\x1b[1A\x1b[2D');
      expect(em.screen.cursorRow).assertEqual(1);
      expect(em.screen.cursorCol).assertEqual(1);
      em.feed('\x1b[0K');
      expect(rowText(em, 1)).assertEqual('A');
      em.feed('\x1b[1;3H\x1b[1K');
      expect(rowText(em, 0)).assertEqual('   3456789');
      expect(rowText(em, 1)).assertEqual('A');
      expect(em.screen.getLine(1).cells[2].char).assertEqual(' ');

      em.feed('\x1b[4;4H\x1b[44m\x1b[2J');
      expect(rowText(em, 0)).assertEqual('');
      expect(rowText(em, 1)).assertEqual('');
      expect(em.screen.getLine(2).cells[0].style.bg).assertEqual(4);
      expect(em.screen.cursorRow).assertEqual(3);
      expect(em.screen.cursorCol).assertEqual(3);

      em.feed('\x1b[3GZ\x1b[2d\x1b[1GW');
      expect(em.screen.getLine(3).cells[2].char).assertEqual('Z');
      expect(em.screen.getLine(1).cells[0].char).assertEqual('W');

      em.feed('\x1b[1;2H\x1b[1E');
      expect(em.screen.cursorRow).assertEqual(1);
      expect(em.screen.cursorCol).assertEqual(0);
      em.feed('\x1b[2F');
      expect(em.screen.cursorRow).assertEqual(0);
      expect(em.screen.cursorCol).assertEqual(0);
    });

    it('saves_and_restores_cursor_and_style', 0, () => {
      const em = new TerminalEmulator({ cols: 10, rows: 4 });
      em.feed('\x1b[2;4H\x1b[32m\x1b7');
      em.feed('\x1b[4;8H\x1b[31m\x1b8');
      expect(em.screen.cursorRow).assertEqual(1);
      expect(em.screen.cursorCol).assertEqual(3);
      expect(em.screen.currentStyle.fg).assertEqual(2);
      em.feed('\x1b[1;1H\x1b[s\x1b[4;2H\x1b[u');
      expect(em.screen.cursorRow).assertEqual(0);
      expect(em.screen.cursorCol).assertEqual(0);
    });

    it('inserts_deletes_chars_lines_and_scrolls_within_region', 0, () => {
      const em = new TerminalEmulator({ cols: 8, rows: 1 });
      em.feed('abcdefgh');
      em.feed('\x1b[1;3H\x1b[2@');
      expect(rowText(em, 0)).assertEqual('ab  cdef');
      em.feed('\x1b[2P');
      expect(rowText(em, 0)).assertEqual('abcdef');
      em.feed('\x1b[1;2H\x1b[3X');
      expect(rowText(em, 0)).assertEqual('a   ef');

      const em2 = new TerminalEmulator({ cols: 4, rows: 4 });
      em2.feed('L0\r\nL1\r\nL2\r\nL3');
      em2.feed('\x1b[2;3r\x1b[2;1H\x1b[1L');
      expect(rowText(em2, 0)).assertEqual('L0');
      expect(rowText(em2, 1)).assertEqual('');
      expect(rowText(em2, 2)).assertEqual('L1');
      expect(rowText(em2, 3)).assertEqual('L3');
      em2.feed('\x1b[1M');
      expect(rowText(em2, 1)).assertEqual('L1');
      expect(rowText(em2, 2)).assertEqual('');
      expect(rowText(em2, 3)).assertEqual('L3');

      // 滚动区域内下移到区域底部再换行，只滚区域不动区域外行。
      em2.feed('\x1b[3;1H\n');
      expect(rowText(em2, 0)).assertEqual('L0');
      expect(rowText(em2, 1)).assertEqual('');
      expect(rowText(em2, 2)).assertEqual('');
      expect(rowText(em2, 3)).assertEqual('L3');

      const em3 = new TerminalEmulator({ cols: 6, rows: 3 });
      em3.feed('T1\r\nT2\r\nT3\x1b[1;1H\x1bM');
      expect(rowText(em3, 0)).assertEqual('');
      expect(rowText(em3, 1)).assertEqual('T1');
      expect(rowText(em3, 2)).assertEqual('T2');
    });

    it('scrolls_full_screen_into_scrollback_with_limit', 0, () => {
      const em = new TerminalEmulator({ cols: 4, rows: 2, scrollbackLimit: 2 });
      em.feed('a\r\nb\r\nc');
      expect(em.screen.getScrollbackCount()).assertEqual(1);
      expect(viewportText(em, 0)).assertEqual('a');
      expect(viewportText(em, 1)).assertEqual('b');
      expect(viewportText(em, 2)).assertEqual('c');
      em.feed('\r\nd\r\ne');
      expect(em.screen.getScrollbackCount()).assertEqual(2);
      expect(viewportText(em, 0)).assertEqual('b');
      expect(viewportText(em, 1)).assertEqual('c');
      expect(viewportText(em, 2)).assertEqual('d');
      expect(viewportText(em, 3)).assertEqual('e');
      em.feed('\x1b[3J');
      expect(em.screen.getScrollbackCount()).assertEqual(0);
      expect(rowText(em, 0)).assertEqual('');

      const em2 = new TerminalEmulator({ cols: 6, rows: 3 });
      em2.feed('A\r\nB\r\nC\x1b[2S');
      expect(rowText(em2, 0)).assertEqual('C');
      em2.feed('\x1b[T');
      expect(rowText(em2, 0)).assertEqual('');
      expect(rowText(em2, 1)).assertEqual('C');
    });

    it('switches_alternate_screen_and_restores_main_cursor', 0, () => {
      const em = new TerminalEmulator({ cols: 10, rows: 3 });
      em.feed('main1\r\nmain2\x1b[1;4H');
      em.feed('\x1b[?1049h');
      expect(em.screen.isAlternateScreen()).assertTrue();
      expect(em.screen.getScrollbackCount()).assertEqual(0);
      expect(rowText(em, 0)).assertEqual('');
      em.feed('alt');
      expect(rowText(em, 0)).assertEqual('alt');
      expect(em.screen.cursorRow).assertEqual(0);
      em.feed('\x1b[?1049l');
      expect(em.screen.isAlternateScreen()).assertFalse();
      expect(rowText(em, 0)).assertEqual('main1');
      expect(rowText(em, 1)).assertEqual('main2');
      expect(em.screen.cursorRow).assertEqual(0);
      expect(em.screen.cursorCol).assertEqual(3);

      em.feed('\x1b[?25l');
      expect(em.screen.isCursorVisible()).assertFalse();
      em.feed('\x1b[?25h');
      expect(em.screen.isCursorVisible()).assertTrue();
    });

    it('parses_osc_title_split_sequences_ignored_strings_and_responses', 0, () => {
      const titles: string[] = [];
      const responses: string[] = [];
      let bells = 0;
      const em = new TerminalEmulator({
        cols: 20,
        rows: 4,
        onTitleChange: (title: string): void => {
          titles.push(title);
        },
        onResponse: (data: string): void => {
          responses.push(data);
        },
        onBell: (): void => {
          bells += 1;
        }
      });
      em.feed('\x1b]0;My ');
      em.feed('Term\x07');
      expect(em.getTitle()).assertEqual('My Term');
      expect(titles.length).assertEqual(1);
      em.feed('\x1b]2;Second\x1b\\');
      expect(em.getTitle()).assertEqual('Second');

      em.feed('he');
      em.feed('\x1b[');
      em.feed('3');
      em.feed('1m');
      em.feed('llo');
      expect(rowText(em, 0)).assertEqual('hello');
      expect(em.screen.getLine(0).cells[0].style.fg).assertEqual(-1);
      expect(em.screen.getLine(0).cells[2].style.fg).assertEqual(1);

      em.feed('\x07\x1bPignored\x1b\\!\x1b[2;3r');
      expect(bells).assertEqual(1);
      expect(rowText(em, 0)).assertEqual('hello!');
      em.feed('\x1b[2;4H');
      em.feed('\x1b[6n\x1b[5n\x1b[c\x1b[>c');
      expect(responses[0]).assertEqual('\x1b[2;4R');
      expect(responses[1]).assertEqual('\x1b[0n');
      expect(responses[2]).assertEqual('\x1b[?1;2c');
      expect(responses[3]).assertEqual('\x1b[>0;10;1c');
      em.feed('\x1b[999z');
      expect(rowText(em, 0)).assertEqual('hello!');
    });

    it('resets_and_resizes_and_supports_insert_mode_tabs_alignment', 0, () => {
      const em = new TerminalEmulator({ cols: 4, rows: 2 });
      em.feed('abcd\r\nxy');
      em.resize(3, 3);
      expect(em.getCols()).assertEqual(3);
      expect(em.getRows()).assertEqual(3);
      expect(rowText(em, 0)).assertEqual('abc');
      expect(rowText(em, 1)).assertEqual('xy');
      expect(rowText(em, 2)).assertEqual('');
      em.feed('\x1b[?7l\x1b]0;T\x07\x1b[2;2H\x1b[32mZ');
      em.reset();
      expect(rowText(em, 0)).assertEqual('');
      expect(em.getTitle()).assertEqual('');
      expect(getModes(em).autoWrap).assertTrue();
      expect(em.screen.isDefaultStyle()).assertTrue();
      expect(em.screen.cursorRow).assertEqual(0);
      expect(em.screen.cursorCol).assertEqual(0);

      const insertEm = new TerminalEmulator({ cols: 6, rows: 1 });
      insertEm.feed('abc\x1b[4h\x1b[1;1HX');
      expect(rowText(insertEm, 0)).assertEqual('Xabc');

      const tabEm = new TerminalEmulator({ cols: 24, rows: 1 });
      tabEm.feed('\t');
      expect(tabEm.screen.cursorCol).assertEqual(8);
      tabEm.feed('\t');
      expect(tabEm.screen.cursorCol).assertEqual(16);
      tabEm.feed('\x1b[3g\x1b[1;1H\x1b[1;4H\x1bH\x1b[1;1H\t');
      expect(tabEm.screen.cursorCol).assertEqual(3);
      tabEm.feed('\x1b[3g\x1b[1;1H\t');
      expect(tabEm.screen.cursorCol).assertEqual(23);

      const alignEm = new TerminalEmulator({ cols: 4, rows: 2 });
      alignEm.feed('\x1b#8');
      expect(rowText(alignEm, 0)).assertEqual('EEEE');
      expect(rowText(alignEm, 1)).assertEqual('EEEE');
      expect(alignEm.screen.cursorRow).assertEqual(0);

      // 软复位（CSI ! p）恢复模式但保留屏幕内容。
      const softEm = new TerminalEmulator({ cols: 8, rows: 2 });
      softEm.feed('keep\x1b[?7l\x1b[4h\x1b[!p');
      expect(rowText(softEm, 0)).assertEqual('keep');
      expect(getModes(softEm).autoWrap).assertTrue();
      expect(getModes(softEm).insertMode).assertFalse();
    });

    it('supports_origin_mode_and_scroll_region_cursor_bounds', 0, () => {
      const responses: string[] = [];
      const em = new TerminalEmulator({
        cols: 10,
        rows: 5,
        onResponse: (data: string): void => {
          responses.push(data);
        }
      });
      em.feed('\x1b[2;4r\x1b[?6h');
      expect(em.screen.scrollTop).assertEqual(1);
      expect(em.screen.scrollBottom).assertEqual(3);
      expect(em.screen.cursorRow).assertEqual(1);
      em.feed('A\x1b[2;1HB\x1b[4;1HC');
      expect(em.screen.getLine(0).cells[0].char).assertEqual(' ');
      expect(em.screen.getLine(1).cells[0].char).assertEqual('A');
      expect(em.screen.getLine(2).cells[0].char).assertEqual('B');
      expect(em.screen.getLine(3).cells[0].char).assertEqual('C');
      em.feed('\x1b[6n');
      expect(responses.length).assertEqual(1);
      expect(responses[0]).assertEqual('\x1b[3;2R');
      const text = viewportText(em, 1) + '|' + viewportText(em, 2) + '|' + viewportText(em, 3) + '|' + viewportText(em, 4);
      expect(text).assertEqual('A|B|C|');
      const screenDefault: TerminalScreen = new TerminalScreen(5, 2, 10);
      expect(screenDefault.getViewportLineCount()).assertEqual(2);
      expect(em.getModes().originMode).assertTrue();
    });
  });
}
