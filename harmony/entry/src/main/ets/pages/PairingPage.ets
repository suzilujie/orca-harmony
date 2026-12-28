/**
 * 配对页（pairing page）：扫码或将配对码粘贴到输入区，解析出主机地址、设备令牌与主机公钥后交给上层保存并建连。
 * 支持 orca://pair?code=... 链接、完整配对码与纯 Base64URL 码；解析失败在输入卡片内按主机端同款原因提示。
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { parsePairingCodeDetailed } from '../common/pairing/pairing-code';
import { hostFromPairingOffer } from '../common/session/offer-adapter';
import { PairedHost } from '../common/store/pairing-store';
import { TechTheme } from '../common/ui/tech-theme';

@Component
export struct PairingPage {
  onPaired: (host: PairedHost) => void = (_host: PairedHost): void => {};
  @State private codeText: string = '';
  @State private message: string = '';

  private submitCode(text: string): void {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      this.message = '请粘贴配对码（orca://pair?code=... 或纯 Base64URL）';
      return;
    }
    const parsed = parsePairingCodeDetailed(trimmed);
    if (!parsed.ok || parsed.offer === undefined) {
      const reason = parsed.reason !== undefined ? parsed.reason : 'invalid-input';
      this.message = '配对码无效：' + reason;
      return;
    }
    const outcome = hostFromPairingOffer(parsed.offer);
    if (outcome.host === null) {
      this.message = outcome.error !== null ? outcome.error : '配对码无法使用';
      return;
    }
    this.message = '';
    this.onPaired(outcome.host);
  }

  private scanAndConnect(): void {
    const context = getContext(this) as common.UIAbilityContext;
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true
    };
    scanBarcode.startScanForResult(context, options).then((result: scanBarcode.ScanResult): void => {
      this.codeText = result.originalValue;
      this.submitCode(result.originalValue);
    }, (error: BusinessError): void => {
      this.message = '扫码失败：' + error.message;
    });
  }

  build() {
    Column() {
      Stack() {
        Row()
          .width(116)
          .height(116)
          .borderRadius(58)
          .border({ width: 1, color: TechTheme.borderBlue, style: BorderStyle.Dashed })
        Row() {
          Text('O')
            .fontSize(32)
            .fontWeight(FontWeight.Bold)
            .fontFamily('monospace')
            .fontColor('#ffffff')
        }
        .width(72)
        .height(72)
        .borderRadius(22)
        .justifyContent(FlexAlign.Center)
        .linearGradient({ angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] })
        .shadow({ radius: 26, color: TechTheme.shadowBrand, offsetX: 0, offsetY: 10 })
      }
      .margin({ top: 34, bottom: 10 })

      Text('连接桌面 Orca')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(TechTheme.text)
      Text('扫码最快，也可以把配对码粘贴到下面')
        .fontSize(13)
        .fontColor(TechTheme.muted)
        .margin({ top: 6 })

      Text('扫码连接')
        .width('100%')
        .height(50)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor('#ffffff')
        .textAlign(TextAlign.Center)
        .borderRadius(16)
        .linearGradient({ angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] })
        .shadow({ radius: 18, color: TechTheme.shadowBrand, offsetX: 0, offsetY: 6 })
        .margin({ top: 22 })
        .onClick((): void => {
          this.scanAndConnect();
        })

      Row() {
        Row().height(1).backgroundColor(TechTheme.border).layoutWeight(1)
        Text('或粘贴配对码')
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(TechTheme.dim)
          .margin({ left: 10, right: 10 })
        Row().height(1).backgroundColor(TechTheme.border).layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 12, bottom: 12 })

      Column() {
        Text('PAIRING CODE')
          .fontSize(10)
          .fontFamily('monospace')
          .letterSpacing(2)
          .fontColor(TechTheme.accent)
          .width('100%')
        TextArea({ placeholder: '粘贴配对码或 orca://pair 链接', text: this.codeText })
          .height(92)
          .fontSize(12)
          .fontFamily('monospace')
          .fontColor(TechTheme.text)
          .placeholderColor(TechTheme.dim)
          .backgroundColor(TechTheme.surface)
          .caretColor(TechTheme.accent)
          .padding(0)
          .margin({ top: 6 })
          .onChange((value: string): void => {
            this.codeText = value;
          })
        if (this.message.length > 0) {
          Text('✗ ' + this.message)
            .fontSize(11)
            .fontColor(TechTheme.dangerText)
            .width('100%')
            .padding({ left: 9, right: 9, top: 6, bottom: 6 })
            .backgroundColor(TechTheme.dangerSoft)
            .borderRadius(10)
            .border({ width: 1, color: TechTheme.dangerLine })
            .margin({ top: 8 })
        }
      }
      .width('100%')
      .padding({ left: 13, right: 13, top: 12, bottom: 12 })
      .backgroundColor(TechTheme.surface)
      .borderRadius(18)
      .border({ width: 1, color: TechTheme.border })
      .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
      .alignItems(HorizontalAlign.Start)

      Text('解析并连接')
        .width('100%')
        .height(46)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(TechTheme.text)
        .textAlign(TextAlign.Center)
        .backgroundColor(TechTheme.surface)
        .borderRadius(16)
        .border({ width: 1, color: TechTheme.border })
        .margin({ top: 10 })
        .onClick((): void => {
          this.submitCode(this.codeText);
        })

      Text('E2EE · 配对信息仅保存在本机')
        .fontSize(11)
        .fontFamily('monospace')
        .fontColor(TechTheme.muted)
        .margin({ top: 10 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 22, right: 22 })
    .backgroundColor(TechTheme.bg)
  }
}
