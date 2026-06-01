#!/usr/bin/env ruby
# PrismTUI — system monitor (Ruby, io/console + ANSI). See ../SPEC.md.
require "io/console"

W, HIST, BAR = 30, 14, 10
R, CYAN = "\e[0m", "\e[36m"
SPARK = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

def read_cpu
  v = File.read("/proc/stat").lines.first.split[1..].map(&:to_i)
  idle = v[3] + (v[4] || 0)
  [v.sum, idle]
end

def read_mem
  m = {}
  File.foreach("/proc/meminfo") do |line|
    p = line.split
    m[p[0].chomp(":")] = p[1].to_f if p.size >= 2
  end
  total = m["MemTotal"] || 0
  avail = m["MemAvailable"] || m["MemFree"]
  [(total - avail) / 1_048_576.0, total / 1_048_576.0]
end

def color(pct) = pct < 50 ? "\e[32m" : pct < 80 ? "\e[33m" : "\e[31m"

def pad(s, cells) = cells < W ? s + " " * (W - cells) : s

def draw(hist, pct, paused)
  used, total = read_mem
  mempct = total > 0 ? used / total * 100 : 0
  out = +"\e[H"

  title = "─ PrismTUI · monitor "
  out << CYAN << "┌" << title << "─" * (W - title.length) << "┐" << R << "\n"

  pct_txt = format("%3d%%", pct.round)
  cpu = +"CPU  " << color(pct)
  hist.each { |v| cpu << SPARK[[8, (v / 100.0 * 8).round].min] }
  cpu << R << "  " << color(pct) << pct_txt << R
  out << CYAN << "│" << R << pad(cpu, 5 + HIST + 2 + pct_txt.length) << CYAN << "│" << R << "\n"

  fill = (mempct / 100 * BAR).round
  mem = +"MEM  " << color(mempct)
  BAR.times { |i| mem << (i < fill ? "█" : "░") }
  mem_txt = format("%.1f/%.1f GB", used, total)
  mem << R << "  " << mem_txt
  out << CYAN << "│" << R << pad(mem, 5 + BAR + 2 + mem_txt.length) << CYAN << "│" << R << "\n"

  clk = Time.now.strftime("%H:%M:%S")
  tl = "time " + clk + (paused ? "  \e[33m[PAUSED]#{R}" : "")
  out << CYAN << "│" << R << pad(tl, 5 + 8 + (paused ? 10 : 0)) << CYAN << "│" << R << "\n"

  out << CYAN << "│" << R << pad("[q]uit  [p]ause", 15) << CYAN << "│" << R << "\n"
  out << CYAN << "└" << "─" * W << "┘" << R
  $stdout.write(out)
  $stdout.flush
end

STDIN.raw!
STDIN.echo = false
print "\e[?25l\e[2J"
paused = false
last_sec = -1
pct = 0.0
hist = Array.new(HIST, 0.0)
pt, pi = read_cpu

begin
  loop do
    if IO.select([STDIN], nil, nil, 0.2)
      data = STDIN.read_nonblock(16) rescue ""
      data.each_byte do |b|
        c = b | 0x20
        exit if c == "q".ord
        paused = !paused if c == "p".ord
      end
    end
    sec = Time.now.sec
    if sec != last_sec
      last_sec = sec
      unless paused
        ct, ci = read_cpu
        dt, di = ct - pt, ci - pi
        pt, pi = ct, ci
        pct = 100.0 * (dt - di) / dt if dt > 0
        hist.shift
        hist.push(pct)
      end
    end
    draw(hist, pct, paused)
  end
ensure
  print "\e[?25h\e[2J\e[H"
  $stdout.flush
  STDIN.cooked!
  STDIN.echo = true
end
