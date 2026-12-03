/* test/gesture-gate.sh (patches/sg/8326; ledger i1419): the system gesture recognizer, found and
 * called as WPF's InkCanvas does (MS.Internal.Ink.GestureRecognition.NativeRecognizer): the DLL named
 * under HKLM\Software\Microsoft\TPG\System Recognizers\{BED9A940-...} "Recognizer dll" is loaded, a
 * recognizer and a context made, gestures enabled, a stroke added and processed, and the lattice read:
 * every call succeeds and no gesture is recognized. */
#include <windows.h>
#include <stdio.h>

typedef struct { ULONG cols; void *columns; ULONG nprops; GUID *props; ULONG bestcount; ULONG *bestcols; ULONG *bestidx; } RECO_LATTICE;
typedef struct { USHORT a, b; } CHARACTER_RANGE;

int main(void)
{
    static const GUID gesture = {0xbed9a940,0x7d48,0x48e3,{0x9a,0x68,0xf4,0x88,0x7a,0x5a,0x1b,0x2e}};
    WCHAR path[MAX_PATH] = L"";
    DWORD size = sizeof(path);
    HMODULE mod;
    HRESULT (WINAPI *pCreateRecognizer)(const GUID *, void **);
    HRESULT (WINAPI *pCreateContext)(void *, void **);
    HRESULT (WINAPI *pSetEnabledUnicodeRanges)(void *, ULONG, CHARACTER_RANGE *);
    HRESULT (WINAPI *pResetContext)(void *);
    HRESULT (WINAPI *pAddStroke)(void *, const void *, ULONG, const BYTE *, const XFORM *);
    HRESULT (WINAPI *pEndInkInput)(void *);
    HRESULT (WINAPI *pProcess)(void *, BOOL *);
    HRESULT (WINAPI *pGetLatticePtr)(void *, RECO_LATTICE **);
    HRESULT (WINAPI *pDestroyContext)(void *);
    HRESULT (WINAPI *pDestroyRecognizer)(void *);
    void *rec = NULL, *ctx = NULL;
    CHARACTER_RANGE ranges[1] = {{ 0xf000, 0x40 }};
    BYTE packets[64] = { 0 };
    BYTE desc[32] = { 0 };
    XFORM xf = { 1, 0, 0, 1, 0, 0 };
    RECO_LATTICE *lattice = (RECO_LATTICE *)1;
    BOOL partial = TRUE;
    HRESULT hr[8];

    if (RegGetValueW(HKEY_LOCAL_MACHINE, L"Software\\Microsoft\\TPG\\System Recognizers\\{BED9A940-7D48-48E3-9A68-F4887A5A1B2E}",
                     L"RECOGNIZER DLL", RRF_RT_REG_SZ, NULL, path, &size))
    {
        printf("registry: none\n");
        return 0;
    }
    printf("registry: %ls\n", path);
    if (!(mod = LoadLibraryW(path))) { printf("load: failed %lu\n", GetLastError()); return 0; }
    printf("load: ok getalternatelist=%d\n", GetProcAddress(mod, "GetAlternateList") != NULL);
    pCreateRecognizer = (void *)GetProcAddress(mod, "CreateRecognizer");
    pCreateContext = (void *)GetProcAddress(mod, "CreateContext");
    pSetEnabledUnicodeRanges = (void *)GetProcAddress(mod, "SetEnabledUnicodeRanges");
    pResetContext = (void *)GetProcAddress(mod, "ResetContext");
    pAddStroke = (void *)GetProcAddress(mod, "AddStroke");
    pEndInkInput = (void *)GetProcAddress(mod, "EndInkInput");
    pProcess = (void *)GetProcAddress(mod, "Process");
    pGetLatticePtr = (void *)GetProcAddress(mod, "GetLatticePtr");
    pDestroyContext = (void *)GetProcAddress(mod, "DestroyContext");
    pDestroyRecognizer = (void *)GetProcAddress(mod, "DestroyRecognizer");
    if (!pCreateRecognizer || !pCreateContext || !pSetEnabledUnicodeRanges || !pResetContext || !pAddStroke ||
        !pEndInkInput || !pProcess || !pGetLatticePtr || !pDestroyContext || !pDestroyRecognizer)
    {
        printf("exports: missing\n");
        return 0;
    }
    hr[0] = pCreateRecognizer(&gesture, &rec);
    hr[1] = pCreateContext(rec, &ctx);
    hr[2] = pSetEnabledUnicodeRanges(ctx, 1, ranges);
    hr[3] = pResetContext(ctx);
    hr[4] = pAddStroke(ctx, desc, sizeof(packets), packets, &xf);
    hr[5] = pEndInkInput(ctx);
    hr[6] = pProcess(ctx, &partial);
    hr[7] = pGetLatticePtr(ctx, &lattice);
    printf("calls: %08lx %08lx %08lx %08lx %08lx %08lx %08lx %08lx handles=%d\n", hr[0], hr[1], hr[2], hr[3], hr[4], hr[5],
           hr[6], hr[7], rec != NULL && ctx != NULL);
    if (lattice && lattice != (RECO_LATTICE *)1)
        printf("lattice: columns=%lu best=%lu partial=%d\n", lattice->cols, lattice->bestcount, partial);
    else printf("lattice: null\n");
    printf("destroy: %08lx %08lx\n", pDestroyContext(ctx), pDestroyRecognizer(rec));
    fflush(stdout);
    return 0;
}
