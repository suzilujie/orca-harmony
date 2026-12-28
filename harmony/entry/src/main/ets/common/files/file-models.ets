/**
 * 文件列表与预览回包的解析：files.list 只取带 relativePath 的条目，
 * files.read 取正文、截断标记与二进制标记；字段缺失时安全回退。
 */

export interface FilePreviewData {
  content: string;
  truncated: boolean;
  isBinary: boolean;
}

function asRecord(value: Object | null): Record<string, Object | null> | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object | null>;
}

/** 解析 files.list：只保留带 relativePath 的条目 */
export function parseFilePaths(result: Object | null): string[] {
  const root = asRecord(result);
  if (root === null) {
    return [];
  }
  const raw = root['files'];
  if (!Array.isArray(raw)) {
    return [];
  }
  const paths: string[] = [];
  const files = raw as Object[];
  for (let i = 0; i < files.length; i++) {
    const entry = asRecord(files[i]);
    if (entry === null) {
      continue;
    }
    const relativePath = entry['relativePath'];
    if (typeof relativePath === 'string' && relativePath.length > 0) {
      paths.push(relativePath);
    }
  }
  return paths;
}

/** 解析 files.read：内容、是否被截断、是否二进制 */
export function parseFilePreview(result: Object | null): FilePreviewData {
  const root = asRecord(result);
  if (root === null) {
    return { content: '', truncated: false, isBinary: false };
  }
  const content = root['content'];
  return {
    content: typeof content === 'string' ? content : '',
    truncated: root['truncated'] === true,
    isBinary: root['isBinary'] === true
  };
}
