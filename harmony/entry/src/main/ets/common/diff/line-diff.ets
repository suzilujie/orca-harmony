/**
 * 行级差异（line diff）：给 git.diff 返回的原文与改后文本算出逐行增删改，供改动页渲染与批注定位。
 * 先剥掉公共前后缀（common prefix / suffix），中段用最长公共子序列（LCS）回溯；
 * 中段规模超过上限时不做 LCS，直接把中段记为整块删除加整块新增，避免大文件卡住界面。
 */

export type DiffLineKind = 'equal' | 'added' | 'removed';

export interface DiffLine {
  kind: DiffLineKind;
  text: string;
  oldLine: number | null;
  newLine: number | null;
}

export interface DiffSummary {
  added: number;
  removed: number;
  unchanged: number;
}

const MAX_LCS_CELLS = 1000000;

export function splitLines(text: string): string[] {
  if (text.length === 0) {
    return [];
  }
  const normalized = text.replace(/\r\n/g, '\n');
  const parts = normalized.split('\n');
  if (parts.length > 0 && parts[parts.length - 1] === '') {
    parts.pop();
  }
  return parts;
}

export function diffLines(originalText: string, modifiedText: string): DiffLine[] {
  const oldLines = splitLines(originalText);
  const newLines = splitLines(modifiedText);
  let prefix = 0;
  while (prefix < oldLines.length && prefix < newLines.length && oldLines[prefix] === newLines[prefix]) {
    prefix += 1;
  }
  let suffix = 0;
  while (suffix < oldLines.length - prefix && suffix < newLines.length - prefix &&
    oldLines[oldLines.length - 1 - suffix] === newLines[newLines.length - 1 - suffix]) {
    suffix += 1;
  }
  const result: DiffLine[] = [];
  for (let i = 0; i < prefix; i++) {
    result.push({ kind: 'equal', text: oldLines[i], oldLine: i + 1, newLine: i + 1 });
  }
  const oldMiddleStart = prefix;
  const oldMiddleEnd = oldLines.length - suffix;
  const newMiddleStart = prefix;
  const newMiddleEnd = newLines.length - suffix;
  const oldMiddleCount = oldMiddleEnd - oldMiddleStart;
  const newMiddleCount = newMiddleEnd - newMiddleStart;
  const middle = diffMiddle(oldLines, oldMiddleStart, oldMiddleEnd, newLines, newMiddleStart, newMiddleEnd);
  for (let i = 0; i < middle.length; i++) {
    result.push(middle[i]);
  }
  for (let i = 0; i < suffix; i++) {
    const oldIndex = oldMiddleEnd + i;
    const newIndex = newMiddleEnd + i;
    result.push({ kind: 'equal', text: oldLines[oldIndex], oldLine: oldIndex + 1, newLine: newIndex + 1 });
  }
  if (oldMiddleCount === 0 && newMiddleCount === 0 && result.length === 0) {
    return [];
  }
  return result;
}

export function summarizeDiff(lines: DiffLine[]): DiffSummary {
  let added = 0;
  let removed = 0;
  let unchanged = 0;
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].kind === 'added') {
      added += 1;
    } else if (lines[i].kind === 'removed') {
      removed += 1;
    } else {
      unchanged += 1;
    }
  }
  return { added: added, removed: removed, unchanged: unchanged };
}

function diffMiddle(
  oldLines: string[],
  oldStart: number,
  oldEnd: number,
  newLines: string[],
  newStart: number,
  newEnd: number
): DiffLine[] {
  const n = oldEnd - oldStart;
  const m = newEnd - newStart;
  if (n === 0 && m === 0) {
    return [];
  }
  if (n === 0 || m === 0 || n * m > MAX_LCS_CELLS) {
    const fallback: DiffLine[] = [];
    for (let i = 0; i < n; i++) {
      fallback.push({ kind: 'removed', text: oldLines[oldStart + i], oldLine: oldStart + i + 1, newLine: null });
    }
    for (let j = 0; j < m; j++) {
      fallback.push({ kind: 'added', text: newLines[newStart + j], oldLine: null, newLine: newStart + j + 1 });
    }
    return fallback;
  }
  const width = m + 1;
  const table: Int32Array = new Int32Array((n + 1) * width);
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      const index = i * width + j;
      if (oldLines[oldStart + i] === newLines[newStart + j]) {
        table[index] = table[(i + 1) * width + (j + 1)] + 1;
      } else {
        const down = table[(i + 1) * width + j];
        const right = table[i * width + (j + 1)];
        table[index] = down >= right ? down : right;
      }
    }
  }
  const out: DiffLine[] = [];
  let i = 0;
  let j = 0;
  while (i < n && j < m) {
    if (oldLines[oldStart + i] === newLines[newStart + j]) {
      out.push({ kind: 'equal', text: oldLines[oldStart + i], oldLine: oldStart + i + 1, newLine: newStart + j + 1 });
      i += 1;
      j += 1;
    } else if (table[(i + 1) * width + j] >= table[i * width + (j + 1)]) {
      out.push({ kind: 'removed', text: oldLines[oldStart + i], oldLine: oldStart + i + 1, newLine: null });
      i += 1;
    } else {
      out.push({ kind: 'added', text: newLines[newStart + j], oldLine: null, newLine: newStart + j + 1 });
      j += 1;
    }
  }
  while (i < n) {
    out.push({ kind: 'removed', text: oldLines[oldStart + i], oldLine: oldStart + i + 1, newLine: null });
    i += 1;
  }
  while (j < m) {
    out.push({ kind: 'added', text: newLines[newStart + j], oldLine: null, newLine: newStart + j + 1 });
    j += 1;
  }
  return out;
}
