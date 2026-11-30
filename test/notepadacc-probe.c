/* notepadacc-probe: what a screen reader in another process reads of
 * Notepad's editor (wine-sg 9360): an edit (ROLE_SYSTEM_TEXT) named "Text
 * Editor", its text the value. Starts notepad.exe, sets the text with
 * WM_SETTEXT, reads it through oleacc.
 *
 * Copyright (C) 2026 Stained Glass OS contributors
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#include <windows.h>
#include <ole2.h>
#include <oleacc.h>
#include <stdio.h>

static int failures;
static void ok(int cond, const char *what) { printf("%s  %s\n", cond ? "PASS" : "FAIL", what); if (!cond) failures++; fflush(stdout); }

int main(void)
{
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    HWND main_wnd = NULL, ed;
    IAccessible *acc = NULL;
    VARIANT id, role;
    BSTR s = NULL;
    char cmd[] = "notepad.exe";
    int i;

    CoInitialize(NULL);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) { ok(0, "notepad started"); return 1; }
    for (i = 0; i < 150 && !(main_wnd = FindWindowW(L"Notepad", NULL)); i++) Sleep(100);
    ok(main_wnd != NULL, "Notepad's window");
    if (!main_wnd) return 1;
    Sleep(1500);
    ed = FindWindowExW(main_wnd, NULL, L"SgNotepadEditor", NULL);
    ok(ed != NULL, "its editor");
    if (!ed) return 1;
    SendMessageW(ed, WM_SETTEXT, 0, (LPARAM)L"Hello from the gate");
    ok(SUCCEEDED(AccessibleObjectFromWindow(ed, OBJID_CLIENT, &IID_IAccessible, (void **)&acc)) && acc, "an IAccessible");
    if (!acc) return 1;
    V_VT(&id) = VT_I4; V_I4(&id) = CHILDID_SELF;
    VariantInit(&role);
    ok(SUCCEEDED(IAccessible_get_accRole(acc, id, &role)) && V_VT(&role) == VT_I4 && V_I4(&role) == ROLE_SYSTEM_TEXT,
       "an edit (ROLE_SYSTEM_TEXT), not a pane");
    ok(IAccessible_get_accName(acc, id, &s) == S_OK && s && !wcscmp(s, L"Text Editor"), "named \"Text Editor\", as Windows Notepad's");
    SysFreeString(s); s = NULL;
    ok(IAccessible_get_accValue(acc, id, &s) == S_OK && s && !wcscmp(s, L"Hello from the gate"), "its text the value");
    SysFreeString(s);
    IAccessible_Release(acc);
    TerminateProcess(pi.hProcess, 0);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
