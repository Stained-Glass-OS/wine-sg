/* freadeof-probe.c (wine-sg 8806): fread in binary mode sets the stream's end-of-file indicator
 * when it meets the end, so "while (!feof(f)) fread(...)" ends (gdk-pixbuf's loader: GnuCash's
 * splash picture span for ever after 8465). clearerr clears it and what another writer added is
 * read on (8465's growing file). For msvcrt.dll and ucrtbase.dll alike (by name: argv[1]).
 *   freadeof-probe.exe CRT FILE   prints "total=7 loops=N eof=1 again=7" */
#include <windows.h>
#include <stdio.h>

typedef FILE *(__cdecl *fopen_fn)(const char *, const char *);
typedef size_t (__cdecl *fread_fn)(void *, size_t, size_t, FILE *);
typedef int (__cdecl *feof_fn)(FILE *);
typedef void (__cdecl *clearerr_fn)(FILE *);
typedef int (__cdecl *fclose_fn)(FILE *);

int main(int argc, char **argv)
{
    HMODULE crt;
    fopen_fn p_fopen; fread_fn p_fread; feof_fn p_feof; clearerr_fn p_clearerr; fclose_fn p_fclose;
    HANDLE w;
    DWORD done;
    char buf[16];
    size_t n;
    int total = 0, loops = 0, again;
    FILE *f;

    if (argc < 3 || !(crt = LoadLibraryA(argv[1]))) return 2;
    p_fopen = (fopen_fn)GetProcAddress(crt, "fopen");
    p_fread = (fread_fn)GetProcAddress(crt, "fread");
    p_feof = (feof_fn)GetProcAddress(crt, "feof");
    p_clearerr = (clearerr_fn)GetProcAddress(crt, "clearerr");
    p_fclose = (fclose_fn)GetProcAddress(crt, "fclose");
    w = CreateFileA(argv[2], GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, CREATE_ALWAYS, 0, NULL);
    WriteFile(w, "header-", 7, &done, NULL);
    if (!(f = p_fopen(argv[2], "rb"))) return 3;
    while (!p_feof(f) && loops < 1000)
    {
        n = p_fread(buf, 1, sizeof(buf), f);
        total += (int)n;
        loops++;
    }
    printf("total=%d loops=%d eof=%d", total, loops, p_feof(f) != 0);
    WriteFile(w, "packet!", 7, &done, NULL);
    p_clearerr(f);
    again = (int)p_fread(buf, 1, sizeof(buf), f);
    printf(" again=%d\n", again);
    p_fclose(f);
    CloseHandle(w);
    return 0;
}
