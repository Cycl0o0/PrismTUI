// PrismTUI — system monitor (C++17, termios + raw ANSI). See ../SPEC.md.
#include <cstdio>
#include <cstring>
#include <string>
#include <array>
#include <fstream>
#include <sstream>
#include <iostream>
#include <unistd.h>
#include <termios.h>
#include <csignal>
#include <ctime>

static constexpr int W = 30, HIST = 14, BAR = 10;
static const std::string R = "\033[0m", CYAN = "\033[36m";
static const std::array<std::string, 9> SPARK = {" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"};
static termios orig;

static void cleanup() {
    std::cout << "\033[?25h\033[2J\033[H" << std::flush;
    tcsetattr(STDIN_FILENO, TCSANOW, &orig);
}
static void on_sig(int) { cleanup(); _exit(0); }

static void read_cpu(long long &total, long long &idle) {
    std::ifstream f("/proc/stat");
    std::string cpu;
    long long v[10] = {0};
    int n = 0;
    if (f >> cpu) while (n < 10 && (f >> v[n])) n++;
    idle = v[3] + (n > 4 ? v[4] : 0);
    total = 0;
    for (int i = 0; i < n; i++) total += v[i];
}

static void read_mem(double &used, double &total) {
    std::ifstream f("/proc/meminfo");
    std::string key;
    double mt = 0, avail = 0, mfree = 0, val;
    while (f >> key >> val) {
        f.ignore(64, '\n');
        if (key == "MemTotal:") mt = val;
        else if (key == "MemAvailable:") avail = val;
        else if (key == "MemFree:") mfree = val;
    }
    if (avail == 0) avail = mfree;
    used = (mt - avail) / 1048576.0;
    total = mt / 1048576.0;
}

static std::string color(double pct) {
    return pct < 50 ? "\033[32m" : pct < 80 ? "\033[33m" : "\033[31m";
}

static std::string pad(std::string s, int cells) {
    if (cells < W) s.append(W - cells, ' ');
    return s;
}

static void draw(const double *hist, double pct, bool paused, const std::tm &tm) {
    double used, total;
    read_mem(used, total);
    double mempct = total > 0 ? used / total * 100 : 0;
    std::ostringstream out;
    out << "\033[H";

    std::string title = "─ PrismTUI · monitor ";  // 21 cells
    out << CYAN << "┌" << title;
    for (int i = 21; i < W; i++) out << "─";
    out << "┐" << R << "\n";

    char pct_txt[16];
    std::snprintf(pct_txt, sizeof pct_txt, "%3d%%", (int)(pct + 0.5));
    std::string cpu = "CPU  " + color(pct);
    for (int i = 0; i < HIST; i++) {
        int idx = (int)(hist[i] / 100 * 8 + 0.5);
        cpu += SPARK[idx > 8 ? 8 : idx];
    }
    cpu += R + "  " + color(pct) + pct_txt + R;
    out << CYAN << "│" << R << pad(cpu, 5 + HIST + 2 + (int)std::strlen(pct_txt)) << CYAN << "│" << R << "\n";

    int fill = (int)(mempct / 100 * BAR + 0.5);
    char mem_txt[32];
    std::snprintf(mem_txt, sizeof mem_txt, "%.1f/%.1f GB", used, total);
    std::string mem = "MEM  " + color(mempct);
    for (int i = 0; i < BAR; i++) mem += (i < fill ? "█" : "░");
    mem += R + "  " + mem_txt;
    out << CYAN << "│" << R << pad(mem, 5 + BAR + 2 + (int)std::strlen(mem_txt)) << CYAN << "│" << R << "\n";

    char clk[16];
    std::snprintf(clk, sizeof clk, "%02d:%02d:%02d", tm.tm_hour, tm.tm_min, tm.tm_sec);
    std::string t = std::string("time ") + clk + (paused ? "  \033[33m[PAUSED]" + R : "");
    out << CYAN << "│" << R << pad(t, 5 + 8 + (paused ? 10 : 0)) << CYAN << "│" << R << "\n";

    out << CYAN << "│" << R << pad("[q]uit  [p]ause", 15) << CYAN << "│" << R << "\n";

    out << CYAN << "└";
    for (int i = 0; i < W; i++) out << "─";
    out << "┘" << R;
    std::cout << out.str() << std::flush;
}

int main() {
    tcgetattr(STDIN_FILENO, &orig);
    termios raw = orig;
    raw.c_lflag &= ~(ICANON | ECHO);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 2;
    tcsetattr(STDIN_FILENO, TCSANOW, &raw);
    std::signal(SIGINT, on_sig);
    std::signal(SIGTERM, on_sig);
    std::cout << "\033[?25l\033[2J" << std::flush;

    bool paused = false;
    int last_sec = -1;
    double pct = 0, hist[HIST] = {0};
    long long pt, pi;
    read_cpu(pt, pi);
    unsigned char buf[16];

    for (;;) {
        ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
        for (ssize_t i = 0; i < n; i++) {
            int c = buf[i] | 0x20;
            if (c == 'q') { cleanup(); return 0; }
            if (c == 'p') paused = !paused;
        }
        std::time_t now = std::time(nullptr);
        std::tm tm = *std::localtime(&now);
        if (tm.tm_sec != last_sec) {
            last_sec = tm.tm_sec;
            if (!paused) {
                long long ct, ci;
                read_cpu(ct, ci);
                long long dt = ct - pt, di = ci - pi;
                pt = ct; pi = ci;
                if (dt > 0) pct = 100.0 * (dt - di) / dt;
                std::memmove(hist, hist + 1, (HIST - 1) * sizeof(double));
                hist[HIST - 1] = pct;
            }
        }
        draw(hist, pct, paused, tm);
    }
}
