import { describe, it, expect } from '@ohos/hypium';
import {
  DiffLine,
  diffLines,
  splitLines,
  summarizeDiff
} from '../../../main/ets/common/diff/line-diff';
import {
  parseGitDiff,
  parseGitStatus
} from '../../../main/ets/common/diff/git-models';

function kinds(lines: DiffLine[]): string {
  let out = '';
  for (let i = 0; i < lines.length; i++) {
    out += lines[i].kind.charAt(0);
  }
  return out;
}

export default function diffModelsTest() {
  describe('LineDiff', () => {
    it('computes_insert_replace_delete_with_line_numbers', 0, () => {
      const lines = diffLines('a\nb\nc\n', 'a\nB\nc\nd\n');
      expect(kinds(lines)).assertEqual('eraea');
      expect(lines[0].oldLine).assertEqual(1);
      expect(lines[0].newLine).assertEqual(1);
      expect(lines[1].kind).assertEqual('removed');
      expect(lines[1].text).assertEqual('b');
      expect(lines[1].oldLine).assertEqual(2);
      expect(lines[2].kind).assertEqual('added');
      expect(lines[2].newLine).assertEqual(2);
      const summary = summarizeDiff(lines);
      expect(summary.added).assertEqual(2);
      expect(summary.removed).assertEqual(1);
      expect(summary.unchanged).assertEqual(2);
    });

    it('handles_empty_sides_and_crlf', 0, () => {
      const added = diffLines('', 'one\ntwo\n');
      expect(kinds(added)).assertEqual('aa');
      expect(added[0].oldLine === null).assertTrue();
      const removed = diffLines('one\ntwo', '');
      expect(kinds(removed)).assertEqual('rr');
      expect(removed[1].newLine === null).assertTrue();
      expect(splitLines('x\r\ny\r\n').length).assertEqual(2);
      expect(diffLines('same\n', 'same\n').length).assertEqual(1);
    });

    it('falls_back_to_block_replace_for_large_middle', 0, () => {
      const oldLines: string[] = [];
      const newLines: string[] = [];
      for (let i = 0; i < 1200; i++) {
        oldLines.push('old-' + i.toString());
        newLines.push('new-' + i.toString());
      }
      const lines = diffLines(oldLines.join('\n'), newLines.join('\n'));
      expect(lines.length).assertEqual(2400);
      expect(summarizeDiff(lines).removed).assertEqual(1200);
      expect(summarizeDiff(lines).added).assertEqual(1200);
    });
  });

  describe('GitModels', () => {
    it('parses_status_entries_and_diff', 0, () => {
      const status = parseGitStatus(JSON.parse(
        '{"branch":"main","entries":[{"path":"a.ts","status":"modified","area":"unstaged","added":3,' +
        '"removed":1},{"path":"","status":"added"},{"path":"b.ts","status":"untracked","area":"untracked"}]}'
      ) as Object);
      expect(status.branch).assertEqual('main');
      expect(status.entries.length).assertEqual(2);
      expect(status.entries[0].added).assertEqual(3);
      expect(status.entries[1].status).assertEqual('untracked');
      expect(status.entries[1].added === null).assertTrue();

      const textDiff = parseGitDiff(JSON.parse(
        '{"kind":"text","originalContent":"a","modifiedContent":"b","originalIsBinary":false}'
      ) as Object);
      expect(textDiff !== null).assertTrue();
      if (textDiff !== null) {
        expect(textDiff.originalContent).assertEqual('a');
        expect(textDiff.modifiedContent).assertEqual('b');
        expect(textDiff.tooLarge).assertFalse();
      }
      const binaryDiff = parseGitDiff(JSON.parse('{"kind":"binary","mimeType":"image/png"}') as Object);
      expect(binaryDiff !== null).assertTrue();
      if (binaryDiff !== null) {
        expect(binaryDiff.mimeType).assertEqual('image/png');
      }
      expect(parseGitDiff(null) === null).assertTrue();
      expect(parseGitStatus(null).entries.length).assertEqual(0);
    });
  });
}
