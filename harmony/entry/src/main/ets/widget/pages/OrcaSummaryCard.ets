/**
 * Orca 概览服务卡片（service card）：展示主机连接状态与工作区概览，
 * 点卡片用 postCardAction 路由回 EntryAbility；数据由 formBindingData 的 summary 字段驱动。
 */

const cardStorage = new LocalStorage();

@Entry(cardStorage)
@Component
struct OrcaSummaryCard {
  @LocalStorageProp('summary') summary: string = '未连接主机';

  build() {
    Column() {
      Row() {
        Text('Orca')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor('#E6EDF3')
          .layoutWeight(1)
        Text('控制台')
          .fontSize(12)
          .fontColor('#94A3B8')
      }
      .width('100%')

      Text(this.summary)
        .fontSize(14)
        .fontColor('#C9D1D9')
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 8 })

      Text('点开回到应用')
        .fontSize(12)
        .fontColor('#6495ED')
        .width('100%')
        .margin({ top: 10 })
    }
    .width('100%')
    .height('100%')
    .padding(16)
    .backgroundColor('#0F172A')
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {}
      });
    })
  }
}
