/* line spacing in a rich edit control: from RTF, to RTF, as set by a program, and how far apart the lines are (wine-sg 8956) */
#include <windows.h>
#include <richedit.h>
#include <stdio.h>
static const char *data; static size_t left; static char out[8192]; static size_t nout; static int bad; static HWND h;
static DWORD CALLBACK in(DWORD_PTR c, BYTE *b, LONG n, LONG *r) { if ((size_t)n > left) n = left; memcpy(b, data, n); data += n; left -= n; *r = n; return 0; }
static DWORD CALLBACK ou(DWORD_PTR c, BYTE *b, LONG n, LONG *r) { if (nout + n < sizeof(out)) { memcpy(out + nout, b, n); nout += n; out[nout] = 0; } *r = n; return 0; }
static void row(int ok, const char *what, const char *more) { printf("%s  %s: %s\n", ok ? "PASS" : "FAIL", what, more); fflush(stdout); if (!ok) bad = 1; }
static int gap(void) { POINTL a, b; SendMessageA(h, EM_POSFROMCHAR, (WPARAM)&a, 0); SendMessageA(h, EM_POSFROMCHAR, (WPARAM)&b, 2); return b.y - a.y; }
static void load(const char *rtf) { EDITSTREAM es = {0, 0, in}; data = rtf; left = strlen(rtf); SendMessageA(h, EM_STREAMIN, SF_RTF, (LPARAM)&es); }
static void save(void) { EDITSTREAM es = {0, 0, ou}; nout = 0; out[0] = 0; SendMessageA(h, EM_STREAMOUT, SF_RTF, (LPARAM)&es); }
static void get(PARAFORMAT2 *pf) { memset(pf, 0, sizeof(*pf)); pf->cbSize = sizeof(*pf); SendMessageA(h, EM_SETSEL, 0, 1); SendMessageA(h, EM_GETPARAFORMAT, 0, (LPARAM)pf); }
int main(void)
{
    static const struct { const char *name, *rtf; int rule, dy, num, den, px; const char *want; } t[] = {
        { "no spacing given", "", 0, 0, 1, 1, 0, NULL }, { "single", "\\sl240\\slmult1", 5, 20, 1, 1, 0, "\\sl240\\slmult1" },
        { "1.15 lines", "\\sl276\\slmult1", 5, 23, 23, 20, 0, "\\sl276\\slmult1" }, { "1.5 lines", "\\sl360\\slmult1", 5, 30, 3, 2, 0, "\\sl360\\slmult1" },
        { "double", "\\sl480\\slmult1", 5, 40, 2, 1, 0, "\\sl480\\slmult1" }, { "at least 60 points", "\\sl1200\\slmult0", 3, 1200, 0, 0, 80, "\\sl1200\\slmult0" },
        { "at least 2 points", "\\sl40\\slmult0", 3, 40, 1, 1, 0, "\\sl40\\slmult0" }, { "exactly 30 points", "\\sl-600\\slmult0", 4, 600, 0, 0, 40, "\\sl-600\\slmult0" },
        { "exactly 6 points", "\\sl-120\\slmult0", 4, 120, 0, 0, 8, "\\sl-120\\slmult0" }, { "at least, no \\slmult", "\\sl1200", 3, 1200, 0, 0, 80, "\\sl1200" },
        { "1.5 lines, \\slmult first", "\\slmult1\\sl360", 5, 30, 3, 2, 0, "\\sl360\\slmult1" },
        { "at least 60 points, \\slmult first", "\\slmult0\\sl1200", 3, 1200, 0, 0, 80, "\\sl1200\\slmult0" },
        { "\\slmult1 said twice", "\\sl360\\slmult1\\slmult1", 5, 30, 3, 2, 0, "\\sl360\\slmult1" },
        { "a multiple, then \\pard and 60 points", "\\slmult1\\sl360\\pard\\sl1200", 3, 1200, 0, 0, 80, "\\sl1200\\slmult0" } };
    char rtf[400], b[300], o2[8192]; int i, one; PARAFORMAT2 pf; HDC dc = GetDC(0); int dpi = GetDeviceCaps(dc, LOGPIXELSY);
    LoadLibraryA("msftedit.dll"); h = CreateWindowExA(0, "RICHEDIT50W", "", WS_POPUP | WS_VISIBLE | ES_MULTILINE, 0, 0, 500, 600, 0, 0, 0, 0);
    load("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\pard\\fs24 a\\line b\\par}"); one = gap(); printf("      one line is %d pixels\n", one);
    for (i = 0; i < (int)(sizeof(t) / sizeof(t[0])); i++) {
        int g, w;
        sprintf(rtf, "{\\rtf1{\\fonttbl{\\f0 Arial;}}\\pard%s\\fs24 a\\line b\\par}", t[i].rtf); load(rtf); get(&pf);
        sprintf(b, "rule %d, %ld (want %d, %d)", pf.bLineSpacingRule, pf.dyLineSpacing, t[i].rule, t[i].dy); row(pf.bLineSpacingRule == t[i].rule && pf.dyLineSpacing == t[i].dy, t[i].name, b);
        g = gap(); w = t[i].px ? t[i].px * dpi / 96 : one * t[i].num / t[i].den; sprintf(b, "lines %d pixels apart (want %d)", g, w); row(abs(g - w) <= 1, t[i].name, b);
        if (t[i].want) { save(); sprintf(b, "written as %.24s (want %s)", strstr(out, "\\sl") ? strstr(out, "\\sl") : "nothing", t[i].want); row(strstr(out, t[i].want) != NULL, t[i].name, b);
            strcpy(o2, out); load(o2); get(&pf); sprintf(b, "read again: rule %d, %ld", pf.bLineSpacingRule, pf.dyLineSpacing); row(pf.bLineSpacingRule == t[i].rule && pf.dyLineSpacing == t[i].dy, t[i].name, b); }
    }
    for (i = 0; i < 3; i++) { static const char *n[] = { "set to single", "set to 1.5 lines", "set to double" }; load("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\pard\\fs24 a\\line b\\par}");
        memset(&pf, 0, sizeof(pf)); pf.cbSize = sizeof(pf); pf.dwMask = PFM_LINESPACING; pf.bLineSpacingRule = i; SendMessageA(h, EM_SETSEL, 0, 1); SendMessageA(h, EM_SETPARAFORMAT, 0, (LPARAM)&pf);
        sprintf(b, "%d pixels", gap()); row(abs(gap() - one * (2 + i) / 2) <= 1, n[i], b); save(); sprintf(b, "%.18s", strstr(out, "\\sl") ? strstr(out, "\\sl") : "nothing"); sprintf(rtf, "\\sl%d\\slmult1", 240 + 120 * i); row(strstr(out, rtf) != NULL, n[i], b); }
    printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad;
}
