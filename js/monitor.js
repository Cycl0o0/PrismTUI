#!/usr/bin/env node
// PrismTUI — system monitor (Node.js, native raw mode + ANSI). See ../SPEC.md.
"use strict";
const fs = require("fs");

const W = 30, HIST = 14, BAR = 10;
const R = "\x1b[0m", CYAN = "\x1b[36m";
const SPARK = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];

function readCpu() {
  const f = fs.readFileSync("/proc/stat", "utf8").split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
  const idle = f[3] + (f.length > 4 ? f[4] : 0);
  const total = f.reduce((a, b) => a + b, 0);
  return [total, idle];
}

function readMem() {
  const m = {};
  for (const line of fs.readFileSync("/proc/meminfo", "utf8").split("\n")) {
    const p = line.split(/\s+/);
    if (p.length >= 2) m[p[0].replace(":", "")] = Number(p[1]);
  }
  const total = m.MemTotal || 0;
  const avail = m.MemAvailable != null ? m.MemAvailable : m.MemFree;
  return [(total - avail) / 1048576, total / 1048576];
}

const color = (pct) => (pct < 50 ? "\x1b[32m" : pct < 80 ? "\x1b[33m" : "\x1b[31m");
const pad = (s, cells) => (cells < W ? s + " ".repeat(W - cells) : s);
const pad2 = (n) => String(n).padStart(2, "0");
const pad3 = (n) => String(n).padStart(3, " ");

function draw(hist, pct, paused) {
  const [used, total] = readMem();
  const mempct = total > 0 ? (used / total) * 100 : 0;
  let out = "\x1b[H";

  const title = "─ PrismTUI · monitor ";
  out += CYAN + "┌" + title + "─".repeat(W - [...title].length) + "┐" + R + "\n";

  const pctTxt = pad3(Math.round(pct)) + "%";
  let cpu = "CPU  " + color(pct);
  for (const v of hist) cpu += SPARK[Math.min(8, Math.round((v / 100) * 8))];
  cpu += R + "  " + color(pct) + pctTxt + R;
  out += CYAN + "│" + R + pad(cpu, 5 + HIST + 2 + pctTxt.length) + CYAN + "│" + R + "\n";

  const fill = Math.round((mempct / 100) * BAR);
  let mem = "MEM  " + color(mempct);
  for (let i = 0; i < BAR; i++) mem += i < fill ? "█" : "░";
  const memTxt = `${used.toFixed(1)}/${total.toFixed(1)} GB`;
  mem += R + "  " + memTxt;
  out += CYAN + "│" + R + pad(mem, 5 + BAR + 2 + memTxt.length) + CYAN + "│" + R + "\n";

  const d = new Date();
  const clk = `${pad2(d.getHours())}:${pad2(d.getMinutes())}:${pad2(d.getSeconds())}`;
  const tl = "time " + clk + (paused ? "  \x1b[33m[PAUSED]" + R : "");
  out += CYAN + "│" + R + pad(tl, 5 + 8 + (paused ? 10 : 0)) + CYAN + "│" + R + "\n";

  out += CYAN + "│" + R + pad("[q]uit  [p]ause", 15) + CYAN + "│" + R + "\n";
  out += CYAN + "└" + "─".repeat(W) + "┘" + R;
  process.stdout.write(out);
}

let paused = false, lastSec = -1, pct = 0;
const hist = new Array(HIST).fill(0);
let [pt, pi] = readCpu();

function cleanup() {
  process.stdout.write("\x1b[?25h\x1b[2J\x1b[H");
  if (process.stdin.isTTY) process.stdin.setRawMode(false);
  process.exit(0);
}

if (process.stdin.isTTY) process.stdin.setRawMode(true);
process.stdin.resume();
process.stdin.on("data", (buf) => {
  for (const b of buf) {
    const c = b | 0x20;
    if (c === 0x71) cleanup();        // q
    if (c === 0x70) paused = !paused; // p
  }
});
process.on("SIGINT", cleanup);
process.on("SIGTERM", cleanup);

process.stdout.write("\x1b[?25l\x1b[2J");
setInterval(() => {
  const sec = new Date().getSeconds();
  if (sec !== lastSec) {
    lastSec = sec;
    if (!paused) {
      const [ct, ci] = readCpu();
      const dt = ct - pt, di = ci - pi;
      pt = ct; pi = ci;
      if (dt > 0) pct = (100 * (dt - di)) / dt;
      hist.shift();
      hist.push(pct);
    }
  }
  draw(hist, pct, paused);
}, 100);
