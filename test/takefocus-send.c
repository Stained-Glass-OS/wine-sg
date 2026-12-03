/* test/takefocus-gate.sh: as a window manager, acknowledge an X window's state (WM_STATE Normal,
 * which Xvfb has no window manager to set) and send it WM_TAKE_FOCUS.
 *   takefocus-send WINDOW-ID */
#include <X11/Xlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    Display *dpy;
    XEvent ev;
    Window win;

    if (argc < 2 || !(dpy = XOpenDisplay(NULL))) return 2;
    win = strtoul(argv[1], NULL, 0);
    {
        Atom wm_state = XInternAtom(dpy, "WM_STATE", False);
        long state[2] = { 1 /* NormalState */, None };
        XChangeProperty(dpy, win, wm_state, wm_state, 32, PropModeReplace, (unsigned char *)state, 2);
        XSync(dpy, False);
        usleep(500000);
    }
    memset(&ev, 0, sizeof(ev));
    ev.xclient.type = ClientMessage;
    ev.xclient.window = win;
    ev.xclient.message_type = XInternAtom(dpy, "WM_PROTOCOLS", False);
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = XInternAtom(dpy, "WM_TAKE_FOCUS", False);
    ev.xclient.data.l[1] = CurrentTime;
    XSendEvent(dpy, win, False, NoEventMask, &ev);
    XSync(dpy, False);
    XCloseDisplay(dpy);
    return 0;
}
