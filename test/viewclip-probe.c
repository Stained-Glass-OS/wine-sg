/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* viewclip-probe (test/viewclip-gate.sh): the Windows clipboard's text from, or to, a UTF-8 file.
 *   set FILE       the file's text on the clipboard (the data itself)
 *   get FILE       the clipboard's text into the file; "(none)" when there is no text
 *   promise FILE   text promised only (delayed rendering); stays 4 s, then writes how often it
 *                  was asked to render into the file
 *   size FILE      the number of characters of the clipboard's text into the file
 *   manager FILE   whether the station's clipboard manager window is there and answers */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int rendered;

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_RENDERFORMAT) {
        HANDLE h = GlobalAlloc(GMEM_MOVEABLE, 8 * sizeof(WCHAR));
        memcpy(GlobalLock(h), L"promise", 8 * sizeof(WCHAR)); GlobalUnlock(h);
        SetClipboardData(CF_UNICODETEXT, h);
        rendered++;
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int main(int argc, char **argv)
{
    static char buf[65536];
    WCHAR *w; HANDLE h; FILE *f; int n; size_t r;
    if (argc != 3) return 2;
    if (!strcmp(argv[1], "set")) {
        char *big; long len;
        if (!(f = fopen(argv[2], "rb"))) return 2;
        fseek(f, 0, SEEK_END); len = ftell(f); fseek(f, 0, SEEK_SET);
        big = malloc(len + 1); r = fread(big, 1, len, f); big[r] = 0; fclose(f);
        w = malloc((r + 1) * sizeof(WCHAR));
        n = MultiByteToWideChar(CP_UTF8, 0, big, -1, w, r + 1);
        if (!OpenClipboard(NULL)) return 1;
        EmptyClipboard();
        h = GlobalAlloc(GMEM_MOVEABLE, n * sizeof(WCHAR));
        memcpy(GlobalLock(h), w, n * sizeof(WCHAR)); GlobalUnlock(h);
        SetClipboardData(CF_UNICODETEXT, h);
        CloseClipboard();
        Sleep(1500);
        return 0;
    }
    if (!strcmp(argv[1], "promise")) {
        WNDCLASSW wc = { 0 }; HWND hwnd; MSG msg; DWORD end = GetTickCount() + 4000;
        wc.lpfnWndProc = proc; wc.lpszClassName = L"viewclip-promise"; wc.hInstance = GetModuleHandleW(NULL);
        RegisterClassW(&wc);
        hwnd = CreateWindowW(L"viewclip-promise", L"", 0, 0, 0, 10, 10, NULL, NULL, wc.hInstance, NULL);
        if (!OpenClipboard(hwnd)) return 1;
        EmptyClipboard();
        SetClipboardData(CF_UNICODETEXT, NULL);
        CloseClipboard();
        while (GetTickCount() < end) {
            while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
            Sleep(20);
        }
        if (!(f = fopen(argv[2], "wb"))) return 1;
        fprintf(f, "%d", rendered); fclose(f);
        return 0;
    }
    if (!strcmp(argv[1], "manager")) {
        /* does the station's clipboard manager (explorer's thread) answer? */
        HWND hwnd = FindWindowW(L"__wine_clipboard_manager", NULL); DWORD_PTR res;
        if (!(f = fopen(argv[2], "wb"))) return 1;
        if (!hwnd) fputs("no window", f);
        else fputs(SendMessageTimeoutW(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 2000, &res) ? "answers" : "hung", f);
        fclose(f);
        return 0;
    }
    if (!OpenClipboard(NULL)) return 1;
    h = GetClipboardData(CF_UNICODETEXT);
    if (!(f = fopen(argv[2], "wb"))) { CloseClipboard(); return 1; }
    if (!h) fputs("(none)", f);
    else if (!strcmp(argv[1], "size")) { fprintf(f, "%d", lstrlenW(GlobalLock(h))); GlobalUnlock(h); }
    else {
        WideCharToMultiByte(CP_UTF8, 0, GlobalLock(h), -1, buf, sizeof(buf), NULL, NULL); GlobalUnlock(h);
        fputs(buf, f);
    }
    fclose(f);
    CloseClipboard();
    return 0;
}
