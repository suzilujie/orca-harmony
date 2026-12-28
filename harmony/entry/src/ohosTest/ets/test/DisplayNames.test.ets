import { describe, it, expect } from '@ohos/hypium';
import {
  fileKindLabel,
  friendlyWorktreeName,
  headId,
  sessionPlaceholderTitle,
  splitFileName,
  stripBranchPrefix,
  tailId,
  worktreeNameOf
} from '../../../main/ets/common/workspace/display-names';
import { WorktreeRow } from '../../../main/ets/common/workspace/workspace-models';

export default function displayNamesTest() {
  describe('DisplayNames', () => {
    it('strips_branch_prefix_and_shortens_ids', 0, () => {
      expect(stripBranchPrefix('refs/heads/main')).assertEqual('main');
      expect(stripBranchPrefix(' origin/dev ')).assertEqual('origin/dev');
      expect(stripBranchPrefix('')).assertEqual('');
      expect(tailId('term_8b7c38e4-41d4-4b86-a151-1eaa7b25a357')).assertEqual('7b25a357');
      expect(tailId('short')).assertEqual('short');
      expect(headId('a9348f36-4171-472e-8af0-334e05638221')).assertEqual('a9348f36');
      expect(headId('')).assertEqual('');
    });

    it('picks_friendly_worktree_name_by_priority', 0, () => {
      expect(friendlyWorktreeName('refs/heads/main', '/a/b', 'id-12345678')).assertEqual('main');
      expect(friendlyWorktreeName('', '/Users/x/Home/', 'id-12345678')).assertEqual('Home');
      expect(friendlyWorktreeName('', 'C:\\Users\\x\\Home', 'id-12345678')).assertEqual('Home');
      expect(friendlyWorktreeName('', '', 'a9348f36-4171')).assertEqual('a9348f36');
    });

    it('finds_worktree_name_in_rows', 0, () => {
      const rows: WorktreeRow[] = [
        { id: 'repo-1::/a', branch: 'refs/heads/main', path: '/a', liveTerminalCount: 1 },
        { id: 'repo-2::/b', branch: '', path: '/Users/x/Home', liveTerminalCount: 0 }
      ];
      expect(worktreeNameOf(rows, 'repo-1::/a')).assertEqual('main');
      expect(worktreeNameOf(rows, 'repo-2::/b')).assertEqual('Home');
      expect(worktreeNameOf(rows, 'missing')).assertEqual('');
      expect(worktreeNameOf(rows, '')).assertEqual('');
    });

    it('splits_file_paths_into_name_and_dir', 0, () => {
      const rootFile = splitFileName('README.md');
      expect(rootFile.name).assertEqual('README.md');
      expect(rootFile.dir).assertEqual('根目录');
      const nested = splitFileName('src/pages/ChatPage.ets');
      expect(nested.name).assertEqual('ChatPage.ets');
      expect(nested.dir).assertEqual('src/pages');
      const leading = splitFileName('/abs/file.txt');
      expect(leading.name).assertEqual('file.txt');
      expect(leading.dir).assertEqual('/abs');
      expect(splitFileName('').name).assertEqual('');
    });

    it('builds_session_placeholder_title_in_chinese', 0, () => {
      expect(sessionPlaceholderTitle('sess_9f2c18ab-4b10-4a8e-9f31-66890090ec2616')).assertEqual('会话 90ec2616');
      expect(sessionPlaceholderTitle('short')).assertEqual('会话 short');
      expect(sessionPlaceholderTitle('')).assertEqual('未命名会话');
    });

    it('labels_images_and_documents', 0, () => {
      expect(fileKindLabel('sokoban.html')).assertEqual('DOC');
      expect(fileKindLabel('README.md')).assertEqual('DOC');
      expect(fileKindLabel('logo.png')).assertEqual('IMG');
      expect(fileKindLabel('Photo.JPEG')).assertEqual('IMG');
      expect(fileKindLabel('png')).assertEqual('DOC');
      expect(fileKindLabel('archive.tar.gz')).assertEqual('DOC');
    });
  });
}
