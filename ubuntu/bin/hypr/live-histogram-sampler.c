#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile sig_atomic_t g_stop = 0;

static void handle_sig(int sig) {
    (void)sig;
    g_stop = 1;
}

static int clamp_int(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

/* Exact sRGB (IEC 61966-2-1) -> CIE XYZ (D65/2deg) -> CIE 1976 L*a*b* */
static double srgb_to_linear(uint8_t c) {
    double v = (double)c / 255.0;
    if (v <= 0.04045) {
        return v / 12.92;
    }
    return pow((v + 0.055) / 1.055, 2.4);
}

static double lab_f(double t) {
    const double eps = 216.0 / 24389.0;       /* (6/29)^3 */
    const double kappa = 24389.0 / 27.0;      /* (29/3)^3 */
    if (t > eps) {
        return cbrt(t);
    }
    return (kappa * t + 16.0) / 116.0;
}

static void rgb_to_lab(uint8_t r8, uint8_t g8, uint8_t b8,
                       double *L, double *a, double *b) {
    double r = srgb_to_linear(r8);
    double g = srgb_to_linear(g8);
    double bl = srgb_to_linear(b8);

    /* IEC 61966-2-1 sRGB to D65 XYZ */
    double X = 0.4124564 * r + 0.3575761 * g + 0.1804375 * bl;
    double Y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * bl;
    double Z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * bl;

    /* D65 reference white */
    const double Xn = 0.95047;
    const double Yn = 1.00000;
    const double Zn = 1.08883;

    double fx = lab_f(X / Xn);
    double fy = lab_f(Y / Yn);
    double fz = lab_f(Z / Zn);

    *L = 116.0 * fy - 16.0;
    *a = 500.0 * (fx - fy);
    *b = 200.0 * (fy - fz);
    if (fabs(*L) < 0.005) *L = 0.0;
    if (fabs(*a) < 0.005) *a = 0.0;
    if (fabs(*b) < 0.005) *b = 0.0;
}

static int run_self_test(void) {
    struct {
        uint8_t r, g, b;
        double eL, ea, eb;
        const char *name;
    } cases[] = {
        {  0,   0,   0,   0.00,    0.00,    0.00, "black"},
        {255, 255, 255, 100.00,    0.00,    0.00, "white"},
        {255,   0,   0,  53.23,   80.11,   67.22, "red"},
        {  0, 255,   0,  87.74,  -86.18,   83.18, "green"},
        {  0,   0, 255,  32.30,   79.20, -107.86, "blue"},
        {128, 128, 128,  53.59,    0.00,    0.00, "midgray"},
    };
    int fail = 0;
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        double L, a, b;
        rgb_to_lab(cases[i].r, cases[i].g, cases[i].b, &L, &a, &b);
        double dL = fabs(L - cases[i].eL);
        double da = fabs(a - cases[i].ea);
        double db = fabs(b - cases[i].eb);
        int ok = (dL < 0.02 && da < 0.02 && db < 0.02);
        printf("%-8s RGB(%3u,%3u,%3u) -> L*=%6.2f a*=%7.2f b*=%7.2f  [%s]\n",
               cases[i].name, cases[i].r, cases[i].g, cases[i].b,
               L, a, b, ok ? "PASS" : "FAIL");
        if (!ok) fail = 1;
    }
    return fail;
}

/* Query Hyprland IPC socket for logical cursor position ("x, y"). */
static int query_cursorpos(const char *sock_path, int *cx, int *cy) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        close(fd);
        return -1;
    }
    strcpy(addr.sun_path, sock_path);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        return -1;
    }

    const char *req = "cursorpos";
    if (write(fd, req, strlen(req)) < 0) {
        close(fd);
        return -1;
    }

    char buf[128];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';

    if (sscanf(buf, "%d, %d", cx, cy) != 2) {
        return -1;
    }
    return 0;
}

/* Read exact byte count from fd; returns 0 on success, -1 on EOF/error. */
static int read_exact(int fd, uint8_t *dst, size_t n) {
    size_t off = 0;
    while (off < n) {
        ssize_t r = read(fd, dst + off, n - off);
        if (r < 0) {
            if (errno == EINTR) {
                if (g_stop) return -1;
                continue;
            }
            return -1;
        }
        if (r == 0) return -1;
        off += (size_t)r;
    }
    return 0;
}

/* Read next whitespace-separated token from PPM header, skipping '#' comments. */
static int read_ppm_token(int fd, char *out, size_t out_sz) {
    unsigned char ch;
    for (;;) {
        ssize_t r = read(fd, &ch, 1);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return -1;
        if (ch == '#') {
            while (read(fd, &ch, 1) == 1 && ch != '\n') {}
            continue;
        }
        if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
            continue;
        }
        break;
    }
    size_t len = 0;
    for (;;) {
        if (len + 1 < out_sz) {
            out[len++] = (char)ch;
        }
        ssize_t r = read(fd, &ch, 1);
        if (r <= 0) break;
        if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
            break;
        }
    }
    out[len] = '\0';
    return len > 0 ? 0 : -1;
}

/* Capture full screen via `grim -t ppm -` into reusable buffer. */
static int capture_screen(uint8_t **buf, size_t *cap, int *out_w, int *out_h) {
    int pfd[2];
    if (pipe(pfd) < 0) return -1;

#ifdef F_SETPIPE_SZ
    (void)fcntl(pfd[0], F_SETPIPE_SZ, 1048576);
#endif

    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        dup2(pfd[1], STDOUT_FILENO);
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        close(pfd[0]);
        close(pfd[1]);
        char *argv[] = {"grim", "-t", "ppm", "-", NULL};
        execvp("grim", argv);
        _exit(127);
    }
    close(pfd[1]);

    char magic[16], ws[32], hs[32], mv[32];
    int ok = 0;
    if (read_ppm_token(pfd[0], magic, sizeof(magic)) == 0 &&
        strcmp(magic, "P6") == 0 &&
        read_ppm_token(pfd[0], ws, sizeof(ws)) == 0 &&
        read_ppm_token(pfd[0], hs, sizeof(hs)) == 0 &&
        read_ppm_token(pfd[0], mv, sizeof(mv)) == 0) {
        int w = atoi(ws);
        int h = atoi(hs);
        int maxv = atoi(mv);
        if (w > 0 && h > 0 && maxv == 255) {
            size_t need = (size_t)w * (size_t)h * 3;
            if (need > *cap) {
                uint8_t *nb = realloc(*buf, need);
                if (nb) {
                    *buf = nb;
                    *cap = need;
                }
            }
            if (*buf && *cap >= need && read_exact(pfd[0], *buf, need) == 0) {
                *out_w = w;
                *out_h = h;
                ok = 1;
            }
        }
    }

    close(pfd[0]);
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    return ok ? 0 : -1;
}

static void print_u32_array(const uint32_t arr[256]) {
    putchar('[');
    for (int i = 0; i < 256; i++) {
        if (i) putchar(',');
        printf("%u", arr[i]);
    }
    putchar(']');
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--self-test") == 0) {
        return run_self_test();
    }

    signal(SIGTERM, handle_sig);
    signal(SIGINT, handle_sig);
    signal(SIGPIPE, SIG_IGN);

    const char *xdg_rt = getenv("XDG_RUNTIME_DIR");
    const char *his = getenv("HYPRLAND_INSTANCE_SIGNATURE");
    char sock_path[512] = {0};
    if (xdg_rt && his) {
        snprintf(sock_path, sizeof(sock_path), "%s/hypr/%s/.socket.sock", xdg_rt, his);
    }

    uint8_t *frame = NULL;
    size_t frame_cap = 0;
    char line[256];

    while (!g_stop && fgets(line, sizeof(line), stdin)) {
        int log_w = 0, log_h = 0;
        int ex0 = 0, ey0 = 0, ex1 = 0, ey1 = 0, top_bar = 0;
        if (sscanf(line, "SAMPLE %d %d %d %d %d %d %d",
                   &log_w, &log_h, &ex0, &ey0, &ex1, &ey1, &top_bar) != 7) {
            continue;
        }
        if (log_w <= 0 || log_h <= 0) continue;

        int cx = 0, cy = 0;
        if (sock_path[0]) {
            (void)query_cursorpos(sock_path, &cx, &cy);
        }

        int w = 0, h = 0;
        if (capture_screen(&frame, &frame_cap, &w, &h) != 0) {
            puts("{\"err\":\"capture_failed\"}");
            fflush(stdout);
            continue;
        }

        double sx = (double)w / (double)log_w;
        double sy = (double)h / (double)log_h;

        /* Map exclusion rectangles (own overlay + top Waybar) to physical pixels */
        int pex0 = (int)floor(ex0 * sx) - 2;
        int pey0 = (int)floor(ey0 * sy) - 2;
        int pex1 = (int)ceil(ex1 * sx) + 2;
        int pey1 = (int)ceil(ey1 * sy) + 2;
        int ptop = (int)ceil(top_bar * sy);

        uint32_t rh[256] = {0}, gh[256] = {0}, bh[256] = {0}, yh[256] = {0};
        uint64_t luma_sum = 0;
        uint64_t low_clip = 0;
        uint64_t high_clip = 0;
        uint64_t count = 0;

        /* Stride-4 sampling (~518K pixels on 4K -> ~1.5ms) */
        const int stride = 4;
        for (int y = ptop; y < h; y += stride) {
            const int in_excl_y = (y >= pey0 && y <= pey1);
            const uint8_t *row = frame + (size_t)y * (size_t)w * 3;
            for (int x = 0; x < w; x += stride) {
                if (in_excl_y && x >= pex0 && x <= pex1) continue;
                const uint8_t *p = row + (size_t)x * 3;
                uint8_t r = p[0], g = p[1], b = p[2];
                uint8_t lv = (uint8_t)((54u * r + 183u * g + 19u * b + 128u) >> 8);
                rh[r]++;
                gh[g]++;
                bh[b]++;
                yh[lv]++;
                luma_sum += lv;
                if (lv <= 2) low_clip++;
                else if (lv >= 253) high_clip++;
                count++;
            }
        }

        /* Exact cursor pixel (logical center -> physical pixel) */
        int px = clamp_int((int)floor((cx + 0.5) * sx), 0, w - 1);
        int py = clamp_int((int)floor((cy + 0.5) * sy), 0, h - 1);
        const uint8_t *cp = frame + ((size_t)py * (size_t)w + (size_t)px) * 3;
        uint8_t cr = cp[0], cg = cp[1], cb = cp[2];
        uint8_t cy_luma = (uint8_t)((54u * cr + 183u * cg + 19u * cb + 128u) >> 8);

        double L = 0.0, a = 0.0, b = 0.0;
        rgb_to_lab(cr, cg, cb, &L, &a, &b);

        double mean = count ? ((double)luma_sum / (double)count) : 0.0;
        double low_pct = count ? (100.0 * (double)low_clip / (double)count) : 0.0;
        double high_pct = count ? (100.0 * (double)high_clip / (double)count) : 0.0;

        printf("{\"cx\":%d,\"cy\":%d,\"px\":%d,\"py\":%d,"
               "\"r\":%u,\"g\":%u,\"b\":%u,\"y\":%u,"
               "\"lab\":[%.2f,%.2f,%.2f],"
               "\"mean\":%.2f,\"low\":%.2f,\"high\":%.2f,\"rh\":",
               cx, cy, px, py, cr, cg, cb, cy_luma, L, a, b,
               mean, low_pct, high_pct);
        print_u32_array(rh);
        fputs(",\"gh\":", stdout);
        print_u32_array(gh);
        fputs(",\"bh\":", stdout);
        print_u32_array(bh);
        fputs(",\"yh\":", stdout);
        print_u32_array(yh);
        puts("}");
        fflush(stdout);
    }

    free(frame);
    return 0;
}
