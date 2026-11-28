/* linuxplace-gate.sh's Linux program: windows no one placed, as GTK 4's ("Place One", then "Place
 * Two", both in the screen's corner where X maps them), one its program placed ("Place Given",
 * PPosition 300,180), a dialog of the first larger than the screen, in the corner ("Place Big", as
 * GTK 4's file chooser at a remembered size) and a small one of the second ("Place Small").
 * Runs until killed.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>

static Window make( Display *d, const char *title, int x, int y, int w, int h, unsigned long colour,
                    Window owner, int given )
{
    XClassHint hint = { (char *)"gateplace", (char *)"GatePlaceApp" };
    Window win = XCreateSimpleWindow( d, DefaultRootWindow( d ), x, y, w, h, 0, 0, colour );
    XStoreName( d, win, title );
    XSetClassHint( d, win, &hint );
    if (given)
    {
        XSizeHints size = { 0 };
        size.flags = PPosition;
        size.x = x;
        size.y = y;
        XSetWMNormalHints( d, win, &size );
    }
    if (owner)
    {
        Atom type = XInternAtom( d, "_NET_WM_WINDOW_TYPE_DIALOG", False );
        XSetTransientForHint( d, win, owner );
        XChangeProperty( d, win, XInternAtom( d, "_NET_WM_WINDOW_TYPE", False ), XA_ATOM, 32, PropModeReplace,
                         (unsigned char *)&type, 1 );
    }
    XMapWindow( d, win );
    XSync( d, False );
    return win;
}

int main( void )
{
    Display *d = XOpenDisplay( NULL );
    Window one, two;
    XEvent ev;
    if (!d) return 2;
    one = make( d, "Place One", 0, 0, 400, 300, 0x3060a0, 0, 0 );
    sleep( 4 );
    two = make( d, "Place Two", 0, 0, 400, 300, 0x30a060, 0, 0 );
    sleep( 4 );
    make( d, "Place Given", 300, 180, 300, 200, 0xa06030, 0, 1 );
    sleep( 4 );
    make( d, "Place Big", 0, 0, 1200, 900, 0xa03060, one, 0 );
    sleep( 4 );
    make( d, "Place Small", 0, 0, 200, 120, 0x6030a0, two, 0 );
    for (;;) XNextEvent( d, &ev );
    return 0;
}
