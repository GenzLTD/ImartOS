/**
 * FrameCodec —— device-link-v1 §2.2 分帧器
 *
 * 规则（与固件侧必须逐条一致）：
 *   1. 帧 = 一个 UTF-8 JSON 对象 + '\n'（0x0A）
 *   2. 单帧上限 1024 字节（含换行）；超限丢弃并报 FRAME_TOO_LARGE
 *   3. 累积缓冲，遇 0x0A 切帧；缓冲达上限仍无终止符 → 丢弃 + 报错
 *   4. 半帧 2000ms 无新增字节 → 丢弃
 *   5. 帧内不得出现裸 '\n'；换行由数组元素表达
 *
 * 纯逻辑：不依赖 BLE、不依赖线程，时间由调用方传入，便于用测试向量驱动。
 */

import { util } from '@kit.ArkTS';
import { MAX_FRAME_BYTES, FRAME_TERMINATOR, PARTIAL_FRAME_TIMEOUT_MS, LinkErrCode } from './DeviceLinkTypes';

export interface FrameBatch {
  frames: string[];
  errors: string[];
}

export class FrameCodec {
  private buffer: number[] = [];
  private lastByteAt: number = 0;

  /** 投入一段字节，返回本次切出的完整帧与协议错误 */
  push(bytes: Uint8Array, nowMs: number): FrameBatch {
    const frames: string[] = [];
    const errors: string[] = [];
    this.lastByteAt = nowMs;

    for (let i = 0; i < bytes.length; i++) {
      const b: number = bytes[i];
      if (b === FRAME_TERMINATOR) {
        const frame: string = this.takeFrame();
        if (frame.length > 0) {
          frames.push(frame);
        }
        continue;
      }
      this.buffer.push(b);
      if (this.buffer.length >= MAX_FRAME_BYTES) {
        this.buffer = [];
        errors.push(LinkErrCode.FRAME_TOO_LARGE);
        break;
      }
    }

    const result: FrameBatch = {
      frames: frames,
      errors: errors
    };
    return result;
  }

  /** 半帧超时检查；调用方周期调用，返回 true 表示刚丢弃了一段半帧 */
  expireIfStale(nowMs: number): boolean {
    if (this.buffer.length === 0) {
      return false;
    }
    if (nowMs - this.lastByteAt >= PARTIAL_FRAME_TIMEOUT_MS) {
      this.buffer = [];
      return true;
    }
    return false;
  }

  /** 残留字节数，供自检与调试断言 */
  pendingBytes(): number {
    return this.buffer.length;
  }

  reset(): void {
    this.buffer = [];
    this.lastByteAt = 0;
  }

  /** 把字符串按 UTF-8 编码后整体喂入（自检与发送侧复用） */
  static encode(text: string): Uint8Array {
    const encoder: util.TextEncoder = new util.TextEncoder();
    return encoder.encodeInto(text);
  }

  private takeFrame(): string {
    if (this.buffer.length === 0) {
      return '';
    }
    const bytes: Uint8Array = new Uint8Array(this.buffer.length);
    for (let i = 0; i < this.buffer.length; i++) {
      bytes[i] = this.buffer[i];
    }
    this.buffer = [];
    if (bytes.length >= MAX_FRAME_BYTES) {
      return '';
    }
    const decoder: util.TextDecoder = new util.TextDecoder('utf-8');
    return decoder.decodeToString(bytes);
  }
}
