/*
 * stackrestore-wm: a window manager as small as the elevated display's
 * (sg-compositor elevated.c on wlroots' xwm), for test/stackrestore-gate.sh.
 * Like wlroots it maps what asks, honours a ConfigureRequest's position and
 * size (a synthetic ConfigureNotify when the size stays, ICCCM 4.1.5) and
 * drops one that only restacks; WM_CHANGE_STATE IconicState sets WM_STATE
 * Iconic without unmapping (wlr_xwayland_surface_set_minimized); SIGUSR1
 * brings every iconic window back to NormalState (the taskbar's ACTIVATE).
 * It writes "dropped N" lines for stack-only requests to stdout.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/select.h>

static volatile sig_atomic_t restore_all;
static Atom wm_state, wm_change_state;

static void on_usr1(int sig) { (void)sig; restore_all = 1; }

static void set_state(Display *d, Window w, long state)
{
    long data[2] = { state, None };
    XChangeProperty(d, w, wm_state, wm_state, 32, PropModeReplace, (unsigned char *)data, 2);
}

static long get_state(Display *d, Window w)
{
    Atom type; int fmt; unsigned long n, after; unsigned char *p = NULL; long s = -1;
    if (XGetWindowProperty(d, w, wm_state, 0, 2, False, wm_state, &type, &fmt, &n, &after, &p) == Success && p && n)
        s = ((long *)p)[0];
    if (p) XFree(p);
    return s;
}

int main(void)
{
    Display *d = XOpenDisplay(NULL);
    Window root;
    int dropped = 0;
    if (!d) return 1;
    root = DefaultRootWindow(d);
    wm_state = XInternAtom(d, "WM_STATE", False);
    wm_change_state = XInternAtom(d, "WM_CHANGE_STATE", False);
    signal(SIGUSR1, on_usr1);
    XSelectInput(d, root, SubstructureRedirectMask | SubstructureNotifyMask);
    XSync(d, False);
    printf("ready\n"); fflush(stdout);
    for (;;) {
        XEvent ev;
        if (restore_all) {
            Window r, p, *kids = NULL; unsigned int n = 0, i;
            restore_all = 0;
            if (XQueryTree(d, root, &r, &p, &kids, &n)) {
                for (i = 0; i < n; i++)
                    if (get_state(d, kids[i]) == IconicState) {
                        set_state(d, kids[i], NormalState);
                        XRaiseWindow(d, kids[i]);
                        XSetInputFocus(d, kids[i], RevertToParent, CurrentTime);
                        printf("restored 0x%lx\n", kids[i]); fflush(stdout);
                    }
                if (kids) XFree(kids);
            }
            XFlush(d);
        }
        if (!XPending(d)) {
            fd_set fds; struct timeval tv = { 0, 50000 };
            FD_ZERO(&fds); FD_SET(ConnectionNumber(d), &fds);
            select(ConnectionNumber(d) + 1, &fds, NULL, NULL, &tv);
            continue;
        }
        XNextEvent(d, &ev);
        if (ev.type == MapRequest) {
            XMapWindow(d, ev.xmaprequest.window);
            set_state(d, ev.xmaprequest.window, NormalState);
            XSetInputFocus(d, ev.xmaprequest.window, RevertToParent, CurrentTime);
        } else if (ev.type == ConfigureRequest) {
            XConfigureRequestEvent *c = &ev.xconfigurerequest;
            unsigned long geo = c->value_mask & (CWX | CWY | CWWidth | CWHeight);
            XWindowAttributes a;
            XWindowChanges ch;
            if (!geo) { printf("dropped %d\n", ++dropped); fflush(stdout); continue; }   /* as wlroots' xwm */
            XGetWindowAttributes(d, c->window, &a);
            ch.x = c->value_mask & CWX ? c->x : a.x;
            ch.y = c->value_mask & CWY ? c->y : a.y;
            ch.width = c->value_mask & CWWidth ? c->width : a.width;
            ch.height = c->value_mask & CWHeight ? c->height : a.height;
            XConfigureWindow(d, c->window, CWX | CWY | CWWidth | CWHeight, &ch);
            if (ch.width == a.width && ch.height == a.height) {
                XEvent n; memset(&n, 0, sizeof(n));
                n.xconfigure.type = ConfigureNotify; n.xconfigure.event = n.xconfigure.window = c->window;
                n.xconfigure.x = ch.x; n.xconfigure.y = ch.y; n.xconfigure.width = ch.width; n.xconfigure.height = ch.height;
                n.xconfigure.above = None; n.xconfigure.override_redirect = False;
                XSendEvent(d, c->window, False, StructureNotifyMask, &n);
            }
        } else if (ev.type == ClientMessage && ev.xclient.message_type == wm_change_state) {
            if (ev.xclient.data.l[0] == IconicState) set_state(d, ev.xclient.window, IconicState);
        }
    }
}
