/**
 * 评审草稿（review draft）：记录当前文件里选中的差异行、已标注的行与行级批注文字。
 * 纯数据与纯函数：便于单元测试，也用于多端同步（distributedDataObject）时做序列化。
 * 行键（line key）沿用差异行的 kind + 旧行号 + 新行号 + 序号，跨端一致。
 */

export interface ReviewNote {
  key: string;
  text: string;
}

export interface ReviewDraft {
  worktree: string;
  filePath: string;
  selectedKey: string;
  marked: string[];
  notes: ReviewNote[];
}

export function createReviewDraft(worktree: string, filePath: string): ReviewDraft {
  return { worktree: worktree, filePath: filePath, selectedKey: '', marked: [], notes: [] };
}

export function isMarked(draft: ReviewDraft, key: string): boolean {
  return draft.marked.indexOf(key) >= 0;
}

export function noteOf(draft: ReviewDraft, key: string): string {
  for (let i = 0; i < draft.notes.length; i++) {
    if (draft.notes[i].key === key) {
      return draft.notes[i].text;
    }
  }
  return '';
}

/** 切换某行的标记（标注）状态，返回新草稿，原对象不变。 */
export function toggleMark(draft: ReviewDraft, key: string): ReviewDraft {
  const marked: string[] = [];
  let found = false;
  for (let i = 0; i < draft.marked.length; i++) {
    if (draft.marked[i] === key) {
      found = true;
    } else {
      marked.push(draft.marked[i]);
    }
  }
  if (!found) {
    marked.push(key);
  }
  return {
    worktree: draft.worktree,
    filePath: draft.filePath,
    selectedKey: draft.selectedKey,
    marked: marked,
    notes: draft.notes.slice()
  };
}

/** 选中某一行（空串表示取消选中），返回新草稿。 */
export function selectLine(draft: ReviewDraft, key: string): ReviewDraft {
  return {
    worktree: draft.worktree,
    filePath: draft.filePath,
    selectedKey: key,
    marked: draft.marked.slice(),
    notes: draft.notes.slice()
  };
}

/** 给某行写批注；文字为空表示删除该行批注，返回新草稿。 */
export function setNote(draft: ReviewDraft, key: string, text: string): ReviewDraft {
  const notes: ReviewNote[] = [];
  let replaced = false;
  for (let i = 0; i < draft.notes.length; i++) {
    const note = draft.notes[i];
    if (note.key === key) {
      if (text.length > 0) {
        notes.push({ key: key, text: text });
        replaced = true;
      }
    } else {
      notes.push(note);
    }
  }
  if (!replaced && text.length > 0) {
    notes.push({ key: key, text: text });
  }
  return {
    worktree: draft.worktree,
    filePath: draft.filePath,
    selectedKey: draft.selectedKey,
    marked: draft.marked.slice(),
    notes: notes
  };
}

/** 序列化成紧凑 JSON 字符串，供本地持久化与分布式数据对象同步使用。 */
export function encodeReviewDraft(draft: ReviewDraft): string {
  const notes: ReviewNote[] = [];
  for (let i = 0; i < draft.notes.length; i++) {
    notes.push({ key: draft.notes[i].key, text: draft.notes[i].text });
  }
  return JSON.stringify({
    worktree: draft.worktree,
    filePath: draft.filePath,
    selectedKey: draft.selectedKey,
    marked: draft.marked,
    notes: notes
  } as ReviewDraft);
}

function asRecord(value: Object | null): Record<string, Object | null> | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object | null>;
}

function readString(map: Record<string, Object | null>, key: string): string {
  const value = map[key];
  return typeof value === 'string' ? value : '';
}

/** 解析序列化草稿；内容缺失或格式不对时返回只带工作区与文件路径的空草稿。 */
export function decodeReviewDraft(raw: string, worktree: string, filePath: string): ReviewDraft {
  const empty = createReviewDraft(worktree, filePath);
  if (raw.length === 0) {
    return empty;
  }
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(raw) as Object;
  } catch (error) {
    return empty;
  }
  const root = asRecord(parsed);
  if (root === null) {
    return empty;
  }
  const marked: string[] = [];
  const rawMarked = root['marked'];
  if (Array.isArray(rawMarked)) {
    const items = rawMarked as Object[];
    for (let i = 0; i < items.length; i++) {
      if (typeof items[i] === 'string') {
        marked.push(items[i] as string);
      }
    }
  }
  const notes: ReviewNote[] = [];
  const rawNotes = root['notes'];
  if (Array.isArray(rawNotes)) {
    const items = rawNotes as Object[];
    for (let i = 0; i < items.length; i++) {
      const noteMap = asRecord(items[i]);
      if (noteMap === null) {
        continue;
      }
      const key = readString(noteMap, 'key');
      const text = readString(noteMap, 'text');
      if (key.length > 0 && text.length > 0) {
        notes.push({ key: key, text: text });
      }
    }
  }
  const draftWorktree = readString(root, 'worktree');
  const draftFile = readString(root, 'filePath');
  if (draftFile.length > 0 && draftFile !== filePath) {
    return empty;
  }
  return {
    worktree: draftWorktree.length > 0 ? draftWorktree : worktree,
    filePath: filePath,
    selectedKey: readString(root, 'selectedKey'),
    marked: marked,
    notes: notes
  };
}
