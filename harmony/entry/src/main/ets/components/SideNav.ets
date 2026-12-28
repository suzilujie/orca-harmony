/**
 * 宽屏侧边导航栏（wide side navigation rail）：宽屏布局下替代底部标签栏，
 * 竖向排列「工作区 / 终端 / 改动 / 任务 / 设置」，当前项用中国红与红浅底标识。
 */

import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { NAV_ITEMS, NavItem } from './BottomNav';

const SIDE_NAV_WIDTH = 88;

@Component
export struct SideNav {
  @Prop current: string = 'workspaces';
  onSelect: (key: string) => void = (_key: string): void => {};

  build() {
    Column() {
      ForEach(NAV_ITEMS, (item: NavItem) => {
        Column() {
          SymbolGlyph(item.symbol)
            .fontSize(20)
            .fontColor([this.current === item.key ? MobileColor.brandRed : MobileColor.textMuted])
          Text(item.label)
            .fontSize(MobileType.tabLabel)
            .fontWeight(this.current === item.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.current === item.key ? MobileColor.brandRed : MobileColor.textMuted)
            .margin({ top: MobileSpacing.xxs })
        }
        .width('100%')
        .padding({ top: MobileSpacing.sm, bottom: MobileSpacing.sm })
        .borderRadius(MobileRadii.control)
        .backgroundColor(this.current === item.key ? MobileColor.brandRedTint : MobileColor.sheetGroup)
        .onClick((): void => {
          this.onSelect(item.key);
        })
      }, (item: NavItem) => item.key)
    }
    .width(SIDE_NAV_WIDTH)
    .height('100%')
    .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm, top: MobileSpacing.lg })
    .backgroundColor(MobileColor.sheetGroup)
    .border({ width: { right: 1 }, color: MobileColor.separator })
    .alignItems(HorizontalAlign.Center)
  }
}
