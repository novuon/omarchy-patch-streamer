# Patch Streamer

An Omarchy bar widget for streaming a Wayland display and PipeWire audio. It
runs the same broadcast engine as Patch and can also run with the standalone
`patch-streamer` binary.

## Requirements

- Omarchy 4.6 with Hyprland and PipeWire.
- `patch-streamer` from a [Patch release kit](https://github.com/novuon/patch-releases/releases)
  that includes the binary. Copy the kit's `bin/patch-streamer` into `~/.local/bin/`.
- FFmpeg, `pactl`, `parec`, Python 3 and `wl-copy` (from `wl-clipboard`).
- [MediaMTX](https://github.com/bluenviron/mediamtx) 1.22 or later for the local
  RTMP server. Put it on PATH or in `~/.local/bin/`.

## Install

```sh
omarchy plugin add https://github.com/novuon/omarchy-patch-streamer.git --enable
omarchy bar put patch.streamer --section right
```

## Use

- **STREAM** lets you toggle the virtual display and choose video and audio
  sources. Performer and Visualiser sources require those windows in Patch.
  Expand **Send or record** to send to an RTMP, SRT or Icecast destination or
  record a file.
- **Local server** lets you start the server, copy the URL and masked secret,
  stream to it, and see a muted video preview. If a reader takes a single
  URL, append `/<stream-key>` to the server URL.

The local server listens on TCP port 1935. Clients with the key can read the
feed. RTMP is unencrypted, so use the local endpoint with clients on trusted
networks. The key is stored with mode 0600 under
`$XDG_STATE_HOME/patch-streamer/local-rtmp.key`, which defaults to
`~/.local/state/patch-streamer/local-rtmp.key`.

## Remove

Stop the broadcast and local server in the widget, then run
`omarchy plugin remove patch.streamer`. The app and its configuration can be
used independently of the widget.

## Validate

```sh
omarchy plugin validate .
node --test
```
