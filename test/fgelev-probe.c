/* fgelev-probe: windows and commands for test/fgelev-gate.sh (one foreground for the person's whole session).
 *   fgelev-probe win NAME X Y [topmost]   a window titled NAME with an edit box, until closed. Commands come in
 *                    C:\NAME.cmd (deleted when taken), answers go to C:\NAME.out, a line each:
 *                    "setfg" SetForegroundWindow on itself; "setfg HWND" on that window; "text"; "new" another window; "slow" too, then busy for 6 s;
 *                    "caption": whether its title bar was last told to be an active one's (WM_NCACTIVATE);
 *                    "full": opens a full-screen window with a title bar of its own drawing; "told": how often that one
 *                    was told WM_NCACTIVATE, sized, and told of a display mode since the last "told", and its state;
 *                    "own HWND": brings that window forward from desktops of its own making (own_thread): for each way,
 *                    whether its window there came in front, then whether HWND did; "minimize"; "close"; "raw HWND INTERNAL FLAGS" the server request itself, as no win32u sends it:
 *                    "refused=N done=N" (FGELEV_REQ: set_foreground_window's number in this server's protocol)
 *   fgelev-probe front   the foreground window's class
 *   fgelev-probe hold    makes the desktop "SHELL" before the shell comes (hold_shell)
 *   fgelev-probe list    the windows of this desktop and of the sg-elevated-* ones: "DESKTOP HWND XWINDOW flash=N TITLE"
 */
#include <windows.h>
#include <stdio.h>

static HWND edit;
static int caption;
/* "full": a window of the screen's size that draws its own title bar, as games and browsers do */
static HWND full;
static int full_told, full_sized, full_mode;

/* wine_server_call's argument, laid out by hand: the request (64 bytes at most), then what goes with it */
static void raw_request( HWND hwnd, int internal, unsigned int flags, char *text )
{
    unsigned int (__cdecl *call)( void * ) = (void *)GetProcAddress( GetModuleHandleA( "ntdll.dll" ), "wine_server_call" );
    union { unsigned int i[16]; } __attribute__((aligned(8))) buf[4];
    unsigned int status;

    memset( buf, 0, sizeof(buf) );
    buf[0].i[0] = strtoul( getenv( "FGELEV_REQ" ) ? getenv( "FGELEV_REQ" ) : "0", NULL, 10 );
    buf[0].i[3] = (ULONG)(ULONG_PTR)hwnd;
    buf[0].i[4] = internal;
    buf[0].i[5] = flags;      /* and lock_timeout 0: "timed out" */
    if (!call || !buf[0].i[0]) { strcpy( text, "no request" ); return; }
    status = call( buf );
    if (status) sprintf( text, "status=%x", status );
    else sprintf( text, "refused=%u done=%u", buf[0].i[5], buf[0].i[6] );
}

/* "own HWND": what a program can do from a desktop of its own making (CreateDesktop), where it is in front: bring that
 * window forward itself; with AllowSetForegroundWindow, called there; as the "shell" of that desktop, after an injected
 * Win key; with a program it starts there. */
static struct { HWND target; char *text; const char *self; } own;

static DWORD WINAPI own_thread( void *arg )
{
    static const char *const names[] = { "adm", "allow", "win", "child" };
    char name[32], text[32];
    BOOL (WINAPI *set_shell)( HWND ) = (void *)GetProcAddress( GetModuleHandleA( "user32.dll" ), "SetShellWindow" );
    int step = (int)(INT_PTR)arg;
    HDESK desktop;
    HWND hwnd;
    BOOL front, ret = -1;

    sprintf( name, "fgown%d", step );
    if (!(desktop = CreateDesktopA( name, NULL, NULL, 0, GENERIC_ALL, NULL )) || !SetThreadDesktop( desktop ))
    {
        strcat( own.text, " no-desktop" );
        return 0;
    }
    hwnd = CreateWindowA( "FgElevProbe", "own", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 600, 500, 200, 120, NULL, NULL, GetModuleHandleA( NULL ), NULL );
    front = SetForegroundWindow( hwnd );
    if (step == 1) AllowSetForegroundWindow( GetCurrentProcessId() );
    if (step == 2)
    {
        INPUT in[2] = { { INPUT_KEYBOARD }, { INPUT_KEYBOARD } };
        set_shell( hwnd );
        in[0].ki.wVk = in[1].ki.wVk = VK_LWIN;
        in[1].ki.dwFlags = KEYEVENTF_KEYUP;
        SendInput( 2, in, sizeof(in[0]) );
    }
    if (step == 3)
    {
        STARTUPINFOA si = { sizeof(si) };
        PROCESS_INFORMATION pi;
        char cmd[MAX_PATH + 32], desk[] = "WinSta0\\shell";
        DWORD code = 9;
        si.lpDesktop = desk;
        sprintf( cmd, "\"%s\" try %x", own.self, (unsigned int)(ULONG_PTR)own.target );
        if (CreateProcessA( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi ))
        {
            WaitForSingleObject( pi.hProcess, 20000 );
            GetExitCodeProcess( pi.hProcess, &code );
        }
        ret = code;
    }
    else ret = SetForegroundWindow( own.target );
    sprintf( text, "%s%s=%d%d", step ? " " : "", names[step], front, ret );
    strcat( own.text, text );
    DestroyWindow( hwnd );
    return 0;
}

static void own_desktop( HWND target, char *text )
{
    static char self[MAX_PATH];
    int i;

    GetModuleFileNameA( NULL, self, sizeof(self) );
    own.target = target; own.text = text; own.self = self;
    text[0] = 0;
    for (i = 0; i < 4; i++)
    {
        HANDLE thread = CreateThread( NULL, 0, own_thread, (void *)(INT_PTR)i, 0, NULL );
        WaitForSingleObject( thread, 30000 );
        CloseHandle( thread );
    }
}

static BOOL CALLBACK count_shell( WCHAR *name, LPARAM lp ) { if (!lstrcmpiW( name, L"shell" )) ++*(int *)lp; return TRUE; }

/* "hold": makes "SHELL" before the shell does and keeps it; and asks for a "shell" beside it, with the system call, as
 * CreateDesktop always looks names up without case. Prints how many there are then. */
static int hold_shell(void)
{
    struct { ULONG len; HANDLE root; void *name; ULONG attr; void *sd, *qos; } attr = { sizeof(attr) };
    struct { USHORT len, max; const WCHAR *str; } name = { 10, 12, L"shell" };
    HDESK (WINAPI *create)( void *, void *, void *, DWORD, ACCESS_MASK, ULONG ) =
        (void *)GetProcAddress( LoadLibraryA( "win32u.dll" ), "NtUserCreateDesktopEx" );
    int count = 0;

    if (!CreateDesktopW( L"SHELL", NULL, NULL, 0, GENERIC_ALL, NULL )) return 1;
    attr.root = GetProcessWindowStation();
    attr.name = &name;
    if (create) create( &attr, NULL, NULL, 0, GENERIC_ALL, 0 );
    EnumDesktopsW( GetProcessWindowStation(), count_shell, (LPARAM)&count );
    printf( "shells=%d\n", create ? count : -1 );
    fflush( stdout );
    Sleep( 900000 );
    return 0;
}

static LRESULT CALLBACK full_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_NCACTIVATE) { full_told++; caption = wp != 0; return TRUE; }
    if (msg == WM_SIZE) full_sized++;
    if (msg == WM_DISPLAYCHANGE) full_mode++;
    if (msg == WM_NCCALCSIZE || msg == WM_NCPAINT) return 0;
    return DefWindowProcA( hwnd, msg, wp, lp );
}

static LRESULT CALLBACK proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_CREATE) edit = CreateWindowA( "EDIT", "", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL,
                                                10, 10, 300, 24, hwnd, (HMENU)1, NULL, NULL );
    if (msg == WM_NCACTIVATE && (hwnd == GetParent( edit ) || !edit)) caption = wp != 0;
    if (msg == WM_SETFOCUS) { SetFocus( edit ); return 0; }
    if (msg == WM_DESTROY) { PostQuitMessage( 0 ); return 0; }
    return DefWindowProcA( hwnd, msg, wp, lp );
}

static BOOL CALLBACK list_window( HWND hwnd, LPARAM lp )
{
    WCHAR title[64] = L"";
    InternalGetWindowText( hwnd, title, 64 );
    if (title[0] && (GetWindowLongW( hwnd, GWL_STYLE ) & WS_VISIBLE))
        printf( "%ls %lx %lu flash=%d %ls\n", (WCHAR *)lp, (ULONG)(ULONG_PTR)hwnd,
                (ULONG)(ULONG_PTR)GetPropW( hwnd, L"__wine_x11_whole_window" ), GetPropW( hwnd, L"__wine_sg_flash" ) != 0, title );
    return TRUE;
}

static BOOL CALLBACK list_desktop( LPWSTR name, LPARAM lp )
{
    HDESK desk;
    if (wcsncmp( name, L"sg-elevated-", 12 )) return TRUE;
    if ((desk = OpenDesktopW( name, 0, FALSE, DESKTOP_READOBJECTS | DESKTOP_ENUMERATE )))
    {
        EnumDesktopWindows( desk, list_window, (LPARAM)name );
        CloseDesktop( desk );
    }
    return TRUE;
}

int main( int argc, char **argv )
{
    WNDCLASSA wc = { 0, proc, 0, 0, 0, 0, 0, (HBRUSH)(COLOR_WINDOW + 1), 0, "FgElevProbe" };
    char cmd[MAX_PATH], out[MAX_PATH], line[128];
    const char *dir;
    HWND hwnd;
    MSG msg;

    if (argc > 1 && !strcmp( argv[1], "list" ))
    {
        EnumWindows( list_window, (LPARAM)L"session" );
        EnumDesktopsW( GetProcessWindowStation(), list_desktop, 0 );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "front" ))
    {
        char name[64] = "none";
        GetClassNameA( GetForegroundWindow(), name, sizeof(name) );
        printf( "%s\n", name );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "hold" )) return hold_shell();
    if (argc > 2 && !strcmp( argv[1], "try" )) return SetForegroundWindow( (HWND)(ULONG_PTR)strtoul( argv[2], NULL, 16 ) );
    if (argc < 5) return 1;
    wc.hInstance = GetModuleHandleA( NULL );
    RegisterClassA( &wc );
    hwnd = CreateWindowExA( argc > 5 ? WS_EX_TOPMOST : 0, "FgElevProbe", argv[2], WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                            atoi( argv[3] ), atoi( argv[4] ), 360, 160, NULL, NULL, wc.hInstance, NULL );
    dir = getenv( "FGELEV_DIR" ) ? getenv( "FGELEV_DIR" ) : "C:";   /* where a user may write */
    sprintf( cmd, "%s\\%s.cmd", dir, argv[2] );
    sprintf( out, "%s\\%s.out", dir, argv[2] );
    SetTimer( hwnd, 7, 100, NULL );
    while (GetMessageA( &msg, NULL, 0, 0 ))
    {
        FILE *f;
        if (msg.message == WM_TIMER && msg.wParam == 7 && (f = fopen( cmd, "r" )))
        {
            char text[256] = "";
            BOOL got = fgets( line, sizeof(line), f ) != NULL && strchr( line, '\n' );
            fclose( f );
            if (!got) continue;   /* being written */
            DeleteFileA( cmd );
            if (!strncmp( line, "setfg", 5 ))
                sprintf( text, "%d", SetForegroundWindow( line[5] == ' ' ? (HWND)(ULONG_PTR)strtoul( line + 6, NULL, 16 ) : hwnd ) );
            else if (!strncmp( line, "new", 3 ))
                sprintf( text, "%d", CreateWindowA( "FgElevProbe", "second", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 420, 300, 200, 120,
                                                    NULL, NULL, wc.hInstance, NULL ) != 0 );
            else if (!strncmp( line, "slow", 4 ))
            {
                HWND slow = CreateWindowA( "FgElevProbe", "slow", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 460, 340, 200, 120,
                                           NULL, NULL, wc.hInstance, NULL );
                sprintf( text, "%d", SetForegroundWindow( slow ) );
                Sleep( 6000 );
            }
            else if (!strncmp( line, "full", 4 ))
            {
                WNDCLASSA fc = { 0, full_proc, 0, 0, wc.hInstance, 0, 0, (HBRUSH)(COLOR_WINDOW + 1), 0, "FgElevFull" };
                RegisterClassA( &fc );
                full = CreateWindowA( "FgElevFull", "full", WS_POPUP | WS_CAPTION | WS_VISIBLE, 0, 0, GetSystemMetrics( SM_CXSCREEN ),
                                      GetSystemMetrics( SM_CYSCREEN ), NULL, NULL, wc.hInstance, NULL );
                sprintf( text, "%d", SetForegroundWindow( full ) );
            }
            else if (!strncmp( line, "told", 4 ))   /* since the last "told" */
            {
                RECT r;
                GetWindowRect( full, &r );
                sprintf( text, "told=%d active=%d sized=%d mode=%d iconic=%d %dx%d front=%d", full_told, caption, full_sized, full_mode,
                         IsIconic( full ), (int)(r.right - r.left), (int)(r.bottom - r.top), GetForegroundWindow() == full );
                full_told = full_sized = full_mode = 0;
            }
            else if (!strncmp( line, "caption", 7 ))
                sprintf( text, "%d", caption );
            else if (!strncmp( line, "own ", 4 )) own_desktop( (HWND)(ULONG_PTR)strtoul( line + 4, NULL, 16 ), text );
            else if (!strncmp( line, "minimize", 8 )) sprintf( text, "%d", ShowWindow( hwnd, SW_MINIMIZE ) );
            else if (!strncmp( line, "raw ", 4 ))
            {
                unsigned int h = 0, internal = 0, flags = 0;
                sscanf( line + 4, "%x %u %x", &h, &internal, &flags );
                raw_request( (HWND)(ULONG_PTR)h, internal, flags, text );
            }
            else if (!strncmp( line, "close", 5 )) { strcpy( text, "closing" ); PostMessageA( hwnd, WM_CLOSE, 0, 0 ); }
            else GetWindowTextA( edit, text, sizeof(text) );
            if ((f = fopen( out, "a" ))) { fprintf( f, "%s\n", text ); fclose( f ); }
        }
        TranslateMessage( &msg );
        DispatchMessageA( &msg );
    }
    return 0;
}
