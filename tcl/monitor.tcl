#!/usr/bin/env tclsh
# PrismTUI — system monitor (Tcl, event-loop driven + ANSI). See ../SPEC.md.
set W 30; set HIST 14; set BAR 10
set R "\033\[0m"; set CYAN "\033\[36m"
set SPARK [list " " "▁" "▂" "▃" "▄" "▅" "▆" "▇" "█"]

proc read_cpu {} {
    set f [open /proc/stat r]; set line [gets $f]; close $f
    set v [lrange [regexp -all -inline {\S+} $line] 1 end]
    set idle [expr {[lindex $v 3] + [lindex $v 4]}]
    set total 0; foreach x $v {incr total $x}
    return [list $total $idle]
}

proc read_mem {} {
    set f [open /proc/meminfo r]; set data [read $f]; close $f
    array set m {}
    foreach line [split $data "\n"] {
        set p [regexp -all -inline {\S+} $line]
        if {[llength $p] >= 2} { set m([string trimright [lindex $p 0] :]) [lindex $p 1] }
    }
    set total [expr {[info exists m(MemTotal)] ? $m(MemTotal) : 0}]
    if {[info exists m(MemAvailable)]} {
        set avail $m(MemAvailable)
    } elseif {[info exists m(MemFree)]} {
        set avail $m(MemFree)
    } else { set avail 0 }
    return [list [expr {double($total - $avail) / 1048576.0}] [expr {double($total) / 1048576.0}]]
}

proc color {p} {
    if {$p < 50} { return "\033\[32m" } elseif {$p < 80} { return "\033\[33m" } else { return "\033\[31m" }
}

proc pad {s cells} {
    global W
    if {$cells < $W} { return "$s[string repeat { } [expr {$W - $cells}]]" }
    return $s
}

proc draw {} {
    global W HIST BAR R CYAN SPARK hist pct paused
    lassign [read_mem] used total
    set mempct [expr {$total > 0 ? $used / $total * 100 : 0}]
    set out "\033\[H"

    set title "─ PrismTUI · monitor "
    append out $CYAN "┌" $title [string repeat "─" [expr {$W - [string length $title]}]] "┐" $R "\n"

    set pct_txt [format "%3d%%" [expr {int($pct + 0.5)}]]
    set cpu "CPU  [color $pct]"
    foreach v $hist {
        set i [expr {int($v / 100.0 * 8 + 0.5)}]; if {$i > 8} {set i 8}
        append cpu [lindex $SPARK $i]
    }
    append cpu $R "  " [color $pct] $pct_txt $R
    append out $CYAN "│" $R [pad $cpu [expr {5 + $HIST + 2 + [string length $pct_txt]}]] $CYAN "│" $R "\n"

    set fill [expr {int($mempct / 100.0 * $BAR + 0.5)}]
    set mem "MEM  [color $mempct]"
    for {set i 0} {$i < $BAR} {incr i} { append mem [expr {$i < $fill ? "█" : "░"}] }
    set mem_txt [format "%.1f/%.1f GB" $used $total]
    append mem $R "  " $mem_txt
    append out $CYAN "│" $R [pad $mem [expr {5 + $BAR + 2 + [string length $mem_txt]}]] $CYAN "│" $R "\n"

    set clk [clock format [clock seconds] -format "%H:%M:%S"]
    if {$paused} {
        append out $CYAN "│" $R [pad "time $clk  \033\[33m\[PAUSED\]$R" 23] $CYAN "│" $R "\n"
    } else {
        append out $CYAN "│" $R [pad "time $clk" 13] $CYAN "│" $R "\n"
    }

    append out $CYAN "│" $R [pad "\[q\]uit  \[p\]ause" 15] $CYAN "│" $R "\n"
    append out $CYAN "└" [string repeat "─" $W] "┘" $R
    puts -nonewline $out; flush stdout
}

proc cleanup {} {
    global STTY_OLD
    puts -nonewline "\033\[?25h\033\[2J\033\[H"; flush stdout
    catch {exec stty $STTY_OLD < /dev/tty}
    exit 0
}

proc onkey {} {
    global paused
    set data [read stdin 16]
    foreach c [split $data ""] {
        set lc [string tolower $c]
        if {$lc eq "q"} cleanup
        if {$lc eq "p"} { set paused [expr {!$paused}] }
    }
}

proc tick {} {
    global last_sec paused prev pct hist HIST
    set sec [clock format [clock seconds] -format "%S"]
    if {$sec ne $last_sec} {
        set last_sec $sec
        if {!$paused} {
            set cur [read_cpu]
            set dt [expr {[lindex $cur 0] - [lindex $prev 0]}]
            set di [expr {[lindex $cur 1] - [lindex $prev 1]}]
            set prev $cur
            if {$dt > 0} { set pct [expr {100.0 * ($dt - $di) / $dt}] }
            set hist [lrange [concat $hist [list $pct]] end-[expr {$HIST - 1}] end]
        }
    }
    draw
    after 200 tick
}

set STTY_OLD [exec stty -g < /dev/tty]
exec stty -echo -icanon min 0 time 0 < /dev/tty
fconfigure stdin -blocking 0 -translation binary
puts -nonewline "\033\[?25l\033\[2J"; flush stdout

set paused 0; set last_sec -1; set pct 0.0
set hist {}; for {set i 0} {$i < $HIST} {incr i} { lappend hist 0 }
set prev [read_cpu]

fileevent stdin readable onkey
tick
vwait forever
