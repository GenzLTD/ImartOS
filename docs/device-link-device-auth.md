# device-link 设备凭证（device-auth）增量提案 — v1.2 draft

- **Status**: Draft / Proposal（ADR 0017 D3·D4 的契约增量，待 ADR 0015 D2 真源评审后并入 v1.2）
- **Depends on**: `docs/device-link-v1.md` v1.1（本文件是**增量**，不重复既有 6 类消息）
- **Applies to**: 4 个消费仓（ImartOS / ai-passport-pilot / m5stack-cores3-lite / PlanetX-harmony）+ YeDall 后端

> 目标：把「设备身份」从演示级升级为**可验证的设备凭证**，同时死守红线——
> `short_id` 与 BLE 广播名**永不作为鉴权依据**（ADR 0014 D6 / ADR 0017 D2）。

---

## 1. 为什么需要（承接 ADR 0017）

- `short_id` 只是查找句柄；当前 `hello/hello_ack` 无「设备证明自己」的机制。
- 绑定必须同时满足：**已验签的用户态** + **设备在场证明**（设备私钥签的一次性 challenge）。
- 算法：**ECDSA P-256 + SHA-256（RFC6979 确定性）**。理由：ESP32-C3/S3 均**无 Ed25519 硬件**、均有 MPI 加速与 DS 外设；P-256 是唯一现实解（详见 ADR 0017 D3 端侧可行性结论）。

---

## 2. 能力协商（向后兼容，wire `v` 仍 = 1）

- 支持设备凭证的一端在 `hello.d.proto` 里带 `2`：`"proto":[1,2]`。
- 设备在 `hello_ack.d.proto` 回显其支持集合；**仅当双方 `proto` 都含 2 时**才交换下面的身份消息，否则退化为 v1.1 行为，一字不多发。
- 未协商 2 的旧对端忽略这些消息类型即可（见 §6 兼容）。

---

## 3. `hello_ack.d` 新增字段（仅当协商 2）

| 字段 | 类型 | 说明 |
|---|---|---|
| `pubkey` | string | 设备公钥，**未压缩 65 字节** `04‖X‖Y` 的**小写 hex**（130 字符）。公开、非秘密。 |
| `pubkey_algo` | string | 固定 `"ecdsa-p256-sha256"`。 |
| `device_id` | string | 设备稳定标识 = `sha256(pubkey_uncompressed)` 前 8 字节的**小写 hex（16 字符）**。仅作展示/索引，**非凭证**。 |

> 私钥**永不出设备**；量产存 efuse（DS 外设签名）或受 Flash 加密保护的 NVS。

---

## 4. 新消息（2 类）

### 4.1 `challenge`（central → device）
```json
{"v":1,"t":"challenge","m":"1a2b3c4d","d":{"nonce":"<hex 16–64 字符>","ctx":"bind"}}
```
- `nonce`：central 生成、单次会话内唯一、一次性（服务端也要防重放）。
- `ctx`：动作上下文，当前取值集 `{"bind"}`；预留 `"rebind"`/`"rotate"`。

### 4.2 `challenge_ack`（device → central）
```json
{"v":1,"t":"challenge_ack","m":"1a2b3c4d","d":{"sig":"<hex DER>"}}
```
- 签名原文（**逐字节固定，跨实现必须一致**）：
  ```
  preimage = ASCII "dlink-auth-v1\n" + nonce_hex_lower + "\n" + ctx
  digest   = SHA-256(preimage)
  sig      = ECDSA-P256-SHA256(digest)  // DER 编码，RFC6979 确定性 k
  ```
- `m` 必须回显 `challenge` 的 `m`。
- 错误：未完成 hello → `NOT_READY`；同一 `m` 重复 → `err`（不重发签名）。

---

## 5. 绑定（HTTP，非 BLE）——central 把在场证明交给后端

ImartOS 收到 `challenge_ack` 后调用 YeDall：

```
POST /v1/device-link/bind
Authorization: <ADR 0012 用户 token，经 edge-auth 校验，注入 X-User-Id>
{
  "short_id": "defc",
  "pubkey": "<130 hex>",
  "pubkey_algo": "ecdsa-p256-sha256",
  "nonce": "<与 challenge 相同>",
  "ctx": "bind",
  "sig": "<DER hex>"
}
```
服务端：验用户态 → 用 `pubkey` 验 `sig`（证明设备在场）→ 落绑定（`short_id ↔ X-User-Id`，含 pubkey/status）。
他人已绑同一 `short_id` → `409`（沿用现有语义）。撤销 = `status='revoked'`，`GET /v1/device-link/result` 立即拒。

---

## 6. 状态机与兼容

- 身份消息**不改变**既有 `LinkState`（IDLE/CONNECTED/BOUND/SHOWING/FAULT）；challenge 在 `BOUND` 之后进行，失败**不**断连（仅回 `err`，交由上层决定是否重试）。
- 旧对端（`proto` 不含 2）：不发送 `challenge`，完全维持 v1.1；新对端收到未知类型一律按 §3.6 `err` 处理（既有规则）。
- 版本历史：本增量并入后 `device-link-v1.md` 升 **v1.2**，wire `v` 仍为 1（`proto` 列表做能力协商）。

---

## 7. 测试向量

见 `device-link-v1.vectors.json` → `identity_vectors`：
- 固定测试私钥 = RFC 6979 A.2.5 的 P-256 测试私钥（`privkey_test_hex`，非机密）。
- `cases[].rfc6979_sample`：message `"sample"` 的 `digest_hex` + `expected_der_hex`（与 RFC 逐字节一致）。
- `cases[].protocol_bind`：本协议 preimage 的 `digest_hex` + `expected_der_hex`。
- 另在 `frames[]` 增 `challenge_bind` 帧（分帧/重组用例可复用）。
- **验收**：任一实现用 `privkey_test_hex` 对 `digest_hex` 签名，必须得到 `expected_der_hex`（确定性），且能互相验签。

---

## 8. 隐私红线（不因本增量放宽）

- `pubkey`/`device_id` 为**公开**材料，可出现在帧内；私钥/任何 token **不得**出现在任何帧。
- `preimage`/`digest` 可含 nonce/ctx，均为非敏感随机量，禁止掺入用户 PII。
- 延续 `privacy.forbidden_substrings_in_any_frame`（token/Bearer/password）。

---

## 9. 待定（评审时定）

1. `nonce` 长度与来源（建议 16 字节随机，central 生成，服务端保存一次性）。
2. `ctx` 取值集与是否允许扩展。
3. `device_id` 是否正式字段（或仅由 pubkey 推导、不上线）。
4. 轮换（`rotate`）流程与旧钥 deny 窗口。
5. 是否要求 `challenge` 必须在 `result_show` 之前（当前设计：仅 bind 需要）。
