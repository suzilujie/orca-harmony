/**
 * 工作区页（workspaces page）：顶部展示连接状态与概览，支持搜索与「有终端」筛选，
 * 点卡片按钮进终端列表或改动页。连接未就绪时显示等待文案，变为已连接后自动加载。
 * 视觉对齐官方移动端分组列表：分组底色 + 圆角 16 卡片，无渐变与装饰性 HUD。
 */

import { common } from '@kit.AbilityKit';
import { SessionController } from '../common/session/session-controller';
import { RepoListRequest, WorktreePsRequest } from '../common/session/rpc-params';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { parseRepoList, parseWorktreePs, RepoRow, WorktreeRow } from '../common/workspace/workspace-models';
import { publishFormSummary } from '../common/glance/form-bridge';
import { LiveActivity } from '../common/liveview/live-activity';
import { BrandMark } from '../components/BrandMark';

@Component
export struct WorkspacesPage {
  controller: SessionController | null = null;
  endpoint: string = '';
  @Prop @Watch('onConnectionStateChange') connectionState: DirectConnectionState = 'idle';
  onOpenSessions: (worktree: string) => void = (_worktree: string): void => {};
  onOpenFiles: (worktree: string) => void = (_worktree: string): void => {};
  onOpenTerminals: (worktree: string) => void = (_worktree: string): void => {};
  onOpenDiff: (worktree: string) => void = (_worktree: string): void => {};
  @State private worktrees: WorktreeRow[] = [];
  @State private repos: RepoRow[] = [];
  @State private message: string = '正在加载…';
  @State private keyword: string = '';
  @State private onlyWithTerminal: boolean = false;
  private readonly liveActivity: LiveActivity = new LiveActivity();

  /** 把当前连接与工作区概览同步给服务卡片与实况窗；失败静默。 */
  private publishGlance(): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      let summary = '正在连接主机…';
      if (this.connectionState === 'connected') {
        summary = '在线 · ' + this.worktrees.length.toString() + ' 个工作区 · ' +
          this.totalTerminals().toString() + ' 个终端';
      } else if (this.connectionState === 'waiting') {
        summary = '离线，等待重连';
      }
      publishFormSummary(context, summary);
      this.liveActivity.show('Orca 工作区', summary);
    } catch (error) {
    }
  }

  aboutToAppear(): void {
    this.onConnectionStateChange();
  }

  onConnectionStateChange(): void {
    if (this.connectionState === 'connected') {
      this.refresh();
      return;
    }
    this.message = this.waitingText();
    this.publishGlance();
  }

  private waitingText(): string {
    return this.connectionState === 'waiting' ? '已断开，等待重连…' : '正在连接…';
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    if (this.connectionState !== 'connected') {
      this.message = this.waitingText();
      return;
    }
    this.message = '正在加载…';
    const worktreeParams: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', worktreeParams).then((result: Object | null): void => {
      const rows = parseWorktreePs(result);
      this.worktrees = rows;
      this.message = rows.length === 0 ? '没有工作区' : '';
      this.publishGlance();
    }, (error: Object): void => {
      this.message = '加载工作区失败：' + (error as Error).message;
    });
    const repoParams: RepoListRequest = {};
    controller.rpc.request('repo.list', repoParams).then((result: Object | null): void => {
      this.repos = parseRepoList(result);
    }, (): void => {});
  }

  private totalTerminals(): number {
    let total = 0;
    for (let i = 0; i < this.worktrees.length; i++) {
      total += this.worktrees[i].liveTerminalCount;
    }
    return total;
  }

  private visibleWorktrees(): WorktreeRow[] {
    const keyword = this.keyword.trim().toLowerCase();
    const rows: WorktreeRow[] = [];
    for (let i = 0; i < this.worktrees.length; i++) {
      const row = this.worktrees[i];
      if (this.onlyWithTerminal && row.liveTerminalCount <= 0) {
        continue;
      }
      if (keyword.length > 0 && row.branch.toLowerCase().indexOf(keyword) < 0 &&
        row.path.toLowerCase().indexOf(keyword) < 0) {
        continue;
      }
      rows.push(row);
    }
    return rows;
  }

  private stateText(): string {
    if (this.connectionState === 'connected') {
      return '在线 · 已加密';
    }
    if (this.connectionState === 'waiting') {
      return '重连中';
    }
    if (this.connectionState === 'connecting') {
      return '连接中';
    }
    return '离线';
  }

  private stateColor(): Resource {
    if (this.connectionState === 'connected') {
      return MobileColor.statusGreen;
    }
    if (this.connectionState === 'waiting') {
      return MobileColor.statusAmber;
    }
    if (this.connectionState === 'connecting') {
      return MobileColor.accentBlue;
    }
    return MobileColor.textMuted;
  }

  build() {
    Column() {
      Row() {
        BrandMark({ markSize: 22 })
        Text('工作区')
          .fontSize(MobileType.pageTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(MobileColor.textPrimary)
          .margin({ left: MobileSpacing.sm })
        Blank()
        Row() {
          Row()
            .width(6)
            .height(6)
            .borderRadius(MobileRadii.pill)
            .backgroundColor(this.stateColor())
            .margin({ right: MobileSpacing.xsm })
          Text(this.stateText())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
        }
        .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.pill)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.endpoint.length > 0 ? this.endpoint : '未配对主机')
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: MobileSpacing.xs })

      Text(this.worktrees.length.toString() + ' 个工作区 · ' + this.repos.length.toString() + ' 个仓库 · ' +
        this.totalTerminals().toString() + ' 个终端')
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textMuted)
        .width('100%')
        .margin({ top: MobileSpacing.xxs })

      Row() {
        TextInput({ placeholder: '搜索分支或路径…', text: this.keyword })
          .layoutWeight(1)
          .height(40)
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.textPrimary)
          .placeholderColor(MobileColor.textMuted)
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.control)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md })
          .caretColor(MobileColor.brandRed)
          .onChange((value: string): void => {
            this.keyword = value;
          })
        Text('刷新')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .margin({ left: MobileSpacing.sm })
          .onClick((): void => {
            this.refresh();
          })
      }
      .width('100%')
      .margin({ top: MobileSpacing.md })

      Row() {
        Text('全部 ' + this.worktrees.length.toString())
          .fontSize(MobileType.meta)
          .fontWeight(FontWeight.Medium)
          .fontColor(!this.onlyWithTerminal ? MobileColor.onAccent : MobileColor.textSecondary)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
          .backgroundColor(!this.onlyWithTerminal ? MobileColor.accentBlue : MobileColor.sheetGroup)
          .border({ width: 1, color: !this.onlyWithTerminal ? MobileColor.accentBlue : MobileColor.separator })
          .borderRadius(MobileRadii.pill)
          .onClick((): void => {
            this.onlyWithTerminal = false;
          })
        Text('有终端 ' + this.totalTerminals().toString())
          .fontSize(MobileType.meta)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.onlyWithTerminal ? MobileColor.onAccent : MobileColor.textSecondary)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
          .backgroundColor(this.onlyWithTerminal ? MobileColor.accentBlue : MobileColor.sheetGroup)
          .border({ width: 1, color: this.onlyWithTerminal ? MobileColor.accentBlue : MobileColor.separator })
          .borderRadius(MobileRadii.pill)
          .margin({ left: MobileSpacing.sm })
          .onClick((): void => {
            this.onlyWithTerminal = true;
          })
      }
      .width('100%')
      .margin({ top: MobileSpacing.md })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .margin({ top: MobileSpacing.sm })
      }

      List() {
        ForEach(this.visibleWorktrees(), (row: WorktreeRow) => {
          ListItem() {
            Column() {
              Row() {
                Text(row.branch.length > 0 ? row.branch : row.id)
                  .fontSize(MobileType.rowTitle)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(MobileColor.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(row.liveTerminalCount.toString() + ' 个终端')
                  .fontSize(MobileType.meta)
                  .fontColor(row.liveTerminalCount > 0 ? MobileColor.accentBlue : MobileColor.textMuted)
                  .margin({ left: MobileSpacing.sm })
              }
              .width('100%')

              Text(row.path)
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .margin({ top: MobileSpacing.xxs })

              Row() {
                Text('会话')
                  .fontSize(MobileType.rowSubtitle)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(MobileColor.accentBlue)
                  .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm, right: MobileSpacing.lg })
                  .onClick((): void => {
                    this.onOpenSessions(row.id);
                  })
                Text('终端')
                  .fontSize(MobileType.rowSubtitle)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(MobileColor.accentBlue)
                  .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm, right: MobileSpacing.lg })
                  .onClick((): void => {
                    this.onOpenTerminals(row.id);
                  })
                Text('文件')
                  .fontSize(MobileType.rowSubtitle)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(MobileColor.accentBlue)
                  .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm, right: MobileSpacing.lg })
                  .onClick((): void => {
                    this.onOpenFiles(row.id);
                  })
                Text('改动')
                  .fontSize(MobileType.rowSubtitle)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(MobileColor.textSecondary)
                  .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
                  .onClick((): void => {
                    this.onOpenDiff(row.id);
                  })
              }
              .width('100%')
              .margin({ top: MobileSpacing.xs })
            }
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.sm })
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.surface)
            .alignItems(HorizontalAlign.Start)
          }
        }, (row: WorktreeRow) => row.id)
      }
      .width('100%')
      .layoutWeight(1)
      .margin({ top: MobileSpacing.md })
      .scrollBar(BarState.Off)

      if (this.repos.length > 0) {
        Text('仓库 ' + this.repos.length.toString() + ' 个：' + this.repos[0].name +
          (this.repos.length > 1 ? ' 等' : ''))
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .margin({ top: MobileSpacing.sm, bottom: MobileSpacing.xs })
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.lg })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
