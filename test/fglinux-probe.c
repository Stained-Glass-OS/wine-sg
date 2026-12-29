/* a program the person works in, that starts a Linux one when its left half is clicked (wine-sg 8958); says who is in front */
#include <windows.h>
#include <stdio.h>
static char cmd[600];
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    static char last[64];
    if (m == WM_TIMER) { char n[64] = "none"; GetClassNameA(GetForegroundWindow(), n, 64); if (strcmp(n, last)) { strcpy(last, n); printf("front %s\n", n); fflush(stdout); } }
    if (m == WM_LBUTTONDOWN) {
        STARTUPINFOA si = {sizeof(si)}; PROCESS_INFORMATION pi; BOOL r = 0; char c[600];
        if (LOWORD(l) < 150) { strcpy(c, cmd); r = CreateProcessA(NULL, c, 0, 0, 0, CREATE_NO_WINDOW, 0, 0, &si, &pi); }
        printf("click started=%d\n", r); fflush(stdout); }
    if (m == WM_CHAR) { printf("key\n"); fflush(stdout); }
    return DefWindowProcA(h, m, w, l);
}
int main(int c, char **v)
{
    WNDCLASSA k = {0}; MSG m; HWND h; char *p;
    sprintf(cmd, "\\\\?\\unix%s", v[1]); for (p = cmd + 8; *p; p++) if (*p == '/') *p = '\\';
    k.lpfnWndProc = proc; k.lpszClassName = c > 2 ? "fgother" : "fgapp"; k.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1); RegisterClassA(&k);
    h = CreateWindowA(k.lpszClassName, "fgapp", WS_POPUP | WS_VISIBLE, 600, c > 2 ? 320 : 20, 300, 200, 0, 0, 0, 0);
    SetTimer(h, 1, 100, 0); printf("up\n"); fflush(stdout);
    while (GetMessageA(&m, 0, 0, 0)) { TranslateMessage(&m); DispatchMessageA(&m); } return 0;
}
