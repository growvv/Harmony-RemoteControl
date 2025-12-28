# LocalHdc (device-side reverse tunnel client)

LocalHdc is a HarmonyOS app that connects **outbound** to `RemoteHdc` and exposes the device’s **local HDC TCP port**
through a **server-side forward port**. This enables running `hdc` from the server without a nearby PC.

> Note: This project is legacy. The current device-side app is `baozi/` (AI assistant + tunnel client).

## What It Does

- Maintains a long-lived **control connection** to the server (NDJSON).
- For each incoming server-side `forwardPort` connection, opens a **data connection** back to the server and proxies bytes
  to the device’s local HDC TCP port (default `127.0.0.1:10190`).
- Includes basic auto-reconnect for the control channel.
- Includes a small “Remote Commands” panel to send prototype UI actions (tap/swipe/input/listApps/startApp) to the server,
  which executes them via `hdc shell` (see `hmdriver2` for the canonical command set).
- Attempts best-effort background survival (may require device/ACL support).

## Prerequisites (Device)

- Developer options / debugging enabled.
- The device’s **local HDC TCP port must be listening** (the app only forwards to it). One common setup is:
  - `hdc ... tmode port 10190` (enable HDC TCP on the device)

## Build

From `RemoteControl/LocalHdc`:

- `ohpm install`
- `hvigorw assembleHap`

Output: `RemoteControl/LocalHdc/entry/build/default/outputs/default/entry-default-signed.hap`

## Run

1. Start `RemoteHdc` on the server (see `RemoteControl/RemoteHdc/README.md`).
2. Install and open `LocalHdc` on the device.
3. Enter:
   - `Server`: server IP/hostname reachable from the device
   - `CtrlPort`: server control port (default `19000`)
   - `DeviceId`: stable identifier (server uses this to keep the forward port stable)
   - `HDC Host/Port`: usually `127.0.0.1:10190`
4. Tap **Start** and note the `forward=<host:port>` shown in UI logs/status.
5. On the server:
   - `hdc tconn 127.0.0.1:<forwardPort>`
   - `hdc -t 127.0.0.1:<forwardPort> shell "echo OK"`

## Notes / Limitations

- Background keepalive uses `ohos.permission.KEEP_BACKGROUND_RUNNING` and continuous tasks; on many builds this needs ACL /
  system policy to actually work. The tunnel still has auto-reconnect to tolerate transient suspends.
- The implementation is a research prototype; it does not provide authentication/encryption by default.

## Design

See `RemoteControl/LocalHdc/docs/design.md`.
