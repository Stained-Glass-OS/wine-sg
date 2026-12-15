/* growread-probe.c (wine-sg 8465, ledger i1523): a file read in binary mode to its end is read on
 * when another writer has made it longer, as on Windows -- Wireshark and tshark read dumpcap's
 * capture file while it grows. For msvcrt.dll and ucrtbase.dll alike (by name: argv[1]).
 *   growread-probe.exe CRT FILE        prints "first=N again=M" (M must be the 7 bytes added) */
#include <windows.h>
#include <stdio.h>

typedef int (__cdecl *open_fn)(const char *, int, ...);
typedef int (__cdecl *read_fn)(int, void *, unsigned int);
typedef int (__cdecl *close_fn)(int);

int main(int argc, char **argv)
{
    HMODULE crt;
    open_fn p_open; read_fn p_read; close_fn p_close;
    HANDLE w;
    DWORD done;
    char buf[64];
    int fd, n, first = 0, again;

    if (argc < 3 || !(crt = LoadLibraryA(argv[1]))) return 2;
    p_open = (open_fn)GetProcAddress(crt, "_open");
    p_read = (read_fn)GetProcAddress(crt, "_read");
    p_close = (close_fn)GetProcAddress(crt, "_close");
    w = CreateFileA(argv[2], GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, CREATE_ALWAYS, 0, NULL);
    WriteFile(w, "header-", 7, &done, NULL);
    fd = p_open(argv[2], 0x8000 /* _O_BINARY */ | 0 /* _O_RDONLY */);
    while ((n = p_read(fd, buf, sizeof(buf))) > 0) first += n;
    WriteFile(w, "packet!", 7, &done, NULL);
    again = p_read(fd, buf, sizeof(buf));
    printf("first=%d again=%d\n", first, again);
    p_close(fd);
    CloseHandle(w);
    return 0;
}
