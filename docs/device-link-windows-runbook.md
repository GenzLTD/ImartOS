# device-link 真机验收 · Windows 本地运行手册

> 适用：Windows 10/11 + Docker Desktop + DevEco Studio + PlatformIO + ESP-IDF 5.5.3
> 目标：在本机完成 `YeDall 后端 → ImartOS → StickS3 / AI Passport` 的 device-link 闭环，并保留可复现的输出证据。

## 0. 最小验收链

| 仓 | 角色 | 是否必须 |
|---|---|---|
| `YeDall3.0.1` | 后端三服务 + `/v1/device-link/result` | 必须 |
| `ImartOS` | HarmonyOS 伴侣 App（BLE central） | 必须 |
| `m5stack-cores3-lite` | StickS3 固件（`m5stack-sticks3`） | 必须 |
| `ai-passport-pilot` | AI Passport ESP32-C3 固件 | 可选（StickS3 验收可跳过；产品验收必须） |
| `PlanetX-harmony` | 生产客户端 + 契约检查对象 | 不进构建环 |

不要混烧 `m5stack-sticks3` 与 AI Passport 固件；两块板子使用不同芯片和构建系统。

## 1. 前置工具

```powershell
# 全部在 PowerShell 中执行；路径按本机调整
$PIO   = "D:\esp\venv\Scripts\pio.exe"
$IDF   = "D:\esp\esp-idf-v5.5.3"
$HDC   = "D:\DevEcoStudio\sdk\default\openharmony\toolchains\hdc.exe"
$PY    = "D:\esp\venv\Scripts\python.exe"
```

- Docker Desktop 已启动
- `devecocli` 可用（DevEco Studio 自带）
- `gcc` 可用（AI Passport 主机测试需要）
- `pyserial` 在 `$PY` 环境中（`$PY -m pip install pyserial`）

## 2. 后端（YeDall）

```powershell
cd D:\InnoX-Camp\YeDall3.0.1\infra\docker
docker compose up -d

# 健康检查（开发编排映射）
Invoke-WebRequest -UseBasicParsing http://127.0.0.1:3001/health
Invoke-WebRequest -UseBasicParsing http://127.0.0.1:3002/health
Invoke-WebRequest -UseBasicParsing http://127.0.0.1:3003/health
```

期望：三条均为 `200`，device 返回 `{"service":"iot-device-service","status":"ok",...}`，ai 返回 `{"service":"yedall-ai-brain",...}`。

> 开发编排会把 Postgres/Redis/Mongo/EMQX 端口一并发布到 `0.0.0.0`，**只允许在本机使用**；不要把这份 compose 直接放到公网主机。
> 若 3001-3003 已被占用（例如本机 Looma、旧容器），先停掉冲突进程或改开发编排端口，再继续。

device-link 结果接口自检：

```powershell
$PY -c "import json,urllib.request;print(json.dumps(json.load(urllib.request.urlopen('http://127.0.0.1:3002/v1/device-link/result?kind=jobfair.checkin&short_id=defc')),ensure_ascii=False))"
```

## 3. 端口与网络（两条路径）

开发编排是 `3001/3002/3003`；ImartOS 的 `LOCAL_HOSTS` 默认是 `10.0.2.2:8101~8103`。
**但覆盖值允许直接填 3001**，客户端会按 auth+1/+2 推导出 3002/3003，因此本地验收不强制加 8101 代理。

### 路径 A：有管理员权限（局域网直连）

```powershell
# 把 WLAN 设为专用，并放行 3001-3003 入站；两条都需要管理员
Set-NetConnectionProfile -InterfaceAlias WLAN -NetworkCategory Private
New-NetFirewallRule -DisplayName "YeDall dev 3001-3003" -Direction Inbound `
  -Protocol TCP -LocalPort 3001-3003 -Action Allow -Profile Private
ipconfig   # 记下 WLAN IPv4，例如 <PC_LAN_IP>
```

手机覆盖值填：`<PC_LAN_IP>:3001`（本地 HTTP，不需要 `https://`）。

### 路径 B：无管理员权限（USB 反向端口，推荐在受限环境使用）

```powershell
& $HDC -t <PHONE_SERIAL> rport tcp:3001 tcp:3001
& $HDC -t <PHONE_SERIAL> rport tcp:3002 tcp:3002
& $HDC -t <PHONE_SERIAL> rport tcp:3003 tcp:3003
```

手机覆盖值填：`127.0.0.1:3001`。
手机侧三项 `/health` 均应变为 `✅ 200`。

注意：`rport` 是 hdc 会话级的，重启 hdc、拔插手机后需重做；Wi-Fi 为 Public 且未放行时，路径 A 会全部超时。

## 4. 跨仓契约检查

```powershell
cd D:\ImartOS
$PY tools\check_device_link_contract.py --require-all `
  --repo ai-passport=D:\esp\projects\ai-passport-pilot `
  --repo m5=D:\esp\projects\m5stack-cores3-lite `
  --repo planetx=C:\ServBay\www\PlanetX-harmony
```

期望结尾：

```text
97 checks, 0 failed, 0 repositories skipped
```

## 5. COM 识别

Windows 的 COM 号会随插拔变化，不要写死。

```powershell
[System.IO.Ports.SerialPort]::GetPortNames()
Get-PnpDevice -PresentOnly -Class Ports |
  Where-Object { $_.InstanceId -match 'VID_303A' } |
  Select-Object FriendlyName, InstanceId
```

两块板子都可能是 `VID_303A&PID_1001`，无法只靠 PID 区分：

- 读 115200：输出 `state=...` 的是 StickS3；输出 `passport_link` / `identity_app` 的是 AI Passport。
- 仍不确定时：拔掉一块再枚举一次。
- 下载模式下的芯片确认：

```powershell
$PY -c "import serial;print('port ok')"  # 仅确认端口可打开
& $PY D:\esp\core\packages\tool-esptoolpy\esptool.py --port <COMX> --before no_reset read_mac
```

## 6. DTR / RTS（烧录与运行）

PlatformIO / idf.py 通常会自动复位；以下情形使用辅助脚本：

- `No serial data received`
- 烧录成功但屏幕不亮、串口无日志
- 端口能打开但写入超时

```powershell
# StickS3 运行应用（DTR 高 + RTS 脉冲）
$PY D:\ImartOS\tools\esp_port_reset.py <COMX> --chip s3

# AI Passport 运行应用（DTR 低 + RTS 脉冲）
$PY D:\ImartOS\tools\esp_port_reset.py <COMX> --chip c3
```

经验：StickS3 在 DTR 低时会停在下载模式；AI Passport 反之。

## 7. 固件构建与烧录

### StickS3（必须用 `m5stack-sticks3`）

```powershell
cd D:\esp\projects\m5stack-cores3-lite
& $PIO run -e m5stack-sticks3
& $PIO run -e m5stack-sticks3 -t upload --upload-port <COMX>
```

上传配置固定为 `upload_speed = 115200` + `upload_flags = --no-stub`。若上传失败：

1. `& $PIO run -e m5stack-sticks3 -t upload --upload-port <COMX>` 重试一次；
2. 仍失败时先运行 `esp_port_reset.py <COMX> --chip s3`，再重试；
3. 串口心跳应为 `state=IDLE ble=0 adv=1 mtu=23`。

### AI Passport（可选，ESP-IDF 5.5.3）

PowerShell 5.1 下 `export.ps1` 会失败，必须用 cmd 的 `export.bat`：

```powershell
cd D:\esp\projects\ai-passport-pilot
cmd /c ""D:\esp\esp-idf-v5.5.3\export.bat" >nul 2>&1 && idf.py build"
cmd /c ""D:\esp\esp-idf-v5.5.3\export.bat" >nul 2>&1 && idf.py -p <COMX> -b 460800 flash"
```

- 首次构建包含约 18MB 的 CJK 字体源文件，编译时间明显长于普通固件。
- 启动日志应包含：`advertising as Passport-XXXX`、`device-link-v1 ready, short_id=...`。
- 主机测试（44 项）：

```powershell
cd D:\esp\projects\ai-passport-pilot
# 生成向量头文件
New-Item -ItemType Directory -Force "$env:TEMP\dlv" | Out-Null
$PY tools\vectors2h.py --json tests\vectors\device-link-v1.vectors.json --out "$env:TEMP\dlv\device_link_vectors.h"
gcc -std=c11 -Wall -Wextra -Werror -Icomponents/device_link/include -I"$env:TEMP\dlv" `
  tests/test_device_link_session.c components/device_link/src/device_link_session.c `
  components/device_link/src/device_link_frame.c -o "$env:TEMP\dlv\test_session.exe"
& "$env:TEMP\dlv\test_session.exe"
```

## 8. HarmonyOS App（ImartOS）

```powershell
cd D:\ImartOS
devecocli build
devecocli run --skip-build --device <PHONE_SERIAL>
```

App 内流程：

1. `Gateway 配置` 输入 `<PC_LAN_IP>:3001` 或 `127.0.0.1:3001`，保存；
2. `探测三服务 /health` → `auth ✅ 200 / device ✅ 200 / ai ✅ 200`；
3. 打开设备链路 → 扫描 `Passport-XXXX` → 连接；
4. 点 `从后端取结果并下发`。

生产 TLS 形态注意：覆盖值必须显式带 `https://`，例如 `https://api.yedall.com:8101`；仅填域名默认走 `http://`。

生产出包时不要依赖运行时覆盖：把 `entry/src/main/ets/platform-adapter/GatewayProfile.ets` 的 `USE_LOCAL_HOSTS` 置为 `false`，`CLOUD_HOSTS` 已配置为 `https://api.yedall.com:8101/8102/8103`；发布前用 `devecocli build` 确认编译通过。

## 9. 验收输出样例（可粘贴进验收记录）

```text
# 契约
97 checks, 0 failed, 0 repositories skipped

# 手机健康检查
auth ✅ 200 / device ✅ 200 / ai ✅ 200

# 设备链路（ImartOS 日志）
MTU 协商结果：247
rx {"v":1,"t":"hello_ack","m":"00000001","d":{"proto":[1],"fw":"passport-pilot/<sha>","short_id":"<id>","entry_url":"","screen":{"w":240,"h":320},"keys":3,"psram":false}}
GET http://<host>:3002/v1/device-link/result?kind=jobfair.checkin&short_id=<id>
GET 200 jobfair.checkin / 签到成功 / ttl=120
tx {"v":1,"t":"result_show",...}
rx {"v":1,"t":"result_ack","m":"00000002","d":{"shown":true}}
rx {"v":1,"t":"err","m":"00000003","d":{"code":"BUSY","msg":""}}   # 第二次下发

# StickS3 串口心跳
state=SHOWING ble=1 adv=0 mtu=247 heap=<n>
state=READY  ble=1 adv=0 mtu=247        # TTL 到期后

# AI Passport 串口
identity_app: link display show: 签到成功
identity_app: tick valid=1 visible=1
identity_app: tick valid=0 visible=0    # 120s 后恢复身份页
```

## 10. 常见故障

| 现象 | 处理 |
|---|---|
| `No serial data received` | 先重试上传；仍失败用 `esp_port_reset.py --chip s3` 后再传 |
| 烧录成功但黑屏/无日志 | 应用停在了下载模式，运行 `esp_port_reset.py` 启动应用 |
| 端口被占用 / 写入超时 | 关闭 VS Code 串口监视器、PlatformIO Monitor、其他 Python 进程；再枚举端口 |
| 手机 `/health` 全超时 | Wi-Fi 为 Public 且防火墙未放行；走路径 A 或 `hdc rport` 路径 B |
| `2900099` 写入失败 | 已知的一次性 BLE 写时序抖动；重连后重试一次，同时观察 AI Passport 是否重启（串口 uptime 归零） |
| PowerShell 引号/中文乱码 | 命令放入单个 PowerShell 会话；必要时用 `cmd /c` 执行 ESP-IDF 脚本 |
| `deploy.resources` 不生效 | 非 Swarm 的 compose 忽略该字段，用 `mem_limit`/`cpus` |

## 11. 提交前检查

- `.env.prod`、`test_token.txt`、本机 LAN IP、手机序列号、账号密码一律不提交。
- 固件提交前确认 `pio run -e m5stack-sticks3` 与契约检查均通过。
- 生产配置改动请走评审，不要把本手册里的 HTTP/3001 覆盖值带进发布包。

## 12. 一键验收（推荐）

非 UI 部分可以用脚本一次跑完：

```powershell
cd D:\ImartOS
powershell -ExecutionPolicy Bypass -File tools\windows-acceptance.ps1 `
  -ComPort COM4 -ResetChip s3 -ReportPath acceptance.md
```

检查项：三服务 `/health`、`/v1/device-link/result` 契约、跨仓 97 项、设备心跳。
期望结尾：`ALL CHECKS PASSED`，并生成 `acceptance.md`。
BLE 连接与屏幕显示仍需人工完成，脚本只覆盖可机器判定的部分。

辅助脚本：
- `tools/esp_port_reset.py`：S3/C3 复位脉冲
- `tools/read_serial_heartbeat.py`：读取串口心跳（避免 .NET 串口句柄在板子重枚举时失效）
