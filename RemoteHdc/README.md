# RemoteHdc (server-side reverse tunnel)

This is a minimal reverse TCP tunnel so a Harmony device can “register” to a server and expose its **local HDC TCP port**
as a **server-side forward port**.

## Device App

The device-side app can be:

- `baozi/` (recommended): the AI assistant app that embeds the tunnel client and command panel (see `baozi/README.md`).
- `LocalHdc/` (legacy): the earlier standalone tunnel client kept for reference.

## Features

- Per-device server-side `forwardPort` (stable across reconnects while the server process is running).
- NDJSON control protocol + per-connection data channels.
- Designed to work with `hdc` unchanged (`hdc tconn 127.0.0.1:<forwardPort>`).
- Optional prototype command RPC: device can send `cmd` messages and the server executes them via `hdc shell`.

## Run

`python3 RemoteControl/RemoteHdc/remote_hdc_server.py --host 0.0.0.0 --public-host <SERVER_LAN_IP> --control-port 19000 --data-port 19001 --forward-port-base 20000`

After a device connects, the server will allocate a per-device `forwardPort` (starting at `forward-port-base`) and keep it stable across reconnects (while the server process is running), for example:

`127.0.0.1:20000`

Then on the server you can run:

`hdc tconn 127.0.0.1:20000`

## Notes

- If you bind `--host 0.0.0.0`, you must set `--public-host` to a real IP/hostname that the device can reach.
- The device connects out to the server (control + data); the server does not need to initiate connections to the device.

## Design

See `RemoteControl/RemoteHdc/docs/design.md`.

## Protocol (NDJSON)

- Control channel: `hello` → `helloAck` and then `open` messages per incoming connection.
- Data channel: client connects to `dataPort` and sends a first `channel` JSON line, then the socket becomes a raw byte pipe.
- Prototype RPC (optional): device sends `cmd`, server replies `cmdResult`.
