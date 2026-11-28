/* mode.com and forfiles.exe (patches/sg/8109; test/modeforfiles-gate.sh): batch files size the
 * console and switch its code page with mode ("mode con: cols=120 lines=40", "mode con cp
 * select=65001") and clean up old files with forfiles ("forfiles /m *.log /d -7 /c "cmd /c del
 * @path""). Wine had neither. */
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

static void set_age(const char *path, int days)
{
    HANDLE f = CreateFileA(path, FILE_WRITE_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    FILETIME ft;
    ULARGE_INTEGER v;
    GetSystemTimeAsFileTime(&ft);
    v.LowPart = ft.dwLowDateTime; v.HighPart = ft.dwHighDateTime;
    v.QuadPart -= (ULONGLONG)days * 864000000000ull;
    ft.dwLowDateTime = v.LowPart; ft.dwHighDateTime = v.HighPart;
    SetFileTime(f, NULL, NULL, &ft);
    CloseHandle(f);
}

int main(void)
{
    CONSOLE_SCREEN_BUFFER_INFO info;
    DWORD code;
    char *out;

    FreeConsole();
    check(AllocConsole(), "a console of the probe's own (AllocConsole)");
    {
        SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };
        conin = CreateFileA("CONIN$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, NULL);
        conout = CreateFileA("CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, NULL);
    }

    /* mode.com */
    code = finish(start("mode.com con", NULL, "m1.txt"), 10000);
    out = slurp("m1.txt");
    printf("%s", out);
    check(code == 0 && strstr(out, "Status for device CON:") && strstr(out, "Columns:") && strstr(out, "Code page:"),
          "mode con shows the console's status");
    code = finish(start("mode.com con: cols=100 lines=40", NULL, "m2.txt"), 10000);
    GetConsoleScreenBufferInfo(conout, &info);
    printf("console %dx%d\n", info.dwSize.X, info.dwSize.Y);
    check(code == 0 && info.dwSize.X == 100 && info.dwSize.Y == 40, "mode con: cols=100 lines=40 sizes the console");
    code = finish(start("mode.com 90,30", NULL, "m3.txt"), 10000);
    GetConsoleScreenBufferInfo(conout, &info);
    check(code == 0 && info.dwSize.X == 90 && info.dwSize.Y == 30, "mode 90,30 too");
    code = finish(start("mode.com con cp select=65001", NULL, "m4.txt"), 10000);
    check(code == 0 && GetConsoleOutputCP() == 65001 && GetConsoleCP() == 65001, "mode con cp select=65001 switches the code page");
    code = finish(start("mode.com con: cols=5", NULL, "m5.txt"), 10000);
    check(code == 1 && strstr(slurp("m5.txt"), "Invalid parameter"), "mode refuses a size too small");
    code = finish(start("mode.com bogus", NULL, "m6.txt"), 10000);
    check(code == 1 && strstr(slurp("m6.txt"), "Illegal device name"), "mode refuses a device it does not know");

    /* forfiles.exe */
    CreateDirectoryA("ff", NULL); CreateDirectoryA("ff\\sub", NULL);
    spit("ff\\old.log", "x", 1); spit("ff\\new.log", "xy", 2); spit("ff\\keep.txt", "x", 1); spit("ff\\sub\\deep.log", "x", 1);
    set_age("ff\\old.log", 30);
    code = finish(start("forfiles /p ff /m *.log /c \"cmd /c echo [@fname] [@ext] @isdir @fsize\"", NULL, "f1.txt"), 20000);
    out = slurp("f1.txt");
    printf("%s", out);
    check(code == 0 && strstr(out, "[\"old\"] [\"log\"] FALSE 1") && strstr(out, "[\"new\"] [\"log\"] FALSE 2") && !strstr(out, "keep"),
          "forfiles /m *.log runs the command for each match with @fname @ext @isdir @fsize");
    code = finish(start("forfiles /p ff /s /m *.log /c \"cmd /c echo @relpath\"", NULL, "f2.txt"), 20000);
    out = slurp("f2.txt");
    check(code == 0 && strstr(out, "\".\\sub\\deep.log\"") && strstr(out, "\".\\old.log\""), "forfiles /s goes into subfolders; @relpath");
    code = finish(start("forfiles /p ff /m *.log /d -7 /c \"cmd /c del @path\"", NULL, "f3.txt"), 20000);
    check(code == 0 && GetFileAttributesA("ff\\old.log") == INVALID_FILE_ATTRIBUTES && GetFileAttributesA("ff\\new.log") != INVALID_FILE_ATTRIBUTES,
          "forfiles /d -7 /c \"cmd /c del @path\" deletes only the file older than 7 days");
    code = finish(start("forfiles /p ff /m *.zzz", NULL, "f4.txt"), 20000);
    check(code == 1 && strstr(slurp("f4.txt"), "No files found with the specified search criteria"), "no match: the error, exit code 1");
    code = finish(start("forfiles /p ff /m keep.txt /c \"cmd /c echo 0x41@file0x42\"", NULL, "f5.txt"), 20000);
    check(strstr(slurp("f5.txt"), "A\"keep.txt\"B") != NULL, "0xHH is the character");

    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures;
}
