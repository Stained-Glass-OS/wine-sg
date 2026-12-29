/* fgelev-wm: the compositor's part on an elevated program's display, for test/fgelev-gate.sh: a window manager
 * that maps what asks, gives the X focus to a new window that may have it and to the one that asks for it
 * (_NET_ACTIVE_WINDOW), and takes it away when the program yields it (_SG_YIELD). Prints "MAP window decides=N time=N",
 * "ACTIVE window", "YIELD". "fgelev-wm lost": takes it away once, as when the person goes to a session window;
 * "fgelev-wm to WINDOW": gives it to that one; "fgelev-wm grab": grabs the keyboard for a moment, as a menu does. */
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static Display *d;
static int ignore( Display *x, XErrorEvent *e ) { (void)x; (void)e; return 0; }
static Atom atom( const char *name ) { return XInternAtom( d, name, False ); }

static long cardinal( Window w, const char *name, long value )
{
    Atom type; int format; unsigned long n, left; unsigned char *data = NULL;
    if (!XGetWindowProperty( d, w, atom( name ), 0, 1, False, XA_CARDINAL, &type, &format, &n, &left, &data ) && data)
    { if (n) value = *(long *)data; XFree( data ); }
    return value;
}

static void focus( Window w )
{
    XSetInputFocus( d, w, w ? RevertToPointerRoot : RevertToNone, CurrentTime );
    XChangeProperty( d, DefaultRootWindow( d ), atom( "_NET_ACTIVE_WINDOW" ), XA_WINDOW, 32, 0, (unsigned char *)&w, 1 );
    XSync( d, False );
}

int main( int argc, char **argv )
{
    Atom supported[2]; XEvent e;
    if (!(d = XOpenDisplay( NULL ))) return 1;
    if (argc > 1 && argv[1][0] == 'g')
    {
        XGrabKeyboard( d, DefaultRootWindow( d ), False, GrabModeAsync, GrabModeAsync, CurrentTime );
        XSync( d, False ); usleep( 500000 );
        XUngrabKeyboard( d, CurrentTime ); XSync( d, False );
        return 0;
    }
    if (argc > 1) { focus( argc > 2 ? strtoul( argv[2], NULL, 0 ) : None ); return 0; }
    setvbuf( stdout, NULL, _IOLBF, 0 );
    XSetErrorHandler( ignore );
    supported[0] = atom( "_NET_ACTIVE_WINDOW" ); supported[1] = atom( "_NET_WM_STATE" );
    XChangeProperty( d, DefaultRootWindow( d ), atom( "_NET_SUPPORTED" ), XA_ATOM, 32, 0, (unsigned char *)supported, 2 );
    XSelectInput( d, DefaultRootWindow( d ), SubstructureRedirectMask | SubstructureNotifyMask );
    XSync( d, False );
    puts( "READY" );
    for (;;)
    {
        XNextEvent( d, &e );
        if (e.type == MapRequest)
        {
            long state[2] = { NormalState, None }, time = cardinal( e.xmaprequest.window, "_NET_WM_USER_TIME", -1 );
            /* time 0: not to have the focus for being new, as every window manager reads it */
            printf( "MAP %lu decides=%ld time=%ld\n", e.xmaprequest.window, cardinal( DefaultRootWindow( d ), "_SG_WINE_DECIDES", 0 ),
                    time );
            XMapWindow( d, e.xmaprequest.window );
            XChangeProperty( d, e.xmaprequest.window, atom( "WM_STATE" ), atom( "WM_STATE" ), 32, 0, (unsigned char *)state, 2 );
            if (time) focus( e.xmaprequest.window );
        }
        else if (e.type == ConfigureRequest)
        {
            XWindowChanges c = { e.xconfigurerequest.x, e.xconfigurerequest.y, e.xconfigurerequest.width, e.xconfigurerequest.height, 0,
                                 e.xconfigurerequest.above, e.xconfigurerequest.detail };
            XConfigureWindow( d, e.xconfigurerequest.window, e.xconfigurerequest.value_mask, &c );
        }
        else if (e.type == ClientMessage && e.xclient.message_type == atom( "_NET_ACTIVE_WINDOW" ))
        {
            Window w = e.xclient.window;
            if (w == DefaultRootWindow( d )) continue;   /* the compositor knows no such window */
            printf( "ACTIVE %lu\n", w );
            XRaiseWindow( d, w );
            focus( w );
        }
        else if (e.type == ClientMessage && e.xclient.message_type == atom( "_SG_YIELD" ))
        {
            puts( "YIELD" );
            focus( None );
        }
        XSync( d, False );
    }
}
