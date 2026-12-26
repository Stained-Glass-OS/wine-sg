/* xerrorlock-harness: winex11's own expect_error/check_error/error_handler (cut out of x11drv_main.c by test/xerrorlock-gate.sh into
 * xerrorlock-cut.c) on one X connection that several threads share. A: requests that fail, expected, again and again: every error has
 * to be seen. B: round trips and flushes. C: errors nobody expects (ignored, as winex11 does for a window that is gone) before
 * round trips: the thread that is handed one of them has to deliver it while others wait. Prints what was seen; "alive" at the end. */
#include <X11/Xlib.h>
#include <X11/Xproto.h>
#include <X11/Xutil.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#define TRUE 1
#define FALSE 0
#define ARRAY_SIZE(x) (sizeof(x) / sizeof((x)[0]))
#define TRACE(...) do {} while (0)
#define ERR(...) fprintf( stderr, __VA_ARGS__ )
#define TRACE_ON(x) 0
#define assert(x) do {} while (0)
typedef int (*x11drv_error_callback)( Display *display, XErrorEvent *event, void *arg );
static Display *gdi_display;
static pthread_mutex_t error_mutex = PTHREAD_MUTEX_INITIALIZER;
static int (*old_error_handler)( Display *, XErrorEvent * );
#define BAD_EXPECTED 0x1234567
static BOOL ignore_error( Display *display, XErrorEvent *event ) { return event->resourceid != BAD_EXPECTED; }
#include "xerrorlock-cut.c"
static int expected( Display *display, XErrorEvent *event, void *arg ) { return event->resourceid == BAD_EXPECTED; }
static volatile int stop; static int seen, missed, trips, strays;
static void *failing( void *arg )
{
    int i, times = *(int *)arg;
    for (i = 0; i < times; i++)
    {
        X11DRV_expect_error( gdi_display, expected, NULL );
        XDestroyWindow( gdi_display, BAD_EXPECTED );
        XSync( gdi_display, False );
        if (X11DRV_check_error()) seen++; else missed++;
        if (!(i % 64)) usleep( 100 );
    }
    stop = 1; return NULL;
}
static void *tripping( void *arg )
{
    Window root, parent, *children; unsigned int count;
    while (!stop)
    {
        XFlush( gdi_display ); XFlush( gdi_display );
        if (XQueryTree( gdi_display, DefaultRootWindow( gdi_display ), &root, &parent, &children, &count ) && children) XFree( children );
        __sync_fetch_and_add( &trips, 1 );
    }
    return NULL;
}
static void *straying( void *arg )
{
    while (!stop) { XDestroyWindow( gdi_display, 0x1ffff00 ); XSync( gdi_display, False ); __sync_fetch_and_add( &strays, 1 ); }
    return NULL;
}
int main( int argc, char **argv )
{
    pthread_t t[6]; int i, times = argc > 1 ? atoi( argv[1] ) : 20000;
    XInitThreads();
    if (!(gdi_display = XOpenDisplay( NULL ))) return 2;
    old_error_handler = XSetErrorHandler( error_handler );
    pthread_create( &t[0], NULL, failing, &times );
    for (i = 1; i < 4; i++) pthread_create( &t[i], NULL, tripping, NULL );
    for (; i < 6; i++) pthread_create( &t[i], NULL, straying, NULL );
    for (i = 0; i < 6; i++) pthread_join( t[i], NULL );
    printf( "alive seen=%d missed=%d trips=%d strays=%d\n", seen, missed, trips, strays );
    return 0;
}
