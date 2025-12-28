# LocalHdc Design

LocalHdc is the device-side client for the `RemoteHdc` reverse HDC tunnel. It runs as a normal UIAbility-based app and
creates outbound TCP connections to the server.

> Note: This project is legacy. The current device-side app is `baozi/`.

## Goals

- Make a Harmony device “register” itself to a server without inbound connectivity.
- Expose the device’s local HDC TCP port to the server so existing tooling (`hdc`) works unchanged.
- Provide enough resiliency for research workflows (reconnect, basic keepalive).

## App Components

- `pages/Index.ets`: simple UI for configuring server/ports and viewing logs.
- `pages/Index.ets` also contains a “Remote Commands” panel that sends prototype `cmd` requests to the server (which then drives the device via HDC).
- `tunnel/TunnelClient.ets`: owns the **control channel**, handles hello/ack, receives `open` requests, keepalive ping,
  and auto-reconnect. It also supports sending `cmd` messages and awaiting `cmdResult` responses.
- `tunnel/TunnelChannel.ets`: per-connection data pipe that bridges bytes between:
  - server data socket, and
  - device local HDC TCP socket (e.g. `127.0.0.1:10190`)
- `tunnel/BackgroundKeepAlive.ets`: best-effort background survival:
  - `requestSuspendDelay()` (temporary delay before suspend)
  - `startBackgroundRunning()` continuous task (requires `ohos.permission.KEEP_BACKGROUND_RUNNING` and device policy/ACL)

## Runtime Flow

1. User taps **Start**.
2. `TunnelClient` connects to server control port and sends:
   - `{type:"hello", deviceId, localHost, localPort}`
3. Server responds with:
   - `{type:"helloAck", token, forwardHost, forwardPort, dataHost, dataPort}`
4. Server-side `hdc` connects to `forwardPort`. Server sends `open {channelId}` to device.
5. Device creates a `TunnelChannel`:
   - connects to `dataHost:dataPort`, sends `{type:"channel", token, channelId}`
   - connects to `localHost:localPort` (device local HDC TCP endpoint)
6. Device proxies bytes both directions until either side closes.

## Remote Command Flow (Prototype)

1. User taps a button in the “Remote Commands” panel (e.g. `HOME`, `tap`, `swipe`, `listApps`).
2. `TunnelClient` sends a `cmd` message over the control channel.
3. `RemoteHdc` executes the corresponding `hdc shell` command via the server-side forward port.
4. The result is returned as `cmdResult` and shown in the app logs.

## Stability Notes

- If the device OS suspends/kills the app when it goes background, the control socket drops.
  - `TunnelClient` has exponential backoff auto-reconnect.
  - Continuous task keepalive is attempted, but may be denied depending on device build/ACL.
- HDC itself can be disruptive during aggressive UI automation; the tunnel is designed to recover without manual restart.

## Permissions

- `ohos.permission.INTERNET`: required for TCP connections.
- `ohos.permission.KEEP_BACKGROUND_RUNNING`: required for continuous task keepalive (often needs ACL / privileged policy).

## Security Considerations (Prototype)

- Traffic is plaintext TCP by default; treat this as insecure on untrusted networks.
- The tunnel effectively grants server-side HDC access; you should add transport security and device authentication for any
  non-lab use (TLS + allowlist + per-device secret).
