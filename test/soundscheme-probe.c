/* soundscheme-probe: the sound scheme as Windows programs' system sounds use it
 * (patches/sg/8652), for test/soundscheme-gate.sh.
 *
 *   soundscheme-probe play ALIAS   PlaySound(ALIAS, SND_ALIAS | SND_NODEFAULT | SND_SYNC): play=0|1
 *   soundscheme-probe beep TYPE    MessageBeep(TYPE) (hex, 0x30 MB_ICONEXCLAMATION ...), then waits
 *   soundscheme-probe msgbox TYPE  a message box with icon TYPE, closed after a second
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <windows.h>
#include <mmsystem.h>
#include <stdio.h>

static DWORD WINAPI closer(void *arg)
{
    HWND w = NULL;
    int i;
    for (i = 0; i < 50 && !(w = FindWindowW(NULL, L"soundscheme")); i++) Sleep(100);
    Sleep(1000);
    if (w) PostMessageW(w, WM_COMMAND, IDOK, 0);
    return 0;
}

int wmain(int argc, WCHAR **argv)
{
    if (argc < 3) return 2;
    if (!lstrcmpW(argv[1], L"play")) {
        printf("play=%d\n", PlaySoundW(argv[2], NULL, SND_ALIAS | SND_NODEFAULT | SND_SYNC) ? 1 : 0);
        return 0;
    }
    if (!lstrcmpW(argv[1], L"beep")) {
        printf("beep=%d\n", MessageBeep(wcstoul(argv[2], NULL, 16)) ? 1 : 0);
        fflush(stdout);
        Sleep(2000);
        return 0;
    }
    if (!lstrcmpW(argv[1], L"msgbox")) {
        CreateThread(NULL, 0, closer, NULL, 0, NULL);
        printf("msgbox=%d\n", MessageBoxW(NULL, L"The sound scheme", L"soundscheme", MB_OK | wcstoul(argv[2], NULL, 16)));
        fflush(stdout);
        Sleep(1500);
        return 0;
    }
    return 2;
}
