/* focusassist-probe AUMID SCENARIO TITLE: shows one toast (scenario "none" for an ordinary one) and
 * prints "shown=1" if it came on screen within 3 s, "shown=0" if not (test/focusassist-gate.sh).
 * "focusassist-probe balloon TITLE": a notification-area balloon instead; prints "balloon=1" when its
 * window came. */
#include <windows.h>
#include <initguid.h>
#include <roapi.h>
#include <winstring.h>
#include <shellapi.h>
#include <stdio.h>

#define SLOT(obj, n, type) ((type)((*(void ***)(obj))[n]))
DEFINE_GUID(p_IID_IToastNotificationManagerStatics, 0x50ac103f, 0xd235, 0x4598, 0xbb, 0xef, 0x98, 0xfe, 0x4d, 0x1a, 0x3a, 0xd4);
DEFINE_GUID(p_IID_IToastNotificationFactory, 0x04124b20, 0x82c6, 0x4229, 0xb1, 0x09, 0xfd, 0x9e, 0xd4, 0x66, 0x2b, 0x53);
DEFINE_GUID(p_IID_IXmlDocumentIO, 0x6cd0e74e, 0xee65, 0x4489, 0x9e, 0xbf, 0xca, 0x43, 0xe8, 0x7b, 0xa6, 0x37);
typedef HRESULT (WINAPI *qi_fn)( void *, REFIID, void ** );
typedef HRESULT (WINAPI *hstr_fn)( void *, HSTRING );
typedef HRESULT (WINAPI *hstr_obj_fn)( void *, HSTRING, void ** );
typedef HRESULT (WINAPI *obj_obj_fn)( void *, void *, void ** );
typedef HRESULT (WINAPI *obj_fn)( void *, void * );

static HSTRING hs( const WCHAR *s ) { HSTRING r = NULL; WindowsCreateString( s, wcslen( s ), &r ); return r; }

static BOOL CALLBACK find_tooltip( HWND hwnd, LPARAM lp )
{
    WCHAR cls[64];
    GetClassNameW( hwnd, cls, 64 );
    if (!lstrcmpiW( cls, L"tooltips_class32" ) && IsWindowVisible( hwnd ) && (GetWindowLongW( hwnd, GWL_STYLE ) & 0x40 /* TTS_BALLOON */))
        *(BOOL *)lp = TRUE;
    return TRUE;
}

int wmain( int argc, WCHAR **argv )
{
    void *manager = NULL, *factory = NULL, *notifier = NULL, *doc = NULL, *io = NULL, *toast = NULL;
    WCHAR xml[512];
    HWND hwnd = NULL;
    DWORD end;

    if (argc >= 3 && !lstrcmpW( argv[1], L"balloon" ))
    {
        NOTIFYICONDATAW nid = { sizeof(nid) };
        BOOL seen = FALSE;
        nid.hWnd = CreateWindowW( L"STATIC", L"probe", 0, 0, 0, 0, 0, NULL, NULL, NULL, NULL );
        nid.uID = 1;
        nid.uFlags = NIF_ICON | NIF_TIP;
        nid.hIcon = LoadIconW( NULL, (const WCHAR *)IDI_INFORMATION );
        lstrcpyW( nid.szTip, L"Focus Probe" );
        Shell_NotifyIconW( NIM_ADD, &nid );
        nid.uFlags = NIF_INFO;
        lstrcpynW( nid.szInfoTitle, argv[2], 64 );
        lstrcpyW( nid.szInfo, L"A balloon." );
        Shell_NotifyIconW( NIM_MODIFY, &nid );
        for (end = GetTickCount() + 4000; !seen && GetTickCount() < end; Sleep( 100 )) EnumWindows( find_tooltip, (LPARAM)&seen );
        printf( "balloon=%d\n", seen );
        Shell_NotifyIconW( NIM_DELETE, &nid );
        return 0;
    }
    if (argc < 4) return 2;
    RoInitialize( RO_INIT_MULTITHREADED );
    RoGetActivationFactory( hs( L"Windows.UI.Notifications.ToastNotificationManager" ), &p_IID_IToastNotificationManagerStatics, &manager );
    RoGetActivationFactory( hs( L"Windows.UI.Notifications.ToastNotification" ), &p_IID_IToastNotificationFactory, &factory );
    if (!manager || !factory) { printf( "no-toasts\n" ); return 1; }
    SLOT( manager, 7, hstr_obj_fn )( manager, hs( argv[1] ), &notifier );
    swprintf( xml, ARRAYSIZE(xml), L"<toast%ls%ls%ls><visual><binding template=\"ToastGeneric\"><text>%ls</text><text>body</text></binding></visual></toast>",
              lstrcmpW( argv[2], L"none" ) ? L" scenario=\"" : L"", lstrcmpW( argv[2], L"none" ) ? argv[2] : L"",
              lstrcmpW( argv[2], L"none" ) ? L"\"" : L"", argv[3] );
    RoActivateInstance( hs( L"Windows.Data.Xml.Dom.XmlDocument" ), (IInspectable **)&doc );
    SLOT( doc, 0, qi_fn )( doc, &p_IID_IXmlDocumentIO, &io );
    SLOT( io, 6, hstr_fn )( io, hs( xml ) );
    SLOT( factory, 6, obj_obj_fn )( factory, doc, &toast );
    SLOT( notifier, 6, obj_fn )( notifier, toast );
    for (end = GetTickCount() + 3000; GetTickCount() < end; Sleep( 100 ))
        if ((hwnd = FindWindowW( L"WineToastNotification", argv[3] )) && IsWindowVisible( hwnd )) break;
    printf( "shown=%d\n", hwnd && IsWindowVisible( hwnd ) );
    return 0;
}
