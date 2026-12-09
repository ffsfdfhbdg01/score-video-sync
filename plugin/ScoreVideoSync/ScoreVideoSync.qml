// Score Video Sync: opens the video attached to the current score in mpv and
// keeps it in step with MuseScore playback.
//
// Design notes:
// * The plugin never edits the score. It reads the score's identity once at
//   start and afterwards only checks once per second that a score is open.
//   Polling score objects on every tick or handling onScoreStateChanged made
//   MuseScore 4's vertical layout drift while editing.
// * Playback state goes to mpv through a JSON file that the bundled Lua script
//   (score-video-sync.lua) polls. No helper process, no network port.
//
// Score Video Sync
// Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
// SPDX-License-Identifier: GPL-3.0-or-later
// Licensed under the GNU GPL v3 or later with an author-attribution term
// (GPL section 7(b)); see the files LICENSE and NOTICE.

import QtQuick
import MuseScore 3.0
import MuseScore.Playback
import FileIO 3.0

MuseScore {
    id: root

    title: "Score Video Sync"
    description: "Open the video attached to this score in mpv and keep it in sync with playback. Run again to restart; close the video window to stop. By Samuel Szulik, GPL-3.0."
    version: "1.1.0"
    categoryCode: "playback"
    requiresScore: true

    readonly property string playIconPause: "62409"  // shown while playing
    readonly property string playIconPlay: "61213"   // shown while stopped

    property string pluginDir: ""
    property string session: ""
    property real startedMs: 0
    property int seq: 0
    property bool running: false
    property bool closing: false
    property bool mpvSeen: false
    property int mpvHeartbeat: -1
    property real mpvHeartbeatAt: 0
    property real launchedAt: 0
    property string statusText: "idle"
    property string statusDetail: ""

    property string videoPath: ""
    property real videoStart: 0
    property real scoreStart: 0
    property real offset: 0
    property string scoreKey: ""
    property real gainDb: 0
    property bool meterOn: true
    property bool timecodeOn: true

    property real previousPlayTime: -1
    property int movingSamples: 0
    property int stillSamples: 0
    property bool inferredPlaying: false
    property bool lastPlaying: false

    PlaybackToolBarModel { id: playback }

    FileIO { id: configFile }
    FileIO { id: mpvPathFile }
    FileIO { id: stateFile }
    FileIO { id: activeFile }
    FileIO { id: mpvStatusFile }
    FileIO { id: statusFile }
    FileIO { id: probeFile }

    QProcess { id: mpvProcess }

    Timer {
        id: tickTimer
        interval: 100
        repeat: true
        onTriggered: root.tick()
    }

    Timer {
        id: watchTimer
        interval: 1000
        repeat: true
        onTriggered: root.watch()
    }

    // ---------------------------------------------------------------- paths

    function localPath(url) {
        var s = String(url)
        if (s.indexOf("file:///") === 0) {
            s = (Qt.platform.os === "windows") ? s.substring(8) : s.substring(7)
        } else if (s.indexOf("file://") === 0) {
            s = s.substring(7)
        }
        try { s = decodeURIComponent(s) } catch (e) {}
        return s
    }

    function findPluginDir() {
        var file = localPath(Qt.resolvedUrl("ScoreVideoSync.qml"))
        var cut = Math.max(file.lastIndexOf("/"), file.lastIndexOf("\\"))
        return cut >= 0 ? file.slice(0, cut) : file
    }

    function pathIn(name) { return root.pluginDir + "/" + name }

    // ------------------------------------------------------------- files

    function readJson(fileIo, path) {
        fileIo.source = path
        if (!fileIo.exists()) {
            return null
        }
        try {
            var text = String(fileIo.read())
            return text.length ? JSON.parse(text) : null
        } catch (e) {
            return null
        }
    }

    function writeJson(fileIo, path, value) {
        fileIo.source = path
        return fileIo.write(JSON.stringify(value) + "\n")
    }

    function exists(path) {
        probeFile.source = path
        return probeFile.exists()
    }

    // ------------------------------------------------------------- score

    // Must match the key used by ScoreVideoSyncSettings.qml.
    function readScoreKey() {
        try {
            if (!curScore) {
                return ""
            }
            var candidates = [curScore.filePath, curScore.path]
            for (var i = 0; i < candidates.length; ++i) {
                if (candidates[i] !== undefined && candidates[i] !== null && String(candidates[i]).length) {
                    return String(candidates[i]).replace(/\\/g, "/")
                }
            }
            if (curScore.scoreName) {
                return "name:" + String(curScore.scoreName)
            }
        } catch (e) {}
        return ""
    }

    // -------------------------------------------------------------- mpv

    function resolveMpv(config) {
        if (config && config.mpvPath && String(config.mpvPath).length) {
            return String(config.mpvPath)
        }
        mpvPathFile.source = pathIn("mpv-path.txt")
        if (mpvPathFile.exists()) {
            var fromInstaller = String(mpvPathFile.read()).trim()
            if (fromInstaller.length && exists(fromInstaller)) {
                return fromInstaller
            }
        }
        var candidates = []
        if (Qt.platform.os === "windows") {
            candidates = ["C:/Program Files/mpv/mpv.exe", "C:/Program Files/MPV Player/mpv.exe",
                          "C:/ProgramData/chocolatey/lib/mpvio.install/tools/mpv.exe",
                          "C:/ProgramData/chocolatey/bin/mpv.exe"]
        } else if (Qt.platform.os === "osx") {
            candidates = ["/opt/homebrew/bin/mpv", "/usr/local/bin/mpv", "/Applications/mpv.app/Contents/MacOS/mpv"]
        } else {
            candidates = ["/usr/bin/mpv", "/usr/local/bin/mpv", "/snap/bin/mpv"]
        }
        for (var i = 0; i < candidates.length; ++i) {
            if (exists(candidates[i])) {
                return candidates[i]
            }
        }
        return "mpv" // rely on PATH
    }

    // ---------------------------------------------------------- playback

    function seconds(value) {
        if (value === null || value === undefined) {
            return 0
        }
        if (typeof value === "number") {
            return value
        }
        if (value instanceof Date) {
            return value.getHours() * 3600 + value.getMinutes() * 60 + value.getSeconds() + value.getMilliseconds() / 1000
        }
        var n = Number(value)
        return isNaN(n) ? 0 : n
    }

    function toolbarPlaying() {
        try {
            var items = playback.items
            if (!items || items.length < 2 || !items[1]) {
                return null
            }
            var icon = String(items[1].icon)
            if (icon === root.playIconPause) {
                return true
            }
            if (icon === root.playIconPlay) {
                return false
            }
        } catch (e) {}
        return null
    }

    // Fallback when the toolbar icon cannot be read: playback is running when
    // the play position moves forward at roughly real time.
    function inferPlaying(delta, intervalSeconds) {
        if (delta > 0.01 && delta < intervalSeconds * 4) {
            root.movingSamples += 1
            root.stillSamples = 0
        } else if (Math.abs(delta) <= 0.001) {
            root.stillSamples += 1
            root.movingSamples = 0
        } else {
            root.movingSamples = 0
            root.stillSamples = 0
            root.inferredPlaying = false // a jump: user clicked elsewhere
        }
        if (root.movingSamples >= 2) {
            root.inferredPlaying = true
        } else if (root.stillSamples >= 2) {
            root.inferredPlaying = false
        }
        return root.inferredPlaying
    }

    function sample() {
        var t = seconds(playback.playTime)
        var delta = root.previousPlayTime < 0 ? 0 : t - root.previousPlayTime
        root.previousPlayTime = t
        var inferred = inferPlaying(delta, tickTimer.interval / 1000)
        var fromToolbar = toolbarPlaying()
        return { t: t, playing: fromToolbar === null ? inferred : fromToolbar }
    }

    function writeState(t, playing, closed, reason) {
        root.seq += 1
        writeJson(stateFile, pathIn(".svs-state.json"), {
            v: 1,
            session: root.session,
            started: root.startedMs,
            seq: root.seq,
            t: t,
            playing: playing,
            videoStart: root.videoStart,
            scoreStart: root.scoreStart,
            offset: root.offset,
            closed: closed,
            reason: reason || ""
        })
    }

    function writeStatus(state, detail) {
        root.statusText = state
        root.statusDetail = detail || ""
        writeJson(statusFile, pathIn("svs-status.json"), {
            state: state,
            detail: root.statusDetail,
            video: root.videoPath,
            session: root.session,
            time: new Date().toISOString()
        })
    }

    // ------------------------------------------------------------ control

    function fail(message) {
        writeStatus("error", message)
        console.log("Score Video Sync: " + message)
        quit()
    }

    function start() {
        root.pluginDir = findPluginDir()
        playback.load()

        var key = readScoreKey()
        if (!key.length) {
            fail("Save the score first, then attach a video in Plugins > Score Video Sync: Settings.")
            return
        }
        var config = readJson(configFile, pathIn("svs-config.json")) || {}
        var scores = config.scores || {}
        var entry = scores[key]
        if (!entry || !entry.video) {
            fail("No video is attached to this score. Open Plugins > Score Video Sync: Settings.")
            return
        }
        root.videoPath = String(entry.video)
        root.videoStart = Number(entry.videoStart) || 0
        root.scoreStart = Number(entry.scoreStart) || 0
        root.offset = Number(entry.offset) || 0
        root.scoreKey = key
        root.gainDb = Number(entry.gain) || 0
        root.meterOn = config.meter !== false
        root.timecodeOn = config.timecode !== false
        var target = Number(config.target)
        if (isNaN(target) || config.target === undefined || config.target === null || config.target === "") {
            target = -23
        }

        root.startedMs = Date.now()
        root.session = String(root.startedMs) + "-" + String(Math.floor(Math.random() * 1e9))

        // Claim the active slot; an older running instance sees this and stops.
        writeJson(activeFile, pathIn(".svs-active.json"), { session: root.session, started: root.startedMs })

        var first = sample()
        writeState(first.t, false, false, "")

        var startAt = Math.max(0, root.videoStart + (first.t - root.scoreStart) + root.offset)
        var args = [
            "--force-window=yes",
            "--keep-open=yes",
            "--pause=yes",
            "--resume-playback=no",
            "--save-position-on-quit=no",
            "--osd-level=1",
            "--title=Score Video Sync - ${filename}",
            "--start=" + startAt.toFixed(3),
            "--script=" + pathIn("score-video-sync.lua"),
            "--script-opts-append=svs-state=" + pathIn(".svs-state.json"),
            "--script-opts-append=svs-status=" + pathIn(".svs-mpv.json"),
            "--script-opts-append=svs-session=" + root.session,
            "--script-opts-append=svs-started=" + String(root.startedMs),
            "--script-opts-append=svs-gain=" + root.gainDb.toFixed(2),
            "--script-opts-append=svs-meter=" + (root.meterOn ? "yes" : "no"),
            "--script-opts-append=svs-timecode=" + (root.timecodeOn ? "yes" : "no"),
            "--script-opts-append=svs-target=" + target.toFixed(1)
        ]
        if (config.onTop !== false) {
            args.push("--ontop=yes")
        }
        args.push("--")
        args.push(root.videoPath)

        var mpv = resolveMpv(config)
        writeStatus("starting", "mpv: " + mpv)
        root.launchedAt = Date.now()
        root.running = true
        mpvProcess.startWithArgs(mpv, args)
        tickTimer.start()
        watchTimer.start()
    }

    function tick() {
        if (!root.running || root.closing) {
            return
        }
        var s = sample()
        // Heartbeat while idle, faster updates while playing.
        tickTimer.interval = s.playing ? 100 : 200
        root.lastPlaying = s.playing
        writeState(s.t, s.playing, false, "")
    }

    function watch() {
        if (!root.running || root.closing) {
            return
        }
        var active = readJson(activeFile, pathIn(".svs-active.json"))
        if (active && active.session !== root.session) {
            finish("another sync session started", false)
            return
        }
        if (!curScore) {
            finish("score closed", true)
            return
        }

        var now = Date.now()
        var status = readJson(mpvStatusFile, pathIn(".svs-mpv.json"))
        if (status && status.session === root.session) {
            if (status.state === "closed") {
                finish("video window closed", true)
                return
            }
            rememberAudioSettings(status)
            if (status.heartbeat !== root.mpvHeartbeat) {
                root.mpvHeartbeat = status.heartbeat
                root.mpvHeartbeatAt = now
                if (!root.mpvSeen) {
                    root.mpvSeen = true
                    writeStatus("running", "mpv " + (status.mpv || ""))
                }
            } else if (root.mpvSeen && now - root.mpvHeartbeatAt > 5000) {
                finish("mpv stopped responding", true)
                return
            }
        } else if (!root.mpvSeen && now - root.launchedAt > 10000) {
            writeState(0, false, true, "mpv did not start")
            fail("mpv did not start. Install mpv or set its path in Score Video Sync: Settings.")
        }
    }

    // Gain, meter and timecode changed in the video window (Up/Down, L, T) are saved so the
    // next session starts the same way. Re-reads the config to keep other edits.
    function rememberAudioSettings(status) {
        var gain = Number(status.gain)
        var gainChanged = !isNaN(gain) && Math.abs(gain - root.gainDb) > 0.001
        var meterChanged = typeof status.meter === "boolean" && status.meter !== root.meterOn
        var timecodeChanged = typeof status.timecode === "boolean" && status.timecode !== root.timecodeOn
        if (!gainChanged && !meterChanged && !timecodeChanged) {
            return
        }
        var config = readJson(configFile, pathIn("svs-config.json")) || {}
        if (!config.scores) {
            config.scores = {}
        }
        if (gainChanged) {
            root.gainDb = gain
            if (config.scores[root.scoreKey]) {
                config.scores[root.scoreKey].gain = Math.round(gain * 100) / 100
            }
        }
        if (meterChanged) {
            root.meterOn = status.meter
            config.meter = status.meter
        }
        if (timecodeChanged) {
            root.timecodeOn = status.timecode
            config.timecode = status.timecode
        }
        configFile.source = pathIn("svs-config.json")
        configFile.write(JSON.stringify(config, null, 2) + "\n")
    }

    function finish(reason, ownsSlot) {
        if (root.closing) {
            return
        }
        root.closing = true
        tickTimer.stop()
        watchTimer.stop()
        writeState(Math.max(0, root.previousPlayTime), false, true, reason)
        if (ownsSlot) {
            writeJson(activeFile, pathIn(".svs-active.json"), { session: "", started: 0 })
        }
        writeStatus("stopped", reason)
        quit()
    }

    onRun: start()

    Component.onDestruction: {
        if (root.running && !root.closing) {
            root.closing = true
            writeState(Math.max(0, root.previousPlayTime), false, true, "MuseScore closed the plugin")
        }
    }
}
