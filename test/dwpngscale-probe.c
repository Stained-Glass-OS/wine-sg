/* dwpngscale-probe: for dwpngscale-gate.sh (GitHub #46, emoji "scuffed" in Brave).
 *   dwpngscale-probe.exe FAMILY PPEM...
 * For each of GitHub's reaction emoji in FAMILY (a font of PNG strikes: Noto Color Emoji) and each
 * PPEM, the glyph is drawn the way Skia before 2026-11-30 (Chromium, Brave, Electron) draws a PNG
 * glyph image: GetGlyphImageData(ppem), the image scaled by ppem / pixelsPerEm about its origin,
 * nearest-pixel sampling. The result is compared with the ideal picture: the font's largest strike
 * area-averaged (premultiplied alpha) to the same pixels.
 *   "GLYPH U+<cp> ppem <n> data <pixelsPerEm> <w>x<h> err <mean |difference| per channel, 0-255>"
 *   "STRIKE U+<cp> ppem <n> data <pixelsPerEm> <w>x<h> bytes <size>"   (a size at or above the strike)
 * Copyright (C) 2026 Stained Glass OS contributors; LGPL-2.1-or-later */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <dwrite_3.h>
#include <wincodec.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static IWICImagingFactory *wic;

/* Decodes PNG data to premultiplied RGBA floats (0-255). */
static float *decode(const void *data, UINT32 size, UINT *w, UINT *h)
{
    IWICStream *stream;
    IWICBitmapDecoder *decoder;
    IWICBitmapFrameDecode *frame;
    IWICBitmapSource *conv;
    BYTE *px;
    float *out = NULL;
    UINT i;

    if (FAILED(IWICImagingFactory_CreateStream(wic, &stream))) return NULL;
    IWICStream_InitializeFromMemory(stream, (BYTE *)data, size);
    if (FAILED(IWICImagingFactory_CreateDecoderFromStream(wic, (IStream *)stream, NULL, WICDecodeMetadataCacheOnDemand, &decoder)))
        return NULL;
    IWICBitmapDecoder_GetFrame(decoder, 0, &frame);
    WICConvertBitmapSource(&GUID_WICPixelFormat32bppRGBA, (IWICBitmapSource *)frame, &conv);
    IWICBitmapSource_GetSize(conv, w, h);
    px = malloc(*w * *h * 4);
    if (SUCCEEDED(IWICBitmapSource_CopyPixels(conv, NULL, *w * 4, *w * *h * 4, px)))
    {
        out = malloc(*w * *h * 4 * sizeof(float));
        for (i = 0; i < *w * *h; i++)
        {
            float a = px[i * 4 + 3] / 255.0f;
            out[i * 4] = px[i * 4] * a;
            out[i * 4 + 1] = px[i * 4 + 1] * a;
            out[i * 4 + 2] = px[i * 4 + 2] * a;
            out[i * 4 + 3] = px[i * 4 + 3];
        }
    }
    free(px);
    IWICBitmapSource_Release(conv);
    IWICBitmapFrameDecode_Release(frame);
    IWICBitmapDecoder_Release(decoder);
    IWICStream_Release(stream);
    return out;
}

static const float *pixel(const float *img, UINT w, UINT h, int x, int y)
{
    static const float none[4];
    if (x < 0 || y < 0 || x >= (int)w || y >= (int)h) return none;
    return img + (y * w + x) * 4;
}

int main(int argc, char **argv)
{
    static const UINT32 cps[] = { 0x1F44D, 0x1F44E, 0x1F604, 0x1F389, 0x1F615, 0x1F680, 0x1F440 };
    IDWriteFactory2 *factory;
    IDWriteFontCollection *sys;
    IDWriteFontFamily *family;
    IDWriteFont *font;
    IDWriteFontFace *face;
    IDWriteFontFace4 *face4;
    UINT32 index = 0;
    BOOL exists = FALSE;
    WCHAR name[128];
    int a;
    unsigned int c;

    if (argc < 3) return 2;
    CoInitialize(NULL);
    if (FAILED(CoCreateInstance(&CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, &IID_IWICImagingFactory, (void **)&wic)))
    { printf("NOWIC\n"); return 1; }
    DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory2, (IUnknown **)&factory);
    IDWriteFactory2_GetSystemFontCollection(factory, &sys, FALSE);
    MultiByteToWideChar(CP_UTF8, 0, argv[1], -1, name, ARRAYSIZE(name));
    IDWriteFontCollection_FindFamilyName(sys, name, &index, &exists);
    if (!exists) { printf("FONT %s missing\n", argv[1]); return 1; }
    IDWriteFontCollection_GetFontFamily(sys, index, &family);
    IDWriteFontFamily_GetFont(family, 0, &font);
    IDWriteFont_CreateFontFace(font, &face);
    if (FAILED(IDWriteFontFace_QueryInterface(face, &IID_IDWriteFontFace4, (void **)&face4))) { printf("NOFACE4\n"); return 1; }

    for (c = 0; c < ARRAYSIZE(cps); c++)
    {
        DWRITE_GLYPH_IMAGE_DATA ref;
        void *refctx = NULL;
        UINT16 glyph = 0;
        UINT rw, rh;
        float *refimg;

        IDWriteFontFace_GetGlyphIndices(face, &cps[c], 1, &glyph);
        /* the largest strike, as the font has it */
        if (!glyph || FAILED(IDWriteFontFace4_GetGlyphImageData(face4, glyph, 0xffff, DWRITE_GLYPH_IMAGE_FORMATS_PNG, &ref, &refctx))
                || !ref.imageData || !(refimg = decode(ref.imageData, ref.imageDataSize, &rw, &rh)))
        {
            printf("GLYPH U+%X noimage\n", cps[c]);
            continue;
        }
        printf("STRIKE U+%X ppem 65535 data %u %ux%u bytes %u\n", cps[c], ref.pixelsPerEm, ref.pixelSize.width,
                ref.pixelSize.height, ref.imageDataSize);

        for (a = 2; a < argc; a++)
        {
            UINT32 ppem = atoi(argv[a]);
            DWRITE_GLYPH_IMAGE_DATA d;
            void *ctx = NULL;
            UINT dw, dh;
            float *img, rr, ratio, err = 0;
            int u, v, x0, x1, y0, y1, n = 0, k;

            if (FAILED(IDWriteFontFace4_GetGlyphImageData(face4, glyph, ppem, DWRITE_GLYPH_IMAGE_FORMATS_PNG, &d, &ctx))
                    || !d.imageData || !(img = decode(d.imageData, d.imageDataSize, &dw, &dh)))
            {
                printf("GLYPH U+%X ppem %u nodata\n", cps[c], ppem);
                continue;
            }
            if (ppem >= ref.pixelsPerEm)
            {
                printf("STRIKE U+%X ppem %u data %u %ux%u bytes %u\n", cps[c], ppem, d.pixelsPerEm, d.pixelSize.width,
                        d.pixelSize.height, d.imageDataSize);
                free(img);
                IDWriteFontFace4_ReleaseGlyphImageData(face4, ctx);
                continue;
            }
            /* device pixels around the origin that the glyph's strike image covers */
            rr = (float)ppem / ref.pixelsPerEm;
            x0 = (int)floorf(-ref.horizontalLeftOrigin.x * rr) - 1;
            x1 = (int)ceilf((rw - ref.horizontalLeftOrigin.x) * rr) + 1;
            y0 = (int)floorf(-ref.horizontalLeftOrigin.y * rr) - 1;
            y1 = (int)ceilf((rh - ref.horizontalLeftOrigin.y) * rr) + 1;
            ratio = (float)ppem / d.pixelsPerEm;
            for (v = y0; v < y1; v++)
                for (u = x0; u < x1; u++)
                {
                    float ideal[4] = { 0 }, got[4];
                    const float *p;
                    int sx, sy;

                    /* ideal: the strike area-averaged over this device pixel (8x8 sub-samples) */
                    for (sy = 0; sy < 8; sy++)
                        for (sx = 0; sx < 8; sx++)
                        {
                            float fx = (u + (sx + 0.5f) / 8) / rr + ref.horizontalLeftOrigin.x;
                            float fy = (v + (sy + 0.5f) / 8) / rr + ref.horizontalLeftOrigin.y;
                            p = pixel(refimg, rw, rh, (int)floorf(fx), (int)floorf(fy));
                            for (k = 0; k < 4; k++) ideal[k] += p[k] / 64;
                        }
                    /* Skia (until 2026-11-30): the returned image, nearest pixel at this pixel's centre */
                    p = pixel(img, dw, dh, (int)floorf((u + 0.5f) / ratio + d.horizontalLeftOrigin.x),
                            (int)floorf((v + 0.5f) / ratio + d.horizontalLeftOrigin.y));
                    for (k = 0; k < 4; k++) got[k] = p[k];
                    for (k = 0; k < 4; k++) err += fabsf(got[k] - ideal[k]);
                    n += 4;
                }
            printf("GLYPH U+%X ppem %u data %u %ux%u err %.2f\n", cps[c], ppem, d.pixelsPerEm, d.pixelSize.width,
                    d.pixelSize.height, n ? err / n : 999.0f);
            free(img);
            IDWriteFontFace4_ReleaseGlyphImageData(face4, ctx);
        }
        free(refimg);
        IDWriteFontFace4_ReleaseGlyphImageData(face4, refctx);
    }
    return 0;
}
