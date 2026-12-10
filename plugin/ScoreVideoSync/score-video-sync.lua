-- Score Video Sync: mpv side.
--
-- The MuseScore plugin writes the score playback state to a small JSON file
-- (option `svs-state`) several times per second. This script polls that file,
-- maps score time to video time and keeps the player in step: it seeks on
-- jumps and nudges the playback speed to absorb small drift. It reports its
-- own status back to the plugin through a second file (option `svs-status`).
--
-- Score Video Sync
-- Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Licensed under the GNU GPL v3 or later with an author-attribution term
-- (GPL section 7(b)); see the files LICENSE and NOTICE.

local mp = require "mp"
local utils = require "mp.utils"
local options = require "mp.options"

local opts = {
    state = "",            -- path of the state file written by the plugin
    status = "",           -- path of the status file this script writes
    session = "",          -- id of the plugin session that launched this player
    started = 0,           -- start time (ms) of that session
    timeout = 4.0,         -- quit when the plugin has been silent this long (s)
    poll = 0.04,           -- how often to read the state file (s)
    seek_threshold = 0.30, -- drift above this is corrected with a seek (s)
    rate_threshold = 0.04, -- drift above this is corrected with speed (s)
    max_rate = 0.05,       -- largest speed correction (+/- 5 %)
    seek_cooldown = 0.35,  -- ignore drift this long after a seek (s)
    gain = 0.0,            -- video audio gain (dB)
    meter = true,          -- show the loudness meter
    target = -23.0,        -- loudness target (LUFS) the meter is coloured against
    timecode = true,       -- show the video timecode at the top of the picture
}
options.read_options(opts, "svs")

local GAIN_MIN, GAIN_MAX = -40.0, 20.0
local gain_db = math.max(GAIN_MIN, math.min(GAIN_MAX, tonumber(opts.gain) or 0))
local meter_on = opts.meter == true
local timecode_on = opts.timecode == true
local last_tc = nil -- timecode text currently on screen (nil when hidden)
local target_lufs = tonumber(opts.target) or -23.0
local has_audio = false
local loudness = {}

local started_ms = tonumber(opts.started) or 0

local last_seq = nil
local last_change = mp.get_time()
local arrival = mp.get_time()
local score_time = 0
local playing = false
local mapping = { video_start = 0, score_start = 0, offset = 0 }
local paused_target = nil
local seek_until = 0
local closing = false
local announced = false
local heartbeat = 0
local current_speed = 1.0

local function write_status(state, message)
    if opts.status == "" then
        return
    end
    heartbeat = heartbeat + 1
    local payload = utils.format_json({
        session = opts.session,
        state = state,
        message = message or "",
        heartbeat = heartbeat,
        position = mp.get_property_number("time-pos", -1),
        mpv = mp.get_property("mpv-version", ""),
        gain = gain_db,
        meter = meter_on,
        timecode = timecode_on,
        timecodeText = last_tc,
        audio = has_audio,
        loudness = loudness,
    })
    local file = io.open(opts.status, "w")
    if file then
        file:write(payload, "\n")
        file:close()
    end
end

local function read_state()
    local file = io.open(opts.state, "r")
    if not file then
        return nil
    end
    local text = file:read("*a")
    file:close()
    if not text or text == "" then
        return nil
    end
    -- A half-written file simply fails to parse; the next poll gets a whole one.
    local data = utils.parse_json(text)
    if type(data) ~= "table" then
        return nil
    end
    return data
end

local function shutdown(reason)
    if closing then
        return
    end
    closing = true
    mp.msg.info("stopping: " .. reason)
    mp.osd_message("Score Video Sync: " .. reason, 3)
    write_status("closed", reason)
    mp.add_timeout(1.5, function() mp.command("quit") end)
end

local function set_speed(speed)
    if math.abs(speed - current_speed) > 0.0005 then
        mp.set_property_number("speed", speed)
        current_speed = speed
    end
end

local sync_gain_filter -- defined with the audio code below

local function seek(target)
    sync_gain_filter()
    mp.commandv("seek", string.format("%.6f", target), "absolute+exact")
    seek_until = mp.get_time() + opts.seek_cooldown
end

local function target_seconds(now)
    local t = score_time
    if playing then
        t = t + (now - arrival)
    end
    return mapping.video_start + (t - mapping.score_start) + mapping.offset
end

local function follow(now)
    local position = mp.get_property_number("time-pos")
    if position == nil then
        return -- the file is still loading
    end

    local target = target_seconds(now)
    local active = playing
    -- Before the video starts or after it ends, hold the first or last frame.
    if target < 0 then
        target = 0
        active = false
    end
    local duration = mp.get_property_number("duration")
    if duration and duration > 0 and target > duration then
        target = duration
        active = false
    end

    if active then
        paused_target = nil
        if mp.get_property_bool("pause") then
            set_speed(1.0)
            seek(target)
            mp.set_property_bool("pause", false)
            return
        end
        if now < seek_until then
            return
        end
        local drift = target - position
        if math.abs(drift) >= opts.seek_threshold then
            set_speed(1.0)
            seek(target)
        elseif math.abs(drift) >= opts.rate_threshold then
            local correction = math.max(-opts.max_rate, math.min(opts.max_rate, drift * 0.5))
            set_speed(1.0 + correction)
        else
            set_speed(1.0)
        end
    else
        if not mp.get_property_bool("pause") then
            mp.set_property_bool("pause", true)
        end
        set_speed(1.0)
        if paused_target == nil or math.abs(target - paused_target) > 0.001 then
            seek(target)
            paused_target = target
        end
    end
end

local function tick()
    if closing then
        return
    end
    local now = mp.get_time()
    local state = read_state()

    if state then
        if state.session == opts.session then
            if state.closed then
                shutdown(state.reason or "MuseScore ended the session")
                return
            end
            if state.seq ~= last_seq then
                last_seq = state.seq
                last_change = now
                arrival = now
                score_time = tonumber(state.t) or 0
                playing = state.playing == true
                mapping.video_start = tonumber(state.videoStart) or 0
                mapping.score_start = tonumber(state.scoreStart) or 0
                mapping.offset = tonumber(state.offset) or 0
                if not announced then
                    announced = true
                    mp.osd_message("Score Video Sync: connected to MuseScore\n"
                        .. "Up/Down: audio gain 1 dB (Shift: 0.1 dB)   G: 0 dB   L: loudness meter   R: reset meter   T: timecode", 5)
                end
            end
        elseif (tonumber(state.started) or 0) > started_ms then
            shutdown("a newer sync session took over")
            return
        end
    end

    if now - last_change > opts.timeout then
        shutdown("lost contact with MuseScore")
        return
    end
    if last_seq ~= nil then
        follow(now)
    end
end

-- ------------------------------------------------------------------ audio
--
-- Two labelled lavfi filters at the end of the audio chain:
--   @svsgain  volume   -- the user's gain, changed live with af-command
--   @svsmeter ebur128  -- EBU R128 loudness of what you hear (after gain)

local function linear(db)
    return 10 ^ (db / 20)
end

local function to_db(value)
    local v = tonumber(value)
    if not v or v <= 0 then
        return nil
    end
    return 20 * math.log10(v)
end

-- mpv rebuilds every lavfi graph from its definition after a seek, which
-- drops values changed live with af-command. The gain filter's definition is
-- therefore kept up to date (rewritten right before our own seeks, when the
-- audio is reset anyway) and the live value is re-applied after every seek.
local gain_in_filter = nil

local function gain_filter_spec()
    return string.format("@svsgain:lavfi=[volume=%.6f]", linear(gain_db))
end

function sync_gain_filter()
    if has_audio and gain_in_filter ~= gain_db then
        mp.commandv("af", "add", gain_filter_spec()) -- same label: replaced in place
        gain_in_filter = gain_db
    end
end

local function apply_gain()
    if has_audio then
        mp.commandv("af-command", "svsgain", "volume", string.format("%.6f", linear(gain_db)))
    end
end

local function add_meter()
    mp.commandv("af", "add", "@svsmeter:lavfi=[ebur128=metadata=1:peak=true]")
end

local function setup_audio()
    has_audio = mp.get_property_number("current-tracks/audio/id") ~= nil
    if not has_audio then
        return
    end
    mp.commandv("af", "remove", "@svsgain")
    mp.commandv("af", "remove", "@svsmeter")
    mp.commandv("af", "add", gain_filter_spec())
    gain_in_filter = gain_db
    add_meter()
end

local function set_gain(db, quiet)
    gain_db = math.max(GAIN_MIN, math.min(GAIN_MAX, db))
    if math.abs(gain_db) < 0.005 then
        gain_db = 0
    end
    apply_gain()
    if not quiet then
        mp.osd_message(string.format("Video audio gain: %+.1f dB", gain_db), 1.5)
    end
    write_status(closing and "closed" or "running")
end

local function reset_integrated()
    if has_audio then
        mp.commandv("af", "remove", "@svsmeter")
        add_meter()
        loudness = {}
        mp.osd_message("Loudness meter reset", 1.5)
    end
end

-- ------------------------------------------------------------------ meter

local overlay = mp.create_osd_overlay("ass-events")
overlay.res_x, overlay.res_y = 1280, 720

local W, H = 430, 150          -- panel size in overlay pixels (720p canvas)
local X0, Y0 = 1280 - W - 20, 20
local PAD = 14
local FLOOR, CEIL = -50.0, 0.0  -- bar range (LUFS)
local BX = X0 + PAD + 26        -- bar left edge
local BW = W - PAD * 2 - 26 - 70 -- bar width (room for the value on the right)
local BH = 14

local GREEN, AMBER, RED, GREY = "6ED36E", "2EC4F5", "4A4AF5", "9A9A9A" -- ASS colours are BGR

-- Loudness: green up to 1 LU over target, amber up to 3 LU over, red beyond.
local function loudness_colour(v)
    if v == nil then return GREY end
    if v > target_lufs + 3 then return RED end
    if v > target_lufs + 1 then return AMBER end
    return GREEN
end

-- True peak: green below -3 dBTP, amber up to -1 dBTP, red above.
local function peak_colour(v)
    if v == nil then return GREY end
    if v > -1 then return RED end
    if v > -3 then return AMBER end
    return GREEN
end

local function rect(x, y, w, h, bgr, alpha)
    return string.format("{\\an7\\pos(%d,%d)\\bord0\\shad0\\1c&H%s&\\1a&H%s&\\p1}m 0 0 l %d 0 %d %d 0 %d{\\p0}",
        x, y, bgr, alpha or "00", w, w, h, h)
end

-- align: 7 = top-left anchor, 9 = top-right anchor
local function text(x, y, s, size, bgr, align)
    return string.format("{\\an%d\\pos(%d,%d)\\bord0\\shad0\\fs%d\\1c&H%s&}%s",
        align or 7, x, y, size or 20, bgr or "FFFFFF", s)
end

local function x_of(v)
    local f = math.max(0, math.min(1, (v - FLOOR) / (CEIL - FLOOR)))
    return BX + math.floor(BW * f + 0.5)
end

local function bar(y, label, value)
    local out = {
        text(X0 + PAD, y - 4, label, 20, "D0D0D0"),
        rect(BX, y, BW, BH, "303030", "20"),
    }
    if value then
        out[#out + 1] = rect(BX, y, x_of(value) - BX, BH, loudness_colour(value))
    end
    out[#out + 1] = rect(x_of(target_lufs) - 1, y - 3, 3, BH + 6, "FFFFFF")
    out[#out + 1] = text(X0 + W - PAD, y - 4, value and string.format("%.1f", value) or "--", 20,
        loudness_colour(value), 9)
    return table.concat(out, "\n")
end

local function scale(y)
    local out = {}
    for v = FLOOR, CEIL, 10 do
        out[#out + 1] = rect(x_of(v), y, 1, 4, "A0A0A0")
        out[#out + 1] = text(x_of(v), y + 4, string.format("%d", v), 13, "A0A0A0", 8)
    end
    return table.concat(out, "\n")
end

local function fmt(v)
    return v and string.format("%.1f", v) or "--"
end

local function read_loudness()
    local meta = mp.get_property_native("af-metadata/svsmeter")
    if type(meta) ~= "table" then
        return
    end
    local function num(key)
        local v = tonumber(meta["lavfi.r128." .. key])
        if v == nil or v ~= v or v < -120 then
            return nil -- silence reads as -inf / -70
        end
        return v
    end
    loudness = {
        momentary = num("M"),
        shortterm = num("S"),
        integrated = num("I"),
        lra = tonumber(meta["lavfi.r128.LRA"]),
        truepeak = to_db(meta["lavfi.r128.true_peak"]),
    }
end

local function draw_meter()
    if not meter_on or not has_audio or closing then
        overlay:remove()
        return
    end
    read_loudness()
    local l = loudness
    local tp = l.truepeak
    local row3 = Y0 + 112
    local lines = {
        rect(X0, Y0, W, H, "101010", "30"),
        text(X0 + PAD, Y0 + 8, "Loudness  LUFS", 18, "FFFFFF"),
        text(X0 + W - PAD, Y0 + 8, string.format("target %.0f   gain %+.1f dB", target_lufs, gain_db), 18,
            gain_db == 0 and "D0D0D0" or "8CE0FF", 9),
        bar(Y0 + 40, "M", l.momentary),
        bar(Y0 + 64, "S", l.shortterm),
        scale(Y0 + 82),
        text(X0 + PAD, row3, "I", 20, "D0D0D0"),
        text(X0 + PAD + 22, row3, fmt(l.integrated), 20, loudness_colour(l.integrated)),
        text(X0 + PAD + 110, row3, "LRA", 20, "D0D0D0"),
        text(X0 + PAD + 160, row3, fmt(l.lra), 20),
        text(X0 + PAD + 240, row3, "TP", 20, "D0D0D0"),
        text(X0 + W - PAD, row3, fmt(tp) .. " dBTP", 20, peak_colour(tp), 9),
    }
    overlay.data = table.concat(lines, "\n")
    overlay:update()
end

local function toggle_meter()
    meter_on = not meter_on
    draw_meter()
    write_status(closing and "closed" or "running")
end

-- --------------------------------------------------------------- timecode
--
-- SMPTE-style HH:MM:SS:FF of the video position, top centre of the window.
-- Frames are counted at the video's real rate and labelled at its nominal
-- rate (29.97 -> 30, 23.976 -> 24), i.e. non-drop-frame.

local tc_overlay = mp.create_osd_overlay("ass-events")
tc_overlay.res_x, tc_overlay.res_y = 1280, 720

local function video_fps()
    local fps = mp.get_property_number("container-fps") or mp.get_property_number("estimated-vf-fps")
    if not fps or fps <= 0 or fps > 300 then
        return 25
    end
    return fps
end

local function format_timecode(seconds, fps)
    local nominal = math.floor(fps + 0.5)
    local frames = math.floor(math.max(0, seconds) * fps + 0.5) -- time-pos is the frame's pts
    local ff = frames % nominal
    local total = math.floor(frames / nominal)
    return string.format("%02d:%02d:%02d:%02d", math.floor(total / 3600), math.floor(total / 60) % 60,
        total % 60, ff)
end

local function draw_timecode()
    local pos = mp.get_property_number("time-pos")
    if not timecode_on or closing or pos == nil then
        if last_tc ~= nil then
            tc_overlay:remove()
            last_tc = nil
        end
        return
    end
    local tc = format_timecode(pos, video_fps())
    if tc == last_tc then
        return
    end
    last_tc = tc
    local TW, TH = 236, 40
    local x = math.floor((1280 - TW) / 2)
    tc_overlay.data = table.concat({
        rect(x, 14, TW, TH, "101010", "30"),
        string.format("{\\an8\\pos(640,19)\\bord0\\shad0\\fnmonospace\\b1\\fs31\\1c&HFFFFFF&}%s", tc),
    }, "\n")
    tc_overlay:update()
end

local function toggle_timecode()
    timecode_on = not timecode_on
    last_tc = nil
    draw_timecode()
    mp.osd_message(timecode_on and "Timecode on" or "Timecode off", 1.2)
    write_status(closing and "closed" or "running")
end

if opts.state == "" or opts.session == "" then
    mp.msg.warn("svs-state / svs-session not set; Score Video Sync is inactive")
    return
end

mp.register_event("file-loaded", setup_audio)
mp.register_event("playback-restart", apply_gain) -- after any seek, ours or not
mp.add_periodic_timer(0.1, draw_meter)
-- Redraw the timecode only when the position changes (once per shown frame,
-- or on a seek), not on a timer.
mp.observe_property("time-pos", "number", draw_timecode)

-- Keys in the video window. Up/Down normally seek in mpv; here the score
-- drives the position, so they adjust the video's audio level instead.
mp.add_forced_key_binding("UP", "svs-gain-up", function() set_gain(gain_db + 1) end, { repeatable = true })
mp.add_forced_key_binding("DOWN", "svs-gain-down", function() set_gain(gain_db - 1) end, { repeatable = true })
mp.add_forced_key_binding("Shift+UP", "svs-gain-up-fine", function() set_gain(gain_db + 0.1) end, { repeatable = true })
mp.add_forced_key_binding("Shift+DOWN", "svs-gain-down-fine", function() set_gain(gain_db - 0.1) end, { repeatable = true })
mp.add_forced_key_binding("g", "svs-gain-reset", function() set_gain(0) end)
mp.add_forced_key_binding("l", "svs-meter-toggle", toggle_meter)
mp.add_forced_key_binding("r", "svs-meter-reset", reset_integrated)
mp.add_forced_key_binding("t", "svs-timecode-toggle", toggle_timecode)
-- Script messages let tests (or your own input.conf) drive the same actions.
mp.register_script_message("svs-gain", function(db) set_gain(tonumber(db) or gain_db, true) end)
mp.register_script_message("svs-meter-reset", reset_integrated)
mp.register_script_message("svs-timecode", function(on)
    timecode_on = on == "yes"
    last_tc = nil
    draw_timecode()
    write_status(closing and "closed" or "running")
end)

mp.add_periodic_timer(opts.poll, tick)
mp.add_periodic_timer(0.5, function()
    if not closing then
        write_status("running")
    end
end)
mp.register_event("shutdown", function()
    if not closing then
        closing = true
        write_status("closed", "video window closed")
    end
end)
write_status("starting")
