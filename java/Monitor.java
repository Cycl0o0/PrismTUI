// PrismTUI — system monitor (Java, raw ANSI via stty). See ../SPEC.md.
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalTime;
import java.util.Locale;

public class Monitor {
    static final int W = 30, HIST = 14, BAR = 10;
    static final String R = "\033[0m", CYAN = "\033[36m";
    static final String[] SPARK = {" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"};

    static long[] readCpu() {
        long total = 0, idle = 0;
        try {
            String line = Files.readAllLines(Path.of("/proc/stat")).get(0);
            String[] f = line.trim().split("\\s+");
            long[] v = new long[f.length - 1];
            for (int i = 1; i < f.length; i++) v[i - 1] = Long.parseLong(f[i]);
            idle = v[3] + (v.length > 4 ? v[4] : 0);
            for (long x : v) total += x;
        } catch (Exception e) { /* ignore */ }
        return new long[]{total, idle};
    }

    static double[] readMem() {
        double mt = 0, avail = 0, mfree = 0;
        try {
            for (String line : Files.readAllLines(Path.of("/proc/meminfo"))) {
                String[] p = line.split("\\s+");
                if (p.length < 2) continue;
                double v = Double.parseDouble(p[1]);
                if (p[0].equals("MemTotal:")) mt = v;
                else if (p[0].equals("MemAvailable:")) avail = v;
                else if (p[0].equals("MemFree:")) mfree = v;
            }
        } catch (Exception e) { /* ignore */ }
        if (avail == 0) avail = mfree;
        return new double[]{(mt - avail) / 1048576.0, mt / 1048576.0};
    }

    static String color(double pct) {
        return pct < 50 ? "\033[32m" : pct < 80 ? "\033[33m" : "\033[31m";
    }

    static String pad(String s, int cells) {
        return cells < W ? s + " ".repeat(W - cells) : s;
    }

    static void draw(double[] hist, double pct, boolean paused, LocalTime t) {
        double[] m = readMem();
        double used = m[0], total = m[1];
        double mempct = total > 0 ? used / total * 100 : 0;
        StringBuilder out = new StringBuilder("\033[H");

        String title = "─ PrismTUI · monitor ";
        out.append(CYAN).append("┌").append(title).append("─".repeat(W - title.length())).append("┐").append(R).append("\n");

        String pctTxt = String.format("%3d%%", Math.round(pct));
        StringBuilder cpu = new StringBuilder("CPU  ").append(color(pct));
        for (double v : hist) cpu.append(SPARK[Math.min(8, (int) Math.round(v / 100 * 8))]);
        cpu.append(R).append("  ").append(color(pct)).append(pctTxt).append(R);
        out.append(CYAN).append("│").append(R).append(pad(cpu.toString(), 5 + HIST + 2 + pctTxt.length())).append(CYAN).append("│").append(R).append("\n");

        int fill = (int) Math.round(mempct / 100 * BAR);
        StringBuilder mem = new StringBuilder("MEM  ").append(color(mempct));
        for (int i = 0; i < BAR; i++) mem.append(i < fill ? "█" : "░");
        String memTxt = String.format(Locale.ROOT, "%.1f/%.1f GB", used, total);
        mem.append(R).append("  ").append(memTxt);
        out.append(CYAN).append("│").append(R).append(pad(mem.toString(), 5 + BAR + 2 + memTxt.length())).append(CYAN).append("│").append(R).append("\n");

        String clk = String.format("%02d:%02d:%02d", t.getHour(), t.getMinute(), t.getSecond());
        String tl = "time " + clk + (paused ? "  \033[33m[PAUSED]" + R : "");
        out.append(CYAN).append("│").append(R).append(pad(tl, 5 + 8 + (paused ? 10 : 0))).append(CYAN).append("│").append(R).append("\n");

        out.append(CYAN).append("│").append(R).append(pad("[q]uit  [p]ause", 15)).append(CYAN).append("│").append(R).append("\n");
        out.append(CYAN).append("└").append("─".repeat(W)).append("┘").append(R);
        System.out.print(out);
        System.out.flush();
    }

    static String old = "";
    static void stty(String... args) {
        try {
            StringBuilder sb = new StringBuilder("stty");
            for (String a : args) sb.append(" ").append(a);
            sb.append(" < /dev/tty");
            new ProcessBuilder("/bin/sh", "-c", sb.toString()).inheritIO().start().waitFor();
        } catch (Exception e) { /* ignore */ }
    }

    public static void main(String[] a) throws IOException, InterruptedException {
        // save & set raw mode
        Process p = new ProcessBuilder("/bin/sh", "-c", "stty -g < /dev/tty").start();
        old = new String(p.getInputStream().readAllBytes()).trim();
        try { p.waitFor(); } catch (InterruptedException e) {}
        stty("-echo", "-icanon", "min", "0", "time", "0");
        System.out.print("\033[?25l\033[2J");
        System.out.flush();
        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            System.out.print("\033[?25h\033[2J\033[H");
            System.out.flush();
            stty(old);
        }));

        boolean paused = false;
        int lastSec = -1;
        double pct = 0;
        double[] hist = new double[HIST];
        long[] prev = readCpu();
        byte[] buf = new byte[16];

        while (true) {
            int avail = System.in.available();
            if (avail > 0) {
                int n = System.in.read(buf, 0, Math.min(avail, buf.length));
                for (int i = 0; i < n; i++) {
                    int c = buf[i] | 0x20;
                    if (c == 'q') { System.exit(0); }
                    if (c == 'p') paused = !paused;
                }
            }
            LocalTime t = LocalTime.now();
            if (t.getSecond() != lastSec) {
                lastSec = t.getSecond();
                if (!paused) {
                    long[] cur = readCpu();
                    long dt = cur[0] - prev[0], di = cur[1] - prev[1];
                    prev = cur;
                    if (dt > 0) pct = 100.0 * (dt - di) / dt;
                    System.arraycopy(hist, 1, hist, 0, HIST - 1);
                    hist[HIST - 1] = pct;
                }
            }
            draw(hist, pct, paused, t);
            Thread.sleep(50);
        }
    }
}
