/**
 * 改动页（diff page）：文件卡片列表（git.status）与深色窗口卡里的逐行差异（git.diff + 行级差异）。
 * 没指定工作区时取 worktree.ps 的第一条；大文件与二进制只提示不渲染文本。
 */

import { SessionController } from '../common/session/session-controller';
import { GitDiffRequest, GitStatusRequest, WorktreePsRequest } from '../common/session/rpc-params';
import { ChangedFile, parseGitDiff, parseGitStatus } from '../common/diff/git-models';
import { DiffLine, diffLines, summarizeDiff } from '../common/diff/line-diff';
import { TechTheme } from '../common/ui/tech-theme';
import { parseWorktreePs } from '../common/workspace/workspace-models';

const MAX_RENDER_DIFF_LINES = 2000;

@Component
export struct DiffPage {
  controller: SessionController | null = null;
  initialWorktree: string = '';
  onBack: () => void = () => {};
  @State private worktree: string = '';
  @State private branch: string = '';
  @State private files: ChangedFile[] = [];
  @State private message: string = '正在加载…';
  @State private selectedPath: string = '';
  @State private lines: DiffLine[] = [];
  @State private diffMessage: string = '';
  @State private summaryText: string = '';

  aboutToAppear(): void {
    this.worktree = this.initialWorktree;
    if (this.worktree.length === 0) {
      this.loadDefaultWorktree();
    } else {
      this.loadStatus();
    }
  }

  private loadDefaultWorktree(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    const params: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', params).then((result: Object | null): void => {
      const rows = parseWorktreePs(result);
      if (rows.length === 0) {
        this.message = '没有工作区';
        return;
      }
      this.worktree = rows[0].id;
      this.loadStatus();
    }, (error: Object): void => {
      this.message = '加载工作区失败：' + (error as Error).message;
    });
  }

  private loadStatus(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    this.message = '正在加载…';
    const params: GitStatusRequest = { worktree: this.worktree, includeLineStats: true };
    controller.rpc.request('git.status', params).then((result: Object | null): void => {
      const status = parseGitStatus(result);
      this.files = status.entries;
      this.branch = status.branch !== null ? status.branch : '';
      if (status.readError !== null && status.readError.length > 0) {
        this.message = 'Git 状态读取失败：' + status.readError;
      } else {
        this.message = status.entries.length === 0 ? '工作区没有改动' : '';
      }
    }, (error: Object): void => {
      this.message = '加载改动失败：' + (error as Error).message;
    });
  }

  private openFile(file: ChangedFile): void {
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    this.selectedPath = file.path;
    this.lines = [];
    this.diffMessage = '正在加载差异…';
    this.summaryText = '';
    const params: GitDiffRequest = {
      worktree: this.worktree,
      filePath: file.path,
      staged: file.area === 'staged'
    };
    controller.rpc.request('git.diff', params).then((result: Object | null): void => {
      const diff = parseGitDiff(result);
      if (diff === null) {
        this.diffMessage = '主机没有返回可展示的差异';
        return;
      }
      if (diff.kind !== 'text' || diff.tooLarge) {
        this.diffMessage = '二进制或过大的文件，不显示文本差异';
        return;
      }
      const lines = diffLines(diff.originalContent, diff.modifiedContent);
      const summary = summarizeDiff(lines);
      this.summaryText = '+' + summary.added.toString() + ' -' + summary.removed.toString();
      if (lines.length > MAX_RENDER_DIFF_LINES) {
        this.lines = lines.slice(0, MAX_RENDER_DIFF_LINES);
        this.diffMessage = '差异过长，只显示前 ' + MAX_RENDER_DIFF_LINES.toString() + ' 行';
      } else {
        this.lines = lines;
        this.diffMessage = '';
      }
    }, (error: Object): void => {
      this.diffMessage = '加载差异失败：' + (error as Error).message;
    });
  }

  private clearSelection(): void {
    this.selectedPath = '';
    this.lines = [];
    this.diffMessage = '';
    this.summaryText = '';
  }

  private subtitle(): string {
    if (this.selectedPath.length > 0) {
      return this.summaryText.length > 0 ? this.summaryText : this.selectedPath;
    }
    const branch = this.branch.length > 0 ? this.branch : 'worktree';
    return branch + ' · ' + this.files.length.toString() + ' files';
  }

  private statusBadge(status: string): string {
    const lower = status.toLowerCase();
    if (lower.indexOf('add') >= 0 || lower.indexOf('untracked') >= 0 || lower.indexOf('new') >= 0) {
      return 'A';
    }
    if (lower.indexOf('del') >= 0) {
      return 'D';
    }
    if (lower.indexOf('ren') >= 0) {
      return 'R';
    }
    return 'M';
  }

  private badgeColor(status: string): string {
    const badge = this.statusBadge(status);
    if (badge === 'A') {
      return TechTheme.okText;
    }
    if (badge === 'D') {
      return TechTheme.dangerText;
    }
    if (badge === 'R') {
      return TechTheme.accent;
    }
    return TechTheme.orangeText;
  }

  private badgeBg(status: string): string {
    const badge = this.statusBadge(status);
    if (badge === 'A') {
      return TechTheme.okSoft;
    }
    if (badge === 'D') {
      return TechTheme.dangerSoft;
    }
    if (badge === 'R') {
      return TechTheme.accentSoft;
    }
    return TechTheme.orangeSoft;
  }

  private linePrefix(line: DiffLine): string {
    if (line.kind === 'added') {
      return '+ ';
    }
    if (line.kind === 'removed') {
      return '- ';
    }
    return '  ';
  }

  private lineColor(line: DiffLine): string {
    if (line.kind === 'added') {
      return TechTheme.inkAddText;
    }
    if (line.kind === 'removed') {
      return TechTheme.inkDelText;
    }
    return TechTheme.inkMuted;
  }

  private lineBg(line: DiffLine): string {
    if (line.kind === 'added') {
      return TechTheme.inkAddBg;
    }
    if (line.kind === 'removed') {
      return TechTheme.inkDelBg;
    }
    return TechTheme.ink;
  }

  private lineKey(line: DiffLine, index: number): string {
    return line.kind + ':' + (line.oldLine !== null ? line.oldLine.toString() : '-') + ':' +
      (line.newLine !== null ? line.newLine.toString() : '-') + ':' + index.toString();
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(TechTheme.accent)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(TechTheme.surface)
          .borderRadius(18)
          .border({ width: 1, color: TechTheme.border })
          .onClick((): void => {
            if (this.selectedPath.length > 0) {
              this.clearSelection();
            } else {
              this.onBack();
            }
          })
        Column() {
          Text(this.selectedPath.length > 0 ? this.selectedPath : '改动')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(TechTheme.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.subtitle())
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 10 })
        .layoutWeight(1)
        Text('刷新')
          .fontSize(12)
          .fontColor(TechTheme.text)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(TechTheme.surface)
          .borderRadius(14)
          .border({ width: 1, color: TechTheme.border })
          .onClick((): void => {
            this.clearSelection();
            this.loadStatus();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      Row() {
        Text('文件 ' + this.files.length.toString())
          .layoutWeight(1)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.selectedPath.length === 0 ? '#ffffff' : TechTheme.muted)
          .textAlign(TextAlign.Center)
          .padding({ top: 6, bottom: 6 })
          .borderRadius(9)
          .linearGradient(this.selectedPath.length === 0
            ? { angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] }
            : { angle: 135, colors: [[TechTheme.track, 0], [TechTheme.track, 1]] })
          .onClick((): void => {
            this.clearSelection();
          })
        Text('差异')
          .layoutWeight(1)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.selectedPath.length > 0 ? '#ffffff' : TechTheme.muted)
          .textAlign(TextAlign.Center)
          .padding({ top: 6, bottom: 6 })
          .borderRadius(9)
          .linearGradient(this.selectedPath.length > 0
            ? { angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] }
            : { angle: 135, colors: [[TechTheme.track, 0], [TechTheme.track, 1]] })
          .margin({ left: 2 })
          .onClick((): void => {
            if (this.selectedPath.length === 0 && this.files.length > 0) {
              this.openFile(this.files[0]);
            }
          })
      }
      .width('100%')
      .padding(3)
      .backgroundColor(TechTheme.track)
      .borderRadius(12)
      .margin({ left: 16, right: 16, bottom: 8 })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(12)
          .fontColor(TechTheme.warnText)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
      }

      if (this.selectedPath.length === 0) {
        List() {
          ForEach(this.files, (file: ChangedFile) => {
            ListItem() {
              Row() {
                Text(this.statusBadge(file.status))
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.badgeColor(file.status))
                  .width(22)
                  .height(22)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.badgeBg(file.status))
                  .borderRadius(7)
                Text(file.path)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontFamily('monospace')
                  .fontColor(TechTheme.text)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ left: 9 })
                  .layoutWeight(1)
                if (file.added !== null || file.removed !== null) {
                  Text('+' + (file.added !== null ? file.added.toString() : '?'))
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(TechTheme.okText)
                  Text(' -' + (file.removed !== null ? file.removed.toString() : '?'))
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(TechTheme.dangerText)
                }
              }
              .width('100%')
              .padding(13)
              .backgroundColor(TechTheme.surface)
              .borderRadius(16)
              .border({ width: 1, color: TechTheme.border })
              .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
              .margin({ bottom: 10 })
              .onClick((): void => {
                this.openFile(file);
              })
            }
          }, (file: ChangedFile) => file.area + ':' + file.path)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
      } else {
        Column() {
          Row() {
            Text(this.selectedPath)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontFamily('monospace')
              .fontColor(TechTheme.inkText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(this.summaryText)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(TechTheme.inkAddText)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .backgroundColor(TechTheme.inkBar)
          .border({ width: { bottom: 1 }, color: TechTheme.inkLine })

          if (this.diffMessage.length > 0) {
            Text(this.diffMessage)
              .fontSize(11)
              .fontColor(TechTheme.inkMuted)
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 4 })
          }

          List() {
            ForEach(this.lines, (line: DiffLine, index: number) => {
              ListItem() {
                Text(this.linePrefix(line) + line.text)
                  .fontFamily('monospace')
                  .fontSize(11.5)
                  .fontColor(this.lineColor(line))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 2, bottom: 2 })
                  .backgroundColor(this.lineBg(line))
              }
            }, (line: DiffLine, index: number) => this.lineKey(line, index))
          }
          .width('100%')
          .layoutWeight(1)
          .backgroundColor(TechTheme.ink)
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ left: 16, right: 16, bottom: 12 })
        .borderRadius(18)
        .clip(true)
        .backgroundColor(TechTheme.ink)
        .border({ width: 1, color: TechTheme.inkLine })
        .shadow({ radius: 18, color: TechTheme.shadowInk, offsetX: 0, offsetY: 8 })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(TechTheme.bg)
    .alignItems(HorizontalAlign.Start)
  }
}
