/* Input stays in order behind a low-level hook (test/hookorder-gate.sh):
 *   hookorder-probe.exe hook MS   a WH_KEYBOARD_LL hook that takes MS milliseconds over each key (as a
 *                                 busy shell's hook may); prints hook_ready=1, then "hook vk=.. up=.."
 *   hookorder-probe.exe target    a window (sghookorder-target) that prints, for each left button press,
 *                                 "down ctrl=<MK_CONTROL> shift=<MK_SHIFT> keyctrl=<GetKeyState> keyshift=.."
 * Both run until C:\stop exists. */
#include <windows.h>
#include <stdio.h>

static DWORD hook_ms;

static LRESULT CALLBACK ll_proc( int code, WPARAM wp, LPARAM lp )
{
    if (code == HC_ACTION)
    {
        const KBDLLHOOKSTRUCT *k = (const KBDLLHOOKSTRUCT *)lp;
        Sleep( hook_ms );
        printf( "hook vk=0x%02lx up=%d\n", k->vkCode, (k->flags & LLKHF_UP) ? 1 : 0 );
        fflush( stdout );
    }
    return CallNextHookEx( NULL, code, wp, lp );
}

static LRESULT CALLBACK wnd_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_LBUTTONDOWN)
    {
        printf( "down ctrl=%d shift=%d keyctrl=%d keyshift=%d\n", (wp & MK_CONTROL) ? 1 : 0, (wp & MK_SHIFT) ? 1 : 0,
                GetKeyState( VK_CONTROL ) < 0, GetKeyState( VK_SHIFT ) < 0 );
        fflush( stdout );
        return 0;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static BOOL stop(void) { return GetFileAttributesW( L"C:\\stop" ) != INVALID_FILE_ATTRIBUTES; }

int main( int argc, char **argv )
{
    MSG msg;

    if (argc > 2 && !strcmp( argv[1], "hook" ))
    {
        HHOOK hook;
        hook_ms = atoi( argv[2] );
        if (!(hook = SetWindowsHookExW( WH_KEYBOARD_LL, ll_proc, GetModuleHandleW( NULL ), 0 )))
        {
            printf( "hook_ready=0 error=%lu\n", GetLastError() );
            return 1;
        }
        SetTimer( NULL, 1, 100, NULL );
        printf( "hook_ready=1\n" );
        fflush( stdout );
        while (!stop() && GetMessageW( &msg, NULL, 0, 0 )) DispatchMessageW( &msg );
        UnhookWindowsHookEx( hook );
        printf( "done=1\n" );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "target" ))
    {
        WNDCLASSW cls = { 0 };
        cls.lpfnWndProc = wnd_proc;
        cls.lpszClassName = L"sghookorder";
        cls.hCursor = LoadCursorW( NULL, (const WCHAR *)IDC_ARROW );
        cls.hbrBackground = GetStockObject( WHITE_BRUSH );
        RegisterClassW( &cls );
        CreateWindowW( cls.lpszClassName, L"sghookorder-target", WS_POPUP | WS_VISIBLE, 100, 100, 300, 200,
                       NULL, NULL, NULL, NULL );
        SetTimer( NULL, 1, 100, NULL );
        printf( "target_ready=1\n" );
        fflush( stdout );
        while (!stop() && GetMessageW( &msg, NULL, 0, 0 )) DispatchMessageW( &msg );
        printf( "done=1\n" );
        return 0;
    }
    printf( "usage: hookorder-probe.exe hook MS | target\n" );
    return 1;
}
