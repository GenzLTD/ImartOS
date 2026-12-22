/**
 * Tier A 最小闭环验证页
 *
 * 验证 GatewayConfig + GatewayProfile 全链路：
 *   编译期开关 → Preferences 运行时覆盖 → 端点解析 → UI 回显
 */

import { common } from '@kit.AbilityKit';
import { GatewayConfig } from '../platform-adapter/GatewayConfig';
import { BrokerEndpoint, cloneEndpoint } from '../platform-adapter/GatewayProfile';

@Entry
@Component
struct Index {
  @State modeText: string = '解析中…';
  @State resolvedText: string = '';
  @State overrideText: string = '';
  @State inputText: string = '';
  @State statusText: string = '';
  @State hasOverride: boolean = false;

  private appContext: common.Context | null = null;

  aboutToAppear(): void {
    const host: common.Context | undefined = this.getUIContext().getHostContext();
    this.appContext = host === undefined ? null : host;
    this.refresh();
  }

  private async refresh(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      this.statusText = '获取 Context 失败';
      return;
    }
    try {
      const broker: BrokerEndpoint = await GatewayConfig.resolveBroker(ctx);
      const override: BrokerEndpoint | null = await GatewayConfig.getBrokerOverride(ctx);
      this.modeText = GatewayConfig.isCloudMode() ? '云端形态（编译期固定）' : '本地形态（允许覆盖）';
      this.resolvedText = `${GatewayConfig.formatEndpoint(broker)}   topic: ${broker.topicPrefix}`;
      this.hasOverride = override !== null;
      this.overrideText = override === null ? '未设置，使用兜底默认值' : GatewayConfig.formatStorage(override);
    } catch (error) {
      this.modeText = '解析异常';
      this.statusText = '刷新失败：' + GatewayConfig.errorText(error);
      console.error('[Index] refresh failed: ' + GatewayConfig.errorText(error));
    }
  }

  private async applyOverride(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      this.statusText = '获取 Context 失败';
      return;
    }
    const base: BrokerEndpoint = await GatewayConfig.resolveBroker(ctx);
    const parsed: BrokerEndpoint | null = GatewayConfig.parseUserInput(this.inputText, base);
    if (parsed === null) {
      this.statusText = '格式不合法，请输入 host:port 或 mqtt://host:port';
      return;
    }
    const ok: boolean = await GatewayConfig.setBrokerOverride(ctx, parsed);
    this.statusText = ok ? `已保存：${GatewayConfig.formatEndpoint(parsed)}` : '保存失败，见 hilog';
    await this.refresh();
  }

  private async clearOverride(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      this.statusText = '获取 Context 失败';
      return;
    }
    const ok: boolean = await GatewayConfig.clearBrokerOverride(ctx);
    this.statusText = ok ? '覆盖值已清除' : '清除失败，见 hilog';
    await this.refresh();
  }

  private async fillWithLocal(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      return;
    }
    const local: BrokerEndpoint = cloneEndpoint(await GatewayConfig.resolveBroker(ctx));
    this.inputText = `${local.host}:${local.port}`;
  }

  build() {
    Column({ space: 20 }) {
      Column({ space: 8 }) {
        Text('Gateway 配置')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
        Text('Tier A 最小闭环 · GatewayProfile + GatewayConfig')
          .fontSize(13)
          .fontColor('#8A8A8E')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 16 }) {
        Column({ space: 6 }) {
          Text('运行形态')
            .fontSize(13)
            .fontColor('#8A8A8E')
          Text(this.modeText)
            .fontSize(16)
            .fontColor('#1A1A1A')
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Column({ space: 6 }) {
          Text('当前生效端点')
            .fontSize(13)
            .fontColor('#8A8A8E')
          Text(this.resolvedText)
            .fontSize(16)
            .fontColor('#1A1A1A')
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Column({ space: 6 }) {
          Text('运行时覆盖值')
            .fontSize(13)
            .fontColor('#8A8A8E')
          Text(this.overrideText)
            .fontSize(16)
            .fontColor('#1A1A1A')
            .width('100%')
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      }
      .width('100%')
      .padding(16)
      .borderRadius(12)
      .backgroundColor('#F5F5F7')

      Column({ space: 10 }) {
        TextInput({ text: this.inputText, placeholder: 'host:port 或 mqtt://host:port' })
          .onChange((value: string) => {
            this.inputText = value;
          })
          .height(44)
          .fontSize(15)

        Row({ space: 10 }) {
          Button('保存覆盖值')
            .layoutWeight(1)
            .height(42)
            .onClick(() => {
              this.applyOverride();
            })
          Button('清除覆盖值')
            .layoutWeight(1)
            .height(42)
            .backgroundColor(this.hasOverride ? '#FF3B30' : '#C7C7CC')
            .enabled(this.hasOverride)
            .onClick(() => {
              this.clearOverride();
            })
        }
        .width('100%')

        Button('填入当前端点')
          .width('100%')
          .height(38)
          .backgroundColor('#E5E5EA')
          .fontColor('#1A1A1A')
          .onClick(() => {
            this.fillWithLocal();
          })
      }
      .width('100%')

      if (this.statusText !== '') {
        Text(this.statusText)
          .fontSize(13)
          .fontColor('#007AFF')
          .width('100%')
      }

      Blank()

      Text('改动写入 Preferences，重启应用后仍生效')
        .fontSize(12)
        .fontColor('#8A8A8E')
        .width('100%')
        .textAlign(TextAlign.Center)
    }
    .padding({ left: 20, right: 20, top: 24, bottom: 32 })
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
