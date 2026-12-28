/**
 * 展示名工具（display names）：把 UUID、完整句柄、相对路径裁成人能读的短名，供各子页副标题与行副标复用。
 * 规则与工作区页一致：分支去 refs/heads/ 前缀，空分支取路径末段目录名，再退回 id 前 8 位；
 * 句柄与会话 id 取后 8 位；文件路径拆文件名与目录（无目录记为「根目录」）。
 */

import { WorktreeRow } from './workspace-models';

const BRANCH_PREFIX = 'refs/heads/';
const SHORT_ID_LENGTH = 8;
const ROOT_DIR_LABEL = '根目录';
const IMAGE_EXTENSIONS: string[] = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.svg', '.ico'];

/** 文件路径拆分结果：name 为文件名，dir 为所在目录（根目录固定为「根目录」）。 */
export interface FilePathParts {
  name: string;
  dir: string;
}

/** 去分支前缀：refs/heads/main → main，其它原样返回。 */
export function stripBranchPrefix(branch: string): string {
  const trimmed = branch.trim();
  return trimmed.indexOf(BRANCH_PREFIX) === 0 ? trimmed.substring(BRANCH_PREFIX.length) : trimmed;
}

/** 取 id 后 8 位（终端句柄、会话 id 的友好短名）；不足 8 位原样返回。 */
export function tailId(id: string): string {
  const trimmed = id.trim();
  return trimmed.length > SHORT_ID_LENGTH ? trimmed.substring(trimmed.length - SHORT_ID_LENGTH) : trimmed;
}

/** 取 id 前 8 位（工作区 id 的兜底短名，与工作区页 displayName 同规则）。 */
export function headId(id: string): string {
  const trimmed = id.trim();
  return trimmed.length > SHORT_ID_LENGTH ? trimmed.substring(0, SHORT_ID_LENGTH) : trimmed;
}

/** 会话在手机端的统一中文占位标题：不展示主机返回的英文原标题，固定「会话 + sessionId 后 8 位」。 */
export function sessionPlaceholderTitle(sessionId: string): string {
  const short = tailId(sessionId);
  return short.length > 0 ? '会话 ' + short : '未命名会话';
}

/** 工作区友好名：分支短名 → 路径末段目录名 → id 前 8 位。 */
export function friendlyWorktreeName(branch: string, path: string, id: string): string {
  const short = stripBranchPrefix(branch);
  if (short.length > 0) {
    return short;
  }
  const cleaned = path.trim().replace(/[\\/]+$/, '');
  const slash = Math.max(cleaned.lastIndexOf('/'), cleaned.lastIndexOf('\\'));
  const dir = slash >= 0 ? cleaned.substring(slash + 1) : cleaned;
  if (dir.length > 0) {
    return dir;
  }
  return headId(id);
}

/** 从 worktree.ps 行里按 id 取友好名；找不到返回空串，由页面决定兜底。 */
export function worktreeNameOf(rows: WorktreeRow[], id: string): string {
  const target = id.trim();
  if (target.length === 0) {
    return '';
  }
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].id === target) {
      return friendlyWorktreeName(rows[i].branch, rows[i].path, rows[i].id);
    }
  }
  return '';
}

/** 把相对路径拆成文件名与目录；没有斜杠时目录为「根目录」。 */
export function splitFileName(relativePath: string): FilePathParts {
  const cleaned = relativePath.trim();
  const slash = cleaned.lastIndexOf('/');
  if (slash < 0) {
    return { name: cleaned, dir: ROOT_DIR_LABEL };
  }
  const name = cleaned.substring(slash + 1);
  const dir = cleaned.substring(0, slash);
  return {
    name: name.length > 0 ? name : cleaned,
    dir: dir.length > 0 ? dir : ROOT_DIR_LABEL
  };
}

/** 文件类型标签：图片记为 IMG，其余统一记 DOC（列表左侧灰标签用）。 */
export function fileKindLabel(fileName: string): string {
  const lower = fileName.trim().toLowerCase();
  for (let i = 0; i < IMAGE_EXTENSIONS.length; i++) {
    const ext = IMAGE_EXTENSIONS[i];
    if (lower.length > ext.length && lower.lastIndexOf(ext) === lower.length - ext.length) {
      return 'IMG';
    }
  }
  return 'DOC';
}
