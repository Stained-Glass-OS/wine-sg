/* copywin-probe <src> <dest>: copies <src> (several folders) into <dest> with SHFileOperation from
 * a GUI thread, as File Explorer's Paste does, while a watcher counts the progress windows
 * (class SGFileOperation) this process shows: "windows N" distinct ones, "most N" at once. */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

static HWND seen[64];
static int nseen, most;
static volatile LONG stop;

static BOOL CALLBACK count(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    DWORD pid;
    int i, *now = (int *)lp;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != GetCurrentProcessId() || !GetClassNameW(hwnd, cls, 64) || lstrcmpW(cls, L"SGFileOperation")) return TRUE;
    if (!IsWindowVisible(hwnd)) return TRUE;
    (*now)++;
    for (i = 0; i < nseen; i++) if (seen[i] == hwnd) return TRUE;
    if (nseen < 64) seen[nseen++] = hwnd;
    return TRUE;
}

static DWORD WINAPI watch(void *arg)
{
    while (!stop)
    {
        int now = 0;
        EnumWindows(count, (LPARAM)&now);
        if (now > most) most = now;
        Sleep(20);
    }
    return 0;
}

int wmain(int argc, WCHAR **argv)
{
    SHFILEOPSTRUCTW op = {0};
    WCHAR from[MAX_PATH + 2] = {0}, to[MAX_PATH + 2] = {0};
    HWND owner;
    HANDLE t;
    int ret;

    if (argc < 3) return 2;
    owner = CreateWindowExW(0, L"STATIC", L"copywin", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 300, 200, NULL, NULL, NULL, NULL);
    lstrcpynW(from, argv[1], MAX_PATH);
    lstrcpynW(to, argv[2], MAX_PATH);
    op.hwnd = owner;
    op.wFunc = FO_COPY;
    op.pFrom = from;
    op.pTo = to;
    op.fFlags = FOF_NOCONFIRMATION | FOF_NOERRORUI | FOF_NOCONFIRMMKDIR;
    t = CreateThread(NULL, 0, watch, NULL, 0, NULL);
    ret = SHFileOperationW(&op);
    Sleep(300);
    stop = 1;
    WaitForSingleObject(t, INFINITE);
    printf("ret %d windows %d most %d\n", ret, nseen, most);
    fflush(stdout);
    return 0;
}
