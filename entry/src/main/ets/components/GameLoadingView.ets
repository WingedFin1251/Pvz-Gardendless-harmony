/** 注入脚本就绪之前的纯黑加载态，通常只显示一两帧。 */
@Component
export struct GameLoadingView {
  build() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(48)
        .height(48)
        .color($r('app.color.loading_spinner'))
      Text('正在准备…')
        .fontSize(14)
        .fontColor($r('app.color.loading_text'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Color.Black)
  }
}
