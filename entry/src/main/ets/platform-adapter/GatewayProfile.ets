/**
 * GatewayProfile —— 网关（MQTT broker）的编译期配置
 *
 * 移植自 PlanetX-harmony 的 shared-core/api/gatewayProfile.ets，
 * 但配置载荷由 HTTP origin 换成 MQTT broker 端点。
 *
 * 开关语义（编译期决定形态）：
 *   USE_LOCAL_BROKER = false → 恒走云端 CLOUD_BROKER，运行时覆盖值不生效
 *   USE_LOCAL_BROKER = true  → 优先取运行时覆盖值，缺失时回落 LOCAL_BROKER
 *
 * 运行时覆盖值由 GatewayConfig 通过 Preferences 读写，改地址不需要重编。
 */

export interface BrokerEndpoint {
  host: string;
  port: number;
  useTls: boolean;
  topicPrefix: string;
}

/** 是否处于本地联调形态；发布形态应置为 false */
export const USE_LOCAL_BROKER: boolean = true;

/** 本地联调兜底地址（未设置覆盖值时使用） */
export const LOCAL_BROKER: BrokerEndpoint = {
  host: '192.168.1.106',
  port: 1883,
  useTls: false,
  topicPrefix: 'imartos'
};

/** 云端地址（USE_LOCAL_BROKER = false 时恒用） */
export const CLOUD_BROKER: BrokerEndpoint = {
  host: 'api.szbolent.com',
  port: 8883,
  useTls: true,
  topicPrefix: 'imartos'
};

/** 拷贝一份，避免调用方拿到共享常量后原地修改 */
export function cloneEndpoint(source: BrokerEndpoint): BrokerEndpoint {
  const copy: BrokerEndpoint = {
    host: source.host,
    port: source.port,
    useTls: source.useTls,
    topicPrefix: source.topicPrefix
  };
  return copy;
}
