#!/usr/bin/env bash
# PrismTUI — system monitor (Bash, /proc + ANSI). See ../SPEC.md.
set -u

W=30; HIST=14; BAR=10
R=$'\033[0m'; CYAN=$'\033[36m'
SPARK=(" " "▁" "▂" "▃" "▄" "▅" "▆" "▇" "█")

read_cpu() {  # sets CPU_TOTAL CPU_IDLE
  local a i total=0
  read -ra a < /proc/stat
  CPU_IDLE=$(( a[4] + a[5] ))            # idle + iowait
  for ((i = 1; i < ${#a[@]}; i++)); do total=$(( total + a[i] )); done
  CPU_TOTAL=$total
}

read_mem() {  # sets USED_KB TOTAL_KB
  local k v rest avail mt=0 ma=0 mf=0
  while read -r k v rest; do
    case $k in
      MemTotal:)     mt=$v ;;
      MemAvailable:) ma=$v ;;
      MemFree:)      mf=$v ;;
    esac
  done < /proc/meminfo
  avail=$ma; (( avail == 0 )) && avail=$mf
  USED_KB=$(( mt - avail )); TOTAL_KB=$mt
}

color() { (( $1 < 50 )) && printf '\033[32m' || { (( $1 < 80 )) && printf '\033[33m' || printf '\033[31m'; }; }
spaces() { (( $1 > 0 )) && printf '%*s' "$1" ''; }      # $1 trailing spaces (clamped)
pad()    { local n=$(( W - $1 )); (( n > 0 )) && spaces "$n"; }

draw() {  # $1=pct $2=paused ; uses HISTV[] array
  local pct=$1 paused=$2 i out title clk
  read_mem
  local mempct=0; (( TOTAL_KB > 0 )) && mempct=$(( USED_KB * 100 / TOTAL_KB ))
  local ut=$(( (USED_KB * 10 + 524288) / 1048576 )) tt=$(( (TOTAL_KB * 10 + 524288) / 1048576 ))

  out=$'\033[H'
  title="─ PrismTUI · monitor "                          # 21 cells
  out+="${CYAN}┌${title}"; for ((i=21;i<W;i++)); do out+="─"; done; out+="┐${R}"$'\n'

  # cpu line
  local pct_txt; printf -v pct_txt '%3d%%' "$pct"
  out+="${CYAN}│${R}CPU  $(color "$pct")"
  for ((i=0;i<HIST;i++)); do local idx=$(( (HISTV[i]*8+50)/100 )); (( idx>8 )) && idx=8; out+="${SPARK[idx]}"; done
  out+="${R}  $(color "$pct")${pct_txt}${R}$(pad $((5+HIST+2+${#pct_txt})) )${CYAN}│${R}"$'\n'

  # mem line
  local fill=$(( (mempct*BAR+50)/100 ))
  out+="${CYAN}│${R}MEM  $(color "$mempct")"
  for ((i=0;i<BAR;i++)); do (( i<fill )) && out+="█" || out+="░"; done
  local mem_txt; printf -v mem_txt '%d.%d/%d.%d GB' $((ut/10)) $((ut%10)) $((tt/10)) $((tt%10))
  out+="${R}  ${mem_txt}$(pad $((5+BAR+2+${#mem_txt})) )${CYAN}│${R}"$'\n'

  # time line
  printf -v clk '%(%H:%M:%S)T' -1
  if (( paused )); then
    out+="${CYAN}│${R}time ${clk}  "$'\033[33m'"[PAUSED]${R}$(pad 23)${CYAN}│${R}"$'\n'
  else
    out+="${CYAN}│${R}time ${clk}$(pad 13)${CYAN}│${R}"$'\n'
  fi

  out+="${CYAN}│${R}[q]uit  [p]ause$(pad 15)${CYAN}│${R}"$'\n'
  out+="${CYAN}└"; for ((i=0;i<W;i++)); do out+="─"; done; out+="┘${R}"
  printf '%s' "$out"
}

cleanup() { printf '\033[?25h\033[2J\033[H'; stty "$STTY_OLD" 2>/dev/null; exit 0; }

STTY_OLD=$(stty -g)
stty -echo -icanon min 0 time 0
trap cleanup INT TERM
printf '\033[?25l\033[2J'

paused=0; last_sec=""; pct=0
declare -a HISTV; for ((i=0;i<HIST;i++)); do HISTV[i]=0; done
read_cpu; PT=$CPU_TOTAL; PI=$CPU_IDLE

while true; do
  if IFS= read -rsn1 -t 0.2 key; then
    case ${key,,} in
      q) cleanup ;;
      p) paused=$(( ! paused )) ;;
    esac
  fi
  printf -v sec '%(%S)T' -1
  if [[ $sec != "$last_sec" ]]; then
    last_sec=$sec
    if (( ! paused )); then
      read_cpu
      dt=$(( CPU_TOTAL - PT )); di=$(( CPU_IDLE - PI ))
      PT=$CPU_TOTAL; PI=$CPU_IDLE
      (( dt > 0 )) && pct=$(( 100*(dt-di)/dt ))
      HISTV=("${HISTV[@]:1}" "$pct")
    fi
  fi
  draw "$pct" "$paused"
done
