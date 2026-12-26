/* LD_PRELOAD library for test/xproc-vk-gate.sh: the probe's render process waits SG_LATE_WINDOW_MS before it makes
 * its client window, that is after it read where the client area is (the moment patches/sg/5962 is about). */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int is_render(void)
{
    static int render = -1;
    char args[4096];
    size_t len, i;
    FILE *f;

    if (render != -1) return render;
    render = 0;
    if (!(f = fopen("/proc/self/cmdline", "r"))) return 0;
    len = fread(args, 1, sizeof(args) - 1, f);
    fclose(f);
    for (i = 0; i < len; i++) if (!args[i]) args[i] = ' ';
    args[len] = 0;
    return render = strstr(args, " render ") != NULL;
}

Window XCreateWindow(Display *display, Window parent, int x, int y, unsigned int width, unsigned int height,
                     unsigned int border, int depth, unsigned int class, Visual *visual, unsigned long mask,
                     XSetWindowAttributes *attr)
{
    static Window (*real)(Display *, Window, int, int, unsigned int, unsigned int, unsigned int, int, unsigned int,
                          Visual *, unsigned long, XSetWindowAttributes *);
    const char *ms = getenv("SG_LATE_WINDOW_MS");

    if (!real) real = dlsym(RTLD_NEXT, "XCreateWindow");
    /* create_client_window's attributes, and a window of the probe's size */
    if (ms && width > 100 && mask == (CWBitGravity | CWWinGravity | CWBackingStore | CWColormap | CWBorderPixel) && is_render())
        usleep(atoi(ms) * 1000);
    return real(display, parent, x, y, width, height, border, depth, class, visual, mask, attr);
}
