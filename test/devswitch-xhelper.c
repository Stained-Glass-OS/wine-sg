/* devswitch-xhelper N: moves the pointer N times, each time from the X server's other mouse (XTEST's, Xvfb's own), so that
 * every client hears "the pointer has another device now". For test/devswitch-gate.sh. */
#include <X11/Xlib.h>
#include <X11/extensions/XInput.h>
#include <X11/extensions/XTest.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main( int argc, char **argv )
{
    Display *d = XOpenDisplay( NULL );
    XDevice *dev[8]; int i, n, count = 0, times = argc > 1 ? atoi( argv[1] ) : 100;
    XDeviceInfo *list;
    if (!d || !(list = XListInputDevices( d, &n ))) return 1;
    for (i = 0; i < n && count < 8; i++)
        if (list[i].use == IsXExtensionPointer && (dev[count] = XOpenDevice( d, list[i].id ))) { fprintf( stderr, "%s\n", list[i].name ); count++; }
    if (count < 2) { fprintf( stderr, "one mouse only\n" ); return 2; }
    for (i = 0; i < times; i++)
    {
        int axes[2] = { 100 + i % 300, 100 + i % 200 };
        XTestFakeDeviceMotionEvent( d, dev[i % count], False, 0, axes, 2, CurrentTime );
        XFlush( d ); usleep( 5000 );
    }
    XCloseDisplay( d );
    printf( "moved %d\n", times );
    return 0;
}
