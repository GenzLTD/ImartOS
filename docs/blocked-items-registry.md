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
- 上一版登记册里「把 `.com.cn` 的 A 记录改指 `106.52.73.17`」的建议**作废**——`.com.cn` 已无服务可指，且该域名当前在公网 DNS 上已 **NXDOMAIN**（连 NS 委派都没有了）。
- 生产流量在备案完成前**不承载**；106 目前的角色是可触达的开发/联调机。

**备案拦截的真实位置（2026-12-30 复核更正，与旧版结论相反）**

旧版把拦截归因于「EdgeOne 边缘 webblock，只挡边缘、不挡源站」。**该结论错误**，实测证据：

| 观测 | 含义 |
|---|---|
| Cloudflare 回源到 `106.52.73.17:443`，响应头 `Server: cloudflare`，但 `Location: https://dnspod.qcloud.com/static/webblock.html?d=tspace.genz.ltd` | 拦截**不在 Cloudflare 侧** |
| 同一时刻该机 `access.log` 有 Cloudflare 回源记录，`error.log` **没有**本机测试连接的握手记录 | 部分请求被网络层截断，根本没到 nginx |
| 从本机对 `106.52.73.17:443` 发 ClientHello：TCP 可连，收不到 ServerHello（`schannel: failed to receive handshake`） | 拦截在 **nginx 之前**的公网网络层 |

⇒ 拦截**直接作用在 `106.52.73.17` 这个公网 IP 上**，按请求的 Host/SNI 判定域名是否备案。
因此 **换 CDN、换代理、换境外边缘都绕不过去**（Cloudflare 已实测打回）。

**但拦截只作用于 HTTPS**——80 端口明文 HTTP 从公网直连**完全放行**：

```
GET http://106.52.73.17/v1/jobfair/passport/view?short_id=BP01A7K2
→ 200 {"headline":"未找到入场记录","kind":"jobfair.checkin","lines":[],"status":"empty","ttl_s":30}
```

这条是 M5 直连方案的立足点（见 §2.4）。

### 1.4 唯一保留机的真实拓扑（2026-12-30 SSH 核证 + 当日复核更正）

**更正**：旧版写「`106.52.73.17` 是腾讯云 EdgeOne 边缘节点，不是源站」——**错了**。

| 旧结论 | 实测证据（更正后） |
|---|---|
| 106 = EdgeOne 边缘节点 | 106 上 `ss -tlnp` 直接看到 nginx 监听 `0.0.0.0:443`；`nginx -T` 能读出该机全部站点配置 |
| EdgeOne 回源节点 IP = `14.154.2.242` | `14.154.2.242` 是**访问 106 的客户端**（EdgeOne 的回源出口 IP），不是 106 本身 |
| `Server: TencentEdgeOne` 说明 106 是边缘 | 那是**边缘侧**响应的头；命中边缘时代理会把请求转给 106，源站仍是 106 |

⇒ **`106.52.73.17` 就是源站**。备案办理、源站加固、证书部署都以「106 = 源站」为准。

`106.52.73.17` 上 nginx 有 **5 个 enabled 站点**，**现已全部纳入 Git 纳管**：

| 站点文件 | 端口 | Git 纳管位置 |
|---|---|---|
| `sites-enabled/looma.conf` | 80 default_server + 443 default_server | `looma-zervi/scripts/looma-nginx.conf` |
| `sites-enabled/api.`+`szbolent.com.conf` | 80 + 443 | `looma-zervi/scripts/nginx/api.`+`szbolent.com.conf` |
| `sites-enabled/sz`+`bolent.com.conf` | 80 | `looma-zervi/scripts/nginx/sz`+`bolent.com.conf` |
| `sites-enabled/tspace.`+`szbolent.com.conf` | 80 | `looma-zervi/scripts/nginx/tspace.`+`szbolent.com.conf` |
| `sites-enabled/tspace-ssl.conf` | 443 | `looma-zervi/scripts/nginx/tspace-ssl.conf` |

- `deploy-looma-106.sh` 现在会**按目录遍历**安装 `scripts/nginx/*.conf`（不硬写域名，避免手抄出错），覆盖前自动留 `*.bak.<时间戳>`，`nginx -t` 通过才 reload。
- 443 的 api 域名站用腾讯云 TrustAsia 证书（`/etc/nginx/ssl/api.`+`szbolent.com/`*`_bundle.crt`）；`tspace-ssl.conf` 用自签证书（供 Cloudflare Full 模式回源）。
- 服务器**未配置 realip**，日志里的来源即直连客户端 IP。
- 访问日志中大量陌生境外 IP（`104.22.x` / `151.243.x` / `178.128.x` 等）→ 该机 80 端口持续被公网扫描器探测。

**公网 DNS 现状（2026-12-30 实测）**

| 域名 | 解析 | 备注 |
|---|---|---|
| `api.`+`szbolent.com` | A → `106.52.73.17` | 直指源站，**无 EdgeOne CNAME** |
| `sz`+`bolent.com` | A → `106.52.73.17` | 同上 |
| `tspace.`+`szbolent.com` | **NXDOMAIN** | 已无解析 |
| `sz`+`bolent.cn` | **NXDOMAIN**（连 NS 都没有） | 域名已不在 DNS 委派中 |
| `tspace.genz.ltd` | A → Cloudflare（`172.67.144.95` / `104.21.71.99`） | 境外边缘（`CF-RAY ...-AMS`），**回源仍被备案拦截打回** |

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

### 2.2 生产 API 直连实测（**旧结论已过期，勿沿用**）

> ⚠️ 本节记录的是 2026-12-30 早先的一次性探测，其**前提已全部变化**，保留仅作对照。
> 当时「直连 `106.52.73.17:443` + 已备案 `.com.cn` SNI → 200」在今天**不再成立**：
> `.com.cn` 已退租且公网 DNS 已 NXDOMAIN；443 从公网一律被备案拦截掐断（见 §1.3）。
> **当前唯一通的是 80 端口明文**，口径如下。

```
GET http://106.52.73.17/v1/jobfair/passport/view?short_id=BP01A7K2
→ 200 {"headline":"未找到入场记录","kind":"jobfair.checkin","lines":[],"status":"empty","ttl_s":30}

GET http://106.52.73.17/v1/device-link/result?kind=jobfair.checkin&short_id=BP01A7K2
→ 404 {"error":"not_found","message":"Endpoint /v1/device-link/result not found. See GET /v1/endpoints for the full list."}

GET http://106.52.73.17/v1/endpoints
→ 404（nginx 层封堵）

GET http://106.52.73.17/healthz
→ 200 "ok"
```

**C4 真缺口再次确认**：106 上 `/v1/device-link/result` 确实 404，网关无该路由。
⇒ M5 固件的**第二条降级路径当前无效**，只有 `/v1/jobfair/passport/view` 一条真正可用。

### 2.3 备案拦截的作用维度矩阵（2026-12-30 复核后）

同一台源站 `106.52.73.17`，从公网（非源站本机）发起：

| Host / SNI | HTTP 80 | HTTPS 443 |
|---|---|---|
| 纯 IP（无 Host 语义） | **200**（走 `looma.conf` default_server） | TLS 握手被掐断（TCP 可连，收不到 ServerHello） |
| `api.`+`szbolent.com` | **301** → 443（再被拦截） | TLS 握手被掐断 |
| `tspace.`+`szbolent.com` | **200**（tspace 80 站） | TLS 握手被掐断 |
| `sz`+`bolent.cn`（已退租域） | **200**（落到 `looma.conf` default，`/healthz`→ok） | TLS 握手被掐断 |
| 经 Cloudflare 边缘（`tspace.genz.ltd`） | — | **302** → `webblock.html?d=<host>`（回源被打回） |
| 源站本机 / 同机房回源节点 | 200 | **200**（握手正常，`looma.conf` 的 443 default_server 生效） |

三条关键结论：

1. **80 明文放行、443 一律拦截**——差别不在域名，在协议。
2. **换 CDN 没用**：Cloudflare 回源同样被 302 打回 ⇒ 拦截在源站 IP 的网络层。
3. **只有源站本机与同机房回源节点能完成 443 握手** ⇒ 备案通过后，EdgeOne/Cloudflare 回源到 443 这条链路是通的（拦截只针对"域名未备案"，不针对腾讯云自己的回源节点）。

### 2.4 M5 直连 106 的方案矩阵（2026-12-30 定稿）

**已定位的根因**：固件硬编码 `https://api.`+`szbolent.com`，而该域名 ICP 备案未完成 ⇒
腾讯云在源站 IP 的网络层按 SNI 掐断 TLS ⇒ **固件永远拿不到数据**，与固件本身无关
（固件域名字节正确，`setInsecure()` 已开，HTTPS + IP 在固件侧本来可行）。

| # | 方案 | 备案依赖 | 固件改动 | 链路加密 | 额外成本 | 就绪度 |
|---|---|---|---|---|---|---|
| **A** | 固件 base 改 `http://106.52.73.17`，`httpGet()` 走明文客户端 | 无 | 改 1 处 base + httpGet 分支 | ❌ 明文 | 0 | ✅ **服务端已实测通，立即可用** |
| **B** | A + 设备共享密钥（请求头带密钥，nginx 校验） | 无 | 改 1 处加 header | ⚠️ 密钥代替 TLS | 0 | 需 nginx + 固件各一处小改 |
| **C** | **base URL 存 NVS**，串口 `base <url>` 热改 | 无 | 一次性改造 | 取决于所选 base | 0 | ✅ **推荐**：A/B/最终域名通用，不必重烧 |
| D | 已备案域名 A 记录改指 106 + 该域 vhost | 需备案域名仍有效 | 改 base | ✅ HTTPS | 域名/证书 | ❌ 前提不成立（`.com.cn` 已 NXDOMAIN） |
| E | 境外免备案节点做 TLS 终止，反代到 `http://106.52.73.17` | 无（境外免备案） | 改 base | ✅ HTTPS | ¥30–60/月 | 可行，但**跨境链路抖动**，且源站 443 不通只能回源 80 |
| F | 等 `.com` 备案通过 | 需等 | **不改** | ✅ HTTPS | 0 | 根治 |

**推荐路径：C + A 立即落地，备案通过后只改 NVS 里的 base 为 `https://api.`+`szbolent.com`，零重烧。**

实现要点：
- 固件 `httpGet()` 改为按 URL 前缀分支：`https://` 用 `WiFiClientSecure`（保持 `setInsecure()`），
  `http://` 用明文 `WiFiClient`。
- base 从 `g_prefs.getString("base_url", 默认)` 读，串口新增 `base <url>` 命令，支持热改 + `status` 可见。
- 固件仓库：`GenzLTD/m5stack-cores3-lite`，改动在 `src/main.cpp`。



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

#### ⚠️ 后续复核更正：443 default_server **没有**抢匹配（我自己的误判）

落地当天我一度判定「443 default_server 会抢走具名站点的匹配」，并准备回滚。**该判定是错的**，
根因是**测 SNI 时把域名拼错**了一个字符（`sz` 后写成 `o` 而非 `b`）——拼错的 SNI 匹配不上任何站点，
自然落到 default_server 拿到 444，看起来像"443 全断"。

当日让**服务器自己**从配置里提取 `server_name` 字节来发请求（消除手抄环节）后，实测：

| SNI | 修复后实测（default_server 存在时） |
|---|---|
| `api.`+`szbolent.com` | **200 / 550B 真实 JSON** ✅ 正确命中 api 站 |
| `tspace.`+`szbolent.com` | **200 / 550B** ✅ |
| `tspace.genz.ltd` | **200 / 550B** ✅ |
| `sz`+`bolent.com` / `www.`+`szbolent.com` | 000（无 443 站点 → default_server 正确拒绝）✅ |
| 未匹配 SNI（`probe-unmatched.invalid`） | 000 ✅ |
| 无 SNI（IP 直连 TLS） | 000 ✅ |

**⇒ 443 default_server 工作正常，必须保留。**
上一轮"移除 443 default_server 后三个 SNI 全部恢复正常返回真实 JSON"其实是**回落**到首个 443 server
（api 站）的副产品，不是"匹配恢复"——这个假象才是误判的来源。

**教训固化**：域名一律用**字节级比对**确认（源站 `server_name` hex = `6170692e737a626f6c656e742e636f6d`，
第 7 字节 `0x62`='b'），或让服务端自取域名发请求；**不要手抄**。本次同一个坑踩了两次
（连"仓库文件证书路径拼错"也是同一个渲染误读——`git show` 的 blob sha256 与线上文件 sha256
完全一致，说明仓库里从来没错过）。

#### 🟡 遗留：`/health` 在 api / tspace 站点上仍公开泄露（已补封）

上面第 2 条修复只改了 `looma.conf`（80 default_server），**漏了 api / tspace 三个站点自己的
`location = /health`**——它们无 allow/deny，公网仍可读 `git_commit` / `llm_provider` /
`qcc_configured` / `providers_configured` / `rag_*`。已实测确认（公网 200 + 550B）。

**已补封**（2026-12-30，线上已生效）：

| 站点文件 | 处理 |
|---|---|
| `api.`+`szbolent.com.conf` | 80 与 443 两处 `location = /health` 加 `allow 127.0.0.1 / allow ::1 / deny all`，并各补 `location = /healthz` |
| `tspace-ssl.conf`（443） | 同上 |
| `tspace.`+`szbolent.com.conf`（80） | 同上 |

验证：`nginx -t` 通过 → `systemctl reload nginx`（master pid 未变）→
公网 `/health` → **403**、公网 `/healthz` → **200 "ok"**、回环 `/health` → **200 全量 JSON**、
M5 真实路径 → **200 无回归**。旧配置备份在 `/root/nginx-backup-20261230-142455/`。

**仍然存在的工程缺口（已在本次关闭）**：`api` / `sz` / `tspace` 四个站点原先**不在 Git 纳管**，
配置手工维护在服务器上，无法审计、无法复现、无法防回归。
**现已全部纳入 `looma-zervi/scripts/nginx/`**，并由 `deploy-looma-106.sh` 按目录遍历安装
（安装前自动备份 `*.bak.<时间戳>`，`nginx -t` 通过才 reload）；
`check_tree` 增加硬校验：目录缺失或 `.conf` 少于 4 个 → 直接 FAIL，不允许静默跳过。
另在 `looma-zervi/.gitattributes` 补 `*.conf text eol=lf`，消除 Windows CRLF 导致的
「仓库 blob 与线上文件 sha256 不一致」。

**部署链上还有一个坑（已修）**：`scripts/ci-ssh.sh` 原本只把 4 个**单文件** rsync 到
`releases/<sha>/scripts/`，新目录 `scripts/nginx/` 根本没被传过去 → `deploy-106` 工作流报
`FATAL: 缺 scripts/nginx/` 而红（好在 `check_tree` 在**部署前**拦截，线上 106 未被触碰）。
修复：rsync 源路径写 `$root/scripts/nginx`（**不带尾斜杠**——带尾斜杠会把里面的文件平铺进
`scripts/`，目录就没了）。修复后 CI 通过，发布树含 4 个 `.conf`，
`~/looma/current` 已切到 CI 部署的版本，线上 5 个站点文件 sha256 与仓库逐一核对一致。

#### 🔴 站点纳管后立刻暴露的新 P0：门户站的端点表**其实一直在泄露**

把站点文件纳入 Git 后逐个审，第一眼就看出门户站（`sz`+`bolent.com.conf`）只有

```nginx
location /v1 { proxy_pass http://127.0.0.1:5200; }
```

——**前缀匹配**，没有 `/v1/endpoints` 的精确封堵块（api / tspace 两个站都有）。
线上实测（公网路径）：

```
GET http://106.52.73.17/v1/endpoints   Host: sz+bolent.com
→ 200  {"endpoints":{"_sys":["GET /","GET /health","GET /j/<event_id>"],"account":[...],"admin":[...]}}
```

⇒ **完整端点表可从门户域公开读取**，且 `_sys` 里就列着 `GET /health`。
之前判定「端点表已封堵」只覆盖了 `looma.conf` + api 站 + tspace 站，**漏了门户站**。

**已修复**（2026-12-30，线上已生效）：门户站补 `location = /v1/endpoints` 与
`location = /v1/endpoints/` 两个精确块（`allow 127.0.0.1 / allow ::1 / deny all`），
`nginx -t` 通过 → reload → 复测 `Host=裸域` → **403**；其余 Host 仍 404。
旧配置备份在 `/etc/nginx/sites-available/` 下同目录的 `*.bak.<时间戳>`。

复检口径（公网，5 个 Host × 9 个枚举路径）：除门户站的 `/openapi.json`、`/swagger.json`
返回 **200** 外，其余全部 404/403。那两个 200 是 **SPA 的 index.html**
（2048 字节、`Content-Type: text/html`、与 `/` 响应完全相同），**不是 API spec**，无泄露。

**教训**：封堵必须是**精确匹配块**，前缀反代一律会漏。
`check_boundary_doc_evidence.py` 已补断言：凡站点文件里出现 `location /v1` 前缀反代，
就必须存在带 `deny all;` 的 `location = /v1/endpoints` 块——这条断言本可提前抓住该泄露。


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
