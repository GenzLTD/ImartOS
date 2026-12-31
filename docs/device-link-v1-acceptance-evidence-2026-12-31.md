# device-link v1.1 验收证据（2026-12-31，华为机侧）

> 状态：验收证据归档；对应 `device-link-v1` v1.1。  
> 机器：华为机（Huawei Windows）；鸿蒙真机 `HUAWEI Mate 60 Pro`（Serial `23E0224625013901`）。

## 1. 硬件与固件版本（本轮统一后）

| 设备 | 串口/地址 | 身份 / 固件 | 状态 |
|---|---|---|---|
| 牌机 1（ESP32-C3） | COM5 / BLE `20:25:65:03:31:fe` | `BP01A7K2`；`ai-passport-pilot@188e9f8` | 在线，hub `state=3` |
| 牌机 2（ESP32-C3） | COM6 / BLE `20:25:65:03:48:86` | `BP02C9M4`；`ai-passport-pilot@188e9f8` | 在线，hub `state=3` |
| 牌机 3（ESP32-C3） | COM7 / BLE `98:c3:77:f4:3d:da` | `BP03F6P8`；`ai-passport-pilot@188e9f8` | 在线，hub `state=3`（换新牌后全量擦除烧录 + `setid`） |
| 组网网关 hub | COM4 / `Passport-HUB1` | `m5stack-cores3-lite@16c4054`（本轮由 main 重新构建并上传） | `peers=3/3`，`wifi=WL_CONNECTED` |
| 鸿蒙真机 | `23E0224625013901` | `ImartOS`（本机 main + `passport/view` host 优先 106 改动） | 已安装运行 |

- 三台牌机均确认启动输出：`App version: 188e9f8`、`Compile time: Dec 31 2026 21:07:43`；`short_id` 与广播名分别为：
  - `BP01A7K2` → `Passport-A7K2`
  - `BP02C9M4` → `Passport-C9M4`
  - `BP03F6P8` → `Passport-F6P8`
- hub `base = http://106.52.73.17`（本轮双方确认的临时 IP 直连口径；切 `https://api.szbolent.com` 实测现场 WiFi DNS 解析失败，已回退）。
- `defc` 原牌已因 USB-Serial/JTAG OUT 端点异常更换；106 上 `defc` 旧签到记录保留作审计，不再作为对拍牌。

## 2. 106 场景域数据

- 根：`https://api.szbolent.com`
- 场次：`AI Passport 牌机联调专场`，`event_id=86f2ddf4-19e6-48f2-924b-795b489b9c8e`
- `GET /v1/jobfair/passport/view?short_id=<id>` 实测：
  - `BP03F6P8` → 200，`status=已入场·未绑定`，`lines=["13:52 入场"]`
  - `BP01A7K2` → 200，`status=已入场·未绑定`，`lines=["13:50 入场"]`
  - `BP02C9M4` → 200，`status=已入场·未绑定`，`lines=["13:50 入场"]`
  - `defc`（历史）→ 200，`lines=["13:50 入场"]`
  - `ZZZZ9999`（未签到）→ 200，`status=empty`
- 带 `event_id` 查询同样 200；`GET /j/86f2ddf4-...?short_id=BP01A7K2` 200 且页面含“确认入场签到”。
- hub 侧三牌当前 `info` 均为非空摘要（“已入场·未绑定”）。

## 3. BLE 全链路验收（鸿蒙真机）

- 鸿蒙 App 自检：**全部通过（12/12）**。
- 扫描并连接 `Passport-HUB1` → `BOUND`，日志出现 MTU/服务发现/TX notify、`tx: hello`、`rx: hello_ack`。
- 「从后端取结果并下发」：
  - 日志命中 `GET https://api.szbolent.com/v1/jobfair/passport/view?short_id=HUB1` → 200（已优先走 106）。
  - `tx: result_show` → `rx: result_ack {"shown":true}`，状态回到 `BOUND`。
- UI 验证任务 ID：`a2101bdd-6c19-49d2-aa55-f217708273b0`（成功）。
- 说明（双方已确认）：手机连的是 hub，`hello_ack.short_id=HUB1`，106 对 `HUB1` 返回 `empty` 属正常；三牌真实摘要以 hub 路径 B 回灌为准。手机直连单牌（路径 A）需另场验收且该牌不被 hub 占用。
- 排障记录：重建/重启 App 后首次点击连接曾停在 `IDLE`（疑似上一进程 BLE 连接槽未释放），等待约 20 秒重试即成功。

## 4. 本次额外核实

- 四仓门禁 `check_device_link_contract.py --require-all --require-vectors`：在 LF 干净工作树（Mac/CI 等价环境）为 **99 checks, 0 failed, 0 repositories skipped**（`ai-passport` / `m5` / `PlanetX` 向量副本与真源 sha256 `88496b6f04a0` 一致）。
- Windows 行尾注意：`PlanetX-harmony@feat/device-link-cloud-view-and-vectors` 的 `.gitattributes` 已补（`6677797`，`docs/device-link-v1.vectors.json text eol=lf`），Windows checkout 假红已修复。
- ImartOS `tools/check_boundary_doc_evidence.py --scope doc`：**99/99 assertions passed**。
- **牌机屏幕现场目视记录**（用户现场确认，未提供照片）：显示 `AI Passport 牌机联调专场 · 入场`、`13:50 入场`、`本场已结束`、`STATUS degraded`、`TTL 120s`；与 106 关场后 `passport/view` 返回（`status=degraded`、`lines=["13:50 入场","本场已结束"]`、`ttl_s=120`）以及串口日志 `verse_app: link display show: AI Passport 牌机联调专场 · 入场` 一致。若审计需要照片，另行补拍。

## 5. 后续（Mac 侧）

- 106 场次已关闭：`POST /v1/jobfair/events/86f2ddf4-19e6-48f2-924b-795b489b9c8e/close` → 200，`status=closed`。
- 本轮记录已回填 `GenzLTD/docs/docs/local-baseline-ledger.md`（`7a6515b` / `docs/local-baseline-ledger` 分支）。
