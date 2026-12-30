# 设备域 vs 场景域边界登记表（初稿）

> 版本：v0.1-draft · 2026-12-29 初稿 / 2026-12-30 取证复核 · 状态：**Proposed（待双方确认）**
> 适用范围：`ImartOS`、`ai-passport-pilot`、`m5stack-cores3-lite`、`PlanetX-harmony`、`looma-zervi`、`zervi-rust`、`YeDall`（设备域）
> 关联文档：`ImartOS/docs/device-link-v1.md`（BLE 链路真源）、`ImartOS/docs/device-link-device-auth.md`（v1.2 Draft）、`GenzLTD/docs` ADR 0013（跨系统隔离边界）、ADR 0015（契约对拍）
> 说明：本文件是**边界登记草稿**，用于团队逐项确认；确认后再按「变更流程」升为正式口径。未经确认的条目以「待确认」标注。

## 1. 为什么需要它

`device-link-v1` 解决了「设备 ↔ 鸿蒙伴侣」的短链协议；后续 v1.2 的 `challenge/pubkey/bind` 与场景侧 `jobfair-checkin-v1` 同时落地时，如果边界不清，会出现三类问题：

1. 同一能力有两个实现（例如 looma 与 YeDall 都做设备绑定/凭证校验）；
2. 同一字段有两个 owner（例如 `entry_url` 由两边都能签发）；
3. 网关 fallback 把新接口错转（例如 `/v1/device-link/bind` 落到 looma 变 404/502）。

本表的目标是让每个**能力、接口、字段、数据、契约**都有且只有一个归属与负责人。

## 2. 边界判据（归属争议时按此裁定）

对任何能力 / 字段依次回答：

| # | 判据 | 归「常驻设备域（YeDall）」 | 归「场景域（looma-zervi）」 |
|---|---|---|---|
| Q1 | 去掉具体场景（jobfair）后是否仍有意义？ | 有 | 无 |
| Q2 | 是否依赖用户授权、业务规则或场景状态？ | 否（或仅设备身份） | 是 |
| Q3 | 谁签发、谁校验、谁持久化？ | 三者同属 YeDall | 三者同属 looma |
| Q4 | 移除设备后该功能是否成立？ | 不成立 | 成立 |

补充红线：**手机是场景入口，设备不发网络请求**；设备只持有 `short_id`、`entry_url`、固件版本并展示摘要，任何「设备直连云端查签到/查绑定」的方案不予接受。

## 3. 角色域定义

| 域 / 层 | 代表仓/服务 | 职责 | 不负责 |
|---|---|---|---|
| BLE 链路层（协议真源） | `ImartOS`、`ai-passport-pilot`、`m5stack-cores3-lite`、`PlanetX-harmony` | 设备 ↔ 手机短链协议、状态机、分帧、常量与向量 | 云端业务、设备凭证签发、场景规则 |
| 常驻设备域 | `YeDall`（`iot-device-service` 等） | 设备身份/凭证、`bind/unbind`、设备注册与影子、OTA、BluFi 配网、设备侧安全校验 | jobfair 业务、用户简历/授权、签到结果内容 |
| 场景域 | `looma-zervi` | 用户账号/授权/同意、jobfair 事件/预约/企业/岗位/签到、`entry_url` 签发与 `/j/<event_id>` 落地页、`result_show` 内容来源 | 设备私钥/凭证、设备注册/影子、OTA |
| 网关层 | `zervi-rust`（api-gateway） | 路由转发、CORS、链路追踪；按前缀分流并保留完整 path+query | 业务逻辑、鉴权裁决（用户 token 由 looma 校验，设备凭证由 YeDall 校验） |
| 鸿蒙 App | `ImartOS` / `PlanetX-harmony` | BLE central、用户登录/授权、调用场景域、拼装并下发 `result_show` | 设备身份签发、场景后端存储 |

## 4. 能力 / 接口归属表

| 能力 | 接口 / 入口 | 归属 | 状态（2026-12-30 本地取证） | 依赖 / 备注 |
|---|---|---|---|---|
| BLE 扫描/连接/MTU/hello/ping | `device-link-v1`（无 HTTP） | BLE 链路层（真源 `ImartOS`） | v1.1 已实现，四仓门禁 97/97 | 真机验收见 `device-link-ble-acceptance.md` |
| 结果展示 | BLE `result_show/result_ack` | BLE 链路层（真源 `ImartOS`） | v1.1 已实现 | 内容来源于场景域结果摘要 |
| 设备凭证 / 绑定（v1.2） | `POST /v1/device-link/bind`（`challenge/pubkey`） | **常驻设备域 YeDall** | Draft，未实现；本地 YeDall 无该路由 | 依赖 ADR 0017 OQ2/D3、ADR 0015 版本 Amendment；本期 v1.1 不发布 |
| 设备注册/影子/OTA/BluFi | YeDall `iot-device-service` 既有接口 | 常驻设备域 YeDall | YeDall 已有服务骨架 | 不承载场景字段 |
| jobfair 事件/成员/企业/撮合 | `/v1/jobfair/events`、`/events/<id>/members`、`/events/<id>/companies`、`/events/<id>/fit` | **场景域 looma-zervi** | 已实现，jobfair 合同测试通过 | 本地需 `JOBFAIR_ENABLED=true` |
| jobfair 签到 | `jobfair-checkin-v1`（契约已定；路径为 `POST /v1/jobfair/check-in` 与 `POST /v1/jobfair/check-in/visitor`） | **场景域 looma-zervi** | **已实现**：`backend/src/api/routes/jobfair_event_routes.py` 注册 `/check-in`(L505)、`/check-in/visitor`(L554)、`/passport/bind`(L630)、`/passport/revoke`(L749)、`/passport/view`(L818)；契约见 `ai-passport-pilot/contracts/jobfair-checkin-v1.json`（状态 `implemented_deployed`，106 于 2026-12-25 部署验证） | 本地合同测试 `test_jobfair_contract.py` 13 passed |
| `entry_url` 签发 | 由 looma 在活动/设备配置时生成 `https://api.szobolent.com/j/<event_id>?short_id=<short_id>` | **场景域 looma-zervi** | **部分**：落地页与签到链路已实现；`entry_url` 签发未单独成路由（随活动/设备配置写入） | 写入设备走配网/烧录配置，不经运行时 API |
| `entry_url` 落地页 | `GET /j/<event_id>?short_id=<short_id>` | **场景域 looma-zervi** | **已实现**：`backend/src/api/routes/jobfair_landing_routes.py:119` 注册 `/j/<event_id>`；`backend/src/app.py:365` 挂根路径，优先于 SPA 兜底 | 手机侧打开后完成登录/授权/签到 |
| jobfair 结果摘要 | 场景接口返回，App 组装 BLE `result_show` | 内容归 looma；传输归 BLE 层 | v1.1 示例可用 | 禁止携带 token/简历/学校/专业/性别/年级/头像 |

## 5. 字段归属表

| 字段 | 定义 / 格式 owner | 存储 owner | 谁消费 | 约束 |
|---|---|---|---|---|
| `short_id` | `ImartOS` 契约（C 类句柄，`^[A-Za-z0-9]{4,32}$`） | 设备本地；looma 可在 URL 查询参数中出现 | 设备、App、looma | **查询句柄，不是凭证**；任何一方不得作为认证依据 |
| `entry_url` | `looma-zervi`（格式含 `event_id`，UUIDv4） | 设备本地（`hello_ack` 上报） | App / 设备 | 空串 = 未配置入口，App 应提示非硬失败；不得由 YeDall 或设备生成 |
| `event_id` | `looma-zervi` | `looma-zervi` | looma、`entry_url` | 只存在于场景域 |
| `pubkey` / `nonce` / `ctx` / 签名 | `YeDall`（v1.2 设备凭证契约） | `YeDall` 设备注册表 | YeDall 校验；looma 如有需要只能调 YeDall 内部接口 | 不进 v1.1 向量；looma 不持久化设备私钥 |
| `fw` | 固件自身版本串（`<project>/<sha>`） | 设备本地 | App / 运维 | 设备持久化允许项 |
| `kind` / `status` / `headline` / `lines` / `ttl_s` | `ImartOS` BLE 契约（与 `jobfair-checkin-v1` 黑名单一致） | 不持久化（展示后按 TTL 失效） | 设备屏幕 | 长度/TTL/枚举见 `device-link-v1.md` §3.3 |
| 用户 token / 同意 / 简历 / 学校等 | `looma-zervi`（用户域） | looma 后端 | App 调 looma 时使用 | **绝不进入任何 BLE 帧、设备存储或 YeDall** |

## 6. 依赖方向与数据边界

```
ImartOS / PlanetX-harmony（手机）
        │ BLE（device-link-v1，v1.1）
        ▼
Passport 固件（无网络，哑终端）
        ▲
        │ 用户操作 / result_show 摘要
        │
手机 ──HTTPS──► zervi-rust api-gateway ──┬─ /v1/device-link/* ─► YeDall iot-device-service（常驻设备域）
                                          ├─ /v1/jobfair/*、/j/* ─► looma-zervi（场景域）
                                          └─ 其余 /v1/*（现有）──► 各域服务/looma fallback
```

强制约束：

1. **依赖单向**：`looma → YeDall`（如需验设备绑定，走服务间调用 + 服务 token），YeDall **不得**调用 looma 的业务接口或读 looma 数据库。
2. **不共享数据库、不跨仓 SQL**：跨域一致只走 API/事件。已有支付侧 looma(SQLite) 与 gateway(PG) 不同步是先例，不复制到设备/jobfair 域。
3. **鉴权不跨域**：用户 JWT/授权/同意只在 looma 校验；设备签名/challenge 只在 YeDall 校验；网关不做业务鉴权裁决。
4. **错误归属**：域内错误码各自定义并稳定；网关只产生传输层错误。故障排障按「谁返回谁负责」。
5. **配置与密钥分离**：YeDall 与 looma 各自 `.env`/secret 不互通；跨域服务凭据单独配置。

## 7. 契约真源与版本

| 契约 | 真源位置 | 消费方 | 向量/夹具 | 备注 |
|---|---|---|---|---|
| `device-link-v1`（BLE） | `ImartOS/docs/device-link-v1.md` + `device-link-v1.vectors.json` | 4 仓（ImartOS / ai-passport / m5 / PlanetX） | `check_device_link_contract.py --require-all`（当前 **97 checks**，仅 `ai-passport` 有向量副本）；加 `--require-vectors` 则为 99 checks，并把 m5/PlanetX 缺副本判为失败 | 当前 v1.1；任何改动先改 ImartOS 再同步副本 |
| `device-link-bind`（v1.2 云端设备凭证/绑定） | **建议 `YeDall` 仓内契约目录**（待确认文件名/路径） | YeDall、zervi-rust、ImartOS/PlanetX（v1.2 时） | 待补 | Draft；在 ADR 0017 OQ2/D3 与 ADR 0015 Amendment 裁定前不合并、不阻塞 v1.1 |
| `jobfair-checkin-v1` | **已存在**：`ai-passport-pilot/contracts/jobfair-checkin-v1.json`（状态 `implemented_deployed`） | looma、zervi-rust、App | 该文件本身即契约 | **不要在 `looma-zervi/contracts/` 另建副本**——那会制造第二真源。若确需迁到 looma，须按「原样拷贝 + 删除旧副本 + 在本 ADR 追加 Amendment」三步走（见 §7 规则） |

规则：一份契约只有一个真源仓；跨仓只做**原样拷贝/生成夹具**，不得各自改写；字段归属写在真源契约的「字段归属」小节，场景契约不得引入设备凭证类型。

## 8. 变更流程

1. **先改真源**：涉及契约的改动先在对应真源仓合入（BLE 在 ImartOS；设备凭证在 YeDall；签到/entry_url 在 looma）。
2. **同步消费方**：同步向量/夹具与常量副本，跑各域测试与四仓门禁（`--require-all`，任一消费仓缺席/漂移红）。
3. **网关路由**：新增前缀必须先在 zervi-rust 显式注册归属域，不得依赖 fallback；`/v1/device-link/*` 不得落 looma，`/v1/jobfair/*`、`/j/*` 不得落 YeDall。
4. **PR 约定**：每个 PR 注明契约版本（当前 `device-link-v1` v1.1）与真源 commit；跨域 PR 附两边确认记录与对拍结果。
5. **版本与兼容**：只增不删；破坏性变更升主版本；v1.2 Draft 分支不合入 v1.1 发布线。
6. **边界争议**：先按 §2 四问判定；仍不决的记入本文件「待确认项」，不各自实现两套。

## 9. 验收与责任划分

| 验收项 | 负责方 | 判据 |
|---|---|---|
| BLE 链路 / hello / result_show / ping / 隐私红线 | 华为侧（ImartOS + C3/S3 固件） | `device-link-ble-acceptance.md` 真机清单；日志与画面一致 |
| jobfair 签到 / 事件 / entry_url 落地 | looma-zervi | 场景契约测试 + 真机可完成签到并返回摘要 |
| device-link/bind / 设备凭证 | YeDall（v1.2） | 设备域契约测试；v1.2 裁定后验收 |
| 网关分流 | zervi-rust | `/v1/device-link/*`→YeDall、`/v1/jobfair/*` 与 `/j/*`→looma，各前缀 2xx/4xx 归属正确（**当前 `device-link` 前缀无显式路由，靠 fallback，尚未满足**） |
| 客户端 device-link v1 client 与入口页 | PlanetX-harmony | 自测使用权威向量；构建通过 |

## 10. 待团队确认项（逐项回复确认/异议）

| # | 待确认问题 | 本稿建议 | 确认方 |
|---|---|---|---|
| C1 | 设备凭证/绑定（v1.2 `POST /v1/device-link/bind`）归属 | 归 YeDall `iot-device-service` | YeDall、looma、ImartOS |
| C2 | `jobfair-checkin-v1`、签到接口、`entry_url` 签发与 `/j/<event_id>` 落地页归属 | 归 looma-zervi（**签到接口与落地页已实现**，本次只需确认归属口径） | looma、zervi-rust、ImartOS |
| C3 | 两份云端契约的真源路径 | `device-link-bind` → 建议 YeDall 仓内契约目录（该契约尚未存在，需新建）；`jobfair-checkin-v1` → **真源已在 `ai-passport-pilot/contracts/`，建议保持单点**；如要迁到 `looma-zervi/contracts/`，须原样拷贝 + 删旧副本 + 追加 ADR Amendment | YeDall、looma |
| C4 | 网关显式路由分流，取消这两类前缀 fallback | 同意，zervi-rust 排期实现 | zervi-rust |
| C5 | `entry_url` 如何写入设备（配网口令/串口/产线配置） | 场景域签发，产线/配网工具写入；无运行时 API | looma、固件、运维 |
| C6 | 跨域服务间鉴权方式（looma→YeDall 如需要） | 独立服务 token/双向 TLS 二选一，不复用用户 JWT | YeDall、looma |
| C7 | 本期发布范围 | 只发 v1.1；v1.2 Draft 不合并、不阻塞 | 双方 |
| C8 | 各边界负责人（owner）与联调联系人 | 每仓指定一人，写入本表后更新为正式版 | 双方 |

## 11. 当前差距（2026-12-30 本地取证复核）

- 四仓契约门禁：实跑 `check_device_link_contract.py --require-all` = **97 checks, 0 failed, 0 repositories skipped**（2026-12-30 复核）。门禁**当前只对 `ai-passport` 校验向量副本 sha256**；`m5` 与 `PlanetX` 没有向量副本，故不计 checks。⇒ 门禁存在盲区：消费仓缺副本不会被红。已加 `--require-vectors` 开关（**默认关**）可把 m5/PlanetX 的向量副本纳入校验（99 checks）；因两仓尚未提供副本，此时开启会立即变红，故须在「补齐副本」的同一变更里再开启。回归测试见 `tools/test_contract_checker_vectors.py`。
- `PlanetX-harmony`：**完全没有** `docs/device-link-v1.md` 与 `docs/device-link-v1.vectors.json` 副本（不是「已补未提交」——工作区干净，这两个文件不存在）；`.ets` 常量副本在位且门禁通过；`DeviceLinkSelfTest` 仍硬编码用例，未直接读取权威向量；无 CI workflow。
- `looma-zervi`：jobfair 合同测试实跑 `test_jobfair_contract.py` = **13 passed**（另有 `test_jobfair_visitor_checkin.py` 17 passed、`test_jobfair_passport_phase12.py` 16 passed、`test_jobfair_checkin.py` 5 passed）；**签到路由与 `/j/<event_id>` 落地页均已实现**（见 §4）；`jobfair-checkin-v1.json` 契约在 `ai-passport-pilot/contracts/`；本地 SQLite 有 schema drift 警告。
- `zervi-rust`：`/v1/jobfair/*` 当前经 fallback 转发至 looma（实测可达）；**已有** `api-gateway/static/jobfair-checkin.html`（`main.rs:393` 挂 `jobfair_checkin_page`）；**仍无显式 `/v1/device-link/*` 路由**——`main.rs` 全部 route 中 `device-link` 零命中，`/v1/device-link/*` 目前只能落 fallback。
- `YeDall`：本地 `iot-device-service` 无 `device-link/bind` 实现（v1.2 范围内可接受）。
- 固件分支：`ai-passport-pilot` 默认分支 `master` 已在 `06d2ab2`（与远端一致，behind=0）；未合入主线的分支：`feat/badge-short-id-provisioning` 领先 1 提交（`7c4c94c` 串口 `setid/getid` 身份烧录）；`m5stack-cores3-lite` 的 `feat/softap-provisioning` **分支仍在远端**（领先 main 1 提交 `d7a6dd6` SoftAP 配网门户），并非已删除。
- 真机（2026-12-30 本机实测）：
  - **AI Passport（ESP32-C3）**：MAC `20:25:65:03:31:fc`，USB 枚举于 COM5；BLE 广播名 `Passport-A7K2`，`short_id=BP01A7K2`，固件 `passport-pilot/0fcaac1`。主机侧（bleak/WinRT）完成完整链路：
    - 服务发现：`f037f70b-31a1-4734-864f-bf17913f39bc`，特征 `0c289b39-…`(RX) / `02536e6f-…`(TX)；
    - `hello` → `hello_ack`：`{"fw":"passport-pilot/0fcaac1","short_id":"BP01A7K2","entry_url":"","screen":{"w":240,"h":320},"keys":3,"psram":false}`；
    - `ping` → `pong`；
    - `result_show` → `result_ack{"shown":false}`——按 `device-link-v1.md` §3.4，`shown:false` 表示已收到但未渲染（屏幕当时未就绪），属契约允许的正常响应。
    - 另测得 `err{PROTO_UNSUPPORTED}`：缺失 `d.proto` 时的合法拒绝，证明协议版本协商生效。
  - **M5StickS3 网关（ESP32-S3-PICO-1，8MB flash + 8MB PSRAM）**：MAC `1c:e4:cb:63:ab:30`，USB 枚举于 COM4，固件已是 `Passport-HUB1` 多 peer 版本；因未配置 Wi-Fi 停在 SoftAP 配网模式（AP 名 `AI-PASSPORT-AB30`），未进入网关正常态，故**网关侧 BLE 中继与 Wi-Fi 上行本次未验证**。
  - **ai-passport 串口日志本次未抓到**（`read_serial_heartbeat.py` 与裸 pyserial 均读到 0 字节）；上述结论来自 BLE 侧实测，不依赖串口日志。
