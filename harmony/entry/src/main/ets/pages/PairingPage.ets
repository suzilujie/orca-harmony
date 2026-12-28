/**
 * 配对页（pairing page）：扫码或将配对码粘贴到输入区，解析出主机地址、设备令牌与主机公钥后交给上层保存并建连。
 * 布局与视觉沿用子页统一设计稿：页头小星标 + 「Orca · Harmony」标识、唯一红色填充主按钮、次级按钮中性描边；
 * 配对错误保留红 tint 左侧红条，中继解析进度改普通中性提示条。
 * 支持 orca://pair?code=... 链接、完整配对码与纯 Base64URL 码；解析失败在输入卡片内按主机端同款原因提示。
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { parsePairingCodeDetailed } from '../common/pairing/pairing-code';
import { hostFromPairingOffer } from '../common/session/offer-adapter';
import { refineRelayEndpointWithDirector } from '../common/session/relay-session';
import { PairedHost } from '../common/store/pairing-store';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { BrandMark } from '../components/BrandMark';
import { NoticeBanner } from '../components/StateViews';

@Component
export struct PairingPage {
  onPaired: (host: PairedHost) => void = (_host: PairedHost): void => {};
  @State private codeText: string = '';
  @State private message: string = '';
  /** 中性进度提示（如「正在解析中继节点…」），不占用红色错误条 */
  @State private info: string = '';

  private submitCode(text: string): void {
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      this.message = '请粘贴配对码（配对链接或纯配对码）';
      return;
    }
    const parsed = parsePairingCodeDetailed(trimmed);
    if (!parsed.ok || parsed.offer === undefined) {
      const reason = parsed.reason !== undefined ? parsed.reason : 'invalid-input';
      this.message = '配对码无效：' + this.reasonLabel(reason);
      return;
    }
    const outcome = hostFromPairingOffer(parsed.offer);
    if (outcome.host === null) {
      this.message = outcome.error !== null ? outcome.error : '配对码无法使用';
      return;
    }
    const host = outcome.host;
    if (host.relay !== undefined && host.relayInvite !== undefined) {
      // 中继配对：先请 director 解析是否有更新节点，失败则回落配对码里的节点。
      this.message = '';
      this.info = '正在解析中继节点…';
      refineRelayEndpointWithDirector(host).then((resolved: PairedHost): void => {
        this.info = '';
        this.onPaired(resolved);
      }, (_error: Object): void => {
        this.info = '';
        this.onPaired(host);
      });
      return;
    }
    this.message = '';
    this.onPaired(host);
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

  /** 把配对码解析失败的原因码翻成中文提示，编排在输入框下方。 */
  private reasonLabel(reason: string): string {
    if (reason === 'empty') {
      return '请先粘贴配对码';
    }
    if (reason === 'extra-text-or-quotes') {
      return '只保留配对码本身，去掉多余文字或引号';
    }
    if (reason === 'whitespace-in-code') {
      return '配对码里有多余空白，请重新复制';
    }
    if (reason === 'incomplete-code') {
      return '配对码不完整，请重新复制';
    }
    if (reason === 'mobile-only') {
      return '这个配对码只能用于移动端';
    }
    if (reason === 'expired-link') {
      return '配对码已过期，请在电脑端重新生成';
    }
    if (reason === 'unsupported-version') {
      return '版本不受支持，请升级应用或电脑端';
    }
    if (reason === 'incompatible-payload') {
      return '配对码内容不兼容，请在电脑端重新生成';
    }
    return '无法识别，请检查是否复制完整';
  }

  build() {
    Column() {
      Column() {
        Row() {
          BrandMark({ markSize: 36 })
          Text('Orca · Harmony')
            .fontSize(MobileType.badge)
            .fontColor(MobileColor.textMuted)
            .margin({ left: MobileSpacing.sm })
        }
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: MobileSpacing.lg })
        Text('连接桌面端')
          .fontSize(MobileType.pageTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(MobileColor.textPrimary)
          .width('100%')
        Text('扫码最快，也可以把配对码粘贴到下面')
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ top: MobileSpacing.xsm })

        Button('扫码连接')
          .width('100%')
          .height(44)
          .fontSize(MobileType.button)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.onAccent)
          .backgroundColor(MobileColor.accentBlue)
          .borderRadius(MobileRadii.control)
          .margin({ top: MobileSpacing.xl })
          .onClick((): void => {
            this.scanAndConnect();
          })

        Row() {
          Row().height(1).backgroundColor(MobileColor.separator).layoutWeight(1)
          Text('或粘贴配对码')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textMuted)
            .margin({ left: MobileSpacing.md, right: MobileSpacing.md })
          Row().height(1).backgroundColor(MobileColor.separator).layoutWeight(1)
        }
        .width('100%')
        .margin({ top: MobileSpacing.lgx, bottom: MobileSpacing.md })

        Text('配对码')
          .fontSize(MobileType.sectionHeader)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ bottom: MobileSpacing.xs })

        TextArea({ placeholder: '粘贴配对码或配对链接', text: this.codeText })
          .width('100%')
          .height(88)
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.textPrimary)
          .placeholderColor(MobileColor.textMuted)
          .backgroundColor(MobileColor.sheetGroup)
          .borderRadius(MobileRadii.control)
          .border({ width: 1, color: MobileColor.inputBorder })
          .caretColor(MobileColor.brandRed)
          .padding(MobileSpacing.md)
          .onChange((value: string): void => {
            this.codeText = value;
          })

        if (this.info.length > 0) {
          NoticeBanner({ text: this.info, tone: 'neutral' })
        }

        if (this.message.length > 0) {
          Column() {
            NoticeBanner({ text: this.message, tone: 'red' })
          }
          .width('100%')
          .margin({ top: MobileSpacing.sm })
        }

        Button('解析并连接')
          .width('100%')
          .height(44)
          .fontSize(MobileType.button)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textPrimary)
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.control)
          .margin({ top: MobileSpacing.md })
          .onClick((): void => {
            this.submitCode(this.codeText);
          })
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: 64 })
      .alignItems(HorizontalAlign.Start)

      Text('配对信息仅保存在本机 · 端到端加密')
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textMuted)
        .margin({ top: MobileSpacing.lg })
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .backgroundColor(MobileColor.bgBase)
  }
}
