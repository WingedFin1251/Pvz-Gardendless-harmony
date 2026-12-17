/**
 * 网页弹框层（alert / confirm / prompt）：ArkWeb 无默认弹框，这里自绘一个模态卡片。
 * 必须用 HitTestMode.Default：自身命中即阻塞兄弟节点，但不阻塞子组件里的按钮输入。
 * 若用 HitTestMode.Block，官方语义是“阻塞子组件的触摸测试”，按钮点不动会让 JsResult 永不回调。
 */
@Component
export struct JsDialogOverlay {
  @Prop kind: string = 'alert';
  @Prop message: string = '';
  @Prop input: string = '';
  onInputChange: (value: string) => void = () => { };
  onCancel: () => void = () => { };
  onConfirm: () => void = () => { };

  build() {
    Column() {
      Column({ space: 12 }) {
        Text(this.message)
          .fontSize(15)
          .fontColor(Color.White)
          .width('100%')
          .maxLines(6)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.kind === 'prompt') {
          TextInput({ text: this.input })
            .fontSize(14)
            .width('100%')
            .defaultFocus(true)
            .onChange((value: string) => {
              this.onInputChange(value);
            })
        }
        Row({ space: 10 }) {
          if (this.kind !== 'alert') {
            Button('取消')
              .layoutWeight(1)
              .fontSize(14)
              .backgroundColor($r('app.color.dialog_button_bg'))
              .fontColor(Color.White)
              .onClick(() => {
                this.onCancel();
              })
          }
          Button(this.kind === 'prompt' ? '保存' : '确定')
            .layoutWeight(1)
            .fontSize(14)
            .backgroundColor($r('app.color.dialog_primary_button'))
            .fontColor(Color.White)
            .onClick(() => {
              this.onConfirm();
            })
        }
        .width('100%')
      }
      .width('78%')
      .padding(16)
      .backgroundColor($r('app.color.dialog_card_bg'))
      .borderRadius(12)
      .borderWidth(1)
      .borderColor($r('app.color.dialog_card_border'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.dialog_mask'))
    .hitTestBehavior(HitTestMode.Default)
    .zIndex(10)
  }
}
