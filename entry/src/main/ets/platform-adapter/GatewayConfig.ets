/**
 * GatewayConfig —— 后端服务基址的运行时配置
 *
 * 移植自 PlanetX-harmony 的 platform-adapter/GatewayConfig.ets：
 * 类结构与调用方式保持一致（编译期开关 + Preferences 覆盖 + 兜底默认值），
 * 载荷由单个 HTTP origin 换成 auth / device / ai 三基址。
 *
 * 覆盖值落盘格式：auth|device|ai
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ServiceHosts,
  USE_LOCAL_HOSTS,
  LOCAL_HOSTS,
  LOCAL_PORTS,
  CLOUD_HOSTS,
  cloneHosts
} from './GatewayProfile';

const TAG = 'GatewayConfig';
const DOMAIN = 0x0001;
const STORE_NAME = 'imartos_storage';
const KEY_OVERRIDE = 'service_hosts_override';
const FIELD_SEPARATOR = '|';

export class GatewayConfig {
  /** 当前是否为云端形态（编译期决定） */
  static isCloudMode(): boolean {
    return !USE_LOCAL_HOSTS;
  }

  /**
   * 解析实际使用的三基址：
   * 云端形态恒返回 CLOUD_HOSTS；本地形态优先取覆盖值，缺失时回落 LOCAL_HOSTS
   */
  static async resolveHosts(context: common.Context): Promise<ServiceHosts> {
    if (!USE_LOCAL_HOSTS) {
      return cloneHosts(CLOUD_HOSTS);
    }
    const override: ServiceHosts | null = await GatewayConfig.getHostsOverride(context);
    return override !== null ? override : cloneHosts(LOCAL_HOSTS);
  }

  /** 读取已保存的覆盖值；未设置或解析失败返回 null */
  static async getHostsOverride(context: common.Context): Promise<ServiceHosts | null> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      const raw: preferences.ValueType = await prefs.get(KEY_OVERRIDE, '');
      if (typeof raw !== 'string' || raw === '') {
        return null;
      }
      return GatewayConfig.parseStorage(raw);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'get hosts override failed: %{public}s', GatewayConfig.errorText(error));
      return null;
    }
  }

  /** 保存覆盖值并立即刷盘；返回是否写入成功 */
  static async setHostsOverride(context: common.Context, hosts: ServiceHosts): Promise<boolean> {
    const text: string = GatewayConfig.formatStorage(hosts);
    if (GatewayConfig.parseStorage(text) === null) {
      hilog.warn(DOMAIN, TAG, 'reject invalid hosts: %{public}s', text);
      return false;
    }
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      await prefs.put(KEY_OVERRIDE, text);
      await prefs.flush();
      hilog.info(DOMAIN, TAG, 'hosts override saved: %{public}s', text);
      return true;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'save hosts override failed: %{public}s', GatewayConfig.errorText(error));
      return false;
    }
  }

  /** 清除覆盖值，回落到编译期默认 LOCAL_HOSTS */
  static async clearHostsOverride(context: common.Context): Promise<boolean> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      await prefs.delete(KEY_OVERRIDE);
      await prefs.flush();
      hilog.info(DOMAIN, TAG, 'hosts override cleared');
      return true;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'clear hosts override failed: %{public}s', GatewayConfig.errorText(error));
      return false;
    }
  }

  /** 落盘形式：auth|device|ai */
  static formatStorage(hosts: ServiceHosts): string {
    return `${hosts.auth}${FIELD_SEPARATOR}${hosts.device}${FIELD_SEPARATOR}${hosts.ai}`;
  }

  /** 解析落盘形式；任一基址不合法返回 null */
  static parseStorage(text: string): ServiceHosts | null {
    const parts: string[] = text.split(FIELD_SEPARATOR);
    if (parts.length !== 3) {
      return null;
    }
    const auth: string = parts[0].trim();
    const device: string = parts[1].trim();
    const ai: string = parts[2].trim();
    if (!GatewayConfig.isValidBaseUrl(auth) || !GatewayConfig.isValidBaseUrl(device) ||
      !GatewayConfig.isValidBaseUrl(ai)) {
      return null;
    }
    const hosts: ServiceHosts = {
      auth: auth,
      device: device,
      ai: ai
    };
    return hosts;
  }

  /**
   * 解析用户输入，推导出三基址。
   * 支持三种写法：
   *   192.168.3.81              → 端口取 LOCAL_PORTS 的 8101/8102/8103
   *   192.168.3.81:8201         → 端口按 8201/8202/8203 推导
   *   http://host:8101          → 同上，保留显式 scheme
   */
  static parseUserInput(input: string): ServiceHosts | null {
    let text: string = input.trim();
    if (text === '') {
      return null;
    }
    let scheme: string = 'http://';
    if (text.startsWith('https://')) {
      scheme = 'https://';
      text = text.substring(8);
    } else if (text.startsWith('http://')) {
      text = text.substring(7);
    }
    if (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }

    let host: string = text;
    let baseAuthPort: number = LOCAL_PORTS.auth;
    const colon: number = text.lastIndexOf(':');
    if (colon > 0) {
      host = text.substring(0, colon).trim();
      const port: number = Number(text.substring(colon + 1).trim());
      if (!Number.isInteger(port) || port < 1 || port > 65535) {
        return null;
      }
      baseAuthPort = port;
    }
    if (host === '') {
      return null;
    }

    const devicePort: number = GatewayConfig.offsetPort(baseAuthPort, LOCAL_PORTS.device - LOCAL_PORTS.auth);
    const aiPort: number = GatewayConfig.offsetPort(baseAuthPort, LOCAL_PORTS.ai - LOCAL_PORTS.auth);
    const hosts: ServiceHosts = {
      auth: `${scheme}${host}:${baseAuthPort}`,
      device: `${scheme}${host}:${devicePort}`,
      ai: `${scheme}${host}:${aiPort}`
    };
    return hosts;
  }

  /** 人类可读形式，用于 UI 回显 */
  static describe(hosts: ServiceHosts): string {
    return `auth ${hosts.auth}  ·  device ${hosts.device}  ·  ai ${hosts.ai}`;
  }

  private static offsetPort(base: number, offset: number): number {
    const port: number = base + offset;
    return port > 65535 ? base : port;
  }

  private static isValidBaseUrl(value: string): boolean {
    if (value === '') {
      return false;
    }
    const isHttp: boolean = value.startsWith('http://') || value.startsWith('https://');
    return isHttp && value.length > 'https://'.length + 1;
  }

  /** 把任意异常收敛成日志文本，避免在 call site 写类型断言 */
  static errorText(error: Object): string {
    if (error instanceof Error) {
      return error.message;
    }
    return String(error);
  }
}
