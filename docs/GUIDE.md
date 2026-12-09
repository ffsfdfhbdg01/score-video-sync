# Score Video Sync: user guide

This guide takes you from a fresh install to scoring a scene, step by step.
For a short overview see the [README](../README.md).

![Score Video Sync demo](demo.gif)

## Contents

1. [What you get](#1-what-you-get)
2. [What you need](#2-what-you-need)
3. [Install](#3-install)
4. [Turn the plugins on](#4-turn-the-plugins-on)
5. [Attach a video to your score](#5-attach-a-video-to-your-score)
6. [Line up the music with the picture](#6-line-up-the-music-with-the-picture)
7. [Everyday work](#7-everyday-work)
8. [Timecode](#8-timecode)
9. [Video sound and the loudness meter](#9-video-sound-and-the-loudness-meter)
10. [Keys in the video window](#10-keys-in-the-video-window)
11. [Tips for scoring to picture](#11-tips-for-scoring-to-picture)
12. [Troubleshooting](#12-troubleshooting)
13. [Update and uninstall](#13-update-and-uninstall)
14. [Credits and license](#14-credits-and-license)

## 1. What you get

Score Video Sync adds two plugins to MuseScore Studio 4:

| Plugin | What it does |
|---|---|
| **Score Video Sync: Settings** | Attaches a video to the current score and sets how score time maps to video time. |
| **Score Video Sync** | Opens the video in an [mpv](https://mpv.io) window that follows MuseScore: play, stop, and every click on a bar. |

The video window also shows the **timecode** of the picture and a **loudness
meter** for the video's own sound, and lets you turn that sound up or down.
The plugin never edits your score.

## 2. What you need

- **MuseScore Studio 4.4 or newer** (developed on 4.7.8)
- **mpv**, a free video player. The installer offers to install it for you.
- A video file mpv can play: MP4, MOV, MKV, WebM, AVI and most others.

## 3. Install

1. Download `score-video-sync-<version>.zip` from the
   [latest release](https://github.com/ffsfdfhbdg01/score-video-sync/releases/latest)
   and unpack it anywhere.
2. Run the installer:

   | System | What to do |
   |---|---|
   | Windows | Double-click `install.cmd`. |
   | macOS / Linux | Open a terminal in the unpacked folder and run `sh install.sh`. |

3. The installer finds your MuseScore plugins folder (including a custom one
   set in *Preferences → Folders*), copies the plugin there, and checks for
   mpv. If mpv is missing it asks whether to install it (winget on Windows,
   Homebrew on macOS, apt / dnf / pacman / zypper on Linux).
4. **Restart MuseScore.**

<details>
<summary>Installing by hand</summary>

1. Copy the folder `plugin/ScoreVideoSync` into your MuseScore 4 plugins
   folder (by default `Documents/MuseScore4/Plugins`).
2. Install mpv:

   | System | Command |
   |---|---|
   | Windows | `winget install shinchiro.mpv` |
   | macOS | `brew install mpv` |
   | Debian / Ubuntu | `sudo apt install mpv` |
   | Fedora | `sudo dnf install mpv` |
   | Arch | `sudo pacman -S mpv` |

   On Linux use your distribution's package, not the Flatpak: a sandboxed mpv
   cannot read the plugin folder.

</details>

## 4. Turn the plugins on

1. In MuseScore open **Home → Plugins**.
2. Enable **Score Video Sync** and **Score Video Sync: Settings**.
3. Recommended: give **Score Video Sync** a keyboard shortcut in
   **Preferences → Shortcuts** (search for "Score Video Sync"), so you can open
   the video window with one key.

Both plugins now appear in the **Plugins** menu.

## 5. Attach a video to your score

1. **Save the score first.** Settings are stored per score file, so an unsaved
   score has nowhere to keep them.
2. Open **Plugins → Score Video Sync: Settings**.
3. Click **Browse…** and choose the video.
4. Click **Save and close**.
5. Open **Plugins → Score Video Sync** (or press your shortcut). The video
   window appears, paused on the frame that matches the playback position.

## 6. Line up the music with the picture

You tell the plugin **one moment that lines up**: a time in the score and the
time in the video where it should land. Everything else follows from that.

**Example.** Your cue starts at bar 1 of the score, and it should come in when
the door slams in the film at 1:04.2:

| Field | Value |
|---|---|
| Score time | `0` |
| matches video time | `1:04.2` |

Now bar 1 plays with 1:04.2 of the film, and pressing Stop before the music
starts shows the frames before it.

Handy details:

- **Use playback position** copies the current playback cursor into *Score
  time*. Click the bar where the hit should land, press this button, then type
  the matching video time.
- Times can be typed as seconds (`75.5`), minutes:seconds (`1:15.5`) or
  hours:minutes:seconds (`0:01:15.5`).
- **Fine offset (ms)** nudges the whole picture. Positive values move the
  picture **ahead** of the music. Use it if the film always feels a little
  early or late on your system (audio output latency differs between
  computers).
- Settings are remembered per score, so each cue can have its own video and
  alignment.

## 7. Everyday work

- **Play / Stop** in MuseScore: the video plays and stops with the score.
- **Click any bar**: the video jumps to the matching frame, whether playback
  is running or not.
- **Before the start of the film** the first frame is held; **after the end**
  the last frame is held.
- Control everything from MuseScore, not from the video window: the plugin
  keeps the picture in step and would undo changes made in mpv.
- **To stop**, close the video window. Closing the score stops it too.
  Running the plugin again restarts the window.

Small differences are corrected smoothly by adjusting playback speed (up to
5 %), so the picture does not stutter; larger jumps are corrected with a seek.

## 8. Timecode

The video's timecode is shown at the **top centre of the picture**, on by
default:

```
00:01:04:05
hh:mm:ss:ff   (hours : minutes : seconds : frames)
```

- Frames are counted at the video's frame rate. For 23.976 and 29.97 fps
  videos the frame count is labelled at 24 and 30 (non-drop-frame).
- The timecode starts at 00:00:00:00 at the beginning of the file. It does
  not read timecode embedded in the file, so a film whose picture starts at
  01:00:00:00 in an editor shows 00:00:00:00 here.
- Press **T** in the video window to hide or show it. Your choice is saved; it
  can also be changed in *Settings → Show the timecode at the top of the
  video*.

## 9. Video sound and the loudness meter

The video's own sound (dialogue, effects, a temp track) plays from the video
window. You can set its level independently from your MuseScore playback.

**Gain.** Press **↑ / ↓** in the video window for ±1 dB, **Shift+↑ /
Shift+↓** for ±0.1 dB, **G** for 0 dB. The range is −40 to +20 dB. The gain is
saved per score; a starting value can also be typed in *Settings → Video
audio*.

**Meter.** The panel at the top right measures the video's sound **after**
the gain, i.e. what you hear, to the EBU R128 standard:

| Reading | Meaning |
|---|---|
| **M** | momentary loudness (400 ms), LUFS |
| **S** | short-term loudness (3 s), LUFS |
| **I** | integrated loudness since the window opened or the last reset |
| **LRA** | loudness range |
| **TP** | true peak, dBTP |

The white tick on the bars is your **target** (set in *Settings → Loudness
target*: −23 for EBU R128 broadcast, −24 for ATSC A/85, about −14 for
streaming). Bars are green up to 1 LU over the target, amber up to 3 LU over,
red beyond. True peak turns amber above −3 dBTP and red above −1 dBTP.

Press **L** to hide or show the meter, **R** to reset the integrated reading.

The meter measures the video's sound only: MuseScore's own playback does not
go through mpv.

## 10. Keys in the video window

| Key | Action |
|---|---|
| ↑ / ↓ | video sound ±1 dB |
| Shift+↑ / Shift+↓ | video sound ±0.1 dB |
| G | video sound back to 0 dB |
| T | show / hide the timecode |
| L | show / hide the loudness meter |
| R | reset integrated loudness and LRA |

Click into the video window first so it receives the keys, then click back
into MuseScore to keep working.

## 11. Tips for scoring to picture

- Keep the video window on top (*Settings → Keep the video window on top*,
  on by default) and place it beside the score.
- Use a **proxy**: a smaller, lower-resolution copy of the film seeks faster.
  Files with frequent keyframes (for example re-encoded with `ffmpeg -g 12`)
  jump most precisely.
- Find hit points with the timecode: stop on the frame, read its timecode,
  then place the bar there with *Score time / matches video time*.
- Turn the film's sound down a few dB while writing, so your music is not
  masked, and check the balance with the meter before export.
- One score per cue keeps alignments simple: each score remembers its own
  video, start and offset.

## 12. Troubleshooting

| Symptom | What to do |
|---|---|
| Nothing happens when running the plugin | Open *Score Video Sync: Settings*. The *Last run* line shows why: unsaved score, no video attached, or mpv not found. |
| "mpv did not start" | Click *Test* next to the mpv path in Settings. If mpv is not found, enter its full path (for example `C:\Program Files\MPV Player\mpv.exe`). |
| The video is always a little early or late | Adjust *Fine offset (ms)*. |
| The settings disappeared | They belong to the score's file path. After moving or renaming the score, attach the video again. |
| No meter | The video has no sound track, or the meter is hidden (press **L**). |
| Keys do nothing | Click into the video window first. |
| Linux: the video window does not open | Use the distribution's mpv package instead of the Flatpak. |

The plugin keeps its files inside its own folder: `svs-config.json`
(settings), `svs-status.json` (last run) and `.svs-*.json` (runtime state).

Found a bug or have an idea?
[Open an issue](https://github.com/ffsfdfhbdg01/score-video-sync/issues).

## 13. Update and uninstall

**Update:** download the new release and run the installer again. Your
settings are kept.

**Uninstall:**

| System | Command |
|---|---|
| Windows | `powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall` |
| macOS / Linux | `sh install.sh --uninstall` |

Add `-Purge` / `--purge` to delete saved settings as well, or simply delete the
`ScoreVideoSync` folder from your plugins folder. mpv stays installed.

## 14. Credits and license

Score Video Sync by Samuel Szulik (https://github.com/ffsfdfhbdg01).

Free software under the GNU General Public License v3 or later, with an
additional term (GPL section 7(b)): anyone who shares this code or a work
based on it must keep the attribution above, including in the credits or
"About" information their program shows. See [LICENSE](../LICENSE) and
[NOTICE](../NOTICE).

Not affiliated with or endorsed by MuseScore or Muse Group. The demo uses the
film *Sintel*, © Blender Foundation (durian.blender.org), CC BY 3.0.

If the plugin saves you time, you can
[buy me a coffee](https://buymeacoffee.com/samuelszul).
