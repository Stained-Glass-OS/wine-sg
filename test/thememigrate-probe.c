/* test/thememigrate-gate.sh: the theme uxtheme loaded for this user, and whether theming is on */
#include <windows.h>
#include <uxtheme.h>
#include <stdio.h>

static void put(const char *name, const WCHAR *w)
{
    char a[MAX_PATH * 3];
    WideCharToMultiByte(CP_UTF8, 0, w, -1, a, sizeof(a), NULL, NULL);
    printf("%s=%s\n", name, a);
}

int main(void)
{
    WCHAR file[MAX_PATH], color[MAX_PATH], size[MAX_PATH];
    HRESULT hr = GetCurrentThemeName(file, MAX_PATH, color, MAX_PATH, size, MAX_PATH);

    printf("active=%d\n", IsThemeActive());
    printf("hr=%#lx\n", hr);
    if (SUCCEEDED(hr))
    {
        put("file", file);
        put("color", color);
        put("size", size);
    }
    fflush(stdout);
    return 0;
}
