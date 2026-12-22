/**
 * device-link-v1 —— 协议常量与消息模型
 *
 * 真源：docs/device-link-v1.md（v1.1，对齐 ADR 0014）
 * 标识符口径（ADR 0014）：
 *   - 三处 BLE UUID 属 **D 类 · 协议常量**：随机生成的完整 128-bit，不套蓝牙基础 UUID 后缀
 *   - 消息 id `m` 属 **C 类 · 句柄**：单次连接内唯一、可回绕，不跨连接、不持久化
 *   - `short_id` 属 **C 类 · 句柄**：4~32 位字母数字，是查询键，不是认证凭证
 */

export const LINK_PROTO_VERSION: number = 1;

/** D 类 · 协议常量（随机完整 128-bit，非蓝牙基础 UUID 形态） */
export const SERVICE_UUID: string = 'f037f70b-31a1-4734-864f-bf17913f39bc';
export const RX_CHAR_UUID: string = '0c289b39-d3e3-46e2-99e0-a8f1f5a0d555';
export const TX_CHAR_UUID: string = '02536e6f-96a2-4efb-91ae-d133d27a084e';

/** §2.2 分帧 */
export const FRAME_TERMINATOR: number = 0x0A;
export const MAX_FRAME_BYTES: number = 1024;
export const MIN_MTU: number = 64;

/** §4 时序 */
export const PARTIAL_FRAME_TIMEOUT_MS: number = 2000;
export const HELLO_TIMEOUT_MS: number = 10000;
export const PING_INTERVAL_MS: number = 10000;
export const PING_MISS_LIMIT: number = 3;
export const MAX_FAULTS: number = 3;

/** §3.3 result_show 渲染限制 */
export const HEADLINE_MAX_CHARS: number = 24;
export const LINE_MAX_CHARS: number = 20;
export const MAX_LINES: number = 3;
export const TTL_MIN_S: number = 30;
export const TTL_MAX_S: number = 600;

/** C 类句柄格式（与 jobfair-checkin-v1.json 逐字一致） */
export const SHORT_ID_PATTERN: RegExp = /^[A-Za-z0-9]{4,32}$/;
/** BLE 广播名：Passport-XXXX，XXXX 仅用于发现，不参与鉴权 */
export const DEVICE_NAME_PREFIX: string = 'Passport-';

/** §3.6 错误码（D 类 · 协议常量，新增需升协议版本） */
export enum LinkErrCode {
  PROTO_UNSUPPORTED = 'PROTO_UNSUPPORTED',
  MTU_TOO_SMALL = 'MTU_TOO_SMALL',
  FRAME_TOO_LARGE = 'FRAME_TOO_LARGE',
  BAD_JSON = 'BAD_JSON',
  UNKNOWN_TYPE = 'UNKNOWN_TYPE',
  NOT_READY = 'NOT_READY',
  BUSY = 'BUSY'
}

/** §4 状态机 */
export enum LinkState {
  IDLE = 'IDLE',
  CONNECTED = 'CONNECTED',
  BOUND = 'BOUND',
  SHOWING = 'SHOWING',
  FAULT = 'FAULT'
}

export interface ScreenSpec {
  w: number;
  h: number;
}

export interface HelloAckData {
  proto: number[];
  fw: string;
  short_id: string;
  entry_url: string;
  screen: ScreenSpec;
  keys: number;
  psram: boolean;
}

export interface ShowResultData {
  kind: string;
  status: string;
  headline: string;
  lines: string[];
  ttl_s: number;
}

/** 握手后缓存的设备侧信息 */
export interface PeerInfo {
  fw: string;
  shortId: string;
  entryUrl: string;
  keys: number;
  psram: boolean;
  screenW: number;
  screenH: number;
}

export interface LinkErrorData {
  code: string;
  msg: string;
}

/** 只取信封三字段，用于路由；载荷另按具体类型解析 */
export interface RawEnvelope {
  v?: number;
  t?: string;
  m?: string;
}

/** hello_ack 信封：载荷在 d 内，不能当顶层字段读 */
export interface HelloAckEnvelope {
  v?: number;
  t?: string;
  m?: string;
  d?: HelloAckData;
}

/** 允许的 result_show 类型（§3.3） */
export const RESULT_KINDS: string[] = ['jobfair.checkin', 'jobfair.nearby', 'device.status'];

/** 判定 short_id 是否合法（C 类句柄格式） */
export function isValidShortId(value: string): boolean {
  return SHORT_ID_PATTERN.test(value);
}

/** 校验 result_show 是否满足渲染限制，返回首个违规原因或空串 */
export function validateResult(data: ShowResultData): string {
  if (RESULT_KINDS.indexOf(data.kind) < 0) {
    return `kind 不在允许集合：${data.kind}`;
  }
  if (data.headline.length === 0 || data.headline.length > HEADLINE_MAX_CHARS) {
    return `headline 长度须在 1~${HEADLINE_MAX_CHARS}`;
  }
  if (data.lines.length > MAX_LINES) {
    return `lines 不得超过 ${MAX_LINES} 条`;
  }
  for (let i = 0; i < data.lines.length; i++) {
    if (data.lines[i].length > LINE_MAX_CHARS) {
      return `第 ${i + 1} 行超过 ${LINE_MAX_CHARS} 字`;
    }
  }
  if (data.ttl_s < TTL_MIN_S || data.ttl_s > TTL_MAX_S) {
    return `ttl_s 须在 ${TTL_MIN_S}~${TTL_MAX_S}`;
  }
  return '';
}
