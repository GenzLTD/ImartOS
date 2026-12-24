/**
 * GatewayProfile —— YeDall 后端服务基址的编译期配置
 *
 * 移植自 PlanetX-harmony 的 shared-core/api/gatewayProfile.ets 的「形态」：
 * 编译期开关 + 兜底常量，运行时覆盖值由 GatewayConfig 提供。
 *
 * 与 PlanetX 的差异：PlanetX 只有一个 HTTP origin，ImartOS 需要三个后端基址
 * （auth / device / ai），因此载荷由 string 换成 ServiceHosts。
 *
 * 与 MQTT 无关：本 App 不直连 EMQX，设备状态由后端经 REST/SSE 提供。
 *
 * 端口规划 v1.1（宿主映射）：
 *   auth   8101 -> 容器 3001
 *   device 8102 -> 容器 3002
 *   ai     8103 -> 容器 3003
 */

export interface ServiceHosts {
  auth: string;
  device: string;
  ai: string;
}

export interface ServicePorts {
  auth: number;
  device: number;
  ai: number;
}

/** 是否处于本地联调形态；发布形态应置为 false */
export const USE_LOCAL_HOSTS: boolean = true;

/** 本地联调兜底基址：10.0.2.2 是模拟器访问宿主机的固定地址 */
export const LOCAL_HOSTS: ServiceHosts = {
  auth: 'http://10.0.2.2:8101',
  device: 'http://10.0.2.2:8102',
  ai: 'http://10.0.2.2:8103'
};

/** 本地联调默认端口，便于用户只输入主机地址时推导出三基址 */
export const LOCAL_PORTS: ServicePorts = {
  auth: 8101,
  device: 8102,
  ai: 8103
};

/** 云端基址（USE_LOCAL_HOSTS = false 时恒用）；方案 A 三 TLS 端口 */
export const CLOUD_HOSTS: ServiceHosts = {
  auth: 'https://api.yedall.com:8101',
  device: 'https://api.yedall.com:8102',
  ai: 'https://api.yedall.com:8103'
};

/** 拷贝一份，避免调用方拿到共享常量后原地修改 */
export function cloneHosts(source: ServiceHosts): ServiceHosts {
  const copy: ServiceHosts = {
    auth: source.auth,
    device: source.device,
    ai: source.ai
  };
  return copy;
}
