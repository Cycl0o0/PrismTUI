// PrismTUI — system monitor (Go, raw ANSI via stty). See ../SPEC.md.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const (
	W    = 30
	HIST = 14
	BAR  = 10
	R    = "\033[0m"
	CYAN = "\033[36m"
)

var spark = []rune(" ▁▂▃▄▅▆▇█")

func readCPU() (total, idle int64) {
	b, _ := os.ReadFile("/proc/stat")
	f := strings.Fields(strings.SplitN(string(b), "\n", 2)[0])[1:]
	v := make([]int64, len(f))
	for i, s := range f {
		v[i], _ = strconv.ParseInt(s, 10, 64)
	}
	idle = v[3]
	if len(v) > 4 {
		idle += v[4]
	}
	for _, x := range v {
		total += x
	}
	return
}

func readMem() (used, total float64) {
	b, _ := os.ReadFile("/proc/meminfo")
	m := map[string]float64{}
	for _, line := range strings.Split(string(b), "\n") {
		p := strings.Fields(line)
		if len(p) >= 2 {
			m[strings.TrimSuffix(p[0], ":")], _ = strconv.ParseFloat(p[1], 64)
		}
	}
	tot := m["MemTotal"]
	avail, ok := m["MemAvailable"]
	if !ok {
		avail = m["MemFree"]
	}
	return (tot - avail) / 1048576.0, tot / 1048576.0
}

func color(pct float64) string {
	switch {
	case pct < 50:
		return "\033[32m"
	case pct < 80:
		return "\033[33m"
	default:
		return "\033[31m"
	}
}

func sparkline(h []float64) string {
	var b strings.Builder
	for _, v := range h {
		i := int(v/100*8 + 0.5)
		if i > 8 {
			i = 8
		}
		b.WriteRune(spark[i])
	}
	return b.String()
}

func pad(s string, cells int) string {
	if cells < W {
		return s + strings.Repeat(" ", W-cells)
	}
	return s
}

func draw(hist []float64, pct float64, paused bool, tm time.Time) {
	used, total := readMem()
	mempct := 0.0
	if total > 0 {
		mempct = used / total * 100
	}
	title := "─ PrismTUI · monitor "
	top := "┌" + title + strings.Repeat("─", W-len([]rune(title))) + "┐"
	bottom := "└" + strings.Repeat("─", W) + "┘"

	pctTxt := fmt.Sprintf("%3d%%", int(pct+0.5))
	cpu := pad("CPU  "+color(pct)+sparkline(hist)+R+"  "+color(pct)+pctTxt+R, 5+HIST+2+len(pctTxt))

	fill := int(mempct/100*BAR + 0.5)
	bar := strings.Repeat("█", fill) + strings.Repeat("░", BAR-fill)
	memTxt := fmt.Sprintf("%.1f/%.1f GB", used, total)
	mem := pad("MEM  "+color(mempct)+bar+R+"  "+memTxt, 5+BAR+2+len(memTxt))

	pausedTxt := ""
	pc := 0
	if paused {
		pausedTxt = "  \033[33m[PAUSED]" + R
		pc = 10
	}
	tline := pad("time "+tm.Format("15:04:05")+pausedTxt, 5+8+pc)
	foot := pad("[q]uit  [p]ause", 15)

	out := CYAN + top + R + "\n"
	for _, c := range []string{cpu, mem, tline, foot} {
		out += CYAN + "│" + R + c + CYAN + "│" + R + "\n"
	}
	out += CYAN + bottom + R
	fmt.Print("\033[H" + out)
}

func main() {
	// stty must act on our real stdin (the tty), not exec's default /dev/null.
	sttyGet := exec.Command("stty", "-g")
	sttyGet.Stdin = os.Stdin
	old, _ := sttyGet.Output()
	sttySet := exec.Command("stty", "-echo", "-icanon", "min", "0", "time", "2")
	sttySet.Stdin = os.Stdin
	sttySet.Run()
	defer func() {
		fmt.Print("\033[?25h\033[2J\033[H")
		restore := exec.Command("stty", strings.TrimSpace(string(old)))
		restore.Stdin = os.Stdin
		restore.Run()
	}()
	fmt.Print("\033[?25l\033[2J")

	paused, lastSec, pct := false, -1, 0.0
	hist := make([]float64, HIST)
	pt, pi := readCPU()
	buf := make([]byte, 16)
	for {
		n, _ := syscall.Read(0, buf)
		if n < 0 {
			n = 0
		}
		for _, b := range buf[:n] {
			switch b | 0x20 {
			case 'q':
				return
			case 'p':
				paused = !paused
			}
		}
		tm := time.Now()
		if tm.Second() != lastSec {
			lastSec = tm.Second()
			if !paused {
				ct, ci := readCPU()
				dt, di := ct-pt, ci-pi
				pt, pi = ct, ci
				if dt > 0 {
					pct = 100.0 * float64(dt-di) / float64(dt)
				}
				hist = append(hist[1:], pct)
			}
		}
		draw(hist, pct, paused, tm)
	}
}
