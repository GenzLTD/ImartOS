/**
 * Tier A 验证页（REST 基址版）
 *
 * 验证三件事：
 *   1. 编译期形态 + Preferences 运行时覆盖能正确解析出 auth/device/ai 三基址
 *   2. 覆盖值重启后仍生效
 *   3. 模拟器 → 宿主机 Docker 的真实连通性（HealthProbe 打 /health）
 */

import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { GatewayConfig } from '../platform-adapter/GatewayConfig';
import { ServiceHosts } from '../platform-adapter/GatewayProfile';
import { HealthProbe, ProbeResult } from '../platform-adapter/HealthProbe';

@Entry
@Component
struct Index {
  @State modeText: string = '解析中…';
  @State authText: string = '';
  @State deviceText: string = '';
  @State aiText: string = '';
  @State overrideText: string = '';
  @State inputText: string = '';
  @State statusText: string = '';
  @State probeText: string = '';
  @State hasOverride: boolean = false;
  @State probing: boolean = false;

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
      const hosts: ServiceHosts = await GatewayConfig.resolveHosts(ctx);
      const override: ServiceHosts | null = await GatewayConfig.getHostsOverride(ctx);
      this.modeText = GatewayConfig.isCloudMode() ? '云端形态（编译期固定）' : '本地形态（允许覆盖）';
      this.authText = hosts.auth;
      this.deviceText = hosts.device;
      this.aiText = hosts.ai;
      this.hasOverride = override !== null;
      this.overrideText = override === null ? '未设置，使用兜底默认值' : GatewayConfig.formatStorage(override);
    } catch (error) {
      this.modeText = '解析异常';
      this.statusText = '刷新失败：' + GatewayConfig.errorText(error);
    }
  }

  private async applyOverride(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      this.statusText = '获取 Context 失败';
      return;
    }
    const hosts: ServiceHosts | null = GatewayConfig.parseUserInput(this.inputText);
    if (hosts === null) {
      this.statusText = '格式不合法，请输入 host 或 host:port';
      return;
    }
    const ok: boolean = await GatewayConfig.setHostsOverride(ctx, hosts);
    this.statusText = ok ? `已保存：${GatewayConfig.describe(hosts)}` : '保存失败，见 hilog';
    this.probeText = '';
    await this.refresh();
  }

  private async clearOverride(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      this.statusText = '获取 Context 失败';
      return;
    }
    const ok: boolean = await GatewayConfig.clearHostsOverride(ctx);
    this.statusText = ok ? '覆盖值已清除' : '清除失败，见 hilog';
    this.probeText = '';
    await this.refresh();
  }

  private async probeAll(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      return;
    }
    this.probing = true;
    this.probeText = '探测中…';
    const hosts: ServiceHosts = await GatewayConfig.resolveHosts(ctx);
    const auth: ProbeResult = await HealthProbe.check(hosts.auth, '/health');
    const device: ProbeResult = await HealthProbe.check(hosts.device, '/health');
    const ai: ProbeResult = await HealthProbe.check(hosts.ai, '/health');
    this.probeText =
      `auth ${auth.ok ? '✅' : '❌'} ${auth.status || auth.detail}\n` +
      `device ${device.ok ? '✅' : '❌'} ${device.status || device.detail}\n` +
      `ai ${ai.ok ? '✅' : '❌'} ${ai.status || ai.detail}`;
    this.probing = false;
  }

  private async fillCurrent(): Promise<void> {
    const ctx: common.Context | null = this.appContext;
    if (ctx === null) {
      return;
    }
    const hosts: ServiceHosts = await GatewayConfig.resolveHosts(ctx);
    this.inputText = hosts.auth;
  }

  build() {
    Scroll() {
      Column({ space: 18 }) {
        Column({ space: 8 }) {
          Text('Gateway 配置')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
          Text('Tier A · 三基址 + 运行时覆盖 + 连通性探测')
            .fontSize(13)
            .fontColor('#8A8A8E')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Column({ space: 14 }) {
          Column({ space: 4 }) {
            Text('运行形态').fontSize(13).fontColor('#8A8A8E')
            Text(this.modeText).fontSize(16).fontColor('#1A1A1A').width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Column({ space: 4 }) {
            Text('auth 基址').fontSize(13).fontColor('#8A8A8E')
            Text(this.authText).fontSize(15).fontColor('#1A1A1A').width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Column({ space: 4 }) {
            Text('device 基址').fontSize(13).fontColor('#8A8A8E')
            Text(this.deviceText).fontSize(15).fontColor('#1A1A1A').width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Column({ space: 4 }) {
            Text('ai 基址').fontSize(13).fontColor('#8A8A8E')
            Text(this.aiText).fontSize(15).fontColor('#1A1A1A').width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Column({ space: 4 }) {
            Text('运行时覆盖值').fontSize(13).fontColor('#8A8A8E')
            Text(this.overrideText)
              .fontSize(14)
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
          TextInput({ text: this.inputText, placeholder: 'host 或 host:port，如 192.168.3.81' })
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

          Button('填入当前 auth 基址')
            .width('100%')
            .height(38)
            .backgroundColor('#E5E5EA')
            .fontColor('#1A1A1A')
            .onClick(() => {
              this.fillCurrent();
            })

          Button(this.probing ? '探测中…' : '探测三服务 /health')
            .width('100%')
            .height(44)
            .backgroundColor('#34C759')
            .enabled(!this.probing)
            .onClick(() => {
              this.probeAll();
            })
        }
        .width('100%')

        if (this.statusText !== '') {
          Text(this.statusText)
            .fontSize(13)
            .fontColor('#007AFF')
            .width('100%')
        }

        if (this.probeText !== '') {
          Text(this.probeText)
            .fontSize(13)
            .fontColor('#1A1A1A')
            .width('100%')
            .padding(12)
            .borderRadius(8)
            .backgroundColor('#F0F0F3')
        }

        Text('改动写入 Preferences，重启应用后仍生效')
          .fontSize(12)
          .fontColor('#8A8A8E')
          .width('100%')
          .textAlign(TextAlign.Center)

        Button('打开设备链路（device-link-v1）')
          .width('100%')
          .height(44)
          .backgroundColor('#1A1A1A')
          .onClick(() => {
            router.pushUrl({ url: 'pages/DeviceLinkPage' });
          })
      }
      .padding({ left: 20, right: 20, top: 20, bottom: 28 })
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
  }
}
