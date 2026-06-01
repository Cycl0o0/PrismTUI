# PrismTUI — Shared Specification

PrismTUI is a tiny live **system monitor** TUI. Every language implements the
*exact same* program, using the *same approach* so the only difference is the
host language — no TUI framework, no external dependencies.

## Common approach (all languages)

1. **Terminal setup:** put the terminal in raw-ish mode so keystrokes arrive
   immediately and are not echoed. Implementations do this via the `stty`
   utility (`stty -echo -icanon min 0 time 2`) or the language's native raw-mode
   API (Node `setRawMode`, Ruby `io/console`). On exit the original terminal
   state is restored and the cursor is shown again.
2. **Rendering:** raw ANSI escape sequences only.
   - `\e[?25l` / `\e[?25h` hide / show cursor
   - `\e[2J` clear screen, `\e[H` cursor home (frame is redrawn from home each
     tick, so there is no flicker and no scrollback spam)
   - colors: `\e[36m` cyan border, `\e[1m` bold, `\e[0m` reset, and a
     value→color rule (see below)
3. **Data source (Linux):**
   - CPU%: first line of `/proc/stat`. `idle = idle + iowait`,
     `total = sum(all fields)`, `busy = total - idle`. Percent is the *ratio of
     deltas* between two samples: `100 * (Δbusy) / (Δtotal)` — interval
     independent.
   - Memory: `/proc/meminfo`. `used = MemTotal - MemAvailable`, reported in GiB.
4. **Loop:** poll stdin with a ~200 ms timeout. On each whole-second boundary,
   take a new sample (unless paused) and push the CPU% onto a fixed-length
   history ring used to draw the sparkline. Redraw every iteration.
5. **Keys:** `q` quits (restoring the terminal), `p` toggles pause. Case
   insensitive.

## Layout (inner content width `W = 30`)

```
┌─ PrismTUI · monitor ─────────┐
│ CPU  ▁▂▃▅▇▆▄▂  42%           │
│ MEM  ████████░░  3.1/8.0 GB  │
│ time 14:23:07                │
│ [q]uit  [p]ause              │
└──────────────────────────────┘
```

Constants shared by every implementation:

| name      | value                              |
|-----------|------------------------------------|
| `W`       | 30 (inner width, in cells)         |
| `HIST`    | 14 (sparkline width / ring length) |
| `BAR`     | 10 (memory bar width)              |
| `SPARK`   | `" ▁▂▃▄▅▆▇█"` (9 levels, idx 0..8)  |

- Sparkline cell for value `v` (0..100): `SPARK[round(v/100*8)]`.
- Memory bar: `fill = round(memPct/100*BAR)` cells of `█`, rest `░`.
- **Color rule** `color(pct)`: `<50 → green (32)`, `<80 → yellow (33)`,
  else `red (31)`. Applied to the CPU sparkline+percent (by current CPU%) and
  to the memory bar (by memory%).
- Percent is formatted `%3d%%`; memory as `%.1f/%.1f GB`.
- When paused, the time line shows a yellow `[PAUSED]` marker.

Padding is computed from **cell counts** (not byte length), because the box and
sparkline glyphs are multi-byte UTF-8.

## Running

See `README.md` for the per-language build/run command, or use `./run.sh <lang>`.
