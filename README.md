# PrismTUI 🌈

The **same** terminal system-monitor, reimplemented in 16 languages — a
playground for comparing how each language handles raw terminal I/O, ANSI
rendering, `/proc` parsing, and a render loop. No TUI frameworks, no external
dependencies: every version uses raw ANSI escapes and `stty`/native raw mode.

```
┌─ PrismTUI · monitor ─────────┐
│ CPU  ▁▂▃▅▇▆▄▂  42%           │
│ MEM  ████████░░  3.1/8.0 GB  │
│ time 14:23:07                │
│ [q]uit  [p]ause              │
└──────────────────────────────┘
```

Live CPU sparkline (history ring), memory bar, a clock, and `q`/`p` keys.
See **[SPEC.md](SPEC.md)** for the shared algorithm and layout every language
follows to the cell.

## Run any implementation

```sh
./run.sh python   # or: go rust c cpp java js ruby bash perl php cs tcl lua hs elixir
```

`q` quits · `p` pauses. (Linux only — reads `/proc/stat` and `/proc/meminfo`.)

## Per-language commands

| Lang   | File                  | Run directly                                       |
|--------|-----------------------|----------------------------------------------------|
| Python | `python/monitor.py`   | `python3 python/monitor.py`                        |
| Go     | `go/monitor.go`       | `go run go/monitor.go`                             |
| Rust   | `rust/monitor.rs`     | `rustc -O rust/monitor.rs -o m && ./m`            |
| C      | `c/monitor.c`         | `cc -O2 c/monitor.c -o m && ./m`                  |
| C++    | `cpp/monitor.cpp`     | `g++ -O2 -std=c++17 cpp/monitor.cpp -o m && ./m`  |
| Java   | `java/Monitor.java`   | `javac java/Monitor.java && java -cp java Monitor`|
| JS     | `js/monitor.js`       | `node js/monitor.js`                              |
| Ruby   | `ruby/monitor.rb`     | `ruby ruby/monitor.rb`                            |
| Bash   | `bash/monitor.sh`     | `bash bash/monitor.sh`                            |
| Perl   | `perl/monitor.pl`     | `perl perl/monitor.pl`                            |
| PHP    | `php/monitor.php`     | `php php/monitor.php`                             |
| C#     | `cs/Monitor.cs`       | `mcs cs/Monitor.cs -out:m.exe && mono m.exe`     |
| Tcl    | `tcl/monitor.tcl`     | `tclsh tcl/monitor.tcl`                           |
| Lua    | `lua/monitor.lua`     | `luajit lua/monitor.lua`                          |
| Haskell| `hs/Monitor.hs`       | `ghc -O2 hs/Monitor.hs -o m && ./m`              |
| Elixir | `elixir/monitor.exs`  | `elixir elixir/monitor.exs`                       |

`make` builds the compiled ones into `bin/`; `make check` syntax-checks all 16.

## How they differ (the interesting part)

| Concern        | Approach taken                                                        |
|----------------|-----------------------------------------------------------------------|
| Raw mode       | `stty` shell-out (Py/Go/Rust/Perl/Bash/PHP/C#/Tcl/Lua/Haskell/Elixir), `termios` (C/C++), native (Node/Ruby), `available()` poll (Java) |
| Input read     | `VTIME` 0.2 s blocking read for most; Node & **Tcl** use the event loop; Java/PHP poll; **Haskell** uses `hReady`; **Lua** & **C#** call libc `read()` directly (FFI / P/Invoke); **Elixir** spawns a reader *process* that blocks and messages the main loop |
| Paradigm       | imperative everywhere except **Tcl** (event-driven: `fileevent` + `after` + `vwait`), **Haskell** (pure functional, state threaded through a recursive `IO` loop), and **Elixir** (BEAM actor model, message-passing) |
| Time zone      | native localtime in most; **Rust** and **PHP** have no/UTC-default tz, so they read the offset once via `date +%z` |
| Unicode/output | padding from **cell counts** not byte length (C/Bash/Perl/PHP/Lua); **Elixir** writes raw to `/dev/stdout` to dodge OTP 28's tty re-encoding |

All 16 are `gem`/crate/module/NuGet/hex-free — they need only a stock
interpreter or compiler. Verified rendering an identical frame on Void Linux:
Python 3.14, Go, Rust 1.95, GCC 14 (C/C++), OpenJDK 21, Node 24, Ruby 3.4,
Bash 5.3, Perl 5, PHP, Mono/C# (`mcs`), Tcl 8.6, LuaJIT, GHC 9.8, Elixir 1.19.

## License

PrismTUI is licensed under the **GNU Affero General Public License v3.0 or
later** (AGPL-3.0-or-later). See [LICENSE](LICENSE) for the full text.

```
Copyright (C) 2026 cycl0o0

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU Affero General Public License as published by the Free
Software Foundation, either version 3 of the License, or (at your option) any
later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU Affero General Public License for more details.
```
