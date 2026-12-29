/* jumpfg-probe: a program with a Jump List, for test/jumpfg-gate.sh. Without arguments: a window "JumpMain", its two
 * documents on its list. With a document: a window with that document's name, two seconds after it started. */
#include <windows.h>
#include <shlobj.h>

int wmain( int argc, WCHAR **argv )
{
    WNDCLASSW wc = { 0, DefWindowProcW, 0, 0, GetModuleHandleW( NULL ), 0, 0, (HBRUSH)(COLOR_WINDOW + 1), 0, L"JumpFg" };
    MSG msg;

    CoInitialize( NULL );
    RegisterClassW( &wc );
    if (argc < 2)
    {
        SHAddToRecentDocs( SHARD_PATHW, L"C:\\t\\first.jfg" );
        Sleep( 50 );
        SHAddToRecentDocs( SHARD_PATHW, L"C:\\t\\second.jfg" );
        CreateWindowW( L"JumpFg", L"JumpMain", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 60, 60, 300, 200, NULL, NULL, wc.hInstance, NULL );
    }
    else
    {
        Sleep( 2000 );
        CreateWindowW( L"JumpFg", wcsrchr( argv[1], '\\' ) + 1, WS_OVERLAPPEDWINDOW | WS_VISIBLE, 200, 300, 300, 200, NULL, NULL, wc.hInstance, NULL );
    }
    while (GetMessageW( &msg, NULL, 0, 0 )) DispatchMessageW( &msg );
    return 0;
}
