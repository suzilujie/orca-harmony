/**
 * 底部导航（bottom nav）：工作区 / 终端 / 改动 / 设置 四个一级入口。
 * 白色悬浮胶囊里排四个标签，当前项用蓝青渐变胶囊高亮；终端页与配对页不显示。
 */

import { TechTheme } from '../common/ui/tech-theme';

interface NavItem {
  key: string;
  label: string;
  icon: string;
}

const NAV_ITEMS: NavItem[] = [
  { key: 'workspaces', label: '工作区', icon: '▦' },
  { key: 'terminals', label: '终端', icon: '▸' },
  { key: 'diff', label: '改动', icon: '±' },
  { key: 'settings', label: '设置', icon: '⋯' }
];

@Component
export struct BottomNav {
  @Prop current: string = 'workspaces';
  onSelect: (key: string) => void = (_key: string): void => {};

  build() {
    Column() {
      Row() {
        ForEach(NAV_ITEMS, (item: NavItem) => {
          Column() {
            Text(item.icon)
              .fontSize(15)
              .fontColor(this.current === item.key ? '#ffffff' : TechTheme.muted)
            Text(item.label)
              .fontSize(10)
              .margin({ top: 2 })
              .fontWeight(this.current === item.key ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.current === item.key ? '#ffffff' : TechTheme.muted)
          }
          .layoutWeight(1)
          .padding({ top: 6, bottom: 6 })
          .borderRadius(16)
          .linearGradient(this.current === item.key
            ? { angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] }
            : { angle: 135, colors: [[TechTheme.surface, 0], [TechTheme.surface, 1]] })
          .onClick((): void => {
            this.onSelect(item.key);
          })
        }, (item: NavItem) => item.key)
      }
      .width('100%')
      .padding(6)
      .backgroundColor(TechTheme.surface)
      .borderRadius(24)
      .border({ width: 1, color: TechTheme.border })
      .shadow({ radius: 22, color: TechTheme.shadowFloat, offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 14 })
  }
}
