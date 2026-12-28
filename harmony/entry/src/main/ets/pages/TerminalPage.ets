/**
 * 终端页（terminal page）：经会话控制器订阅指定终端流，把事件喂给视图模型与输出流控，
 * 并用深色终端画布里的 TerminalView 渲染；输入经 terminal.send 发回主机。断线重连后由订阅管理器自动重新订阅。
 * 顶栏沿用子页统一设计稿：中性返回 + 标题/「句柄后 8 位 · 状态」副标 + 右侧红色文字「关闭」；
 * 未就绪态居中显示 LoadingProgress 与「正在订阅终端…」，终端画布保持固定深色。
 */

import { SessionController } from '../common/session/session-controller';
import { TerminalAckOutputRequest } from '../common/session/rpc-params';
import { TerminalOutputAck } from '../common/terminal/terminal-output-ack';
import { TerminalSendClient } from '../common/terminal/terminal-send-client';
import { TerminalStreamBinding } from '../common/terminal/terminal-binding';
import { TerminalViewModel } from '../common/terminal/terminal-view-model';
import { TerminalSubscriptionCallbacks } from '../common/terminal/terminal-subscription-manager';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { tailId } from '../common/workspace/display-names';
import { DetailBar } from '../components/DetailBar';
import { TerminalView } from '../components/TerminalView';

/** 终端画布固定深色底，画布内文字不随系统深浅色切换，故取固定浅灰 */
const TERMINAL_CANVAS_MUTED_TEXT = '#94a3b8';

interface TerminalCloseParams {
  terminal: string;
}

class TerminalPageCallbacks implements TerminalSubscriptionCallbacks {
  private readonly page: TerminalPage;

  constructor(page: TerminalPage) {
    this.page = page;
  }

  onEvent(event: Object): void {
    this.page.handleStreamEvent(event);
  }

  onError(error: Error): void {
    this.page.handleStreamError(error);
  }

  onClosed(): void {
    this.page.handleStreamClosed();
  }
}

@Component
export struct TerminalPage {
  controller: SessionController | null = null;
  terminalHandle: string = '';
  onBack: () => void = () => {};
  private viewModel: TerminalViewModel = new TerminalViewModel();
  private ack: TerminalOutputAck | null = null;
  private sendClient: TerminalSendClient | null = null;
  private binding: TerminalStreamBinding | null = null;
  @State private status: string = '正在订阅…';
  @State private ready: boolean = false;

  aboutToAppear(): void {
    const controller = this.controller;
    if (controller === null) {
      this.status = '未连接';
      return;
    }
    const ack = new TerminalOutputAck({
      send: (streamToken: string, units: number): Promise<void> => {
        const params: TerminalAckOutputRequest = { streamToken: streamToken, units: units };
        return controller.rpc.request('terminal.ackOutput', params).then(
          (_result: Object | null): void => {}
        );
      }
    });
    this.ack = ack;
    this.binding = new TerminalStreamBinding(this.viewModel, ack);
    this.sendClient = new TerminalSendClient({
      rpc: controller.rpc,
      terminal: this.terminalHandle,
      clientId: 'harmony'
    });
    this.status = '正在订阅 ' + this.terminalHandle;
    controller.terms.subscribe(this.terminalHandle, new TerminalPageCallbacks(this));
  }

  aboutToDisappear(): void {
    const controller = this.controller;
    if (controller !== null) {
      controller.terms.unsubscribe(this.terminalHandle);
    }
    const ack = this.ack;
    if (ack !== null) {
      ack.dispose();
    }
    const sendClient = this.sendClient;
    if (sendClient !== null) {
      sendClient.dispose();
    }
  }

  handleStreamEvent(event: Object): void {
    const binding = this.binding;
    if (binding !== null) {
      binding.handleEvent(event);
    }
    if (event === null || typeof event !== 'object' || Array.isArray(event)) {
      return;
    }
    const map = event as Record<string, Object | null>;
    const type = map['type'];
    if (type === 'subscribed') {
      this.ready = true;
      this.status = '已订阅 ' + this.terminalHandle;
    } else if (type === 'end') {
      this.status = '终端流已结束';
    }
  }

  handleStreamError(error: Error): void {
    this.status = '终端流错误：' + error.message;
  }

  handleStreamClosed(): void {
    const controller = this.controller;
    if (controller !== null && controller.state() === 'connected') {
      this.status = '终端流已结束';
      return;
    }
    this.status = '连接断开，重连后将重新订阅';
  }

  /** 副标里的状态短词（不再单独画状态胶囊，详细错误留在未就绪画布中）。 */
  private statusShort(): string {
    if (this.status === '终端流已结束') {
      return '流已结束';
    }
    if (this.status === '未连接') {
      return '未连接';
    }
    if (this.status.indexOf('关闭') >= 0) {
      return '正在关闭';
    }
    if (this.status.indexOf('断开') >= 0) {
      return '重连中';
    }
    if (this.status.indexOf('错误') >= 0) {
      return '流错误';
    }
    if (this.ready) {
      return '在线';
    }
    return '订阅中';
  }

  private isSubscribing(): boolean {
    return this.status.indexOf('正在订阅') === 0;
  }

  private headerSubtitle(): string {
    const short = tailId(this.terminalHandle);
    return short.length > 0 ? short + ' · ' + this.statusShort() : this.statusShort();
  }

  private closeTerminal(): void {
    const controller = this.controller;
    if (controller === null) {
      this.onBack();
      return;
    }
    const params: TerminalCloseParams = { terminal: this.terminalHandle };
    this.status = '正在关闭终端…';
    controller.rpc.request('terminal.close', params).then((_result: Object | null): void => {
      this.onBack();
    }, (error: Object): void => {
      this.status = '关闭终端失败：' + (error as Error).message;
    });
  }

  build() {
    Column() {
      DetailBar({
        title: '终端',
        subtitle: this.headerSubtitle(),
        showBack: true,
        onBack: (): void => {
          this.onBack();
        },
        dangerText: '关闭',
        onDanger: (): void => {
          this.closeTerminal();
        }
      })

      Column() {
        Column() {
          if (this.ready) {
            TerminalView({ viewModel: this.viewModel, sendClient: this.sendClient })
          } else if (this.isSubscribing()) {
            Column() {
              LoadingProgress()
                .width(28)
                .height(28)
                .color(MobileColor.brandRed)
              Text('正在订阅终端…')
                .fontSize(MobileType.footnote)
                .fontColor(MobileColor.textSecondary)
                .margin({ top: MobileSpacing.sm })
            }
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            Text(this.status)
              .fontSize(MobileType.footnote)
              .fontColor(MobileColor.textSecondary)
              .textAlign(TextAlign.Center)
              .padding(MobileSpacing.md)
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(this.ready ? FlexAlign.Start : FlexAlign.Center)
        .alignItems(this.ready ? HorizontalAlign.Start : HorizontalAlign.Center)
        .borderRadius(MobileRadii.surface)
        .clip(true)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md, bottom: MobileSpacing.md })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
