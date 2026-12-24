/* cdowner-probe.c: opens the CD drive D: in each of its names and reads its first bytes (test/cdowner-gate.sh) */
#include <windows.h>
#include <stdio.h>

int main(void)
{
    static const char *names[] = { "\\\\.\\D:", "\\\\.\\CdRom0" };
    char buffer[2048];
    DWORD i, n;

    for (i = 0; i < 2; i++)
    {
        HANDLE h = CreateFileA(names[i], GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
        if (h == INVALID_HANDLE_VALUE) { printf("%s error %lu\n", i ? "cdrom0" : "letter", GetLastError()); continue; }
        if (!ReadFile(h, buffer, sizeof(buffer), &n, NULL)) printf("%s read error %lu\n", i ? "cdrom0" : "letter", GetLastError());
        else printf("%s read %.8s\n", i ? "cdrom0" : "letter", buffer);
        CloseHandle(h);
    }
    return 0;
}
