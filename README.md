# Harmony-RemoteControl（研究原型）

[English](README.en.md) | 中文

RemoteControl 是一个用于 **HarmonyOS NEXT 设备远程控制** 的研究原型：通过应用侧维护的反向隧道，将 **HDC-over-TCP**
转发到服务器，从而让服务器像“本地直连设备”一样运行 `hdc` 与 UI 自动化指令。

## 目标 / 优势

- 不用连接 USB：设备不需要旁边放 PC。
- 不要求同一局域网：设备向服务器主动建立连接，可跨 NAT/公网（建议 VPN/内网穿透）。
- 不依赖无障碍服务：UI 操作通过 `hdc shell` + `uitest uiInput ...`（不是 Accessibility API）。

## 主要功能

- 服务器端 `RemoteHdc`：
  - 设备注册后分配一个“每设备稳定”的 `forwardPort`（同一 `deviceId` 重连端口不变，进程存活期间）。
  - 服务器本机可直接 `hdc tconn 127.0.0.1:<forwardPort>` 来操作该设备。
  - 支持原型 `cmd`/`cmdResult`：设备发指令，服务端用 `hdc shell` 执行并回传结果。
- 设备端 `baozi/`（推荐）：
  - 内置隧道客户端（连接 `RemoteHdc`）。
  - 提供最小可用的“助手/指令”UI（tap/swipe/input/home/back/listApps/startApp）。
- `LocalHdc/`：早期独立隧道客户端（保留做参考，已标记 legacy）。

## 目录结构

- `RemoteHdc/`：Python 反向隧道服务器（`remote_hdc_server.py`）
- `baozi/`：设备端 AI 助手 + 隧道客户端（推荐）
- `LocalHdc/`：legacy 设备端客户端（参考用）

## 原理概览

1. 设备端应用与服务器建立一条长连接 **control channel**（NDJSON）。
2. 服务器为该 `deviceId` 分配并监听 `forwardPort`（服务器侧）。
3. 当服务器上 `hdc` 连接 `forwardPort` 时，服务器通过 control 通知设备建立对应的 **data channel** 回连。
4. 设备端把 data channel 与本机 HDC TCP 端口（默认 `127.0.0.1:10190`）做字节级双向转发。
5. 可选：设备端发送 `cmd`，服务端执行 `hdc -t 127.0.0.1:<forwardPort> shell ...`（例如 `uitest uiInput click/swipe/...`）。

详细设计见：
- `RemoteHdc/docs/design.md`
- `baozi/README.md`

## 快速开始

### 1）启动服务端

在服务器运行：

`python3 RemoteHdc/remote_hdc_server.py --host 0.0.0.0 --public-host <SERVER_IP> --control-port 19000 --data-port 19001 --forward-port-base 20000`

### 2）准备设备

- 开启开发者选项/调试能力。
- 确保设备本地 HDC TCP 端口可用（默认转发到 `127.0.0.1:10190`）。

### 3）构建并安装设备端 `baozi`

构建：

`cd baozi && ohpm install && hvigorw assembleHap`

安装（示例）：

`hdc -t <device:port> install -r baozi/entry/build/default/outputs/default/entry-default-signed.hap`

启动：

`hdc -t <device:port> shell aa start -b <bundleName> -a EntryAbility`

打开 App，在 UI 中填写服务器地址/端口并点击 **Connect**。

### 4）在服务器上使用转发后的 HDC

设备连上后，服务端会输出分配的 `forwardPort`，然后：

- `hdc tconn 127.0.0.1:<forwardPort>`
- `hdc -t 127.0.0.1:<forwardPort> shell "echo OK"`

## 安全提示

这是研究原型：默认不包含 TLS/鉴权。转发的 HDC 权限很强，建议仅在实验环境使用，或将服务端放在 VPN/内网并补充鉴权后再部署。

