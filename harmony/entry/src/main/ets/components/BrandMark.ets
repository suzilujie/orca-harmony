/**
 * 品牌星标（brand mark）：红底白五角星的小方块，作为方案的爱国元素落点之一。
 * 只出现在页头（22）与配对页徽标（44）两处，不做动画与描边。
 */

import { MobileColor } from '../common/ui/mobile-theme';

@Component
export struct BrandMark {
  @Prop markSize: number = 22;

  build() {
    Row() {
      Text('★')
        .fontSize(Math.round(this.markSize * 0.56))
        .fontColor('#FFFFFF')
        .fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center)
        .includeFontPadding(false)
    }
    .width(this.markSize)
    .height(this.markSize)
    .borderRadius(this.markSize >= 36 ? 6 : 4)
    .backgroundColor(MobileColor.brandRed)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }
}
