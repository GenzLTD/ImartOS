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

### 1.1 ICP 备案：`szbolent.com`（**2026-12-30 20:00 已完成，状态改写**）

> ⚠️ 本节在 2026-12-30 20:00 之前记录的是「备案未完成、443 全被拦」。**该状态已结束**。
> 下面是当天实测复核后的口径。本次复核推翻的核心旧结论是：**拦截不是「整台源站被封」，
> 而是按请求的 Host/SNI 逐域名判定是否备案**。

| 项 | 内容 |
|---|---|
| **当前状态** | ✅ **`api.`+`api.szbolent.com` 备案已完成，443 放行**。公网直连返回 200 + 真实业务 JSON，TLS 1.3 握手正常、证书 CN 与该域名一致 |
| 仍被拦的域名 | `sz`+`bolent.com`、`tspace.`+`szbolent.com`、`tspace.genz.ltd`、`genz.ltd` 等**未备案域名**（443 握手被掐；80 明文放行） |
| 责任方 | 腾讯云 ICP 备案流程（主体资质 + 地域一致） |
| 路径参考 | `looma-zervi/docs/COMMERCE_ENTITY_DECISION.md` 路径 A/B/C（有限公司 / 个体工商户 / 个人）；周期「执照 1–2 周 + 备案 7–20 工作日」 |
| 解除后动作 | M5 固件**一行不改**即恢复；只需确认 DNS 指向 `106.52.73.17` 且 webblock 解除 |

**实测证据（2026-12-30 20:00）**

```
公网直连         https://api.szbolent.com/v1/jobfair/passport/view?short_id=BP01A7K2
                 → 200 {"headline":"未找到入场记录","kind":"jobfair.checkin","lines":[],"status":"empty","ttl_s":30}
--resolve 到 106 → 200（同上）
裸 TLS 握手      → TLSv1.3  TLS_AES_256_GCM_SHA384，cert CN = api.szbolent.com
```

**同时验证既有封堵措施未因解封而失效**：`/v1/endpoints` → **403**、`/health` → **403**、`/` → **403**、`/healthz` → **200**（设计如此）。

> 域名一律用 hex 构造或服务端自取比对，**绝不手写**：`api.`+`api.szbolent.com` 的 hex 是
> `6170692e737a626f6c656e742e636f6d`（第 7 字节 `0x62`='b'）。本册此前多次因手写域名出错。

### 1.2 Cloudflare 残留记录

`looma-zervi/scripts/poetry-theme-acceptance/README.md` §4 已记录同类问题：

> `tspace.genz.ltd` 经 Cloudflare 访问时曾出现间歇性 302 → webblock，需在 Cloudflare 检查 `tspace` 记录是否残留旧源/旧 A 记录。

**2026-12-30 20:05 复核：该现象不是「间歇性」，也不是 CF 侧的残留记录问题。**
`tspace.genz.ltd` 稳定复现 302 → `webblock.html?d=tspace.genz.ltd`，CF 边缘本身健康
（证书 `CN=genz.ltd`，Google Trust Services，2027-02-18 到期），**问题在回源**：
CF 回源到 `106.52.73.17:443` 时，源站 IP 的网络层按 SNI 掐断了未备案域名的 TLS 握手。

CF-RAY 落点在本轮为 **LAX**（此前记录为 AMS）—— 边缘节点会变，**但拦截稳定复现**。

⇒ **不需要**去 CF 控制台核查残留 A 记录。要解决的是给 `genz.ltd` 备案，
或把 tspace 挂到已备案的 `api.szbolent.com` 下（见 §2.4 方案 D）。

### 1.3 退租与拓扑收敛（2026-12-30 确认）

**已退租、不再访问的三处**：

| 资源 | 角色 | 状态 |
|---|---|---|
| `47.115.168.107` | 门户机 | **已退租** |
| `1.14.202.161` | `.com.cn` 后端机 | **已退租** |
| `sz`+`bolent.cn` | 个人备案域 | **已退租** |

> 以上三处**一律不再访问**。`SZBOLENT_COM_CN_CUTOVER_CHECKLIST.md` 描述的双机方案已成历史文档，
> 不再是待执行计划；`.com.cn` 的 A 记录也不应再指向 `1.14.202.161`。

**当前唯一保留机**：`106.52.73.17`（**2026-12-30 20:00 起：`api.`+`szbolent.com` 已备案，该域流量可合法上线**）。

> ⚠️ 更正：本句在 20:00 之前写的是「ICP 备案**未完成**，尚不合法上线」。
> 备案已按**域名**完成，因此「未备案域名不可上线」仍成立，但不再适用于 `api.`+`szbolent.com`。

因此：
- 上一版登记册里「把 `.com.cn` 的 A 记录改指 `106.52.73.17`」的建议**作废**——`.com.cn` 已无服务可指，且该域名当前在公网 DNS 上已 **NXDOMAIN**（连 NS 委派都没有了）。
- `api.`+`szbolent.com` 的生产流量**自 2026-12-30 20:00 起可正常承载**（实测 200 + 业务 JSON）。
- 其余**未备案域名**（`sz`+`bolent.com`、`tspace.*`、`genz.ltd`）在备案完成前**不承载**生产流量。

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

**2026-12-30 20:00 补充：拦截是按域名判定的，不是整台源站被封。**
同一台 `106.52.73.17` 上，已备案的 `api.`+`szbolent.com` 的 443 **完全可用**（TLS 1.3、证书 CN 正确、200 + 业务 JSON），
而未备案的 `sz`+`bolent.com`、`tspace.`+`szbolent.com`、`tspace.genz.ltd` 的 443 仍被掐断。⇒ 「备案未完成 ⇒ 443 全断」是**过度推广**，正确口径见 §2.3 的逐域名矩阵。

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
| `api.`+`szbolent.com` | A → `106.52.73.17` | 直指源站，**无 EdgeOne CNAME**；**已备案，443 可用**（20:00 实测） |
| `sz`+`bolent.com` | A → `106.52.73.17` | 同上 |
| `tspace.`+`szbolent.com` | **NXDOMAIN** | 已无解析 |
| `sz`+`bolent.cn` | **NXDOMAIN**（连 NS 都没有） | 域名已不在 DNS 委派中 |
| `tspace.genz.ltd` | A → Cloudflare（`172.67.144.95` / `104.21.71.99`） | 境外边缘（CF-RAY 落点会变：20:05 实测为 `LAX`，此前为 `AMS`），**回源仍被备案拦截稳定打回**（`genz.ltd` 未备案） |
| `genz.ltd` / `www.genz.ltd` | **NXDOMAIN** | 根域无解析（20:05 实测） |
| `genz.cn` / `www.genz.cn` | A → `8.210.105.177` | 20:05 实测 |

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

### 2.2 生产 API 直连实测（**2026-12-30 20:00 更新：443 已通**）

> ⚠️ 本节 2026-12-30 20:00 已更新。`.com.cn` 已退租且公网 DNS NXDOMAIN 这一点不变；
> 但「443 从公网一律被备案拦截掐断」**已不成立** —— 备案按域名完成后，
> `api.`+`api.szbolent.com` 的 443 从公网直连返回 200 + 业务 JSON（见 §1.1 实测证据）。
> 下面的 80 明文口径仍然有效，作为**未备案域名**的对照与降级手段。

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

### 2.3 备案拦截的作用维度矩阵（**2026-12-30 20:00 逐域名复核后**）

同一台源站 `106.52.73.17`，从公网（非源站本机）发起，**按 Host/SNI 逐域名实测**：

| Host / SNI | 是否备案 | HTTP 80 | HTTPS 443 |
|---|---|---|---|
| `api.`+`szbolent.com` | ✅ **已备案** | **301** → 443 | **200 + 真实业务 JSON**（TLSv1.3，证书 CN 正确） |
| `sz`+`bolent.com` | ❌ 未备案 | **200** | TLS 握手被掐断（TCP 可连，收不到 ServerHello） |
| `tspace.`+`szbolent.com` | ❌ 未备案 | **200**（tspace 80 站） | TLS 握手被掐断 |
| `tspace.genz.ltd` | ❌ 未备案（`genz.ltd` 未备案） | — | 经 CF 边缘 → **302** → `webblock.html?d=<host>`（回源被打回） |
| `genz.ltd` / `genz.cn` / `sz`+`bolent.cn` | ❌ 未备案 | **200** / 404 | TLS 握手被掐断 |
| 纯 IP（无 Host 语义） | — | **200**（走 `looma.conf` default_server） | TLS 握手被掐断 |
| 源站本机 / 同机房回源节点 | — | 200 | **200**（握手正常，443 default_server 生效） |

三条关键结论（**已按 20:00 实测更正**）：

1. **拦截按域名判定，不按协议，也不按源站 IP 整体。**
   同一台源站、同一时刻：已备案域名的 443 返回 200 + 真实业务 JSON，
   而未备案域名的 443 握手被掐断 —— 差别在域名，不在协议、不在源站 IP。
2. **80 明文对所有 Host 放行**——差别同样不在协议：连无关 Host 走 80 也返回 200。
3. **换 CDN 没用**：Cloudflare 回源同样被 302 打回
   ⇒ 拦截发生在源站 IP 的网络层，按 SNI 判定域名是否备案。

### 2.4 M5 直连 106 的方案矩阵（**2026-12-30 20:00 更新落地状态**）

**根因（历史，已解除）**：备案未完成期间，腾讯云在源站 IP 的网络层按 SNI 掐断
`api.szbolent.com` 的 TLS 握手 ⇒ 固件永远拿不到数据。
固件本身没问题（域名字节正确，`setInsecure()` 已开）。

**2026-12-30 20:00 起，`api.`+`szbolent.com` 备案已完成，443 直接可用** ⇒ **方案 F 已实现，且固件一行不重烧即可**。

| # | 方案 | 备案依赖 | 固件改动 | 链路加密 | 额外成本 | 就绪度（2026-12-30 20:00） |
|---|---|---|---|---|---|---|
| **F** | 直接用 `https://api.`+`szbolent.com` | ✅ **已备案** | **不改** | ✅ HTTPS | 0 | ✅✅ **根治，已落地**：公网直连 200 + 业务 JSON，TLS 1.3 正常 |
| **C** | **base URL 存 NVS**，串口 `base <url>` 热改 | 无 | 一次性改造 | 取决于所选 base | 0 | ✅ **已落地**（`458fd35`）：`base`/`base test`/`status` 可见，**零重烧切域名** |
| **A** | base 改 `http://106.52.73.17`，`httpGet()` 走明文客户端 | 无 | 改 1 处 base | ❌ 明文 | 0 | ⚠️ **降级手段**：80 对未备案域名放行；保留在固件分支里，非备案域名时用 |
| **B** | A + 设备共享密钥（请求头带密钥，nginx 校验） | 无 | 改 1 处加 header | ⚠️ 密钥代替 TLS | 0 | 备选：给未备案域名的场景加一层设备级鉴权 |
| D | 已备案域名 A 记录改指 106 + 该域 vhost | 需该域已备案 | 改 base | ✅ HTTPS | 域名/证书 | ⚠️ **前提已变**：`api.`+`szbolent.com` 已满足；若要启用 `tspace.`+`szbolent.com` 则需先加 A 记录 |
| E | 境外免备案节点做 TLS 终止，反代到 `http://106.52.73.17` | 无（境外免备案） | 改 base | ✅ HTTPS | ¥30–60/月 | 备选：给 `genz.ltd` 备案前的临时方案，**跨境链路抖动** |

**当前推荐路径：F + C。** 固件默认 base 已改回 `https://api.`+`szbolent.com`（已备案），
NVS 里仍可串口 `base <url>` 随时切到任何 base（含明文降级或境外节点），**零重烧**。

实现要点（`GenzLTD/m5stack-cores3-lite`，改动在 `src/main.cpp`）：
- `httpGet()` 按 URL 前缀分支：`https://` 用 `WiFiClientSecure`（`setInsecure()`），`http://` 用明文 `WiFiClient`。
- base 从 `g_prefs.getString("base_url", 默认)` 读，串口 `base <url>` 热改，`base`/`status` 可见。
- **现场诊断（2026-12-30 新增）**：`wifi scan` / `wifi status` / `base test` 三个串口命令。
  换场地时最费时间的判断是「连不上是密码错、SSID 不存在，还是 AP 在 5GHz 而 ESP32-S3 物理扫不到」，
  这三个命令把判断从「猜」变成「看」——`wifi scan` 会明确提示 2.4 GHz 可见性与
  「当前 SSID 不在 2.4 GHz 扫描结果里」，`base test` 直接给出后端可达性。



### 2.5 换场地 WiFi 重配实测（2026-12-30 19:54–20:00）

**场景**：从旧场地（`外服--szfesco`）换到新场地，M5 StickS3 需重新注入 WiFi 凭据。

**注入路径**：固件已有 `wifi <ssid> <pass>` 串口命令（写 NVS + 立即重连），
**不需要**重编译、不需要 esptool 改 flash、不需要拆机。

#### 关键结论：ESP32-S3 射频只有 2.4 GHz，5 GHz AP 物理上扫不到

第一次注入 `szpeter_5G` 失败，日志是 `NO_AP_FOUND`——**与密码无关**。

| 观测 | 含义 |
|---|---|
| 新场地 AP：`netsh wlan show interfaces` → 频段 **5 GHz**、信道 149、802.11ax | PC 用 Intel AX200 双频卡，能连 |
| 乐盛 ESP32-S3 数据手册：2.4 GHz Wi-Fi (IEEE 802.11b/g/n)，射频规格「2412 ~ 2484 MHz」 | **ESP32-S3 没有 5 GHz 前端**，扫不到也连不上 5 GHz AP |
| 同一路由器 BSSID `5c:78:f8:79:1b:**fc**`（5 GHz）与 `5c:78:f8:79:1b:**f8**`（2.4 GHz 信道 6） | 同一台机的两个频段，**SSID 不同名** |
| 改注 `szpeter` → `STA Connected ... Channel: 6, Auth: WPA2_PSK`，`wifi=3` | 2.4 GHz 一注即通 |

> ⚠️ **教训一：PC 扫不到 ≠ AP 不存在。** PC 双频卡会漫游到 5 GHz，`netsh` 只列出 `szpeter_5G`；
> 但 2.4 GHz 的 `szpeter` 一直在广播，M5 能扫到。**判断 AP 是否存在要用设备侧实测。**

> ⚠️ **教训二：双频 SSID 不要同名。** 同名时 PC 会自动漫游到 5 GHz（PC 一切正常），
> 而 ESP32 只在 2.4 GHz 扫描，能否连上完全取决于路由器是否广播同名的 2.4 GHz BSSID，行为不直观。

#### 固件的凭据优先级（`src/main.cpp` `setupWifi()`）

```cpp
g_wifiSsid = g_prefs.getString("wifi_ssid", "");   // NVS 优先
if (g_wifiSsid.empty()) g_wifiSsid = GATEWAY_WIFI_SSID;  // 编译期宏兜底
```

⇒ **NVS 一旦有值，编译期 `M5_WIFI_SSID`/`M5_WIFI_PASS`（`tools/wifi_env.py`）就永远不生效**。
所以「重编译烙新密码」对已配过网的设备**无效**，必须走串口 `wifi` 命令或离线改 NVS。

实测固件 binary（两个 env 各 1.4 MB）中 `szfesco`/`外服`/`11639133`/`szpeter` **全部 0 命中**
⇒ 之前的编译**没有**把凭据烤进 flash，密码只存在于 NVS。

#### 新增固件诊断命令（本次改动的产物）

| 命令 | 作用 |
|---|---|
| `wifi scan` | 列出本机 2.4 GHz 可见 AP（SSID/RSSI/信道）；目标 SSID 不在结果里时明确提示频段可能 |
| `wifi status` | 打印当前 SSID/IP/RSSI 与 `WiFi.status()` 的**可读名字** |
| `base test` | 主动探一次后端，直接给出可达性结论 |
| `wifi <ssid> <pass>` | 写 NVS 并立即重连（既有） |
| `base` / `base <url>` | 读/改后端接入地址（既有） |

> `WiFi.status()` 的 **1 是 `WL_NO_SSID_AVAIL`（找不到 SSID），不是「已连接」**——
> Arduino 的 `wl_status_t` 里 3 才是 `WL_CONNECTED`。实测日志里 `wifi=1` 很容易被误读，故固件现在直接打出名字。

> ⚠️ **另一个同类的坑（2026-12-30 编译期才暴露）：Arduino-ESP32 2.0.x 的扫描 API 语义与直觉相反。**
>
> | 写法 | 实际语义 | 踩坑后果 |
> |---|---|---|
> | `WiFi.scanNetworks(async=true)` | 成功发起时返回 **`WIFI_SCAN_RUNNING`(-1)**，不是 0，也不是网络数 | 按 `rc < 0` 判失败 → **把成功发起误判成失败**，扫描永远不会启动 |
> | `WiFi.scanComplete()` | 返回 `int16_t`：`-1`=仍在扫描，`-2`=失败/框架内部超时，`>=0`=完成且**该值就是网络数** | 按 `if (!scanComplete())` 判完成 → 扫描还在跑就去读结果 |
> | `WiFi.scanCount()` | **这个 API 不存在**（只有私有的 `_scanCount`） | 编译直接失败 |
>
> ⇒ 网络数只能取 `scanComplete()` 的返回值。固件已按真实语义实现，
> 并在 `tools/check_boundary_doc_evidence.py` 里加了断言锁住（防止再写回错误语义）。

#### 本次现场设备映射

| COM | 身份 |
|---|---|
| COM4 | M5 StickS3 hub（`458fd35`），peer `BP01A7K2` + `defc` |
| COM5 | AI Passport 工牌 A7K2 |
| COM6 | AI Passport 工牌 DEFC |

工牌侧回报 `"waiting for wifi"` / `"106 view unavailable"` ⇒ 断链根因就是 M5 的 WiFi；
WiFi 一通，BLE 组网 → 106 后端 → 工牌渲染整条链路自动恢复（实测两个 peer 均 state=3，均拿到后端 view）。

### 2.6 ✅ 已修复：真机 HTTPS 400 —— Arduino HTTPClient 的 use-after-scope（2026-12-30 21:00 真机定位）

烧录新固件到 COM4 的 M5 StickS3 后，`base test` 稳定返回 **HTTP 400**，工牌只能拿到降级兜底。
但同一台 PC 用**完全相同的请求头**打同一地址返回 **200 + 真实业务 JSON**
⇒ 与域名、备案、网络都无关，问题在设备侧。

**400 的正文就是答案**。PC 侧复现「明文打 443」得到 nginx 的原话：

```
HTTP/1.1 400 Bad Request
<title>400 The plain HTTP request was sent to HTTPS port</title>
```

⇒ 设备的请求**根本没走 TLS**，是明文打到 443 端口。

**根因：use-after-scope**

```cpp
if (useTls) {
  WiFiClientSecure secure;             // 局部对象
  secure.setInsecure();
  started = http.begin(secure, url);   // ← HTTPClient 只存下它的指针
}                                     // ← 这里 secure 就析构了
code = http.GET();                    // ← 之后才用 → _client 是悬垂指针
```

`HTTPClient::begin(client, url)` **只保存 client 的指针**，真正使用它是在后面的 `http.GET()`。
client 出了作用域即析构，HTTPClient 里留下悬垂指针；再去读已释放内存里的 socket 状态，
`connected()` 误判成「已经连上了」，于是**跳过 TLS 握手**，把请求明文写进旧 fd。
Arduino 官方例程把 client 放在全局（或与 HTTPClient 同生命周期），正是为此。

**修复**（`m5stack-cores3-lite` `18df1af`）：两个 client 提到函数作用域，覆盖 `begin()` 与 `GET()` 全程。

**配套的可观测性改进**（同一次改动）：
- `httpGet()` 对**任何**状态码都取回响应体 —— 4xx 的正文往往就是唯一线索（本次直接点名了成因）
- `fetchViewFrom106()` 记录失败原因与 URL —— 此前取数失败只是静默降级，日志看不出任何异常

**真机复测结论（COM4，2026-12-30 21:05）**：
- `base test OK code=200 body=ok`（TLS 正常，已备案域名 443 打通）
- 两块工牌都拿到**后端真实视图**：`"status":"empty","headline":"未找到入场记录"`
- 降级兜底 **0** 条（修复前每轮都有 `"status":"degraded"` / `"106 view unavailable"`）

⇒ **已备案域名的 HTTPS 链路在真机上已完全打通**，工牌端到端可用。

> ⚠️ 排查这一类「设备侧 HTTP 异常」的通用顺序（本次走了弯路，值得记）：
> 1. **先看 4xx 的正文**，不要只看状态码 —— nginx / 后端的正文通常直接点名成因
> 2. **PC 同请求对照** —— 同 URL 同请求头，PC 通则问题在设备侧
> 3. **逐项排除 TLS 层** —— SNI 有无、SNI 用裸域、TLS 1.2 / 1.3、换 Host；
>    本次 7 种组合全部 200，才把 TLS 层排除掉
> 4. **回头读自己写的代码** —— 不是读文档，是读自己那段「看起来对」的代码

---

### 2.7 ✅ 已修复：hub 侧两个「让第三块牌接不进来」的缺陷（2026-12-30 22:00 真机定位）

第三块工牌上电后，hub 一直只显示 `PEERS 2/3`。PC 侧用 bleak 独立扫描确认：
空中的 `Passport-*` 广播**只有 3 个** —— `Passport-A7K2`、`Passport-DEFC`，
以及 `Passport-HUB1`（那就是 hub 自己的 peripheral 广播）。
**第三块牌压根没在发广播**，这是牌侧问题（`ai-passport-pilot/main/identity_app.c:339-344`：
short_id / entry card 字段无效时直接 `return`，`passport_link_start()` 永远走不到，
**BLE 根本不启动**）。要确认需把那块牌插上本机 USB 读启动日志。

但顺这条线查下去，在 hub 侧发现了**两个独立缺陷**，每一个都足以让新牌接不进来：

#### (1) 扫描候选是「单槽变量」，后到的候选会覆盖先到的

```cpp
// 旧代码：每个候选都覆盖，前面的直接丢
if (isSavedPeerAddress(address)) return;
g_targetAddress = address;          // ← 单槽：覆盖
g_scanResult = true;
if (g_scan != nullptr) g_scan->stop(); // ← 命中第一个就停扫描
```

两个叠加问题：

1. **后到的候选覆盖先到的** —— NimBLE 扫描回放顺序由地址决定，先来后到不可控。
2. **命中第一个就停扫描** ⇒ 一轮扫描最多只看得见一块牌。

而后到的候选通常正是**已经连着**那块牌（它在持续广播、报文最多），
于是新上电的牌永远被覆盖、永远排不上队。
现场表现就是「只能连上先上电的那几块，后上电的怎么都不行」。

**修复**：单槽变量换成**线程安全的候选队列**（`std::deque` + `std::mutex`；
扫描回调跑在 NimBLE 主机任务上、loop 跑在 Arduino 任务上，必须加锁）——
回调只入队（带去重）且不再停扫描；loop 每次取一个候选去连，连接前先 `g_scan->stop()`。
队列深度用 `status`（`pending=`）与 `targets` 命令可见。

#### (2) hub 漏了给牌回 pong ⇒ 牌每 40 秒必然自杀一次

牌侧 keepalive（`ai-passport-pilot/components/device_link/src/device_link_session.c:389-399`）：

```c
if ((uint32_t)(now_ms - session->last_ping_ms) < DL_PING_INTERVAL_MS) return;  // 10s
session->last_ping_ms = now_ms;
if (session->ping_missed >= DL_PING_MISS_LIMIT) {   // 3
    set_state(session, DL_STATE_FAULT);             // → ble_gap_terminate(hci_reason=19)
    return;
}
session->ping_missed++;
send_ping(session);          // 牌**主动**发 ping
```

`ping_missed` **只在收到 `"pong"` 时清零**（第 353–354 行）。
而 hub 的 `handleFrame()`（牌通道）里**只有 `"pong"` 分支、没有 `"ping"` 分支** ——
回 pong 的代码只存在于 **Harmony 通道**（`main.cpp` 的 `handleHarmonyFrame`）。
⇒ 牌每 10s 发的 keepalive ping 永远得不到应答：

| 时刻（相对连接） | 牌侧 tick | `ping_missed` | 结果 |
|---|---|---|---|
| t+10s | tick1 | 1 | 发 ping，hub 不回 |
| t+20s | tick2 | 2 | 发 ping，hub 不回 |
| t+30s | tick3 | 3 | 发 ping，hub 不回 |
| t+40s | tick4 | ≥3 → **FAULT** | **牌主动 terminate 连接** |

**真机日志完全对得上**（COM6 = `Passport-DEFC`，150 秒长时抓取）：

```
I (131747) passport_link: connected, mtu=247
W (171856) passport_link: session requested disconnect
I (171856) NimBLE: GAP procedure initiated: terminate connection; conn_handle=1 hci_reason=19
I (172149) passport_link: disconnected reason=534
I (172151) passport_link: advertising as Passport-DEFC with service f037f70b-...
```

- 连接时刻 131747 → 断链时刻 171856 = **40109 ms**，与模型的 40s 误差 0.1s
- 两轮断链间隔 129856 → 171856 = **42000 ms**（40.1s 存活 + 1.9s 重连），完全等周期
- `hci_reason=19` = `BLE_ERR_REM_USER_CONN_TERM`（本地主机主动终止）
- `reason=534` = `BLE_HS_HCI_ERR(0x16)` = HCI 错误 0x16「Connection Terminated By Local Host」
  ⇒ **是牌自己掐的链路，不是 hub 掉线**

⇒ 这解释了此前「两块牌反复掉线、但日志里又没有任何异常」的怪现象：
**不是随机掉线，是每 40 秒一次的定时自杀。**

**修复**：hub 的 `handleFrame()` 补上 `"ping"` 分支，按牌侧协议回
`{"v":1,"t":"pong","m":"<原 id>","d":{}}`。

> ⚠️ 协议对称性提醒：本协议的 keepalive 是**双向**的 —— hub 每 10s 向牌发 ping
> （牌会回 pong，hub 收得到），牌也会每 10s 向 hub 发 ping（hub **原本不回**）。
> 只实现单向就必然踩中对方的看门狗。

**真机复测结论（COM4 + COM5 + COM6，2026-12-30 22:05–22:10）**

烧录后联合抓 240 秒（hub 与两块牌的串口同时抓）：

| 指标 | 修复前 | 修复后（240 秒实测） |
|---|---|---|
| 牌侧 keepalive ping 被 hub 收到 | — | **50**（≈2 牌 × 24 轮，完整无缺） |
| hub 回出的 pong | **0**（分支根本不存在） | **50**（**100% 应答**） |
| 牌侧主动断链 `session requested disconnect` | 每 40s 一次 | **0** |
| hub 侧 `cleanup:` 掉线 | 每 40s 一次 | **0** |
| 牌侧 uptime | 40s 一断 | **431932 ms（7.2 分钟）不断链** |

⇒ 40 秒定时自杀**已消除**，链路稳定。

**残留观察（不致命，已知悉）**：hub→牌方向仍有约 37% 的 ping 收不到 pong
（240s 内 hub 发 48 次、只收回 30 次 pong）。原因是牌侧在推屏显 notify 时
TX 缓冲忙，pong 被挤掉；**hub 侧没有 missed-pong 看门狗**，所以不影响连通性，
而牌侧看门狗只认「自己发的 ping 有没有被回」—— 那一条是 100%。
若后续要把 hub 侧也做成双向看门狗，需先修牌侧 notify 与 pong 的排队。

> 📌 第三块牌的结论不变：**它不在广播**，不是 hub 的锅。
> PC 侧深度扫描 25 秒，带 passport 服务 UUID 的设备只有 2 个
> （`Passport-HUB1`=hub 自己、`Passport-DEFC`）；另外 3 个是无关设备
> （TI 传感器 + 两个匿名设备）。牌一旦连上 hub 就停止广播（peripheral 规范），
> 所以「扫不到」≠「没连上」，但**从未见过第三块牌的任何广播**。
> 判定为牌侧 `identity_app.c:339-344` 的身份门槛没通过 ⇒ BLE 压根没启动。
> 要坐实需把那块牌插上本机 USB（当前只有 COM4=hub / COM5=A7K2 / COM6=DEFC）。
>
> ⚠️ **2026-12-31 05:13 更正（见 §2.9）**：上面这段判定在 05:13 被实测推翻 ——
> 那块牌上电后**确实在广播**（`Passport-C9M4` @ `20:25:65:03:48:86`）、
> **确实被 hub 认领**（`peers=3/3`、`bound peer=BP02C9M4`），
> 且**牌侧没有任何身份门槛问题**（COM3 日志无 `entry card fields invalid`）。
> 真正的原因是**它当时没上电**（2026-12-30 的现场只有 COM4/COM5/COM6 三块牌）。
> 上面这段保留原文是因为它如实描述了**当时**的观测；结论请以 §2.9 为准。

### 2.8 ✅ 已修复：取数阻塞 BLE 主循环 + DNS 卡死需人工重启（2026-12-30 22:30–23:00 真机定位）

修完 §2.7 的两个缺陷后真机复测，发现**取数（后端视图）会把 BLE 主循环卡死**，
进而让刚修好的牌侧 keepalive 再次断档。现场表现与「牌又掉线」完全一样，
但根因在 WiFi 侧。

**现场证据（COM4 抓包）**

```
[ 56543] sendRequest(): request type: 'GET'
[ 63551][E][WiFiGeneric.cpp:1583] hostByName(): DNS Failed for <api 子域>
[ 63559][D][HTTPClient.cpp:1163] connect(): failed connect to <api 子域>:443
[ 70620] hostByName(): DNS Failed          ← 每次间隔恰好 7.04 秒
[ 83100] hostByName(): DNS Failed
[ 90168] hostByName(): DNS Failed
[106899][D][HTTPClient.cpp:1163] connect():  connected to <api 子域>:443
[107486][V][HTTPClient.cpp:1264] handleHeaderResponse(): RX: 'HTTP/1.1 200 OK'
[gw:0] tx result_show {... "status":"empty","headline":"未找到入场记录" ...}
```

**三条独立的根因链**

1. **DNS 解析失败一次要 7 秒**（lwIP 自己的重试超时，HTTPClient 的
   `setTimeout(4000)` 管不到它）。这段时间 Arduino loop 完全停摆 ⇒
   既发不出牌侧 ping，也处理不了收到的牌侧 ping（RX 数据要先经
   `rxPending` 排队，等 loop 回来才组帧）⇒ **牌侧 keepalive 断档**。
2. **`tickPeers()` 一轮里给每块到期的牌各取一次数** ⇒ N 块牌就是 N×7 秒连续阻塞。
3. **取数失败后还会再打一次 fallback**（同一个 host）⇒ 阻塞时间直接翻倍。

**⇒ 这一条直接反噬 §2.7 的修复**：DNS 卡住时，牌侧连续 3 个 10 秒窗口
收不到 pong ⇒ `ping_missed` 累到 3 ⇒ 牌自己 FAULT 断链（hci_reason=19）。

**修复（`m5stack-cores3-lite` 下一提交）**

- `httpGet()` **先做 DNS 预解析**：`WiFi.hostByName(host, ip)`。
  解析不了 = 设备侧 DNS/ARP 状态坏了；解析得了却连不上 = 别的原因，
  两者分开处理，不再混为一谈
- **传输层失败（code < 0）不再打 fallback**（同一 host，再打一次只是把阻塞翻倍）；
  只有 HTTP 层 4xx/5xx（主机是通的）才试 fallback
- **退避熔断**：后端刚失败过，15 秒窗口内直接下发降级视图，不再连着卡
- **`tickPeers()` 一轮只给一块牌取数**：先把所有 peer 的 ping 发完，再取一块
- **WiFi 自愈**：连续 3 次 DNS 解析失败 ⇒ `WiFi.reconnect()` 重建 DHCP 租约。
  这正是「卡住半小时只有人工重启能解开」的那个状态

**另一个现场坑（不是缺陷，是工具用法）**

用 `esptool.py` 直接复位这块板子会失败：
`A fatal error occurred: Unable to verify flash chip connection (No serial data received.)`
—— 它的 ROM stub 通路是坏的。
本仓库 `platformio.ini` 的 sticks3 环境本来就配了 `upload_flags = --no-stub`。
⇒ **要复位就用 PlatformIO 烧录**（`pio run -e m5stack-sticks3 -t upload --upload-port COM4`），
它自带 `--no-stub` + RTS 硬复位。

**重启后的健康度（150 秒观测）**

| 指标 | 卡死时 | 重启后 |
|---|---|---|
| DNS 解析失败 | 每次 7 秒超时，连续 5 次 | **0** |
| 取数失败 | 全部失败 | **0** |
| HTTP 200 | 0 | **9** |
| 下发真实视图 | 0（全是 degraded） | **9** |
| 连接掉线 | — | **0** |
| 牌 ping / hub 回 pong | — | **30 / 30（100%）** |

⇒ **设备可以卡在「DNS 一直解析失败」的状态里长达半小时**：期间后端明明是好的
（PC 同域名 200）、PC 也能通，只有重新走 DHCP 才能解开，现场只能靠人工重启。
这条已做成固件自愈。

> ⚠️ 顺带确认：**M5 与 PC 不在同一 SSID**。PC 连的是 `szpeter_5G`（5 GHz），
> M5 连的是 `szpeter`（2.4 GHz，ESP32-S3 物理上只能连 2.4 GHz）。
> 两者同网段（192.168.3.0/24）但不同 SSID，排查网络问题时别把它们当成同一网络。

#### 2.8.1 最终定位：坏掉的只有 DNS 这一层（场地网络问题，非固件缺陷）

逐层排除后收敛得非常干净：

| 层 | 判定 | 证据 |
|---|---|---|
| BLE / 牌侧 | ✅ 正常 | ping 30 / pong 30，掉线 0 |
| WiFi 关联 + DHCP | ✅ 正常 | `STA IP: 192.168.3.109, MASK: 255.255.255.0, GW: 192.168.3.1` |
| 出站 TCP | ✅ 正常 | `base http://106.52.73.17/healthz` → **200 OK，41ms 建连** |
| **DNS 解析** | ❌ **全挂** | `hostByName(): DNS Failed`，每次卡 7.04 秒 |

⇒ **路由器（192.168.3.1）的 DNS 不回应这台 M5 的查询**，但回应该 PC 的
（PC 同域名 200）。PC 与 M5 连的是同一台路由器的两个射频
（2.4 GHz `b4:a8:98:87:c6:48` / 5 GHz `b4:a8:98:87:c6:41`），
同网段、不同 SSID，**只有 M5 这台的 DNS 被打不通**。

**现场可用的绕行（已实测）**：把接入地址临时切到**明文 IP**（固件本来就支持）：

```
base http://106.52.73.17
```

⇒ 实测 4 次取数全部 **HTTP 200 + 真实业务视图**
（`"status":"empty","headline":"未找到入场记录"`）、0 降级、0 掉线、0 DNS 失败。
固件里的**编译期默认值仍是已备案的 HTTPS 域名**，NVS 只是热改项，
所以现场用完切回即可（`base https://<已备案域名>`），或清 NVS 恢复默认。

**这条同时暴露了一个产品级问题**：现场 WiFi 的 DNS 不靠谱，
而接入地址写死域名就完全依赖它。⇒ 真要商用，接入地址应该支持
「域名 + 兜底 IP」或「直接写 IP + Host/SNI」，而不是只有域名一条路。
（§2.4 的方案矩阵里那条「临时走 80 明文」正好是这个坑的先兆。）

### 2.9 ✅ 第三块牌实机接入 + 候选队列化实战闭环（2026-12-31 04:40–05:45 真机复测）

§2.7 末尾那句「第三块牌不在广播，不是 hub 的锅」在 **2026-12-31 05:13 被实测推翻**。
牌在 05:13 前后上电后，四层证据同时转正：

| 层 | 判定 | 证据 |
|---|---|---|
| USB 枚举 | ✅ | COM3 由幽灵实例复活为 `Status=OK`（`USB\VID_303A&PID_1001&MI_00\7&DC2588&0&0000`） |
| BLE 广播 | ✅ | PC 侧深扫抓到 **`Passport-C9M4` @ `20:25:65:03:48:86`，RSSI=-53，带 passport 服务 UUID** |
| hub 侧 | ✅ | **`peers=3/3`**；收到 `hello_ack` 后 `bound peer=BP02C9M4` |
| 牌侧串口 | ✅ | COM3 uptime 仅 ~60s、**无 `entry card fields invalid`**、`link display show: 未找到入场记录` |

**第三块牌身份**：`short_id=BP02C9M4`、固件 `passport-pilot/0fcaac1`、
BLE MAC `20:25:65:03:48:86`、屏幕 240×320、keys=3、psram=false。

#### 2.9.1 结论修正：根因是物理上电/USB 枚举时机，不是 hub 逻辑

- §2.7 修的两个缺陷（候选单槽覆盖、漏回 pong）**真实存在、确已修复**，但**不解释这次**：
  牌只要真的上电并在广播，队列化改造就能把它认领进来。
- §2.7 对牌侧的判定（「`identity_app.c:339-344` 身份门槛没通过 ⇒ BLE 压根没启动」）
  **同样不成立** —— 2026-12-30 22:00 那一刻它确实没在广播，但原因是**没上电**，
  不是身份门槛。
- ⇒ 正确表述：**「第三块牌接不进来」是上电/枚举时机问题；hub 侧那两个缺陷是
  同期独立发现并已修复的真 bug，但与本次接入失败无因果关系。**

#### 2.9.2 候选队列化改造的实战闭环（180 秒三卡联合验证）

| peer | 牌 | ping | pong | 取数 short_id |
|---|---|---|---|---|
| gw:0 | BP01A7K2 | 18 | 18 ✅ | `short_id=BP01A7K2` |
| gw:1 | defc | 17 | 17 ✅ | `short_id=defc` |
| gw:2 | **BP02C9M4** | **18** | **18** ✅ | **`short_id=BP02C9M4`** |

- **牌侧主动断链 `session requested disconnect` = 0** ⇒ 40 秒自杀彻底修复，第三块牌同样免疫。
- DNS 失败 0、取数降级 0、WiFi 自愈 0；结果推送 16 次、牌侧回 `result_ack shown=1` 15 次。

**更硬的证据 —— 队列化在真实故障里自动救回了一张牌**：180 秒内 DEFC 掉线 1 次
（`NimBLEClient: disconnect; reason=520` = `BLE_HS_HCI_ERR(0x08)` = Connection Timeout），
hub 随即自动走通全链路：

```
[gw:1] cleanup: disconnected addr=98:c3:77:f4:3d:da
[gw:-1] scan candidate name=Passport-DEFC addr=98:c3:77:f4:3d:da
[gw:-1] claim target addr=98:c3:77:f4:3d:da
[gw:1] rx hello_ack ... short_id=defc
[gw:1] bound peer=defc fw=passport-pilot/554d9d9 addr=98:c3:77:f4:3d:da
```

⇒ 「单槽覆盖 → 候选队列化」改造在真实掉线场景下**自动重连 + 重新绑定成功**，
这是该改造至今最硬的实战证据（此前只有代码级断言）。

#### 2.9.3 「插上了却枚举不出来」的成因：USB 总线瞬时复位

2026-12-31 **04:19:22**，COM4 / COM5 / COM6 三块板的 `LastArrivalDate` **完全相同**
⇒ USB 总线上发生过一次瞬时断电/复位；而 hub 固件 uptime 连续（16.1M ms ≈ 4.5 h，≈00:11 启动）
⇒ **只重置了 USB 外设侧，没有重启芯片**。

⇒ 任何新插到这个 hub 上、没跟上那次复位的设备，都会退化成和 COM3 一样的幽灵实例
（枚举出又立刻消失）。**排查「插上了却读不到日志」时，优先怀疑供电/接触/复位，而不是固件。**

#### 2.9.4 「枚举到 COM3」可能是系统残留，不是新设备

`COM3` 对应的设备实例 `7&DC2588`：

| 属性 | 值 | 含义 |
|---|---|---|
| `LastArrivalDate` | 2026-12-27 12:58:36 | 最后一次出现 |
| `LastRemovalDate` | **2026-12-27 23:22:15** | 最后一次消失 |
| 当前 `Status` | `CM_PROB_PHANTOM`（或 `Unknown`） | 幽灵实例，系统保留记录但设备不在 |

⇒ 判别方法：**别看枚举输出，看 `LastArrivalDate` / `LastRemovalDate`**。
12-31 05:13 之前它一直是幽灵（27 日晚就拔了）；05:13 牌上电后才真正复活。

#### 2.9.5 业务侧：三张牌在 106 上都没有入场记录（非故障）

三张牌的取数请求全部命中后端、HTTP 正常、**零降级标记**，返回的都是
`status=empty` / `headline=未找到入场记录` ⇒ 这是 106 的**真实业务应答**，
不是固件降级视图。**要验证真链路必须在 106 侧造入场记录数据**，
否则牌屏永远只显示「未找到入场记录」。

#### 2.9.6 遗留：docs 仓的「行尾假 diff」（备份盘上同步修不掉）

`docs` 仓在备份盘上长期报 DIRTY，但**工作区 / HEAD blob / index blob 三者字节完全相同**
（72150 字节、797 行、去空白后逐字节一致）。根因是行尾口径切换的历史遗留：

- 仓级 `core.autocrlf=true`，`.gitattributes` 写的是 `* text=auto eol=lf`；
- 该文件入库时是 **CRLF 版** blob（`75da071`），git 按 LF 口径 clean 出来的
  是 `2b1ec67` ⇒ 每个字节都算差异 ⇒ `797 insertions / 797 deletions`；
- `git checkout --` 修不好（它写出的内容再被 clean 回同一口径，永远对不上）。

⇒ **只能在源仓提交一次「该文件 LF 化」才能根治**；备份盘同步本身修不了。
在此之前它每次同步都会出现在「需处理」清单里，属已知噪音，**内容无风险**。

#### 2.9.7 备份盘盘符漂移 ⇒ 证据断言脚本改为盘符无关

同一块 232 GB 的 exFAT USB 备份盘，Windows 先分配 `D:`、重插后又分配 `E:`
（设备实例 `USB\VID_346D&PID_5678` vs `USBSTOR\DISK&VEN_GENERIC&PROD_MASS-STORAGE`，
是**两块不同的物理盘**，不要混为一谈）。
`tools/check_boundary_doc_evidence.py` 原来把备份盘路径硬编码成 `D:/GenzLTDbackup/...`
⇒ **盘符一变就整片 skip**，看起来「断言全绿」实则一条没跑。

已改为「候选列表里取第一个真实存在的」（`D:/servbay-win-kit/GenzLTDbackup`、
`D:/GenzLTDbackup`、`E:/servbay-win-kit/GenzLTDbackup`、`E:/GenzLTDbackup`），
两种盘符布局都能跑；全都不存在时退回第一个候选并保留原有报错文案。

#### 2.9.8 向量副本的行尾假红：跨仓门禁在 Windows 本地必然红（2026-12-31 实测）

跨仓门禁 `tools/check_device_link_contract.py` 按 **sha256 比对**消费仓的向量副本与
ImartOS 权威版（`docs/device-link-v1.vectors.json`）。它读的是**工作区文件**
（`run_vectors()` → `sha256(repo / rel_path)`），所以**行尾口径直接决定门禁红绿**。

实测：`ai-passport-pilot` 仓**没有 `.gitattributes`**，而用户级 `core.autocrlf=true`
⇒ Windows checkout 把权威版的 LF 改写成 CRLF：

| 文件 | 字节 | CRLF 数 | sha256 前 12 位 |
|---|---|---|---|
| ImartOS 权威版 | 5949 | 0 | `88496b6f04a0` |
| ai-passport-pilot 副本 | 6083 | 134 | `85f946cc7ec6` |

⇒ `FAIL vectors sha256: 85f946cc7ec6 != 88496b6f04a0`。
**JSON 语义逐键完全相等**（`contract` / `version` / `frames` / `error_cases` /
`identity_vectors` / `limits` / `privacy` / `reassembly_cases` / `timing` / `note`
全部一致），**纯粹是行尾差异**（差 134 字节 = 134 个 LF）。

**影响范围要说清楚**：
- **CI 不受影响** —— 门禁跑在 `ubuntu-latest` 上，checkout 不做行尾转换 ⇒ 拿到 LF 字节 ⇒ 绿。
- **本地 Windows 必红** —— 任何 Windows 开发者都无法本地验证跨仓门禁。

**修复**：`ai-passport-pilot` 仓补 `.gitattributes`，把向量副本目录钉成 LF：

```
tests/vectors/*.json text eol=lf
```

（只钉向量副本目录，避免把仓里其他 json 的行尾一并改动。）
补完后**必须先删掉工作区文件再 `git checkout --`** 才会重写 —— git 的 stat 缓存
会认为「内容没变」而跳过重写（`git checkout-index -f` 同样无效）。
实测删掉重建后，副本字节变成 5949 / sha256 `88496b6f04a0`，
**与权威版逐字节一致** ⇒ 本地门禁 `97 checks, 0 failed, 0 repositories skipped`，
向量回归测试 `3/3 tests passed`。

> ⚠️ 与 §2.9.6 同源：**都是「行尾口径」这一类问题**。一个仓库只要没钉死行尾，
> 它的文件字节就会随平台漂移 —— 凡是按字节比对的门禁（sha256 / checksum）都会假红。
> 消费仓（`m5stack-cores3-lite` / `PlanetX-harmony`）将来补向量副本时，
> 必须同步补 `.gitattributes`，否则同一个坑会再踩一次。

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
- 建议动作：把 `handleSerialConfig()` 移入 provisioning 分支，或在 `loopProvisioning()` 内调用。
- **2026-12-31 更新**：SoftAP 门户已通过 m5stack-cores3-lite PR #6 合入 main（`16c4054`），该缺陷**在 main 上依然存在**（`loop()` 仍先 `loopProvisioning()` 后 `return`，再往下才 `handleSerialConfig()`）。缺陷归属由「未开 PR 的分支」变为「main 本身」，**修复动作不变**。

### 3.4 🟡 m5 + PlanetX 补向量副本，同变更开启 `--require-vectors`

现状（实测，2026-01-01）：

| 仓 | `device-link-v1.vectors.json` |
|---|---|
| ai-passport-pilot | ✅ `tests/vectors/`（PR #35 已合入） |
| m5stack-cores3-lite | ⏳ 缺（**已备好**：分支 `chore/device-link-vectors-copy` @ `18f580a`，未开 PR） |
| PlanetX-harmony | ⏳ 缺（**已备好**：分支 `feat/device-link-cloud-view-and-vectors` @ `6677797`，未开 PR） |

- `ImartOS/tools/check_device_link_contract.py --require-vectors` 开关已备好（默认关，97 checks；开启后 99 checks）。
- 已有正向验证：`tools/test_contract_checker_vectors.py` 固定三种行为（默认绿 / 开启后红 / 补上逐字节副本后转绿），**3/3 通过**。
- **两个待合分支的副本已逐字节核对**：m5 `18f580a` 与 PlanetX `6677797` 的副本均为 5949 字节、sha256 `88496b6f04a0…`，与 ImartOS 权威版**字节一致**（实测：当前默认分支开启 `--require-vectors` → `99 checks, 2 failed`（两仓缺副本）；改用这两个分支的内容后 → `99 checks, 0 failed, 0 skipped`）。
- 建议动作：先把这两个分支走 PR 合入，再开 `--require-vectors`（**否则门禁会立刻变红**）。开启后还应把 ImartOS 的 `required_status_checks` 补上对应 context，否则该开关不受门禁保护。


### 3.5 ✅ m5 SoftAP 配网门户已合入 main（原 `feat/softap-provisioning` 分支未开 PR）

- **已于 2026-12-31 通过 m5stack-cores3-lite PR #6 合入 main（`16c4054`）**，评审人 `zervi-genz`（非作者）。
- 该 PR 把 SoftAP 配网门户（`startProvisioningPortal` / `htmlEscape` / `handlePortalSave` / `loopProvisioning`）带进 `origin/main`；合并前该分支曾落后 main 6 个提交，已先 rebase 再开 PR，**未把旧逻辑带回来**。
- 合并后 `origin/main` 已含 SoftAP 逻辑（`startProvisioningPortal` 命中），旧 `feat/softap-provisioning` 分支已删除。
- 顺带修掉的缺陷：配网态原先仍会执行 `handleSerialConfig()`；现由 `g_provisioningActive` 分支在 `loop()` 里直接 `loopProvisioning()` 后返回。
- 遗留（不阻塞）：SoftAP 门户**无鉴权**（同射频范围内任何设备可提交 SSID/口令）+ 口令明文存 NVS ⇒ 出货前需加超时或串口确认。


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
