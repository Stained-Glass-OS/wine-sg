/* gdiplus (patch 8960): a Graphics on a caller's DC saves the DC's state at its first drawing and restores
 * it before GdipGetDC and when it goes. Windows' own metafiles show it (one SaveDC for any number of
 * drawings, RestoreDC before the next GetDC record or the end of the file), and Windows' GDI+ tests
 * show that state set between GdipGetDC and GdipReleaseDC stays. */
#include <windows.h>
#include <stdio.h>
#include <stdarg.h>

typedef int Status;
typedef struct { UINT32 GdiplusVersion; void *cb; BOOL SuppressBackgroundThread; BOOL SuppressExternalCodecs; } StartupInput;
typedef struct { float X, Y, Width, Height; } RectF;

Status WINAPI GdiplusStartup(ULONG_PTR *, const StartupInput *, void *);
Status WINAPI GdipCreateFromHDC(HDC, void **);
Status WINAPI GdipDeleteGraphics(void *);
Status WINAPI GdipGetDC(void *, HDC *);
Status WINAPI GdipReleaseDC(void *, HDC);
Status WINAPI GdipCreateSolidFill(UINT32, void **);
Status WINAPI GdipFillRectangleI(void *, void *, int, int, int, int);
Status WINAPI GdipCreatePath(int, void **);
Status WINAPI GdipAddPathRectangleI(void *, int, int, int, int);
Status WINAPI GdipCreatePathGradientFromPath(void *, void **);
Status WINAPI GdipSetPathGradientCenterColor(void *, UINT32);
Status WINAPI GdipSetPathGradientSurroundColorsWithCount(void *, const UINT32 *, int *);
Status WINAPI GdipRecordMetafile(HDC, int, const RectF *, int, const WCHAR *, void **);
Status WINAPI GdipGetImageGraphicsContext(void *, void **);
Status WINAPI GdipGetHemfFromMetafile(void *, HENHMETAFILE *);

static int failures;

static void check(int ok, const char *fmt, ...)
{
    va_list args;

    va_start(args, fmt);
    printf("%s  ", ok ? "PASS" : "FAIL");
    vprintf(fmt, args);
    printf("\n");
    fflush(stdout);
    va_end(args);
    if (!ok) failures++;
}

static int save_level(HDC dc)
{
    int level = SaveDC(dc);
    RestoreDC(dc, -1);
    return level;
}

/* the metafile as letters: S SaveDC, R RestoreDC, d any run of GDI drawing, D an EMF+ GetDC record */
struct letters { char text[128]; int n; };

static void add(struct letters *l, char c)
{
    if (c == 'd' && l->n && l->text[l->n - 1] == 'd') return;
    if (l->n < 127) l->text[l->n++] = c;
}

static int CALLBACK letters_proc(HDC dc, HANDLETABLE *ht, const ENHMETARECORD *r, int n, LPARAM arg)
{
    struct letters *l = (struct letters *)arg;

    switch (r->iType)
    {
    case EMR_SAVEDC: add(l, '('); break;
    case EMR_RESTOREDC: add(l, ')'); break;
    case EMR_GDICOMMENT:
        if (r->nSize >= 28 && r->dParm[1] == 0x2b464d45)   /* EMF+ */
        {
            const BYTE *p = (const BYTE *)&r->dParm[2], *end = (const BYTE *)&r->dParm[1] + r->dParm[0];
            while (p + 12 <= end)
            {
                DWORD size = *(const DWORD *)(p + 4);
                if (*(const WORD *)p == 0x4004) add(l, 'G');
                if (*(const WORD *)p == 0x4002) add(l, 'E');
                if (size < 12) break;
                p += size;
            }
        }
        break;
    case EMR_RECTANGLE: case EMR_POLYGON: case EMR_POLYGON16: case EMR_POLYPOLYGON16: case EMR_FILLPATH:
    case EMR_STRETCHDIBITS: case EMR_ALPHABLEND: case EMR_BITBLT: case EMR_STRETCHBLT: case EMR_FILLRGN:
        add(l, 'd');
        break;
    }
    return 1;
}

/* depth 1 is the Graphics' own saved state; what the drawing itself nests inside does not matter */
static void outer(const struct letters *l, char *out)
{
    int depth = 0, i;

    for (i = 0; i < l->n; i++)
    {
        char c = l->text[i];
        if (c == '(' && depth++) continue;
        if (c == ')' && --depth) continue;
        if (c == 'd' && out[-1] == 'd') continue;
        *out++ = c;
    }
    *out = 0;
}

int main(void)
{
    static const UINT32 surround = 0xff80aec4;
    StartupInput in = { 1 };
    ULONG_PTR token;
    void *g, *brush, *path, *grad, *mf;
    HDC screen, dc, dst, gdc, emfdc;
    HBITMAP bmp, bmp2, old, dstbmp;
    HENHMETAFILE emf;
    struct letters l;
    char buf[130] = "|";
    COLORREF c;
    POINT pt;
    RectF frame = { 0, 0, 100, 100 };
    int count = 1, level;

    if (GdiplusStartup(&token, &in, NULL)) { printf("FAIL  GdiplusStartup\nRESULT: FAIL\n"); return 1; }
    screen = GetDC(0);
    GdipCreateSolidFill(0xff2040c0, &brush);

    /* a cached gradient background: the bitmap is taken out of the DC before the Graphics goes */
    dc = CreateCompatibleDC(screen);
    bmp = CreateCompatibleBitmap(screen, 200, 60);
    old = SelectObject(dc, bmp);
    GdipCreateFromHDC(dc, &g);
    GdipCreatePath(0, &path);
    GdipAddPathRectangleI(path, 0, 0, 200, 60);
    GdipCreatePathGradientFromPath(path, &grad);
    GdipSetPathGradientCenterColor(grad, 0xffffffff);
    GdipSetPathGradientSurroundColorsWithCount(grad, &surround, &count);
    GdipFillRectangleI(g, grad, 0, 0, 200, 60);
    GdipFillRectangleI(g, brush, 0, 0, 200, 1);
    check(GetCurrentObject(dc, OBJ_BITMAP) == bmp, "drawing leaves the caller's bitmap selected");
    SelectObject(dc, old);
    check(GetCurrentObject(dc, OBJ_BITMAP) == old, "the caller takes it out while the Graphics lives");
    GdipDeleteGraphics(g);
    check(GetCurrentObject(dc, OBJ_BITMAP) == bmp, "the end of the Graphics puts the DC back as it was at the first drawing");
    dst = CreateCompatibleDC(screen);
    dstbmp = CreateCompatibleBitmap(screen, 200, 60);
    SelectObject(dst, dstbmp);
    BitBlt(dst, 0, 0, 200, 60, dc, 0, 0, SRCCOPY);
    c = GetPixel(dst, 2, 30);
    check(GetRValue(c) >= 0x70 && GetBValue(c) >= 0xb0, "a blit from the DC shows the gradient (%06lx)", (long)c);
    check(save_level(dc) == 1, "no saved state is left behind");

    /* the caller's own saved state stays under it */
    level = SaveDC(dc);
    GdipCreateFromHDC(dc, &g);
    GdipFillRectangleI(g, brush, 0, 0, 5, 5);
    GdipDeleteGraphics(g);
    check(save_level(dc) == level + 1, "the caller's saved states are as before");
    check(RestoreDC(dc, level) && save_level(dc) == level, "and can be restored");

    /* nothing drawn: nothing saved, nothing undone */
    bmp2 = CreateCompatibleBitmap(screen, 50, 50);
    GdipCreateFromHDC(dc, &g);
    SelectObject(dc, bmp2);
    GdipDeleteGraphics(g);
    check(GetCurrentObject(dc, OBJ_BITMAP) == bmp2, "a Graphics that drew nothing undoes nothing");

    /* GdipGetDC gives the state back; what the caller sets on that DC stays (Windows' GDI+ tests) */
    GdipCreateFromHDC(dc, &g);
    GdipFillRectangleI(g, brush, 0, 0, 5, 5);
    SetViewportOrgEx(dc, 3, 4, NULL);
    GdipGetDC(g, &gdc);
    GetViewportOrgEx(gdc, &pt);
    check(gdc == dc && !pt.x && !pt.y, "GdipGetDC gives the DC as it was at the first drawing (%ld,%ld)", (long)pt.x, (long)pt.y);
    SetViewportOrgEx(gdc, 20, 21, NULL);
    GdipReleaseDC(g, gdc);
    GetViewportOrgEx(dc, &pt);
    check(pt.x == 20 && pt.y == 21, "what is set between GdipGetDC and GdipReleaseDC stays");
    GdipFillRectangleI(g, brush, 0, 0, 5, 5);
    GdipDeleteGraphics(g);
    GetViewportOrgEx(dc, &pt);
    check(pt.x == 20 && pt.y == 21, "after more drawing and the end of the Graphics too (%ld,%ld)", (long)pt.x, (long)pt.y);

    /* a caller's metafile DC: one pair around all drawing */
    emfdc = CreateEnhMetaFileA(screen, NULL, NULL, NULL);
    GdipCreateFromHDC(emfdc, &g);
    GdipFillRectangleI(g, brush, 0, 0, 20, 20);
    GdipFillRectangleI(g, brush, 30, 0, 20, 20);
    GdipFillRectangleI(g, brush, 60, 0, 20, 20);
    GdipDeleteGraphics(g);
    emf = CloseEnhMetaFile(emfdc);
    memset(&l, 0, sizeof(l));
    EnumEnhMetaFile(0, emf, (ENHMFENUMPROC)letters_proc, &l, NULL);
    outer(&l, buf + 1);
    check(!strcmp(buf, "|()") || !strcmp(buf, "|(d)"), "a metafile DC gets one SaveDC and one RestoreDC around three drawings (%s of %s)", buf, l.text);
    DeleteEnhMetaFile(emf);

    /* an EMF+ dual recording: restored before the GetDC record and before the end */
    GdipRecordMetafile(screen, 5, &frame, 2, L"sg", &mf);
    GdipGetImageGraphicsContext(mf, &g);
    GdipFillRectangleI(g, brush, 0, 0, 20, 20);
    GdipFillRectangleI(g, brush, 30, 0, 20, 20);
    GdipGetDC(g, &gdc);
    GdipReleaseDC(g, gdc);
    GdipFillRectangleI(g, brush, 60, 0, 20, 20);
    GdipDeleteGraphics(g);
    GdipGetHemfFromMetafile(mf, &emf);
    memset(&l, 0, sizeof(l));
    EnumEnhMetaFile(0, emf, (ENHMFENUMPROC)letters_proc, &l, NULL);
    outer(&l, buf + 1);
    check(!strcmp(buf, "|(d)G(d)E"), "an EMF+ dual recording has the pairs where Windows has them (%s of %s)", buf, l.text);

    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
