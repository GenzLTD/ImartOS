/**
 * HealthProbe —— 后端连通性探测
 *
 * 仅用于联调期确认「模拟器 → 宿主机 Docker」链路是否通。
 * 业务侧的 HTTP 客户端会单独实现，这里刻意保持最小：发一次 GET，取状态码与正文。
 */

import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'HealthProbe';
const DOMAIN = 0x0002;
const TIMEOUT_MS = 5000;

export interface ProbeResult {
  ok: boolean;
  status: number;
  detail: string;
}

export class HealthProbe {
  /** 探测 <baseUrl><path>，默认路径 /health */
  static async check(baseUrl: string, path: string): Promise<ProbeResult> {
    const url: string = `${baseUrl}${path}`;
    const request: http.HttpRequest = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      connectTimeout: TIMEOUT_MS,
      readTimeout: TIMEOUT_MS,
      expectDataType: http.HttpDataType.STRING
    };
    try {
      const response: http.HttpResponse = await request.request(url, options);
      const status: number = response.responseCode;
      let detail: string = '';
      if (typeof response.result === 'string') {
        detail = response.result;
      }
      const ok: boolean = status >= 200 && status < 300;
      hilog.info(DOMAIN, TAG, 'probe %{public}s -> %{public}d', url, status);
      const result: ProbeResult = {
        ok: ok,
        status: status,
        detail: detail
      };
      return result;
    } catch (error) {
      const message: string = HealthProbe.errorText(error);
      hilog.warn(DOMAIN, TAG, 'probe %{public}s failed: %{public}s', url, message);
      const result: ProbeResult = {
        ok: false,
        status: 0,
        detail: message
      };
      return result;
    } finally {
      request.destroy();
    }
  }

  private static errorText(error: Object): string {
    if (error instanceof Error) {
      return error.message;
    }
    return String(error);
  }
}
