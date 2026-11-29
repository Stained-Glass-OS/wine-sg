/* reconnect-probe: a socket whose connection was refused may connect again, and the new attempt
 * reports its own FD_CONNECT (patches/sg/8561). Windows allows connect() again after WSAECONNREFUSED,
 * WSAENETUNREACH or WSAETIMEDOUT on the same socket; MSYS2's dirmngr does so (Tor's port 9050, then
 * 9150) and waits for the second FD_CONNECT with WSAEventSelect.
 *
 * Prints name=value lines; see test/reconnect-gate.sh. Loopback only.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <stdio.h>

static unsigned short free_port( void )
{
    struct sockaddr_in addr = { AF_INET };
    int len = sizeof(addr);
    SOCKET s = socket( AF_INET, SOCK_STREAM, 0 );

    addr.sin_addr.s_addr = htonl( INADDR_LOOPBACK );
    bind( s, (struct sockaddr *)&addr, sizeof(addr) );
    getsockname( s, (struct sockaddr *)&addr, &len );
    closesocket( s );
    return addr.sin_port;
}

static struct sockaddr_in loopback( unsigned short port )
{
    struct sockaddr_in addr = { AF_INET };
    addr.sin_addr.s_addr = htonl( INADDR_LOOPBACK );
    addr.sin_port = port;
    return addr;
}

/* one connect on an event-selected socket: wait for FD_CONNECT; returns its error code, or -1 when
 * no FD_CONNECT came within 10 s, -2 when connect() itself failed otherwise */
static int connect_event( SOCKET s, HANDLE event, unsigned short port )
{
    struct sockaddr_in addr = loopback( port );
    WSANETWORKEVENTS ev;
    DWORD start = GetTickCount();

    if (connect( s, (struct sockaddr *)&addr, sizeof(addr) ) == SOCKET_ERROR && WSAGetLastError() != WSAEWOULDBLOCK)
        return -2;
    while (GetTickCount() - start < 10000)
    {
        WaitForSingleObject( event, 200 );   /* as cygwin does: wait a while, then ask */
        memset( &ev, 0, sizeof(ev) );
        if (WSAEnumNetworkEvents( s, event, &ev )) return -3;
        if (ev.lNetworkEvents & FD_CONNECT) return ev.iErrorCode[FD_CONNECT_BIT];
    }
    return -1;
}

static void event_reconnect( void )
{
    SOCKET s = socket( AF_INET, SOCK_STREAM, 0 ), l, a;
    HANDLE event = WSACreateEvent();
    struct sockaddr_in addr;
    unsigned short port;
    int e1, e2, e3;

    WSAEventSelect( s, event, FD_CONNECT | FD_READ | FD_WRITE | FD_CLOSE );
    e1 = connect_event( s, event, free_port() );
    e2 = connect_event( s, event, free_port() );
    printf( "event_first=%d err=%d\n", e1 == WSAECONNREFUSED, e1 );
    printf( "event_second=%d err=%d\n", e2 == WSAECONNREFUSED, e2 );
    port = free_port();
    addr = loopback( port );
    l = socket( AF_INET, SOCK_STREAM, 0 );
    bind( l, (struct sockaddr *)&addr, sizeof(addr) );
    listen( l, 5 );
    e3 = connect_event( s, event, port );
    a = accept( l, NULL, NULL );
    printf( "event_third_open=%d err=%d accepted=%d\n", e3 == 0 && a != INVALID_SOCKET, e3, a != INVALID_SOCKET );
    closesocket( a );
    closesocket( l );
    closesocket( s );
    WSACloseEvent( event );
}

static void select_reconnect( void )
{
    SOCKET s = socket( AF_INET, SOCK_STREAM, 0 );
    u_long one = 1;
    int i, ok = 1, n, soerr, len;

    ioctlsocket( s, FIONBIO, &one );
    for (i = 0; i < 2; i++)
    {
        struct sockaddr_in addr = loopback( free_port() );
        struct timeval tv = { 10, 0 };
        fd_set wr, ex;

        connect( s, (struct sockaddr *)&addr, sizeof(addr) );
        FD_ZERO( &wr ); FD_ZERO( &ex ); FD_SET( s, &wr ); FD_SET( s, &ex );
        n = select( 0, NULL, &wr, &ex, &tv );
        soerr = -1; len = sizeof(soerr);
        getsockopt( s, SOL_SOCKET, SO_ERROR, (char *)&soerr, &len );
        printf( "select_attempt%d n=%d except=%d soerr=%d\n", i + 1, n, FD_ISSET( s, &ex ), soerr );
        if (n != 1 || !FD_ISSET( s, &ex ) || soerr != WSAECONNREFUSED) ok = 0;
    }
    printf( "select_second=%d\n", ok );
    closesocket( s );
}

int main( void )
{
    WSADATA data;

    setvbuf( stdout, NULL, _IONBF, 0 );
    WSAStartup( MAKEWORD( 2, 2 ), &data );
    event_reconnect();
    select_reconnect();
    printf( "done=1\n" );
    WSACleanup();
    return 0;
}
