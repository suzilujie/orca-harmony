/**
 * 终端列表页（terminals page）：按工作区筛选 terminal.list（未指定时列出全部），点某条终端进入实时终端页。
 * 视觉对齐官方移动端分组列表：分组底色 + 单张圆角 16 卡片内多行分隔。
 */

import { SessionController } from '../common/session/session-controller';
import { TerminalListRequest } from '../common/session/rpc-params';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { parseTerminalList, TerminalRow } from '../common/workspace/workspace-models';

interface CreateTerminalTabParams {
  worktree: string;
}

interface CreatedTerminalTab {
  handle: string;
  tabId: string;
}

/** 读取 session.tabs.createTerminal 的回包：只关心新标签 id 与可订阅的终端句柄 */
function parseCreatedTerminalTab(result: Object | null): CreatedTerminalTab | null {
  if (result === null || typeof result !== 'object' || Array.isArray(result)) {
    return null;
  }
  const root = result as Record<string, Object | null>;
  const tab = root['tab'];
  if (tab === null || typeof tab !== 'object' || Array.isArray(tab)) {
    return null;
  }
  const fields = tab as Record<string, Object | null>;
  const id = fields['id'];
  const terminal = fields['terminal'];
  return {
    tabId: typeof id === 'string' ? id : '',
    handle: typeof terminal === 'string' ? terminal : ''
  };
}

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

  private createTerminal(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    if (this.worktree.length === 0) {
      this.message = '请从工作区卡片进入后再新建终端';
      return;
    }
    this.message = '正在新建终端…';
    const params: CreateTerminalTabParams = { worktree: 'id:' + this.worktree };
    controller.rpc.request('session.tabs.createTerminal', params).then((result: Object | null): void => {
      const created = parseCreatedTerminalTab(result);
      if (created === null) {
        this.message = '主机没有返回新终端信息';
        return;
      }
      this.message = '';
      if (created.handle.length > 0) {
        this.onOpenTerminal(created.handle);
      } else {
        this.refresh();
      }
    }, (error: Object): void => {
      this.message = '新建终端失败：' + (error as Error).message;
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
          .fontColor(MobileColor.accentBlue)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            this.onBack();
          })
        Column() {
          Text('终端')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
          Text(this.subtitle())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.xs })
        .layoutWeight(1)
        Text('新建')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.createTerminal();
          })
        Text('刷新')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.refresh();
          })
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      if (this.terminals.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.terminals, (row: TerminalRow, index: number) => {
                Row() {
                  Row()
                    .width(8)
                    .height(8)
                    .borderRadius(MobileRadii.pill)
                    .backgroundColor(row.connected ? MobileColor.statusGreen : MobileColor.textMuted)
                    .margin({ right: MobileSpacing.md })
                  Column() {
                    Text(row.title)
                      .fontSize(MobileType.rowTitle)
                      .fontColor(MobileColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text((row.branch.length > 0 ? row.branch + ' · ' : '') + row.handle +
                      (row.writable ? '' : ' · 只读'))
                      .fontSize(MobileType.meta)
                      .fontColor(MobileColor.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .margin({ top: MobileSpacing.xxs })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Text(row.connected ? '在线' : '离线')
                    .fontSize(MobileType.meta)
                    .fontColor(row.connected ? MobileColor.statusGreen : MobileColor.textMuted)
                    .margin({ left: MobileSpacing.sm })
                  Text('›')
                    .fontSize(MobileType.rowTitle)
                    .fontColor(MobileColor.textMuted)
                    .margin({ left: MobileSpacing.xs })
                }
                .width('100%')
                .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.terminals.length - 1 ? 1 : 0 }, color: MobileColor.separator })
                .onClick((): void => {
                  this.onOpenTerminal(row.handle);
                })
              }, (row: TerminalRow) => row.handle)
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
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
