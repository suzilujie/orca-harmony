/**
 * 首页（Index）：根导航与配对/会话生命周期。
 * 启动读取已配对主机，有则直接建连并进工作区；否则进配对页。建连后接上通知订阅与本地通知，
 * 配对信息存 preferences，撤销配对时清除并回到配对页。
 */

import { common } from '@kit.AbilityKit';
import { SessionController } from '../common/session/session-controller';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { PairedHost, PairingStore } from '../common/store/pairing-store';
import { PreferencesBackend } from '../common/store/preferences-backend';
import { LocalNotifier } from '../common/notify/local-notifier';
import { NotificationFeed } from '../common/notify/notification-feed';
import { MobileColor, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { MASTER_COLUMN_WIDTH, WideLayoutWatcher } from '../common/ui/breakpoints';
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
import { FilesPage } from './FilesPage';

type AppPage = 'pairing' | 'workspaces' | 'sessions' | 'chat' | 'terminals' | 'terminal' | 'diff' | 'files' | 'settings' | 'automations';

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
  private store: PairingStore | null = null;
  private controller: SessionController | null = null;
  private readonly notifier: LocalNotifier = new LocalNotifier();
  private readonly wideWatcher: WideLayoutWatcher = new WideLayoutWatcher();
  private feed: NotificationFeed | null = null;

  aboutToAppear(): void {
    try {
      this.wideWatcher.start(this.getUIContext());
    } catch (error) {
      this.wideWatcher.stop();
    }
    let store: PairingStore | null = null;
    try {
      const context = getContext(this) as common.Context;
      store = new PairingStore(new PreferencesBackend(context));
    } catch (error) {
      store = null;
    }
    this.store = store;
    const host = store !== null ? store.load() : null;
    if (host !== null) {
      this.startSession(host);
    } else {
      this.page = 'pairing';
    }
  }

  aboutToDisappear(): void {
    this.wideWatcher.stop();
    this.stopSession();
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
      },
      onDisconnected: (error: Error): void => {
        this.connectionError = error.message;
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
    const store = this.store;
    if (store !== null) {
      store.save(host);
    }
    this.startSession(host);
    this.requestNotifications();
  }

  private handleUnpair(): void {
    this.stopSession();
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

        BottomNav({
          current: this.page,
          onSelect: (key: string): void => {
            this.handleTab(key);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
  }
}
