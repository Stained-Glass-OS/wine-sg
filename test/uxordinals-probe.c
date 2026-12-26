/* uxordinals-probe.c: uxtheme's functions known only by ordinal, as programs that paint controls dark themselves call
 * them (NanaZip's K7UserDarkMode.cpp, MIT): #49 OpenNcThemeData, #74 GetThemeClass (test/uxordinals-gate.sh) */
#include <windows.h>
#include <uxtheme.h>
#include <stdio.h>

typedef HRESULT (WINAPI *theme_class_fn)(HTHEME, WCHAR *, int);
typedef HTHEME (WINAPI *open_nc_fn)(HWND, const WCHAR *);

static int failures;
static void check(int ok, const char *what) { printf("%s  %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failures++; }

int main(void)
{
    HMODULE uxtheme = LoadLibraryA("uxtheme.dll");
    theme_class_fn theme_class = (theme_class_fn)GetProcAddress(uxtheme, MAKEINTRESOURCEA(74));
    open_nc_fn open_nc = (open_nc_fn)GetProcAddress(uxtheme, MAKEINTRESOURCEA(49));
    HWND hwnd = CreateWindowA("STATIC", "", WS_POPUP, 0, 0, 10, 10, NULL, NULL, NULL, NULL);
    WCHAR name[256] = L"?", small[4];
    HTHEME theme;
    HRESULT hr;

    setvbuf(stdout, NULL, _IONBF, 0);
    if (!IsThemeActive()) { printf("SKIP: no visual style\n"); return 77; }
    check(theme_class != NULL, "ordinal 74 is there");
    theme = OpenThemeData(hwnd, L"Header");
    check(theme != NULL, "a header's theme opens");
    hr = theme_class(theme, name, 256);
    printf("      %#lx '%ls'\n", hr, name);
    check(hr == S_OK && !lstrcmpiW(name, L"Header"), "GetThemeClass names its class");
    CloseThemeData(theme);
    SetWindowTheme(hwnd, L"ItemsView", NULL);
    theme = OpenThemeData(hwnd, L"Nothing;ListView");
    name[0] = 0;
    hr = theme_class(theme, name, 256);
    check(hr == S_OK && !lstrcmpiW(name, L"ListView"), "... of a list, the one that was found, also under a sub-application's name");
    hr = theme_class(theme, small, 4);
    check(FAILED(hr) && !small[3], "a small buffer: an error, and nothing past its end");
    CloseThemeData(theme);
    check(FAILED(theme_class(NULL, name, 256)), "no theme: an error");
    check(open_nc != NULL && (theme = open_nc(hwnd, L"ScrollBar")) != NULL, "OpenNcThemeData opens a frame's theme");
    name[0] = 0;
    check(theme_class(theme, name, 256) == S_OK && !lstrcmpiW(name, L"ScrollBar"), "... the scroll bars'");
    CloseThemeData(theme);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
