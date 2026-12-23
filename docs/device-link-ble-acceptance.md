# device-link v1 真机 BLE 验收步骤（Runbook）

> 目的：在任意一台开发机上，用 **HarmonyOS 真机 + M5StickS3** 复现 `ImartOS ↔ StickS3`
> 的完整 BLE 链路：扫描 → 连接 → MTU → 服务发现 → `hello/hello_ack` → `result_show/result_ack` → 保活。
>
> 协议真源：`ImartOS/docs/device-link-v1.md`（v1.1）。本文只讲"怎么跑起来并验收"。
>
> 已实测通过的版本：`ImartOS@e060fad`、`m5stack-cores3-lite@e54a6f5`、`ai-passport-pilot@eb71605`。
> 两台设备端点均已验证：M5StickS3（`m5stack-cores3-lite`，Arduino/PlatformIO）与
> ai-passport（`ai-passport-pilot`，ESP-IDF/ESP32-C3）。

---

## 0. 涉及仓库

| 仓 | 角色 | 关键路径 |
|---|---|---|
| `ImartOS` | 鸿蒙侧 GATT central（手机 App） | `entry/.../device-link/BleDeviceLink.ets`、`pages/DeviceLinkPage.ets` |
| `m5stack-cores3-lite` | `m5stack-sticks3` env 固件（GATT server） | `src/main.cpp`、`src/link/*` |

> 注意：StickS3 固件虽在名为 `m5stack-cores3-lite` 的仓里，但构建用的是其中的
> **`m5stack-sticks3`** 环境（`platformio.ini` 内有独立 env）。别烧成 `m5stack-cores3`。

---

## 1. 环境准备（一次性）

### 1.1 鸿蒙侧
- 安装 DevEco Studio 与 `devecocli`（`devecocli --version` 验证）。
- 签名：ImartOS 仓库只提交了 `build-profile.json5.example`。首次：
  ```bash
  cp build-profile.json5.example build-profile.json5
  devecocli signature generate --force      # 自动写入真实签名到 build-profile.json5
  ```
  `build-profile.json5` 已在 `.gitignore`，勿提交。

### 1.2 ESP32 侧（Python venv 隔离，避免污染系统 Python）
```bash
python3 -m venv ~/.venvs/esp
~/.venvs/esp/bin/pip install -U platformio esptool
~/.venvs/esp/bin/pio --version
~/.venvs/esp/bin/esptool version
```
- PlatformIO 首次构建会自动下载 `espressif32@6.7.0`、工具链与依赖（数百 MB，需联网）。
- `platformio.ini` 的 `lib_deps` 里有 `M5Unified=https://github.com/m5stack/M5Unified`。
  若所在网络对 GitHub HTTPS 不通（`HTTP2 framing layer` / `Empty reply from server`），用 SSH 改写：
  ```bash
  git config --global url."git@github.com:".insteadOf "https://github.com/"
  ```

---

## 2. 接设备并识别

1. **鸿蒙真机**：USB 连接，开发者模式 + USB 调试打开，手机解锁。
   ```bash
   devecocli device list        # 记下 Serial，如 23E0xxxxxxxx
   ```
2. **M5StickS3**：USB-C 连接。找串口：
   - macOS：`ls /dev/cu.usbmodem*`
   - Linux：`ls /dev/ttyACM*` / `ls /dev/ttyUSB*`
   - Windows：设备管理器里的 `COMx`

   确认芯片（可选，验证是 ESP32-S3）：
   ```bash
   ~/.venvs/esp/bin/esptool -p <PORT> chip-id
   # 期望：ESP32-S3 ... USB mode: USB-Serial/JTAG
   ```

> ai-passport（ESP32-C3）是另一块设备、另一套 ESP-IDF 固件，**本 runbook 不涉及**，别混烧。

---

## 3. 烧录 StickS3 固件

```bash
cd m5stack-cores3-lite
~/.venvs/esp/bin/pio run -e m5stack-sticks3 -t upload --upload-port <PORT>
```
- 期望末尾 `SUCCESS`，`Hash of data verified`，随后自动 `Hard resetting`。
- 首次构建会先编译再上传，约 1–2 分钟（不含平台下载）。
- 若上传失败提示连不上：按住 StickS3 按钮进入下载模式后重试（多数情况下 USB-JTAG 可直接烧，无需手动）。

验证固件在跑（可选）：
```bash
~/.venvs/esp/bin/python - <<'PY'
import serial,time
s=serial.Serial('<PORT>',115200,timeout=0.3); t=time.time(); d=b''
while time.time()-t<3: d+=s.read(512)
print(d.decode('utf-8','replace')[-300:])
PY
# 期望看到 "device=Passport-XXXX short_id=..." 与心跳 "state=IDLE ble=0 adv=1 mtu=23"
```

---

## 4. 构建并运行 ImartOS（鸿蒙真机）

```bash
cd ImartOS
devecocli build                                   # 期望 BUILD SUCCESSFUL
devecocli run --skip-build --device <手机 Serial>
```
- 多条设备/模拟器时**必须**用 `--device <Serial>` 选定真机。
- 若报 `10106102 ... screen is locked`：开发者模式下无法自动解锁，**手动解锁并保持亮屏**后重试。

---

## 5. App 内操作与验收

1. 首页 → 点 **「打开设备链路（device-link-v1）」**。
2. 页面顶部自检应显示 **「全部通过（12/12）」**（纯逻辑，不依赖硬件）。
3. 点 **「扫描 Passport」**；首次会弹蓝牙权限，点 **允许**；等 ~8s，列表出现 **`Passport-XXXX`**。
4. 点该设备的 **「连接」**。

**通过判据（全部满足）：**

| 检查点 | 期望 |
|---|---|
| 状态 | `状态：BOUND` |
| Peer 行 | `XXXX · m5sticks3/0.1.0 · 135x240 · keys=2`（即收到 `hello_ack`，`short_id` 正确） |
| 日志 | `MTU 协商结果：247` → `发现 3 个服务` → `TX notify 已开启` → `tx: hello` → `rx: hello_ack {...}` |
| 保活 | 每 10s 一行 `tx: ping` ↔ `rx: pong`，不掉线 |
| 设备屏 | StickS3 显示 short_id 与 `bound, ready / push result from ImartOS` |

5. 点 **「下发示例 result_show」**：
   - 手机日志：`tx: result_show {...}` → `rx: result_ack {"shown":true}`。
   - 设备串口：心跳变 **`state=SHOWING`**（已渲染"签到成功 / 09:42 入场 / 今日 3 个匹配岗位"）。
   - 手机状态回到 `BOUND`；设备按 `ttl_s=120` 保持展示。

---

## 5.1 可选：ai-passport（ESP32-C3 / ESP-IDF）

ai-passport 是同一协议的**第二套实现**（ESP-IDF NimBLE），验收判据与 StickS3 相同。
它用 ESP-IDF 构建（不是 PlatformIO）：

```bash
# 需要已安装 ESP-IDF ≥ v5.5.3（导出环境）
source <IDF_PATH>/export.sh
cd ai-passport-pilot
export SDKCONFIG_DEFAULTS=sdkconfig.defaults     # 目标 esp32c3 / 8MB / 自定义分区
idf.py set-target esp32c3                          # 首次
idf.py build
idf.py -p <PORT> flash                             # PORT 如 /dev/cu.usbmodem101
```

- ai-passport 用**随机可解析地址**，每次复位后地址会变：**必须重新扫描**再连接，
  不能复用旧的 deviceId。
- 控制台在 USB Serial/JTAG（`CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG=y`）；用
  `idf.py -p <PORT> monitor` 查看（普通 pyserial 直接打开可能读不到）。
- 可选：用 PC 端 `bleak` 做 oracle（不依赖手机），直接跑 hello 并打印 `hello_ack`
  自检固件。脚本已收录：`ai-passport-pilot/tools/ble_hello_oracle.py`
  （`pip install bleak`，然后 `python tools/ble_hello_oracle.py --name Passport-defc`）。

---

## 6. 常见问题（排障）

| 现象 | 原因 / 处理 |
|---|---|
| 扫描 0 台 | 设备未在广播（可能停在下载模式）：重新上电或 `esptool -p <PORT> run`；确认设备名为 `Passport-` 前缀 |
| 连接后立刻回 IDLE / 收不到 hello_ack | 看设备串口是否 `Stack canary ... nimble_host ... Rebooting`。老固件在 `onWrite` 里同步 notify 会栈溢出；`e54a6f5` 起已把 notify 移出 nimble_host。确认烧的是最新固件 |
| 写入报 `2900099 / 超时` | 单次 ATT 写受限：①必须协商 MTU≥64（App 已请求 247）；②固件 RX 特征值单次最多 20 字节，App 按 20 字节分片写（带响应 `WRITE`），设备侧 `LinkFramer` 按换行重组 |
| 写入报 `Please call the interface only after the previous callback has been completed` | 多帧并发写（如同一 tick 的 ping 与 pong）重叠。App 已用 Promise 链**串行化**所有 `writeCharacteristicValue`；若自研端也出现，需同样串行化 |
| `发现 0 个服务` | 服务发现早于 MTU 完成；正确时序是 `BLEMtuChange` 事件后再 `getServices`（App 已实现，含 1.5s 兜底） |
| ai-passport：能连、能订阅，但设备**零响应**（无 hello_ack/err） | ESP-IDF 端点三处传输缺陷，`eb71605` 已修：①`ble_gap_adv_start` 的第 5 参（GAP 回调）传了 `NULL` → 收不到连接事件、`conn_handle` 恒为 NONE、notify 全丢弃；②在 GATT 写回调里同步 notify 会断连 → 改独立 tx 任务；③出站帧漏了结尾 `\n` → 对端分帧器拼不出整帧 |
| 真机运行报 `screen is locked` | 解锁手机、保持亮屏；开发者模式不支持自动解锁 |
| 上传固件连不上 | 手动进下载模式；或确认串口没被其他程序（串口监视器/Python）占用 |

---

## 7. 关键参数速查

- Service / RX / TX UUID：见 `ImartOS/entry/.../device-link/DeviceLinkTypes.ets` 与 `m5stack-cores3-lite/src/link/PassportBle.h`（两端必须逐字一致）。
- BLE 广播名前缀：`Passport-`；`short_id` 为 4~32 位字母数字。
- 协议要求 `MTU ≥ 64`；分帧为 UTF-8 JSON + `\n`，单帧上限 1024 字节。
- 保活：`ping` 每 10s，连续 3 次无 `pong` 判失联。
