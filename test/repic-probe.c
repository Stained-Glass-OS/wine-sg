/* a new rich edit control takes a picture and is closed again (wine-sg 8959) */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <richedit.h>

#define INITGUID
#include <initguid.h>
#include <richole.h>
#include <stdio.h>
static const char *data; static size_t left;
static DWORD CALLBACK in(DWORD_PTR c, BYTE *b, LONG n, LONG *r) { if ((size_t)n > left) n = left; memcpy(b, data, n); data += n; left -= n; *r = n; return 0; }
/* what a program used before and gave back */
static void dirty(void)
{
    static void *b[3000]; int n = 0, sz, i;
    for (sz = 512; sz < 12000; sz += 16) for (i = 0; i < 4 && n < 3000; i++) if ((b[n] = HeapAlloc(GetProcessHeap(), 0, sz))) memset(b[n++], 0x5a, sz);
    while (n) HeapFree(GetProcessHeap(), 0, b[--n]);
}
int main(void)
{
    char rtf[4096], *p = rtf; BITMAPINFOHEADER bi = {40, 2, 2, 1, 24}; BYTE *q = (BYTE *)&bi; int i, bad = 0, k;
    LoadLibraryA("riched20.dll"); LoadLibraryA("msftedit.dll");
    p += sprintf(p, "{\\rtf1\\ansi One {\\pict\\dibitmap0\\picw2\\pich2\\picwgoal300\\pichgoal300 "); for (i = 0; i < 40; i++) p += sprintf(p, "%02x", q[i]); for (i = 0; i < 16; i++) p += sprintf(p, "80"); p += sprintf(p, "} two\\par}");
    for (k = 0; k < 6; k++) {
        const char *cls = k & 1 ? "RICHEDIT50W" : "RichEdit20W"; EDITSTREAM es = {0, 0, in}; IRichEditOle *ole = 0; LONG n = -1;
        HWND h = (dirty(), (HWND)0);
        h = CreateWindowExA(0, cls, "", WS_POPUP | ES_MULTILINE, 0, 0, 300, 200, 0, 0, 0, 0);
        data = rtf; left = strlen(rtf); SendMessageA(h, EM_STREAMIN, SF_RTF, (LPARAM)&es);
        if (SendMessageA(h, EM_GETOLEINTERFACE, 0, (LPARAM)&ole) && ole) { n = ole->lpVtbl->GetObjectCount(ole); ole->lpVtbl->Release(ole); }
        if (!DestroyWindow(h)) n = -2; if (n != 1) bad = 1;
        printf("%s  %s %d: a document with a picture opens (pictures: %ld)\n", n == 1 ? "PASS" : "FAIL", cls, k, n); fflush(stdout);
    }
    for (k = 0; k < 4; k++) {
        const char *cls = k & 1 ? "RICHEDIT50W" : "RichEdit20W"; IRichEditOle *ole = 0; LONG n = -1; DWORD m, j; HGLOBAL g; BYTE *d;
        HWND h = (dirty(), (HWND)0);
        h = CreateWindowExA(0, cls, "", WS_POPUP | ES_MULTILINE, 0, 0, 300, 200, 0, 0, 0, 0);
        m = SendMessageA(h, EM_GETMARGINS, 0, 0); if (m) bad = 1;
        printf("%s  %s %d: a new one has no margins (%#lx)\n", m ? "FAIL" : "PASS", cls, k, m);
        g = GlobalAlloc(GMEM_MOVEABLE, 56); d = GlobalLock(g); memcpy(d, &bi, 40); memset(d + 40, 0x80, 16); GlobalUnlock(g);
        for (j = 0; j < 50 && !OpenClipboard(h); j++) Sleep(100);
        EmptyClipboard(); SetClipboardData(CF_DIB, g); CloseClipboard();
        SendMessageA(h, WM_PASTE, 0, 0);
        if (SendMessageA(h, EM_GETOLEINTERFACE, 0, (LPARAM)&ole) && ole) { n = ole->lpVtbl->GetObjectCount(ole); ole->lpVtbl->Release(ole); }
        DestroyWindow(h); if (n != 1) bad = 1;
        printf("%s  %s %d: a picture is pasted (pictures: %ld)\n", n == 1 ? "PASS" : "FAIL", cls, k, n); fflush(stdout);
    }
    printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad;
}
