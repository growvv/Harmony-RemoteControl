# Harmony-RemoteControl (research prototype)

English | [中文](README.md)

RemoteControl is a research prototype for **HarmonyOS NEXT remote control / GUI Agent execution**:
the client app (`baozi/` or legacy `LocalHdc/`) **generates automation commands** (random testing, scripts, GUI Agent,
cloud-planned actions, etc.) and sends them to the server; the server then executes them via **HDC-over-TCP**, enabling an
“AI assistant” that can automate tasks across apps on the device.

## Why / Benefits

- No USB tethering: control the device from a server without a nearby PC.
- No same-LAN requirement: the device dials out to the server, so it can work over NAT/public networks (VPN recommended).
- No Accessibility service: UI actions are executed via `hdc shell` + `uitest uiInput ...` (not Accessibility APIs).

## What You Get

- `RemoteHdc` (server):
  - A stable per-device `forwardPort` (per `deviceId`, stable across reconnects while the server process is running).
  - Server-local `hdc` usage via `127.0.0.1:<forwardPort>`.
  - A command executor: accepts `cmd` from clients and runs `hdc shell`, then returns `cmdResult`.
- Client apps (`baozi/` recommended, `LocalHdc/` legacy):
  - Command generators: convert user intent into structured `cmd` (random testing/scripts/GUI Agent/chat).
  - Send `cmd` to the server and display `cmdResult` (ok/exitCode/stdout/stderr).

## Repository Layout

- `RemoteHdc/`: Python reverse-tunnel server (`remote_hdc_server.py`)
- `baozi/`: device-side AI assistant + tunnel client (recommended)
- `LocalHdc/`: legacy standalone tunnel client (reference)

## Diagram

![RemoteControl architecture diagram](assets/architecture-demo.jpeg)

## How It Works (High Level)

### A. Device registration (reverse tunnel)

1. The client app opens a long-lived **control connection** to `RemoteHdc` (NDJSON).
2. `RemoteHdc` assigns a stable per-device `forwardPort` (server-side listener).
3. When server-side `hdc` connects to `forwardPort`, `RemoteHdc` requests a matching **data channel** from the client.
4. The client connects back and proxies bytes between the server data socket and the device’s local HDC TCP port.

### B. Command execution (AI assistant / GUI Agent)

1. The client generates structured `cmd` (e.g. `tap/swipe/inputText/home/back/listApps/startApp`).
2. The client sends `cmd` over the control channel.
3. The server executes via `hdc -t 127.0.0.1:<forwardPort> shell ...` (e.g. `uitest uiInput ...`, `bm dump -a`, `aa start ...`).
4. The server returns `cmdResult` to the client for display and next-step planning (closed loop).

Design details:
- `RemoteHdc/docs/design.md`
- `baozi/README.md`

## Quickstart

### 1) Start server

On the server:

`python3 RemoteHdc/remote_hdc_server.py --host 0.0.0.0 --public-host <SERVER_IP> --control-port 19000 --data-port 19001 --forward-port-base 20000`

### 2) Prepare device

- Enable developer options / debugging.
- Ensure the device has an HDC TCP port available locally (the app forwards to `127.0.0.1:10190` by default).

### 3) Install and run `baozi` (device-side)

Build:

`cd baozi && ohpm install && hvigorw assembleHap`

Install (example):

`hdc -t <device:port> install -r baozi/entry/build/default/outputs/default/entry-default-signed.hap`

Launch:

`hdc -t <device:port> shell aa start -b <bundleName> -a EntryAbility`

In the app UI, set server host/port and press **Connect**.

### 4) Use forwarded HDC on the server

After the device connects, `RemoteHdc` prints the assigned `forwardPort`. Then:

- `hdc tconn 127.0.0.1:<forwardPort>`
- `hdc -t 127.0.0.1:<forwardPort> shell "echo OK"`

## Security / Disclaimer

This is a prototype. It does **not** add TLS/authentication by default and exposes powerful capabilities via forwarded HDC.
Use in lab environments or put the server behind a VPN / add auth before any real deployment.
