/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Test program: one process holds a buffer, another reads it with ReadProcessMemory. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

static char buffer[64] = "SG-NS-MEMORY-MARK";

int main(int argc, char **argv)
{
    if (argc == 3 && !strcmp(argv[1], "serve")) {
        FILE *f = fopen(argv[2], "w");
        if (!f) return 2;
        fprintf(f, "%lu %p\n", GetCurrentProcessId(), (void *)buffer);
        fclose(f);
        Sleep(60000);
        return 0;
    }
    if (argc == 4 && !strcmp(argv[1], "read")) {
        HANDLE h = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE | PROCESS_VM_OPERATION, FALSE, strtoul(argv[2], NULL, 10));
        char got[64] = "";
        SIZE_T n = 0;
        if (!h) { printf("OpenProcess failed %lu\n", GetLastError()); return 1; }
        if (!ReadProcessMemory(h, (void *)(ULONG_PTR)strtoull(argv[3], NULL, 16), got, sizeof(got), &n)) {
            printf("ReadProcessMemory failed %lu\n", GetLastError());
            return 1;
        }
        printf("read: %s\n", got);
        if (!WriteProcessMemory(h, (void *)(ULONG_PTR)strtoull(argv[3], NULL, 16), "W", 1, &n)) {
            printf("WriteProcessMemory failed %lu\n", GetLastError());
            return 1;
        }
        printf("write: ok\n");
        return 0;
    }
    return 2;
}
