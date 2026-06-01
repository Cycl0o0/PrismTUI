/* PrismTUI — system monitor (C, termios + raw ANSI). See ../SPEC.md. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <termios.h>
#include <time.h>
#include <signal.h>

#define W 30
#define HIST 14
#define BAR 10
#define R "\033[0m"
#define CYAN "\033[36m"

static const char *SPARK[9] = {" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"};
static struct termios orig;

static void cleanup(void) {
    printf("\033[?25h\033[2J\033[H");
    fflush(stdout);
    tcsetattr(STDIN_FILENO, TCSANOW, &orig);
}
static void on_sig(int s) { (void)s; cleanup(); _exit(0); }

static void read_cpu(long long *total, long long *idle) {
    FILE *f = fopen("/proc/stat", "r");
    long long v[10] = {0};
    int n = 0;
    if (f) {
        char buf[256];
        if (fgets(buf, sizeof buf, f)) {
            char *p = buf + 4; /* skip "cpu " */
            while (n < 10 && *p) {
                while (*p == ' ') p++;
                if (!*p) break;
                v[n++] = strtoll(p, &p, 10);
            }
        }
        fclose(f);
    }
    *idle = v[3] + (n > 4 ? v[4] : 0);
    long long t = 0;
    for (int i = 0; i < n; i++) t += v[i];
    *total = t;
}

static void read_mem(double *used, double *total) {
    FILE *f = fopen("/proc/meminfo", "r");
    double mt = 0, avail = 0, mfree = 0;
    char key[64];
    long long val;
    if (f) {
        while (fscanf(f, "%63[^:]: %lld kB\n", key, &val) == 2) {
            if (!strcmp(key, "MemTotal")) mt = val;
            else if (!strcmp(key, "MemAvailable")) avail = val;
            else if (!strcmp(key, "MemFree")) mfree = val;
        }
        fclose(f);
    }
    if (avail == 0) avail = mfree;
    *used = (mt - avail) / 1048576.0;
    *total = mt / 1048576.0;
}

static const char *color(double pct) {
    return pct < 50 ? "\033[32m" : pct < 80 ? "\033[33m" : "\033[31m";
}

/* append `cells` worth of trailing spaces so visible width hits W */
static void pad(char *dst, int cells) {
    for (int i = cells; i < W; i++) strcat(dst, " ");
}

static void draw(double *hist, double pct, int paused, struct tm *tm) {
    double used, total;
    read_mem(&used, &total);
    double mempct = total > 0 ? used / total * 100 : 0;

    char out[4096] = "\033[H";
    char line[1024];

    /* top */
    int title_cells = 21; /* "─ PrismTUI · monitor " */
    snprintf(line, sizeof line, CYAN "┌─ PrismTUI · monitor ");
    for (int i = title_cells; i < W; i++) strcat(line, "─");
    strcat(line, "┐" R "\n");
    strcat(out, line);

    /* cpu */
    char pct_txt[16];
    snprintf(pct_txt, sizeof pct_txt, "%3d%%", (int)(pct + 0.5));
    strcpy(line, CYAN "│" R "CPU  ");
    strcat(line, color(pct));
    for (int i = 0; i < HIST; i++) {
        int idx = (int)(hist[i] / 100 * 8 + 0.5);
        if (idx > 8) idx = 8;
        strcat(line, SPARK[idx]);
    }
    strcat(line, R "  ");
    strcat(line, color(pct));
    strcat(line, pct_txt);
    strcat(line, R);
    pad(line, 5 + HIST + 2 + (int)strlen(pct_txt));
    strcat(line, CYAN "│" R "\n");
    strcat(out, line);

    /* mem */
    int fill = (int)(mempct / 100 * BAR + 0.5);
    char mem_txt[32];
    snprintf(mem_txt, sizeof mem_txt, "%.1f/%.1f GB", used, total);
    strcpy(line, CYAN "│" R "MEM  ");
    strcat(line, color(mempct));
    for (int i = 0; i < BAR; i++) strcat(line, i < fill ? "█" : "░");
    strcat(line, R "  ");
    strcat(line, mem_txt);
    pad(line, 5 + BAR + 2 + (int)strlen(mem_txt));
    strcat(line, CYAN "│" R "\n");
    strcat(out, line);

    /* time */
    char clk[16];
    snprintf(clk, sizeof clk, "%02d:%02d:%02d", tm->tm_hour, tm->tm_min, tm->tm_sec);
    snprintf(line, sizeof line, CYAN "│" R "time %s%s", clk,
             paused ? "  \033[33m[PAUSED]" R : "");
    pad(line, 5 + 8 + (paused ? 10 : 0));
    strcat(line, CYAN "│" R "\n");
    strcat(out, line);

    /* footer */
    strcpy(line, CYAN "│" R "[q]uit  [p]ause");
    pad(line, 15);
    strcat(line, CYAN "│" R "\n");
    strcat(out, line);

    /* bottom */
    strcpy(line, CYAN "└");
    for (int i = 0; i < W; i++) strcat(line, "─");
    strcat(line, "┘" R);
    strcat(out, line);

    fputs(out, stdout);
    fflush(stdout);
}

int main(void) {
    tcgetattr(STDIN_FILENO, &orig);
    struct termios raw = orig;
    raw.c_lflag &= ~(ICANON | ECHO);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 2; /* 0.2s */
    tcsetattr(STDIN_FILENO, TCSANOW, &raw);
    signal(SIGINT, on_sig);
    signal(SIGTERM, on_sig);
    printf("\033[?25l\033[2J");
    fflush(stdout);

    int paused = 0, last_sec = -1;
    double pct = 0, hist[HIST] = {0};
    long long pt, pi;
    read_cpu(&pt, &pi);
    unsigned char buf[16];

    for (;;) {
        ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
        for (ssize_t i = 0; i < n; i++) {
            int c = buf[i] | 0x20;
            if (c == 'q') { cleanup(); return 0; }
            if (c == 'p') paused = !paused;
        }
        time_t now = time(NULL);
        struct tm *tm = localtime(&now);
        if (tm->tm_sec != last_sec) {
            last_sec = tm->tm_sec;
            if (!paused) {
                long long ct, ci;
                read_cpu(&ct, &ci);
                long long dt = ct - pt, di = ci - pi;
                pt = ct; pi = ci;
                if (dt > 0) pct = 100.0 * (dt - di) / dt;
                memmove(hist, hist + 1, (HIST - 1) * sizeof(double));
                hist[HIST - 1] = pct;
            }
        }
        draw(hist, pct, paused, tm);
    }
}
