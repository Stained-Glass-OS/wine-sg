/* who may say that a Linux window has the keyboard on an administrator's display (NTUSER_FGLOCK_LINUX, wine-sg 8957)
 *   hold NAME          stay on desktop NAME (made if need be); "1"/"0" lines on stdin say it
 *   say NAME VALUE     from desktop NAME (opened, or made): open=, attached=, said=, error=
 *   can                may a program of the session come to the front now
 * SG_FG_CODE is NtUserCallTwoParam's number of the operation (include/ntuser.h). */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
static ULONG_PTR (WINAPI *call)( ULONG_PTR, ULONG_PTR, ULONG );
static int op( unsigned int what, unsigned int arg ) { SetLastError( 0 ); return call( what, arg, atoi( getenv( "SG_FG_CODE" ) ) ) != 0; }
static HDESK get( const char *name, const char **how )
{
    HDESK d = OpenDesktopA( name, 0, FALSE, MAXIMUM_ALLOWED );
    *how = "opened";
    if (!d) { *how = "made"; d = CreateDesktopA( name, NULL, NULL, 0, GENERIC_ALL, NULL ); }
    if (!d) *how = "refused";
    return d;
}
int main( int argc, char **argv )
{
    const char *how = "-";
    char line[16];
    int at, r;
    call = (void *)GetProcAddress( LoadLibraryA( "win32u.dll" ), "NtUserCallTwoParam" );
    if (!call || !getenv( "SG_FG_CODE" )) { puts( "no call" ); return 1; }
    if (!strcmp( argv[1], "can" )) { r = op( 4, 0 ); printf( "can=%d\n", r ); return 0; }
    LoadLibraryA( "user32.dll" );
    at = strcmp( argv[2], "-" ) ? SetThreadDesktop( get( argv[2], &how ) ) : 1;
    if (!strcmp( argv[1], "say" ))
    {
        r = op( 9, atoi( argv[3] ) );
        printf( "%s attached=%d said=%d error=%lu\n", how, at, r, GetLastError() );
        return 0;
    }
    {
        /* no window: nobody is in front in the session, so whoever is refused there is refused for this alone */
        GetDesktopWindow();
        printf( "%s attached=%d\n", how, at ); fflush( stdout );
        while (fgets( line, sizeof(line), stdin )) { r = op( 9, atoi( line ) ); printf( "said=%d error=%lu\n", r, GetLastError() ); fflush( stdout ); }
    }
    return 0;
}
