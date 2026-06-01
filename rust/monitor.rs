// PrismTUI — system monitor (Rust, std only, raw ANSI via stty). See ../SPEC.md.
use std::fs;
use std::io::{Read, Write};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

const W: usize = 30;
const HIST: usize = 14;
const BAR: usize = 10;
const R: &str = "\x1b[0m";
const CYAN: &str = "\x1b[36m";
const SPARK: [&str; 9] = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];

fn read_cpu() -> (i64, i64) {
    let s = fs::read_to_string("/proc/stat").unwrap_or_default();
    let v: Vec<i64> = s.lines().next().unwrap_or("")
        .split_whitespace().skip(1)
        .filter_map(|x| x.parse().ok()).collect();
    let idle = v[3] + v.get(4).copied().unwrap_or(0);
    (v.iter().sum(), idle)
}

fn read_mem() -> (f64, f64) {
    let s = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let mut total = 0.0;
    let mut avail = 0.0;
    let mut free = 0.0;
    for line in s.lines() {
        let mut it = line.split_whitespace();
        let key = it.next().unwrap_or("");
        let val: f64 = it.next().and_then(|x| x.parse().ok()).unwrap_or(0.0);
        match key {
            "MemTotal:" => total = val,
            "MemAvailable:" => avail = val,
            "MemFree:" => free = val,
            _ => {}
        }
    }
    if avail == 0.0 { avail = free; }
    ((total - avail) / 1048576.0, total / 1048576.0)
}

fn color(pct: f64) -> &'static str {
    if pct < 50.0 { "\x1b[32m" } else if pct < 80.0 { "\x1b[33m" } else { "\x1b[31m" }
}

fn sparkline(h: &[f64]) -> String {
    h.iter().map(|&v| SPARK[((v / 100.0 * 8.0).round() as usize).min(8)]).collect()
}

fn pad(s: String, cells: usize) -> String {
    if cells < W { s + &" ".repeat(W - cells) } else { s }
}

// std has no timezone db; read the local UTC offset once via `date +%z`.
fn tz_offset() -> i64 {
    let out = Command::new("date").arg("+%z").output().map(|o| o.stdout).unwrap_or_default();
    let s = String::from_utf8_lossy(&out);
    let s = s.trim();
    if s.len() < 5 { return 0; }
    let sign = if s.starts_with('-') { -1 } else { 1 };
    let h: i64 = s[1..3].parse().unwrap_or(0);
    let m: i64 = s[3..5].parse().unwrap_or(0);
    sign * (h * 3600 + m * 60)
}

fn now_hms(offset: i64) -> (u64, u64, u64) {
    let secs = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() as i64 + offset;
    let day = secs.rem_euclid(86400) as u64;
    (day / 3600, (day % 3600) / 60, day % 60)
}

fn draw(hist: &[f64], pct: f64, paused: bool, h: u64, m: u64, s: u64) {
    let (used, total) = read_mem();
    let mempct = if total > 0.0 { used / total * 100.0 } else { 0.0 };

    let title = "─ PrismTUI · monitor ";
    let top = format!("┌{}{}┐", title, "─".repeat(W - title.chars().count()));
    let bottom = format!("└{}┘", "─".repeat(W));

    let pct_txt = format!("{:3}%", pct.round() as i64);
    let cpu = pad(format!("CPU  {}{}{}  {}{}{}", color(pct), sparkline(hist), R, color(pct), pct_txt, R),
                  5 + HIST + 2 + pct_txt.chars().count());

    let fill = (mempct / 100.0 * BAR as f64).round() as usize;
    let bar = "█".repeat(fill) + &"░".repeat(BAR - fill);
    let mem_txt = format!("{:.1}/{:.1} GB", used, total);
    let mem = pad(format!("MEM  {}{}{}  {}", color(mempct), bar, R, mem_txt),
                  5 + BAR + 2 + mem_txt.chars().count());

    let (ptxt, pc) = if paused { ("  \x1b[33m[PAUSED]\x1b[0m", 10) } else { ("", 0) };
    let tline = pad(format!("time {:02}:{:02}:{:02}{}", h, m, s, ptxt), 5 + 8 + pc);
    let foot = pad("[q]uit  [p]ause".to_string(), 15);

    let mut out = format!("\x1b[H{}{}{}\n", CYAN, top, R);
    for c in [cpu, mem, tline, foot] {
        out += &format!("{}│{}{}{}│{}\n", CYAN, R, c, CYAN, R);
    }
    out += &format!("{}{}{}", CYAN, bottom, R);
    print!("{}", out);
    std::io::stdout().flush().ok();
}

fn main() {
    let old = String::from_utf8(Command::new("stty").arg("-g").output().unwrap().stdout)
        .unwrap().trim().to_string();
    Command::new("stty").args(["-echo", "-icanon", "min", "0", "time", "2"]).status().ok();
    print!("\x1b[?25l\x1b[2J");
    std::io::stdout().flush().ok();

    let offset = tz_offset();
    let mut paused = false;
    let mut last_sec = u64::MAX;
    let mut pct = 0.0;
    let mut hist = vec![0.0f64; HIST];
    let (mut pt, mut pi) = read_cpu();
    let mut buf = [0u8; 16];
    let mut stdin = std::io::stdin();

    let cleanup = |old: &str| {
        print!("\x1b[?25h\x1b[2J\x1b[H");
        std::io::stdout().flush().ok();
        Command::new("stty").arg(old).status().ok();
    };

    loop {
        let n = stdin.read(&mut buf).unwrap_or(0);
        for &b in &buf[..n] {
            match b | 0x20 {
                b'q' => { cleanup(&old); return; }
                b'p' => paused = !paused,
                _ => {}
            }
        }
        let (h, m, s) = now_hms(offset);
        if s != last_sec {
            last_sec = s;
            if !paused {
                let (ct, ci) = read_cpu();
                let (dt, di) = (ct - pt, ci - pi);
                pt = ct; pi = ci;
                if dt > 0 { pct = 100.0 * (dt - di) as f64 / dt as f64; }
                hist.remove(0);
                hist.push(pct);
            }
        }
        draw(&hist, pct, paused, h, m, s);
    }
}
