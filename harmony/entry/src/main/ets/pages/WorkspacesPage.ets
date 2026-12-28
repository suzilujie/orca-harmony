/**
 * 工作区页（workspaces page）：顶部展示连接状态与「工作区 / 终端」两项计数，
 * 支持搜索（带清除）、分段筛选「全部 / 有终端」、卡片四等分操作（会话 / 终端 / 文件 / 改动）。
 * 首次加载显示静态骨架卡，空态、搜索无结果、离线条分开呈现；连接就绪后自动加载。
 * 视觉沿用「宣纸赤星」扁平主题，红色只用于选中态、主按钮与有终端徽标。
 */

import { common } from '@kit.AbilityKit';
import { SessionController } from '../common/session/session-controller';
import { WorktreePsRequest } from '../common/session/rpc-params';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { parseWorktreePs, WorktreeRow } from '../common/workspace/workspace-models';
import { publishFormSummary } from '../common/glance/form-bridge';
import { LiveActivity } from '../common/liveview/live-activity';
import { BrandMark } from '../components/BrandMark';

const BRANCH_PREFIX = 'refs/heads/';
const SHORT_ID_LENGTH = 8;
const MIN_REFRESH_MS = 500;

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
  @State private keyword: string = '';
  @State private onlyWithTerminal: boolean = false;
  /** 首次加载（无缓存数据）时显示骨架卡 */
  @State private loading: boolean = false;
  /** 手动刷新中：按钮转圈并禁止重复点击 */
  @State private refreshing: boolean = false;
  @State private loadError: string = '';
  private refreshTimer: number = -1;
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

  aboutToDisappear(): void {
    this.clearRefreshTimer();
  }

  onConnectionStateChange(): void {
    if (this.connectionState === 'connected') {
      this.refresh();
      return;
    }
    this.loading = false;
    this.refreshing = false;
    this.clearRefreshTimer();
    this.publishGlance();
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.loadError = '未连接';
      return;
    }
    if (this.connectionState !== 'connected') {
      return;
    }
    const firstLoad = this.worktrees.length === 0;
    this.loadError = '';
    if (firstLoad) {
      this.loading = true;
    } else {
      this.refreshing = true;
    }
    const startedAt = Date.now();
    const worktreeParams: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', worktreeParams).then((result: Object | null): void => {
      const rows = parseWorktreePs(result);
      const apply = (): void => {
        this.worktrees = rows;
        this.loading = false;
        this.refreshing = false;
        this.loadError = '';
        this.publishGlance();
      };
      const elapsed = Date.now() - startedAt;
      if (this.refreshing && elapsed < MIN_REFRESH_MS) {
        this.scheduleRefreshApply(MIN_REFRESH_MS - elapsed, apply);
        return;
      }
      apply();
    }, (error: Object): void => {
      this.loading = false;
      this.refreshing = false;
      this.loadError = '加载工作区失败：' + (error as Error).message;
    });
  }

  private scheduleRefreshApply(delay: number, apply: () => void): void {
    this.clearRefreshTimer();
    this.refreshTimer = setTimeout((): void => {
      this.refreshTimer = -1;
      apply();
    }, delay);
  }

  private clearRefreshTimer(): void {
    if (this.refreshTimer !== -1) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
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

  /** 去掉 refs/heads/ 前缀的分支短名；分支为空时退回目录末段名，再退回短哈希。 */
  private displayName(row: WorktreeRow): string {
    if (row.branch.length > 0) {
      const short = row.branch.indexOf(BRANCH_PREFIX) === 0 ? row.branch.substring(BRANCH_PREFIX.length) : row.branch;
      if (short.length > 0) {
        return short;
      }
    }
    const path = row.path.replace(/[\\/]+$/, '');
    const slash = Math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    const dir = slash >= 0 ? path.substring(slash + 1) : path;
    if (dir.length > 0) {
      return dir;
    }
    return row.id.length > SHORT_ID_LENGTH ? row.id.substring(0, SHORT_ID_LENGTH) : row.id;
  }

  private hasBranch(row: WorktreeRow): boolean {
    return row.branch.length > 0;
  }

  private hostText(): string {
    if (this.endpoint.length === 0) {
      return '未配对主机';
    }
    let host = this.endpoint;
    if (host.indexOf('ws://') === 0) {
      host = host.substring(5);
    } else if (host.indexOf('wss://') === 0) {
      host = host.substring(6);
    }
    return host + ' · 已加密';
  }

  private statsText(): string {
    if (this.loading && this.worktrees.length === 0) {
      return '正在读取工作区…';
    }
    return this.worktrees.length.toString() + ' 个工作区 · ' + this.totalTerminals().toString() + ' 个终端';
  }

  private stateText(): string {
    if (this.connectionState === 'connected') {
      return '在线';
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

  private bannerText(): string {
    if (this.loadError.length > 0) {
      return this.loadError;
    }
    return this.connectionState === 'waiting' ? '已断开，正在等待重连…' : '正在连接主机…';
  }

  private showBanner(): boolean {
    return this.loadError.length > 0 || this.connectionState !== 'connected';
  }

  private showSkeleton(): boolean {
    return this.loading && this.worktrees.length === 0;
  }

  private showEmpty(): boolean {
    return !this.showSkeleton() && this.connectionState === 'connected' && this.visibleWorktrees().length === 0;
  }

  private showList(): boolean {
    return !this.showSkeleton() && this.visibleWorktrees().length > 0;
  }

  private emptyTitle(): string {
    if (this.keyword.trim().length > 0) {
      return '没有匹配「' + this.keyword.trim() + '」的工作区';
    }
    if (this.onlyWithTerminal && this.worktrees.length > 0) {
      return '没有正在运行终端的工作区';
    }
    return '主机上还没有工作区';
  }

  private emptyHint(): string {
    if (this.keyword.trim().length > 0) {
      return '换个分支名或路径片段试试';
    }
    if (this.onlyWithTerminal && this.worktrees.length > 0) {
      return '切回「全部」查看其他工作区';
    }
    return '在桌面端创建或打开一个仓库后再刷新';
  }

  private emptyActionText(): string {
    if (this.keyword.trim().length > 0) {
      return '清除搜索';
    }
    if (this.onlyWithTerminal && this.worktrees.length > 0) {
      return '查看全部';
    }
    return '刷新';
  }

  private runEmptyAction(): void {
    if (this.keyword.trim().length > 0) {
      this.keyword = '';
      return;
    }
    if (this.onlyWithTerminal && this.worktrees.length > 0) {
      this.onlyWithTerminal = false;
      return;
    }
    this.refresh();
  }

  private canRefresh(): boolean {
    return this.connectionState === 'connected' && !this.loading && !this.refreshing;
  }

  @Builder
  private actionCell(symbol: Resource, label: string, emphasized: boolean, onTap: () => void) {
    Row() {
      SymbolGlyph(symbol)
        .fontSize(14)
        .fontColor([emphasized ? MobileColor.textPrimary : MobileColor.textSecondary])
      Text(label)
        .fontSize(MobileType.meta)
        .fontWeight(emphasized ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(emphasized ? MobileColor.textPrimary : MobileColor.textSecondary)
        .margin({ left: MobileSpacing.xs })
    }
    .layoutWeight(1)
    .height(46)
    .justifyContent(FlexAlign.Center)
    .onClick((): void => {
      onTap();
    })
  }

  @Builder
  private skeletonCard(titleWidth: string) {
    Column() {
      Row() {
        Row()
          .width(titleWidth)
          .height(14)
          .borderRadius(3)
          .backgroundColor(MobileColor.separator)
        Blank()
        Row()
          .width(44)
          .height(12)
          .borderRadius(3)
          .backgroundColor(MobileColor.separator)
      }
      .width('100%')

      Row()
        .width('68%')
        .height(11)
        .borderRadius(3)
        .backgroundColor(MobileColor.separator)
        .margin({ top: MobileSpacing.sm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
    .backgroundColor(MobileColor.sheetGroup)
    .border({ width: 1, color: MobileColor.separator })
    .borderRadius(MobileRadii.surface)
    .margin({ top: MobileSpacing.md })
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

      Text(this.hostText())
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: MobileSpacing.xs })

      Text(this.statsText())
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textMuted)
        .width('100%')
        .margin({ top: MobileSpacing.xxs })

      if (this.showBanner()) {
        Row() {
          Text(this.bannerText())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.statusAmberText)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.connectionState === 'connected' || this.loadError.length > 0) {
            Text('重试')
              .fontSize(MobileType.meta)
              .fontWeight(FontWeight.Medium)
              .fontColor(MobileColor.statusAmberText)
              .padding({ left: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
              .onClick((): void => {
                this.refresh();
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
        .backgroundColor(MobileColor.statusAmberTint)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.control)
        .margin({ top: MobileSpacing.sm })
      }

      Row() {
        Row() {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([MobileColor.textMuted])
            .margin({ left: MobileSpacing.md })
          TextInput({ placeholder: '搜索分支、路径', text: this.keyword })
            .layoutWeight(1)
            .height(38)
            .fontSize(MobileType.rowSubtitle)
            .fontColor(MobileColor.textPrimary)
            .placeholderColor(MobileColor.textMuted)
            .backgroundColor(Color.Transparent)
            .border({ width: 0 })
            .padding({ left: MobileSpacing.xs, right: MobileSpacing.xs })
            .caretColor(MobileColor.brandRed)
            .onChange((value: string): void => {
              this.keyword = value;
            })
          if (this.keyword.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([MobileColor.textMuted])
              .padding({ left: MobileSpacing.xs, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
              .onClick((): void => {
                this.keyword = '';
              })
          }
        }
        .layoutWeight(1)
        .height(40)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.control)

        Stack() {
          if (this.refreshing || this.loading) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(MobileColor.brandRed)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor([this.canRefresh() ? MobileColor.textSecondary : MobileColor.textMuted])
          }
        }
        .width(40)
        .height(40)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.control)
        .margin({ left: MobileSpacing.sm })
        .onClick((): void => {
          if (this.canRefresh()) {
            this.refresh();
          }
        })
      }
      .width('100%')
      .margin({ top: MobileSpacing.md })

      Row() {
        Text('全部 ' + this.worktrees.length.toString())
          .fontSize(MobileType.meta)
          .fontWeight(!this.onlyWithTerminal ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(!this.onlyWithTerminal ? MobileColor.brandRed : MobileColor.textSecondary)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
          .backgroundColor(!this.onlyWithTerminal ? MobileColor.sheetGroup : Color.Transparent)
          .borderRadius(3)
          .onClick((): void => {
            this.onlyWithTerminal = false;
          })
        Text('有终端 ' + this.totalTerminals().toString())
          .fontSize(MobileType.meta)
          .fontWeight(this.onlyWithTerminal ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.onlyWithTerminal ? MobileColor.brandRed : MobileColor.textSecondary)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
          .backgroundColor(this.onlyWithTerminal ? MobileColor.sheetGroup : Color.Transparent)
          .borderRadius(3)
          .onClick((): void => {
            this.onlyWithTerminal = true;
          })
      }
      .padding(2)
      .backgroundColor(MobileColor.bgRaised)
      .border({ width: 1, color: MobileColor.separator })
      .borderRadius(MobileRadii.control)
      .margin({ top: MobileSpacing.md })

      if (this.showSkeleton()) {
        Column() {
          this.skeletonCard('46%')
          this.skeletonCard('38%')
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.showEmpty()) {
        Column() {
          BrandMark({ markSize: 36 })
          Text(this.emptyTitle())
            .fontSize(MobileType.rowTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(MobileColor.textPrimary)
            .textAlign(TextAlign.Center)
            .margin({ top: MobileSpacing.md })
          Text(this.emptyHint())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .textAlign(TextAlign.Center)
            .margin({ top: MobileSpacing.xs })
          Text(this.emptyActionText())
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.keyword.trim().length > 0 || (this.onlyWithTerminal && this.worktrees.length > 0)
              ? MobileColor.textPrimary : MobileColor.onAccent)
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .backgroundColor(this.keyword.trim().length > 0 || (this.onlyWithTerminal && this.worktrees.length > 0)
              ? MobileColor.sheetGroup : MobileColor.createActionFill)
            .border({
              width: this.keyword.trim().length > 0 || (this.onlyWithTerminal && this.worktrees.length > 0) ? 1 : 0,
              color: MobileColor.separator
            })
            .borderRadius(MobileRadii.control)
            .margin({ top: MobileSpacing.lg })
            .onClick((): void => {
              this.runEmptyAction();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: 60 })
      } else if (this.connectionState !== 'connected' && this.worktrees.length === 0) {
        Column() {
          Text(this.connectionState === 'waiting' ? '等待重连主机…' : '正在连接主机…')
            .fontSize(MobileType.footnote)
            .fontColor(MobileColor.textMuted)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.showList()) {
        List() {
          ForEach(this.visibleWorktrees(), (row: WorktreeRow) => {
            ListItem() {
              Column() {
                Column() {
                  Row() {
                    Text(this.displayName(row))
                      .fontSize(MobileType.rowTitle)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(MobileColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (!this.hasBranch(row)) {
                      Text('未命名分支')
                        .fontSize(MobileType.badge)
                        .fontColor(MobileColor.textMuted)
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .border({ width: 1, color: MobileColor.separator })
                        .borderRadius(MobileRadii.pill)
                        .margin({ left: MobileSpacing.xsm })
                    }
                    Blank()
                    if (this.connectionState === 'connected') {
                      Text(row.liveTerminalCount > 0 ? row.liveTerminalCount.toString() + ' 终端' : '无终端')
                        .fontSize(MobileType.badge)
                        .fontWeight(row.liveTerminalCount > 0 ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(row.liveTerminalCount > 0 ? MobileColor.brandRed : MobileColor.textMuted)
                        .backgroundColor(row.liveTerminalCount > 0 ? MobileColor.brandRedTint : MobileColor.bgRaised)
                        .padding({ left: MobileSpacing.xsm, right: MobileSpacing.xsm, top: 3, bottom: 3 })
                        .borderRadius(MobileRadii.pill)
                        .margin({ left: MobileSpacing.sm })
                    } else {
                      Text('离线')
                        .fontSize(MobileType.badge)
                        .fontColor(MobileColor.textMuted)
                        .backgroundColor(MobileColor.bgRaised)
                        .padding({ left: MobileSpacing.xsm, right: MobileSpacing.xsm, top: 3, bottom: 3 })
                        .borderRadius(MobileRadii.pill)
                        .margin({ left: MobileSpacing.sm })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(row.path)
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: MobileSpacing.xs })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.sm })

                Row() {
                  this.actionCell($r('sys.symbol.ellipsis_message'), '会话', true, (): void => {
                    this.onOpenSessions(row.id);
                  })
                  this.actionCell($r('sys.symbol.code'), '终端', false, (): void => {
                    this.onOpenTerminals(row.id);
                  })
                  this.actionCell($r('sys.symbol.doc_text'), '文件', false, (): void => {
                    this.onOpenFiles(row.id);
                  })
                  this.actionCell($r('sys.symbol.arrow_left_arrow_right'), '改动', false, (): void => {
                    this.onOpenDiff(row.id);
                  })
                }
                .width('100%')
                .height(46)
                .border({ width: { top: 1 }, color: MobileColor.separator })
              }
              .width('100%')
              .backgroundColor(MobileColor.sheetGroup)
              .border({ width: 1, color: MobileColor.separator })
              .borderRadius(MobileRadii.surface)
              .margin({ top: MobileSpacing.md })
              .opacity(this.connectionState === 'connected' ? 1 : 0.55)
            }
          }, (row: WorktreeRow) => row.id)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      } else {
        Blank()
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.lg, bottom: MobileSpacing.md })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
