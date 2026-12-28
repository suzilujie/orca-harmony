/**
 * 页面用到的 RPC 请求参数类型（rpc request params）：字段对齐主机端各参数的 zod schema。
 * 只列页面会用到的字段；可选字段未设置时不发，避免主机收到未预期的空值。
 */

export interface WorktreePsRequest {
  limit?: number;
}

export interface RepoListRequest {
  deferInlineIcons?: boolean;
}

export interface TerminalListRequest {
  worktree?: string;
  limit?: number;
  includePreview?: boolean;
}

export interface GitStatusRequest {
  worktree: string;
  includeLineStats?: boolean;
  includeUpstreamStatus?: boolean;
}

export interface GitDiffRequest {
  worktree: string;
  filePath: string;
  staged: boolean;
}

export interface TerminalAckOutputRequest {
  streamToken: string;
  units: number;
}

export interface TerminalNotificationSubscribeRequest {
  includeDesktopSuppressed: boolean;
}
