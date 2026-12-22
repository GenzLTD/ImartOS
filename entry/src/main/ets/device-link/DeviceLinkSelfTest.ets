/**
 * DeviceLinkSelfTest —— 用 device-link-v1 的测试向量验证分帧器与状态机
 *
 * 不依赖任何蓝牙硬件：直接喂字节给 FrameCodec、喂帧给 DeviceLinkSession，
 * 断言切帧结果、err.code 与状态迁移。向量来源见 docs/device-link-v1.vectors.json。
 */

import { FrameCodec } from './FrameCodec';
import { DeviceLinkSession, SessionSink } from './DeviceLinkSession';
import { LinkErrCode, LinkState, PeerInfo, ShowResultData, RawEnvelope } from './DeviceLinkTypes';

export interface TestCaseResult {
  name: string;
  pass: boolean;
  detail: string;
}

class CapturingSink implements SessionSink {
  sent: string[] = [];
  states: LinkState[] = [];
  peers: PeerInfo[] = [];
  logs: string[] = [];
  disconnectCount: number = 0;

  send(text: string): void {
    this.sent.push(text);
  }

  onState(state: LinkState): void {
    this.states.push(state);
  }

  onPeer(peer: PeerInfo): void {
    this.peers.push(peer);
  }

  onDisconnect(): void {
    this.disconnectCount = this.disconnectCount + 1;
  }

  onLog(line: string): void {
    this.logs.push(line);
  }

  lastState(): string {
    return this.states.length === 0 ? 'none' : this.states[this.states.length - 1];
  }

  /** 从后往前找第一条 err 帧的 code */
  lastErrCode(): string {
    for (let i = this.sent.length - 1; i >= 0; i--) {
      const text: string = this.sent[i];
      if (text.indexOf('"t":"err"') < 0) {
        continue;
      }
      const match: RegExpMatchArray | null = text.match(/"code":"([A-Z_]+)"/);
      if (match !== null) {
        return match[1];
      }
    }
    return '';
  }

  sentTypes(): string[] {
    const types: string[] = [];
    for (let i = 0; i < this.sent.length; i++) {
      const env: RawEnvelope | null = DeviceLinkSelfTest.parse(this.sent[i]);
      types.push(env === null || env.t === undefined ? '?' : env.t);
    }
    return types;
  }
}

/** 向量：完整 hello_ack（含 UUID 形态 event_id） */
const HELLO_ACK: string =
  '{"v":1,"t":"hello_ack","m":"a1b2c3d4","d":{"proto":[1],"fw":"passport-pilot/6de97c3",' +
    '"short_id":"defc","entry_url":"https://api.szbolent.com/j/9f3c2a71-5b8e-4d60-9a12-7e4f1c8b3d05?short_id=defc",' +
    '"screen":{"w":240,"h":320},"keys":3,"psram":false}}\n';

/** 向量：result_show（含中文，用于 UTF-8 跨片验证） */
const RESULT_SHOW: string =
  '{"v":1,"t":"result_show","m":"e5f60718","d":{"kind":"jobfair.checkin","status":"ok",' +
    '"headline":"签到成功","lines":["09:42 入场","今日 3 个匹配岗位"],"ttl_s":120}}\n';

export class DeviceLinkSelfTest {
  static run(): TestCaseResult[] {
    const cases: TestCaseResult[] = [];
    cases.push(DeviceLinkSelfTest.caseSingleWrite());
    cases.push(DeviceLinkSelfTest.caseTwentyByteChunks());
    cases.push(DeviceLinkSelfTest.caseUtf8Split());
    cases.push(DeviceLinkSelfTest.caseTwoFramesOneWrite());
    cases.push(DeviceLinkSelfTest.caseFrameTooLarge());
    cases.push(DeviceLinkSelfTest.casePartialTimeout());
    cases.push(DeviceLinkSelfTest.caseUnknownType());
    cases.push(DeviceLinkSelfTest.caseNotReady());
    cases.push(DeviceLinkSelfTest.caseProtoUnsupported());
    cases.push(DeviceLinkSelfTest.caseBadJson());
    cases.push(DeviceLinkSelfTest.caseHappyPath());
    cases.push(DeviceLinkSelfTest.caseResultLimits());
    return cases;
  }

  static parse(text: string): RawEnvelope | null {
    try {
      return JSON.parse(text) as RawEnvelope;
    } catch (error) {
      return null;
    }
  }

  /** 诊断用：把 hello_ack 的关键字段摊平成一行，便于失败时定位 */
  private static describe(text: string): string {
    const env: RawEnvelope | null = DeviceLinkSelfTest.parse(text);
    if (env === null) {
      return 'parse null';
    }
    const t: string = env.t === undefined ? '?' : env.t;
    const v: string = env.v === undefined ? '?' : `${env.v}`;
    const id: string = env.m === undefined ? '?' : env.m;
    return `v=${v},t=${t},m=${id},len=${text.length}`;
  }

  private static ok(name: string, detail: string): TestCaseResult {
    const r: TestCaseResult = { name: name, pass: true, detail: detail };
    return r;
  }

  private static bad(name: string, detail: string): TestCaseResult {
    const r: TestCaseResult = { name: name, pass: false, detail: detail };
    return r;
  }

  /** 1. 单次写完整帧 */
  private static caseSingleWrite(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    const batch = codec.push(FrameCodec.encode(HELLO_ACK), 1000);
    if (batch.frames.length !== 1) {
      return DeviceLinkSelfTest.bad('单帧完整', `期望 1 帧，实际 ${batch.frames.length}`);
    }
    const env = DeviceLinkSelfTest.parse(batch.frames[0]);
    if (env === null || env.t !== 'hello_ack') {
      return DeviceLinkSelfTest.bad('单帧完整', '解析出的类型不是 hello_ack');
    }
    return DeviceLinkSelfTest.ok('单帧完整', '1 帧 / t=hello_ack');
  }

  /** 2. 切成 20 字节连续写入 */
  private static caseTwentyByteChunks(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    const bytes: Uint8Array = FrameCodec.encode(RESULT_SHOW);
    const frames: string[] = [];
    let now: number = 1000;
    for (let offset = 0; offset < bytes.length; offset = offset + 20) {
      const end: number = Math.min(offset + 20, bytes.length);
      const chunk: Uint8Array = bytes.slice(offset, end);
      const batch = codec.push(chunk, now);
      for (let i = 0; i < batch.frames.length; i++) {
        frames.push(batch.frames[i]);
      }
      now = now + 10;
    }
    if (frames.length !== 1) {
      return DeviceLinkSelfTest.bad('20 字节碎片', `期望 1 帧，实际 ${frames.length}，残留 ${codec.pendingBytes()}`);
    }
    if (frames[0].length !== RESULT_SHOW.length - 1) {
      return DeviceLinkSelfTest.bad('20 字节碎片', '重组长度与原文不一致');
    }
    return DeviceLinkSelfTest.ok('20 字节碎片', `${bytes.length}B 切成 ${Math.ceil(bytes.length / 20)} 片后重组一致`);
  }

  /** 3. 中文字符跨片 */
  private static caseUtf8Split(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    const bytes: Uint8Array = FrameCodec.encode(RESULT_SHOW);
    const frames: string[] = [];
    let now: number = 1000;
    for (let offset = 0; offset < bytes.length; offset = offset + 20) {
      const end: number = Math.min(offset + 20, bytes.length);
      const batch = codec.push(bytes.slice(offset, end), now);
      for (let i = 0; i < batch.frames.length; i++) {
        frames.push(batch.frames[i]);
      }
      now = now + 5;
    }
    if (frames.length !== 1) {
      return DeviceLinkSelfTest.bad('UTF-8 跨片', `期望 1 帧，实际 ${frames.length}`);
    }
    if (frames[0].indexOf('签到成功') < 0) {
      return DeviceLinkSelfTest.bad('UTF-8 跨片', '中文被破坏，未找到「签到成功」');
    }
    if (frames[0].indexOf('\uFFFD') >= 0) {
      return DeviceLinkSelfTest.bad('UTF-8 跨片', '出现替换字符 U+FFFD');
    }
    return DeviceLinkSelfTest.ok('UTF-8 跨片', '中文完整，无替换字符');
  }

  /** 4. 一次写入含两帧 */
  private static caseTwoFramesOneWrite(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    const two: string =
      '{"v":1,"t":"ping","m":"00000001","d":{}}\n{"v":1,"t":"ping","m":"00000002","d":{}}\n';
    const batch = codec.push(FrameCodec.encode(two), 1000);
    if (batch.frames.length !== 2) {
      return DeviceLinkSelfTest.bad('两帧一次写', `期望 2 帧，实际 ${batch.frames.length}`);
    }
    return DeviceLinkSelfTest.ok('两帧一次写', '2 帧');
  }

  /** 5. 超长帧 */
  private static caseFrameTooLarge(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    let big: string = '{"v":1,"t":"result_show","m":"deadbeef","d":{"pad":"';
    while (big.length < 1100) {
      big = big + 'x';
    }
    const batch = codec.push(FrameCodec.encode(big), 1000);
    if (batch.frames.length !== 0) {
      return DeviceLinkSelfTest.bad('超长帧', '不应产出任何帧');
    }
    if (batch.errors.length === 0 || batch.errors[0] !== LinkErrCode.FRAME_TOO_LARGE) {
      return DeviceLinkSelfTest.bad('超长帧', '未报 FRAME_TOO_LARGE');
    }
    if (codec.pendingBytes() !== 0) {
      return DeviceLinkSelfTest.bad('超长帧', `缓冲未清空，残留 ${codec.pendingBytes()}`);
    }
    return DeviceLinkSelfTest.ok('超长帧', 'FRAME_TOO_LARGE 且缓冲清空');
  }

  /** 6. 半帧超时 */
  private static casePartialTimeout(): TestCaseResult {
    const codec: FrameCodec = new FrameCodec();
    codec.push(FrameCodec.encode('{"v":1,"t":"pi'), 1000);
    if (codec.pendingBytes() === 0) {
      return DeviceLinkSelfTest.bad('半帧超时', '半帧未被缓存');
    }
    const expiredEarly: boolean = codec.expireIfStale(2000);
    if (expiredEarly) {
      return DeviceLinkSelfTest.bad('半帧超时', '未到 2000ms 就丢弃了');
    }
    const expired: boolean = codec.expireIfStale(3000);
    if (!expired || codec.pendingBytes() !== 0) {
      return DeviceLinkSelfTest.bad('半帧超时', '超时后未丢弃');
    }
    const batch = codec.push(FrameCodec.encode('{"v":1,"t":"ping","m":"00000009","d":{}}\n'), 3500);
    if (batch.frames.length !== 1) {
      return DeviceLinkSelfTest.bad('半帧超时', '丢弃后半帧后无法解析新帧');
    }
    return DeviceLinkSelfTest.ok('半帧超时', '2000ms 丢弃 / 新帧仍可解析');
  }

  /** 7. 未知类型 */
  private static caseUnknownType(): TestCaseResult {
    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    session.handleFrame('{"v":1,"t":"nope","m":"00000003","d":{}}', 1100);
    if (sink.lastErrCode() !== LinkErrCode.UNKNOWN_TYPE) {
      return DeviceLinkSelfTest.bad('未知类型', `err.code=${sink.lastErrCode()}`);
    }
    if (sink.disconnectCount !== 0) {
      return DeviceLinkSelfTest.bad('未知类型', '不应断开');
    }
    return DeviceLinkSelfTest.ok('未知类型', 'UNKNOWN_TYPE 且不断连');
  }

  /** 8. 未握手就发 result_show */
  private static caseNotReady(): TestCaseResult {
    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    session.handleFrame(RESULT_SHOW.slice(0, RESULT_SHOW.length - 1), 1100);
    if (sink.lastErrCode() !== LinkErrCode.NOT_READY) {
      return DeviceLinkSelfTest.bad('未握手', `err.code=${sink.lastErrCode()}`);
    }
    return DeviceLinkSelfTest.ok('未握手', 'NOT_READY');
  }

  /** 9. 协议版本不交集（先证明同形态 proto[1] 可握手，避免因解析错误而假通过） */
  private static caseProtoUnsupported(): TestCaseResult {
    const okSink: CapturingSink = new CapturingSink();
    const okSession: DeviceLinkSession = new DeviceLinkSession(okSink);
    okSession.onConnected(1000);
    okSession.handleFrame(
      '{"v":1,"t":"hello_ack","m":"00000004","d":{"proto":[1],"fw":"fw/x","short_id":"defc",' +
        '"entry_url":"","screen":{"w":240,"h":320},"keys":3,"psram":false}}',
      1050
    );
    if (okSession.getState() !== LinkState.BOUND) {
      return DeviceLinkSelfTest.bad('版本不交集', `对照组 proto[1] 未握手，状态=${okSession.getState()}`);
    }

    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    session.handleFrame(
      '{"v":1,"t":"hello_ack","m":"00000005","d":{"proto":[2],"fw":"fw/x","short_id":"defc",' +
        '"entry_url":"","screen":{"w":240,"h":320},"keys":3,"psram":false}}',
      1100
    );
    if (sink.lastErrCode() !== LinkErrCode.PROTO_UNSUPPORTED) {
      return DeviceLinkSelfTest.bad('版本不交集', `err.code=${sink.lastErrCode()}`);
    }
    if (sink.disconnectCount !== 1) {
      return DeviceLinkSelfTest.bad('版本不交集', `期望断开 1 次，实际 ${sink.disconnectCount}`);
    }
    return DeviceLinkSelfTest.ok('版本不交集', 'proto[1] 握手 / proto[2] PROTO_UNSUPPORTED 且断开');
  }

  /** 10. 非法 JSON */
  private static caseBadJson(): TestCaseResult {
    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    session.handleFrame('{not json}', 1100);
    if (sink.lastErrCode() !== LinkErrCode.BAD_JSON) {
      return DeviceLinkSelfTest.bad('非法 JSON', `err.code=${sink.lastErrCode()}`);
    }
    return DeviceLinkSelfTest.ok('非法 JSON', 'BAD_JSON');
  }

  /** 11. 完整顺利路径：hello → hello_ack → result_show → result_ack */
  private static caseHappyPath(): TestCaseResult {
    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    const types: string[] = sink.sentTypes();
    if (types.length !== 1 || types[0] !== 'hello') {
      return DeviceLinkSelfTest.bad('顺利路径', `首帧应为 hello，实际 ${types.join(',')}`);
    }
    session.handleFrame(HELLO_ACK.slice(0, HELLO_ACK.length - 1), 1200);
    if (session.getState() !== LinkState.BOUND) {
      return DeviceLinkSelfTest.bad('顺利路径',
        `握手后状态=${session.getState()} err=${sink.lastErrCode()} ` +
          `解析=${DeviceLinkSelfTest.describe(HELLO_ACK.slice(0, HELLO_ACK.length - 1))} ` +
          `日志=${sink.logs.length}`);
    }
    if (sink.peers.length !== 1 || sink.peers[0].shortId !== 'defc') {
      return DeviceLinkSelfTest.bad('顺利路径', 'short_id 未正确缓存');
    }
    const data: ShowResultData = {
      kind: 'jobfair.checkin',
      status: 'ok',
      headline: '签到成功',
      lines: ['09:42 入场', '今日 3 个匹配岗位'],
      ttl_s: 120
    };
    const err: string = session.sendResult(data);
    if (err !== '') {
      return DeviceLinkSelfTest.bad('顺利路径', `sendResult 拒绝：${err}`);
    }
    if (session.getState() !== LinkState.SHOWING) {
      return DeviceLinkSelfTest.bad('顺利路径', `下发后状态=${session.getState()}`);
    }
    session.handleFrame('{"v":1,"t":"result_ack","m":"00000003","d":{"shown":true}}', 1300);
    if (session.getState() !== LinkState.BOUND) {
      return DeviceLinkSelfTest.bad('顺利路径', `ack 后状态=${session.getState()}`);
    }
    return DeviceLinkSelfTest.ok('顺利路径', 'CONNECTED→BOUND→SHOWING→BOUND');
  }

  /** 12. result_show 渲染限制 */
  private static caseResultLimits(): TestCaseResult {
    const sink: CapturingSink = new CapturingSink();
    const session: DeviceLinkSession = new DeviceLinkSession(sink);
    session.onConnected(1000);
    session.handleFrame(HELLO_ACK.slice(0, HELLO_ACK.length - 1), 1200);

    const tooLong: ShowResultData = {
      kind: 'jobfair.checkin',
      status: 'ok',
      headline: '这是一个明显超过二十四个字符限制的标题文本内容用于验证拦截',
      lines: [],
      ttl_s: 60
    };
    if (session.sendResult(tooLong) === '') {
      return DeviceLinkSelfTest.bad('渲染限制', '超长 headline 未被拦截');
    }

    const tooManyLines: ShowResultData = {
      kind: 'jobfair.checkin',
      status: 'ok',
      headline: 'ok',
      lines: ['1', '2', '3', '4'],
      ttl_s: 60
    };
    if (session.sendResult(tooManyLines) === '') {
      return DeviceLinkSelfTest.bad('渲染限制', '超量 lines 未被拦截');
    }

    const badTtl: ShowResultData = {
      kind: 'jobfair.checkin',
      status: 'ok',
      headline: 'ok',
      lines: ['1'],
      ttl_s: 5
    };
    if (session.sendResult(badTtl) === '') {
      return DeviceLinkSelfTest.bad('渲染限制', 'ttl 越界未被拦截');
    }

    const badKind: ShowResultData = {
      kind: 'resume.detail',
      status: 'ok',
      headline: 'ok',
      lines: ['1'],
      ttl_s: 60
    };
    if (session.sendResult(badKind) === '') {
      return DeviceLinkSelfTest.bad('渲染限制', '未知 kind 未被拦截');
    }
    return DeviceLinkSelfTest.ok('渲染限制', 'headline/lines/ttl/kind 四类越界均被拦截');
  }
}
