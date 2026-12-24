# device-link-v1 — 设备 ↔ 鸿蒙伴侣 短链协议

> 版本：v1.1 · 2026-12-22 · 状态：已实现（真机握手/下发验收通过）
> 唯一真源：本文件位于 `ImartOS/docs/device-link-v1.md`，其它仓以**原样拷贝**方式引用，不各自改写。
> 真机验收步骤：见 `ImartOS/docs/device-link-ble-acceptance.md`。
> CI 对拍门禁：`.github/workflows/device-link-contract.yml` 以 `tools/check_device_link_contract.py --require-all` 对拍 ImartOS 与三个消费仓（`ai-passport-pilot` / `m5stack-cores3-lite` / `PlanetX-harmony`），任一仓缺席或常量漂移即红（`GenzLTD/docs` ADR 0015 D5）。

## 0. 为什么需要它

三仓当前的能力缺口不是各自的功能，而是**缺一段共同语言**：

| 仓 | 已有 | 缺 |
|---|---|---|
| `ai-passport-pilot` | 240×320 屏、三键、BSP、`short_id` 概念、事件账本 | 无网络、NFC 是 MOCK、短链协议 |
| `m5stack-cores3-lite` | ESP32-S3 + PSRAM + 触摸屏、PlatformIO 可构建 | 无业务、无协议 |
| `ImartOS` | auth/device/ai 三基址 + 连通性 | 无登录、无扫码/NFC、无设备链路 |

云端契约已经存在（`jobfair-checkin-v1`），**只有"设备 ↔ 手机"这一段没有契约**。本文件只定义这一段，不重新定义云端契约。

## 1. 角色与原则

```
AI Passport (GATT server / 无网络)
        ▲  BLE
        │
ImartOS (GATT client / 有网络)
        │  HTTPS
        ▼
looma-zervi / zervi-rust
```

三条不可协商的原则：

1. **设备是哑的**：Passport 不出网、不持 token、不持简历，只显示 `short_id` + `entry_url` 和手机推来的**摘要**。
2. **`short_id` 是查询句柄，不是凭证**：静态 4~32 位字母数字无法抗克隆，任何一方都不得把 `short_id` 当作认证依据。
3. **手机是唯一的授权点**：登录、同意、入场告知、调用云端，全部在 ImartOS 侧完成。

与 `jobfair-checkin-v1.json` 的 `passport.ntag_allows` / `ntag_forbids` 保持一致，本协议不新增任何"设备可持有"的字段类型。

### 1.1 本文件引入的标识符声明

按 ADR 0014（标识符与 UUID 口径）登记本协议引入的全部标识符及类别，供阶段 1 契约清单引用：

| 标识符 | 形态 | 类别 | 依据 / 边界 |
|---|---|---|---|
| `m`（消息 id） | 8 hex | **C 类 · 业务句柄** | 仅在单次 BLE 连接内唯一，允许回绕，不跨连接、不持久化；不得当全局唯一 ID 或幂等键 |
| `short_id` | 4–32 位字母数字 | **C 类 · 业务句柄** | 查询句柄，非 UUID、非凭证；正则 `^[A-Za-z0-9]{4,32}$` |
| BLE GATT Service/RX/TX UUID | 随机完整 128-bit | **D 类 · 协议常量** | 编译期固定、永不变化；不得套蓝牙基础 UUID 后缀；不适用 v4 版本位要求（ADR 0014 D1 例外）|
| `\n` 分帧终止符 | 0x0A | **D 类 · 协议常量** | 见 §2.2 |
| `err.code` 枚举 | 见 §3.6 | **D 类 · 协议常量** | 新增需升协议版本 |

**本文件不引入 A 类业务 UUID**：`device-link-v1` 里设备身份 = `short_id` + BLE 广播名（`Passport-XXXX`），二者均不可当鉴权依据；如需设备稳定身份，须另立 ADR 定义密钥对/凭证机制，不得复用 `short_id` 或 BLE UUID。

## 2. 传输层

### 2.1 主链路：BLE GATT

| 项 | 约定 |
|---|---|
| 角色 | Passport = peripheral（GATT server）；ImartOS = central（client） |
| Service | 自定义 128-bit UUID：`f037f70b-31a1-4734-864f-bf17913f39bc` |
| RX char | `0c289b39-d3e3-46e2-99e0-a8f1f5a0d555`（write / write-no-response，手机 → 设备） |
| TX char | `02536e6f-96a2-4efb-91ae-d133d27a084e`（notify，设备 → 手机） |

> 三个 UUID 均为**随机生成的完整 128-bit 值**，不得套用蓝牙基础 UUID 后缀 `0000xxxx-0000-1000-8000-00805f9b34fb`（该形态是 Bluetooth SIG 保留给 16-bit 分配号的，自定义 Service 使用会冒充已注册服务并与已分配编号冲突）。按 ADR 0014 D1 例外，它们是 D 类协议常量，不适用 v4 版本位要求。
| MTU | 请求协商 ≥ 128；可用 MTU < 64 时设备回 `err{code:"MTU_TOO_SMALL"}` |
| 设备名 | `Passport-XXXX`（XXXX = short_id 后 4 位大写，仅用于发现，不参与鉴权） |

### 2.2 分帧（关键，两边必须按此实现）

BLE 单次 write 长度受 MTU 限制，**不能假设一条 JSON 一次写完**。因此定义字节流分帧：

- 帧 = 一个 UTF-8 JSON 对象 + 一个 `\n`（0x0A）终止符
- 单帧上限 **1024 字节**（含换行）；超限直接丢弃并回 `err{code:"FRAME_TOO_LARGE"}`
- 接收侧维护累积缓冲：收到字节即追加，遇 `\n` 切出一帧；缓冲超过 1024 仍未见到 `\n` → 清空 + `err`
- 帧内**禁止**出现裸 `\n`；需要换行的文本用数组元素表达
- 半帧超时：**2000ms** 无新增字节 → 丢弃缓冲

> 这条规则让 ESP32-C3（MTU 23，单次 20 字节）和 HarmonyOS 用同一套解析器，不需要为碎片单独做协议分支。

### 2.3 备用链路：NFC / 二维码（单向，无会话）

- 承载内容只有两项：`entry_url` 与 `short_id`
- `entry_url` 对手机是**不透明 URL**；`short_id` 优先从查询参数 `short_id` 取，没有则从独立 NDEF 记录取
- 该链路**不传任何结果**、不建立会话、不参与 §4 状态机

## 3. 消息集（v1 仅 6 种）

所有消息共用信封字段：

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `v` | int | ✅ | 恒为 `1` |
| `t` | string | ✅ | 消息类型，见下 |
| `m` | string | ✅ | 消息 id，发送方生成，8 位十六进制；应答必须回填同值。**仅在单次 BLE 连接内唯一，允许回绕，不跨连接、不持久化**；不得当全局唯一 ID 或幂等键 |
| `d` | object | 视类型 | 载荷 |

### 3.1 `hello`（手机 → 设备）

```json
{"v":1,"t":"hello","m":"a1b2c3d4","d":{"proto":[1],"client":"imartos/0.1.0"}}
```

### 3.2 `hello_ack`（设备 → 手机）

```json
{"v":1,"t":"hello_ack","m":"a1b2c3d4","d":{
  "proto":[1],
  "fw":"passport-pilot/6de97c3",
  "short_id":"defc",
  "entry_url":"https://api.szbolent.com/j/9f3c2a71-5b8e-4d60-9a12-7e4f1c8b3d05?short_id=defc",
  "screen":{"w":240,"h":320},
  "keys":3,
  "psram":false
}}
```

- `short_id` 必须匹配 `^[A-Za-z0-9]{4,32}$`
- `entry_url` 为空字符串表示设备尚未配置入口，手机侧应提示而不是硬失败

### 3.3 `result_show`（手机 → 设备）

手机完成云端调用后，把**摘要**推给设备显示。

```json
{"v":1,"t":"result_show","m":"e5f60718","d":{
  "kind":"jobfair.checkin",
  "status":"ok",
  "headline":"签到成功",
  "lines":["09:42 入场","今日 3 个匹配岗位"],
  "ttl_s":120
}}
```

硬约束：

| 约束 | 值 | 理由 |
|---|---|---|
| 单帧上限 | 1024 字节 | §2.2 |
| `headline` | ≤ 24 个字符 | 240px 宽单行可读 |
| `lines` | ≤ 3 条，每条 ≤ 20 个字符 | 320px 高留出状态栏 |
| `ttl_s` | 30–600 | 过期后设备可回待机 |
| 禁止字段 | token / 简历 / 学校 / 专业 / 性别 / 年级 / 头像原图 | 与 `jobfair-checkin-v1` 黑名单一致 |
| `kind` 枚举 | `jobfair.checkin` / `jobfair.nearby` / `device.status` | 新增需升 v |

### 3.4 `result_ack`（设备 → 手机）

```json
{"v":1,"t":"result_ack","m":"e5f60718","d":{"shown":true}}
```

`shown:false` 表示已收到但屏幕未能显示（如正在播放其它界面），手机侧可稍后重试一次，不得无限重试。

### 3.5 `ping` / `pong`

```json
{"v":1,"t":"ping","m":"00000001","d":{}}
{"v":1,"t":"pong","m":"00000001","d":{}}
```

手机侧 **10s** 空闲发一次，连续 3 次无 `pong` 主动断开。

### 3.6 `err`（双向）

```json
{"v":1,"t":"err","m":"00000002","d":{"code":"MTU_TOO_SMALL","msg":"mtu=23"}}
```

| code | 含义 |
|---|---|
| `PROTO_UNSUPPORTED` | 无共同协议版本 |
| `MTU_TOO_SMALL` | MTU < 64 |
| `FRAME_TOO_LARGE` | 单帧超 1024 |
| `BAD_JSON` | 解析失败 |
| `UNKNOWN_TYPE` | 未知 `t` |
| `NOT_READY` | 状态机不允许（如未 `hello` 就 `result_show`） |
| `BUSY` | 设备正在处理上一条，需重试 |

## 4. 状态机

两侧共用同一张表，任一偏离即为缺陷：

| 状态 | 进入条件 | 允许动作 | 离开条件 |
|---|---|---|---|
| `IDLE` | 上电 / 断开 | 广播 | 手机连接 → `CONNECTED` |
| `CONNECTED` | BLE 已连未握手 | 收 `hello` | 收到合法 `hello` → `BOUND`；10s 无 `hello` → 断开 |
| `BOUND` | 握手完成 | `result_show` / `ping` | 收 `result_show` → `SHOWING`；5s 空闲 → 仍 `BOUND` |
| `SHOWING` | 已渲染摘要 | `result_ack` / `ping` | 回 `result_ack` → `BOUND`；到期 → `BOUND` |
| `FAULT` | 协议错误累计 3 次 | 仅 `err` | 断开重连 |

约束：

- 广播 **60s** 无连接则进入低功耗（具体策略由各固件决定，本协议不规定）
- `hello` 前收到任何非 `hello` 消息 → `err{NOT_READY}`
- 协议版本无交集 → `err{PROTO_UNSUPPORTED}` 后主动断开

## 5. 隐私边界（红线，测试必须覆盖）

| 检查 | 期望 |
|---|---|
| 设备侧存储 | 只允许 `short_id`、`entry_url`、固件版本；不得持久化任何 `result_show` 以外的云端数据 |
| BLE 抓包 | 任何一帧都不得出现 `token` / `Bearer` / 手机号 / 身份证号 |
| `result_show` | 只允许摘要，不含简历、学校、专业、性别、年级、头像 |
| NTAG | 只写 `entry_url` + `short_id`（依据 `jobfair-checkin-v1.passport.ntag_allows`） |
| 会话 | `short_id` 不作为鉴权输入；绑定会话只存在于云端 |

## 6. 测试向量（三仓共用）

机器可读版本见同目录 `device-link-v1.vectors.json`。**该文件是本协议唯一的权威测试向量**：其它仓逐字节拷贝（`ai-passport-pilot/tests/vectors/device-link-v1.vectors.json`），CI 以 sha256 比对；新增用例先改这里再改实现（`GenzLTD/docs` ADR 0015 D3）。必须覆盖：

1. **单帧完整**：一次 write 送完整 `hello` + `\n`
2. **20 字节碎片**：同一帧切成 20 字节连续写入，重组结果与案例 1 完全一致
3. **UTF-8 跨片**：中文字符被切在两个 write 之间，不得出现乱码或截断
4. **超长帧**：1025 字节 → `err{FRAME_TOO_LARGE}`，缓冲清空
5. **半帧超时**：写入 10 字节后静默 2s → 缓冲丢弃，随后正常帧仍可解析
6. **未知类型** → `err{UNKNOWN_TYPE}`，不断连
7. **未握手直发** `result_show` → `err{NOT_READY}`
8. **版本不交集**：`hello{proto:[2]}` → `err{PROTO_UNSUPPORTED}` + 断开

每个向量在两块板子（C3 / S3）与 ImartOS 上必须给出**相同的重组结果与相同的 `err.code`**。

## 7. 分仓落地范围

| 仓 | 本期只做 | 不做 |
|---|---|---|
| `ImartOS` | GATT client + 分帧器 + `hello`/`result_show` + 四段状态机 | 云端 jobfair 调用（后端未部署） |
| `ai-passport-pilot` | GATT server + 分帧器 + `hello_ack` + 摘要渲染（240×320 压缩版） | 出网、真 NFC（仍为 MOCK） |
| `m5stack-cores3-lite` | 同一协议 + 触摸交互 + 较大版面 | 任何 PSRAM 依赖的实现细节带入 C3 |

**共享边界（必须一致）**：消息字段、分帧规则、状态机表、`err.code` 枚举、测试向量。
**不共享**：驱动、LVGL 封装、UI 布局、构建系统（ESP-IDF vs Arduino）。

## 8. 与既有契约的关系

| 契约 | 关系 |
|---|---|
| `jobfair-checkin-v1.json`（云端） | 本协议的 `result_show` 内容**来源于**它定义的云端结果；本协议不改动其路由与字段 |
| `event-schema v0.1.0`（设备事件账本） | 本协议不产生事件；设备收到 `result_show` 后是否记账，属于该 schema 的 `payload` 决策，不在本协议范围 |
| `passport.ntag_allows/forbids` | 本协议 §5 直接引用，不另行定义 |

## 9. 版本历史

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-22 | 首版：BLE + 分帧 + 6 消息 + 状态机 + 测试向量 + 隐私红线 |
| v1.1 | 2026-12-22 | 对齐 ADR 0014：三处 BLE UUID 改为随机完整 128-bit（原 `0000d1e0-…` 系蓝牙基础 UUID 形态占位符）；新增 §1.1 标识符声明（C 类 `m`/`short_id`、D 类协议常量）；补 `m` 连接内唯一边界；`entry_url` 示例 event_id 由自造 `evt_001` 改为 UUIDv4 |
