/**
 * GatewayConfig —— 网关端点运行时配置
 *
 * 移植自 PlanetX-harmony 的 platform-adapter/GatewayConfig.ets。
 * 类结构保持一致（编译期开关 + Preferences 运行时覆盖 + 兜底默认值），
 * 载荷由 HTTP origin 字符串换成 BrokerEndpoint。
 *
 * 与 PlanetX 的差异：
 *   - 不再 import shared-core 的常量，改由同目录 GatewayProfile.ets 提供
 *   - Preferences 存储名与 key 使用 ImartOS 自有命名，避免与 looma_storage 混用
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BrokerEndpoint, USE_LOCAL_BROKER, LOCAL_BROKER, CLOUD_BROKER, cloneEndpoint } from './GatewayProfile';

const TAG = 'GatewayConfig';
const DOMAIN = 0x0001;
const STORE_NAME = 'imartos_storage';
const KEY_OVERRIDE = 'broker_endpoint_override';
const FIELD_SEPARATOR = '|';

export class GatewayConfig {
  /** 当前是否为云端形态（编译期决定） */
  static isCloudMode(): boolean {
    return !USE_LOCAL_BROKER;
  }

  /**
   * 解析启动期实际使用的端点：
   * 云端形态恒返回 CLOUD_BROKER；本地形态优先取覆盖值，缺失时回落 LOCAL_BROKER
   */
  static async resolveBroker(context: common.Context): Promise<BrokerEndpoint> {
    if (!USE_LOCAL_BROKER) {
      return cloneEndpoint(CLOUD_BROKER);
    }
    const override: BrokerEndpoint | null = await GatewayConfig.getBrokerOverride(context);
    return override !== null ? override : cloneEndpoint(LOCAL_BROKER);
  }

  /** 读取已保存的覆盖值；未设置或解析失败返回 null */
  static async getBrokerOverride(context: common.Context): Promise<BrokerEndpoint | null> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      const raw: preferences.ValueType = await prefs.get(KEY_OVERRIDE, '');
      if (typeof raw !== 'string' || raw === '') {
        return null;
      }
      return GatewayConfig.parseEndpoint(raw);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'get broker override failed: %{public}s', GatewayConfig.errorText(error));
      return null;
    }
  }

  /** 保存覆盖值并立即刷盘；返回是否写入成功 */
  static async setBrokerOverride(context: common.Context, endpoint: BrokerEndpoint): Promise<boolean> {
    const text: string = GatewayConfig.formatStorage(endpoint);
    if (GatewayConfig.parseEndpoint(text) === null) {
      hilog.warn(DOMAIN, TAG, 'reject invalid endpoint: %{public}s', text);
      return false;
    }
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      await prefs.put(KEY_OVERRIDE, text);
      await prefs.flush();
      hilog.info(DOMAIN, TAG, 'broker override saved: %{public}s', text);
      return true;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'save broker override failed: %{public}s', GatewayConfig.errorText(error));
      return false;
    }
  }

  /** 清除覆盖值，回落到编译期默认 LOCAL_BROKER */
  static async clearBrokerOverride(context: common.Context): Promise<boolean> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      await prefs.delete(KEY_OVERRIDE);
      await prefs.flush();
      hilog.info(DOMAIN, TAG, 'broker override cleared');
      return true;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'clear broker override failed: %{public}s', GatewayConfig.errorText(error));
      return false;
    }
  }

  /** 人类可读形式：mqtt://host:port */
  static formatEndpoint(endpoint: BrokerEndpoint): string {
    const scheme: string = endpoint.useTls ? 'mqtts' : 'mqtt';
    return `${scheme}://${endpoint.host}:${endpoint.port}`;
  }

  /** 落盘形式：host|port|useTls|topicPrefix */
  static formatStorage(endpoint: BrokerEndpoint): string {
    return `${endpoint.host}${FIELD_SEPARATOR}${endpoint.port}${FIELD_SEPARATOR}${endpoint.useTls}${FIELD_SEPARATOR}${endpoint.topicPrefix}`;
  }

  /** 解析落盘形式；任何字段不合法返回 null */
  static parseEndpoint(text: string): BrokerEndpoint | null {
    const parts: string[] = text.split(FIELD_SEPARATOR);
    if (parts.length !== 4) {
      return null;
    }
    const host: string = parts[0].trim();
    const portText: string = parts[1].trim();
    const tlsText: string = parts[2].trim();
    const prefix: string = parts[3].trim();

    if (host === '' || prefix === '') {
      return null;
    }
    if (tlsText !== 'true' && tlsText !== 'false') {
      return null;
    }
    const port: number = Number(portText);
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      return null;
    }

    const endpoint: BrokerEndpoint = {
      host: host,
      port: port,
      useTls: tlsText === 'true',
      topicPrefix: prefix
    };
    return endpoint;
  }

  /** 解析用户输入的 host:port（可选 mqtt:// 前缀），topicPrefix 沿用 base */
  static parseUserInput(input: string, base: BrokerEndpoint): BrokerEndpoint | null {
    let text: string = input.trim();
    if (text === '') {
      return null;
    }
    let useTls: boolean = false;
    if (text.startsWith('mqtts://')) {
      text = text.substring(8);
      useTls = true;
    } else if (text.startsWith('mqtt://')) {
      text = text.substring(7);
    }
    const colon: number = text.lastIndexOf(':');
    if (colon <= 0 || colon === text.length - 1) {
      return null;
    }
    const host: string = text.substring(0, colon).trim();
    const port: number = Number(text.substring(colon + 1).trim());
    if (host === '' || !Number.isInteger(port) || port < 1 || port > 65535) {
      return null;
    }
    const endpoint: BrokerEndpoint = {
      host: host,
      port: port,
      useTls: useTls,
      topicPrefix: base.topicPrefix
    };
    return endpoint;
  }

  /** 把任意异常收敛成日志文本，避免在 call site 写类型断言 */
  static errorText(error: Object): string {
    if (error instanceof Error) {
      return error.message;
    }
    return String(error);
  }
}
