# RemoteHdc Design

RemoteHdc is a small **reverse-tunnel** server that lets a HarmonyOS device expose its **local HDC TCP port** to a server,
so the server can run `hdc` commands as if the device were locally connected.

## Goals

- Remove “PC next to phone” as a requirement for research/prototyping.
- Keep the device-side changes minimal: a normal Harmony app holds an outbound TCP connection to the server.
- Make the server-side UX look like normal `hdc` usage (`hdc tconn 127.0.0.1:<port>`).

## Non-goals

- Strong authentication/authorization (prototype). See Security section.
- Replacing HDC itself. This forwards bytes to an existing device HDC endpoint.

## Architecture (High Level)

There are three TCP roles:

1. **Control channel** (device → server): long-lived TCP connection; NDJSON messages.
2. **Forward port** (server-side listener per device): accepts local connections from `hdc` clients on the server.
3. **Data channel** (device → server): per-forward-connection TCP connection; after a 1-line handshake, becomes a raw byte pipe.

When the server receives an incoming connection on the forward port, it asks the device (over control) to open a matching data
channel back to the server. Once attached, the server bridges bytes:

`server forward client (hdc)` ⇄ `RemoteHdc` ⇄ `device local HDC TCP port`

## Control Protocol (NDJSON)

Each message is one JSON object per line.

- `hello` (device → server)
  - `{type:"hello", deviceId, localHost, localPort}`
- `helloAck` (server → device)
  - `{type:"helloAck", deviceId, token, forwardHost, forwardPort, dataHost, dataPort}`
- `open` (server → device)
  - `{type:"open", channelId}`
- `channel` (device → server, first line on data socket)
  - `{type:"channel", token, channelId}`
- `ping`/`pong` (keepalive)
- `cmd`/`cmdResult` (optional prototype RPC)

The `token` binds data connections to a control session. The server matches `channelId` to a pending forward connection.

## Command RPC (Prototype)

To validate end-to-end remote control without adding another service port, RemoteHdc optionally accepts UI automation
commands over the **control channel**:

- `cmd` (device → server)
  - Example: `{type:"cmd", id:"...", action:"tap", x:300, y:800}`
- `cmdResult` (server → device)
  - `{type:"cmdResult", id:"...", ok:true, exitCode:0, stdout:"...", stderr:"..."}`

The server executes these commands by calling `hdc -t 127.0.0.1:<forwardPort> shell ...`, for example:

- `uitest uiInput click x y`
- `uitest uiInput swipe x1 y1 x2 y2 speed`
- `uitest uiInput inputText x y 'text'`
- `bm dump -a`
- `aa start -a <ability> -b <bundle>`

This is intended for prototyping and can be replaced later by a dedicated API service.

## Device App

In this workspace, the device-side implementation lives in the `baozi/` app (AI assistant + tunnel). The older
`RemoteControl/LocalHdc` project is a standalone tunnel client kept as a reference implementation.

## Port Allocation / Stability

RemoteHdc allocates a **stable forward port per `deviceId`** for the lifetime of the server process.
If the device reconnects (control drops), the next session reuses the same forward listener (port does not change).

## Important Implementation Details

- `--public-host` is required when binding to `0.0.0.0`. The device must connect to a real reachable IP/hostname for `dataHost`.
- All “forward traffic” is server-local by design: you typically run `hdc tconn 127.0.0.1:<forwardPort>` on the server.

## Failure Modes / Troubleshooting

- `Connection reset by peer` / frequent control reconnects:
  - Usually the device app is backgrounded/suspended or network is unstable. Add keepalive/reconnect on device.
- Data channel attach timeout:
  - Commonly caused by incorrect `dataHost` (e.g. `0.0.0.0`) or blocked outbound connections from device to server `dataPort`.
- Port keeps changing:
  - Should not happen after the “stable per deviceId port” change; verify you restarted the server and the device uses same `deviceId`.

## Security Notes (Prototype)

This prototype does **not** implement authentication or encryption by default.
In real deployments:

- Put the control/data ports behind a VPN, or add TLS + mutual auth.
- Add per-device secrets, allowlist device IDs, and rate limits.
- Treat forwarded HDC as powerful (shell/ability/bundle management).
