/**
 * 文件页（files page）：列出工作区文件（files.list），点开只读预览文本内容（files.read）。
 * 二进制或超出大小限制的文件只提示不渲染正文；视觉对齐分组列表：圆角卡片列文件，内容区等宽字体。
 * 宽屏（≥600vp）改左右双列：左列文件清单，右列预览；窄屏保留列表与预览整页切换。
 */

import { SessionController } from '../common/session/session-controller';
import { parseFilePaths, parseFilePreview } from '../common/files/file-models';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { MASTER_COLUMN_WIDTH } from '../common/ui/breakpoints';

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
  @State private message: string = '正在加载…';
  @State private selectedPath: string = '';
  @State private previewContent: string = '';
  @State private previewNotice: string = '';
  @State private loadingPreview: boolean = false;
  @StorageProp('isWideLayout') private isWide: boolean = false;

  aboutToAppear(): void {
    this.loadFiles();
  }

  private loadFiles(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    this.message = '正在加载…';
    const params: FilesListParams = { worktree: this.worktree };
    controller.rpc.request('files.list', params).then((result: Object | null): void => {
      const paths = parseFilePaths(result);
      this.paths = paths;
      this.message = paths.length === 0 ? '这个工作区没有可预览的文件' : '';
    }, (error: Object): void => {
      this.message = '加载文件失败：' + (error as Error).message;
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

  /** 文件清单（窄屏整页与宽屏左列共用）。 */
  @Builder
  private listPane(): void {
    Column() {
      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(this.paths.length === 0 ? MobileColor.textMuted : MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      }
      if (this.paths.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.paths, (relativePath: string, index: number) => {
                Row() {
                  Text(relativePath)
                    .fontSize(MobileType.rowSubtitle)
                    .fontColor(this.selectedPath === relativePath ? MobileColor.accentBlue : MobileColor.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text('›')
                    .fontSize(MobileType.rowTitle)
                    .fontColor(MobileColor.textMuted)
                    .margin({ left: MobileSpacing.xs })
                }
                .width('100%')
                .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.paths.length - 1 ? 1 : 0 }, color: MobileColor.separator })
                .onClick((): void => {
                  this.openFile(relativePath);
                })
              }, (relativePath: string) => relativePath)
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
        Column() {
          if (this.previewNotice.length > 0) {
            Text(this.previewNotice)
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.statusAmberText)
              .width('100%')
              .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
              .backgroundColor(MobileColor.bgRaised)
              .border({ width: { bottom: 1 }, color: MobileColor.separator })
          }
          Scroll() {
            if (this.loadingPreview) {
              Text('正在读取…')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textMuted)
                .padding(MobileSpacing.md)
            } else if (this.previewContent.length > 0) {
              Text(this.previewContent)
                .fontFamily('monospace')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textPrimary)
                .width('100%')
                .padding(MobileSpacing.md)
            } else {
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
        .backgroundColor(MobileColor.markdownCodeBlock)
        .borderRadius(MobileRadii.surface)
        .border({ width: 1, color: MobileColor.borderSubtle })
        .clip(true)
        .alignItems(HorizontalAlign.Start)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, bottom: MobileSpacing.screenInset })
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
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(MobileColor.accentBlue)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            this.goBack();
          })
        Column() {
          Text(!this.isWide && this.selectedPath.length > 0 ? this.selectedPath : '文件')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(!this.isWide && this.selectedPath.length > 0 ? this.worktree : this.paths.length.toString() + ' 个文件')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.xs })
        .layoutWeight(1)
        if (this.isWide || this.selectedPath.length === 0) {
          Text('刷新')
            .fontSize(MobileType.rowSubtitle)
            .fontColor(MobileColor.accentBlue)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .onClick((): void => {
              this.loadFiles();
            })
        }
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })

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
        this.listPane()
      } else {
        this.previewPane()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
