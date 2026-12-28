import { describe, it, expect } from '@ohos/hypium';
import { TerminalViewModel } from '../../../main/ets/common/terminal/terminal-view-model';
import {
  DEFAULT_TERMINAL_RENDER_THEME,
  TerminalRenderedRow,
  TerminalRun
} from '../../../main/ets/common/terminal/terminal-render';

function rowPlainText(row: TerminalRenderedRow): string {
  let text = '';
  for (let i = 0; i < row.runs.length; i++) {
    text += row.runs[i].text;
  }
  return text.replace(/\s+$/, '');
}

function hasRunWithBg(row: TerminalRenderedRow, bg: string): boolean {
  for (let i = 0; i < row.runs.length; i++) {
    const run: TerminalRun = row.runs[i];
    if (run.bg === bg) {
      return true;
    }
  }
  return false;
}

export default function terminalViewModelTest() {
  describe('TerminalViewModel', () => {
    it('feeds_output_renders_viewport_and_tracks_title_and_callback', 0, () => {
      let changes = 0;
      const vm = new TerminalViewModel({ cols: 20, rows: 5, viewportRows: 5 });
      vm.setRenderListener(() => {
        changes += 1;
      });
      expect(vm.getTitle()).assertEqual('终端');
      vm.feed('\x1b]0;My Title\x07hello');
      expect(vm.getTitle()).assertEqual('My Title');
      expect(changes).assertEqual(1);
      const rows = vm.getVisibleRows();
      expect(rows.length).assertEqual(5);
      expect(rowPlainText(rows[0])).assertEqual('hello');
      expect(rowPlainText(rows[1])).assertEqual('');
      expect(hasRunWithBg(rows[0], DEFAULT_TERMINAL_RENDER_THEME.cursorBg)).assertTrue();
      expect(vm.getCols()).assertEqual(20);
      expect(vm.getRows()).assertEqual(5);
      expect(vm.getLastInputPreview()).assertEqual('');
    });

    it('snapshot_resets_screen_history_and_scrolls_to_bottom', 0, () => {
      const vm = new TerminalViewModel({ cols: 10, rows: 3, viewportRows: 3, scrollbackLimit: 10 });
      vm.feed('old1\r\nold2\r\nold3\r\nold4\r\nold5');
      expect(vm.emulator.screen.getScrollbackCount() > 0).assertTrue();
      vm.scrollBy(1);
      expect(vm.isAtBottom()).assertFalse();
      vm.applySnapshot('\x1b[32mnew\x1b[0m', 8, 2);
      expect(vm.getCols()).assertEqual(8);
      expect(vm.getRows()).assertEqual(2);
      expect(vm.emulator.screen.getScrollbackCount()).assertEqual(0);
      expect(vm.isAtBottom()).assertTrue();
      expect(vm.getScrollOffset()).assertEqual(0);
      const rows = vm.getVisibleRows();
      expect(rows.length).assertEqual(2);
      expect(rowPlainText(rows[0])).assertEqual('new');
      expect(rows[0].runs[0].fg).assertEqual('#00cd00');
      expect(vm.emulator.screen.cursorRow).assertEqual(0);
      expect(vm.emulator.screen.cursorCol).assertEqual(3);
    });

    it('scrolls_through_scrollback_and_keeps_position_on_new_output', 0, () => {
      const vm = new TerminalViewModel({ cols: 10, rows: 2, viewportRows: 2, scrollbackLimit: 10 });
      vm.feed('a\r\nb\r\nc\r\nd');
      expect(vm.isAtBottom()).assertTrue();
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('c');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('d');
      vm.scrollBy(1);
      expect(vm.getScrollOffset()).assertEqual(1);
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('b');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('c');
      vm.scrollBy(10);
      expect(vm.getScrollOffset()).assertEqual(2);
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('a');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('b');

      vm.feed('\r\ne');
      expect(vm.getScrollOffset()).assertEqual(3);
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('a');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('b');
      vm.scrollBy(-1);
      expect(vm.getScrollOffset()).assertEqual(2);
      vm.scrollToBottom();
      expect(vm.isAtBottom()).assertTrue();
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('d');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('e');
    });

    it('handles_resize_alt_screen_and_viewport_clamping', 0, () => {
      const vm = new TerminalViewModel({ cols: 10, rows: 3, viewportRows: 3, scrollbackLimit: 10 });
      vm.feed('m1\r\nm2\r\nm3\r\nm4');
      vm.scrollBy(5);
      expect(vm.getScrollOffset()).assertEqual(1);
      vm.resize(8, 2);
      expect(vm.getCols()).assertEqual(8);
      expect(vm.getRows()).assertEqual(2);
      expect(vm.getMaxScrollOffset()).assertEqual(0);
      expect(vm.getScrollOffset()).assertEqual(0);
      vm.scrollBy(5);
      expect(vm.getScrollOffset()).assertEqual(0);
      vm.setViewportRows(1);
      expect(vm.getVisibleRows().length).assertEqual(1);
      vm.setViewportRows(2);

      vm.feed('\x1b[?1049hALT');
      expect(vm.getVisibleRows().length).assertEqual(2);
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('ALT');
      expect(vm.emulator.screen.getScrollbackCount()).assertEqual(0);
      vm.feed('\x1b[?1049l');
      expect(vm.emulator.screen.isAlternateScreen()).assertFalse();
      expect(rowPlainText(vm.getVisibleRows()[0])).assertEqual('m2');
      expect(rowPlainText(vm.getVisibleRows()[1])).assertEqual('m3');
    });

    it('dispatches_input_to_sink_and_encodes_using_live_modes', 0, () => {
      const sent: string[] = [];
      let changes = 0;
      const vm = new TerminalViewModel({
        cols: 20,
        rows: 4,
        viewportRows: 4,
        inputSink: (data: string): void => {
          sent.push(data);
        }
      });
      vm.setRenderListener(() => {
        changes += 1;
      });
      vm.sendSubmit('ls -la');
      expect(sent[0]).assertEqual('ls -la\r');
      expect(vm.getInputEventCount()).assertEqual(1);
      expect(vm.getLastInput()).assertEqual('ls -la\r');
      expect(vm.getLastInputPreview()).assertEqual('ls -laCR ');
      expect(changes > 0).assertTrue();
      vm.sendSubmit('');
      expect(sent[1]).assertEqual('\r');

      vm.sendSpecialKey('up');
      expect(sent[2]).assertEqual('\x1b[A');
      vm.feed('\x1b[?1h');
      vm.sendSpecialKey('up');
      expect(sent[3]).assertEqual('\x1bOA');
      vm.sendControlKey('ctrlC');
      expect(sent[4]).assertEqual('\x03');
      vm.sendText('echo hi');
      expect(sent[5]).assertEqual('echo hi');
      vm.sendPaste('a\nb');
      expect(sent[6]).assertEqual('a\rb');
      vm.feed('\x1b[?2004h');
      vm.sendPaste('a\nb');
      expect(sent[7]).assertEqual('\x1b[200~a\nb\x1b[201~');

      vm.setInputSink(null);
      vm.sendSpecialKey('enter');
      expect(sent.length).assertEqual(8);
      expect(vm.getInputEventCount()).assertEqual(9);
      expect(vm.getLastInput()).assertEqual('\r');
    });

    it('shows_top_rows_when_viewport_is_shorter_than_screen_and_follows_cursor', 0, () => {
      const vm = new TerminalViewModel({ cols: 10, rows: 6, viewportRows: 3 });
      vm.feed('top');
      let rows = vm.getVisibleRows();
      expect(rows.length).assertEqual(3);
      expect(rowPlainText(rows[0])).assertEqual('top');
      expect(vm.getMaxScrollOffset()).assertEqual(0);

      vm.feed('\r\n\r\n\r\n\r\nbottom');
      rows = vm.getVisibleRows();
      expect(rows.length).assertEqual(3);
      expect(rowPlainText(rows[2])).assertEqual('bottom');
      expect(vm.getMaxScrollOffset()).assertEqual(2);

      vm.scrollBy(10);
      expect(vm.getScrollOffset()).assertEqual(2);
      rows = vm.getVisibleRows();
      expect(rowPlainText(rows[0])).assertEqual('top');
      expect(rowPlainText(rows[1])).assertEqual('');
    });

    it('highlights_cursor_only_on_cursor_row_and_respects_visibility', 0, () => {
      const theme = DEFAULT_TERMINAL_RENDER_THEME;
      const vm = new TerminalViewModel({ cols: 6, rows: 2, viewportRows: 2, theme: theme });
      vm.feed('ab\r\ncd');
      let rows = vm.getVisibleRows();
      expect(hasRunWithBg(rows[0], theme.cursorBg)).assertFalse();
      expect(hasRunWithBg(rows[1], theme.cursorBg)).assertTrue();
      expect(rowPlainText(rows[1])).assertEqual('cd');

      vm.feed('\x1b[?25l');
      rows = vm.getVisibleRows();
      expect(hasRunWithBg(rows[1], theme.cursorBg)).assertFalse();
      vm.feed('\x1b[?25h\x1b[1;1H');
      rows = vm.getVisibleRows();
      expect(hasRunWithBg(rows[0], theme.cursorBg)).assertTrue();
      expect(hasRunWithBg(rows[1], theme.cursorBg)).assertFalse();
    });
  });
}
