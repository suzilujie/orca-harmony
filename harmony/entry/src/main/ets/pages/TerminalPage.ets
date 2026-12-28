/**
 * 终端页（terminal page）：经会话控制器订阅指定终端流，把事件喂给视图模型与输出流控，
 * 并用深色窗口卡里的 TerminalView 渲染；输入经 terminal.send 发回主机。断线重连后由订阅管理器自动重新订阅。
 */

import { SessionController } from '../common/session/session-controller';
import { TerminalAckOutputRequest } from '../common/session/rpc-params';
import { TerminalOutputAck } from '../common/terminal/terminal-output-ack';
import { TerminalSendClient } from '../common/terminal/terminal-send-client';
import { TerminalStreamBinding } from '../common/terminal/terminal-binding';
import { TerminalViewModel } from '../common/terminal/terminal-view-model';
import { TerminalSubscriptionCallbacks } from '../common/terminal/terminal-subscription-manager';
import { TechTheme } from '../common/ui/tech-theme';
import { TerminalView } from '../components/TerminalView';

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

  private pillLabel(): string {
    if (this.status === '终端流已结束') {
      return 'STREAM ENDED';
    }
    if (this.status.indexOf('断开') >= 0 || this.status.indexOf('错误') >= 0) {
      return 'RETRY';
    }
    if (this.ready) {
      return 'LIVE · E2EE';
    }
    return 'SUBSCRIBING';
  }

  private pillColor(): string {
    if (this.status === '终端流已结束') {
      return TechTheme.warnText;
    }
    if (this.status.indexOf('断开') >= 0 || this.status.indexOf('错误') >= 0) {
      return TechTheme.dangerText;
    }
    if (this.ready) {
      return TechTheme.okText;
    }
    return TechTheme.accent;
  }

  private pillBg(): string {
    if (this.status === '终端流已结束') {
      return TechTheme.warnSoft;
    }
    if (this.status.indexOf('断开') >= 0 || this.status.indexOf('错误') >= 0) {
      return TechTheme.dangerSoft;
    }
    if (this.ready) {
      return TechTheme.okSoft;
    }
    return TechTheme.accentSoft;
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
          Text(this.terminalHandle + ' · ' + this.status)
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 10 })
        .layoutWeight(1)
        Text(this.pillLabel())
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(this.pillColor())
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor(this.pillBg())
          .margin({ left: 6 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      Column() {
        Column() {
          if (this.ready) {
            TerminalView({ viewModel: this.viewModel, sendClient: this.sendClient })
          } else {
            Text(this.status)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(TechTheme.inkMuted)
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(this.ready ? FlexAlign.Start : FlexAlign.Center)
        .borderRadius(18)
        .clip(true)
        .backgroundColor(TechTheme.ink)
        .border({ width: 1, color: TechTheme.inkLine })
        .shadow({ radius: 22, color: TechTheme.shadowInk, offsetX: 0, offsetY: 10 })
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, bottom: 14 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(TechTheme.bg)
    .alignItems(HorizontalAlign.Start)
  }
}
