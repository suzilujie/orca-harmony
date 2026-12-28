/**
 * 首页（Index）：根导航与配对/会话生命周期。
 * 启动读取已配对主机，有则直接建连并进工作区；否则进配对页。建连后接上通知订阅与本地通知，
 * 配对信息存 preferences，撤销配对时清除并回到配对页。
 */

import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, window } from '@kit.ArkUI';
import { SessionController } from '../common/session/session-controller';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { PairedHost, PairingStore } from '../common/store/pairing-store';
import { LastSession, LastSessionStore } from '../common/store/last-session-store';
import {
  decodeHandoffJson,
  HANDOFF_PENDING_KEY,
  HandoffState
} from '../common/handoff/handoff-state';
import { setCurrentHandoff } from '../common/handoff/handoff-bridge';
import { BackgroundKeepAlive } from '../common/background/keep-alive';
import { PreferencesBackend } from '../common/store/preferences-backend';
import { LocalNotifier } from '../common/notify/local-notifier';
import { NotificationFeed } from '../common/notify/notification-feed';
import { MobileColor, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { MASTER_COLUMN_WIDTH, WideLayoutWatcher } from '../common/ui/breakpoints';
import { sessionPlaceholderTitle } from '../common/workspace/display-names';
import { BottomNav } from '../components/BottomNav';
import { SideNav } from '../components/SideNav';
import { PairingPage } from './PairingPage';
import { WorkspacesPage } from './WorkspacesPage';
import { TerminalsPage } from './TerminalsPage';
import { TerminalPage } from './TerminalPage';
import { DiffPage } from './DiffPage';
import { SettingsPage } from './SettingsPage';
import { SessionsPage } from './SessionsPage';
import { ChatPage } from './ChatPage';
import { AutomationsPage } from './AutomationsPage';
import { TasksPage } from './TasksPage';
import { FilesPage } from './FilesPage';

type AppPage = 'pairing' | 'workspaces' | 'sessions' | 'chat' | 'terminals' | 'terminal' | 'diff' | 'files' | 'tasks' | 'settings' | 'automations';

@Entry
@Component
struct Index {
  @State private page: AppPage = 'pairing';
  @State private pairedHost: PairedHost | null = null;
  @State private connectionState: DirectConnectionState = 'idle';
  @State private connectionError: string = '';
  @State private activeHandle: string = '';
  @State private activeWorktree: string = '';
  @State private activeSessionId: string = '';
  @State private activeSessionTitle: string = '';
  @State private activeSessionAgent: string = '';
  @State private notificationsEnabled: boolean = false;
  @StorageProp('isWideLayout') private isWide: boolean = false;
  @StorageProp('handoffPending') @Watch('onHandoffPending') private handoffPending: string = '';
  private store: PairingStore | null = null;
  private lastSessionStore: LastSessionStore | null = null;
  private restoredLastSession: boolean = false;
  private pendingHandoff: HandoffState | null = null;
  private controller: SessionController | null = null;
  private readonly keepAlive: BackgroundKeepAlive = new BackgroundKeepAlive();
  private readonly notifier: LocalNotifier = new LocalNotifier();
  private readonly wideWatcher: WideLayoutWatcher = new WideLayoutWatcher();
  private feed: NotificationFeed | null = null;
  /** 键盘是否弹起：弹起时收起底部标签栏，把高度让给聊天区 */
  @State private keyboardOpen: boolean = false;
  private mainWindow: window.Window | null = null;
  private readonly keyboardListener = (height: number): void => {
    this.keyboardOpen = height > 0;
  };

  aboutToAppear(): void {
    // 默认 OFFSET 避让会把整页上移，聊天头部与底栏被顶出屏幕；改成 RESIZE 让页面自身压缩重排
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (error) {
      // 低版本不支持时保持系统默认避让
    }
    this.watchKeyboard();
    try {
      this.wideWatcher.start(this.getUIContext());
    } catch (error) {
      this.wideWatcher.stop();
    }
    let store: PairingStore | null = null;
    let lastSessionStore: LastSessionStore | null = null;
    try {
      const context = getContext(this) as common.Context;
      const backend = new PreferencesBackend(context);
      store = new PairingStore(backend);
      lastSessionStore = new LastSessionStore(backend);
    } catch (error) {
      store = null;
      lastSessionStore = null;
    }
    this.store = store;
    this.lastSessionStore = lastSessionStore;
    AppStorage.setOrCreate<string>(HANDOFF_PENDING_KEY, this.handoffPending);
    this.takePendingHandoff();
    const host = store !== null ? store.load() : null;
    if (host !== null) {
      this.startSession(host);
    } else {
      this.page = 'pairing';
    }
  }

  aboutToDisappear(): void {
    this.unwatchKeyboard();
    this.wideWatcher.stop();
    this.stopSession();
  }

  /** 订阅主窗口键盘高度变化，记录键盘是否弹起。 */
  private watchKeyboard(): void {
    if (this.mainWindow !== null) {
      return;
    }
    window.getLastWindow(getContext(this) as common.UIAbilityContext)
      .then((win: window.Window): void => {
        this.mainWindow = win;
        win.on('keyboardHeightChange', this.keyboardListener);
      })
      .catch((): void => {
        this.mainWindow = null;
      });
  }

  private unwatchKeyboard(): void {
    const win = this.mainWindow;
    this.mainWindow = null;
    if (win === null) {
      return;
    }
    try {
      win.off('keyboardHeightChange', this.keyboardListener);
    } catch (error) {
      // 窗口已销毁时忽略解绑失败
    }
  }

  /** 系统返回键逐级回退页面；已在配对页或工作区页时交回系统默认处理。 */
  onBackPress(): boolean {
    if (this.page === 'chat') {
      this.page = 'sessions';
      return true;
    }
    if (this.page === 'terminal') {
      this.page = 'terminals';
      return true;
    }
    if (this.page === 'automations') {
      this.page = 'settings';
      return true;
    }
    if (this.page === 'sessions' || this.page === 'terminals' || this.page === 'diff' || this.page === 'files' ||
      this.page === 'settings') {
      this.page = 'workspaces';
      return true;
    }
    return false;
  }

  private startSession(host: PairedHost): void {
    this.stopSession();
    this.restoredLastSession = false;
    this.pairedHost = host;
    this.connectionState = 'connecting';
    this.connectionError = '';
    const controller = new SessionController({
      host: host,
      onStateChange: (state: DirectConnectionState, error: Error | null): void => {
        this.connectionState = state;
        if (error !== null) {
          this.connectionError = error.message;
        }
        this.syncNotificationFeed(state);
        this.syncKeepAlive(state);
        if (state === 'connected') {
          this.restoreLastSession();
        }
      },
      onDisconnected: (error: Error): void => {
        this.connectionError = error.message;
      },
      onHostUpdated: (updated: PairedHost): void => {
        this.pairedHost = updated;
        const store = this.store;
        if (store !== null) {
          try {
            store.save(updated);
          } catch (error) {
          }
        }
      }
    });
    this.controller = controller;
    this.feed = new NotificationFeed(controller.rpc, this.notifier, (_note: string): void => {});
    controller.start();
    this.page = 'workspaces';
  }

  private stopSession(): void {
    const feed = this.feed;
    this.feed = null;
    if (feed !== null) {
      feed.dispose();
    }
    const controller = this.controller;
    this.controller = null;
    if (controller !== null) {
      controller.dispose();
    }
    this.connectionState = 'stopped';
    this.syncKeepAlive('stopped');
    setCurrentHandoff(null);
  }

  /** 已连接时申请长时任务保持后台连接与通知，其余状态停止；失败静默。 */
  private syncKeepAlive(state: DirectConnectionState): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      if (state === 'connected') {
        this.keepAlive.start(context);
      } else {
        this.keepAlive.stop(context);
      }
    } catch (error) {
    }
  }

  /** 记住最近打开的会话，供下次启动恢复与跨端流转（continuation）使用；存储失败不影响进入聊天。 */
  private rememberSession(sessionId: string, title: string, agent: string): void {
    const worktree = this.activeWorktree;
    const handoff: HandoffState = {
      worktree: worktree,
      sessionId: sessionId,
      title: title,
      agent: agent
    };
    setCurrentHandoff(handoff);
    const store = this.lastSessionStore;
    if (store === null) {
      return;
    }
    const record: LastSession = {
      worktree: worktree,
      sessionId: sessionId,
      title: title,
      agent: agent,
      savedAt: Date.now()
    };
    try {
      store.save(record);
    } catch (error) {
      return;
    }
  }

  /** 首次连上主机时恢复到上次打开的会话；流转过来的会话优先，用户已离开工作区页时不跳转。 */
  private restoreLastSession(): void {
    if (this.restoredLastSession) {
      return;
    }
    this.restoredLastSession = true;
    if (this.applyPendingHandoff()) {
      return;
    }
    if (this.page !== 'workspaces' || this.activeSessionId.length > 0) {
      return;
    }
    const store = this.lastSessionStore;
    if (store === null) {
      return;
    }
    const last = store.load();
    if (last === null) {
      return;
    }
    this.activeWorktree = last.worktree;
    this.activeSessionId = last.sessionId;
    this.activeSessionTitle = sessionPlaceholderTitle(last.sessionId);
    this.activeSessionAgent = last.agent;
    this.page = 'chat';
  }

  /** 读取流转参数并清空 AppStorage 信号；空串或格式非法直接丢弃。 */
  private takePendingHandoff(): void {
    const raw = this.handoffPending;
    if (raw.length === 0) {
      return;
    }
    AppStorage.setOrCreate<string>(HANDOFF_PENDING_KEY, '');
    const state = decodeHandoffJson(raw);
    if (state !== null) {
      this.pendingHandoff = state;
    }
  }

  /** 已连接且收到流转会话时跳到该会话并记为上次会话；未连接时等连上再恢复。 */
  private applyPendingHandoff(): boolean {
    const state = this.pendingHandoff;
    if (state === null || this.connectionState !== 'connected') {
      return false;
    }
    this.pendingHandoff = null;
    this.activeWorktree = state.worktree;
    this.activeSessionId = state.sessionId;
    this.activeSessionTitle = sessionPlaceholderTitle(state.sessionId);
    this.activeSessionAgent = state.agent;
    this.page = 'chat';
    this.rememberSession(state.sessionId, this.activeSessionTitle, state.agent);
    return true;
  }

  /** 对端经应用接续送来会话时触发：已连接立刻跳转，否则留给 restoreLastSession。 */
  private onHandoffPending(): void {
    this.takePendingHandoff();
    this.applyPendingHandoff();
  }

  /** 清除上次会话记录与流转会话：重新配对或撤销配对时调用，避免沿用旧主机的会话。 */
  private clearLastSession(): void {
    setCurrentHandoff(null);
    const store = this.lastSessionStore;
    if (store === null) {
      return;
    }
    try {
      store.clear();
    } catch (error) {
      return;
    }
  }

  private syncNotificationFeed(state: DirectConnectionState): void {
    const feed = this.feed;
    if (feed === null) {
      return;
    }
    if (state === 'connected') {
      feed.start();
    } else {
      feed.stop();
    }
  }

  private requestNotifications(): void {
    const context = getContext(this) as common.UIAbilityContext;
    this.notifier.requestEnable(context).then((enabled: boolean): void => {
      this.notificationsEnabled = enabled;
    }, (_error: Object): void => {});
  }

  private handlePaired(host: PairedHost): void {
    this.clearLastSession();
    const store = this.store;
    if (store !== null) {
      store.save(host);
    }
    this.startSession(host);
    this.requestNotifications();
  }

  private handleUnpair(): void {
    this.stopSession();
    this.clearLastSession();
    const store = this.store;
    if (store !== null) {
      store.clear();
    }
    this.pairedHost = null;
    this.connectionError = '';
    this.page = 'pairing';
  }

  /** 底部标签切换一级页面：终端标签展示全部终端，改动标签未选工作区时由改动页取第一条工作区。 */
  private handleTab(key: string): void {
    if (key === 'workspaces') {
      this.page = 'workspaces';
      return;
    }
    if (key === 'terminals') {
      this.activeWorktree = '';
      this.page = 'terminals';
      return;
    }
    if (key === 'diff') {
      this.page = 'diff';
      return;
    }
    if (key === 'tasks') {
      this.page = 'tasks';
      return;
    }
    if (key === 'settings') {
      this.page = 'settings';
    }
  }

  private handleReconnect(): void {
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    this.connectionError = '';
    controller.stop();
    controller.start();
  }

  private connectionLabel(): string {
    let base = '未连接';
    if (this.connectionState === 'connected') {
      base = '已连接';
    } else if (this.connectionState === 'connecting') {
      base = '连接中…';
    } else if (this.connectionState === 'waiting') {
      base = '已断开，等待重连';
    } else if (this.connectionState === 'stopped') {
      base = '已停止';
    }
    if (this.connectionError.length > 0 && this.connectionState !== 'connected') {
      return base + ' · ' + this.connectionError;
    }
    return base;
  }

  /** 侧边导航高亮用的一级标签键：二级页面归属到对应的一级标签。 */
  private navKey(): string {
    if (this.page === 'automations') {
      return 'settings';
    }
    if (this.page === 'sessions' || this.page === 'chat' || this.page === 'files') {
      return 'workspaces';
    }
    if (this.page === 'terminal') {
      return 'terminals';
    }
    return this.page;
  }

  /** 宽屏双列：左侧会话列表 + 右侧聊天区；未选会话时右列给选择提示。 */
  @Builder
  private sessionsSplit(): void {
    Row() {
      Column() {
        SessionsPage({
          controller: this.controller,
          worktree: this.activeWorktree,
          embedded: true,
          selectedSessionId: this.activeSessionId,
          onOpenSession: (sessionId: string, title: string, agent: string): void => {
            this.activeSessionId = sessionId;
            this.activeSessionTitle = title;
            this.activeSessionAgent = agent;
            this.page = 'sessions';
            this.rememberSession(sessionId, title, agent);
          }
        })
      }
      .width(MASTER_COLUMN_WIDTH)
      .height('100%')
      .border({ width: { right: 1 }, color: MobileColor.separator })

      Column() {
        if (this.activeSessionId.length > 0) {
          ChatPage({
            controller: this.controller,
            sessionId: this.activeSessionId,
            title: this.activeSessionTitle,
            agent: this.activeSessionAgent,
            embedded: true,
            onBack: (): void => {
              this.page = 'sessions';
            }
          })
        } else {
          Text('在左侧选择会话开始对话')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textMuted)
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: MobileSpacing.xl })
        }
      }
      .layoutWeight(1)
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private pageContent(): void {
    if (this.page === 'terminal') {
      TerminalPage({
        controller: this.controller,
        terminalHandle: this.activeHandle,
        onBack: (): void => {
          this.page = 'terminals';
        }
      })
    } else if (this.page === 'workspaces') {
      WorkspacesPage({
        controller: this.controller,
        endpoint: this.pairedHost !== null ? this.pairedHost.endpoint : '',
        connectionState: this.connectionState,
        onOpenSessions: (worktree: string): void => {
          this.activeWorktree = worktree;
          this.activeSessionId = '';
          this.page = 'sessions';
        },
        onOpenFiles: (worktree: string): void => {
          this.activeWorktree = worktree;
          this.page = 'files';
        },
        onOpenTerminals: (worktree: string): void => {
          this.activeWorktree = worktree;
          this.page = 'terminals';
        },
        onOpenDiff: (worktree: string): void => {
          this.activeWorktree = worktree;
          this.page = 'diff';
        }
      })
    } else if (this.page === 'sessions' || this.page === 'chat') {
      if (this.isWide) {
        this.sessionsSplit()
      } else if (this.page === 'sessions') {
        SessionsPage({
          controller: this.controller,
          worktree: this.activeWorktree,
          onOpenSession: (sessionId: string, title: string, agent: string): void => {
            this.activeSessionId = sessionId;
            this.activeSessionTitle = title;
            this.activeSessionAgent = agent;
            this.page = 'chat';
            this.rememberSession(sessionId, title, agent);
          },
          onBack: (): void => {
            this.page = 'workspaces';
          }
        })
      } else {
        ChatPage({
          controller: this.controller,
          sessionId: this.activeSessionId,
          title: this.activeSessionTitle,
          agent: this.activeSessionAgent,
          onBack: (): void => {
            this.page = 'sessions';
          }
        })
      }
    } else if (this.page === 'terminals') {
      TerminalsPage({
        controller: this.controller,
        worktree: this.activeWorktree,
        onOpenTerminal: (handle: string): void => {
          this.activeHandle = handle;
          this.page = 'terminal';
        },
        onBack: (): void => {
          this.page = 'workspaces';
        }
      })
    } else if (this.page === 'diff') {
      DiffPage({
        controller: this.controller,
        initialWorktree: this.activeWorktree,
        onBack: (): void => {
          this.page = 'workspaces';
        }
      })
    } else if (this.page === 'files') {
      FilesPage({
        controller: this.controller,
        worktree: this.activeWorktree,
        onBack: (): void => {
          this.page = 'workspaces';
        }
      })
    } else if (this.page === 'tasks') {
      TasksPage({
        controller: this.controller
      })
    } else if (this.page === 'automations') {
      AutomationsPage({
        controller: this.controller,
        onBack: (): void => {
          this.page = 'settings';
        }
      })
    } else {
      SettingsPage({
        host: this.pairedHost,
        connectionLabel: this.connectionLabel(),
        connectionState: this.connectionState,
        notificationsEnabled: this.notificationsEnabled,
        errorText: this.connectionError,
        onReconnect: (): void => {
          this.handleReconnect();
        },
        onRequestNotifications: (): void => {
          this.requestNotifications();
        },
        onUnpair: (): void => {
          this.handleUnpair();
        },
        onOpenAutomations: (): void => {
          this.page = 'automations';
        }
      })
    }
  }

  build() {
    Column() {
      if (this.page === 'pairing') {
        PairingPage({
          onPaired: (host: PairedHost): void => {
            this.handlePaired(host);
          }
        })
      } else if (this.isWide) {
        Row() {
          if (this.page !== 'terminal') {
            SideNav({
              current: this.navKey(),
              onSelect: (key: string): void => {
                this.handleTab(key);
              }
            })
          }
          Column() {
            this.pageContent()
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .height('100%')
      } else if (this.page === 'terminal') {
        TerminalPage({
          controller: this.controller,
          terminalHandle: this.activeHandle,
          onBack: (): void => {
            this.page = 'terminals';
          }
        })
      } else {
        Column() {
          this.pageContent()
        }
        .width('100%')
        .layoutWeight(1)

        if (!this.keyboardOpen) {
          BottomNav({
            current: this.page,
            onSelect: (key: string): void => {
              this.handleTab(key);
            }
          })
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
  }
}
