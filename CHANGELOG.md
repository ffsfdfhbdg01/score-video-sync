# Changelog

## 1.1.1

- Fix: the video audio gain set with Up/Down fell back to its starting value
  whenever MuseScore moved the playhead (clicking a bar, Stop / Play). The gain
  now stays where you set it.
- The timecode redraws only when the picture changes, instead of on a timer.

## 1.1.0

- Timecode (HH:MM:SS:FF) at the top centre of the video, on by default.
  Toggle with **T** in the video window or in Settings; the choice is saved.
- Step-by-step English user guide: `docs/GUIDE.md`.
- License changed from MIT to **GPL-3.0-or-later** with an additional
  attribution term (GPL section 7(b), see `NOTICE`): copies and derived works
  must credit "Score Video Sync by Samuel Szulik
  (https://github.com/ffsfdfhbdg01)". Version 1.0.0 remains available under MIT.
- The settings dialog shows the version, author and license.

## 1.0.0

First release.

- Video window in mpv follows MuseScore Studio 4 playback: play, stop and
  clicks on measures; small drift is absorbed with gentle speed changes.
- Per-score video and timing (score time ↔ video time, fine offset).
- Settings dialog with mpv test and "use playback position".
- Video audio gain in dB (Up/Down in the video window, saved per score) and an
  EBU R128 loudness meter: momentary, short-term, integrated, LRA, true peak.
- Installers for Windows (`install.cmd` / `install.ps1`) and macOS / Linux
  (`install.sh`), with optional mpv installation and uninstall.
- No helper process or network port: plugin and mpv talk through files.
