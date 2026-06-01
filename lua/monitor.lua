#!/usr/bin/env luajit
-- PrismTUI — system monitor (LuaJIT; FFI read() + stty + ANSI). See ../SPEC.md.
-- Needs LuaJIT (uses the `ffi` and `bit` libraries for non-blocking stdin).
local ffi = require("ffi")
ffi.cdef [[ long read(int fd, void *buf, unsigned long count); ]]

local W, HIST, BAR = 30, 14, 10
local R, CYAN = "\27[0m", "\27[36m"
local SPARK = { " ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" } -- 1-indexed

local function read_cpu()
    local f = io.open("/proc/stat"); local line = f:read("*l"); f:close()
    local v = {}
    for n in line:gmatch("%d+") do v[#v + 1] = tonumber(n) end
    local idle = v[4] + (v[5] or 0) -- values[3]=idle, values[4]=iowait
    local total = 0; for _, x in ipairs(v) do total = total + x end
    return total, idle
end

local function read_mem()
    local mt, avail, mfree = 0, 0, 0
    for line in io.lines("/proc/meminfo") do
        local k, val = line:match("^(%w+):%s+(%d+)")
        if k == "MemTotal" then mt = tonumber(val)
        elseif k == "MemAvailable" then avail = tonumber(val)
        elseif k == "MemFree" then mfree = tonumber(val) end
    end
    if avail == 0 then avail = mfree end
    return (mt - avail) / 1048576, mt / 1048576
end

local function color(p)
    if p < 50 then return "\27[32m" elseif p < 80 then return "\27[33m" else return "\27[31m" end
end

local function pad(s, cells)
    if cells < W then return s .. string.rep(" ", W - cells) else return s end
end

local function draw(hist, pct, paused)
    local used, total = read_mem()
    local mempct = total > 0 and used / total * 100 or 0
    local out = "\27[H"

    local title = "─ PrismTUI · monitor " -- 21 cells
    out = out .. CYAN .. "┌" .. title .. string.rep("─", W - 21) .. "┐" .. R .. "\n"

    local pct_txt = string.format("%3d%%", math.floor(pct + 0.5))
    local cpu = "CPU  " .. color(pct)
    for _, v in ipairs(hist) do
        local i = math.floor(v / 100 * 8 + 0.5); if i > 8 then i = 8 end
        cpu = cpu .. SPARK[i + 1]
    end
    cpu = cpu .. R .. "  " .. color(pct) .. pct_txt .. R
    out = out .. CYAN .. "│" .. R .. pad(cpu, 5 + HIST + 2 + #pct_txt) .. CYAN .. "│" .. R .. "\n"

    local fill = math.floor(mempct / 100 * BAR + 0.5)
    local mem = "MEM  " .. color(mempct)
    for i = 0, BAR - 1 do mem = mem .. (i < fill and "█" or "░") end
    local mem_txt = string.format("%.1f/%.1f GB", used, total)
    mem = mem .. R .. "  " .. mem_txt
    out = out .. CYAN .. "│" .. R .. pad(mem, 5 + BAR + 2 + #mem_txt) .. CYAN .. "│" .. R .. "\n"

    local clk = os.date("%H:%M:%S")
    local tl = "time " .. clk .. (paused and "  \27[33m[PAUSED]" .. R or "")
    out = out .. CYAN .. "│" .. R .. pad(tl, 5 + 8 + (paused and 10 or 0)) .. CYAN .. "│" .. R .. "\n"

    out = out .. CYAN .. "│" .. R .. pad("[q]uit  [p]ause", 15) .. CYAN .. "│" .. R .. "\n"
    out = out .. CYAN .. "└" .. string.rep("─", W) .. "┘" .. R
    io.write(out); io.flush()
end

local STTY_OLD = io.popen("stty -g"):read("*l")
os.execute("stty -echo -icanon min 0 time 2")
io.write("\27[?25l\27[2J")

local function cleanup()
    io.write("\27[?25h\27[2J\27[H"); io.flush()
    os.execute("stty '" .. STTY_OLD .. "'")
end

local paused, last_sec, pct = false, -1, 0
local hist = {}; for i = 1, HIST do hist[i] = 0 end
local pt, pi = read_cpu()
local buf = ffi.new("char[16]")

while true do
    local n = ffi.C.read(0, buf, 16)
    for i = 0, (n > 0 and n - 1 or -1) do
        local c = bit.bor(tonumber(buf[i]), 0x20)
        if c == string.byte("q") then cleanup(); os.exit(0) end
        if c == string.byte("p") then paused = not paused end
    end
    local sec = tonumber(os.date("%S"))
    if sec ~= last_sec then
        last_sec = sec
        if not paused then
            local ct, ci = read_cpu()
            local dt, di = ct - pt, ci - pi
            pt, pi = ct, ci
            if dt > 0 then pct = 100 * (dt - di) / dt end
            table.remove(hist, 1); hist[#hist + 1] = pct
        end
    end
    draw(hist, pct, paused)
end
