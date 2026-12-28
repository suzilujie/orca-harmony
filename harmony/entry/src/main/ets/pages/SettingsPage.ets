/**
 * 设置页（settings page）：顶部 HUD 展示连接状态与加密标识，下方分组展示主机信息、连接与通知操作、撤销配对。
 */

import { PairedHost } from '../common/store/pairing-store';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { TechTheme } from '../common/ui/tech-theme';

@Component
export struct SettingsPage {
  host: PairedHost | null = null;
  @Prop connectionLabel: string = '';
  @Prop connectionState: DirectConnectionState = 'idle';
  @Prop notificationsEnabled: boolean = false;
  @Prop errorText: string = '';
  onReconnect: () => void = () => {};
  onRequestNotifications: () => void = () => {};
  onUnpair: () => void = () => {};

  private maskToken(token: string): string {
    if (token.length <= 8) {
      return '••••';
    }
    return token.substring(0, 4) + '…' + token.substring(token.length - 4);
  }

  private stateTitle(): string {
    if (this.connectionState === 'connected') {
      return '已连接';
    }
    if (this.connectionState === 'waiting') {
      return '等待重连';
    }
    if (this.connectionState === 'connecting') {
      return '正在连接';
    }
    if (this.connectionState === 'stopped') {
      return '已停止';
    }
    return '未连接';
  }

  private stateBadge(): string {
    if (this.connectionState === 'connected') {
      return 'LIVE';
    }
    if (this.connectionState === 'waiting') {
      return 'RETRYING';
    }
    if (this.connectionState === 'connecting') {
      return 'LINKING';
    }
    return 'OFFLINE';
  }

  private stateDot(): string {
    if (this.connectionState === 'connected') {
      return TechTheme.ok;
    }
    if (this.connectionState === 'waiting') {
      return TechTheme.warn;
    }
    if (this.connectionState === 'connecting') {
      return TechTheme.accent;
    }
    return TechTheme.dim;
  }

  build() {
    Scroll() {
      Column() {
        Column() {
          Row() {
            Text('ORCA // LINK')
              .fontSize(10)
              .fontFamily('monospace')
              .letterSpacing(2)
              .fontColor(TechTheme.cyanSoft)
            Blank()
            Row() {
              Row()
                .width(8)
                .height(8)
                .borderRadius(4)
                .backgroundColor(this.stateDot())
              Text(this.stateBadge())
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(TechTheme.inkText)
                .margin({ left: 5 })
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(999)
            .backgroundColor(TechTheme.inkCyan)
            .border({ width: 1, color: TechTheme.inkLine })
          }
          .width('100%')

          Row() {
            Column() {
              Text(this.stateTitle())
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor('#ffffff')
              Text(this.host !== null ? this.host.endpoint : '未配对主机')
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(TechTheme.inkMuted)
                .margin({ top: 3 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column() {
              Text('E2EE v2')
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(TechTheme.inkMuted)
              Text(this.connectionState === 'connected' ? '已认证' : '未认证')
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(this.connectionState === 'connected' ? TechTheme.inkAddText : TechTheme.inkMuted)
                .margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.End)
          }
          .width('100%')
          .margin({ top: 8 })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 13 })
        .borderRadius(20)
        .linearGradient({
          angle: 135,
          colors: [[TechTheme.ink, 0], [TechTheme.inkMid, 0.62], [TechTheme.inkCyan, 1]]
        })
        .shadow({ radius: 22, color: TechTheme.shadowInk, offsetX: 0, offsetY: 8 })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(11)
            .fontColor(TechTheme.warnText)
            .width('100%')
            .margin({ top: 8 })
        }

        Text('HOST')
          .fontSize(10)
          .fontFamily('monospace')
          .letterSpacing(1)
          .fontColor(TechTheme.muted)
          .width('100%')
          .margin({ top: 14, bottom: 6, left: 4 })

        if (this.host !== null) {
          Column() {
            Row() {
              Text('地址')
                .fontSize(12)
                .fontColor(TechTheme.muted)
                .layoutWeight(1)
              Text(this.host.endpoint)
                .fontSize(12)
                .fontFamily('monospace')
                .fontColor(TechTheme.text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .padding({ left: 13, right: 13, top: 11, bottom: 11 })
            .border({ width: { bottom: 1 }, color: TechTheme.lineSoft })

            Row() {
              Text('设备令牌')
                .fontSize(12)
                .fontColor(TechTheme.muted)
                .layoutWeight(1)
              Text(this.maskToken(this.host.deviceToken))
                .fontSize(12)
                .fontFamily('monospace')
                .fontColor(TechTheme.text)
            }
            .width('100%')
            .padding({ left: 13, right: 13, top: 11, bottom: 11 })
            .border({ width: { bottom: 1 }, color: TechTheme.lineSoft })

            Row() {
              Text('主机公钥')
                .fontSize(12)
                .fontColor(TechTheme.muted)
                .layoutWeight(1)
              Text(this.host.hostPublicKeyB64)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(TechTheme.text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '64%' })
            }
            .width('100%')
            .padding({ left: 13, right: 13, top: 11, bottom: 11 })
          }
          .width('100%')
          .backgroundColor(TechTheme.surface)
          .borderRadius(16)
          .border({ width: 1, color: TechTheme.border })
          .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
        } else {
          Text('尚未配对主机')
            .fontSize(12)
            .fontColor(TechTheme.muted)
            .width('100%')
            .padding(13)
            .backgroundColor(TechTheme.surface)
            .borderRadius(16)
            .border({ width: 1, color: TechTheme.border })
        }

        Text('LINK')
          .fontSize(10)
          .fontFamily('monospace')
          .letterSpacing(1)
          .fontColor(TechTheme.muted)
          .width('100%')
          .margin({ top: 14, bottom: 6, left: 4 })

        Column() {
          Row() {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.stateDot())
              .margin({ right: 8 })
            Text(this.stateTitle())
              .fontSize(13)
              .fontColor(TechTheme.text)
              .layoutWeight(1)
            Text(this.connectionLabel)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(TechTheme.muted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '55%' })
          }
          .width('100%')
          .padding({ left: 13, right: 13, top: 11, bottom: 11 })
          .border({ width: { bottom: 1 }, color: TechTheme.lineSoft })

          Row() {
            Text('重新连接')
              .fontSize(13)
              .fontColor(TechTheme.text)
              .layoutWeight(1)
            Text('重连')
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(TechTheme.accent)
          }
          .width('100%')
          .padding({ left: 13, right: 13, top: 11, bottom: 11 })
          .border({ width: { bottom: 1 }, color: TechTheme.lineSoft })
          .onClick((): void => {
            this.onReconnect();
          })

          Row() {
            Text('通知')
              .fontSize(13)
              .fontColor(TechTheme.text)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.notificationsEnabled })
              .selectedColor(TechTheme.accent)
              .onChange((isOn: boolean): void => {
                if (isOn && !this.notificationsEnabled) {
                  this.onRequestNotifications();
                }
              })
          }
          .width('100%')
          .padding({ left: 13, right: 13, top: 7, bottom: 7 })
        }
        .width('100%')
        .backgroundColor(TechTheme.surface)
        .borderRadius(16)
        .border({ width: 1, color: TechTheme.border })
        .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })

        Row() {
          Text('撤销配对')
            .fontSize(13)
            .fontColor(TechTheme.dangerText)
            .layoutWeight(1)
          Text('›')
            .fontSize(16)
            .fontColor(TechTheme.dangerText)
        }
        .width('100%')
        .padding({ left: 13, right: 13, top: 12, bottom: 12 })
        .backgroundColor(TechTheme.surface)
        .borderRadius(16)
        .border({ width: 1, color: TechTheme.border })
        .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
        .margin({ top: 14 })
        .onClick((): void => {
          this.onUnpair();
        })

        Text('orca-harmony 1.4.214 · 本地加密存储')
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(TechTheme.dim)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 14 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(TechTheme.bg)
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
  }
}
