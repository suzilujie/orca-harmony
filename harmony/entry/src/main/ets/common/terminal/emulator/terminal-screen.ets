/**
 * 终端屏幕缓冲区（terminal screen buffer）：主屏幕 + 备用屏幕、滚动回看（scrollback）、
 * 光标与保存光标、滚动区域（scroll region）、制表位、模式开关与文本编辑操作。
 * 与 VT 解析解耦：解析器只调用这里的写入/移动/擦除/滚动方法，便于单独测试。
 */

import {
  SavedTerminalCursor,
  TERMINAL_DEFAULT_STYLE,
  TERMINAL_COLOR_DEFAULT,
  TerminalCell,
  TerminalLine,
  TerminalModes,
  TerminalStyle
} from './terminal-types';

export const DEFAULT_TERMINAL_COLS: number = 80;
export const DEFAULT_TERMINAL_ROWS: number = 24;
export const DEFAULT_SCROLLBACK_LIMIT: number = 1000;

export class TerminalScreen {
  cols: number;
  rows: number;
  readonly scrollbackLimit: number;
  readonly scrollback: TerminalLine[] = [];
  readonly modes: TerminalModes = new TerminalModes();
  currentStyle: TerminalStyle = TERMINAL_DEFAULT_STYLE;
  cursorRow: number = 0;
  cursorCol: number = 0;
  pendingWrap: boolean = false;
  scrollTop: number = 0;
  scrollBottom: number;
  tabStops: boolean[] = [];
  private mainLines: TerminalLine[] = [];
  private altLines: TerminalLine[] = [];
  private readonly savedCursor: SavedTerminalCursor = new SavedTerminalCursor();

  constructor(cols: number = DEFAULT_TERMINAL_COLS, rows: number = DEFAULT_TERMINAL_ROWS,
    scrollbackLimit: number = DEFAULT_SCROLLBACK_LIMIT) {
    this.cols = Math.max(1, Math.floor(cols));
    this.rows = Math.max(1, Math.floor(rows));
    this.scrollbackLimit = Math.max(0, Math.floor(scrollbackLimit));
    this.scrollBottom = this.rows - 1;
    this.mainLines = this.createLines(this.rows, this.cols, TERMINAL_DEFAULT_STYLE);
    this.altLines = this.createLines(this.rows, this.cols, TERMINAL_DEFAULT_STYLE);
    this.resetTabStops();
  }

  /** RIS / 新快照前清空全部状态。 */
  reset(): void {
    this.modes.reset();
    this.scrollback.length = 0;
    this.mainLines = this.createLines(this.rows, this.cols, TERMINAL_DEFAULT_STYLE);
    this.altLines = this.createLines(this.rows, this.cols, TERMINAL_DEFAULT_STYLE);
    this.currentStyle = TERMINAL_DEFAULT_STYLE;
    this.cursorRow = 0;
    this.cursorCol = 0;
    this.pendingWrap = false;
    this.scrollTop = 0;
    this.scrollBottom = this.rows - 1;
    this.savedCursor.copy(0, 0, TERMINAL_DEFAULT_STYLE, true, false);
    this.resetTabStops();
  }

  isAlternateScreen(): boolean {
    return this.modes.alternateScreen;
  }

  isCursorVisible(): boolean {
    return this.modes.cursorVisible;
  }

  getActiveLines(): TerminalLine[] {
    return this.modes.alternateScreen ? this.altLines : this.mainLines;
  }

  getLine(row: number): TerminalLine {
    const lines = this.getActiveLines();
    return lines[Math.max(0, Math.min(this.rows - 1, row))];
  }

  /** 备用屏幕不暴露滚动回看，视口只含当前屏幕。 */
  getScrollbackCount(): number {
    return this.modes.alternateScreen ? 0 : this.scrollback.length;
  }

  getViewportLineCount(): number {
    return this.getScrollbackCount() + this.rows;
  }

  getViewportLine(index: number): TerminalLine {
    const sb = this.getScrollbackCount();
    if (index < sb) {
      return this.scrollback[Math.max(0, index)];
    }
    const lines = this.getActiveLines();
    return lines[Math.max(0, Math.min(this.rows - 1, index - sb))];
  }

  /** 光标在视口中的全局行号（用于滚动回看里的光标渲染定位）。 */
  getCursorViewportIndex(): number {
    return this.getScrollbackCount() + this.cursorRow;
  }

  resize(cols: number, rows: number): void {
    const newCols = Math.max(1, Math.floor(cols));
    const newRows = Math.max(1, Math.floor(rows));
    if (newCols === this.cols && newRows === this.rows) {
      return;
    }
    this.resizeLineWidths(this.scrollback, newCols);
    this.mainLines = this.resizeBuffer(this.mainLines, newCols, newRows);
    this.altLines = this.resizeBuffer(this.altLines, newCols, newRows);
    this.cols = newCols;
    this.rows = newRows;
    const oldStops = this.tabStops;
    const nextStops: boolean[] = [];
    for (let c = 0; c < newCols; c++) {
      nextStops.push(c < oldStops.length ? oldStops[c] : (c > 0 && c % 8 === 0));
    }
    this.tabStops = nextStops;
    this.cursorRow = Math.min(this.cursorRow, newRows - 1);
    this.cursorCol = Math.min(this.cursorCol, newCols - 1);
    this.scrollTop = 0;
    this.scrollBottom = newRows - 1;
    this.pendingWrap = false;
  }

  // ---- 文本写入 ----

  /** 写入一个打印字符；width=2 时占两格，width=0 时作为组合符并入前一格。 */
  putChar(char: string, width: number, style: TerminalStyle): void {
    if (width === 0) {
      this.combineWithPrevious(char);
      return;
    }
    if (this.pendingWrap) {
      if (this.modes.autoWrap) {
        this.getLine(this.cursorRow).wrapped = true;
        this.cursorCol = 0;
        this.lineFeed();
      } else {
        this.pendingWrap = false;
      }
    }
    if (width === 2 && this.cursorCol === this.cols - 1) {
      if (this.modes.autoWrap) {
        this.getLine(this.cursorRow).wrapped = true;
        this.cursorCol = 0;
        this.lineFeed();
      } else {
        this.clearCell(this.getLine(this.cursorRow), this.cursorCol, style);
        return;
      }
    }
    if (this.modes.insertMode) {
      this.insertBlankCells(this.getLine(this.cursorRow), this.cursorCol, width);
    }
    const line = this.getLine(this.cursorRow);
    this.clearCell(line, this.cursorCol, style);
    if (width === 2) {
      this.clearCell(line, this.cursorCol + 1, style);
      line.cells[this.cursorCol] = new TerminalCell(char, style, 2);
      line.cells[this.cursorCol + 1] = TerminalCell.continuation(style);
      if (this.cursorCol + 2 >= this.cols) {
        this.cursorCol = this.cols - 1;
        this.pendingWrap = this.modes.autoWrap;
      } else {
        this.cursorCol += 2;
      }
    } else {
      line.cells[this.cursorCol] = new TerminalCell(char, style, 1);
      if (this.cursorCol >= this.cols - 1) {
        this.cursorCol = this.cols - 1;
        this.pendingWrap = this.modes.autoWrap;
      } else {
        this.cursorCol += 1;
      }
    }
  }

  private combineWithPrevious(char: string): void {
    const col = this.pendingWrap ? this.cursorCol : this.cursorCol - 1;
    if (col < 0 || col >= this.cols) {
      return;
    }
    const line = this.getLine(this.cursorRow);
    const target = line.cells[col].isContinuation() && col > 0 ? col - 1 : col;
    const cell = line.cells[target];
    if (cell.char.length < 16) {
      cell.char = cell.char + char;
    }
  }

  carriageReturn(): void {
    this.cursorCol = 0;
    this.pendingWrap = false;
  }

  backspace(): void {
    if (this.cursorCol > 0) {
      this.cursorCol -= 1;
    }
    this.pendingWrap = false;
  }

  tab(): void {
    let next = -1;
    for (let c = this.cursorCol + 1; c < this.cols; c++) {
      if (this.tabStops[c]) {
        next = c;
        break;
      }
    }
    this.cursorCol = next >= 0 ? next : this.cols - 1;
    this.pendingWrap = false;
  }

  lineFeed(): void {
    if (this.cursorRow === this.scrollBottom) {
      this.scrollUp(1);
    } else if (this.cursorRow < this.rows - 1) {
      this.cursorRow += 1;
    }
    this.pendingWrap = false;
  }

  reverseIndex(): void {
    if (this.cursorRow === this.scrollTop) {
      this.scrollDown(1);
    } else if (this.cursorRow > 0) {
      this.cursorRow -= 1;
    }
    this.pendingWrap = false;
  }

  // ---- 光标 ----

  setCursorPosition(row1: number, col1: number): void {
    let row = row1 - 1;
    if (this.modes.originMode) {
      row = this.scrollTop + Math.max(0, row);
      row = Math.max(this.scrollTop, Math.min(this.scrollBottom, row));
    } else {
      row = Math.max(0, Math.min(this.rows - 1, row));
    }
    this.cursorRow = row;
    this.cursorCol = Math.max(0, Math.min(this.cols - 1, col1 - 1));
    this.pendingWrap = false;
  }

  moveCursor(deltaRow: number, deltaCol: number): void {
    const minRow = this.modes.originMode ? this.scrollTop : 0;
    const maxRow = this.modes.originMode ? this.scrollBottom : this.rows - 1;
    this.cursorRow = Math.max(minRow, Math.min(maxRow, this.cursorRow + deltaRow));
    this.cursorCol = Math.max(0, Math.min(this.cols - 1, this.cursorCol + deltaCol));
    this.pendingWrap = false;
  }

  setCursorCol(col1: number): void {
    this.cursorCol = Math.max(0, Math.min(this.cols - 1, col1 - 1));
    this.pendingWrap = false;
  }

  setCursorRow(row1: number): void {
    if (this.modes.originMode) {
      this.cursorRow = Math.max(this.scrollTop, Math.min(this.scrollBottom, this.scrollTop + row1 - 1));
    } else {
      this.cursorRow = Math.max(0, Math.min(this.rows - 1, row1 - 1));
    }
    this.pendingWrap = false;
  }

  saveCursor(): void {
    this.savedCursor.copy(this.cursorRow, this.cursorCol, this.currentStyle,
      this.modes.autoWrap, this.modes.originMode);
  }

  restoreCursor(): void {
    const saved = this.savedCursor;
    this.cursorRow = Math.max(0, Math.min(this.rows - 1, saved.row));
    this.cursorCol = Math.max(0, Math.min(this.cols - 1, saved.col));
    this.currentStyle = saved.style;
    this.modes.autoWrap = saved.autoWrap;
    this.modes.originMode = saved.originMode;
    this.pendingWrap = false;
  }

  // ---- 擦除、插入与删除 ----

  eraseInDisplay(mode: number): void {
    const lines = this.getActiveLines();
    if (mode === 0) {
      this.clearLineRange(this.getLine(this.cursorRow), this.cursorCol, this.cols, this.currentStyle);
      for (let r = this.cursorRow + 1; r < this.rows; r++) {
        this.clearLineRange(lines[r], 0, this.cols, this.currentStyle);
      }
    } else if (mode === 1) {
      for (let r = 0; r < this.cursorRow; r++) {
        this.clearLineRange(lines[r], 0, this.cols, this.currentStyle);
      }
      this.clearLineRange(this.getLine(this.cursorRow), 0, this.cursorCol + 1, this.currentStyle);
    } else if (mode === 2 || mode === 3) {
      for (let r = 0; r < this.rows; r++) {
        this.clearLineRange(lines[r], 0, this.cols, this.currentStyle);
      }
      if (mode === 3) {
        this.scrollback.length = 0;
      }
    }
  }

  eraseInLine(mode: number): void {
    const line = this.getLine(this.cursorRow);
    if (mode === 0) {
      this.clearLineRange(line, this.cursorCol, this.cols, this.currentStyle);
    } else if (mode === 1) {
      this.clearLineRange(line, 0, this.cursorCol + 1, this.currentStyle);
    } else if (mode === 2) {
      this.clearLineRange(line, 0, this.cols, this.currentStyle);
    }
  }

  eraseChars(count: number): void {
    const line = this.getLine(this.cursorRow);
    this.clearLineRange(line, this.cursorCol, Math.min(this.cols, this.cursorCol + Math.max(1, count)),
      this.currentStyle);
  }

  insertChars(count: number): void {
    const n = Math.max(1, Math.min(count, this.cols - this.cursorCol));
    this.insertBlankCells(this.getLine(this.cursorRow), this.cursorCol, n);
    this.pendingWrap = false;
  }

  deleteChars(count: number): void {
    const line = this.getLine(this.cursorRow);
    const n = Math.max(1, Math.min(count, this.cols - this.cursorCol));
    const next: TerminalCell[] = [];
    for (let c = 0; c < this.cursorCol; c++) {
      next.push(line.cells[c]);
    }
    for (let c = this.cursorCol + n; c < this.cols; c++) {
      next.push(line.cells[c]);
    }
    while (next.length < this.cols) {
      next.push(TerminalCell.blank(this.currentStyle));
    }
    this.repairLineCells(next);
    line.cells = next;
    this.pendingWrap = false;
  }

  insertLines(count: number): void {
    if (this.cursorRow < this.scrollTop || this.cursorRow > this.scrollBottom) {
      return;
    }
    const n = Math.max(1, Math.min(count, this.scrollBottom - this.cursorRow + 1));
    const lines = this.getActiveLines();
    for (let i = 0; i < n; i++) {
      lines.splice(this.scrollBottom, 1);
      lines.splice(this.cursorRow, 0, new TerminalLine(this.cols, this.currentStyle));
    }
    this.pendingWrap = false;
  }

  deleteLines(count: number): void {
    if (this.cursorRow < this.scrollTop || this.cursorRow > this.scrollBottom) {
      return;
    }
    const n = Math.max(1, Math.min(count, this.scrollBottom - this.cursorRow + 1));
    const lines = this.getActiveLines();
    for (let i = 0; i < n; i++) {
      lines.splice(this.cursorRow, 1);
      lines.splice(this.scrollBottom, 0, new TerminalLine(this.cols, this.currentStyle));
    }
    this.pendingWrap = false;
  }

  // ---- 滚动与滚动区域 ----

  scrollUp(count: number): void {
    const regionHeight = this.scrollBottom - this.scrollTop + 1;
    const n = Math.max(1, Math.min(count, regionHeight));
    const lines = this.getActiveLines();
    if (!this.modes.alternateScreen && this.scrollTop === 0 && this.scrollBottom === this.rows - 1) {
      for (let i = 0; i < n; i++) {
        const removed = lines.shift();
        if (removed !== undefined && this.scrollbackLimit > 0) {
          this.scrollback.push(removed);
          while (this.scrollback.length > this.scrollbackLimit) {
            this.scrollback.shift();
          }
        }
        lines.push(new TerminalLine(this.cols, this.currentStyle));
      }
      return;
    }
    for (let i = 0; i < n; i++) {
      lines.splice(this.scrollTop, 1);
      lines.splice(this.scrollBottom, 0, new TerminalLine(this.cols, this.currentStyle));
    }
  }

  scrollDown(count: number): void {
    const regionHeight = this.scrollBottom - this.scrollTop + 1;
    const n = Math.max(1, Math.min(count, regionHeight));
    const lines = this.getActiveLines();
    for (let i = 0; i < n; i++) {
      lines.splice(this.scrollBottom, 1);
      lines.splice(this.scrollTop, 0, new TerminalLine(this.cols, this.currentStyle));
    }
  }

  setScrollRegion(top1: number, bottom1: number): void {
    const top = top1 - 1;
    const bottom = Math.min(this.rows, bottom1) - 1;
    if (top < 0 || bottom >= this.rows || top >= bottom) {
      this.scrollTop = 0;
      this.scrollBottom = this.rows - 1;
    } else {
      this.scrollTop = top;
      this.scrollBottom = bottom;
    }
    this.cursorRow = this.modes.originMode ? this.scrollTop : 0;
    this.cursorCol = 0;
    this.pendingWrap = false;
  }

  setTabStop(): void {
    if (this.cursorCol >= 0 && this.cursorCol < this.cols) {
      this.tabStops[this.cursorCol] = true;
    }
  }

  clearTabStops(mode: number): void {
    if (mode === 0) {
      if (this.cursorCol >= 0 && this.cursorCol < this.cols) {
        this.tabStops[this.cursorCol] = false;
      }
    } else if (mode === 3) {
      for (let c = 0; c < this.cols; c++) {
        this.tabStops[c] = false;
      }
    }
  }

  // ---- 备用屏幕 ----

  enterAlternateScreen(clear: boolean, saveCursor: boolean): void {
    if (this.modes.alternateScreen) {
      return;
    }
    if (saveCursor) {
      this.saveCursor();
    }
    this.modes.alternateScreen = true;
    if (clear) {
      this.altLines = this.createLines(this.rows, this.cols, this.currentStyle);
    }
    this.cursorRow = 0;
    this.cursorCol = 0;
    this.scrollTop = 0;
    this.scrollBottom = this.rows - 1;
    this.pendingWrap = false;
  }

  exitAlternateScreen(clear: boolean, restoreCursor: boolean): void {
    if (!this.modes.alternateScreen) {
      return;
    }
    if (clear) {
      this.altLines = this.createLines(this.rows, this.cols, this.currentStyle);
    }
    this.modes.alternateScreen = false;
    this.scrollTop = 0;
    this.scrollBottom = this.rows - 1;
    this.pendingWrap = false;
    if (restoreCursor) {
      this.restoreCursor();
    } else {
      this.cursorRow = Math.min(this.cursorRow, this.rows - 1);
      this.cursorCol = Math.min(this.cursorCol, this.cols - 1);
    }
  }

  // ---- 内部辅助 ----

  private createLines(rows: number, cols: number, style: TerminalStyle): TerminalLine[] {
    const lines: TerminalLine[] = [];
    for (let r = 0; r < rows; r++) {
      lines.push(new TerminalLine(cols, style));
    }
    return lines;
  }

  private resetTabStops(): void {
    const stops: boolean[] = [];
    for (let c = 0; c < this.cols; c++) {
      stops.push(c > 0 && c % 8 === 0);
    }
    this.tabStops = stops;
  }

  private resizeBuffer(lines: TerminalLine[], cols: number, rows: number): TerminalLine[] {
    const resized = lines.slice(0, rows);
    for (let r = 0; r < resized.length; r++) {
      this.resizeLine(resized[r], cols);
    }
    while (resized.length < rows) {
      resized.push(new TerminalLine(cols, TERMINAL_DEFAULT_STYLE));
    }
    return resized;
  }

  private resizeLineWidths(lines: TerminalLine[], cols: number): void {
    for (let r = 0; r < lines.length; r++) {
      this.resizeLine(lines[r], cols);
    }
  }

  private resizeLine(line: TerminalLine, cols: number): void {
    while (line.cells.length < cols) {
      line.cells.push(TerminalCell.blank(TERMINAL_DEFAULT_STYLE));
    }
    if (line.cells.length > cols) {
      line.cells = line.cells.slice(0, cols);
    }
    this.repairLineCells(line.cells);
  }

  /** 修复被截断或覆盖破坏的宽字符对。 */
  private repairLineCells(cells: TerminalCell[]): void {
    for (let c = 0; c < cells.length; c++) {
      const cell = cells[c];
      if (cell.width === 2) {
        if (c + 1 < cells.length) {
          if (!cells[c + 1].isContinuation()) {
            cells[c + 1] = TerminalCell.continuation(cell.style);
          }
          c += 1;
        } else {
          cells[c] = TerminalCell.blank(cell.style);
        }
      } else if (cell.isContinuation()) {
        if (c === 0 || cells[c - 1].width !== 2) {
          cells[c] = TerminalCell.blank(cell.style);
        }
      }
    }
  }

  /** 清掉 col 处可能受宽字符影响的相邻格，再放空白格。 */
  private clearCell(line: TerminalLine, col: number, style: TerminalStyle): void {
    if (col < 0 || col >= this.cols) {
      return;
    }
    const existing = line.cells[col];
    if (existing.isContinuation() && col > 0 && line.cells[col - 1].isWideLead()) {
      line.cells[col - 1] = TerminalCell.blank(line.cells[col - 1].style);
    }
    if (existing.isWideLead() && col + 1 < this.cols && line.cells[col + 1].isContinuation()) {
      line.cells[col + 1] = TerminalCell.blank(line.cells[col + 1].style);
    }
    line.cells[col] = TerminalCell.blank(style);
  }

  private clearLineRange(line: TerminalLine, start: number, end: number, style: TerminalStyle): void {
    const from = Math.max(0, start);
    const to = Math.min(this.cols, end);
    if (from >= to) {
      return;
    }
    // 处理擦除边界切入宽字符中段的情况。
    if (from > 0 && line.cells[from].isContinuation() && line.cells[from - 1].isWideLead()) {
      line.cells[from - 1] = TerminalCell.blank(line.cells[from - 1].style);
    }
    if (to < this.cols && line.cells[to].isContinuation() && line.cells[to - 1].isWideLead()) {
      line.cells[to] = TerminalCell.blank(line.cells[to].style);
    }
    for (let c = from; c < to; c++) {
      line.cells[c] = TerminalCell.blank(style);
    }
    this.repairLineCells(line.cells);
  }

  private insertBlankCells(line: TerminalLine, col: number, count: number): void {
    const n = Math.max(1, Math.min(count, this.cols - col));
    if (n <= 0) {
      return;
    }
    const next: TerminalCell[] = [];
    for (let c = 0; c < col; c++) {
      next.push(line.cells[c]);
    }
    for (let i = 0; i < n; i++) {
      next.push(TerminalCell.blank(this.currentStyle));
    }
    const keep = this.cols - col - n;
    for (let c = 0; c < keep; c++) {
      next.push(line.cells[col + c]);
    }
    this.repairLineCells(next);
    line.cells = next;
  }

  /** 供测试检查当前样式与颜色是否回到默认值。 */
  isDefaultStyle(): boolean {
    return this.currentStyle.fg === TERMINAL_COLOR_DEFAULT &&
      this.currentStyle.bg === TERMINAL_COLOR_DEFAULT &&
      this.currentStyle.flags === 0;
  }
}
