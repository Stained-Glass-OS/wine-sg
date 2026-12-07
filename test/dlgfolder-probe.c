/* test/dlgfolder-gate.sh (patches/sg/8345): where a file dialog opens when the program names no folder.
 * GetSaveFileName with no lpstrInitialDir: from a current directory without files of the filter's
 * types it opens in Documents; with such files, in the current directory. And IFileSaveDialog's own
 * default folder (GetFolder before anything is set) is Documents. Prints the address box. */
#define COBJMACROS
#include <windows.h>
#include <commdlg.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <stdio.h>

static DWORD pid;
static WCHAR address[MAX_PATH];

static BOOL CALLBACK child(HWND h, LPARAM l)
{
    WCHAR c[64], t[MAX_PATH];
    GetClassNameW(h, c, 64);
    if (!lstrcmpiW(c, L"Edit") && GetWindowTextW(h, t, MAX_PATH) && t[1] == ':' && !address[0]) lstrcpyW(address, t);
    return TRUE;
}

static BOOL CALLBACK top(HWND h, LPARAM l)
{
    DWORD p;
    WCHAR c[64];
    GetWindowThreadProcessId(h, &p);
    if (p != pid || !IsWindowVisible(h)) return TRUE;
    GetClassNameW(h, c, 64);
    if (lstrcmpW(c, L"#32770")) return TRUE;
    EnumChildWindows(h, child, 0);
    if (address[0]) { PostMessageW(h, WM_COMMAND, IDCANCEL, 0); return FALSE; }
    return TRUE;
}

static DWORD WINAPI closer(void *arg)
{
    int i;
    for (i = 0; i < 60 && !address[0]; i++) { Sleep(200); EnumWindows(top, 0); }
    return 0;
}

static void save_dialog(const char *what)
{
    WCHAR file[MAX_PATH] = L"";
    OPENFILENAMEW ofn = { sizeof(ofn) };
    HANDLE t;

    address[0] = 0;
    ofn.lpstrFilter = L"Rich Text Format (*.rtf)\0*.rtf\0All files (*.*)\0*.*\0";
    ofn.lpstrFile = file;
    ofn.nMaxFile = MAX_PATH;
    ofn.Flags = OFN_EXPLORER | OFN_OVERWRITEPROMPT;
    t = CreateThread(NULL, 0, closer, NULL, 0, NULL);
    GetSaveFileNameW(&ofn);
    WaitForSingleObject(t, 20000);
    printf("%s: %ls\n", what, address);
}

int main(void)
{
    WCHAR docs[MAX_PATH], tmp[MAX_PATH], rtf[MAX_PATH];
    IFileDialog *d;
    IShellItem *item;
    WCHAR *name = NULL;
    HANDLE h;

    CoInitialize(NULL);
    pid = GetCurrentProcessId();
    SHGetFolderPathW(NULL, CSIDL_PERSONAL, NULL, 0, docs);
    printf("documents: %ls\n", docs);
    if (SUCCEEDED(CoCreateInstance(&CLSID_FileSaveDialog, NULL, CLSCTX_INPROC_SERVER, &IID_IFileDialog, (void **)&d)))
    {
        if (SUCCEEDED(IFileDialog_GetFolder(d, &item)))
        {
            IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &name);
            IShellItem_Release(item);
        }
        printf("default folder: %ls\n", name ? name : L"(none)");
        IFileDialog_Release(d);
    }
    GetTempPathW(MAX_PATH, tmp);
    lstrcatW(tmp, L"dlgfolder");
    CreateDirectoryW(tmp, NULL);
    SetCurrentDirectoryW(tmp);
    save_dialog("no rtf here");
    lstrcpyW(rtf, tmp);
    lstrcatW(rtf, L"\\a.rtf");
    h = CreateFileW(rtf, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    CloseHandle(h);
    save_dialog("an rtf here");
    printf("cwd: %ls\n", tmp);
    return 0;
}
