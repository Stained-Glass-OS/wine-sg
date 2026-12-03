/* test/fontweight-gate.sh (patches/sg/8327; ledger i1423): IDWriteGdiInterop::CreateFontFromLOGFONT with
 * lfWeight FW_DONTCARE matches the normal weight, as GDI does -- Rainmeter's skins ask so and bold the
 * face they get. Prints "FAMILY WEIGHTIN: face 'NAME' weight N" (or "none"). */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <dwrite.h>
#include <stdio.h>

static void ask(IDWriteGdiInterop *gi, const WCHAR *family, LONG weight)
{
    LOGFONTW lf = { 0 };
    IDWriteFont *font = NULL;
    IDWriteLocalizedStrings *names = NULL;
    WCHAR name[64] = L"?";
    BOOL exists = FALSE;

    lf.lfHeight = -12;
    lf.lfWeight = weight;
    lf.lfCharSet = DEFAULT_CHARSET;
    lstrcpyW(lf.lfFaceName, family);
    if (FAILED(IDWriteGdiInterop_CreateFontFromLOGFONT(gi, &lf, &font)) || !font)
    {
        printf("%ls %ld: none\n", family, weight);
        return;
    }
    IDWriteFont_GetInformationalStrings(font, DWRITE_INFORMATIONAL_STRING_FULL_NAME, &names, &exists);
    if (names) IDWriteLocalizedStrings_GetString(names, 0, name, 64);
    printf("%ls %ld: face '%ls' weight %d\n", family, weight, name, IDWriteFont_GetWeight(font));
    IDWriteFont_Release(font);
}

int main(void)
{
    IDWriteFactory *factory;
    IDWriteGdiInterop *gi;

    if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory, (IUnknown **)&factory))) return 1;
    IDWriteFactory_GetGdiInterop(factory, &gi);
    ask(gi, L"Inter", FW_DONTCARE);
    ask(gi, L"Inter", FW_BOLD);
    ask(gi, L"Inter", FW_THIN);
    ask(gi, L"Trebuchet MS", FW_DONTCARE);
    fflush(stdout);
    return 0;
}
