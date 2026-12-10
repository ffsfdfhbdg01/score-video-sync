// Score Video Sync: settings dialog. Attaches a video to the current score,
// sets how score time maps to video time, and configures mpv.
//
// Score Video Sync
// Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
// SPDX-License-Identifier: GPL-3.0-or-later
// Licensed under the GNU GPL v3 or later with an author-attribution term
// (GPL section 7(b)); see the files LICENSE and NOTICE.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MuseScore 3.0
import MuseScore.Playback
import FileIO 3.0

MuseScore {
    id: root

    title: "Score Video Sync: Settings"
    description: "Attach a video to this score and set how score time maps to video time."
    version: "1.1.1"
    categoryCode: "playback"
    pluginType: "dialog"
    requiresScore: true
    width: 640
    height: 640

    property string pluginDir: ""
    property string scoreKey: ""
    property var config: ({})
    property string message: ""

    PlaybackToolBarModel { id: playback }
    FileIO { id: configFile }
    FileIO { id: statusFile }
    FileIO { id: mpvPathFile }
    QProcess { id: probeProcess }

    FileDialog {
        id: videoDialog
        title: "Choose the video for this score"
        type: FileDialog.Load
        onAccepted: videoField.text = String(filePath)
    }

    // --- helpers shared in spirit with ScoreVideoSync.qml (keep in sync) ---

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
        var file = localPath(Qt.resolvedUrl("ScoreVideoSyncSettings.qml"))
        var cut = Math.max(file.lastIndexOf("/"), file.lastIndexOf("\\"))
        return cut >= 0 ? file.slice(0, cut) : file
    }

    function pathIn(name) { return root.pluginDir + "/" + name }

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

    // Accepts "75.5", "1:15.5" or "0:01:15.5".
    function parseTime(text) {
        var s = String(text).trim().replace(",", ".")
        if (!s.length) {
            return 0
        }
        var negative = s.charAt(0) === "-"
        if (negative) {
            s = s.substring(1)
        }
        var parts = s.split(":")
        var total = 0
        for (var i = 0; i < parts.length; ++i) {
            var n = Number(parts[i])
            if (isNaN(n)) {
                return NaN
            }
            total = total * 60 + n
        }
        return negative ? -total : total
    }

    function formatTime(value) {
        var v = Number(value) || 0
        var sign = v < 0 ? "-" : ""
        v = Math.abs(v)
        var m = Math.floor(v / 60)
        var sec = v - m * 60
        var secText = sec.toFixed(3)
        if (sec < 10) {
            secText = "0" + secText
        }
        return sign + m + ":" + secText
    }

    // ------------------------------------------------------------- state

    function load() {
        root.pluginDir = findPluginDir()
        root.scoreKey = readScoreKey()
        root.config = readJson(configFile, pathIn("svs-config.json")) || {}
        if (!root.config.scores) {
            root.config.scores = {}
        }
        var entry = root.config.scores[root.scoreKey] || {}
        videoField.text = entry.video || ""
        scoreStartField.text = formatTime(entry.scoreStart || 0)
        videoStartField.text = formatTime(entry.videoStart || 0)
        offsetField.text = String(Number(entry.offset || 0) * 1000)
        mpvField.text = root.config.mpvPath || ""
        gainField.text = String(Number(entry.gain || 0))
        meterBox.checked = root.config.meter !== false
        targetField.text = String(root.config.target === undefined ? -23 : root.config.target)
        onTopBox.checked = root.config.onTop !== false
        timecodeBox.checked = root.config.timecode !== false

        mpvPathFile.source = pathIn("mpv-path.txt")
        mpvField.placeholderText = mpvPathFile.exists()
            ? String(mpvPathFile.read()).trim() + "  (found by installer)"
            : "automatic (mpv on PATH or a standard location)"

        var status = readJson(statusFile, pathIn("svs-status.json"))
        statusLabel.text = status
            ? "Last run: " + status.state + (status.detail ? " - " + status.detail : "")
            : "Last run: never"

        if (!root.scoreKey.length) {
            root.message = "Save the score first: settings are stored per score file."
        }
    }

    function save() {
        if (!root.scoreKey.length) {
            root.message = "Save the score first: settings are stored per score file."
            return false
        }
        var scoreStart = parseTime(scoreStartField.text)
        var videoStart = parseTime(videoStartField.text)
        var offsetMs = Number(String(offsetField.text).trim().replace(",", ".") || "0")
        if (isNaN(scoreStart) || isNaN(videoStart) || isNaN(offsetMs)) {
            root.message = "Times must look like 75.5 or 1:15.5, offset in milliseconds."
            return false
        }
        var gain = Number(String(gainField.text).trim().replace(",", ".") || "0")
        var target = Number(String(targetField.text).trim().replace(",", ".") || "-23")
        if (isNaN(gain) || gain < -40 || gain > 20) {
            root.message = "Audio gain must be a number of dB between -40 and +20."
            return false
        }
        if (isNaN(target) || target > 0 || target < -60) {
            root.message = "Loudness target must be in LUFS, e.g. -23 or -14."
            return false
        }
        var video = String(videoField.text).trim()
        if (video.indexOf("file:") === 0) {
            video = localPath(video)
        }
        root.config.version = 1
        root.config.mpvPath = String(mpvField.text).trim()
        root.config.onTop = onTopBox.checked
        root.config.timecode = timecodeBox.checked
        root.config.meter = meterBox.checked
        root.config.target = target
        root.config.scores[root.scoreKey] = {
            video: video,
            scoreStart: scoreStart,
            videoStart: videoStart,
            offset: offsetMs / 1000,
            gain: gain
        }
        configFile.source = pathIn("svs-config.json")
        if (!configFile.write(JSON.stringify(root.config, null, 2) + "\n")) {
            root.message = "Could not write " + pathIn("svs-config.json")
            return false
        }
        root.message = "Saved. Run Plugins > Score Video Sync to start."
        return true
    }

    function testMpv() {
        var exe = String(mpvField.text).trim()
        if (!exe.length) {
            mpvPathFile.source = pathIn("mpv-path.txt")
            exe = mpvPathFile.exists() ? String(mpvPathFile.read()).trim() : "mpv"
        }
        try {
            probeProcess.startWithArgs(exe, ["--version"])
            probeProcess.waitForFinished(5000)
            var out = String(probeProcess.readAllStandardOutput()).split("\n")[0]
            root.message = out.length ? "OK: " + out : "mpv did not answer: check the path (" + exe + ")."
        } catch (e) {
            root.message = "Could not run " + exe + ": " + e
        }
    }

    onRun: load()

    // ---------------------------------------------------------------- UI

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        Label {
            text: "Video for this score"
            font.bold: true
        }
        Label {
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            text: root.scoreKey.length ? root.scoreKey : "(unsaved score)"
            opacity: 0.7
        }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: videoField
                Layout.fillWidth: true
                placeholderText: "path to the video file"
                selectByMouse: true
            }
            Button {
                text: "Browse..."
                onClicked: videoDialog.open()
            }
        }

        Label {
            text: "Timing"
            font.bold: true
            Layout.topMargin: 6
        }
        GridLayout {
            columns: 3
            columnSpacing: 10
            rowSpacing: 6
            Layout.fillWidth: true

            Label { text: "Score time" }
            TextField {
                id: scoreStartField
                Layout.preferredWidth: 140
                selectByMouse: true
            }
            Button {
                text: "Use playback position"
                onClicked: {
                    playback.load()
                    scoreStartField.text = root.formatTime(root.seconds(playback.playTime))
                }
            }

            Label { text: "matches video time" }
            TextField {
                id: videoStartField
                Layout.preferredWidth: 140
                selectByMouse: true
            }
            Label {
                text: "e.g. 1:04.200"
                opacity: 0.6
            }

            Label { text: "Fine offset (ms)" }
            TextField {
                id: offsetField
                Layout.preferredWidth: 140
                selectByMouse: true
            }
            Label {
                text: "+ moves the picture ahead of the music"
                opacity: 0.6
            }
        }

        Label {
            text: "Video audio"
            font.bold: true
            Layout.topMargin: 6
        }
        GridLayout {
            columns: 3
            columnSpacing: 10
            rowSpacing: 6
            Layout.fillWidth: true

            Label { text: "Gain (dB)" }
            TextField {
                id: gainField
                Layout.preferredWidth: 140
                selectByMouse: true
            }
            Label {
                text: "-40 to +20; live: Up/Down in the video window"
                opacity: 0.6
            }

            Label { text: "Loudness target (LUFS)" }
            TextField {
                id: targetField
                Layout.preferredWidth: 140
                selectByMouse: true
            }
            Label {
                text: "-23 EBU R128, -24 ATSC, -14 streaming"
                opacity: 0.6
            }
        }
        CheckBox {
            id: meterBox
            text: "Show the loudness meter (LUFS / true peak) in the video window"
        }

        Label {
            text: "mpv"
            font.bold: true
            Layout.topMargin: 6
        }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: mpvField
                Layout.fillWidth: true
                selectByMouse: true
            }
            Button {
                text: "Test"
                onClicked: root.testMpv()
            }
        }
        CheckBox {
            id: onTopBox
            text: "Keep the video window on top"
        }
        CheckBox {
            id: timecodeBox
            text: "Show the timecode (HH:MM:SS:FF) at the top of the video"
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.55
            font.pixelSize: 11
            text: "Score Video Sync " + root.version + " by Samuel Szulik (github.com/ffsfdfhbdg01). "
                + "Free software under the GNU GPL v3 or later, with no warranty; see LICENSE and NOTICE."
        }
        Label {
            id: statusLabel
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.message
            color: "#1a73e8"
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button {
                text: "Save"
                onClicked: root.save()
            }
            Button {
                text: "Save and close"
                onClicked: {
                    if (root.save()) {
                        quit()
                    }
                }
            }
            Button {
                text: "Close"
                onClicked: quit()
            }
        }
    }
}
