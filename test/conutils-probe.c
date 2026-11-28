/* The console programs Windows ships and batch files call: timeout.exe, choice.exe, more.com,
 * clip.exe and tree.com (patches/sg/8106; test/conutils-gate.sh). Wine had none of them
 * ("timeout /t 5" said the command was not recognised and the script ran on at once).
 * The probe has a console of its own and types into it (WriteConsoleInput) for the programs
 * that wait for a key. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
    fflush(stdout);
}

static HANDLE conin, conout;

static void type_key(WCHAR c)
{
    INPUT_RECORD rec[2];
    memset(rec, 0, sizeof(rec));
    rec[0].EventType = rec[1].EventType = KEY_EVENT;
    rec[0].Event.KeyEvent.bKeyDown = TRUE;
    rec[0].Event.KeyEvent.wRepeatCount = rec[1].Event.KeyEvent.wRepeatCount = 1;
    rec[0].Event.KeyEvent.uChar.UnicodeChar = rec[1].Event.KeyEvent.uChar.UnicodeChar = c;
    rec[0].Event.KeyEvent.wVirtualKeyCode = rec[1].Event.KeyEvent.wVirtualKeyCode =
        c == ' ' ? VK_SPACE : c == '\r' ? VK_RETURN : (WORD)towupper(c);
    WriteConsoleInputW(conin, rec, 2, &(DWORD){0});
}

/* start CMDLINE; stdin from IN_FILE (or the probe's console), stdout and stderr to OUT_FILE (or
 * the console): the probe's own standard handles are swapped for the child to inherit */
static HANDLE start(const char *cmdline, const char *in_file, const char *out_file)
{
    SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    char cmd[512];
    HANDLE old_in = GetStdHandle(STD_INPUT_HANDLE), old_out = GetStdHandle(STD_OUTPUT_HANDLE);
    HANDLE old_err = GetStdHandle(STD_ERROR_HANDLE), in = NULL, out = NULL;

    if (in_file) SetStdHandle(STD_INPUT_HANDLE, in = CreateFileA(in_file, GENERIC_READ, FILE_SHARE_READ, &sa, OPEN_EXISTING, 0, NULL));
    else SetStdHandle(STD_INPUT_HANDLE, conin);
    if (out_file)
    {
        out = CreateFileA(out_file, GENERIC_WRITE, FILE_SHARE_READ, &sa, CREATE_ALWAYS, 0, NULL);
        SetStdHandle(STD_OUTPUT_HANDLE, out);
        SetStdHandle(STD_ERROR_HANDLE, out);
    }
    else
    {
        SetStdHandle(STD_OUTPUT_HANDLE, conout);
        SetStdHandle(STD_ERROR_HANDLE, conout);
    }
    strcpy(cmd, cmdline);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) pi.hProcess = NULL;
    else CloseHandle(pi.hThread);
    SetStdHandle(STD_INPUT_HANDLE, old_in);
    SetStdHandle(STD_OUTPUT_HANDLE, old_out);
    SetStdHandle(STD_ERROR_HANDLE, old_err);
    if (in) CloseHandle(in);
    if (out) CloseHandle(out);
    return pi.hProcess;
}

static DWORD finish(HANDLE process, DWORD ms)
{
    DWORD code = 0xdead;
    if (!process) return code;
    if (WaitForSingleObject(process, ms)) { TerminateProcess(process, 0xbad); WaitForSingleObject(process, 2000); }
    GetExitCodeProcess(process, &code);
    CloseHandle(process);
    return code;
}

static char *slurp(const char *path)
{
    static char buf[65536];
    DWORD got = 0;
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    buf[0] = 0;
    if (f == INVALID_HANDLE_VALUE) return buf;
    ReadFile(f, buf, sizeof(buf) - 1, &got, NULL);
    buf[got] = 0;
    CloseHandle(f);
    return buf;
}

static void spit(const char *path, const char *data, DWORD len)
{
    HANDLE f = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    WriteFile(f, data, len, &len, NULL);
    CloseHandle(f);
}

static BOOL screen_has(const char *text)
{
    static char buf[80 * 300 + 1];
    CONSOLE_SCREEN_BUFFER_INFO info;
    HANDLE con = CreateFileA("CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    COORD origin = { 0, 0 };
    DWORD got = 0, n;

    GetConsoleScreenBufferInfo(con, &info);
    n = info.dwSize.X * info.dwSize.Y;
    if (n > sizeof(buf) - 1) n = sizeof(buf) - 1;
    ReadConsoleOutputCharacterA(con, buf, n, origin, &got);
    buf[got] = 0;
    CloseHandle(con);
    return strstr(buf, text) != NULL;
}

static void clear_screen(void)
{
    CONSOLE_SCREEN_BUFFER_INFO info;
    HANDLE con = CreateFileA("CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    COORD origin = { 0, 0 };
    DWORD n;
    GetConsoleScreenBufferInfo(con, &info);
    FillConsoleOutputCharacterA(con, ' ', info.dwSize.X * info.dwSize.Y, origin, &n);
    SetConsoleCursorPosition(con, origin);
    CloseHandle(con);
}

int main(void)
{
    HANDLE p;
    DWORD code, t0, ms;
    char *out, big[8192];
    int i, n;

    FreeConsole();
    check(AllocConsole(), "a console of the probe's own (AllocConsole)");
    {
        SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };
        conin = CreateFileA("CONIN$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, NULL);
        conout = CreateFileA("CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, NULL);
    }

    /* timeout.exe */
    t0 = GetTickCount();
    code = finish(start("timeout /t 2 /nobreak", NULL, "t1.txt"), 20000);
    ms = GetTickCount() - t0;
    printf("timeout /t 2 /nobreak: %lu ms, exit %lu: %s\n", ms, code, slurp("t1.txt"));
    check(code == 0 && ms >= 1800 && ms < 6000, "timeout /t 2 /nobreak waits two seconds");
    check(strstr(slurp("t1.txt"), "Waiting for 2 seconds, press CTRL+C to quit ...") != NULL, "timeout says what it waits for");
    t0 = GetTickCount();
    p = start("timeout /t 30", NULL, "t2.txt");
    Sleep(1500);
    type_key('k');
    code = finish(p, 20000);
    ms = GetTickCount() - t0;
    check(code == 0 && ms < 8000, "timeout /t 30 ends at a key press");
    t0 = GetTickCount();
    p = start("timeout /t 30 /nobreak", NULL, "t3.txt");
    Sleep(1000);
    type_key('k');
    check(WaitForSingleObject(p, 2000) == WAIT_TIMEOUT, "timeout /nobreak ignores keys");
    TerminateProcess(p, 0); CloseHandle(p);
    spit("in.txt", "x\r\n", 3);
    code = finish(start("timeout /t 5", "in.txt", "t4.txt"), 10000);
    check(code == 1 && strstr(slurp("t4.txt"), "Input redirection is not supported"), "timeout refuses redirected input");
    code = finish(start("timeout /t 100000", NULL, "t5.txt"), 10000);
    check(code == 1 && strstr(slurp("t5.txt"), "Valid range is -1 to 99999"), "timeout refuses a value out of range");

    /* choice.exe */
    p = start("choice /c ABC /m Pick", NULL, "c1.txt");
    Sleep(1000);
    type_key('x');      /* not a choice: ignored */
    type_key('b');
    code = finish(p, 10000);
    printf("choice: exit %lu: %s\n", code, slurp("c1.txt"));
    check(code == 2, "choice /c ABC: b (any case) is the second choice, exit code 2");
    check(strstr(slurp("c1.txt"), "Pick [A,B,C]?B") != NULL, "choice prompts \"Pick [A,B,C]?\" and echoes the key");
    t0 = GetTickCount();
    code = finish(start("choice /t 1 /d n /n", NULL, "c2.txt"), 10000);
    ms = GetTickCount() - t0;
    check(code == 2 && ms >= 800, "choice /t 1 /d n takes the default after a second (exit 2)");
    check(strstr(slurp("c2.txt"), "[Y,N]") == NULL, "choice /n hides the keys");
    spit("y.txt", "y\r\n", 3);
    code = finish(start("choice", "y.txt", "c3.txt"), 10000);
    check(code == 1, "echo y| choice: the redirected y is the first choice (exit 1)");
    code = finish(start("choice /c 11", NULL, "c4.txt"), 10000);
    check(code == 255, "choice refuses duplicate choices (exit 255)");
    code = finish(start("choice /t 5", NULL, "c5.txt"), 10000);
    check(code == 255, "choice /t without /d is refused (exit 255)");

    /* more.com, output not the console: the text through, tabs expanded */
    for (n = 0, i = 1; i <= 100; i++) n += sprintf(big + n, "line %d\r\n", i);
    n += sprintf(big + n, "a\tb\r\n\r\n\r\n\r\nend\r\n");
    spit("big.txt", big, n);
    code = finish(start("more.com", "big.txt", "m1.txt"), 10000);
    out = slurp("m1.txt");
    check(code == 0 && strstr(out, "line 1\r\n") && strstr(out, "line 100\r\n"), "type file | more (not the console): every line");
    check(strstr(out, "a       b\r\n") != NULL, "more expands tabs to 8 columns");
    code = finish(start("more.com /s +99", "big.txt", "m2.txt"), 10000);
    out = slurp("m2.txt");
    check(!strncmp(out, "line 100\r\n", 10) && strstr(out, "a       b\r\n\r\nend\r\n"), "more +99 starts at line 100, /S squeezes blank lines");
    code = finish(start("more.com big.txt", NULL, "m3.txt"), 10000);
    check(strstr(slurp("m3.txt"), "line 50\r\n") != NULL, "more FILE");
    /* on the console: a page, the prompt, Space, Q */
    clear_screen();
    p = start("more.com big.txt", NULL, NULL);
    Sleep(1500);
    check(screen_has("-- More (") && screen_has("line 1 ") && !screen_has("line 60 "), "more pages on the console: a screenful, then \"-- More (n%) --\"");
    check(WaitForSingleObject(p, 0) == WAIT_TIMEOUT, "more waits at the prompt");
    type_key(' ');
    Sleep(800);
    check(screen_has("line 30 "), "Space shows the next page");
    type_key('q');
    check(WaitForSingleObject(p, 5000) == WAIT_OBJECT_0, "Q quits");
    CloseHandle(p);

    /* clip.exe */
    spit("clip.txt", "\xef\xbb\xbfh\xc3\xa9llo clip\r\n", 16);
    code = finish(start("clip", "clip.txt", "k1.txt"), 10000);
    check(code == 0, "clip < file exits 0");
    if (OpenClipboard(NULL))
    {
        HANDLE data = GetClipboardData(CF_UNICODETEXT);
        WCHAR *text = data ? GlobalLock(data) : NULL;
        if (text) { WCHAR *c; printf("clipboard:"); for (c = text; *c; c++) printf(" %04x", *c); printf("\n"); }
        check(text && !wcscmp(text, L"h\xe9llo clip\r\n"), "the file's text (UTF-8 with a BOM) is on the clipboard");
        if (text) GlobalUnlock(data);
        CloseClipboard();
    }
    else check(0, "OpenClipboard");

    /* tree.com */
    CreateDirectoryA("tr", NULL); CreateDirectoryA("tr\\a", NULL); CreateDirectoryA("tr\\a\\sub", NULL);
    CreateDirectoryA("tr\\b", NULL);
    spit("tr\\top.txt", "x", 1); spit("tr\\a\\fa.txt", "x", 1); spit("tr\\b\\fb.txt", "x", 1);
    code = finish(start("tree.com tr /f /a", NULL, "tr.txt"), 10000);
    out = slurp("tr.txt");
    printf("tree:\n%s", out);
    check(code == 0 && strstr(out, "Volume serial number is ") &&
          strstr(out, "\\TR\r\n|   top.txt\r\n|\r\n+---a\r\n|   |   fa.txt\r\n|   |\r\n|   \\---sub\r\n\\---b\r\n        fb.txt\r\n"),
          "tree /f /a draws the folders and files as Windows' tree does");
    code = finish(start("tree.com tr\\a\\sub", NULL, "tr2.txt"), 10000);
    check(strstr(slurp("tr2.txt"), "No subfolders exist") != NULL, "tree of a folder without subfolders says so");

    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures;
}
