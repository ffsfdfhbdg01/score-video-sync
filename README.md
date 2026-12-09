# Score Video Sync

Write music to picture in **MuseScore Studio 4**: the video for your score plays
in an [mpv](https://mpv.io) window that follows MuseScore's playback — play,
stop, and every click on a measure.

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/samuelszul)

![Score Video Sync demo: clicking a bar moves the video, playback stays in sync, gain and LUFS meter](docs/demo.gif)

<sub>Demo film: [Sintel](https://durian.blender.org) &copy; Blender Foundation, CC BY 3.0</sub>

**[Step-by-step user guide → docs/GUIDE.md](docs/GUIDE.md)** · [Polska instrukcja → README.pl.md](README.pl.md)

- Windows, macOS and Linux
- Nothing to compile and no helper program: one plugin folder plus mpv
- Never edits your score
- Video and timing are remembered per score
- Timecode (HH:MM:SS:FF) at the top of the picture, on by default
- Video audio gain in dB and an EBU R128 loudness meter (LUFS, LRA, true peak)

> Score Video Sync is an independent project. It is not affiliated with or
> endorsed by MuseScore or Muse Group.

## Requirements

- MuseScore Studio 4.4 or newer (developed on 4.7.8)
- mpv (developed with 0.42) — the installer can install it for you

## Install

Download `score-video-sync-<version>.zip` from
[Releases](../../releases/latest), unpack it, then:

| System  | Run |
|---------|-----|
| Windows | double-click `install.cmd` (or `powershell -ExecutionPolicy Bypass -File install.ps1`) |
| macOS / Linux | `sh install.sh` in a terminal |

The installer copies the `ScoreVideoSync` folder into MuseScore's plugins
folder (it honours a custom folder set in *Preferences → Folders*), looks for
mpv and offers to install it (winget, Homebrew, apt, dnf, pacman or zypper).

Manual install: copy `plugin/ScoreVideoSync` into your MuseScore 4 plugins
folder (by default `Documents/MuseScore4/Plugins`) and install mpv yourself.

Then restart MuseScore and enable the plugins in **Home → Plugins**:
**Score Video Sync** and **Score Video Sync: Settings**.

### mpv

| System | Command |
|--------|---------|
| Windows | `winget install shinchiro.mpv` |
| macOS | `brew install mpv` |
| Debian/Ubuntu | `sudo apt install mpv` |
| Fedora | `sudo dnf install mpv` |
| Arch | `sudo pacman -S mpv` |

On Linux use the distribution package, not the Flatpak: a sandboxed mpv
cannot read the plugin folder.

## Use

1. **Save the score.** Settings are stored per score file.
2. **Plugins → Score Video Sync: Settings**
   - *Browse…* — choose the video.
   - *Score time* / *matches video time* — one moment that lines up. For music
     starting at 0:00 of the score over a film where it should come in at
     1:04.2, enter `0` and `1:04.2`. *Use playback position* copies the
     current playback cursor into *Score time*.
   - *Fine offset (ms)* — small corrections; positive values move the picture
     ahead of the music.
   - *Save and close*.
3. **Plugins → Score Video Sync** starts the video window. Give it a shortcut
   in *Preferences → Shortcuts* (search for "Score Video Sync").
4. Work as usual: Play/Stop and clicking measures move the video with the
   score. Control everything from MuseScore, not from the mpv window.
5. **To stop**, close the video window. Closing the score stops it too.
   Running the plugin again restarts the window.

Times can be typed as seconds (`75.5`) or minutes:seconds (`1:15.5`).

### Timecode

The video's timecode (`hh:mm:ss:ff`, counted from the start of the file at the
video's frame rate) is shown at the top centre of the picture. Press **T** in
the video window to hide or show it; the choice is saved and can also be set in
*Settings*.

### Video audio and loudness meter

The video window shows a loudness panel (top right) measured **after** the
gain, i.e. what you hear from the video:

- **M** momentary (400 ms) and **S** short-term (3 s) loudness bars in LUFS;
  the white tick marks the target. Green up to 1 LU above the target, amber up
  to 3 LU above, red beyond.
- **I** integrated loudness and **LRA** loudness range since the window opened
  (or since the last reset), **TP** true peak in dBTP (amber above −3, red
  above −1 dBTP).

Keys in the video window:

| Key | Action |
|-----|--------|
| ↑ / ↓ | video audio gain ±1 dB |
| Shift+↑ / Shift+↓ | ±0.1 dB |
| G | gain back to 0 dB |
| T | show / hide the timecode |
| L | show / hide the meter |
| R | reset integrated loudness and LRA |

Gain (−40 to +20 dB) and meter visibility are saved automatically; the
starting gain, the target (−23 EBU R128, −24 ATSC A/85, −14 for streaming) and
the meter can also be set in *Settings → Video audio*. The meter measures the
video's sound only: MuseScore's own playback is not routed through mpv.

## How it works

```
MuseScore ── plugin (QML) ──writes──▶ .svs-state.json ──polled by──▶ score-video-sync.lua (inside mpv)
              ▲                                                            │
              └────────────── reads ◀── .svs-mpv.json ◀──writes────────────┘
```

The plugin samples the playback position and play state 5–10 times a second
and writes them to a small JSON file. The Lua script inside mpv maps score
time to video time (`video = videoStart + (score − scoreStart) + offset`),
seeks on jumps, and absorbs small drift by changing playback speed by up to
5 %, so the picture does not stutter. Each side stops when the other goes
quiet, so no orphaned windows are left behind.

The plugin reads the score's identity once at start and otherwise only the
playback toolbar. It deliberately avoids `onScoreStateChanged` and frequent
score access, which can make MuseScore 4's layout jump while editing.

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Nothing happens when running the plugin | Open *Score Video Sync: Settings*: the *Last run* line shows the reason (unsaved score, no video attached, mpv not found). |
| "mpv did not start" | Use *Test* in Settings; enter the full path to mpv if needed. |
| The video is consistently early or late | Adjust *Fine offset*; audio output latency differs between systems. |
| Settings disappeared | They are tied to the score's file path: re-attach the video after moving or renaming the score. |

Files the plugin writes inside its folder: `svs-config.json` (settings),
`svs-status.json` (last run), `.svs-*.json` (runtime state).

## Uninstall

`install.ps1 -Uninstall` / `sh install.sh --uninstall` (add `-Purge` /
`--purge` to delete saved settings too), or delete the `ScoreVideoSync`
folder.

## Development

```
python tests/test_sync.py          # end-to-end test against a real mpv
python tests/test_sync.py --show   # same, with a visible window
```

The test plays the plugin's role, launches mpv with the Lua script on a
generated video (needs ffmpeg, or an mpv built with encoding support) and
checks seeking, playback drift, stopping, take-over and timeouts. CI runs it
on Linux, macOS and Windows.

## License

Copyright (C) 2026 Samuel Szulik ([github.com/ffsfdfhbdg01](https://github.com/ffsfdfhbdg01)).

Free software under the [GNU GPL v3 or later](LICENSE) with one additional
term (GPL section 7(b), see [NOTICE](NOTICE)): if you share this code or a work
based on it, keep the attribution *"Score Video Sync by Samuel Szulik
(https://github.com/ffsfdfhbdg01)"*, also in the credits or "About" information
your program shows. Version 1.0.0 was released under MIT.

## Support

If Score Video Sync saves you time, you can
[buy me a coffee](https://buymeacoffee.com/samuelszul). Thank you!
