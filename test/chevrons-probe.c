/* chevrons-probe: comdlg32's expand/collapse button icons 577-580 load at the sizes programs ask for
 * (Rufus: LoadImage(comdlg32, 577/578, IMAGE_ICON, s16, s16) for its advanced-options toggles), draw
 * something, and down differs from up. Prints PASS/FAIL lines and RESULT. */
#include <windows.h>
#include <stdio.h>

static int failures;
static void ok(BOOL c, const char *what) { printf("%s  %s\n", c ? "PASS" : "FAIL", what); if (!c) failures++; }

/* the icon drawn on white at size s: count dark and coloured pixels, keep a copy of the pixels */
static int draw(HICON ic, int s, DWORD *px)
{
    BITMAPINFO bi = { { sizeof(BITMAPINFOHEADER), s, -s, 1, 32, BI_RGB } };
    void *bits; HDC dc = CreateCompatibleDC(NULL); HBITMAP bm = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, &bits, NULL, 0);
    int i, n = 0;
    SelectObject(dc, bm);
    memset(bits, 0xff, s * s * 4);
    DrawIconEx(dc, 0, 0, ic, s, s, 0, NULL, DI_NORMAL);
    GdiFlush();
    for (i = 0; i < s * s; i++) if ((((DWORD *)bits)[i] & 0xffffff) != 0xffffff) n++;
    memcpy(px, bits, s * s * 4);
    DeleteDC(dc); DeleteObject(bm);
    return n;
}

int main(void)
{
    static const int sizes[] = { 16, 20, 24, 32, 48, 64 };
    HMODULE m = LoadLibraryW(L"comdlg32.dll");
    static DWORD a[64 * 64], b[64 * 64];
    char what[128]; unsigned i; int id;
    ok(m != NULL, "comdlg32.dll loads");
    for (id = 577; id <= 580; id++)
    {
        sprintf(what, "comdlg32 has icon group %d", id);
        ok(FindResourceW(m, MAKEINTRESOURCEW(id), (LPCWSTR)RT_GROUP_ICON) != NULL, what);
    }
    for (i = 0; i < ARRAYSIZE(sizes); i++)
    {
        int s = sizes[i], na, nb;
        HICON down = LoadImageW(m, MAKEINTRESOURCEW(577), IMAGE_ICON, s, s, LR_DEFAULTCOLOR | LR_SHARED);
        HICON up = LoadImageW(m, MAKEINTRESOURCEW(578), IMAGE_ICON, s, s, LR_DEFAULTCOLOR | LR_SHARED);
        HICON downd = LoadImageW(m, MAKEINTRESOURCEW(579), IMAGE_ICON, s, s, LR_DEFAULTCOLOR | LR_SHARED);
        HICON upd = LoadImageW(m, MAKEINTRESOURCEW(580), IMAGE_ICON, s, s, LR_DEFAULTCOLOR | LR_SHARED);
        sprintf(what, "%dx%d: all four load", s, s);
        ok(down && up && downd && upd, what);
        if (!(down && up && downd && upd)) continue;
        na = draw(down, s, a); nb = draw(up, s, b);
        sprintf(what, "%dx%d: the button draws (%d and %d of %d pixels)", s, s, na, nb, s * s);
        ok(na > s * s / 8 && na < s * s && nb > s * s / 8 && nb < s * s, what);
        sprintf(what, "%dx%d: expand and collapse are different pictures", s, s);
        ok(memcmp(a, b, s * s * 4) != 0, what);
        draw(downd, s, b);
        sprintf(what, "%dx%d: the dark-background expand differs from the light one", s, s);
        ok(memcmp(a, b, s * s * 4) != 0, what);
    }
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
