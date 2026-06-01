<?php
// PrismTUI — system monitor (PHP CLI, /proc + ANSI). See ../SPEC.md.
setlocale(LC_NUMERIC, "C");
const W = 30, HIST = 14, BAR = 10;
const R = "\033[0m", CYAN = "\033[36m";
const SPARK = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];

function read_cpu(): array {
    $line = explode("\n", file_get_contents("/proc/stat"))[0];
    $v = array_map('intval', preg_split('/\s+/', trim($line)));
    array_shift($v); // "cpu"
    $idle = $v[3] + ($v[4] ?? 0);
    return [array_sum($v), $idle];
}

function read_mem(): array {
    $m = [];
    foreach (file("/proc/meminfo") as $line) {
        $p = preg_split('/\s+/', trim($line));
        if (count($p) >= 2) $m[rtrim($p[0], ":")] = (float)$p[1];
    }
    $total = $m["MemTotal"] ?? 0;
    $avail = $m["MemAvailable"] ?? ($m["MemFree"] ?? 0);
    return [($total - $avail) / 1048576.0, $total / 1048576.0];
}

function color(float $p): string {
    return $p < 50 ? "\033[32m" : ($p < 80 ? "\033[33m" : "\033[31m");
}

function pad(string $s, int $cells): string {
    return $cells < W ? $s . str_repeat(" ", W - $cells) : $s;
}

// PHP defaults to UTC when no tz is configured; read the local offset once
// (like the Rust version) and format the clock against it via gmdate().
$GLOBALS['TZ_OFFSET'] = (function (): int {
    $z = trim(shell_exec("date +%z") ?: "+0000");  // e.g. "+0200"
    $sign = $z[0] === '-' ? -1 : 1;
    return $sign * ((int)substr($z, 1, 2) * 3600 + (int)substr($z, 3, 2) * 60);
})();

function draw(array $hist, float $pct, bool $paused): void {
    [$used, $total] = read_mem();
    $mempct = $total > 0 ? $used / $total * 100 : 0;
    $out = "\033[H";

    $title = "─ PrismTUI · monitor "; // 21 cells
    $out .= CYAN . "┌" . $title . str_repeat("─", W - 21) . "┐" . R . "\n";

    $pct_txt = sprintf("%3d%%", (int)($pct + 0.5));
    $cpu = "CPU  " . color($pct);
    foreach ($hist as $v) {
        $i = (int)($v / 100 * 8 + 0.5);
        $cpu .= SPARK[$i > 8 ? 8 : $i];
    }
    $cpu .= R . "  " . color($pct) . $pct_txt . R;
    $out .= CYAN . "│" . R . pad($cpu, 5 + HIST + 2 + strlen($pct_txt)) . CYAN . "│" . R . "\n";

    $fill = (int)($mempct / 100 * BAR + 0.5);
    $mem = "MEM  " . color($mempct);
    for ($i = 0; $i < BAR; $i++) $mem .= $i < $fill ? "█" : "░";
    $mem_txt = sprintf("%.1f/%.1f GB", $used, $total);
    $mem .= R . "  " . $mem_txt;
    $out .= CYAN . "│" . R . pad($mem, 5 + BAR + 2 + strlen($mem_txt)) . CYAN . "│" . R . "\n";

    $clk = gmdate("H:i:s", time() + $GLOBALS['TZ_OFFSET']);
    $tl = "time " . $clk . ($paused ? "  \033[33m[PAUSED]" . R : "");
    $out .= CYAN . "│" . R . pad($tl, 5 + 8 + ($paused ? 10 : 0)) . CYAN . "│" . R . "\n";

    $out .= CYAN . "│" . R . pad("[q]uit  [p]ause", 15) . CYAN . "│" . R . "\n";
    $out .= CYAN . "└" . str_repeat("─", W) . "┘" . R;
    fwrite(STDOUT, $out);
}

$old = trim(shell_exec("stty -g"));
shell_exec("stty -echo -icanon min 0 time 0");
stream_set_blocking(STDIN, false);
fwrite(STDOUT, "\033[?25l\033[2J");
register_shutdown_function(function () use ($old) {
    fwrite(STDOUT, "\033[?25h\033[2J\033[H");
    shell_exec("stty " . $old);
});
if (function_exists('pcntl_async_signals')) {
    pcntl_async_signals(true);
    pcntl_signal(SIGINT, fn() => exit(0));
    pcntl_signal(SIGTERM, fn() => exit(0));
}

$paused = false;
$last = -1;
$pct = 0.0;
$hist = array_fill(0, HIST, 0.0);
[$pt, $pi] = read_cpu();

while (true) {
    $data = fread(STDIN, 16);
    if ($data !== false && $data !== "") {
        for ($i = 0, $n = strlen($data); $i < $n; $i++) {
            $c = ord($data[$i]) | 0x20;
            if ($c === ord('q')) exit(0);
            if ($c === ord('p')) $paused = !$paused;
        }
    }
    $sec = (int)date("s");
    if ($sec !== $last) {
        $last = $sec;
        if (!$paused) {
            [$ct, $ci] = read_cpu();
            $dt = $ct - $pt;
            $di = $ci - $pi;
            $pt = $ct;
            $pi = $ci;
            if ($dt > 0) $pct = 100.0 * ($dt - $di) / $dt;
            array_shift($hist);
            $hist[] = $pct;
        }
    }
    draw($hist, $pct, $paused);
    usleep(50000);
}
