/* test/zipcopy-gate.sh (patches/sg/8331): SHFileOperation copying out of a compressed folder.
 * argv[1] = a .zip holding a.txt, bin\tool.exe, bin\readme.md, empty\ ; argv[2] = a work folder.
 * Prints one line per case: "<case> ret=<n> <files found>" */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

static int copy(const WCHAR *from, const WCHAR *to)
{
    WCHAR f[MAX_PATH * 2] = {0}, t[MAX_PATH * 2] = {0};
    SHFILEOPSTRUCTW op = {0};
    lstrcpyW(f, from); lstrcpyW(t, to);
    op.wFunc = FO_COPY; op.pFrom = f; op.pTo = t; op.fFlags = FOF_NO_UI;
    return SHFileOperationW(&op);
}

static void show(const char *name, int ret, const WCHAR *dir)
{
    static const WCHAR *files[] = { L"a.txt", L"bin\\tool.exe", L"bin\\readme.md", L"tool.exe", L"readme.md", L"empty", L"bin" };
    WCHAR p[MAX_PATH * 2];
    unsigned int i;
    printf("%s ret=%d", name, ret);
    for (i = 0; i < ARRAY_SIZE(files); i++)
    {
        swprintf(p, ARRAY_SIZE(p), L"%ls\\%ls", dir, files[i]);
        if (GetFileAttributesW(p) != INVALID_FILE_ATTRIBUTES) printf(" %ls", files[i]);
    }
    printf("\n");
    fflush(stdout);
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR from[MAX_PATH * 2], to[MAX_PATH * 2];
    if (argc < 3) return 1;
    /* AutoHotkey's installer: DirCopy "AutoHotkey.zip", dir -> "<zip>\*.*" into an existing folder */
    swprintf(from, ARRAY_SIZE(from), L"%ls\\*.*", argv[1]);
    swprintf(to, ARRAY_SIZE(to), L"%ls\\all", argv[2]);
    CreateDirectoryW(to, NULL);
    show("all", copy(from, to), to);
    swprintf(from, ARRAY_SIZE(from), L"%ls\\bin\\*.md", argv[1]);
    swprintf(to, ARRAY_SIZE(to), L"%ls\\md", argv[2]);
    show("md", copy(from, to), to);
    swprintf(from, ARRAY_SIZE(from), L"%ls\\bin", argv[1]);
    swprintf(to, ARRAY_SIZE(to), L"%ls\\item", argv[2]);
    show("item", copy(from, to), to);
    /* the archive itself is a file: copied as one */
    swprintf(to, ARRAY_SIZE(to), L"%ls\\plain", argv[2]);
    CreateDirectoryW(to, NULL);
    copy(argv[1], to);
    swprintf(from, ARRAY_SIZE(from), L"%ls\\plain\\%ls", argv[2], wcsrchr(argv[1], '\\') + 1);
    printf("plain %s\n", GetFileAttributesW(from) != INVALID_FILE_ATTRIBUTES ? "copied" : "missing");
    return 0;
}
