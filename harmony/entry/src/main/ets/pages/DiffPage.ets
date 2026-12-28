/**
 * 改动页（diff page）：文件列表（git.status）与逐行差异（git.diff + 行级差异）。
 * 没指定工作区时取 worktree.ps 的第一条；大文件与二进制只提示不渲染文本。
 * 宽屏（≥600vp）改左右双列：左列文件列表与提交栏，右列差异详情；窄屏保留列表与差异分段切换。
 * 视觉对齐官方移动端分组列表：分组底色 + 圆角 16 卡片，差异区沿用浅/深自适应的差异配色。
 */

import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { SessionController } from '../common/session/session-controller';
import { GitDiffRequest, GitStatusRequest, WorktreePsRequest } from '../common/session/rpc-params';
import { ChangedFile, parseGitDiff, parseGitStatus } from '../common/diff/git-models';
import { DiffLine, diffLines, summarizeDiff } from '../common/diff/line-diff';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { MASTER_COLUMN_WIDTH } from '../common/ui/breakpoints';
import { parseWorktreePs } from '../common/workspace/workspace-models';
import {
  createReviewDraft,
  decodeReviewDraft,
  encodeReviewDraft,
  isMarked,
  noteOf,
  ReviewDraft,
  selectLine,
  setNote,
  toggleMark
} from '../common/review/review-draft';
import { ReviewDraftStore } from '../common/review/review-draft-store';
import { ReviewDraftSync, reviewSessionId } from '../sync/review-draft-sync';

const MAX_RENDER_DIFF_LINES = 2000;

interface GitFileActionParams {
  worktree: string;
  filePath: string;
}

interface GitCommitParams {
  worktree: string;
  message: string;
}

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
  @State private commitDraft: string = '';
  @State private gitBusy: boolean = false;
  @State private gitNotice: string = '';
  @State private review: ReviewDraft = createReviewDraft('', '');
  @State private noteDraft: string = '';
  @State private reviewSynced: boolean = false;
  @State private prDraft: string = '';
  @State private prNotice: string = '';
  @StorageProp('isWideLayout') private isWide: boolean = false;
  private reviewStore: ReviewDraftStore | null = null;
  private readonly draftSync: ReviewDraftSync = new ReviewDraftSync();

  aboutToAppear(): void {
    this.worktree = this.initialWorktree;
    try {
      this.reviewStore = new ReviewDraftStore(getContext(this) as common.Context);
    } catch (error) {
      this.reviewStore = null;
    }
    if (this.worktree.length === 0) {
      this.loadDefaultWorktree();
    } else {
      this.loadStatus();
    }
  }

  aboutToDisappear(): void {
    this.draftSync.unbind();
  }

  /** 本地修改评审草稿：更新状态、落盘并推送到分布式会话。 */
  private applyReview(next: ReviewDraft): void {
    this.review = next;
    this.noteDraft = noteOf(next, next.selectedKey);
    const encoded = encodeReviewDraft(next);
    const store = this.reviewStore;
    if (store !== null) {
      store.save(encoded);
    }
    this.draftSync.publish(encoded);
  }

  /** 收到对端同步过来的草稿：仅应用与当前文件匹配的内容，不再回推避免循环。 */
  private applyRemoteDraft(raw: string): void {
    const decoded = decodeReviewDraft(raw, this.worktree, this.selectedPath);
    if (decoded.filePath !== this.selectedPath) {
      return;
    }
    this.review = decoded;
    this.noteDraft = noteOf(decoded, decoded.selectedKey);
  }

  /** 打开文件时恢复本地评审草稿并加入分布式同步会话。 */
  private loadReviewDraft(filePath: string): void {
    const store = this.reviewStore;
    const raw = store !== null ? store.load() : '';
    const decoded = decodeReviewDraft(raw, this.worktree, filePath);
    this.review = decoded;
    this.noteDraft = noteOf(decoded, decoded.selectedKey);
    try {
      const context = getContext(this) as common.UIAbilityContext;
      this.reviewSynced = this.draftSync.bind(context, reviewSessionId(this.worktree, filePath),
        encodeReviewDraft(decoded), (payload: string): void => {
          this.applyRemoteDraft(payload);
        });
    } catch (error) {
      this.reviewSynced = false;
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
    this.loadReviewDraft(file.path);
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
    this.draftSync.unbind();
    this.reviewSynced = false;
    this.review = createReviewDraft(this.worktree, '');
    this.noteDraft = '';
    this.selectedPath = '';
    this.lines = [];
    this.diffMessage = '';
    this.summaryText = '';
  }

  /** 暂存或取消暂存单个文件；成功后重读状态并清空选中的差异 */
  private setStaged(file: ChangedFile, staged: boolean): void {
    const controller = this.controller;
    if (controller === null || this.gitBusy) {
      return;
    }
    this.gitBusy = true;
    this.gitNotice = staged ? '正在暂存 ' + file.path + '…' : '正在取消暂存 ' + file.path + '…';
    const params: GitFileActionParams = { worktree: this.worktree, filePath: file.path };
    const method = staged ? 'git.stage' : 'git.unstage';
    controller.rpc.request(method, params).then((_result: Object | null): void => {
      this.gitBusy = false;
      this.gitNotice = '';
      this.clearSelection();
      this.loadStatus();
    }, (error: Object): void => {
      this.gitBusy = false;
      this.gitNotice = (staged ? '暂存失败：' : '取消暂存失败：') + (error as Error).message;
    });
  }

  private commitAll(): void {
    const controller = this.controller;
    if (controller === null || this.gitBusy) {
      return;
    }
    const message = this.commitDraft.trim();
    if (message.length === 0) {
      this.gitNotice = '请先填写提交说明';
      return;
    }
    this.gitBusy = true;
    this.gitNotice = '正在提交…';
    const params: GitCommitParams = { worktree: this.worktree, message: message };
    controller.rpc.request('git.commit', params).then((_result: Object | null): void => {
      this.gitBusy = false;
      this.commitDraft = '';
      this.gitNotice = '已提交';
      this.clearSelection();
      this.loadStatus();
    }, (error: Object): void => {
      this.gitBusy = false;
      this.gitNotice = '提交失败：' + (error as Error).message;
    });
  }

  /** 由当前分支与改动清单拼一份 PR 草案（离线生成，不调用远端账号）。 */
  private buildPrDraft(): void {
    if (this.files.length === 0) {
      this.prDraft = '';
      this.prNotice = '工作区没有改动，无法生成 PR 草案';
      return;
    }
    const branch = this.branch.length > 0 ? this.branch : '当前分支';
    const lines: string[] = [];
    lines.push('# ' + branch + ' 的改动');
    lines.push('');
    lines.push('## 概要');
    lines.push('');
    lines.push('- 改动文件 ' + this.files.length.toString() + ' 个');
    lines.push('');
    lines.push('## 改动清单');
    lines.push('');
    for (let i = 0; i < this.files.length; i++) {
      const file = this.files[i];
      const area = file.area === 'staged' ? '已暂存' : '未暂存';
      let stats = '';
      if (file.added !== null || file.removed !== null) {
        stats = '（+' + (file.added !== null ? file.added.toString() : '?') + ' -' +
          (file.removed !== null ? file.removed.toString() : '?') + '）';
      }
      lines.push('- [' + area + '] ' + file.path + stats);
    }
    lines.push('');
    lines.push('## 测试');
    lines.push('');
    lines.push('- 未填写');
    this.prDraft = lines.join('\n');
    this.prNotice = '';
  }

  /** 把生成的 PR 草案复制到剪贴板。 */
  private copyPrDraft(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.prDraft);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.prNotice = '已复制到剪贴板';
    } catch (error) {
      this.prNotice = '复制失败：' + (error as Error).message;
    }
  }

  private subtitle(): string {
    if (!this.isWide && this.selectedPath.length > 0) {
      return this.summaryText.length > 0 ? this.summaryText : this.selectedPath;
    }
    const branch = this.branch.length > 0 ? this.branch : 'worktree';
    return branch + ' · ' + this.files.length.toString() + ' files';
  }

  private handleBack(): void {
    if (!this.isWide && this.selectedPath.length > 0) {
      this.clearSelection();
      return;
    }
    this.onBack();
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

  private badgeColor(status: string): Resource {
    const badge = this.statusBadge(status);
    if (badge === 'A') {
      return MobileColor.statusGreen;
    }
    if (badge === 'D') {
      return MobileColor.statusRed;
    }
    if (badge === 'R') {
      return MobileColor.accentBlue;
    }
    return MobileColor.statusAmberText;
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

  private lineColor(line: DiffLine): Resource {
    if (line.kind === 'added') {
      return MobileColor.diffAddedSign;
    }
    if (line.kind === 'removed') {
      return MobileColor.diffDeletedSign;
    }
    return MobileColor.textSecondary;
  }

  private lineBg(line: DiffLine): Resource {
    if (line.kind === 'added') {
      return MobileColor.diffAddedBg;
    }
    if (line.kind === 'removed') {
      return MobileColor.diffDeletedBg;
    }
    return MobileColor.markdownCodeBlock;
  }

  private lineKey(line: DiffLine, index: number): string {
    return line.kind + ':' + (line.oldLine !== null ? line.oldLine.toString() : '-') + ':' +
      (line.newLine !== null ? line.newLine.toString() : '-') + ':' + index.toString();
  }

  /** 行首标记：选中行用 ▸，已标注行用 ●。 */
  private lineMarkers(key: string): string {
    const selected = this.review.selectedKey === key ? '▸' : ' ';
    const marked = isMarked(this.review, key) ? '●' : ' ';
    return selected + marked + ' ';
  }

  /** 文件列表 + 暂存提示 + 提交栏（窄屏整页与宽屏左列共用）。 */
  @Builder
  private fileListPane(): void {
    Column() {
      List() {
        ListItem() {
          Column() {
            ForEach(this.files, (file: ChangedFile, index: number) => {
              Row() {
                Row() {
                  Text(this.statusBadge(file.status))
                    .fontSize(MobileType.meta)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.badgeColor(file.status))
                    .width(24)
                    .height(24)
                    .textAlign(TextAlign.Center)
                    .backgroundColor(MobileColor.bgRaised)
                    .borderRadius(MobileRadii.mark)
                  Text(file.path)
                    .fontSize(MobileType.rowSubtitle)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(MobileColor.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ left: MobileSpacing.sm })
                    .layoutWeight(1)
                  if (file.added !== null || file.removed !== null) {
                    Text('+' + (file.added !== null ? file.added.toString() : '?'))
                      .fontSize(MobileType.meta)
                      .fontColor(MobileColor.statusGreen)
                    Text(' -' + (file.removed !== null ? file.removed.toString() : '?'))
                      .fontSize(MobileType.meta)
                      .fontColor(MobileColor.statusRed)
                  }
                }
                .layoutWeight(1)
                .height('100%')
                .onClick((): void => {
                  this.openFile(file);
                })
                Text(file.area === 'staged' ? '取消暂存' : '暂存')
                  .fontSize(MobileType.meta)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(file.area === 'staged' ? MobileColor.textSecondary : MobileColor.accentBlue)
                  .padding({ left: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
                  .margin({ left: MobileSpacing.xs })
                  .onClick((): void => {
                    this.setStaged(file, file.area !== 'staged');
                  })
              }
              .width('100%')
              .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
              .border({ width: { bottom: index < this.files.length - 1 ? 1 : 0 }, color: MobileColor.separator })
            }, (file: ChangedFile) => file.area + ':' + file.path)
          }
          .width('100%')
          .backgroundColor(MobileColor.sheetGroup)
          .borderRadius(MobileRadii.surface)
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      .scrollBar(BarState.Off)

      if (this.gitNotice.length > 0) {
        Text(this.gitNotice)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      if (this.files.length > 0) {
        Row() {
          TextInput({ placeholder: '提交说明…', text: this.commitDraft })
            .layoutWeight(1)
            .height(40)
            .fontSize(MobileType.rowSubtitle)
            .fontColor(MobileColor.textPrimary)
            .placeholderColor(MobileColor.textMuted)
            .backgroundColor(MobileColor.bgRaised)
            .borderRadius(MobileRadii.control)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md })
            .caretColor(MobileColor.accentBlue)
            .onChange((value: string): void => {
              this.commitDraft = value;
            })
          Text(this.gitBusy ? '处理中' : '提交')
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.gitBusy ? MobileColor.textMuted : MobileColor.accentBlue)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .margin({ left: MobileSpacing.xs })
            .onClick((): void => {
              this.commitAll();
            })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: { top: 1 }, color: MobileColor.separator })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  /** 差异详情卡片；宽屏未选文件时给选择提示（窄屏只在选中文件后才显示本区）。 */
  @Builder
  private diffPane(): void {
    Column() {
      if (this.selectedPath.length === 0) {
        Text('在左侧选择文件查看差异')
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: MobileSpacing.xl })
      } else {
        Column() {
          Column() {
            Row() {
              Text(this.selectedPath)
                .fontSize(MobileType.meta)
                .fontWeight(FontWeight.Medium)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(this.summaryText + (this.review.marked.length > 0
                ? ' · 标注 ' + this.review.marked.length.toString() : ''))
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.statusGreen)
            }
            .width('100%')
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .backgroundColor(MobileColor.bgRaised)
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            if (this.diffMessage.length > 0) {
              Text(this.diffMessage)
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textMuted)
                .width('100%')
                .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.xs })
            }

            List() {
              ForEach(this.lines, (line: DiffLine, index: number) => {
                ListItem() {
                  Column() {
                    Text(this.lineMarkers(this.lineKey(line, index)) + this.linePrefix(line) + line.text)
                      .fontFamily('monospace')
                      .fontSize(MobileType.meta)
                      .fontColor(this.lineColor(line))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    if (noteOf(this.review, this.lineKey(line, index)).length > 0) {
                      Text('批注：' + noteOf(this.review, this.lineKey(line, index)))
                        .fontSize(MobileType.meta)
                        .fontColor(MobileColor.statusAmberText)
                        .width('100%')
                        .padding({ left: MobileSpacing.lg, top: MobileSpacing.xxs, bottom: MobileSpacing.xxs })
                    }
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xxs, bottom: MobileSpacing.xxs })
                  .backgroundColor(this.lineBg(line))
                  .border({
                    width: { left: this.review.selectedKey === this.lineKey(line, index) ? 3 : 0 },
                    color: MobileColor.accentBlue
                  })
                  .onClick((): void => {
                    const key = this.lineKey(line, index);
                    this.applyReview(selectLine(this.review, this.review.selectedKey === key ? '' : key));
                  })
                }
              }, (line: DiffLine, index: number) => this.lineKey(line, index))
            }
            .width('100%')
            .layoutWeight(1)
            .backgroundColor(MobileColor.markdownCodeBlock)
            .scrollBar(BarState.Off)

            if (this.review.selectedKey.length > 0) {
              Column() {
                Row() {
                  Text(isMarked(this.review, this.review.selectedKey) ? '已标注选中行' : '已选中一行')
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textSecondary)
                    .layoutWeight(1)
                  Text(this.reviewSynced ? '草稿已同步' : '草稿仅本机')
                    .fontSize(MobileType.meta)
                    .fontColor(this.reviewSynced ? MobileColor.statusGreen : MobileColor.textMuted)
                  Text(isMarked(this.review, this.review.selectedKey) ? '取消标注' : '标注')
                    .fontSize(MobileType.meta)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(MobileColor.accentBlue)
                    .padding({ left: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
                    .onClick((): void => {
                      this.applyReview(toggleMark(this.review, this.review.selectedKey));
                    })
                }
                .width('100%')
                Row() {
                  TextInput({ placeholder: '给选中行写批注…', text: this.noteDraft })
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textPrimary)
                    .placeholderColor(MobileColor.textMuted)
                    .backgroundColor(MobileColor.bgRaised)
                    .borderRadius(MobileRadii.control)
                    .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm })
                    .caretColor(MobileColor.accentBlue)
                    .onChange((value: string): void => {
                      this.noteDraft = value;
                    })
                  Text('存批注')
                    .fontSize(MobileType.meta)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(MobileColor.accentBlue)
                    .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
                    .onClick((): void => {
                      this.applyReview(setNote(this.review, this.review.selectedKey, this.noteDraft.trim()));
                    })
                }
                .width('100%')
                .margin({ top: MobileSpacing.xs })
              }
              .width('100%')
              .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.sm })
              .backgroundColor(MobileColor.bgRaised)
              .border({ width: { top: 1 }, color: MobileColor.separator })
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .borderRadius(MobileRadii.surface)
          .clip(true)
          .backgroundColor(MobileColor.markdownCodeBlock)
          .border({ width: 1, color: MobileColor.borderSubtle })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md, bottom: MobileSpacing.md })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(MobileColor.accentBlue)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            this.handleBack();
          })
        Column() {
          Text(!this.isWide && this.selectedPath.length > 0 ? this.selectedPath : '改动')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.subtitle())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.xs })
        .layoutWeight(1)
        Text('PR 草案')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.buildPrDraft();
          })
        Text('刷新')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.clearSelection();
            this.prDraft = '';
            this.loadStatus();
          })
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })

      if (!this.isWide) {
        Row() {
          Text('文件 ' + this.files.length.toString())
            .layoutWeight(1)
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.selectedPath.length === 0 ? MobileColor.onAccent : MobileColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
            .borderRadius(MobileRadii.tile)
            .backgroundColor(this.selectedPath.length === 0 ? MobileColor.accentBlue : MobileColor.bgRaised)
            .onClick((): void => {
              this.clearSelection();
            })
          Text('差异')
            .layoutWeight(1)
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.selectedPath.length > 0 ? MobileColor.onAccent : MobileColor.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
            .borderRadius(MobileRadii.tile)
            .backgroundColor(this.selectedPath.length > 0 ? MobileColor.accentBlue : MobileColor.bgRaised)
            .margin({ left: MobileSpacing.xs })
            .onClick((): void => {
              if (this.selectedPath.length === 0 && this.files.length > 0) {
                this.openFile(this.files[0]);
              }
            })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      if (this.prNotice.length > 0) {
        Text(this.prNotice)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      }

      if (this.prDraft.length > 0) {
        Column() {
          Row() {
            Text('PR 草案（本地生成）')
              .fontSize(MobileType.meta)
              .fontWeight(FontWeight.Medium)
              .fontColor(MobileColor.textSecondary)
              .layoutWeight(1)
            Text('复制')
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.accentBlue)
              .padding({ left: MobileSpacing.md, right: MobileSpacing.sm, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
              .onClick((): void => {
                this.copyPrDraft();
              })
            Text('关闭')
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textMuted)
              .padding({ left: MobileSpacing.sm, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
              .onClick((): void => {
                this.prDraft = '';
                this.prNotice = '';
              })
          }
          .width('100%')
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
          .backgroundColor(MobileColor.bgRaised)
          .border({ width: { bottom: 1 }, color: MobileColor.separator })
          Scroll() {
            Text(this.prDraft)
              .fontFamily('monospace')
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textPrimary)
              .width('100%')
              .padding(MobileSpacing.md)
          }
          .width('100%')
          .constraintSize({ maxHeight: 200 })
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .margin({
          left: MobileSpacing.screenInset,
          right: MobileSpacing.screenInset,
          top: MobileSpacing.sm
        })
        .backgroundColor(MobileColor.sheetGroup)
        .borderRadius(MobileRadii.surface)
        .border({ width: 1, color: MobileColor.borderSubtle })
        .alignItems(HorizontalAlign.Start)
      }

      if (this.isWide) {
        Row() {
          Column() {
            this.fileListPane()
          }
          .width(MASTER_COLUMN_WIDTH)
          .height('100%')
          .border({ width: { right: 1 }, color: MobileColor.separator })

          Column() {
            this.diffPane()
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(VerticalAlign.Top)
      } else if (this.selectedPath.length === 0) {
        this.fileListPane()
      } else {
        this.diffPane()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
