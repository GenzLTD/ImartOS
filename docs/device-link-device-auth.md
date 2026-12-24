# device-link 设备凭证（device-auth）增量提案 — v1.2 draft

- **Status**: Draft / Proposal —— 待 ADR 0017 OQ2/D3 裁定 + ADR 0015 D2 版本 Amendment 后再并入 v1.2
- **Version**: v1.2-draft-2 · **Date**: 2026-12-25 · **Base**: `device-link-v1.md` v1.1（本篇为**增量**）
- **Applies to**: ImartOS / ai-passport-pilot / m5stack-cores3-lite / PlanetX-harmony（4 消费仓）+ YeDall 后端
- **门禁说明**: 本文件是**散文提案**，由 `tools/check_device_link_contract.py` 自动校验的只是**常量与向量**；散文语义不自动校验。已把本文件加入 `.github/workflows/device-link-contract.yml` 的 `paths:` 以便改动触发门禁。

> 红线：`short_id` 与 BLE 广播名**永不作为鉴权依据**（ADR 0014 D6 / ADR 0017 D2）。
> 目标：把设备身份从演示级升级为**可验证的设备凭证**：绑定 = 已验签用户 + 设备在场证明（私钥签的一次性 challenge）。

---

## 0. 评审响应（对应 PR #2 阻塞项）

| 阻塞 | 处理 |
|---|---|
| 1 算法与 ADR 0017 口径 | 本增量**按 P-256 起草**，但**明确标注为待裁**：算法最终以 ADR 0017 OQ2 裁定为准。C3/S3 硬件取证见 [附录 A]，供 ADR 引用；删除了原「详见 ADR 0017 D3 端侧可行性结论」的不存在引用。若裁 Ed25519，则 §4 的曲线/签名随之调整。 |
| 2 确定性向量 vs 量产 DS | 拆分口径，见 §4.3：固定 DER 向量**只约束软件参考实现**；DS 外设签名确定性/输出格式待确认，真机验收以**验签/互验**为准，不要求设备输出固定 DER。 |
| 3 版本治理 | 见 §6 + §9：明确 wire `v`=1、能力经 `proto:[1,2]` 协商、旧/新端兼容；v1.2 升版须走 ADR 0015 D2 的版本 Amendment（内容清单见 §9）。 |
| 4 契约门禁覆盖 | 已把本文件加入 workflow `paths:`；散文不自动语义校验（见上方门禁说明）。v1.2 合入后消费仓向量拷贝同步见 §7。 |

评审两条实现提示已并入 §4.2：**禁止对 digest 二次哈希**；**允许 high-s**（不强制 low-s）。

---

## 1. 为什么需要（承接 ADR 0017）

- `short_id` 只是查找句柄；当前 `hello/hello_ack` 无「设备证明自己」的机制。
- 绑定必须同时满足：**已验签的用户态** + **设备在场证明**（设备私钥签的一次性 challenge）。
- 算法候选：ECDSA P-256（本文按此起草）或 Ed25519（ADR 0017 现文）。**最终由 OQ2 裁定**。

---

## 2. 能力协商（向后兼容，wire `v` 仍 = 1）

- 支持设备凭证的一端在 `hello.d.proto` 带 `2`：`"proto":[1,2]`。
- 设备在 `hello_ack.d.proto` 回显其支持集合；**仅当双方都含 2** 时才交换身份消息，否则退化 v1.1（一字不多发）。
- 未协商 2 的旧对端：不发送 `challenge`，完全维持 v1.1；收到未知类型按 §3.6 `err`（既有规则）。

---

## 3. `hello_ack.d` 新增字段（仅当协商 2）

| 字段 | 类型 | 说明 |
|---|---|---|
| `pubkey` | string | 设备公钥，**未压缩**（P-256: `04‖X‖Y` 65B；若裁 Ed25519 则为 32B）的小写 hex。公开、非秘密。 |
| `pubkey_algo` | string | `"ecdsa-p256-sha256"`（若裁 Ed25519 则 `"ed25519"`）。**允许未来扩展**为其它值，但 v1.2 实现只需识别当前值，未知值按不支持处理。 |
| `device_id` | string | *可选/待定*：`sha256(pubkey_uncompressed)` 前 8 字节小写 hex（16 字符）。仅展示/索引，**非凭证**；是否上线由 OQ 决定。 |

> 私钥**永不出设备**；量产存 efuse（DS 外设签名）或受 Flash 加密保护的 NVS。

---

## 4. 新消息（2 类）

### 4.1 `challenge`（central → device）
```json
{"v":1,"t":"challenge","m":"1a2b3c4d","d":{"nonce":"<hex 16–64 字符>","ctx":"bind"}}
```
- `nonce`：central 生成、单次会话内唯一、一次性（服务端也防重放）。
- `ctx`：动作上下文，当前 `{"bind"}`；预留 `rebind`/`rotate`。

### 4.2 `challenge_ack`（device → central）
```json
{"v":1,"t":"challenge_ack","m":"1a2b3c4d","d":{"sig":"<hex DER>"}}
```
- 签名原文（**逐字节固定，跨实现一致**）：
  ```
  preimage = ASCII "dlink-auth-v1\n" + nonce_hex_lower + "\n" + ctx
  digest   = SHA-256(preimage)                 // 32 字节，记作 h1
  sig      = ECDSA-P256 over h1（DER 编码，RFC6979 确定性 k）
  ```
- **禁止二次哈希**：`h1 = SHA-256(preimage)` 直接作为 ECDSA 的消息摘要（RFC6979 的 h1），**不得对 h1 再做一次 SHA-256**。实现样例（伪）= `ecdsa_sign(privkey, h1)`，不是 `ecdsa_sign(hash(h1))`。
- **允许 high-s**：验签**接受任意有效 DER `(r,s)`，不强制 low-s**。RFC6979 原始输出可能出现 `s > n/2`（见 `identity_vectors.cases[rfc6979_sample]` 的 `s=f7cb1c…`）；若实现强制 low-s，该向量将对不上。`protocol_bind` 恰为 low-s，二者都应接受。
- `m` 必须回显 `challenge` 的 `m`；同一 `m` 重复 → `err`（不重发签名）。
- 错误：未完成 hello → `NOT_READY`；不支持算法 → `PROTO_UNSUPPORTED`。

### 4.3 确定性向量与量产 DS 签名的边界

| 形态 | 确定性 | 输出 | 对固定 DER 向量的约束 |
|---|---|---|---|
| **软件参考实现**（mbedTLS/Python/etc，RFC6979） | 确定 | DER | **必须**逐字节等于向量 `expected_der_hex` |
| **DS 外设 + efuse**（量产硬化） | **待确认**（DS 内部 RNG 是否 RFC6979 未定） | **待确认**（DER 或 `r‖s`） | **不**要求固定 DER |

- 固定 DER 向量**只约束软件参考实现**。
- 真机验收判据 = **用 `pubkey` 验签通过 / 跨端互验**，**不**要求设备输出固定 DER。
- DS 若为 `r‖s` 原始 64 字节，dev/central 侧需转换为 DER 再比对；此转换在 `device_cred` 适配层处理，不进契约。

---

## 5. 绑定（HTTP，非 BLE）

ImartOS 收到 `challenge_ack` 后调用 YeDall：

```
POST /v1/device-link/bind
Authorization: <ADR 0012 用户 token，经 edge-auth 校验，注入 X-User-Id=sha256(supabase_uid)>
{ "short_id":"defc","pubkey":"<hex>","pubkey_algo":"ecdsa-p256-sha256",
  "nonce":"<同 challenge>","ctx":"bind","sig":"<DER hex>" }
```
服务端验用户态 → 用 `pubkey` 验 `sig`（设备在场）→ 落绑定（含 pubkey/status）。
他人已绑同 `short_id` → `409`。撤销 = `status='revoked'`；`device_pubkey IS NULL` 的存量行 = `needs_rebind`（见 YeDall 迁移）。

---

## 6. 状态机与兼容

- 身份消息**不改变** `LinkState`；challenge 在 `BOUND` 之后进行，失败**不**断连（仅 `err`）。
- 见 §2 的旧/新端行为；wire `v` 恒 1。

---

## 7. 测试向量与生成

`docs/device-link-v1.vectors.json` → `identity_vectors`：
- 固定测试私钥 = RFC 6979 A.2.5 P-256 私钥（`privkey_test_hex`，非机密）。
- `cases[rfc6979_sample]`：`"sample"` 的 `digest_hex` + `expected_der_hex`（RFC 逐字节）。
- `cases[protocol_bind]`：本协议 preimage 的 `digest_hex` + `expected_der_hex`。
- `frames[challenge_bind]` 供分帧/重组复用。
- **生成命令**（可复现）：`pip install ecdsa && python tools/gen_device_auth_vectors.py`（脚本内置固定私钥，确定性重算并校验 `identity_vectors` 与 `frames[challenge_bind]`；不访问网络）。
- **消费仓同步**：v1.2 合入后，`ai-passport-pilot` 等 `tests/vectors/device-link-v1.vectors.json` 须逐字节同步（当前 PR 门禁红灯即此跨仓原子性，属预期）。

---

## 8. 隐私红线（不因本增量放宽）

- `pubkey`/`device_id` 为公开材料可入帧；私钥/任何 token **不得**出现在任何帧。
- `preimage`/`digest` 仅含 nonce/ctx（非敏感随机量），禁掺用户 PII。
- 延续 `privacy.forbidden_substrings_in_any_frame`。

---

## 9. v1.2 升版前置（ADR 0015 D2 版本 Amendment，须全部满足）

- [ ] ADR 0017 OQ2/D3 裁定算法（P-256 或 Ed25519），并把端侧硬件取证（附录 A）写入 ADR 0017。
- [ ] ADR 0015 D2 增加 v1.2 版本 Amendment，含：版本号、日期、基线 sha、变更摘要。
- [ ] 明确 wire `v`=1、能力 `proto:[1,2]`、旧/新端兼容行为（= §2/§6）。
- [ ] 消费仓向量拷贝同步策略（= §7）与门禁 `paths:` 覆盖（已加本文件）。

## 10. 待定（评审时定）

1. `nonce` 长度/来源/生命周期；服务端 nonce 单次核销。2. `ctx` 取值集与扩展。3. `device_id` 是否正式。
4. `rotate` 流程与旧钥 deny 窗口。5. 是否要求 `challenge` 在 `result_show` 之前。

---

## 附录 A：端侧算法取证（供 ADR 0017 引用）

实取自 `ai-passport@sdkconfig`、`esp-idf-v5.5.3/soc_caps.h` 与真机自测（`ai-passport-pilot@4d00a8f` `device_cred`）：

| 能力 | ESP32-C3（ai-passport，量产目标） | ESP32-S3（M5StickS3） |
|---|---|---|
| Ed25519 签名硬件 | ❌ 无 | ❌ 无 |
| ECDSA P-256 | ✅ `MBEDTLS_ECDSASA_C`/`SECP256R1`/`ECDSA_DETERMINISTIC` | ✅ |
| 大数硬件加速 | ✅ `MBEDTLS_HARDWARE_MPI` | ✅ |
| DS 数字签名外设 | ✅ `SOC_DS_SIGNATURE_MAX_BIT_LEN=3072` | ✅（4096） |
| Flash 加密 / SecureBoot V2 | ✅ | ✅ |
| 实测（C3，软件 P-256） | 生成/持久化/签名/自验 OK；指纹稳定 `4f2eaa2c1793f5ff`；签名 ~156ms | 待测 |

结论：C3/S3 均无 Ed25519 硬件、均有 P-256（MPI 加速）与 DS 外设 → P-256 为现实解；Ed25519 只能纯软件（慢/占体积）。
