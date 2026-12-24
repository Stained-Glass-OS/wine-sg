/* dwrite (patch 8961): embedded bi-level bitmaps are for the aliased and GDI compatible modes; the natural modes
 * draw the outline, smoothed and at its fraction of a pixel. Tahoma (Wine's own) has bitmaps at small sizes.
 * Skia asks for its glyphs in a natural mode one at a time, at quarters of a pixel (Avalonia's text). */
#define COBJMACROS
#include <initguid.h>
#include <windows.h>
#include <dwrite.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static IDWriteFactory *factory;
static int failures;

static void check(int ok, const char *what, double got)
{
    printf("%s  %s (%.3f)\n", ok ? "PASS" : "FAIL", what, got);
    if (!ok) failures++;
}

/* one glyph at x offset ox: how many texels are neither 0 nor 255, and the ink's centre */
static int draw(IDWriteFontFace *face, float px, UINT16 glyph, float ox, DWRITE_RENDERING_MODE mode, DWRITE_MEASURING_MODE mm, double *centre)
{
    DWRITE_TEXTURE_TYPE type = mode == DWRITE_RENDERING_MODE_ALIASED ? DWRITE_TEXTURE_ALIASED_1x1 : DWRITE_TEXTURE_CLEARTYPE_3x1;
    int n = type == DWRITE_TEXTURE_ALIASED_1x1 ? 1 : 3, w, h, x, y, k, grey = 0;
    DWRITE_MATRIX xf = { 1.0f, 0.0f, 0.0f, 1.0f, ox, 0.0f };
    DWRITE_GLYPH_RUN run = { 0 };
    DWRITE_GLYPH_OFFSET off = { 0 };
    IDWriteGlyphRunAnalysis *ana;
    double sum = 0, mom = 0;
    FLOAT adv = 0.0f;
    BYTE *buf;
    RECT r;

    run.fontFace = face; run.fontEmSize = px; run.glyphCount = 1;
    run.glyphIndices = &glyph; run.glyphAdvances = &adv; run.glyphOffsets = &off;
    if (FAILED(IDWriteFactory_CreateGlyphRunAnalysis(factory, &run, 1.0f, &xf, mode, mm, 0.0f, 0.0f, &ana))) return -1;
    if (FAILED(IDWriteGlyphRunAnalysis_GetAlphaTextureBounds(ana, type, &r)) || IsRectEmpty(&r)) return -1;
    w = r.right - r.left; h = r.bottom - r.top;
    buf = calloc(w * h, n);
    if (FAILED(IDWriteGlyphRunAnalysis_CreateAlphaTexture(ana, type, &r, buf, w * h * n))) return -1;
    for (y = 0; y < h; y++) for (x = 0; x < w; x++) for (k = 0; k < n; k++)
    {
        BYTE a = buf[(y * w + x) * n + k];
        if (a && a != 255) grey++;
        sum += a; mom += a * (r.left + x + (k + 0.5) / n);
    }
    free(buf);
    IDWriteGlyphRunAnalysis_Release(ana);
    *centre = sum ? mom / sum : 0;
    return grey;
}

int main(void)
{
    static const WCHAR text[] = L"FFmpegvideoplaying";
    IDWriteFontCollection *coll;
    IDWriteFontFamily *family;
    IDWriteFontFace *face;
    IDWriteFont *font;
    UINT32 index, i, bilevel = 0, glyphs = 0;
    double c0, c1, worst = 0, smooth = 1e9, classic = 0, aliased = 0;
    UINT16 g;
    BOOL exists;
    float px;

    if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_ISOLATED, &IID_IDWriteFactory, (IUnknown **)&factory))) return 1;
    IDWriteFactory_GetSystemFontCollection(factory, &coll, FALSE);
    IDWriteFontCollection_FindFamilyName(coll, L"Tahoma", &index, &exists);
    if (!exists) { printf("FAIL  no Tahoma\nRESULT: FAIL\n"); return 1; }
    IDWriteFontCollection_GetFontFamily(coll, index, &family);
    IDWriteFontFamily_GetFirstMatchingFont(family, DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STRETCH_NORMAL, DWRITE_FONT_STYLE_NORMAL, &font);
    IDWriteFont_CreateFontFace(font, &face);

    for (px = 11.0f; px <= 13.0f; px += 1.0f) for (i = 0; text[i]; i++)
    {
        UINT32 ch = text[i];
        int n;

        IDWriteFontFace_GetGlyphIndices(face, &ch, 1, &g);
        n = draw(face, px, g, 0.0f, DWRITE_RENDERING_MODE_CLEARTYPE_NATURAL, DWRITE_MEASURING_MODE_NATURAL, &c0);
        glyphs++; if (n <= 0) bilevel++;
        if (n < smooth) smooth = n;
        draw(face, px, g, 0.5f, DWRITE_RENDERING_MODE_CLEARTYPE_NATURAL, DWRITE_MEASURING_MODE_NATURAL, &c1);
        if (fabs(c1 - c0 - 0.5) > worst) worst = fabs(c1 - c0 - 0.5);
        n = draw(face, px, g, 0.0f, DWRITE_RENDERING_MODE_CLEARTYPE_GDI_CLASSIC, DWRITE_MEASURING_MODE_GDI_CLASSIC, &c0);
        if (n) classic++;
        n = draw(face, px, g, 0.0f, DWRITE_RENDERING_MODE_ALIASED, DWRITE_MEASURING_MODE_GDI_CLASSIC, &c0);
        if (n) aliased++;
    }
    check(glyphs == 54, "glyphs drawn", glyphs);
    check(!bilevel, "natural mode: every glyph is a smoothed outline; bi-level ones", bilevel);
    check(worst <= 0.2, "natural mode: half a pixel moves the ink half a pixel; worst error", worst);
    check(!classic, "GDI classic mode: the font's own bitmaps; glyphs that are not", classic);
    check(!aliased, "aliased mode: bi-level; glyphs that are not", aliased);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
