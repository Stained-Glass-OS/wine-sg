/* names of clipboard formats (wine-sg 8992) */
#include <windows.h>
#include <stdio.h>
static int bad;
static void row(int ok, const char *t, int n, const WCHAR *s) { printf("%s  %s (%d '%ls')\n", ok ? "PASS" : "FAIL", t, n, s); if (!ok) bad = 1; }
int main(void)
{
    static const int sys[] = {CF_TEXT, CF_BITMAP, CF_DIB, CF_UNICODETEXT, CF_HDROP, CF_DIBV5, 0x300, 0xbfff};
    WCHAR b[300], want[300], t[80]; char a[300]; int i, n; UINT f;
    for (i = 0; i < 8; i++) {
        wcscpy(b, L"keep"); SetLastError(0xdeadbeef); n = GetClipboardFormatNameW(sys[i], b, 300);
        sprintf(a, "the system's format %d has no name", sys[i]); row(!n, a, n, b);
    }
    f = RegisterClipboardFormatW(L"UniformResourceLocatorW");
    n = GetClipboardFormatNameW(f, b, 24); row(n == 23 && !wcscmp(b, L"UniformResourceLocatorW"), "a name that just fits the buffer comes whole", n, b);
    n = GetClipboardFormatNameW(f, b, 40); row(n == 23, "a name longer than half the buffer comes whole", n, b);
    n = GetClipboardFormatNameW(f, b, 8); row(n == 7 && !wcscmp(b, L"Uniform"), "a short buffer gets what fits", n, b);
    wcscpy(b, L"keep"); n = GetClipboardFormatNameW(f, b, 0); row(!n && !wcscmp(b, L"keep"), "no room: nothing", n, b);
    for (i = 0; i < 200; i++) want[i] = 'a' + i % 26; want[200] = 0;
    f = RegisterClipboardFormatW(want);
    n = GetClipboardFormatNameW(f, b, 256); row(n == 200 && !wcscmp(b, want), "a name of 200 characters comes whole", n, b);
    n = GetClipboardFormatNameW(f, b, 300); row(n == 200, "a buffer above the longest name", n, b);
    n = GetClipboardFormatNameA(f, a, 256); MultiByteToWideChar(CP_ACP, 0, a, -1, t, 80); row(n == 200, "GetClipboardFormatNameA: whole", n, L"");
    printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad;
}
