/**
 * 设备链路页：协议自检（无硬件可跑）+ BLE 扫描/连接（需真机或支持 BLE 的模拟器）
 */

import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { BleDeviceLink, DiscoveredDevice } from '../device-link/BleDeviceLink';
import { DeviceLinkSelfTest, TestCaseResult } from '../device-link/DeviceLinkSelfTest';
import { LinkState, PeerInfo } from '../device-link/DeviceLinkTypes';

@Entry
@Component
struct DeviceLinkPage {
  @State results: TestCaseResult[] = [];
  @State passCount: number = 0;
  @State failCount: number = 0;
  @State summary: string = '尚未运行';
  @State devices: DiscoveredDevice[] = [];
  @State linkState: string = 'IDLE';
  @State peerText: string = '未连接';
  @State logText: string = '';
  @State busy: boolean = false;

  private link: BleDeviceLink = new BleDeviceLink();

  aboutToAppear(): void {
    this.link.onStateChanged = (state: LinkState) => {
      this.linkState = state;
    };
    this.link.onPeerChanged = (peer: PeerInfo) => {
      this.peerText = `${peer.shortId} · ${peer.fw} · ${peer.screenW}x${peer.screenH} · keys=${peer.keys}`;
    };
    this.link.onLogLine = (line: string) => {
      const next: string = `${DeviceLinkPage.stamp()} ${line}\n${this.logText}`;
      this.logText = next.length > 4000 ? next.substring(0, 4000) : next;
    };
    this.link.onDevicesFound = (list: DiscoveredDevice[]) => {
      this.devices = list;
    };
    this.runSelfTest();
  }

  aboutToDisappear(): void {
    this.link.close();
  }

  private runSelfTest(): void {
    const results: TestCaseResult[] = DeviceLinkSelfTest.run();
    let pass: number = 0;
    for (let i = 0; i < results.length; i++) {
      if (results[i].pass) {
        pass = pass + 1;
      }
    }
    this.results = results;
    this.passCount = pass;
    this.failCount = results.length - pass;
    this.summary = pass === results.length
      ? `全部通过（${pass}/${results.length}）`
      : `存在失败（${pass}/${results.length}）`;
  }

  private async startScan(): Promise<void> {
    this.busy = true;
    try {
      const granted: boolean = await this.ensureBluetoothPermission();
      if (!granted) {
        this.summary = '蓝牙权限未授予，无法扫描';
        return;
      }
      await this.link.scan();
    } finally {
      this.busy = false;
    }
  }

  private async ensureBluetoothPermission(): Promise<boolean> {
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const manager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const permissions: Permissions[] = ['ohos.permission.ACCESS_BLUETOOTH'];
      const result = await manager.requestPermissionsFromUser(ctx, permissions);
      return result.authResults.length > 0 && result.authResults[0] === 0;
    } catch (error) {
      return false;
    }
  }

  private sendSample(): void {
    const err: string = this.link.sendResultText(
      'jobfair.checkin',
      'ok',
      '签到成功',
      ['09:42 入场', '今日 3 个匹配岗位'],
      120
    );
    this.linkState = this.link.getSession().getState();
    if (err !== '') {
      this.summary = `下发被拒绝：${err}`;
    }
  }

  private static stamp(): string {
    const d: Date = new Date();
    const mm: string = DeviceLinkPage.pad(d.getMinutes());
    const ss: string = DeviceLinkPage.pad(d.getSeconds());
    return `${mm}:${ss}`;
  }

  private static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 6 }) {
          Text('设备链路 device-link-v1')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
          Text('分帧器 + 状态机自检，BLE 扫描/连接')
            .fontSize(13)
            .fontColor('#8A8A8E')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Row({ space: 10 }) {
          Text(this.summary)
            .fontSize(15)
            .fontColor(this.failCount === 0 ? '#34C759' : '#FF3B30')
            .layoutWeight(1)
          Button('重跑')
            .height(34)
            .fontSize(14)
            .onClick(() => {
              this.runSelfTest();
            })
        }
        .width('100%')

        Column({ space: 6 }) {
          ForEach(this.results, (item: TestCaseResult) => {
            Row({ space: 8 }) {
              Text(item.pass ? '✅' : '❌')
                .fontSize(13)
              Column({ space: 2 }) {
                Text(item.name)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#1A1A1A')
                Text(item.detail)
                  .fontSize(11)
                  .fontColor('#8A8A8E')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (item: TestCaseResult) => `${item.name}-${item.pass}`)
        }
        .width('100%')
        .padding(12)
        .borderRadius(10)
        .backgroundColor('#F5F5F7')

        Divider().color('#E5E5EA')

        Row({ space: 10 }) {
          Text(`状态：${this.linkState}`)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Button(this.busy ? '扫描中…' : '扫描 Passport')
            .height(34)
            .fontSize(14)
            .enabled(!this.busy)
            .onClick(() => {
              this.startScan();
            })
        }
        .width('100%')

        Text(this.peerText)
          .fontSize(12)
          .fontColor('#8A8A8E')
          .width('100%')

        Column({ space: 6 }) {
          ForEach(this.devices, (device: DiscoveredDevice) => {
            Row({ space: 8 }) {
              Text(device.name)
                .fontSize(14)
                .layoutWeight(1)
              Text(`${device.rssi} dBm`)
                .fontSize(11)
                .fontColor('#8A8A8E')
              Button('连接')
                .height(30)
                .fontSize(13)
                .onClick(() => {
                  this.link.connect(device.deviceId);
                })
            }
            .width('100%')
            .padding(8)
            .borderRadius(8)
            .backgroundColor('#F5F5F7')
          }, (device: DiscoveredDevice) => device.deviceId)
        }
        .width('100%')

        Button('下发示例 result_show')
          .width('100%')
          .height(42)
          .backgroundColor('#34C759')
          .enabled(this.linkState === 'BOUND' || this.linkState === 'SHOWING')
          .onClick(() => {
            this.sendSample();
          })

        if (this.logText !== '') {
          Text(this.logText)
            .fontSize(10)
            .fontColor('#48484A')
            .width('100%')
            .padding(10)
            .borderRadius(8)
            .backgroundColor('#F0F0F3')
        }
      }
      .padding({ left: 18, right: 18, top: 16, bottom: 28 })
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
  }
}
