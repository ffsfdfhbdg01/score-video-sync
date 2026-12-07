# Changelog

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
