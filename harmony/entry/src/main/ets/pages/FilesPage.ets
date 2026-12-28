/**
 * 文件页（files page）：列出工作区文件（files.list），点开只读预览文本内容（files.read）。
 * 二进制或超出大小限制的文件只提示不渲染正文；视觉对齐分组列表：圆角卡片列文件，内容区等宽字体。
 */

import { SessionController } from '../common/session/session-controller';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';

interface FilesListParams {
  worktree: string;
}

interface FileReadParams {
  worktree: string;
  relativePath: string;
}

interface FilePreviewData {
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
    if (this.selectedPath.length > 0) {
      this.clearSelection();
      return;
    }
    this.onBack();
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
          Text(this.selectedPath.length > 0 ? this.selectedPath : '文件')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.selectedPath.length > 0 ? this.worktree : this.paths.length.toString() + ' 个文件')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.xs })
        .layoutWeight(1)
        if (this.selectedPath.length === 0) {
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

      if (this.selectedPath.length === 0) {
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
                      .fontColor(MobileColor.textPrimary)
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
        .margin({ top: MobileSpacing.md })
        .backgroundColor(MobileColor.markdownCodeBlock)
        .borderRadius(MobileRadii.surface)
        .border({ width: 1, color: MobileColor.borderSubtle })
        .clip(true)
        .alignItems(HorizontalAlign.Start)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, bottom: MobileSpacing.screenInset })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
