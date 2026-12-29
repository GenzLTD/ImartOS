# 设备域 vs 场景域边界登记表（初稿）

> 版本：v0.1-draft · 2026-12-29 · 状态：**Proposed（待双方确认）**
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

| 能力 | 接口 / 入口 | 归属 | 状态（2026-12-29 本地取证） | 依赖 / 备注 |
|---|---|---|---|---|
| BLE 扫描/连接/MTU/hello/ping | `device-link-v1`（无 HTTP） | BLE 链路层（真源 `ImartOS`） | v1.1 已实现，四仓门禁 98/98 | 真机验收见 `device-link-ble-acceptance.md` |
| 结果展示 | BLE `result_show/result_ack` | BLE 链路层（真源 `ImartOS`） | v1.1 已实现 | 内容来源于场景域结果摘要 |
| 设备凭证 / 绑定（v1.2） | `POST /v1/device-link/bind`（`challenge/pubkey`） | **常驻设备域 YeDall** | Draft，未实现；本地 YeDall 无该路由 | 依赖 ADR 0017 OQ2/D3、ADR 0015 版本 Amendment；本期 v1.1 不发布 |
| 设备注册/影子/OTA/BluFi | YeDall `iot-device-service` 既有接口 | 常驻设备域 YeDall | YeDall 已有服务骨架 | 不承载场景字段 |
| jobfair 事件/成员/企业/撮合 | `/v1/jobfair/events`、`/events/<id>/members`、`/events/<id>/companies`、`/events/<id>/fit` | **场景域 looma-zervi** | 已实现，jobfair 合同测试通过 | 本地需 `JOBFAIR_ENABLED=true` |
| jobfair 签到 | `jobfair-checkin-v1`（具体路径待契约确认，建议 `/v1/jobfair/checkin`） | **场景域 looma-zervi** | **缺失**：本地 looma 无签到路由、无 `jobfair-checkin-v1.json` | 需对方补契约与实现 |
| `entry_url` 签发 | 由 looma 在活动/设备配置时生成 `https://api.szbolent.com/j/<event_id>?short_id=<short_id>` | **场景域 looma-zervi** | **缺失**：无签发/配置流程 | 写入设备走配网/烧录配置，不经运行时 API |
| `entry_url` 落地页 | `GET /j/<event_id>?short_id=<short_id>` | **场景域 looma-zervi** | **缺失**：本地实测 404 | 手机侧打开后完成登录/授权/签到 |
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
| `device-link-v1`（BLE） | `ImartOS/docs/device-link-v1.md` + `device-link-v1.vectors.json` | 4 仓（ImartOS / ai-passport / m5 / PlanetX） | `check_device_link_contract.py --require-all`（现在 98 checks，含 PlanetX 向量 sha256） | 当前 v1.1；任何改动先改 ImartOS 再同步副本 |
| `device-link-bind`（v1.2 云端设备凭证/绑定） | **建议 `YeDall` 仓内契约目录**（待确认文件名/路径） | YeDall、zervi-rust、ImartOS/PlanetX（v1.2 时） | 待补 | Draft；在 ADR 0017 OQ2/D3 与 ADR 0015 Amendment 裁定前不合并、不阻塞 v1.1 |
| `jobfair-checkin-v1` | **建议 `looma-zervi/contracts/`**（待确认） | looma、zervi-rust、App | 待补 | 本机未找到该文件，需对方提供现有版本或确认新建 |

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
| 网关分流 | zervi-rust | `/v1/device-link/*`→YeDall、`/v1/jobfair/*` 与 `/j/*`→looma，各前缀 2xx/4xx 归属正确 |
| 客户端 device-link v1 client 与入口页 | PlanetX-harmony | 自测使用权威向量；构建通过 |

## 10. 待团队确认项（逐项回复确认/异议）

| # | 待确认问题 | 本稿建议 | 确认方 |
|---|---|---|---|
| C1 | 设备凭证/绑定（v1.2 `POST /v1/device-link/bind`）归属 | 归 YeDall `iot-device-service` | YeDall、looma、ImartOS |
| C2 | `jobfair-checkin-v1`、签到接口、`entry_url` 签发与 `/j/<event_id>` 落地页归属 | 归 looma-zervi | looma、zervi-rust、ImartOS |
| C3 | 两份云端契约的真源路径 | YeDall 仓内契约目录 / `looma-zervi/contracts/` | YeDall、looma |
| C4 | 网关显式路由分流，取消这两类前缀 fallback | 同意，zervi-rust 排期实现 | zervi-rust |
| C5 | `entry_url` 如何写入设备（配网口令/串口/产线配置） | 场景域签发，产线/配网工具写入；无运行时 API | looma、固件、运维 |
| C6 | 跨域服务间鉴权方式（looma→YeDall 如需要） | 独立服务 token/双向 TLS 二选一，不复用用户 JWT | YeDall、looma |
| C7 | 本期发布范围 | 只发 v1.1；v1.2 Draft 不合并、不阻塞 | 双方 |
| C8 | 各边界负责人（owner）与联调联系人 | 每仓指定一人，写入本表后更新为正式版 | 双方 |

## 11. 当前差距（2026-12-29 本地取证）

- 四仓契约门禁：`97 checks → 98 checks, 0 failed, 0 skipped`（新增 PlanetX 向量副本校验；PlanetX 文档/向量尚未提交）。
- `PlanetX-harmony`：`docs/device-link-v1.md` 与向量副本已补但未提交；`DeviceLinkSelfTest` 仍硬编码用例，未直接读取权威向量；无 CI workflow。
- `looma-zervi`：17 条 jobfair 合同测试通过（13 + 15 passed）；**无签到路由、无 `entry_url` 落地页、无 `jobfair-checkin-v1.json`**；本地 SQLite 有 schema drift 警告。
- `zervi-rust`：`/v1/jobfair/*` 当前经 fallback 转发至 looma（实测可达）；无 `jobfair-checkin.html`；无显式 `/v1/device-link/*` 路由。
- `YeDall`：本地 `iot-device-service` 无 `device-link/bind` 实现（v1.2 范围内可接受）。
- 固件分支：`ai-passport-pilot` 本地 checkout 落后默认分支 5 个 commit（另领先 1 个 `setid/getid`）；`m5stack-cores3-lite` 在已删除的 `feat/softap-provisioning` 分支（领先 main 1 个 SoftAP commit）。
- 真机：`devecocli device list` 无已连接鸿蒙真机。
