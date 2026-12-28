import { describe, it, expect } from '@ohos/hypium';
import {
  createReviewDraft,
  decodeReviewDraft,
  encodeReviewDraft,
  isMarked,
  noteOf,
  selectLine,
  setNote,
  toggleMark
} from '../../../main/ets/common/review/review-draft';

export default function reviewDraftTest() {
  describe('ReviewDraft', () => {
    it('toggles marks and keeps original draft unchanged', 0, () => {
      const base = createReviewDraft('wt-1', 'src/app.ets');
      const marked = toggleMark(base, 'same:1:1:0');
      expect(isMarked(base, 'same:1:1:0')).assertFalse();
      expect(isMarked(marked, 'same:1:1:0')).assertTrue();
      const unmarked = toggleMark(marked, 'same:1:1:0');
      expect(isMarked(unmarked, 'same:1:1:0')).assertFalse();
    });

    it('selects a line and removes selection with empty key', 0, () => {
      const base = createReviewDraft('wt-1', 'src/app.ets');
      const selected = selectLine(base, 'added:null:3:2');
      expect(selected.selectedKey).assertEqual('added:null:3:2');
      expect(selectLine(selected, '').selectedKey).assertEqual('');
    });

    it('sets, replaces and removes a line note', 0, () => {
      const base = createReviewDraft('wt-1', 'src/app.ets');
      const noted = setNote(base, 'k1', '这里需要判空');
      expect(noteOf(noted, 'k1')).assertEqual('这里需要判空');
      const replaced = setNote(noted, 'k1', '改成返回默认值');
      expect(noteOf(replaced, 'k1')).assertEqual('改成返回默认值');
      expect(noteOf(setNote(replaced, 'k1', ''), 'k1')).assertEqual('');
    });

    it('round trips through encode and decode', 0, () => {
      let draft = createReviewDraft('wt-1', 'src/app.ets');
      draft = selectLine(draft, 'added:null:3:2');
      draft = toggleMark(draft, 'added:null:3:2');
      draft = setNote(draft, 'added:null:3:2', '保留注释');
      const decoded = decodeReviewDraft(encodeReviewDraft(draft), 'wt-1', 'src/app.ets');
      expect(decoded.selectedKey).assertEqual('added:null:3:2');
      expect(isMarked(decoded, 'added:null:3:2')).assertTrue();
      expect(noteOf(decoded, 'added:null:3:2')).assertEqual('保留注释');
    });

    it('falls back to empty draft on bad input or other file', 0, () => {
      expect(decodeReviewDraft('not json', 'wt-1', 'a.ts').marked.length).assertEqual(0);
      const other = encodeReviewDraft(toggleMark(createReviewDraft('wt-1', 'b.ts'), 'k'));
      expect(decodeReviewDraft(other, 'wt-1', 'a.ts').marked.length).assertEqual(0);
    });
  });
}
