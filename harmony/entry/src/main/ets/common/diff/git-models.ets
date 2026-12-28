/**
 * Git 结果模型（git result models）：解析 git.status 与 git.diff 的返回，供改动页与文件批注使用。
 * git.status 取 entries（path、status、area、oldPath、added、removed）以及 branch 与 readError；
 * git.diff 取 kind（text/binary）、originalContent 与 modifiedContent。
 */

type JsonMap = Record<string, Object | null>;

export interface ChangedFile {
  path: string;
  status: string;
  area: string;
  oldPath: string | null;
  added: number | null;
  removed: number | null;
}

export interface GitStatusSummary {
  branch: string | null;
  entries: ChangedFile[];
  readError: string | null;
}

export interface FileDiffContent {
  kind: string;
  originalContent: string;
  modifiedContent: string;
  mimeType: string | null;
  tooLarge: boolean;
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' ? value as string : null;
}

function readNumberOrNull(map: JsonMap, key: string): number | null {
  const value = map[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

/** 解析 git.status 结果；entries 里缺 path 的行跳过。 */
export function parseGitStatus(result: Object | null): GitStatusSummary {
  const root = asJsonMap(result);
  if (root === null) {
    return { branch: null, entries: [], readError: null };
  }
  const list = root['entries'];
  const entries: ChangedFile[] = [];
  if (Array.isArray(list)) {
    const items = list as Object[];
    for (let i = 0; i < items.length; i++) {
      const map = asJsonMap(items[i]);
      if (map === null) {
        continue;
      }
      const path = readString(map, 'path');
      if (path === null || path.length === 0) {
        continue;
      }
      const status = readString(map, 'status');
      const area = readString(map, 'area');
      entries.push({
        path: path,
        status: status !== null ? status : 'modified',
        area: area !== null ? area : 'unstaged',
        oldPath: readString(map, 'oldPath'),
        added: readNumberOrNull(map, 'added'),
        removed: readNumberOrNull(map, 'removed')
      });
    }
  }
  return {
    branch: readString(root, 'branch'),
    entries: entries,
    readError: readString(root, 'readError')
  };
}

/** 解析 git.diff 结果；缺 kind 视为没法展示。 */
export function parseGitDiff(result: Object | null): FileDiffContent | null {
  const root = asJsonMap(result);
  if (root === null) {
    return null;
  }
  const kind = readString(root, 'kind');
  if (kind !== 'text' && kind !== 'binary') {
    return null;
  }
  const original = readString(root, 'originalContent');
  const modified = readString(root, 'modifiedContent');
  return {
    kind: kind,
    originalContent: original !== null ? original : '',
    modifiedContent: modified !== null ? modified : '',
    mimeType: readString(root, 'mimeType'),
    tooLarge: root['tooLarge'] === true
  };
}
