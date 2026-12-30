/* viewtoast-probe: a toast with a text box, and a toast posted as files
 * (patches/sg/7916), for test/viewtoast-gate.sh.
 *
 *   post AUMID XML-FILE SECONDS [hide MS]
 *       shows the toast of that XML (UTF-8) as a program does, says whether it
 *       was drawn in this process ("drawn=1") and then what comes back within
 *       SECONDS: "activated args=<arguments> inputs=<n> reply=<value of the
 *       input called reply>" or "dismissed reason=<n>" or "nothing". With
 *       hide: the program takes it back after MS milliseconds (0: not).
 *   post AUMID XML-FILE SECONDS hide 0 TAG XML-FILE-2
 *       the first with that tag, and a second later a second one with the same tag
 *   rects
 *       "toast X Y W H" for every toast window on screen
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */

#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <roapi.h>
#include <winstring.h>
#include <stdio.h>
#include <stdlib.h>

#define SLOT(obj, n, type) ((type)((*(void ***)(obj))[n]))

DEFINE_GUID(p_IID_IToastNotificationManagerStatics, 0x50ac103f, 0xd235, 0x4598, 0xbb, 0xef, 0x98, 0xfe, 0x4d, 0x1a, 0x3a, 0xd4);
DEFINE_GUID(p_IID_IToastNotificationFactory, 0x04124b20, 0x82c6, 0x4229, 0xb1, 0x09, 0xfd, 0x9e, 0xd4, 0x66, 0x2b, 0x53);
DEFINE_GUID(p_IID_IToastActivatedEventArgs, 0xe3bf92f3, 0xc197, 0x436f, 0x82, 0x65, 0x06, 0x25, 0x82, 0x4f, 0x8d, 0xac);
DEFINE_GUID(p_IID_IToastActivatedEventArgs2, 0xab7da512, 0xcc61, 0x568e, 0x81, 0xbe, 0x30, 0x4a, 0xc3, 0x10, 0x38, 0xfa);
DEFINE_GUID(p_IID_IToastDismissedEventArgs, 0x3f89d935, 0xd9cb, 0x4538, 0xa0, 0xf0, 0xff, 0xe7, 0x65, 0x99, 0x38, 0xf8);
DEFINE_GUID(p_IID_ActivatedHandler, 0xab54de2d, 0x97d9, 0x5528, 0xb6, 0xad, 0x10, 0x5a, 0xfe, 0x15, 0x65, 0x30);
DEFINE_GUID(p_IID_DismissedHandler, 0x61c2402f, 0x0ed0, 0x5a18, 0xab, 0x69, 0x59, 0xf4, 0xaa, 0x99, 0xa3, 0x68);
DEFINE_GUID(p_IID_IXmlDocumentIO, 0x6cd0e74e, 0xee65, 0x4489, 0x9e, 0xbf, 0xca, 0x43, 0xe8, 0x7b, 0xa6, 0x37);
DEFINE_GUID(p_IID_IToastNotification2, 0x9dfb9fd1, 0x143a, 0x490e, 0x90, 0xbf, 0xb9, 0xfb, 0xa7, 0x13, 0x2d, 0xe7);
/* IMap<HSTRING, IInspectable *> and IPropertyValue */
DEFINE_GUID(p_IID_IMap_HSTRING_IInspectable, 0x1b0d3570, 0x0877, 0x5ec2, 0x8a, 0x2c, 0x3b, 0x95, 0x39, 0x50, 0x6a, 0xca);
DEFINE_GUID(p_IID_IPropertyValue, 0x4bd682dd, 0x7554, 0x40e9, 0x9a, 0x9b, 0x82, 0x65, 0x4e, 0xde, 0x7e, 0x62);

typedef HRESULT (WINAPI *qi_fn)( void *, REFIID, void ** );
typedef ULONG (WINAPI *release_fn)( void * );
typedef HRESULT (WINAPI *get_obj_fn)( void *, void ** );
typedef HRESULT (WINAPI *hstr_obj_fn)( void *, HSTRING, void ** );
typedef HRESULT (WINAPI *hstr_fn)( void *, HSTRING );
typedef HRESULT (WINAPI *get_hstr_fn)( void *, HSTRING * );
typedef HRESULT (WINAPI *obj_obj_fn)( void *, void *, void ** );
typedef HRESULT (WINAPI *obj_fn)( void *, void * );
typedef HRESULT (WINAPI *add_fn)( void *, void *, INT64 * );
typedef HRESULT (WINAPI *get_int_fn)( void *, int * );
typedef HRESULT (WINAPI *get_uint_fn)( void *, UINT32 * );

static void release( void *obj ) { if (obj) SLOT( obj, 2, release_fn )( obj ); }

static void *qi( void *obj, REFIID iid )
{
    void *out = NULL;
    if (obj) SLOT( obj, 0, qi_fn )( obj, iid, &out );
    return out;
}

static HSTRING hs( const WCHAR *str )
{
    HSTRING ret = NULL;
    WindowsCreateString( str, wcslen( str ), &ret );
    return ret;
}

static char result[2048];
static HANDLE event_fired;

struct handler { void *vtbl; BOOL activated; };

static HRESULT WINAPI handler_QueryInterface( struct handler *iface, REFIID iid, void **out )
{
    if (IsEqualGUID( iid, &IID_IUnknown ) ||
        IsEqualGUID( iid, iface->activated ? &p_IID_ActivatedHandler : &p_IID_DismissedHandler ))
    {
        *out = iface;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}

static ULONG WINAPI handler_AddRef( struct handler *iface ) { return 2; }
static ULONG WINAPI handler_Release( struct handler *iface ) { return 1; }

static HRESULT WINAPI handler_Invoke( struct handler *iface, void *sender, IUnknown *args )
{
    if (iface->activated)
    {
        void *activated = qi( args, &p_IID_IToastActivatedEventArgs ), *activated2 = qi( args, &p_IID_IToastActivatedEventArgs2 );
        void *set = NULL, *map = NULL, *boxed = NULL, *value = NULL;
        HSTRING str = NULL, reply = NULL;
        UINT32 count = 99;
        BOOL got = FALSE;
        char inputs[600] = "inputs=(no IToastActivatedEventArgs2)";

        if (activated) SLOT( activated, 6, get_hstr_fn )( activated, &str );
        if (activated2 && SUCCEEDED(SLOT( activated2, 6, get_obj_fn )( activated2, &set )) && set &&
            (map = qi( set, &p_IID_IMap_HSTRING_IInspectable )))
        {
            SLOT( map, 7, get_uint_fn )( map, &count );                        /* get_Size */
            if (SUCCEEDED(SLOT( map, 6, hstr_obj_fn )( map, hs( L"reply" ), &boxed )) && boxed &&   /* Lookup */
                (value = qi( boxed, &p_IID_IPropertyValue )))
                got = SUCCEEDED(SLOT( value, 19, get_hstr_fn )( value, &reply ));   /* GetString */
            snprintf( inputs, sizeof(inputs), "inputs=%u reply=%ls", count,
                      got ? WindowsGetStringRawBuffer( reply, NULL ) : boxed ? L"(not a string)" : L"(none)" );
        }
        else if (activated2) snprintf( inputs, sizeof(inputs), "inputs=(no value set)" );
        snprintf( result, sizeof(result), "activated args=%ls %s", str ? WindowsGetStringRawBuffer( str, NULL ) : L"", inputs );
        release( value ); release( boxed ); release( map ); release( set ); release( activated2 ); release( activated );
    }
    else
    {
        void *dismissed = qi( args, &p_IID_IToastDismissedEventArgs );
        int reason = -2;
        if (dismissed) SLOT( dismissed, 6, get_int_fn )( dismissed, &reason );
        release( dismissed );
        snprintf( result, sizeof(result), "dismissed reason=%d", reason );
    }
    SetEvent( event_fired );
    return S_OK;
}

static void *handler_vtbl[] = { handler_QueryInterface, handler_AddRef, handler_Release, handler_Invoke };
static struct handler on_activated = { handler_vtbl, TRUE }, on_dismissed = { handler_vtbl, FALSE };

static int own_toasts( void )
{
    HWND hwnd = NULL;
    DWORD pid;
    int n = 0;
    while ((hwnd = FindWindowExW( HWND_DESKTOP, hwnd, L"WineToastNotification", NULL )))
        if (IsWindowVisible( hwnd ) && GetWindowThreadProcessId( hwnd, &pid ) && pid == GetCurrentProcessId()) n++;
    return n;
}

static WCHAR *read_file( const WCHAR *path )
{
    HANDLE file = CreateFileW( path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL );
    char buf[32768];
    DWORD got = 0;
    WCHAR *ret;

    if (file == INVALID_HANDLE_VALUE) return NULL;
    ReadFile( file, buf, sizeof(buf) - 1, &got, NULL );
    CloseHandle( file );
    buf[got] = 0;
    ret = calloc( got + 1, sizeof(WCHAR) );
    MultiByteToWideChar( CP_UTF8, 0, buf, -1, ret, got + 1 );
    return ret;
}

int wmain( int argc, WCHAR **argv )
{
    void *manager = NULL, *factory = NULL, *notifier = NULL, *doc = NULL, *io, *toast = NULL, *toast2;
    DWORD seconds, hide = 0, start;
    INT64 token;
    WCHAR *xml;
    HRESULT hr;

    setvbuf( stdout, NULL, _IONBF, 0 );
    if (argc >= 2 && !wcscmp( argv[1], L"rects" ))
    {
        HWND hwnd = NULL;
        RECT rect;
        while ((hwnd = FindWindowExW( HWND_DESKTOP, hwnd, L"WineToastNotification", NULL )))
            if (IsWindowVisible( hwnd ) && GetWindowRect( hwnd, &rect ))
                printf( "toast %ld %ld %ld %ld\n", rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top );
        return 0;
    }
    if (argc < 5 || wcscmp( argv[1], L"post" )) return 2;
    seconds = wcstoul( argv[4], NULL, 10 );
    if (argc >= 7 && !wcscmp( argv[5], L"hide" )) hide = wcstoul( argv[6], NULL, 10 );
    if (!(xml = read_file( argv[3] ))) { printf( "no xml\n" ); return 1; }

    RoInitialize( RO_INIT_MULTITHREADED );
    event_fired = CreateEventW( NULL, FALSE, FALSE, NULL );
    RoGetActivationFactory( hs( L"Windows.UI.Notifications.ToastNotificationManager" ), &p_IID_IToastNotificationManagerStatics, &manager );
    RoGetActivationFactory( hs( L"Windows.UI.Notifications.ToastNotification" ), &p_IID_IToastNotificationFactory, &factory );
    if (!manager || !factory) { printf( "no toasts\n" ); return 1; }
    SLOT( manager, 7, hstr_obj_fn )( manager, hs( argv[2] ), &notifier );
    RoActivateInstance( hs( L"Windows.Data.Xml.Dom.XmlDocument" ), (IInspectable **)&doc );
    if (!notifier || !doc || !(io = qi( doc, &p_IID_IXmlDocumentIO ))) { printf( "no notifier\n" ); return 1; }
    hr = SLOT( io, 6, hstr_fn )( io, hs( xml ) );
    SLOT( factory, 6, obj_obj_fn )( factory, doc, &toast );
    if (FAILED(hr) || !toast) { printf( "no toast %08lx\n", hr ); return 1; }
    SLOT( toast, 11, add_fn )( toast, &on_activated, &token );
    SLOT( toast, 9, add_fn )( toast, &on_dismissed, &token );
    if (argc >= 8 && (toast2 = qi( toast, &p_IID_IToastNotification2 )))
    {
        SLOT( toast2, 6, hstr_fn )( toast2, hs( argv[7] ) );   /* its tag */
        release( toast2 );
    }
    hr = SLOT( notifier, 6, obj_fn )( notifier, toast );
    if (argc >= 9 && (xml = read_file( argv[8] )))
    {
        /* a second one with the same tag: it replaces the first */
        void *doc2 = NULL, *second = NULL;
        Sleep( 1000 );
        RoActivateInstance( hs( L"Windows.Data.Xml.Dom.XmlDocument" ), (IInspectable **)&doc2 );
        if (doc2 && (io = qi( doc2, &p_IID_IXmlDocumentIO )) && SUCCEEDED(SLOT( io, 6, hstr_fn )( io, hs( xml ) )))
            SLOT( factory, 6, obj_obj_fn )( factory, doc2, &second );
        if (second && (toast2 = qi( second, &p_IID_IToastNotification2 )))
        {
            SLOT( toast2, 6, hstr_fn )( toast2, hs( argv[7] ) );
            release( toast2 );
            SLOT( second, 11, add_fn )( second, &on_activated, &token );
            SLOT( second, 9, add_fn )( second, &on_dismissed, &token );
            hr = SLOT( notifier, 6, obj_fn )( notifier, second );
        }
        else hr = E_FAIL;
    }
    Sleep( 1500 );
    printf( "show=%08lx drawn=%d\n", hr, own_toasts() );

    start = GetTickCount();
    if (hide)
    {
        if (WaitForSingleObject( event_fired, hide ) == WAIT_TIMEOUT) SLOT( notifier, 7, obj_fn )( notifier, toast );
        else SetEvent( event_fired );
    }
    if (WaitForSingleObject( event_fired, seconds * 1000 - min( seconds * 1000, GetTickCount() - start ) ) == WAIT_OBJECT_0)
        printf( "%s\n", result );
    else printf( "nothing\n" );
    return 0;
}
