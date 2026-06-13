/**
 * EmptyState —— 统一的空状态占位（纯绘制，不使用 emoji）。
 * 一个抽象「列表/文档」字形 + 标题 + 副标题，全应用一致。
 */
@ComponentV2
export struct EmptyState {
  @Param title: string = '';
  @Param subtitle: string = '';

  build() {
    Column({ space: 14 }) {
      // 绘制字形：圆角方块内三条不等宽短杠（抽象「内容」符号）
      Column({ space: 5 }) {
        Row().width(28).height(4).borderRadius(2).backgroundColor($r('app.color.text_tertiary'))
        Row().width(20).height(4).borderRadius(2).backgroundColor($r('app.color.text_tertiary'))
        Row().width(25).height(4).borderRadius(2).backgroundColor($r('app.color.text_tertiary'))
      }
      .width(66).height(66).borderRadius(20)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.card_hover'))
      .border({ width: 1, color: $r('app.color.divider') })
      .opacity(0.85)

      Text(this.title)
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
      Text(this.subtitle)
        .fontSize(12).fontColor($r('app.color.text_tertiary'))
    }
    .justifyContent(FlexAlign.Center)
  }
}
