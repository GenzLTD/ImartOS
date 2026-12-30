# 阻塞登记册 — 等待外部办理期间的可推进事项

> 登记日期：2026-12-30
> 登记人：Peter（szpeter2026）
> 适用范围：`ImartOS` / `looma-zervi` / `zervi-rust` / `ai-passport-pilot` / `m5stack-cores3-lite` / `PlanetX-harmony` 六仓联动
> 状态：**待外部办理**（ICP 备案 + Cloudflare 记录清理），期间按本册推进不依赖办理的事项

---

## 0. 一句话现状

设备侧链路已全部打通并实测通过，**唯一阻塞点在生产域名的 ICP 备案状态**——腾讯云 DNSPod webblock 对未备案域名强制拦截。固件无需改动即可在备案生效后恢复。

---

## 1. 外部办理依赖项（等，不推进）

### 1.1 ICP 备案：`szbolent.com`

| 项 | 内容 |
|---|---|
| 现象 | `http://sz`+`bolent.com`/v1/endpoints` → 302 → `dnspod.qcloud.com/static/webblock.html`（标题「备案 温馨提示」） |
| 影响域 | `szbolent.com`（裸域）、`www.szbolent.com`、`api.szbolent.com`、`api.genz.ltd` 均被拦 |
| 放行域 | `api.sz`+bolent.com`.cn`（已备案）直连 `106.52.73.17:443` → **200 + 真实 JSON** |
| 责任方 | 腾讯云 ICP 备案流程（主体资质 + 地域一致） |
| 路径参考 | `looma-zervi/docs/COMMERCE_ENTITY_DECISION.md` 路径 A/B/C（有限公司 / 个体工商户 / 个人）；周期「执照 1–2 周 + 备案 7–20 工作日」 |
| 解除后动作 | M5 固件**一行不改**即恢复；只需确认 DNS 指向 `106.52.73.17` 且 webblock 解除 |

### 1.2 Cloudflare 残留记录

`looma-zervi/scripts/poetry-theme-acceptance/README.md` §4 已记录同类问题：

> `tspace.genz.ltd` 经 Cloudflare 访问时曾出现间歇性 302 → webblock，需在 Cloudflare 检查 `tspace` 记录是否残留旧源/旧 A 记录。

实测确认 `tspace.genz.ltd` 走 Cloudflare（`172.67.144.95` / `104.21.71.99`）回源 `106.52.73.17` 时同样中招。**需在 CF 控制台核查是否残留指向未备案源站的 A 记录。**

### 1.3 退租与拓扑收敛（2026-12-30 确认）

**已退租、不再访问的三处**：

| 资源 | 角色 | 状态 |
|---|---|---|
| `47.115.168.107` | 门户机 | **已退租** |
| `1.14.202.161` | `.com.cn` 后端机 | **已退租** |
| `sz`+`bolent.cn` | 个人备案域 | **已退租** |

> 以上三处**一律不再访问**。`SZBOLENT_COM_CN_CUTOVER_CHECKLIST.md` 描述的双机方案已成历史文档，
> 不再是待执行计划；`.com.cn` 的 A 记录也不应再指向 `1.14.202.161`。

**当前唯一保留机**：`106.52.73.17`（ICP 备案**未完成**，尚不合法上线）。

因此：
- 上一版登记册里「把 `.com.cn` 的 A 记录改指 `106.52.73.17`」的建议**作废**——`.com.cn` 已无服务可指。
- 生产流量在备案完成前**不承载**；106 目前的角色是可触达的开发/联调机。
- 源站安全成为唯一防线：EdgeOne 的 webblock 只拦边缘，**源站仍可被 IP 直连、或用未配到 EdgeOne 的域名做 SNI 命中**。该通道已由 `looma-zervi/scripts/looma-nginx.conf` 的修复堵上（见 §3.1）。

### 1.4 唯一保留机的真实拓扑（2026-12-30 SSH 核证）
- `106.52.73.17` 是**腾讯云 EdgeOne 边缘节点**（响应头 `Server: TencentEdgeOne`），**不是源站**；源站在其回源链路之后。备案办理应以这一拓扑为准，不要假定 106 就是源站。


`106.52.73.17` 上 nginx 有 **5 个 enabled 站点**，仓库只纳管 1 个：

| 站点文件 | 端口 | 是否在 Git 纳管 |
|---|---|---|
| `sites-enabled/looma.conf` | 80 default_server | 是 —— `scripts/looma-nginx.conf` |
| `sites-enabled/api.`+`szbolent.com.conf` | 80 + 443 | 否 —— 手工维护 |
| `sites-enabled/sz`+`bolent.com.conf` | 80 | 否 —— 手工维护 |
| `sites-enabled/tspace.`+`szbolent.com.conf` | 80 | 否 —— 手工维护 |
| `sites-enabled/tspace-ssl.conf` | 443 | 否 —— 手工维护 |

- `looma.conf` 是**唯一**由 CI 纳管的站点（`deploy-looma-106.sh` 复制到 `sites-available/looma.conf`）。
- 443 的 api 域名站用腾讯云 TrustAsia 证书（`/etc/nginx/ssl/api.`+`szbolent.com/`*`_bundle.crt`）。
- EdgeOne 回源节点 IP 实测为 `14.154.2.242`；服务器**未配置 realip**，日志里的来源即回源节点而非真实客户端 IP。
- 访问日志中大量陌生境外 IP（`104.22.x` / `151.243.x` / `178.128.x` 等）→ 该机 80 端口持续被公网扫描器探测。

## 2. 已实测通过的结论（作为后续回归基线）

### 2.1 M5 网关真机实测（2026-12-30）

| 项 | 证据 |
|---|---|
| WiFi 已连 | 串口 `status` → `wifi=3`（`WL_CONNECTED`），重启后仍在线 |
| BLE 中继 | `hello` → `hello_ack` → `bound peer=BP01A7K2 fw=passport-pilot/0fcaac1`；`connected mtu=247` 自动重连 |
| ping/pong | 双向通（`m":"hub-5"`） |
| 屏幕渲染 | `result_ack shown=1` —— 屏幕确实显示结果 |
| 固件域名 | 真机日志原始字节 `sz` 后为 `0x62`(b) 非 `0x6f`(o) → 固件用的是**正确**域名 |
| 凭据持久化 | NVS `passport:wifi_ssid` / `wifi_pass` 均 `Written`，回读字节与写入一致 |

### 2.2 生产 API 直连实测（绕开 webblock）

直连 `106.52.73.17:443` + SNI/Host 用已备案的 `.com.cn`：

```
GET /v1/jobfair/passport/view?short_id=BP01A7K2
→ 200 {"headline":"未找到入场记录","kind":"jobfair.checkin","lines":[],"status":"empty","ttl_s":30}

GET /v1/device-link/result?kind=jobfair.checkin&short_id=BP01A7K2
→ 404 {"error":"not_found","message":"Endpoint /v1/device-link/result not found. See GET /v1/endpoints for the full list."}

GET /health
→ 200 {"deploy_track":"looma","git_commit":"5866c7a...","llm_provider":"deepseek","ollama_ok":true,...}
```

**C4 真缺口再次确认**：106 上 `/v1/device-link/result` 确实 404，网关无该路由。

### 2.3 webblock 作用维度矩阵（同一 IP `106.52.73.17`）

| Host / SNI | HTTP 80 | HTTPS 443 |
|---|---|---|
| `api.szbolent.com` | 302 → webblock | RST（19/20，偶发放行后 0 字节） |
| `szbolent.com`（裸域） | 302 → webblock | RST ×25 |
| `api.genz.ltd` | 302 → webblock | — |
| `api.sz`+bolent.com`.cn` | **200** | **200** |
| `106.52.73.17` / `localhost`（SNI） | — | **200** |
| `tspace.genz.ltd` | — | 401（该 vhost 仅管理员，属正常） |

拦截由**腾讯云侧组件按请求 Host/SNI 匹配**，非源站 nginx、非本机网络（GitHub / 百度 TLS 全部正常）。

---

## 3. 不依赖办理，可立即推进的事项


### 3.1 ✅ 已修复：源站「未匹配 SNI」通道与内部信息面（2026-12-30 落地）

**修复对象**：`looma-zervi/scripts/looma-nginx.conf`（commit `8b82589`，已推 main，**已部署到线上 106**）

**三个实测确认的漏洞**（修复前 → 修复后）：

| # | 漏洞 | 修复前（线上实测） | 修复后（线上实测） |
|---|---|---|---|
| 1 | **443 无 default_server** —— 未匹配 SNI 的 TLS 请求落到首个 443 server（api 域名站），读到其 `/v1/` 与 `/health` | SNI=`nosuchhost.invalid` → **HTTP 200** | **断连**（curl 000） |
| 2 | **`/health` 泄露内部信息** —— `git_commit` / `looma_sha` / `qcc_configured` / `llm_provider` 公网可读 | 公网 → **200 + 550B JSON** | 公网 → **403**；回环 → 200；新增 `/healthz` → **200 "ok"** |
| 3 | **鉴权端点无限速** —— 宿主配置无 rate limit（`docker/nginx.conf` 的 zone 属容器，宿主不加载） | 连续请求无 503 | 25 次连发 → **19 次 503** |

**验证方式（不是推断，是线上实测）**：

1. `nginx -t` 用**线上真实二进制**校验通过。
2. 起**隔离端口沙箱** nginx 实例（8099/8443），不碰线上进程，逐条实测行为。
3. 正式部署后从公网侧（本机走公网）复测全部路径。
4. **回滚对照实验**：临时换回备份配置 → 未匹配 SNI 返回 200；换回新配置 → 返回 000。差异确由本次改动造成。

**回归确认未误伤**：

| 路径 | 修复后 |
|---|---|
| `/v1/endpoints` / `/v1/endpoints/` | 404 |
| `/v1/poetry/stats` | 200 |
| `/v1/compliance/consent/required` | 200（前端真实依赖，**不得封**） |
| `/v1/payment/plans` | 200（前端定价页真实依赖，**不得封**） |
| `/v1/admin/*`（未带 token） | 401（应用层鉴权有效，nginx 不重复实现） |
| SNI = api 域名站 | 200 正常 |
| SNI = tspace 域名站 | 401（该 vhost 仅管理员，正常） |

**仍然存在的工程缺口**：`api` / `sz` / `tspace` 四个站点**仍不在 Git 纳管**，配置手工维护在服务器上，
无法审计、无法复现、无法防回归。`looma.conf` 是唯一纳管的站点。


### 3.1 🟡 `looma-zervi` ISSUE #69 更正：端点表**已封堵**，但仍有**次级信息面可读**

来源：`looma-zervi` ISSUE #69（2026-12-08）标记为 P0，要求「立即单独立单修复，不等联调结束」。

> **原判定「泄露仍在且规模扩大到 3 倍」是误判。**
>
> 原复核记录 `HTTP 200  16790 bytes  http://szbolent.com/v1/endpoints`，看似端点表从 5605 涨到 16790。
> 逐字节追查后确认：该 200 响应**不是端点表**，而是腾讯云 **webblock 备案提示页**（`<title>备案</title>`）。
> 关键证据：urllib 的实际连接序列为 `[('szbolent.com', 80), ('dnspod.qcloud.com', 443)]` —— 第二个条目是 **302 重定向的落点**（302 → `dnspod.qcloud.com/static/webblock.html` → 200 + 16790 bytes 备案页），不是代理。

**端点表本体的真实状态（2026-12-30 绕开 webblock 复测）：**

| 访问方式 | Host / SNI | `/v1/endpoints` | 判定 |
|---|---|---|---|
| 公网 80 | `sz`+`bolent.com` / `api.sz`+`bolent.com` | 302 → 备案提示页 | webblock 挡住 |
| 直连 80 | `localhost`（未配 vhost） | **404**（nginx `location = /v1/endpoints { return 404; }`） | **已封堵** |
| 直连 443 | `localhost` / `szbolent.cn` | **403 Forbidden**（nginx 层） | **已封堵** |

封堵规则的真实位置：**`looma-zervi/scripts/looma-nginx.conf` L12-18**，由提交 `2bb6919`（**2026-11-09**）引入 —— 比 ISSUE #69 早一个月。

**ISSUE #69 指认的两处错误：**

| ISSUE #69 原文 | 实际 |
|---|---|
| 「生效的 443 server 在 `nginx.conf` 第 362 行起」 | `looma-zervi/docker/nginx.conf` 全文只有 **221 行**，无第 362 行；该文件只有 `api.genz.ltd` / `tspace.genz.ltd` 两个 vhost，**无 `szbolent.com` vhost** |
| 「白名单在 `api.sz`+`bolent.com`.conf，该文件 443 段全部注释」 | 该文件在仓库中**根本不存在**；封堵规则在 `scripts/looma-nginx.conf` |
| 「`/v1/endpoints` = 200 / 5605 bytes 完整端点表」 | **端点表本体已被 nginx 封堵**（:80 → 404，:443 → 403）。2026-12-08 那次 200 走的是**按域名匹配的 443 白名单 vhost**，该 vhost 配置在服务器上手工维护、**不在 Git 仓库内**，故而无法从仓库核对 |

**仍然可读的信息面（2026-12-30 实测，绕开 webblock 直连源站）：**

| 路径 | 源站 :80 | 源站 :443 | 内容 |
|---|---|---|---|
| `/v1/endpoints` | 404 | 403 | 端点表 —— 已封堵 |
| `/v1/compliance/consent/required` | **200 / 1468 B** | **200 / 1468 B** | 13 项 `available_scopes` 完整契约面 |
| `/v1/payment/plans` | **200 / 1000 B** | — | 商品与价格表 |
| `/v1/poetry/random?count=1` | **200 / 540 B** | — | 诗词内容 |
| `/v1/jobfair/passport/view` | 400（缺参） | — | 业务接口可达 |
| `/v1/ask` | 405（需 POST） | — | 业务接口可达 |
| `/health` | 200 / 550 B | 200 | **泄露内部构建信息**：`git_commit`、`looma_sha`、`llm_provider`、`qcc_configured`、`rag_privacy_mode` |

> 注：`/health` 暴露 `git_commit` / `looma_sha` / `qcc_configured` 等内部部署细节，属低危但非必要暴露。

**结论与待办：**

- **端点表本体无泄露**，原 P0 的「生产信息泄露」定性**不成立**，可降级为 🟡 并缩小范围。
- **仍需做的三件事**：
  1. 在 ISSUE #69 下留言更正上述两处事实错误与 P0 定性，说明端点表本体已封堵、真实残留是 consent/plans/health 这几个次级面。
  2. 确认 `scripts/looma-nginx.conf` 是 106 上**实际加载**的配置（线上 `nginx -T` 核对）—— 仓库里有封堵配置不等于线上跑的是它。
  3. 把 **443 的按域名白名单 vhost 纳管进 Git**（当前在服务器上手工维护，无法审计、无法复现、无法防回归）。这是本次复核暴露的**真正工程缺口**。
- 附带风险：源站 :80 `default_server` 与 :443 vhost 均只按路径放行 `/v1/`、`/health`，**未做来源 IP 限制**。公网任何人只要绕过 webblock（用未配到 EdgeOne 的域名做 SNI）即可读上述接口。**备案放行后 webblock 失效，这条通道会完全敞开** → 建议在备案完成的同时补 IP 白名单或鉴权。

### 3.2 🟡 C4：网关 `/v1/device-link/*` 显式路由缺失

- `zervi-rust/api-gateway/src/main.rs`（1257 行）中 `device-link` **零命中**，`jobfair` 有 12 处。
- 106 实测 `/v1/device-link/result` = 404，与代码互证。
- 影响：M5 网关的 legacy 回退链（`/v1/device-link/result`）在 106 上无对应端点，回退无效。
- 建议动作：在 `zervi-rust` 增加显式分流并接上 looma-zervi 的对应路由；同时更新 ImartOS 边界文档 §9 的说明。

### 3.3 🟡 M5 固件缺陷：配网态下串口命令全部失效

`src/main.cpp` 的 `loop()`：

```cpp
if (g_provisioningActive) {
  loopProvisioning();
  delay(10);
  return;          // ← handleSerialConfig() 被跳过
}
handleSerialConfig();
```

- 后果：设备处于配网门户态时，`wifi <ssid> <pass>` / `wifi-reset` / `status` **静默失效**（实测下发 34 字节命令，零回应）。
- 影响面：这是 README 明确承诺的调试通道（README「The serial console (115200 baud) also supports `wifi <ssid> <pass>` and `wifi-reset`」），实际在配网态不可用。
- 建议动作：把 `handleSerialConfig()` 移入 provisioning 分支，或在 `loopProvisioning()` 内调用。属 `m5stack-cores3-lite` 的 `feat/softap-provisioning` 分支（**该分支至今未开 PR**）。

### 3.4 🟡 m5 + PlanetX 补向量副本，同变更开启 `--require-vectors`

现状（实测）：

| 仓 | `device-link-v1.vectors.json` |
|---|---|
| ai-passport-pilot | ✅ `tests/vectors/` |
| m5stack-cores3-lite | ❌ 缺 |
| PlanetX-harmony | ❌ 缺（`device-link-v1.md` 也缺） |

- `ImartOS/tools/check_device_link_contract.py --require-vectors` 开关已备好（默认关，97 checks；开启后 99 checks）。
- 已有正向验证：`tools/test_contract_checker_vectors.py` 固定三种行为（默认绿 / 开启后红 / 补上逐字节副本后转绿），**3/3 通过**。
- 建议动作：m5 → `tests/vectors/device-link-v1.vectors.json`，PlanetX → `docs/device-link-v1.vectors.json`，**在同一个变更内**开启开关（否则门禁会立刻变红）。

### 3.5 🟡 m5 `feat/softap-provisioning` 分支未开 PR

- 该分支 `d7a6dd6`（`src/main.cpp` +249 / README +20）**是当前真机上运行的固件**，含 SoftAP 配网门户这一关键能力。
- `origin/main` **不含** SoftAP 逻辑（`startProvisioningPortal` / `softAP` 零命中），只有该分支有（6 处命中）。
- 风险：任何人从 main 重刷固件就会**丢失配网能力**，设备再也无法自助换网络。
- 建议动作：开 PR 合入 main（可同时带上 3.3 的串口修复）。注意 ruleset `30658249` 要求 1 approve + 3 项必过 check（`host tests` / 两个 PlatformIO 构建），作者不可自批，需 `szpeter2026` 或 `zervi-genz` 评审。

### 3.6 🟡 zervi-rust PR #28 挂起近 2 个月

- 标题：`feat(payment): Apple 定档改读 payment 契约的商品表`，创建于 2026-10-25，**至今 0 review**。
- CI：`api-gateway (check + test)` SUCCESS，`MERGEABLE`。
- 作者 `szjason72` 未在任何 PR 留下评审记录（据 ISSUE #32 §4，其权限状态未验证），而 `szpeter2026` / `zervi-genz` 可评审。
- 建议动作：指定评审人推进，避免长期挂起。

### 3.7 🟢 ImartOS PR #5 等审批

- head `3905d7ea`，CI 两项全绿，`MERGEABLE`，`reviewDecision=REVIEW_REQUIRED`，**0 review**。
- ruleset `30658610` 要求 1 审批且作者不可自批 → 需 `szpeter2026`（他人身份）或 `zervi-genz` 审批。

### 3.8 🟢 跨仓契约门禁保持绿灯

- 完整门禁：`97 checks, 0 failed, 0 repositories skipped`（需显式 `--repo ai-passport=D:/GenzLTDbackup/ai-passport-pilot` 等；脚本默认路径 `D:\GenzLTD\esp\projects\` 在本机不存在）。
- 开关回归 `3/3`；文档取证断言 `88/88`（2026-12-30 从 54 扩展至 88，新增端点表封堵事实、次级信息面、真实生产拓扑与本次源站修复的绑定）。
- 建议：把 3.4 的向量副本补齐后，把 `--require-vectors` 写进 CI 默认开启。

---

## 4. 域名口径备忘（避免再次踩坑）

**正确生产主机**：`api.sz` + `bolent.com` → `sz` 后是 **`b`**（`0x62`），**无 o**。

全组织逐字节统计（`sz` 后为 `b` 的正确形式）：

| 仓 | 处数 |
|---|---|
| looma-zervi | 111 |
| ai-passport-pilot | 50 |
| PlanetX-harmony | 30 |
| zervi-rust | 17 |

**错拼形式**（`sz` 后多一个 `o`）：全组织 **0 处**使用，且 DNS **NXDOMAIN**。

> ⚠️ 这两串在渲染时几乎同形，是反复混淆的根源。**凡涉及域名一致性判断，一律用字节比对，不要用肉眼。**
> 参见 `ai-passport-pilot` ISSUE #32 §2：发卡工具 `tools/ntag_card.py` 曾因同类拼写错误把死域名写进 NTAG 卡（已由 PR #31 修复，22 处统一）。

---

## 5. 环境限制备忘（非缺陷）

| 项 | 说明 |
|---|---|
| 本机 DNS | 系统 DNS = `192.168.110.1`；公共 DNS 直查可用，但曾见劫持现象 |
| 本机出站 TLS | 对 `106.52.73.17` 的 443 存在间歇性 RST（15 次抽样 14 RST / 1 成功）；GitHub / 百度 / GitHub API 全部正常。**这不是根因**——根因是腾讯云 webblock 按 Host 匹配 |
| ESP32-S3 复位 | native USB 不透传 EN/IO0，`esptool --after hard_reset` 无法退出下载模式；需人工按 BOOT+RST |
| pyserial 开端口 | 默认拉低 DTR 会触发 `USB_UART_CHIP_RESET` 进下载模式；须 `s.dtr = s.rts = False` 后再 `s.open()` |
| PlatformIO | 本机未安装（`~/.platformio` 不存在），固件重编需先装 |
| NVS 生成器 | `nvs_partition_generator/nvs_partition_gen.py`（注意不是 `nvs_partition_tool/`，后者只有解析器） |
| Windows Python | 不认 `/tmp` 路径，须用 `C:/Users/szben/AppData/Local/Temp/` |
