/* uspdx-probe.c (wine-sg 8350): ScriptStringAnalyse's piDx -- the width the caller wants for each
 * character -- places the glyphs, as mintty (Git Bash) relies on to keep a terminal's characters in their
 * cells; Wine ignored it, so a synthesized bold one pixel wider than its cell ran on past it and its last
 * characters were cut off. Prints what it sees and "RESULT: PASS|FAIL". */
#include <windows.h>
#include <usp10.h>
#include <stdio.h>

static int fails;
static void check(BOOL ok, const char *what) { printf("%s  %s\n", ok ? "PASS" : "FAIL", what); if (!ok) fails++; }

/* the rightmost column with ink in a 32bpp DIB of width w, height h */
static int ink_right(const DWORD *bits, int w, int h)
{
    int x, y;
    for (x = w - 1; x >= 0; x--) for (y = 0; y < h; y++) if ((bits[y * w + x] & 0xffffff) != 0xffffff) return x;
    return -1;
}

static void run(const WCHAR *face, LONG weight)
{
    static const WCHAR text[] = L"alice@stained-glass";
    int len = lstrlenW(text), dx[64], i, cell = 9, x3 = -1, ink, natural;
    BITMAPINFO bi = {{ sizeof(BITMAPINFOHEADER), 400, -30, 1, 32, BI_RGB }};
    DWORD *bits;
    HDC dc = CreateCompatibleDC(0);
    HBITMAP bm = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, (void **)&bits, NULL, 0);
    HFONT font = CreateFontW(-15, 0, 0, 0, weight, 0, 0, 0, DEFAULT_CHARSET, 0, 0, NONANTIALIASED_QUALITY, FIXED_PITCH, face);
    SCRIPT_STRING_ANALYSIS ssa;
    const SIZE *size;
    char what[200];
    HRESULT hr;
    SIZE ext;

    SelectObject(dc, bm);
    SelectObject(dc, font);
    GetTextExtentPoint32W(dc, text, len, &ext);
    natural = ext.cx;
    for (i = 0; i < len; i++) dx[i] = cell;
    hr = ScriptStringAnalyse(dc, text, len, 0, -1, SSA_GLYPHS | SSA_FALLBACK | SSA_LINK, MAXLONG, NULL, NULL, dx,
                             NULL, NULL, &ssa);
    sprintf(what, "%ls weight %ld: ScriptStringAnalyse hr %#lx (font's own width %d, asked %d)", face, weight, hr,
            natural, cell * len);
    check(hr == S_OK, what);
    if (hr != S_OK) return;
    size = ScriptString_pSize(ssa);
    sprintf(what, "%ls weight %ld: the string is as wide as asked: %ld == %d", face, weight, size ? size->cx : -1L, cell * len);
    check(size && size->cx == cell * len, what);
    ScriptStringCPtoX(ssa, 10, FALSE, &x3);
    sprintf(what, "%ls weight %ld: the 11th character starts at its cell: %d == %d", face, weight, x3, cell * 10);
    check(x3 == cell * 10, what);
    PatBlt(dc, 0, 0, 400, 30, WHITENESS);
    SetTextColor(dc, RGB(0, 0, 0));
    SetBkMode(dc, TRANSPARENT);
    ScriptStringOut(ssa, 0, 0, 0, NULL, 0, 0, FALSE);
    GdiFlush();
    ink = ink_right(bits, 400, 30);
    sprintf(what, "%ls weight %ld: drawn, the ink ends in the last cell: %d in %d..%d", face, weight, ink,
            cell * (len - 1), cell * len + 1);
    check(ink >= cell * (len - 1) && ink <= cell * len + 1, what);
    ScriptStringFree(&ssa);
    DeleteObject(font);
    DeleteObject(bm);
    DeleteDC(dc);
}

int main(void)
{
    /* Tahoma (Wine's own font, proportional): its natural widths are not the 9 px cells asked for */
    run(L"Tahoma", FW_NORMAL);
    run(L"Tahoma", FW_BOLD);
    printf("RESULT: %s\n", fails ? "FAIL" : "PASS");
    return fails != 0;
}
