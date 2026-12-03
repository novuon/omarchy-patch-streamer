# Patch Streamer

Go live from the Omarchy bar without OBS. Patch Streamer sends a display, the
virtual `STREAM` display or Patch's Performer or Visualiser, with PipeWire
audio, to any RTMP/RTMPS service (X, YouTube, Twitch…), an SRT listener, an
Icecast server or a file. It runs the same broadcast engine as Patch's
Broadcast Unit (`patch-streamer`, from `crates/patch-broadcast`).

## Use

Open the widget. It reads top to bottom the way you run a stream:

1. **Preview and level**: a live picture of what will be sent and the sound
   level, before and during the stream.
2. **Go Live / End stream**, with the time on air, dropouts and data sent.
3. **Picture**: the source (a display, `STREAM`, Performer, Visualiser or no
   picture) and the quality. With `STREAM` chosen, turn the virtual display on
   or off and arrange its windows here.
4. **Sound**: the audio source.
5. **Stream settings**: the same as OBS's *Settings → Stream*. Paste the
   **Server URL** and **Stream key** your streaming service gives you, once.
   They are remembered; **Copy URL** and **Copy key** copy them again.

## Privacy

The stream key, SRT passphrase and Icecast password are never shown, so an
open popup on stream can't leak them. They are saved in
`$XDG_STATE_HOME/patch-streamer/secrets.json` (default
`~/.local/state/patch-streamer/`) with mode 0600, never in the settings file,
and are handed to the engine through its environment, not its command line.

The preview and level meter run only while the popup is open.

## Requirements

- Omarchy 4.6 with Hyprland and PipeWire.
- `patch-streamer` 0.8.11 or later in `~/.local/bin/` or on PATH: copy
  `bin/patch-streamer` from a [Patch release kit](https://github.com/novuon/patch-releases/releases).
  The full Patch app is optional.
- FFmpeg, `grim`, `pactl`, `parec`, Python 3 and `wl-copy` (from `wl-clipboard`).

## Install

```sh
omarchy plugin add https://github.com/novuon/omarchy-patch-streamer.git --enable
```

From a Patch release kit, copy `plugins/patch.streamer` to
`~/.config/omarchy/plugins/` and run `omarchy bar put patch.streamer --section right`.

## Remove

End any stream, then run `omarchy plugin remove patch.streamer`. To forget the
saved keys too: `rm -r ~/.local/state/patch-streamer ~/.config/patch-streamer`.
