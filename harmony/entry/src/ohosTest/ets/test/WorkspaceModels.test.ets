import { describe, it, expect } from '@ohos/hypium';
import {
  parseRepoList,
  parseTerminalList,
  parseWorktreePs
} from '../../../main/ets/common/workspace/workspace-models';

export default function workspaceModelsTest() {
  describe('WorkspaceModels', () => {
    it('parses_worktrees_and_repos', 0, () => {
      const worktrees = parseWorktreePs(JSON.parse(
        '{"worktrees":[{"worktreeId":"repo-1::/a","branch":"main","path":"/a","liveTerminalCount":2},' +
        '{"worktreeId":"repo-2::/b","branch":"dev","path":"/b"},{"branch":"no-id"}]}'
      ) as Object);
      expect(worktrees.length).assertEqual(2);
      expect(worktrees[0].id).assertEqual('repo-1::/a');
      expect(worktrees[0].liveTerminalCount).assertEqual(2);
      expect(worktrees[1].liveTerminalCount).assertEqual(0);

      const repos = parseRepoList(JSON.parse(
        '{"repos":[{"id":"r1","name":"orca","path":"/p"},{"id":"r2","path":"/q"},{"name":"skip"}]}'
      ) as Object);
      expect(repos.length).assertEqual(2);
      expect(repos[0].name).assertEqual('orca');
      expect(repos[1].name).assertEqual('r2');
      expect(parseWorktreePs(null).length).assertEqual(0);
    });

    it('parses_terminals_with_title_fallbacks', 0, () => {
      const terminals = parseTerminalList(JSON.parse(
        '{"terminals":[{"handle":"t1","paneTitle":"构建","title":"old","worktreeId":"w1","branch":"main",' +
        '"connected":true,"writable":true,"preview":"$ ls"},' +
        '{"handle":"t2","title":"zsh","connected":true,"writable":false},' +
        '{"handle":"t3"},{"title":"no-handle"}]}'
      ) as Object);
      expect(terminals.length).assertEqual(3);
      expect(terminals[0].title).assertEqual('构建');
      expect(terminals[0].connected).assertTrue();
      expect(terminals[1].title).assertEqual('zsh');
      expect(terminals[1].writable).assertFalse();
      expect(terminals[2].title).assertEqual('t3');
      expect(terminals[2].connected).assertFalse();
      expect(parseTerminalList(null).length).assertEqual(0);
    });
  });
}
