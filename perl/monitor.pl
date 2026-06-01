#!/usr/bin/env perl
# PrismTUI — system monitor (Perl, raw ANSI via stty). See ../SPEC.md.
use strict;
use warnings;
use utf8;
use IO::Select;
use POSIX qw(strftime);
binmode(STDOUT, ":encoding(UTF-8)");

use constant { W => 30, HIST => 14, BAR => 10 };
my $R    = "\033[0m";
my $CYAN = "\033[36m";
my @SPARK = (" ", "\x{2581}", "\x{2582}", "\x{2583}", "\x{2584}", "\x{2585}", "\x{2586}", "\x{2587}", "\x{2588}");

sub read_cpu {
    open(my $f, "<", "/proc/stat") or return (0, 0);
    my $line = <$f>; close $f;
    my @v = split /\s+/, $line;
    shift @v;  # "cpu"
    my $idle = $v[3] + (@v > 4 ? $v[4] : 0);
    my $total = 0; $total += $_ for @v;
    return ($total, $idle);
}

sub read_mem {
    open(my $f, "<", "/proc/meminfo") or return (0, 0);
    my (%m);
    while (<$f>) {
        my ($k, $v) = /^(\w+):\s+(\d+)/ or next;
        $m{$k} = $v;
    }
    close $f;
    my $total = $m{MemTotal} // 0;
    my $avail = $m{MemAvailable} // $m{MemFree} // 0;
    return (($total - $avail) / 1048576.0, $total / 1048576.0);
}

sub color { my $p = shift; $p < 50 ? "\033[32m" : $p < 80 ? "\033[33m" : "\033[31m" }
sub pad   { my ($s, $cells) = @_; $cells < W ? $s . (" " x (W - $cells)) : $s }

sub draw {
    my ($hist, $pct, $paused) = @_;
    my ($used, $total) = read_mem();
    my $mempct = $total > 0 ? $used / $total * 100 : 0;
    my $out = "\033[H";

    my $title = "\x{2500} PrismTUI \x{b7} monitor ";  # 21 cells
    $out .= $CYAN . "\x{250C}" . $title . ("\x{2500}" x (W - 21)) . "\x{2510}" . $R . "\n";

    my $pct_txt = sprintf("%3d%%", int($pct + 0.5));
    my $cpu = "CPU  " . color($pct);
    for my $v (@$hist) {
        my $i = int($v / 100 * 8 + 0.5); $i = 8 if $i > 8;
        $cpu .= $SPARK[$i];
    }
    $cpu .= $R . "  " . color($pct) . $pct_txt . $R;
    $out .= $CYAN . "\x{2502}" . $R . pad($cpu, 5 + HIST + 2 + length($pct_txt)) . $CYAN . "\x{2502}" . $R . "\n";

    my $fill = int($mempct / 100 * BAR + 0.5);
    my $mem = "MEM  " . color($mempct);
    $mem .= ($_ < $fill ? "\x{2588}" : "\x{2591}") for 0 .. BAR - 1;
    my $mem_txt = sprintf("%.1f/%.1f GB", $used, $total);
    $mem .= $R . "  " . $mem_txt;
    $out .= $CYAN . "\x{2502}" . $R . pad($mem, 5 + BAR + 2 + length($mem_txt)) . $CYAN . "\x{2502}" . $R . "\n";

    my $clk = strftime("%H:%M:%S", localtime);
    my $tl = "time " . $clk . ($paused ? "  \033[33m[PAUSED]" . $R : "");
    $out .= $CYAN . "\x{2502}" . $R . pad($tl, 5 + 8 + ($paused ? 10 : 0)) . $CYAN . "\x{2502}" . $R . "\n";

    $out .= $CYAN . "\x{2502}" . $R . pad("[q]uit  [p]ause", 15) . $CYAN . "\x{2502}" . $R . "\n";
    $out .= $CYAN . "\x{2514}" . ("\x{2500}" x W) . "\x{2518}" . $R;
    print $out;
}

my $old = `stty -g`;
chomp $old;
system("stty", "-echo", "-icanon", "min", "0", "time", "2");
$SIG{INT} = $SIG{TERM} = sub { cleanup(); exit 0; };
sub cleanup { print "\033[?25h\033[2J\033[H"; system("stty", $old); }

print "\033[?25l\033[2J";
my $sel = IO::Select->new(\*STDIN);
my $paused = 0;
my $last_sec = -1;
my $pct = 0;
my @hist = (0) x HIST;
my ($pt, $pi) = read_cpu();

while (1) {
    if ($sel->can_read(0.2)) {
        my $buf = "";
        sysread(STDIN, $buf, 16);
        for my $b (unpack("C*", $buf)) {
            my $c = $b | 0x20;
            if ($c == ord("q")) { cleanup(); exit 0; }
            $paused = !$paused if $c == ord("p");
        }
    }
    my @lt = localtime;
    my $sec = $lt[0];
    if ($sec != $last_sec) {
        $last_sec = $sec;
        unless ($paused) {
            my ($ct, $ci) = read_cpu();
            my ($dt, $di) = ($ct - $pt, $ci - $pi);
            ($pt, $pi) = ($ct, $ci);
            $pct = 100.0 * ($dt - $di) / $dt if $dt > 0;
            shift @hist;
            push @hist, $pct;
        }
    }
    draw(\@hist, $pct, $paused);
}
