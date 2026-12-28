/**
 * 终端列表页（terminals page）：按工作区筛选 terminal.list（未指定时列出全部），点某条终端进入实时终端页。
 */

import { SessionController } from '../common/session/session-controller';
import { TerminalListRequest } from '../common/session/rpc-params';
import { TechTheme } from '../common/ui/tech-theme';
import { parseTerminalList, TerminalRow } from '../common/workspace/workspace-models';

@Component
export struct TerminalsPage {
  controller: SessionController | null = null;
  worktree: string = '';
  onOpenTerminal: (handle: string) => void = (_handle: string): void => {};
  onBack: () => void = () => {};
  @State private terminals: TerminalRow[] = [];
  @State private message: string = '正在加载…';

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    this.message = '正在加载…';
    const params: TerminalListRequest = { includePreview: false, limit: 50 };
    if (this.worktree.length > 0) {
      params.worktree = this.worktree;
    }
    controller.rpc.request('terminal.list', params).then((result: Object | null): void => {
      const rows = parseTerminalList(result);
      this.terminals = rows;
      this.message = rows.length === 0
        ? (this.worktree.length > 0 ? '这个工作区还没有终端' : '还没有终端')
        : '';
    }, (error: Object): void => {
      this.message = '加载终端失败：' + (error as Error).message;
    });
  }

  private subtitle(): string {
    if (this.worktree.length === 0) {
      return '全部终端 · ' + this.terminals.length.toString();
    }
    return this.worktree;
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
            this.onBack();
          })
        Column() {
          Text('终端')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(TechTheme.text)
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
            this.refresh();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(12)
          .fontColor(TechTheme.warnText)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
      }

      List() {
        ForEach(this.terminals, (row: TerminalRow) => {
          ListItem() {
            Row() {
              Row()
                .width(8)
                .height(8)
                .borderRadius(4)
                .backgroundColor(row.connected ? TechTheme.ok : TechTheme.dim)
                .margin({ right: 10 })
              Column() {
                Text(row.title)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(TechTheme.text)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text((row.branch.length > 0 ? row.branch + ' · ' : '') + row.handle +
                  (row.writable ? '' : ' · 只读'))
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor(TechTheme.muted)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text(row.connected ? '在线' : '离线')
                .fontSize(11)
                .fontColor(row.connected ? TechTheme.okText : TechTheme.muted)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(row.connected ? TechTheme.okSoft : TechTheme.surfaceSoft)
                .borderRadius(999)
              Text('›')
                .fontSize(18)
                .fontColor(TechTheme.accent)
                .margin({ left: 8 })
            }
            .width('100%')
            .padding(13)
            .backgroundColor(TechTheme.surface)
            .borderRadius(16)
            .border({ width: 1, color: TechTheme.border })
            .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
            .margin({ bottom: 10 })
            .onClick((): void => {
              this.onOpenTerminal(row.handle);
            })
          }
        }, (row: TerminalRow) => row.handle)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(TechTheme.bg)
    .alignItems(HorizontalAlign.Start)
  }
}
