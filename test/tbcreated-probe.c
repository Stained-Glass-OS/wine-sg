/* tbcreated-probe: for tbcreated-gate.sh (wine-sg 8883, GitHub #38). A
 * program with a notification-area icon that, as Windows programs do, adds
 * it again when the taskbar says "TaskbarCreated". Prints "ADDED <ok>",
 * then for each TaskbarCreated "READDED <ok>", then every second
 * "RECT <ok>" (whether the shell knows the icon's place). Runs until killed.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

static UINT taskbar_created;
static HWND owner;

static BOOL add(void)
{
    NOTIFYICONDATAW nid = { sizeof(nid) };
    nid.hWnd = owner; nid.uID = 1; nid.uFlags = NIF_ICON | NIF_TIP;
    nid.hIcon = LoadIconW( NULL, (const WCHAR *)IDI_APPLICATION );
    lstrcpyW( nid.szTip, L"tbcreated probe" );
    return Shell_NotifyIconW( NIM_ADD, &nid );
}

static LRESULT CALLBACK proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == taskbar_created && taskbar_created)
    {
        printf( "READDED %d\n", add() );
        fflush( stdout );
        return 0;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

int main( void )
{
    WNDCLASSW wc = { 0 };
    MSG msg;
    taskbar_created = RegisterWindowMessageW( L"TaskbarCreated" );
    wc.lpfnWndProc = proc; wc.lpszClassName = L"tbcreated_probe";
    RegisterClassW( &wc );
    owner = CreateWindowW( L"tbcreated_probe", L"tbcreated probe", WS_OVERLAPPED, 0, 0, 10, 10, NULL, NULL, NULL, NULL );
    printf( "ADDED %d\n", add() );
    fflush( stdout );
    SetTimer( owner, 1, 1000, NULL );
    while (GetMessageW( &msg, NULL, 0, 0 ))
    {
        if (msg.message == WM_TIMER)
        {
            NOTIFYICONIDENTIFIER nii = { sizeof(nii) };
            RECT r;
            nii.hWnd = owner; nii.uID = 1;
            printf( "RECT %d\n", Shell_NotifyIconGetRect( &nii, &r ) == S_OK );
            fflush( stdout );
        }
        DispatchMessageW( &msg );
    }
    return 0;
}
