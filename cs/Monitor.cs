// PrismTUI — system monitor (C# / Mono; libc read/write + stty + ANSI). See ../SPEC.md.
// We bypass System.Console entirely: Mono's Console installs a terminfo driver
// that overrides our raw `stty` mode and intercepts input. Going straight to
// libc read()/write() keeps behaviour identical to the other implementations.
using System;
using System.IO;
using System.Text;
using System.Globalization;
using System.Diagnostics;
using System.Runtime.InteropServices;

class Monitor {
    const int W = 30, HIST = 14, BAR = 10;
    const string R = "\x1b[0m", CYAN = "\x1b[36m";
    static readonly string[] SPARK = { " ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" };
    static string old = "";

    [DllImport("libc", SetLastError = true)] static extern long read(int fd, byte[] buf, ulong count);
    [DllImport("libc", SetLastError = true)] static extern long write(int fd, byte[] buf, ulong count);

    static void Out(string s) { byte[] b = Encoding.UTF8.GetBytes(s); write(1, b, (ulong)b.Length); }

    static long[] ReadCpu() {
        string[] f = File.ReadAllText("/proc/stat").Split('\n')[0]
            .Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
        long[] v = new long[f.Length - 1];
        for (int i = 1; i < f.Length; i++) v[i - 1] = long.Parse(f[i]);
        long idle = v[3] + (v.Length > 4 ? v[4] : 0);
        long total = 0;
        foreach (long x in v) total += x;
        return new long[] { total, idle };
    }

    static double[] ReadMem() {
        double mt = 0, avail = 0, mfree = 0;
        foreach (string line in File.ReadAllLines("/proc/meminfo")) {
            string[] p = line.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            if (p.Length < 2) continue;
            double val = double.Parse(p[1], CultureInfo.InvariantCulture);
            if (p[0] == "MemTotal:") mt = val;
            else if (p[0] == "MemAvailable:") avail = val;
            else if (p[0] == "MemFree:") mfree = val;
        }
        if (avail == 0) avail = mfree;
        return new double[] { (mt - avail) / 1048576.0, mt / 1048576.0 };
    }

    static string Color(double p) => p < 50 ? "\x1b[32m" : p < 80 ? "\x1b[33m" : "\x1b[31m";
    static string Pad(string s, int cells) => cells < W ? s + new string(' ', W - cells) : s;

    static void Stty(string args, bool capture) {
        var psi = new ProcessStartInfo("stty", args) { UseShellExecute = false, RedirectStandardOutput = capture };
        var p = Process.Start(psi);
        if (capture) old = p.StandardOutput.ReadToEnd().Trim();
        p.WaitForExit();
    }

    static void Draw(double[] hist, double pct, bool paused) {
        double[] m = ReadMem();
        double used = m[0], total = m[1];
        double mempct = total > 0 ? used / total * 100 : 0;
        var ci = CultureInfo.InvariantCulture;
        var sb = new StringBuilder("\x1b[H");

        string title = "─ PrismTUI · monitor ";
        sb.Append(CYAN).Append('┌').Append(title)
          .Append(new string('─', W - title.Length)).Append('┐').Append(R).Append('\n');

        string pctTxt = string.Format(ci, "{0,3}%", (int)(pct + 0.5));
        var cpu = new StringBuilder("CPU  ").Append(Color(pct));
        foreach (double v in hist) { int i = (int)(v / 100 * 8 + 0.5); cpu.Append(SPARK[i > 8 ? 8 : i]); }
        cpu.Append(R).Append("  ").Append(Color(pct)).Append(pctTxt).Append(R);
        sb.Append(CYAN).Append('│').Append(R).Append(Pad(cpu.ToString(), 5 + HIST + 2 + pctTxt.Length)).Append(CYAN).Append('│').Append(R).Append('\n');

        int fill = (int)(mempct / 100 * BAR + 0.5);
        var mem = new StringBuilder("MEM  ").Append(Color(mempct));
        for (int i = 0; i < BAR; i++) mem.Append(i < fill ? "█" : "░");
        string memTxt = string.Format(ci, "{0:F1}/{1:F1} GB", used, total);
        mem.Append(R).Append("  ").Append(memTxt);
        sb.Append(CYAN).Append('│').Append(R).Append(Pad(mem.ToString(), 5 + BAR + 2 + memTxt.Length)).Append(CYAN).Append('│').Append(R).Append('\n');

        DateTime now = DateTime.Now;
        string clk = string.Format(ci, "{0:D2}:{1:D2}:{2:D2}", now.Hour, now.Minute, now.Second);
        string tl = "time " + clk + (paused ? "  \x1b[33m[PAUSED]" + R : "");
        sb.Append(CYAN).Append('│').Append(R).Append(Pad(tl, 5 + 8 + (paused ? 10 : 0))).Append(CYAN).Append('│').Append(R).Append('\n');

        sb.Append(CYAN).Append('│').Append(R).Append(Pad("[q]uit  [p]ause", 15)).Append(CYAN).Append('│').Append(R).Append('\n');
        sb.Append(CYAN).Append('└').Append(new string('─', W)).Append('┘').Append(R);
        Out(sb.ToString());
    }

    static void Cleanup() {
        Out("\x1b[?25h\x1b[2J\x1b[H");
        Stty(old, false);
    }

    static void Main() {
        Stty("-g", true);
        Stty("-echo -icanon min 0 time 2", false);
        AppDomain.CurrentDomain.ProcessExit += (s, e) => Cleanup();
        Out("\x1b[?25l\x1b[2J");

        bool paused = false;
        int lastSec = -1;
        double pct = 0;
        double[] hist = new double[HIST];
        long[] prev = ReadCpu();
        byte[] buf = new byte[16];

        while (true) {
            long n = read(0, buf, (ulong)buf.Length);
            for (long i = 0; i < n; i++) {
                int c = buf[i] | 0x20;
                if (c == 'q') { Cleanup(); Environment.Exit(0); }
                if (c == 'p') paused = !paused;
            }
            DateTime now = DateTime.Now;
            if (now.Second != lastSec) {
                lastSec = now.Second;
                if (!paused) {
                    long[] cur = ReadCpu();
                    long dt = cur[0] - prev[0], di = cur[1] - prev[1];
                    prev = cur;
                    if (dt > 0) pct = 100.0 * (dt - di) / dt;
                    Array.Copy(hist, 1, hist, 0, HIST - 1);
                    hist[HIST - 1] = pct;
                }
            }
            Draw(hist, pct, paused);
        }
    }
}
