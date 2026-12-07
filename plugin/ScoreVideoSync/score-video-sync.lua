-- Score Video Sync: mpv side.
--
-- The MuseScore plugin writes the score playback state to a small JSON file
-- (option `svs-state`) several times per second. This script polls that file,
-- maps score time to video time and keeps the player in step: it seeks on
-- jumps and nudges the playback speed to absorb small drift. It reports its
-- own status back to the plugin through a second file (option `svs-status`).
--
-- SPDX-License-Identifier: MIT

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
}
options.read_options(opts, "svs")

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

local function seek(target)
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
                    mp.osd_message("Score Video Sync: connected to MuseScore", 2)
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

if opts.state == "" or opts.session == "" then
    mp.msg.warn("svs-state / svs-session not set; Score Video Sync is inactive")
    return
end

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
