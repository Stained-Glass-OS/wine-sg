/* test/fdtitle-gate.sh (patches/sg/8343): the file dialogs' title when a program sets an empty one
 * (WPF always calls IFileDialog::SetTitle(Title), "" by default): the dialog's own, "Open" or "Save
 * As", as on Windows; a title set is shown. Prints each shown dialog's caption. */
#define COBJMACROS
#include <windows.h>
#include <shobjidl.h>
#include <stdio.h>

static DWORD pid;
static WCHAR caption[256];

static BOOL CALLBACK find(HWND h, LPARAM l)
{
    DWORD p;
    WCHAR c[64];
    GetWindowThreadProcessId(h, &p);
    if (p != pid || !IsWindowVisible(h)) return TRUE;
    GetClassNameW(h, c, 64);
    if (lstrcmpW(c, L"#32770")) return TRUE;
    GetWindowTextW(h, caption, 256);
    PostMessageW(h, WM_COMMAND, IDCANCEL, 0);
    return FALSE;
}

static DWORD WINAPI closer(void *arg)
{
    int i;
    for (i = 0; i < 100 && !caption[0]; i++)
    {
        Sleep(100);
        EnumWindows(find, 0);
        if (caption[0] || i > 30) break;
    }
    return 0;
}

static void show(BOOL save, const WCHAR *title, const char *what)
{
    IFileDialog *d;
    HANDLE t;

    caption[0] = 0;
    if (FAILED(CoCreateInstance(save ? &CLSID_FileSaveDialog : &CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER,
                                &IID_IFileDialog, (void **)&d))) { printf("%s: no dialog\n", what); return; }
    if (title) IFileDialog_SetTitle(d, title);
    t = CreateThread(NULL, 0, closer, NULL, 0, NULL);
    IFileDialog_Show(d, NULL);
    WaitForSingleObject(t, 15000);
    printf("%s: '%ls'\n", what, caption);
    IFileDialog_Release(d);
}

int main(void)
{
    CoInitialize(NULL);
    pid = GetCurrentProcessId();
    show(FALSE, L"", "open empty");
    show(TRUE, L"", "save empty");
    show(FALSE, L"Pick a video", "open titled");
    return 0;
}
