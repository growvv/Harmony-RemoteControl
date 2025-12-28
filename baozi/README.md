# baozi (device-side AI assistant + tunnel)

`baozi/` is the recommended **device-side** app for this `RemoteControl` stack. It embeds:

- the reverse HDC tunnel client (connects to `RemoteHdc`), and
- a minimal assistant UI that can issue remote-control commands (tap/swipe/input/home/back/listApps/startApp).

This replaces the legacy standalone client `LocalHdc/`.

## Build

From `RemoteControl/`:

- `cd baozi && ohpm install`
- `cd baozi && hvigorw assembleHap`

## Install / Launch (example)

- Install: `hdc -t <device:port> install -r baozi/entry/build/default/outputs/default/entry-default-signed.hap`
- Launch: `hdc -t <device:port> shell aa start -b <bundleName> -a EntryAbility`

## Notes

- `build-profile.json5` and local signing materials are intentionally ignored by git.
- If you still have `LocalHdc` installed with the same `bundleName`, uninstall one of them to avoid conflicts.

