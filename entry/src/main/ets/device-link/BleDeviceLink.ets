/**
 * BleDeviceLink —— device-link-v1 §2.1 传输层（HarmonyOS 作为 GATT central）
 *
 * 只负责「连、收、发、断」，协议全在 DeviceLinkSession 里：
 *   扫描 → 连接 → 发现 Service/RX/TX → 打开 TX notify → 交给会话
 * 收到的 ArrayBuffer 原样喂给 FrameCodec，不在这里解析 JSON。
 */

import { ble } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DeviceLinkSession, SessionSink } from './DeviceLinkSession';
import { FrameCodec } from './FrameCodec';
import {
  SERVICE_UUID,
  RX_CHAR_UUID,
  TX_CHAR_UUID,
  DEVICE_NAME_PREFIX,
  LinkState,
  PeerInfo
} from './DeviceLinkTypes';

/** 扫描结果（只保留名字像 Passport 的设备） */
export interface DiscoveredDevice {
  deviceId: string;
  name: string;
  rssi: number;
}

const SCAN_DURATION_MS: number = 8000;
const TICK_INTERVAL_MS: number = 1000;

export class BleDeviceLink implements SessionSink {
  private session: DeviceLinkSession;
  private codec: FrameCodec = new FrameCodec();
  private client: ble.GattClientDevice | null = null;
  private rxChar: ble.BLECharacteristic | null = null;
  private txChar: ble.BLECharacteristic | null = null;
  private tickTimer: number = -1;
  private scanning: boolean = false;
  private discovered: boolean = false;
  private writeChain: Promise<void> = Promise.resolve();
  private foundDevices: DiscoveredDevice[] = [];

  onStateChanged: (state: LinkState) => void = () => {
  };
  onPeerChanged: (peer: PeerInfo) => void = () => {
  };
  onLogLine: (line: string) => void = () => {
  };
  onDevicesFound: (devices: DiscoveredDevice[]) => void = () => {
  };

  constructor() {
    this.session = new DeviceLinkSession(this);
  }

  getSession(): DeviceLinkSession {
    return this.session;
  }

  /** 扫描固定时长，按广播名前缀过滤 */
  async scan(): Promise<DiscoveredDevice[]> {
    if (this.scanning) {
      return this.foundDevices;
    }
    this.scanning = true;
    this.foundDevices = [];
    try {
      ble.on('BLEDeviceFind', (results: Array<ble.ScanResult>) => {
        for (let i = 0; i < results.length; i++) {
          const item: ble.ScanResult = results[i];
          if (item.deviceName.indexOf(DEVICE_NAME_PREFIX) !== 0) {
            continue;
          }
          if (this.hasDevice(item.deviceId)) {
            continue;
          }
          const device: DiscoveredDevice = {
            deviceId: item.deviceId,
            name: item.deviceName,
            rssi: item.rssi
          };
          this.foundDevices.push(device);
        }
        this.onDevicesFound(this.foundDevices);
      });
      this.startScanWithFallback();
      this.onLogLine('开始扫描（8s）…');
      await BleDeviceLink.sleep(SCAN_DURATION_MS);
    } catch (error) {
      this.onLogLine(`扫描失败：${BleDeviceLink.errorText(error)}`);
    } finally {
      try {
        ble.stopBLEScan();
        ble.off('BLEDeviceFind');
      } catch (error) {
        this.onLogLine(`停止扫描异常：${BleDeviceLink.errorText(error)}`);
      }
      this.scanning = false;
    }
    this.onLogLine(`扫描结束，发现 ${this.foundDevices.length} 台`);
    return this.foundDevices;
  }

  /** 连接并完成 GATT 发现；握手由会话在连接成功回调里发起 */
  connect(deviceId: string): void {
    this.close();
    this.codec.reset();
    try {
      const client: ble.GattClientDevice = ble.createGattClientDevice(deviceId);
      this.client = client;
      client.on('BLEConnectionStateChange', (state: ble.BLEConnectionChangeState) => {
        this.onLogLine(`连接状态：${state.state}`);
        if (state.state === 2) {
          this.requestMtu(client);
        } else if (state.state === 0) {
          this.stopTick();
          this.session.onDisconnected();
        }
      });
      client.on('BLECharacteristicChange', (value: ble.BLECharacteristic) => {
        this.onNotify(value.characteristicValue);
      });
      client.on('BLEMtuChange', (mtu: number) => {
        this.onLogLine(`MTU 协商结果：${mtu}`);
        this.beginDiscoveryOnce(client);
      });
      client.connect();
      this.onLogLine(`正在连接 ${deviceId}…`);
    } catch (error) {
      this.onLogLine(`连接失败：${BleDeviceLink.errorText(error)}`);
    }
  }

  /** 下发 result_show；返回空串表示已交给会话 */
  sendResultText(kind: string, status: string, headline: string, lines: string[], ttlS: number): string {
    const err: string = this.session.sendResult({
      kind: kind,
      status: status,
      headline: headline,
      lines: lines,
      ttl_s: ttlS
    });
    return err;
  }

  close(): void {
    this.stopTick();
    const client: ble.GattClientDevice | null = this.client;
    this.client = null;
    this.rxChar = null;
    this.txChar = null;
    this.discovered = false;
    if (client === null) {
      return;
    }
    try {
      client.off('BLEConnectionStateChange');
      client.off('BLECharacteristicChange');
      client.off('BLEMtuChange');
      client.disconnect();
      client.close();
    } catch (error) {
      this.onLogLine(`断开异常：${BleDeviceLink.errorText(error)}`);
    }
    this.session.onDisconnected();
  }

  // ---- SessionSink ----

  send(text: string): void {
    const client: ble.GattClientDevice | null = this.client;
    const rx: ble.BLECharacteristic | null = this.rxChar;
    if (client === null || rx === null) {
      this.onLogLine('未就绪，丢弃出站帧');
      return;
    }
    this.onLogLine(`tx: ${text}`);
    const bytes: Uint8Array = FrameCodec.encode(`${text}\n`);
    // 串行化：HarmonyOS 不允许在上一次写回调完成前发起新的写，
    // ping/pong 与业务帧并发时会触发 2900099 甚至断连。用 Promise 链排队。
    this.writeChain = this.writeChain.then(() => {
      return this.writeChunks(client, rx, bytes);
    });
  }

  /**
   * 按 MTU=23 的安全上限（20 字节）顺序分片写入。
   * 未协商 MTU 时单次 ATT 写上限只有 20 字节，整帧直接写会因超长被设备拒绝；
   * 设备侧 LinkFramer 按换行重组字节流，分片写可正确拼回一整帧。
   */
  private async writeChunks(client: ble.GattClientDevice, rx: ble.BLECharacteristic,
    bytes: Uint8Array): Promise<void> {
    const CHUNK: number = 20;
    for (let offset = 0; offset < bytes.length; offset += CHUNK) {
      const end: number = offset + CHUNK < bytes.length ? offset + CHUNK : bytes.length;
      const buffer: ArrayBuffer = new ArrayBuffer(end - offset);
      const view: Uint8Array = new Uint8Array(buffer);
      for (let i = offset; i < end; i++) {
        view[i - offset] = bytes[i];
      }
      const payload: ble.BLECharacteristic = {
        serviceUuid: rx.serviceUuid,
        characteristicUuid: rx.characteristicUuid,
        characteristicValue: buffer,
        descriptors: []
      };
      try {
        await client.writeCharacteristicValue(payload, ble.GattWriteType.WRITE);
      } catch (error) {
        this.onLogLine(`写入失败@${offset}：${BleDeviceLink.errorText(error)}`);
        return;
      }
    }
  }

  onState(state: LinkState): void {
    this.onStateChanged(state);
  }

  onPeer(peer: PeerInfo): void {
    this.onPeerChanged(peer);
  }

  onDisconnect(): void {
    this.close();
  }

  onLog(line: string): void {
    this.onLogLine(line);
  }

  // ---- 内部 ----

  /**
   * 连接成功后协商 MTU（协议要求 ≥64，这里取 247）：
   * 由 BLEMtuChange 回调驱动后续服务发现；1.5s 内未回调则兜底继续。
   */
  private requestMtu(client: ble.GattClientDevice): void {
    this.discovered = false;
    try {
      client.setBLEMtuSize(247);
      this.onLogLine('请求 MTU=247');
    } catch (error) {
      this.onLogLine(`MTU 请求失败：${BleDeviceLink.errorText(error)}`);
      this.beginDiscoveryOnce(client);
      return;
    }
    setTimeout(() => {
      this.beginDiscoveryOnce(client);
    }, 1500);
  }

  /** 保证只触发一次服务发现（MTU 回调与兜底定时器二选一） */
  private beginDiscoveryOnce(client: ble.GattClientDevice): void {
    if (this.discovered) {
      return;
    }
    this.discovered = true;
    this.discoverServices(client);
  }

  private discoverServices(client: ble.GattClientDevice): void {
    client.getServices().then((services: Array<ble.GattService>) => {
      this.onLogLine(`发现 ${services.length} 个服务`);
      for (let i = 0; i < services.length; i++) {
        const service: ble.GattService = services[i];
        for (let j = 0; j < service.characteristics.length; j++) {
          const ch: ble.BLECharacteristic = service.characteristics[j];
          const uuid: string = ch.characteristicUuid.toLowerCase();
          if (service.serviceUuid.toLowerCase() === SERVICE_UUID) {
            if (uuid === RX_CHAR_UUID) {
              this.rxChar = ch;
            } else if (uuid === TX_CHAR_UUID) {
              this.txChar = ch;
            }
          }
        }
      }
      if (this.rxChar === null || this.txChar === null) {
        this.onLogLine('未找到 device-link-v1 的 RX/TX 特征值');
        this.close();
        return;
      }
      this.enableNotify(client, this.txChar);
    }).catch((err: Error) => {
      this.onLogLine(`服务发现失败：${err.message}`);
    });
  }

  private enableNotify(client: ble.GattClientDevice, tx: ble.BLECharacteristic): void {
    client.setCharacteristicChangeNotification(tx, true).then(() => {
      this.onLogLine('TX notify 已开启');
      this.session.onConnected(Date.now());
      this.startTick();
    }).catch((err: Error) => {
      this.onLogLine(`开启 notify 失败：${err.message}`);
    });
  }

  private onNotify(value: ArrayBuffer): void {
    const bytes: Uint8Array = new Uint8Array(value);
    const batch = this.codec.push(bytes, Date.now());
    for (let i = 0; i < batch.errors.length; i++) {
      this.session.handleCodecError(batch.errors[i], Date.now());
    }
    for (let i = 0; i < batch.frames.length; i++) {
      this.session.handleFrame(batch.frames[i], Date.now());
    }
  }

  private startTick(): void {
    this.stopTick();
    this.tickTimer = setInterval(() => {
      if (this.codec.expireIfStale(Date.now())) {
        this.onLogLine('半帧超时丢弃');
      }
      this.session.onTick(Date.now());
    }, TICK_INTERVAL_MS);
  }

  private stopTick(): void {
    if (this.tickTimer !== -1) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  /**
   * 空过滤器在部分版本上返回 401 Invalid parameter，故退化为按 Service UUID 过滤。
   * 该退化依赖固件在广播包里带上 device-link-v1 的 Service UUID。
   */
  private startScanWithFallback(): void {
    try {
      ble.startBLEScan([]);
      this.onLogLine('过滤器：无（全量扫描）');
      return;
    } catch (error) {
      this.onLogLine(`全量扫描不可用（${BleDeviceLink.errorText(error)}），改用 Service UUID 过滤`);
    }
    const filter: ble.ScanFilter = {
      serviceUuid: SERVICE_UUID
    };
    ble.startBLEScan([filter]);
    this.onLogLine('过滤器：Service UUID');
  }

  private hasDevice(deviceId: string): boolean {    for (let i = 0; i < this.foundDevices.length; i++) {
      if (this.foundDevices[i].deviceId === deviceId) {
        return true;
      }
    }
    return false;
  }

  private static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static errorText(error: Object): string {
    const be: BusinessError = error as BusinessError;
    const code: number = be.code;
    if (typeof code === 'number') {
      if (code === 2900003) {
        return `蓝牙未开启（${code}）`;
      }
      if (code === 401) {
        return `参数无效（${code}）`;
      }
      if (code === 201) {
        return `缺少蓝牙权限（${code}）`;
      }
      return `${code}: ${be.message}`;
    }
    if (error instanceof Error) {
      return error.message;
    }
    return String(error);
  }
}
