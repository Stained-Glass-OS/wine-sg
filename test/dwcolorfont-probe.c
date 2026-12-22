/* dwcolorfont-probe: for dwcolorfont-gate.sh (GitHub #46, emoji invisible in Brave).
 *   dwcolorfont-probe.exe FAMILY...   for each family in the system font collection, its first
 *                                     font: "FONT <family> font <IDWriteFont2::IsColorFont>
 *                                     face <IDWriteFontFace2::IsColorFont> formats 0x<image formats>"
 *                                     ("FONT <family> missing" when the collection has no such family)
 *   Then, as Skia does for a glyph of a colour font: "SKIA <family> U+<cp> png <bytes>" -- the
 *   glyph's PNG image data, asked for only when IsColorFont() says so (0 bytes otherwise).
 * Copyright (C) 2026 Stained Glass OS contributors; LGPL-2.1-or-later */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <dwrite_3.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    IDWriteFactory2 *factory;
    IDWriteFontCollection *sys;
    HRESULT hr;
    int a;

    hr = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory2, (IUnknown **)&factory);
    if (FAILED(hr)) { printf("FACTORY %08lx\n", hr); return 1; }
    IDWriteFactory2_GetSystemFontCollection(factory, &sys, FALSE);
    for (a = 1; a < argc; a++)
    {
        WCHAR name[128];
        UINT32 index = 0, cp = 0x1F600, png = 0;
        BOOL exists = FALSE, font_color, face_color;
        IDWriteFontFamily *family;
        IDWriteFont *font;
        IDWriteFont2 *font2;
        IDWriteFontFace *face;
        IDWriteFontFace2 *face2;
        IDWriteFontFace4 *face4 = NULL;
        DWRITE_GLYPH_IMAGE_FORMATS formats = 0;
        UINT16 glyph = 0;

        MultiByteToWideChar(CP_UTF8, 0, argv[a], -1, name, ARRAYSIZE(name));
        IDWriteFontCollection_FindFamilyName(sys, name, &index, &exists);
        if (!exists) { printf("FONT %s missing\n", argv[a]); continue; }
        IDWriteFontCollection_GetFontFamily(sys, index, &family);
        IDWriteFontFamily_GetFont(family, 0, &font);
        IDWriteFont_QueryInterface(font, &IID_IDWriteFont2, (void **)&font2);
        IDWriteFont_CreateFontFace(font, &face);
        IDWriteFontFace_QueryInterface(face, &IID_IDWriteFontFace2, (void **)&face2);
        font_color = IDWriteFont2_IsColorFont(font2);
        face_color = IDWriteFontFace2_IsColorFont(face2);
        if (SUCCEEDED(IDWriteFontFace_QueryInterface(face, &IID_IDWriteFontFace4, (void **)&face4)))
            formats = IDWriteFontFace4_GetGlyphImageFormats(face4);
        printf("FONT %s font %d face %d formats 0x%x\n", argv[a], font_color, face_color, formats);

        /* Skia's SkScalerContext_DW: a glyph's image is looked for only in a colour font */
        IDWriteFontFace_GetGlyphIndices(face, &cp, 1, &glyph);
        if (face_color && face4 && glyph)
        {
            DWRITE_GLYPH_IMAGE_FORMATS glyph_formats = 0;
            if (SUCCEEDED(IDWriteFontFace4_GetGlyphImageFormats_(face4, glyph, 0, ~0u, &glyph_formats)) &&
                (glyph_formats & DWRITE_GLYPH_IMAGE_FORMATS_PNG))
            {
                DWRITE_GLYPH_IMAGE_DATA data;
                void *context = NULL;
                if (SUCCEEDED(IDWriteFontFace4_GetGlyphImageData(face4, glyph, 40, DWRITE_GLYPH_IMAGE_FORMATS_PNG, &data, &context)))
                    png = data.imageDataSize;
                if (context) IDWriteFontFace4_ReleaseGlyphImageData(face4, context);
            }
        }
        printf("SKIA %s U+%X glyph %u png %u\n", argv[a], cp, glyph, png);
        if (face4) IDWriteFontFace4_Release(face4);
        IDWriteFontFace2_Release(face2);
        IDWriteFontFace_Release(face);
        IDWriteFont2_Release(font2);
        IDWriteFont_Release(font);
        IDWriteFontFamily_Release(family);
    }
    IDWriteFontCollection_Release(sys);
    IDWriteFactory2_Release(factory);
    return 0;
}
