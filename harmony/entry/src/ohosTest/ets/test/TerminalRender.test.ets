import { describe, it, expect } from '@ohos/hypium';
import {
  DEFAULT_TERMINAL_RENDER_THEME,
  TerminalRun,
  TerminalRenderTheme,
  buildTerminalLineRuns,
  resolveTerminalRunColors
} from '../../../main/ets/common/terminal/terminal-render';
import {
  STYLE_FLAG_BOLD,
  STYLE_FLAG_INVERSE,
  STYLE_FLAG_ITALIC,
  STYLE_FLAG_STRIKETHROUGH,
  STYLE_FLAG_UNDERLINE,
  TERMINAL_DEFAULT_STYLE,
  TerminalCell,
  TerminalLine,
  TerminalStyle,
  terminalRgbColor
} from '../../../main/ets/common/terminal/emulator/terminal-types';

export default function terminalRenderTest() {
  describe('TerminalRender', () => {
    it('resolves_default_ansi_256_rgb_inverse_and_cursor_colors', 0, () => {
      const theme = DEFAULT_TERMINAL_RENDER_THEME;
      const plain = resolveTerminalRunColors(TERMINAL_DEFAULT_STYLE, false, theme);
      expect(plain.fg).assertEqual(theme.fg);
      expect(plain.bg).assertEqual(theme.bg);

      const redOnBlue = new TerminalStyle(1, 4, STYLE_FLAG_BOLD | STYLE_FLAG_ITALIC);
      const colored = resolveTerminalRunColors(redOnBlue, false, theme);
      expect(colored.fg).assertEqual('#cd0000');
      expect(colored.bg).assertEqual('#0000ee');
      expect(colored.bold).assertTrue();
      expect(colored.italic).assertTrue();

      const inverse = new TerminalStyle(2, 3, STYLE_FLAG_INVERSE);
      const swapped = resolveTerminalRunColors(inverse, false, theme);
      expect(swapped.fg).assertEqual('#cdcd00');
      expect(swapped.bg).assertEqual('#00cd00');

      const cursor = resolveTerminalRunColors(TERMINAL_DEFAULT_STYLE, true, theme);
      expect(cursor.fg).assertEqual(theme.cursorFg);
      expect(cursor.bg).assertEqual(theme.cursorBg);
      const cursorOverInverse = resolveTerminalRunColors(inverse, true, theme);
      expect(cursorOverInverse.bg).assertEqual(theme.cursorBg);

      const rgb = new TerminalStyle(196, terminalRgbColor(10, 20, 30), 0);
      const custom = resolveTerminalRunColors(rgb, false, theme);
      expect(custom.fg).assertEqual('#ff0000');
      expect(custom.bg).assertEqual('#0a141e');

      const customTheme: TerminalRenderTheme = {
        fg: '#ffffff',
        bg: '#111111',
        cursorFg: '#000000',
        cursorBg: '#ffff00'
      };
      const customDefault = resolveTerminalRunColors(TERMINAL_DEFAULT_STYLE, false, customTheme);
      expect(customDefault.fg).assertEqual('#ffffff');
      expect(customDefault.bg).assertEqual('#111111');
    });

    it('groups_cells_into_styled_runs_and_paints_cursor_cell', 0, () => {
      const theme = DEFAULT_TERMINAL_RENDER_THEME;
      const line = new TerminalLine(6, TERMINAL_DEFAULT_STYLE);
      line.cells[0] = new TerminalCell('a', TERMINAL_DEFAULT_STYLE, 1);
      line.cells[1] = new TerminalCell('b', new TerminalStyle(1, -1, STYLE_FLAG_BOLD | STYLE_FLAG_UNDERLINE), 1);
      line.cells[2] = new TerminalCell('c', new TerminalStyle(1, -1, STYLE_FLAG_BOLD | STYLE_FLAG_UNDERLINE), 1);
      line.cells[3] = new TerminalCell('d', new TerminalStyle(-1, -1, STYLE_FLAG_ITALIC |
        STYLE_FLAG_STRIKETHROUGH), 1);
      // 宽字符 '中' 占两格：c4 为 lead，c5 为 continuation。
      const wideStyle = new TerminalStyle(2, -1, 0);
      line.cells[4] = new TerminalCell('中', wideStyle, 2);
      line.cells[5] = TerminalCell.continuation(wideStyle);

      const runs = buildTerminalLineRuns(line, 3, true, theme);
      expect(runs.length).assertEqual(4);
      expect(runs[0].text).assertEqual('a');
      expect(runs[1].text).assertEqual('bc');
      expect(runs[1].fg).assertEqual('#cd0000');
      expect(runs[1].bold).assertTrue();
      expect(runs[1].underline).assertTrue();
      expect(runs[2].text).assertEqual('d');
      expect(runs[2].italic).assertTrue();
      expect(runs[2].strikethrough).assertTrue();
      expect(runs[2].bg).assertEqual(theme.cursorBg);
      expect(runs[3].text).assertEqual('中');
      expect(runs[3].fg).assertEqual('#00cd00');

      const noCursorRuns = buildTerminalLineRuns(line, -1, true, theme);
      expect(noCursorRuns[2].bg).assertEqual(theme.bg);
      const hiddenCursorRuns = buildTerminalLineRuns(line, 3, false, theme);
      expect(hiddenCursorRuns[2].bg).assertEqual(theme.bg);
    });

    it('keeps_trailing_blanks_and_renders_cursor_on_blank_cell', 0, () => {
      const theme = DEFAULT_TERMINAL_RENDER_THEME;
      const line = new TerminalLine(4, TERMINAL_DEFAULT_STYLE);
      line.cells[0] = new TerminalCell('x', TERMINAL_DEFAULT_STYLE, 1);
      const runs = buildTerminalLineRuns(line, 2, true, theme);
      expect(runs.length).assertEqual(3);
      expect(runs[0].text).assertEqual('x ');
      expect(runs[1].text).assertEqual(' ');
      expect(runs[1].bg).assertEqual(theme.cursorBg);
      expect(runs[2].text).assertEqual(' ');

      const allDefault = buildTerminalLineRuns(new TerminalLine(3, TERMINAL_DEFAULT_STYLE), -1, true, theme);
      expect(allDefault.length).assertEqual(1);
      expect(allDefault[0].text).assertEqual('   ');
      expect(allDefault[0].fg).assertEqual(theme.fg);
      expect((TERMINAL_DEFAULT_STYLE.flags & STYLE_FLAG_UNDERLINE) === 0).assertTrue();
    });
  });
}
