# Harmony-RemoteControl（研究原型）

[English](README.en.md) | 中文

RemoteControl 是一个用于 **HarmonyOS NEXT 设备远程控制 / GUI Agent 执行** 的研究原型：
客户端（`baozi/` 或 legacy `LocalHdc/`）负责 **生成自动化命令**（随机测试/脚本/GUI Agent/云端模型规划均可），
并把命令通过控制通道发送到服务端；服务端再通过 **HDC-over-TCP** 执行这些命令，从而对 Harmony 设备上的任意 App 进行操作，
实现“AI 助手自动完成任务”。

## 目标 / 优势

- 不用连接 USB：设备不需要旁边放 PC。
- 不要求同一局域网：设备向服务器主动建立连接，可跨 NAT/公网（建议 VPN/内网穿透）。
- 不依赖无障碍服务：UI 操作通过 `hdc shell` + `uitest uiInput ...`（不是 Accessibility API）。

## 主要功能

- 服务器端 `RemoteHdc`：
  - 设备注册后分配一个“每设备稳定”的 `forwardPort`（同一 `deviceId` 重连端口不变，进程存活期间）。
  - 服务器本机可直接 `hdc tconn 127.0.0.1:<forwardPort>` 来操作该设备。
  - 提供“命令执行器”：接收客户端发来的 `cmd` 并用 `hdc shell` 执行，回传 `cmdResult`。
- 客户端（`baozi/` 推荐，`LocalHdc/` legacy）：
  - “命令产生器”：随机测试/脚本/GUI Agent/对话式助手把用户意图转成结构化 `cmd`。
  - 把 `cmd` 发送给服务端执行，并展示 `cmdResult`（成功/失败、stdout/stderr）。

## 目录结构

- `RemoteHdc/`：Python 反向隧道服务器（`remote_hdc_server.py`）
- `baozi/`：设备端 AI 助手 + 隧道客户端（推荐）
- `LocalHdc/`：legacy 设备端客户端（参考用）

## 示意图

![RemoteControl 架构示意图](assets/architecture-demo.jpeg)

## 原理概览

### A. 设备注册（反向隧道）

1. 客户端应用与服务器建立一条长连接 **control channel**（NDJSON）。
2. 服务器为该 `deviceId` 分配并监听 `forwardPort`（服务器侧）。
3. 当服务器上 `hdc` 连接 `forwardPort` 时，服务器通过 control 通知客户端建立对应的 **data channel** 回连。
4. 客户端把 data channel 与设备本机 HDC TCP 端口（默认 `127.0.0.1:10190`）做字节级双向转发。

### B. 命令执行（AI 助手 / GUI Agent）

1. 客户端产生结构化 `cmd`（例如 `tap/swipe/inputText/home/back/listApps/startApp`）。
2. 客户端把 `cmd` 通过 control channel 发给服务端。
3. 服务端用 `hdc -t 127.0.0.1:<forwardPort> shell ...` 执行（例如 `uitest uiInput click/swipe/...`、`bm dump -a`、`aa start ...`）。
4. 服务端回传 `cmdResult`，客户端用于展示与下一步决策（形成闭环）。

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
