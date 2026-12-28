/**
 * 工作区模型（workspace models）：把 worktree.ps、repo.list、terminal.list 的结果解析成页面用的行对象。
 * 字段名按主机契约 runtime-terminal-contracts.ts 与 repo/worktree 列表，缺失字段给默认值而不是抛错。
 */

type JsonMap = Record<string, Object | null>;

export interface WorktreeRow {
  id: string;
  branch: string;
  path: string;
  liveTerminalCount: number;
}

export interface RepoRow {
  id: string;
  name: string;
  path: string;
}

export interface TerminalRow {
  handle: string;
  title: string;
  worktreeId: string;
  branch: string;
  connected: boolean;
  writable: boolean;
  preview: string;
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readString(map: JsonMap, key: string): string {
  const value = map[key];
  return typeof value === 'string' ? value as string : '';
}

function readOptionalString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' && (value as string).length > 0 ? value as string : null;
}

function readNumber(map: JsonMap, key: string): number {
  const value = map[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : 0;
}

function readBoolean(map: JsonMap, key: string): boolean {
  return map[key] === true;
}

function readArray(map: JsonMap, key: string): Object[] {
  const value = map[key];
  return Array.isArray(value) ? value as Object[] : [];
}

/** 解析 worktree.ps 结果；没有 worktrees 数组时返回空列表。 */
export function parseWorktreePs(result: Object | null): WorktreeRow[] {
  const root = asJsonMap(result);
  if (root === null) {
    return [];
  }
  const list = readArray(root, 'worktrees');
  const rows: WorktreeRow[] = [];
  for (let i = 0; i < list.length; i++) {
    const map = asJsonMap(list[i]);
    if (map === null) {
      continue;
    }
    const id = readString(map, 'worktreeId');
    if (id.length === 0) {
      continue;
    }
    rows.push({
      id: id,
      branch: readString(map, 'branch'),
      path: readString(map, 'path'),
      liveTerminalCount: readNumber(map, 'liveTerminalCount')
    });
  }
  return rows;
}

/** 解析 repo.list 结果。 */
export function parseRepoList(result: Object | null): RepoRow[] {
  const root = asJsonMap(result);
  if (root === null) {
    return [];
  }
  const list = readArray(root, 'repos');
  const rows: RepoRow[] = [];
  for (let i = 0; i < list.length; i++) {
    const map = asJsonMap(list[i]);
    if (map === null) {
      continue;
    }
    const id = readString(map, 'id');
    if (id.length === 0) {
      continue;
    }
    const name = readOptionalString(map, 'name');
    rows.push({
      id: id,
      name: name !== null ? name : id,
      path: readString(map, 'path')
    });
  }
  return rows;
}

/** 解析 terminal.list 结果；标题优先 paneTitle，其次 title，都没有则用 handle。 */
export function parseTerminalList(result: Object | null): TerminalRow[] {
  const root = asJsonMap(result);
  if (root === null) {
    return [];
  }
  const list = readArray(root, 'terminals');
  const rows: TerminalRow[] = [];
  for (let i = 0; i < list.length; i++) {
    const map = asJsonMap(list[i]);
    if (map === null) {
      continue;
    }
    const handle = readString(map, 'handle');
    if (handle.length === 0) {
      continue;
    }
    const paneTitle = readOptionalString(map, 'paneTitle');
    const title = readOptionalString(map, 'title');
    const label = paneTitle !== null ? paneTitle : (title !== null ? title : handle);
    rows.push({
      handle: handle,
      title: label,
      worktreeId: readString(map, 'worktreeId'),
      branch: readString(map, 'branch'),
      connected: readBoolean(map, 'connected'),
      writable: readBoolean(map, 'writable'),
      preview: readString(map, 'preview')
    });
  }
  return rows;
}
