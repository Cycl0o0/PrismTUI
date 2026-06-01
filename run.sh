#!/usr/bin/env bash
# PrismTUI launcher — builds (if needed) and runs the chosen implementation.
#   ./run.sh <lang>   lang ∈ python go rust c cpp java js ruby bash perl php cs tcl lua
set -euo pipefail
cd "$(dirname "$0")"
lang=${1:-}

case "$lang" in
  python) exec python3 python/monitor.py ;;
  go)     exec go run go/monitor.go ;;
  rust)   rustc -O -o /tmp/prismtui-rs rust/monitor.rs && exec /tmp/prismtui-rs ;;
  c)      cc -O2 -o /tmp/prismtui-c c/monitor.c && exec /tmp/prismtui-c ;;
  cpp)    g++ -O2 -std=c++17 -o /tmp/prismtui-cpp cpp/monitor.cpp && exec /tmp/prismtui-cpp ;;
  java)   (cd java && javac Monitor.java) && exec java -cp java Monitor ;;
  js)     exec node js/monitor.js ;;
  ruby)   exec ruby ruby/monitor.rb ;;
  bash)   exec bash bash/monitor.sh ;;
  perl)   exec perl perl/monitor.pl ;;
  php)    exec php php/monitor.php ;;
  cs)     mcs -out:/tmp/prismtui-cs.exe cs/Monitor.cs && exec mono /tmp/prismtui-cs.exe ;;
  tcl)    exec tclsh tcl/monitor.tcl ;;
  lua)    exec luajit lua/monitor.lua ;;
  hs)     ghc -O2 -outputdir /tmp/hsbuild -o /tmp/prismtui-hs hs/Monitor.hs >/dev/null && exec /tmp/prismtui-hs ;;
  elixir) exec elixir elixir/monitor.exs ;;
  *)
    echo "PrismTUI — pick an implementation:" >&2
    echo "  ./run.sh {python|go|rust|c|cpp|java|js|ruby|bash|perl|php|cs|tcl|lua|hs|elixir}" >&2
    exit 2 ;;
esac
