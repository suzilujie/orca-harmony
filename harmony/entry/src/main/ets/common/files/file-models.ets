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

/** 二进制文件拒绝码 binary_file 的统一提示文案，页面与映射函数共用。 */
export const BINARY_FILE_NOTICE = '二进制文件，不在手机上预览';

/** PDF 暂不支持手机端渲染时的统一提示文案。 */
export const PDF_FILE_NOTICE = 'PDF 文件，不在手机上预览';

/**
 * files.readPreview 回包解析结果：kind 取 image（base64 可解码）、pdf、binary（其它二进制）或 text（纯文本）。
 * 主机对可预览图片返回 { content: base64, isBinary: true, isImage: true, mimeType }，文本返回 utf8 content。
 */
export interface FileImagePreview {
  kind: string;
  base64: string;
  text: string;
  mimeType: string;
}

/** 解析 files.readPreview：只有 isImage 且 mimeType 为 image/* 且带内容才算可解码图片。 */
export function parseFileImagePreview(result: Object | null): FileImagePreview {
  const root = asRecord(result);
  if (root === null) {
    return { kind: 'binary', base64: '', text: '', mimeType: '' };
  }
  const content = root['content'];
  const rawMime = root['mimeType'];
  const contentText = typeof content === 'string' ? content : '';
  const mimeType = typeof rawMime === 'string' ? rawMime : '';
  const isBinary = root['isBinary'] === true;
  const isImage = root['isImage'] === true;
  if (isImage && mimeType.indexOf('image/') === 0 && contentText.length > 0) {
    return { kind: 'image', base64: contentText, text: '', mimeType: mimeType };
  }
  if (mimeType === 'application/pdf') {
    return { kind: 'pdf', base64: '', text: '', mimeType: mimeType };
  }
  if (isBinary || isImage) {
    return { kind: 'binary', base64: '', text: '', mimeType: mimeType };
  }
  return { kind: 'text', base64: '', text: contentText, mimeType: mimeType };
}

/**
 * 把 files.read 失败时的主机拒绝码翻成中文提示（二进制、过大两类不再直接暴露英文码），
 * 其它错误保留原因并加「读取失败：」前缀；空原因只给「读取失败」。
 */
export function describeFileReadError(message: string): string {
  const code = message.trim().toLowerCase();
  if (code === 'binary_file') {
    return BINARY_FILE_NOTICE;
  }
  if (code === 'file_too_large') {
    return '文件过大，不在手机上预览';
  }
  const reason = message.trim();
  return reason.length > 0 ? '读取失败：' + reason : '读取失败';
}
