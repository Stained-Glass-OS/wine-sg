/* test/imageresicon-gate.sh (patches/sg/8333): imageres.dll's icons by id, as programs ask for them
 * (AutoHotkey's Dash list). Prints "id N: icon|none" for each. */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

int main(void)
{
    static const int ids[] = { -99, -111, -116, -78 };
    unsigned int i;
    for (i = 0; i < sizeof(ids) / sizeof(ids[0]); i++)
    {
        HICON large = NULL;
        UINT n = ExtractIconExW(L"imageres.dll", ids[i], &large, NULL, 1);
        printf("id %d: %s\n", ids[i], n && large ? "icon" : "none");
        if (large) DestroyIcon(large);
    }
    return 0;
}
