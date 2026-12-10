"""End-to-end test of the mpv side of Score Video Sync.

Plays the role of the MuseScore plugin: writes the state file the way
ScoreVideoSync.qml does, launches a real mpv with score-video-sync.lua and a
generated test video, and checks the player's position through mpv's JSON IPC.

Usage: python tests/test_sync.py [--mpv PATH] [--show]
Needs only mpv and the Python standard library.

Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE and NOTICE)
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / "plugin" / "ScoreVideoSync" / "score-video-sync.lua"
# lavfi sources cannot seek, so render a real file with frequent keyframes.
TESTSRC = "testsrc=duration=120:size=320x180:rate=30"
# EBU Tech 3341 reference: stereo 1 kHz sine at -23 dBFS reads -23.0 LUFS.
TONE = "aevalsrc=0.0707946*sin(2*PI*1000*t)|0.0707946*sin(2*PI*1000*t):s=48000:d=120"
VIDEO = ""
# GitHub's macOS runners are shared VMs whose audio clock stalls now and then;
# allow them more drift than a real machine (the plugin targets tens of ms).
DRIFT_TOL = 0.20 if sys.platform == "darwin" and os.environ.get("CI") else 0.12


def make_video(mpv: str, workdir: Path) -> str:
    out = workdir / "testsrc.mkv"
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", TESTSRC,
               "-f", "lavfi", "-i", TONE, "-c:v", "libx264", "-preset", "ultrafast", "-g", "15",
               "-c:a", "flac", "-shortest", str(out)]
    else:
        cmd = [mpv, "--no-config", "--really-quiet", f"av://lavfi:{TESTSRC}", f"--o={out}",
               "--ovc=libx264", "--ovcopts=g=15,preset=ultrafast"]
    subprocess.run(cmd, check=True, timeout=300)
    if not out.is_file() or out.stat().st_size == 0:
        raise SystemExit("could not render the test video (install ffmpeg)")
    return str(out)


class Ipc:
    """Minimal mpv JSON IPC client (named pipe on Windows, Unix socket elsewhere)."""

    def __init__(self, endpoint: str) -> None:
        self.endpoint = endpoint
        self.request_id = 0

    def _exchange(self, payload: bytes) -> list[bytes]:
        if os.name == "nt":
            with open(self.endpoint, "r+b", buffering=0) as pipe:
                pipe.write(payload)
                lines = []
                while True:  # mpv may interleave event lines before the reply
                    line = pipe.readline()
                    lines.append(line)
                    if not line or b"request_id" in line:
                        return lines
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(2)
            s.connect(self.endpoint)
            s.sendall(payload)
            data = b""
            while b"request_id" not in data:
                chunk = s.recv(65536)
                if not chunk:
                    break
                data += chunk
            return data.splitlines()

    def command(self, *args) -> None:
        self.request_id += 1
        msg = json.dumps({"command": list(args), "request_id": self.request_id}).encode() + b"\n"
        try:
            self._exchange(msg)
        except OSError:
            time.sleep(0.05)
            self._exchange(msg)

    def get(self, prop: str):
        self.request_id += 1
        rid = self.request_id
        msg = json.dumps({"command": ["get_property", prop], "request_id": rid}).encode() + b"\n"
        for _ in range(3):
            try:
                for line in self._exchange(msg):
                    if not line.strip():
                        continue
                    reply = json.loads(line)
                    if reply.get("request_id") == rid:
                        return reply.get("data")
            except OSError:
                time.sleep(0.05)  # pipe instance busy: retry
        return None


class FakePlugin:
    def __init__(self, workdir: Path, session: str | None = None, started: int | None = None) -> None:
        self.state = workdir / ".svs-state.json"
        self.status = workdir / ".svs-mpv.json"
        self.session = session or uuid.uuid4().hex
        self.started = started if started is not None else int(time.time() * 1000)
        self.seq = 0
        self.mapping = {"videoStart": 0.0, "scoreStart": 0.0, "offset": 0.0}

    def write(self, t: float, playing: bool, closed: bool = False) -> None:
        self.seq += 1
        payload = {"v": 1, "session": self.session, "started": self.started, "seq": self.seq,
                   "t": t, "playing": playing, "closed": closed, "reason": "test" if closed else "",
                   **self.mapping}
        self.state.write_text(json.dumps(payload) + "\n", encoding="utf-8")

    def mpv_status(self) -> dict:
        try:
            return json.loads(self.status.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}


def launch(mpv: str, plugin: FakePlugin, ipc_name: str, show: bool, start: float = 0.0) -> subprocess.Popen:
    args = [mpv, "--no-config", "--keep-open=yes", "--pause=yes", f"--start={start:.3f}",
            f"--input-ipc-server={ipc_name}", f"--script={LUA}",
            f"--script-opts-append=svs-state={plugin.state}",
            f"--script-opts-append=svs-status={plugin.status}",
            f"--script-opts-append=svs-session={plugin.session}",
            f"--script-opts-append=svs-started={plugin.started}"]
    if show:
        args.append("--force-window=yes")
    else:
        args += ["--vo=null", "--ao=null"]
    args += ["--", VIDEO]
    return subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def ipc_endpoint(workdir: Path) -> str:
    name = "svs-test-" + uuid.uuid4().hex[:8]
    return rf"\\.\pipe\{name}" if os.name == "nt" else str(workdir / f"{name}.sock")


def run_loop(plugin: FakePlugin, seconds: float, clock: dict, playing: bool, interval: float = 0.1) -> None:
    """Advance the fake score clock like real playback and heartbeat the state file."""
    end = time.monotonic() + seconds
    # Keep the clock running across calls, as real playback does between checks.
    last = clock["at"] if playing and clock.get("playing") and "at" in clock else time.monotonic()
    while time.monotonic() < end:
        now = time.monotonic()
        if playing:
            clock["t"] += now - last
        last = now
        plugin.write(clock["t"], playing)
        clock["at"] = now
        clock["playing"] = playing
        time.sleep(interval)


def score_now(clock: dict) -> float:
    """The fake score position right now, not at the last state write."""
    if clock.get("playing"):
        return clock["t"] + (time.monotonic() - clock["at"])
    return clock["t"]


def position(ipc: Ipc) -> float:
    """time-pos, or NaN when it cannot be read (so a failed read never passes a check)."""
    value = ipc.get("time-pos")
    return float(value) if isinstance(value, (int, float)) else float("nan")


def wait_for(predicate, timeout: float, step: float = 0.05) -> bool:
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if predicate():
            return True
        time.sleep(step)
    return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mpv", default=shutil.which("mpv") or "mpv")
    parser.add_argument("--show", action="store_true", help="open a visible video window")
    args = parser.parse_args()

    mpv = args.mpv
    if os.name == "nt" and mpv.lower().endswith(".com"):
        exe = Path(mpv).with_suffix(".exe")
        mpv = str(exe) if exe.is_file() else mpv

    failures: list[str] = []

    def check(name: str, ok: bool, detail: str = "") -> None:
        print(("PASS " if ok else "FAIL ") + name + (f"  ({detail})" if detail else ""))
        if not ok:
            failures.append(name)

    with tempfile.TemporaryDirectory(prefix="svs-test-") as tmp:
        work = Path(tmp)
        global VIDEO
        VIDEO = make_video(mpv, work)
        plugin = FakePlugin(work)
        plugin.mapping = {"videoStart": 10.0, "scoreStart": 0.0, "offset": 0.0}
        clock = {"t": 5.0}
        plugin.write(clock["t"], False)
        endpoint = ipc_endpoint(work)
        proc = launch(mpv, plugin, endpoint, args.show, start=15.0)
        ipc = Ipc(endpoint)
        try:
            ok = wait_for(lambda: plugin.mpv_status().get("session") == plugin.session, 10)
            check("mpv starts and reports status", ok, str(plugin.mpv_status()))

            # 1. Paused: video holds the frame for score 5 s -> video 15 s.
            run_loop(plugin, 1.0, clock, playing=False)
            pos = position(ipc)
            check("paused position follows mapping", abs(pos - 15.0) < 0.1, f"time-pos={pos:.3f}")
            check("paused while score is stopped", ipc.get("pause") is True)

            # 2. Clicking another measure while stopped seeks there.
            clock["t"] = 40.0
            run_loop(plugin, 1.0, clock, playing=False)
            pos = position(ipc)
            check("seek while stopped", abs(pos - 50.0) < 0.1, f"time-pos={pos:.3f}")

            # 2b. Timecode overlay: on by default, shows the frame, toggles off/on.
            wait_for(lambda: plugin.mpv_status().get("timecodeText") == "00:00:50:00", 2)
            status = plugin.mpv_status()
            check("timecode on by default", status.get("timecode") is True, str(status.get("timecode")))
            check("timecode shows HH:MM:SS:FF", status.get("timecodeText") == "00:00:50:00",
                  str(status.get("timecodeText")))
            ipc.command("script-message", "svs-timecode", "no")
            off = wait_for(lambda: plugin.mpv_status().get("timecode") is False
                           and plugin.mpv_status().get("timecodeText") is None, 2)
            check("timecode can be turned off", off, str(plugin.mpv_status().get("timecode")))
            ipc.command("script-message", "svs-timecode", "yes")
            wait_for(lambda: plugin.mpv_status().get("timecode") is True, 2)

            # 3. Playback: after a few seconds the video tracks the score clock.
            run_loop(plugin, 4.0, clock, playing=True)
            pos, expected = position(ipc), 10.0 + score_now(clock)
            check("playing stays in sync", abs(pos - expected) < DRIFT_TOL, f"drift={pos - expected:+.3f}s")
            check("not paused while playing", ipc.get("pause") is False)

            # 4. Jump during playback (user clicks elsewhere while playing).
            clock["t"] = 80.0
            run_loop(plugin, 2.0, clock, playing=True)
            pos, expected = position(ipc), 10.0 + score_now(clock)
            check("jump while playing", abs(pos - expected) < DRIFT_TOL, f"drift={pos - expected:+.3f}s")

            # 4b. Loudness meter and audio gain (needs the reference tone track).
            if ipc.get("current-tracks/audio/id") is not None:
                run_loop(plugin, 4.0, clock, playing=True)
                meta = ipc.get("af-metadata/svsmeter") or {}
                m = float(meta.get("lavfi.r128.M", "nan"))
                check("meter reads reference tone at -23 LUFS", abs(m + 23.0) < 0.3, f"M={m:.2f}")
                ipc.command("script-message", "svs-gain", "6")
                # Short-term loudness spans 3 s: keep playing until it settles
                # at the new level (up to 12 s on a slow machine).
                st = float("nan")
                for _ in range(24):
                    run_loop(plugin, 0.5, clock, playing=True)
                    meta = ipc.get("af-metadata/svsmeter") or {}
                    st = float(meta.get("lavfi.r128.S", "nan"))
                    if abs(st + 17.0) < 0.3:
                        break
                check("+6 dB gain raises loudness by 6 LU", abs(st + 17.0) < 0.3, f"S={st:.2f}")
                check("gain reported to the plugin", abs(float(plugin.mpv_status().get("gain", 0)) - 6.0) < 0.01,
                      str(plugin.mpv_status().get("gain")))

                # The gain must survive what MuseScore does next: clicking another
                # bar (seek while playing) and Stop / Play (seek while paused).
                clock["t"] -= 20.0
                run_loop(plugin, 2.5, clock, playing=True)
                meta = ipc.get("af-metadata/svsmeter") or {}
                m = float(meta.get("lavfi.r128.M", "nan"))
                check("gain kept after a jump while playing", abs(m + 17.0) < 0.5, f"M={m:.2f}")
                run_loop(plugin, 1.0, clock, playing=False)
                clock["t"] += 7.0
                run_loop(plugin, 1.0, clock, playing=False)
                run_loop(plugin, 2.5, clock, playing=True)
                meta = ipc.get("af-metadata/svsmeter") or {}
                m = float(meta.get("lavfi.r128.M", "nan"))
                check("gain kept after stop, click and play", abs(m + 17.0) < 0.5, f"M={m:.2f}")
                labels = [f.get("label") for f in (ipc.get("af") or [])]
                check("meter still measures after the gain", labels.index("svsgain") < labels.index("svsmeter"),
                      str(labels))
                ipc.command("script-message", "svs-gain", "0")
            else:
                print("SKIP loudness checks (test video has no audio; install ffmpeg)")

            # 5. Stop playback: video pauses at the score position.
            run_loop(plugin, 1.0, clock, playing=False)
            pos = position(ipc)
            check("pause on stop", ipc.get("pause") is True and abs(pos - (10.0 + clock["t"])) < 0.1,
                  f"time-pos={pos:.3f}")

            # 6. Score before the video start: hold the first frame.
            plugin.mapping["videoStart"] = 0.0
            plugin.mapping["scoreStart"] = 30.0
            clock["t"] = 10.0
            run_loop(plugin, 1.0, clock, playing=True)
            pos = position(ipc)
            check("before video start holds first frame", 0 <= pos < 0.1 and ipc.get("pause") is True,
                  f"time-pos={pos:.3f}")

            # 7. Plugin finishes the session -> mpv quits.
            plugin.write(clock["t"], False, closed=True)
            proc.wait(timeout=6)
            check("closed session quits mpv", proc.returncode is not None)
        finally:
            if proc.poll() is None:
                proc.kill()

        # 8. Plugin goes silent (MuseScore crashed) -> mpv quits on its own.
        plugin = FakePlugin(work)
        plugin.write(0.0, False)
        proc = launch(mpv, plugin, ipc_endpoint(work), args.show)
        try:
            t0 = time.monotonic()
            proc.wait(timeout=12)
            check("silent plugin -> mpv quits", True, f"after {time.monotonic() - t0:.1f}s")
        except subprocess.TimeoutExpired:
            check("silent plugin -> mpv quits", False)
            proc.kill()

        # 9. A newer session takes over -> the older player quits.
        old = FakePlugin(work, started=1000)
        old.write(0.0, False)
        proc = launch(mpv, old, ipc_endpoint(work), args.show)
        try:
            wait_for(lambda: old.mpv_status().get("session") == old.session, 10)
            new = FakePlugin(work, started=2000)
            new.write(0.0, False)
            proc.wait(timeout=6)
            check("newer session takes over", True)
        except subprocess.TimeoutExpired:
            check("newer session takes over", False)
            proc.kill()

    print()
    print("all passed" if not failures else f"{len(failures)} failed: {', '.join(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
