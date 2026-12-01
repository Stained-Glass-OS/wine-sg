/* afunix-probe: AF_UNIX stream sockets as Windows 10 1803+ has them (patches/sg/8563).
 * Prints name=value lines; see test/afunix-gate.sh. Run in C:\work.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <winsock2.h>
#include <ws2tcpip.h>
#include <afunix.h>
#include <windows.h>
#include <stdio.h>
#include <string.h>

static SOCKADDR_UN name( const char *path )
{
    SOCKADDR_UN a = { AF_UNIX };
    strncpy( a.sun_path, path, sizeof(a.sun_path) - 1 );
    return a;
}

struct client { const char *path; int err; char got[16]; };

static DWORD WINAPI client_thread( void *arg )
{
    struct client *c = arg;
    SOCKADDR_UN a = name( c->path );
    SOCKET s = socket( AF_UNIX, SOCK_STREAM, 0 );
    if (connect( s, (struct sockaddr *)&a, sizeof(a) )) { c->err = WSAGetLastError(); closesocket( s ); return 0; }
    send( s, "ping", 4, 0 );
    recv( s, c->got, sizeof(c->got) - 1, 0 );
    closesocket( s );
    return 0;
}

/* a listener on PATH, a client thread connecting to it: data both ways, names */
static void round_trip( const char *tag, const char *path )
{
    SOCKADDR_UN a = name( path ), got;
    SOCKET l = socket( AF_UNIX, SOCK_STREAM, 0 ), s;
    struct client c = { path };
    HANDLE t;
    char buf[16] = { 0 };
    int len = sizeof(got), ok = 1, r;

    if (l == INVALID_SOCKET) { printf( "%s=0 socket %d\n", tag, WSAGetLastError() ); return; }
    if (bind( l, (struct sockaddr *)&a, sizeof(a) )) { printf( "%s=0 bind %d\n", tag, WSAGetLastError() ); closesocket( l ); return; }
    if (listen( l, 5 )) { printf( "%s=0 listen %d\n", tag, WSAGetLastError() ); closesocket( l ); return; }
    memset( &got, 0, sizeof(got) );
    if (getsockname( l, (struct sockaddr *)&got, &len ) || got.sun_family != AF_UNIX || strcmp( got.sun_path, path ))
    { ok = 0; printf( "%s_name family=%d path=%s\n", tag, got.sun_family, got.sun_path ); }
    t = CreateThread( NULL, 0, client_thread, &c, 0, NULL );
    s = accept( l, NULL, NULL );
    if (s == INVALID_SOCKET) { printf( "%s=0 accept %d client %d\n", tag, WSAGetLastError(), c.err ); closesocket( l ); return; }
    r = recv( s, buf, sizeof(buf) - 1, 0 );
    send( s, "pong", 4, 0 );
    WaitForSingleObject( t, 10000 );
    if (r != 4 || strcmp( buf, "ping" ) || strcmp( c.got, "pong" )) ok = 0;
    printf( "%s=%d recv=%d server_got=%s client_got=%s client_err=%d\n", tag, ok, r, buf, c.got, c.err );
    closesocket( s );
    closesocket( l );
}

int main( void )
{
    WSADATA data;
    WSAPROTOCOL_INFOW info[64];
    DWORD size = sizeof(info);
    int n, i, found = 0, err;
    SOCKET s;
    SOCKADDR_UN a;
    char longdir[MAX_PATH], longpath[MAX_PATH];

    setvbuf( stdout, NULL, _IONBF, 0 );
    WSAStartup( MAKEWORD( 2, 2 ), &data );

    n = WSAEnumProtocolsW( NULL, info, &size );
    for (i = 0; i < n; i++) if (info[i].iAddressFamily == AF_UNIX && info[i].iSocketType == SOCK_STREAM) found = 1;
    printf( "provider=%d\n", found );

    s = socket( AF_UNIX, SOCK_STREAM, 0 );
    printf( "socket=%d err=%d\n", s != INVALID_SOCKET, s == INVALID_SOCKET ? WSAGetLastError() : 0 );
    closesocket( s );
    s = socket( AF_UNIX, SOCK_DGRAM, 0 );
    err = WSAGetLastError();
    printf( "dgram_refused=%d err=%d\n", s == INVALID_SOCKET, err );
    if (s != INVALID_SOCKET) closesocket( s );

    round_trip( "relative", "rel.sock" );
    printf( "file_made=%d\n", GetFileAttributesA( "C:\\work\\rel.sock" ) != INVALID_FILE_ATTRIBUTES );

    /* a path whose Unix name is longer than sun_path's 108 bytes */
    strcpy( longdir, "C:\\work\\a-rather-long-folder-name-for-the-socket\\and-another-one-below-it" );
    CreateDirectoryA( "C:\\work\\a-rather-long-folder-name-for-the-socket", NULL );
    CreateDirectoryA( longdir, NULL );
    snprintf( longpath, sizeof(longpath), "%s\\s.sock", longdir );
    round_trip( "long_unix_path", longpath );

    /* bound again on the same file: in use */
    s = socket( AF_UNIX, SOCK_STREAM, 0 );
    a = name( "C:\\work\\rel.sock" );
    err = bind( s, (struct sockaddr *)&a, sizeof(a) ) ? WSAGetLastError() : 0;
    printf( "in_use=%d err=%d\n", err == WSAEADDRINUSE, err );
    closesocket( s );

    /* nothing there / a stale socket file */
    s = socket( AF_UNIX, SOCK_STREAM, 0 );
    a = name( "C:\\work\\nobody.sock" );
    err = connect( s, (struct sockaddr *)&a, sizeof(a) ) ? WSAGetLastError() : 0;
    printf( "refused_missing=%d err=%d\n", err == WSAECONNREFUSED, err );
    closesocket( s );
    s = socket( AF_UNIX, SOCK_STREAM, 0 );
    a = name( "C:\\work\\rel.sock" );
    err = connect( s, (struct sockaddr *)&a, sizeof(a) ) ? WSAGetLastError() : 0;
    printf( "refused_stale=%d err=%d\n", err == WSAECONNREFUSED, err );
    closesocket( s );

    /* abstract names are not supported */
    s = socket( AF_UNIX, SOCK_STREAM, 0 );
    memset( &a, 0, sizeof(a) ); a.sun_family = AF_UNIX; strcpy( a.sun_path + 1, "abstract" );
    err = connect( s, (struct sockaddr *)&a, sizeof(a) ) ? WSAGetLastError() : 0;
    printf( "abstract_refused=%d err=%d\n", err != 0, err );
    closesocket( s );

    /* the socket file is a reparse point (IO_REPARSE_TAG_AF_UNIX): opened through it, not handled
     * (ERROR_CANT_ACCESS_FILE, which Java reads as "open it as itself"); as itself, it opens */
    {
        WIN32_FIND_DATAA fd;
        HANDLE h = FindFirstFileA( "C:\\work\\rel.sock", &fd );
        DWORD attr = GetFileAttributesA( "C:\\work\\rel.sock" ), err2;
        printf( "reparse_attr=%d attr=%#lx\n", attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_REPARSE_POINT), attr );
        printf( "reparse_tag=%d tag=%#lx\n", h != INVALID_HANDLE_VALUE && fd.dwReserved0 == 0x80000023, h != INVALID_HANDLE_VALUE ? fd.dwReserved0 : 0 );
        if (h != INVALID_HANDLE_VALUE) FindClose( h );
        h = CreateFileA( "C:\\work\\rel.sock", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL );
        err2 = GetLastError();
        printf( "follow_not_handled=%d err=%lu\n", h == INVALID_HANDLE_VALUE && err2 == ERROR_CANT_ACCESS_FILE, err2 );
        if (h != INVALID_HANDLE_VALUE) CloseHandle( h );
        h = CreateFileA( "C:\\work\\rel.sock", FILE_READ_ATTRIBUTES, FILE_SHARE_READ, NULL, OPEN_EXISTING,
                         FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL );
        printf( "open_as_itself=%d err=%lu\n", h != INVALID_HANDLE_VALUE, h == INVALID_HANDLE_VALUE ? GetLastError() : 0 );
        if (h != INVALID_HANDLE_VALUE)
        {
            BYTE rp[1024];
            DWORD got = 0;
            BOOL ok = DeviceIoControl( h, FSCTL_GET_REPARSE_POINT, NULL, 0, rp, sizeof(rp), &got, NULL );
            printf( "reparse_data=%d ok=%d got=%lu tag=%#lx\n", ok && got >= 8 && *(DWORD *)rp == 0x80000023, ok, got,
                    ok ? *(DWORD *)rp : GetLastError() );
            CloseHandle( h );
        }
    }

    /* the socket file is deleted like a file */
    printf( "deleted=%d err=%lu\n", DeleteFileA( "C:\\work\\rel.sock" ), GetLastError() );
    printf( "gone=%d\n", GetFileAttributesA( "C:\\work\\rel.sock" ) == INVALID_FILE_ATTRIBUTES );
    printf( "done=1\n" );
    WSACleanup();
    return 0;
}
