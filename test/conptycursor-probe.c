/* conptycursor-probe.c (wine-sg 8351): a pseudo console made with PSEUDOCONSOLE_INHERIT_CURSOR asks
 * the terminal where its cursor is (CSI 6n) and starts there, leaving what the terminal shows alone,
 * as MSYS2/Cygwin (Git Bash) rely on for every native program; Wine cleared the screen and started at
 * the top left, over the prompt. The probe is the terminal: it answers row 5 column 10, its child
 * writes "X" and reports where the console's cursor was. Prints what it sees and "RESULT: PASS|FAIL".
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define _WIN32_WINNT 0x0A00
#define NTDDI_VERSION 0x0A000006
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int fails;
static void check(BOOL ok, const char *what) { printf("%s  %s\n", ok ? "PASS" : "FAIL", what); if (!ok) fails++; }

static int child(void)
{
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    CONSOLE_SCREEN_BUFFER_INFO info;
    FILE *f = _wfopen(L"C:\\conptycursor-out.txt", L"w");
    DWORD n;

    GetConsoleScreenBufferInfo(out, &info);
    fprintf(f, "before=%d,%d\n", info.dwCursorPosition.X, info.dwCursorPosition.Y);
    WriteConsoleA(out, "X", 1, &n, NULL);
    GetConsoleScreenBufferInfo(out, &info);
    fprintf(f, "after=%d,%d\n", info.dwCursorPosition.X, info.dwCursorPosition.Y);
    fclose(f);
    return 0;
}

static void show(const char *buf, int len)
{
    int i;
    printf("      output: ");
    for (i = 0; i < len; i++)
        if (buf[i] == 0x1b) printf("\\e");
        else if (buf[i] >= 32 && buf[i] < 127) putchar(buf[i]);
        else printf("\\x%02x", (unsigned char)buf[i]);
    printf("\n");
}

int main(int argc, char **argv)
{
    HANDLE in_r, in_w, out_r, out_w;
    HPCON pc;
    COORD size = { 80, 10 };
    STARTUPINFOEXW si;
    PROCESS_INFORMATION pi;
    SIZE_T len = 0;
    WCHAR cmd[MAX_PATH + 16];
    static char all[65536];
    int total = 0, answered = 0;
    DWORD n, start;
    char line[200], before[64] = "", after[64] = "";
    FILE *f;

    if (argc > 1 && !strcmp(argv[1], "child")) return child();
    DeleteFileW(L"C:\\conptycursor-out.txt");
    CreatePipe(&in_r, &in_w, NULL, 0);
    CreatePipe(&out_r, &out_w, NULL, 0);
    if (FAILED(CreatePseudoConsole(size, in_r, out_w, PSEUDOCONSOLE_INHERIT_CURSOR, &pc))) { printf("RESULT: FAIL\n"); return 1; }
    memset(&si, 0, sizeof(si));
    si.StartupInfo.cb = sizeof(si);
    InitializeProcThreadAttributeList(NULL, 1, 0, &len);
    si.lpAttributeList = HeapAlloc(GetProcessHeap(), 0, len);
    InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &len);
    UpdateProcThreadAttribute(si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, pc, sizeof(pc), NULL, NULL);
    /* a terminal host's way (Windows keeps a parent's redirected standard handles for a pseudo-console
     * child unless STARTF_USESTDHANDLES says otherwise: kernel32 process tests, Wine 12 43fe338934; the
     * gate runs this with its output redirected); NULL handles = the pseudo console's */
    si.StartupInfo.dwFlags |= STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = si.StartupInfo.hStdOutput = si.StartupInfo.hStdError = NULL;
    GetModuleFileNameW(NULL, cmd, MAX_PATH);
    wcscat(cmd, L" child");
    if (!CreateProcessW(NULL, cmd, NULL, NULL, FALSE, EXTENDED_STARTUPINFO_PRESENT, NULL, NULL, &si.StartupInfo, &pi))
    { printf("RESULT: FAIL\n"); return 2; }
    CloseHandle(out_w);
    start = GetTickCount();
    for (;;)
    {
        BOOL done = WaitForSingleObject(pi.hProcess, 10) != WAIT_TIMEOUT;
        while (PeekNamedPipe(out_r, NULL, 0, NULL, &n, NULL) && n && total < (int)sizeof(all) - 1)
        {
            if (!ReadFile(out_r, all + total, min(n, sizeof(all) - 1 - total), &n, NULL)) break;
            total += n;
        }
        all[total] = 0;
        if (!answered && strstr(all, "\x1b[6n"))
        {
            WriteFile(in_w, "\x1b[5;10R", 7, &n, NULL);  /* the terminal's cursor: row 5, column 10 */
            answered = 1;
        }
        if (done || GetTickCount() - start > 15000) break;
    }
    Sleep(300);
    while (PeekNamedPipe(out_r, NULL, 0, NULL, &n, NULL) && n && total < (int)sizeof(all) - 1)
    {
        if (!ReadFile(out_r, all + total, min(n, sizeof(all) - 1 - total), &n, NULL)) break;
        total += n;
    }
    all[total] = 0;
    ClosePseudoConsole(pc);
    show(all, total);
    if ((f = _wfopen(L"C:\\conptycursor-out.txt", L"r")))
    {
        while (fgets(line, sizeof(line), f))
        {
            if (!strncmp(line, "before=", 7)) sscanf(line + 7, "%63s", before);
            if (!strncmp(line, "after=", 6)) sscanf(line + 6, "%63s", after);
        }
        fclose(f);
    }
    printf("      child: before %s after %s\n", before, after);
    check(answered, "the console asks the terminal where its cursor is (CSI 6n)");
    check(!strstr(all, "\x1b[2J"), "and does not clear the terminal's screen");
    check(!strcmp(before, "9,4"), "the program's cursor starts where the terminal's is (column 10, row 5: 9,4)");
    check(!strcmp(after, "10,4"), "what it writes goes there (cursor 10,4 after one character)");
    check(strstr(all, "X") && !strstr(all, "\x1b[H") && !strstr(all, "\x1b[1;1H"), "the X is written there, the terminal's cursor not sent home");
    printf("RESULT: %s\n", fails ? "FAIL" : "PASS");
    return fails != 0;
}
