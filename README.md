# Harmony-RemoteControl (research prototype)

RemoteControl is a research prototype for **remote-controlling a HarmonyOS NEXT device** from a server by forwarding
**HDC-over-TCP** through an app-managed reverse tunnel.

## Why / Benefits

- No USB tethering: control the device from a server without a nearby PC.
- No same-LAN requirement: the device dials out to the server, so it can work over NAT/public networks (VPN recommended).
- No Accessibility service: UI actions are executed via `hdc shell` + `uitest uiInput ...` (not Accessibility APIs).

## What You Get

- A server that accepts device registrations and exposes a per-device `forwardPort`:
  - You can run `hdc` against `127.0.0.1:<forwardPort>` on the server.
- A device-side app (`baozi/`) that:
  - maintains the reverse tunnel, and
  - provides a minimal “assistant” UI that can send common actions (tap/swipe/input/home/back/listApps/startApp).

## Repository Layout

- `RemoteHdc/`: Python reverse-tunnel server (`remote_hdc_server.py`)
- `baozi/`: device-side AI assistant + tunnel client (recommended)
- `LocalHdc/`: legacy standalone tunnel client (kept for reference)

## How It Works (High Level)

1. The device app opens a long-lived **control connection** to `RemoteHdc` (NDJSON).
2. `RemoteHdc` assigns a stable per-device `forwardPort` (server-side listener).
3. When `hdc` connects to the `forwardPort`, `RemoteHdc` requests a matching **data channel** from the device.
4. The device connects back and proxies bytes between the server data socket and the device’s local HDC TCP port.
5. Optional prototype RPC: the device can send `cmd` messages and the server executes `hdc -t 127.0.0.1:<forwardPort> shell ...`.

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

