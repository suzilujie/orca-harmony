/**
 * 文件页（files page）：列出工作区文件（files.list），点开只读预览文本内容（files.read）。
 * 二进制或超出大小限制的文件只提示不渲染正文；视觉沿用子页统一设计稿：DetailBar 顶栏 + 扁平白卡列表，
 * 文件行拆成「类型标签 + 文件名/所在目录两行」，预览态副标补工作区短名与「只读预览」，提示统一走顶部琥珀条。
 * 宽屏（≥600vp）改左右双列：左列文件清单，右列预览；窄屏保留列表与预览整页切换。
 */

import { SessionController } from '../common/session/session-controller';
import { WorktreePsRequest } from '../common/session/rpc-params';
import { parseFilePaths, parseFilePreview } from '../common/files/file-models';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { MASTER_COLUMN_WIDTH } from '../common/ui/breakpoints';
import { parseWorktreePs } from '../common/workspace/workspace-models';
import { fileKindLabel, headId, splitFileName, worktreeNameOf } from '../common/workspace/display-names';
import { DetailBar } from '../components/DetailBar';
import { EmptyState, NoticeBanner, SkeletonRows } from '../components/StateViews';

interface FilesListParams {
  worktree: string;
}

interface FileReadParams {
  worktree: string;
  relativePath: string;
}

@Component
export struct FilesPage {
  controller: SessionController | null = null;
  worktree: string = '';
  onBack: () => void = () => {};
  @State private paths: string[] = [];
  /** 首次加载（清单为空）显示骨架行 */
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadError: string = '';
  @State private worktreeName: string = '';
  @State private selectedPath: string = '';
  @State private previewContent: string = '';
  @State private previewNotice: string = '';
  @State private loadingPreview: boolean = false;
  @StorageProp('isWideLayout') private isWide: boolean = false;

  aboutToAppear(): void {
    this.loadWorktreeName();
    this.loadFiles();
  }

  /** 取工作区友好名（分支短名 / 目录名），失败静默，副标题回退到短 id。 */
  private loadWorktreeName(): void {
    if (this.worktree.length === 0) {
      this.worktreeName = '';
      return;
    }
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    const params: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', params).then((result: Object | null): void => {
      this.worktreeName = worktreeNameOf(parseWorktreePs(result), this.worktree);
    }, (_error: Object): void => {});
  }

  private loadFiles(): void {
    const controller = this.controller;
    if (controller === null) {
      this.loadError = '未连接';
      this.loading = false;
      this.refreshing = false;
      return;
    }
    const firstLoad = this.paths.length === 0;
    this.loadError = '';
    if (firstLoad) {
      this.loading = true;
    } else {
      this.refreshing = true;
    }
    const params: FilesListParams = { worktree: this.worktree };
    controller.rpc.request('files.list', params).then((result: Object | null): void => {
      this.paths = parseFilePaths(result);
      this.loading = false;
      this.refreshing = false;
    }, (error: Object): void => {
      this.loading = false;
      this.refreshing = false;
      this.loadError = '加载文件失败：' + (error as Error).message;
    });
  }

  private openFile(relativePath: string): void {
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    this.selectedPath = relativePath;
    this.previewContent = '';
    this.previewNotice = '';
    this.loadingPreview = true;
    const params: FileReadParams = { worktree: this.worktree, relativePath: relativePath };
    controller.rpc.request('files.read', params).then((result: Object | null): void => {
      const preview = parseFilePreview(result);
      this.loadingPreview = false;
      if (preview.isBinary) {
        this.previewNotice = '二进制文件，不在手机上预览';
        return;
      }
      this.previewContent = preview.content;
      this.previewNotice = preview.truncated ? '文件较大，只显示前一部分' : '';
    }, (error: Object): void => {
      this.loadingPreview = false;
      this.previewNotice = '读取失败：' + (error as Error).message;
    });
  }

  private clearSelection(): void {
    this.selectedPath = '';
    this.previewContent = '';
    this.previewNotice = '';
  }

  private goBack(): void {
    if (!this.isWide && this.selectedPath.length > 0) {
      this.clearSelection();
      return;
    }
    this.onBack();
  }

  private worktreeLabel(): string {
    if (this.worktree.length === 0) {
      return '工作区';
    }
    return this.worktreeName.length > 0 ? this.worktreeName : headId(this.worktree);
  }

  private headerTitle(): string {
    if (!this.isWide && this.selectedPath.length > 0) {
      return splitFileName(this.selectedPath).name;
    }
    return '文件';
  }

  private headerSubtitle(): string {
    if (!this.isWide && this.selectedPath.length > 0) {
      return this.worktreeLabel() + ' · 只读预览';
    }
    return this.worktreeLabel() + ' · ' + this.paths.length.toString() + ' 个文件';
  }

  private fileNameOf(relativePath: string): string {
    return splitFileName(relativePath).name;
  }

  private fileDirOf(relativePath: string): string {
    return splitFileName(relativePath).dir;
  }

  private fileKindOf(relativePath: string): string {
    return fileKindLabel(splitFileName(relativePath).name);
  }

  private isSelected(relativePath: string): boolean {
    return this.selectedPath.length > 0 && this.selectedPath === relativePath;
  }

  private showSkeleton(): boolean {
    return this.loading && this.paths.length === 0 && this.loadError.length === 0;
  }

  private showEmpty(): boolean {
    return !this.showSkeleton() && this.paths.length === 0 && this.loadError.length === 0;
  }

  /** 文件清单（窄屏整页与宽屏左列共用）。 */
  @Builder
  private listPane(): void {
    Column() {
      if (this.loadError.length > 0) {
        Column() {
          NoticeBanner({
            text: this.loadError,
            tone: 'amber',
            actionLabel: '重试',
            onAction: (): void => {
              this.loadFiles();
            }
          })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      }
      if (this.showSkeleton()) {
        Column() {
          SkeletonRows()
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      } else if (this.paths.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.paths, (relativePath: string, index: number) => {
                Column() {
                  Row() {
                    Text(this.fileKindOf(relativePath))
                      .fontSize(MobileType.badge)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(MobileColor.textSecondary)
                      .textAlign(TextAlign.Center)
                      .width(34)
                      .height(22)
                      .backgroundColor(MobileColor.bgRaised)
                      .borderRadius(MobileRadii.mark)
                      .margin({ right: MobileSpacing.sm })
                    Column() {
                      Text(this.fileNameOf(relativePath))
                        .fontSize(MobileType.rowTitle)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(MobileColor.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                      Text(this.fileDirOf(relativePath))
                        .fontSize(MobileType.meta)
                        .fontColor(MobileColor.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .margin({ top: MobileSpacing.xxs })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text('›')
                      .fontSize(MobileType.rowTitle)
                      .fontColor(MobileColor.textMuted)
                      .margin({ left: MobileSpacing.xs })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
                  .onClick((): void => {
                    this.openFile(relativePath);
                  })

                  if (index < this.paths.length - 1) {
                    Row()
                      .width('100%')
                      .height(1)
                      .backgroundColor(MobileColor.separator)
                  }
                }
                .width('100%')
                .backgroundColor(this.isSelected(relativePath) ? MobileColor.brandRedTint : MobileColor.sheetGroup)
                .border({ width: { left: this.isSelected(relativePath) ? 3 : 0 }, color: MobileColor.brandRed })
              }, (relativePath: string) => relativePath)
            }
            .width('100%')
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.surface)
            .clip(true)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
        .scrollBar(BarState.Off)
      } else if (this.showEmpty()) {
        Column() {
          EmptyState({
            title: '这个工作区没有可预览的文件',
            hint: '从桌面端把文件放进工作区后再刷新',
            actionLabel: '刷新',
            actionPrimary: false,
            onAction: (): void => {
              this.loadFiles();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: 60 })
      } else {
        Blank().layoutWeight(1)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  /** 预览区（窄屏整页与宽屏右列共用）；宽屏未选文件时给选择提示。 */
  @Builder
  private previewPane(): void {
    Column() {
      if (this.selectedPath.length === 0) {
        Text('在左侧选择文件查看内容')
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: MobileSpacing.xl })
      } else {
        if (this.previewNotice.length > 0) {
          NoticeBanner({ text: this.previewNotice, tone: 'amber' })
        }
        Column() {
          Scroll() {
            if (this.loadingPreview) {
              Column() {
                Row().width('68%').height(11).borderRadius(3).backgroundColor(MobileColor.separator)
                Row().width('46%').height(11).borderRadius(3).backgroundColor(MobileColor.separator)
                  .margin({ top: MobileSpacing.sm })
                Row().width('78%').height(11).borderRadius(3).backgroundColor(MobileColor.separator)
                  .margin({ top: MobileSpacing.sm })
                Text('正在读取…')
                  .fontSize(MobileType.meta)
                  .fontColor(MobileColor.textMuted)
                  .margin({ top: MobileSpacing.md })
              }
              .alignItems(HorizontalAlign.Start)
              .padding(MobileSpacing.md)
              .width('100%')
            } else if (this.previewContent.length > 0) {
              Text(this.previewContent)
                .fontFamily('monospace')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textPrimary)
                .width('100%')
                .padding(MobileSpacing.md)
            } else if (this.previewNotice.length === 0) {
              Text('（空文件）')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textMuted)
                .padding(MobileSpacing.md)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ top: MobileSpacing.sm })
        .backgroundColor(MobileColor.markdownCodeBlock)
        .borderRadius(MobileRadii.surface)
        .border({ width: 1, color: MobileColor.borderSubtle })
        .clip(true)
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({
      left: this.isWide ? MobileSpacing.screenInset : 0,
      right: this.isWide ? MobileSpacing.screenInset : 0,
      top: MobileSpacing.md,
      bottom: this.isWide ? MobileSpacing.screenInset : 0
    })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      DetailBar({
        title: this.headerTitle(),
        subtitle: this.headerSubtitle(),
        showBack: true,
        onBack: (): void => {
          this.goBack();
        },
        refreshable: this.isWide || this.selectedPath.length === 0,
        refreshing: this.loading || this.refreshing,
        refreshEnabled: !this.loading && !this.refreshing,
        onRefresh: (): void => {
          this.loadFiles();
        }
      })

      if (this.isWide) {
        Row() {
          Column() {
            this.listPane()
          }
          .width(MASTER_COLUMN_WIDTH)
          .height('100%')
          .border({ width: { right: 1 }, color: MobileColor.separator })

          Column() {
            this.previewPane()
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(VerticalAlign.Top)
      } else if (this.selectedPath.length === 0) {
        Column() {
          this.listPane()
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Column() {
          this.previewPane()
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
