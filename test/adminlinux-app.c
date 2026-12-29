/* a Linux program's window on an administrator's display, for test/adminlinux-gate.sh: says its id, its focus and the keys it gets */
#include <X11/Xlib.h>
#include <stdio.h>
int main( void )
{
    Display *d = XOpenDisplay( NULL );
    Window w;
    XEvent e;

    if (!d) return 1;
    setvbuf( stdout, NULL, _IOLBF, 0 );
    w = XCreateSimpleWindow( d, DefaultRootWindow( d ), 700, 200, 300, 200, 0, 0, 0x33aa55 );
    XStoreName( d, w, "Linux App" );
    XSelectInput( d, w, KeyPressMask | FocusChangeMask );
    printf( "WINDOW %lu\n", w );
    XMapWindow( d, w );
    for (;;)
    {
        XNextEvent( d, &e );
        if (e.type == FocusIn) puts( "FOCUS" );
        if (e.type == FocusOut) puts( "LOST" );
        if (e.type == KeyPress) puts( "KEY" );
    }
}
