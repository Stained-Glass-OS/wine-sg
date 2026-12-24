/* replaceacl-probe.exe DIR...: a safe save, as .NET's File.Replace makes it (ShareX's settings): DIR\a.json.temp
 * is written, then ReplaceFileW(a.json, a.json.temp, Backup\a.json, IGNORE_MERGE_ERRORS); twice. One line each:
 * SAVE n: ok | error N; then READ/WRITE: whether a.json can be opened by the caller */
#include <windows.h>
#include <stdio.h>

static DWORD opened(const WCHAR *path, DWORD access)
{
    HANDLE h = CreateFileW(path, access, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return GetLastError();
    CloseHandle(h);
    return 0;
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR a[MAX_PATH], t[MAX_PATH], b[MAX_PATH];
    DWORD written, err;
    HANDLE h;
    int i;

    for (; argc > 1; argc--, argv++)
    {
        swprintf(a, MAX_PATH, L"%ls\\a.json", argv[1]);
        swprintf(t, MAX_PATH, L"%ls\\a.json.temp", argv[1]);
        swprintf(b, MAX_PATH, L"%ls\\Backup\\a.json", argv[1]);
        for (i = 1; i <= 2; i++)
        {
            h = CreateFileW(t, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_FLAG_WRITE_THROUGH, NULL);
            err = h == INVALID_HANDLE_VALUE ? GetLastError() : 0;
            if (!err)
            {
                WriteFile(h, "{\"new\":1}", 9, &written, NULL);
                CloseHandle(h);
                if (!ReplaceFileW(a, t, b, REPLACEFILE_IGNORE_MERGE_ERRORS, NULL, NULL)) err = GetLastError();
            }
            printf("save%d=%lu ", i, err);
        }
        printf("read=%lu write=%lu temp=%s\n", opened(a, GENERIC_READ), opened(a, GENERIC_WRITE),
               GetFileAttributesW(t) == INVALID_FILE_ATTRIBUTES ? "gone" : "left");
    }
    return 0;
}
