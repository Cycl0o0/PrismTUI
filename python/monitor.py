#!/usr/bin/env python3
"""PrismTUI — system monitor (Python / curses-free, raw ANSI). See ../SPEC.md."""
import os
import sys
import time
import subprocess

W, HIST, BAR = 30, 14, 10
SPARK = " ▁▂▃▄▅▆▇█"
R = "\033[0m"
CYAN = "\033[36m"


def read_cpu():
    with open("/proc/stat") as f:
        vals = [int(x) for x in f.readline().split()[1:]]
    idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
    total = sum(vals)
    return total, idle


def read_mem():
    info = {}
    with open("/proc/meminfo") as f:
        for line in f:
            k, _, rest = line.partition(":")
            info[k] = int(rest.split()[0])  # kB
    total = info["MemTotal"]
    avail = info.get("MemAvailable", info["MemFree"])
    used = total - avail
    return used / 1048576.0, total / 1048576.0  # GiB


def color(pct):
    return "\033[32m" if pct < 50 else "\033[33m" if pct < 80 else "\033[31m"


def spark(hist):
    return "".join(SPARK[min(8, round(v / 100 * 8))] for v in hist)


def pad(s, cells):
    return s + " " * max(0, W - cells)


def draw(hist, pct, paused, tm):
    used, total = read_mem()
    mempct = used / total * 100 if total > 0 else 0

    title = "─ PrismTUI · monitor "
    top = "┌" + title + "─" * (W - len(title)) + "┐"
    bottom = "└" + "─" * W + "┘"

    pct_txt = "%3d%%" % round(pct)
    cpu = pad("CPU  " + color(pct) + spark(hist) + R + "  " + color(pct) + pct_txt + R,
              5 + HIST + 2 + len(pct_txt))

    fill = round(mempct / 100 * BAR)
    bar = "█" * fill + "░" * (BAR - fill)
    mem_txt = "%.1f/%.1f GB" % (used, total)
    mem = pad("MEM  " + color(mempct) + bar + R + "  " + mem_txt, 5 + BAR + 2 + len(mem_txt))

    clock = time.strftime("%H:%M:%S", tm)
    tline = pad("time " + clock + ("  \033[33m[PAUSED]" + R if paused else ""),
                5 + 8 + (10 if paused else 0))

    foot = pad("[q]uit  [p]ause", 15)

    rows = [CYAN + top + R]
    for c in (cpu, mem, tline, foot):
        rows.append(CYAN + "│" + R + c + CYAN + "│" + R)
    rows.append(CYAN + bottom + R)
    sys.stdout.write("\033[H" + "\n".join(rows))
    sys.stdout.flush()


def main():
    old = subprocess.run(["stty", "-g"], capture_output=True, text=True).stdout.strip()
    subprocess.run(["stty", "-echo", "-icanon", "min", "0", "time", "2"])
    sys.stdout.write("\033[?25l\033[2J")
    sys.stdout.flush()
    paused, last_sec, pct = False, -1, 0.0
    hist = [0.0] * HIST
    prev = read_cpu()
    try:
        while True:
            for b in os.read(0, 16):
                c = chr(b).lower()
                if c == "q":
                    return
                if c == "p":
                    paused = not paused
            tm = time.localtime()
            if tm.tm_sec != last_sec:
                last_sec = tm.tm_sec
                if not paused:
                    cur = read_cpu()
                    dt, di = cur[0] - prev[0], cur[1] - prev[1]
                    prev = cur
                    pct = 100.0 * (dt - di) / dt if dt > 0 else 0.0
                    hist.append(pct)
                    hist.pop(0)
            draw(hist, pct, paused, tm)
    finally:
        sys.stdout.write("\033[?25h\033[2J\033[H")
        sys.stdout.flush()
        subprocess.run(["stty", old])


if __name__ == "__main__":
    main()
