/**
 * DeviceLinkSession —— device-link-v1 §3 消息 + §4 状态机
 *
 * 与传输层解耦：吞字符串帧、吐字符串帧，时间由调用方传入，
 * 因此同一份逻辑既能跑在 BLE 上，也能被自检向量直接驱动。
 */

import {
  LINK_PROTO_VERSION,
  MAX_FAULTS,
  HELLO_TIMEOUT_MS,
  PING_INTERVAL_MS,
  PING_MISS_LIMIT,
  LinkErrCode,
  LinkState,
  PeerInfo,
  HelloAckData,
  HelloAckEnvelope,
  ShowResultData,
  RawEnvelope,
  isValidShortId,
  validateResult
} from './DeviceLinkTypes';

/** 会话对外依赖：由传输层实现 */
export interface SessionSink {
  send(text: string): void;
  onState(state: LinkState): void;
  onPeer(peer: PeerInfo): void;
  onDisconnect(): void;
  onLog(line: string): void;
}

export class DeviceLinkSession {
  private state: LinkState = LinkState.IDLE;
  private sink: SessionSink;
  private seq: number = 0;
  private faults: number = 0;
  private peer: PeerInfo | null = null;
  private helloAt: number = 0;
  private lastPingAt: number = 0;
  private pingMissed: number = 0;

  constructor(sink: SessionSink) {
    this.sink = sink;
  }

  getState(): LinkState {
    return this.state;
  }

  getPeer(): PeerInfo | null {
    return this.peer;
  }

  /** BLE 连上后调用：进入 CONNECTED 并发 hello */
  onConnected(nowMs: number): void {
    this.seq = 0;
    this.faults = 0;
    this.pingMissed = 0;
    this.peer = null;
    this.helloAt = nowMs;
    this.lastPingAt = nowMs;
    this.setState(LinkState.CONNECTED);
    this.sendHello();
  }

  /** BLE 断开后调用 */
  onDisconnected(): void {
    this.peer = null;
    this.faults = 0;
    this.setState(LinkState.IDLE);
  }

  /** 分帧器上报的协议级错误（如 FRAME_TOO_LARGE） */
  handleCodecError(code: string, nowMs: number): void {
    this.sink.onLog(`codec error: ${code}`);
    this.fail(code, nowMs);
  }

  /** 收到一帧 */
  handleFrame(text: string, nowMs: number): void {
    this.sink.onLog(`rx: ${text}`);
    const envelope: RawEnvelope | null = DeviceLinkSession.parseEnvelope(text);
    if (envelope === null || envelope.t === undefined) {
      this.fail(LinkErrCode.BAD_JSON, nowMs);
      return;
    }
    if (envelope.v !== LINK_PROTO_VERSION) {
      this.fail(LinkErrCode.PROTO_UNSUPPORTED, nowMs);
      return;
    }

    const type: string = envelope.t;
    if (type === 'hello_ack') {
      this.handleHelloAck(text, nowMs);
      return;
    }
    if (type === 'result_ack') {
      if (this.state !== LinkState.SHOWING) {
        this.fail(LinkErrCode.NOT_READY, nowMs);
        return;
      }
      this.setState(LinkState.BOUND);
      return;
    }
    if (type === 'result_show') {
      if (this.state !== LinkState.SHOWING) {
        this.fail(LinkErrCode.NOT_READY, nowMs);
        return;
      }
      return;
    }
    if (type === 'pong') {
      this.pingMissed = 0;
      return;
    }
    if (type === 'ping') {
      this.sendSimple('pong', envelope.m === undefined ? '' : envelope.m);
      return;
    }
    if (type === 'err') {
      this.sink.onLog('peer reported error');
      this.countFault(nowMs);
      return;
    }
    this.fail(LinkErrCode.UNKNOWN_TYPE, nowMs);
  }

  /** 周期调用：hello 超时、保活 */
  onTick(nowMs: number): void {
    if (this.state === LinkState.CONNECTED && nowMs - this.helloAt >= HELLO_TIMEOUT_MS) {
      this.sink.onLog('hello timeout');
      this.setState(LinkState.FAULT);
      this.sink.onDisconnect();
      return;
    }
    if (this.state !== LinkState.BOUND && this.state !== LinkState.SHOWING) {
      return;
    }
    if (nowMs - this.lastPingAt < PING_INTERVAL_MS) {
      return;
    }
    this.lastPingAt = nowMs;
    if (this.pingMissed >= PING_MISS_LIMIT) {
      this.sink.onLog('ping miss limit reached');
      this.setState(LinkState.FAULT);
      this.sink.onDisconnect();
      return;
    }
    this.pingMissed = this.pingMissed + 1;
    this.sendSimple('ping', '');
  }

  /**
   * 下发摘要。返回空串表示已发送，否则返回不可发送的原因。
   * TTL / 长度校验先于状态校验之后，避免把不合规内容写进 BLE。
   */
  sendResult(data: ShowResultData): string {
    if (this.state !== LinkState.BOUND && this.state !== LinkState.SHOWING) {
      return '设备未就绪（未完成 hello 握手）';
    }
    const invalid: string = validateResult(data);
    if (invalid !== '') {
      return invalid;
    }
    const id: string = this.nextId();
    const payload: string = JSON.stringify(data);
    const frame: string = `{"v":${LINK_PROTO_VERSION},"t":"result_show","m":"${id}","d":${payload}}`;
    if (FrameCodecSize(frame) >= 1024) {
      return '帧超过 1024 字节';
    }
    this.sink.send(frame);
    this.setState(LinkState.SHOWING);
    return '';
  }

  private handleHelloAck(text: string, nowMs: number): void {
    if (this.state !== LinkState.CONNECTED) {
      this.fail(LinkErrCode.NOT_READY, nowMs);
      return;
    }
    let env: HelloAckEnvelope | null = null;
    try {
      env = JSON.parse(text) as HelloAckEnvelope;
    } catch (error) {
      this.fail(LinkErrCode.BAD_JSON, nowMs);
      return;
    }
    if (env === null || env.d === undefined) {
      this.sink.onLog('hello_ack 缺少 d 载荷');
      this.fail(LinkErrCode.BAD_JSON, nowMs);
      return;
    }
    const ack: HelloAckData = env.d;
    if (ack.proto === undefined || !DeviceLinkSession.hasProto(ack.proto)) {
      this.fail(LinkErrCode.PROTO_UNSUPPORTED, nowMs);
      return;
    }
    if (typeof ack.short_id !== 'string' || !isValidShortId(ack.short_id)) {
      this.sink.onLog(`invalid short_id: ${String(ack.short_id)}`);
      this.fail(LinkErrCode.BAD_JSON, nowMs);
      return;
    }
    const info: PeerInfo = {
      fw: typeof ack.fw === 'string' ? ack.fw : '',
      shortId: ack.short_id,
      entryUrl: typeof ack.entry_url === 'string' ? ack.entry_url : '',
      keys: typeof ack.keys === 'number' ? ack.keys : 0,
      psram: ack.psram === true,
      screenW: ack.screen !== undefined && typeof ack.screen.w === 'number' ? ack.screen.w : 0,
      screenH: ack.screen !== undefined && typeof ack.screen.h === 'number' ? ack.screen.h : 0
    };
    this.peer = info;
    this.setState(LinkState.BOUND);
    this.sink.onPeer(info);
  }

  private sendHello(): void {
    const id: string = this.nextId();
    const frame: string =
      `{"v":${LINK_PROTO_VERSION},"t":"hello","m":"${id}","d":{"proto":[${LINK_PROTO_VERSION}],"client":"imartos/0.1.0"}}`;
    this.sink.send(frame);
  }

  private sendSimple(type: string, replyTo: string): void {
    const id: string = replyTo.length > 0 ? replyTo : this.nextId();
    const frame: string = `{"v":${LINK_PROTO_VERSION},"t":"${type}","m":"${id}","d":{}}`;
    this.sink.send(frame);
  }

  private fail(code: string, nowMs: number): void {
    this.sendErr(code);
    if (code === LinkErrCode.PROTO_UNSUPPORTED) {
      this.setState(LinkState.FAULT);
      this.sink.onDisconnect();
      return;
    }
    this.countFault(nowMs);
  }

  private countFault(nowMs: number): void {
    this.faults = this.faults + 1;
    if (this.faults >= MAX_FAULTS) {
      this.sink.onLog('fault limit reached');
      this.setState(LinkState.FAULT);
      this.sink.onDisconnect();
    }
  }

  private sendErr(code: string): void {
    const id: string = this.nextId();
    const frame: string = `{"v":${LINK_PROTO_VERSION},"t":"err","m":"${id}","d":{"code":"${code}","msg":""}}`;
    this.sink.send(frame);
  }

  private setState(next: LinkState): void {
    if (this.state === next) {
      return;
    }
    this.state = next;
    this.sink.onState(next);
  }

  /** C 类 · 8 位十六进制消息 id，连接内递增、可回绕 */
  private nextId(): string {
    this.seq = (this.seq + 1) & 0xFFFFFFFF;
    let hex: string = this.seq.toString(16);
    while (hex.length < 8) {
      hex = `0${hex}`;
    }
    return hex;
  }

  private static parseEnvelope(text: string): RawEnvelope | null {
    try {
      return JSON.parse(text) as RawEnvelope;
    } catch (error) {
      return null;
    }
  }

  private static hasProto(proto: number[]): boolean {
    for (let i = 0; i < proto.length; i++) {
      if (proto[i] === LINK_PROTO_VERSION) {
        return true;
      }
    }
    return false;
  }
}

/** 计算 UTF-8 字节数，避免为一个长度检查引入额外依赖 */
function FrameCodecSize(text: string): number {
  let bytes: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 0x80) {
      bytes = bytes + 1;
    } else if (code < 0x800) {
      bytes = bytes + 2;
    } else if (code >= 0xD800 && code <= 0xDBFF) {
      bytes = bytes + 4;
      i = i + 1;
    } else {
      bytes = bytes + 3;
    }
  }
  return bytes;
}
