/* cwdref-probe.exe: the current directory as Cygwin and MSYS2 programs find and replace it (winsup/cygwin/x86_64/fastcwd.cc,
 * path.cc), a directory longer than MAX_PATH, one renamed under us, and one thread changing it while others use it. 32-bit:
 * without Cygwin's part, which is 64-bit only there. Built by test/cwdref-gate.sh. */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN64
struct cwd { LONG ref; HANDLE handle; ULONG dismount; UNICODE_STRING path; LONG chars; WCHAR __attribute__((aligned(8))) buffer[1]; };
#endif
struct params { ULONG alloc, size, flags, debug; HANDLE console; ULONG cflags; HANDLE in, out, err; UNICODE_STRING cwd; HANDLE cwd_handle; UNICODE_STRING dll, image, cmdline; };
static int fails;
static void ok( int c, const char *t ) { printf( "%s  %s\n", c ? "PASS" : "FAIL", t ); fflush( stdout ); fails += !c; }
#ifdef _WIN64
static const BYTE *find( const BYTE *p, int n, const char *pat, int len ) { int i; for (i = 0; i + len <= n; i++) if (!memcmp( p + i, pat, len )) return p + i; return NULL; }
#define REL(p, n) ((const BYTE *)(p) + (n) + *(const LONG *)((p) + (n) - 4))
static struct cwd **search( void )
{
    HMODULE nt = GetModuleHandleA( "ntdll.dll" );
    const BYTE *get = (void *)GetProcAddress( nt, "RtlGetCurrentDirectory_U" ), *enter = (void *)GetProcAddress( nt, "RtlEnterCriticalSection" ), *p, *use;
    BYTE *peb = (BYTE *)NtCurrentTeb()->ProcessEnvironmentBlock;
    if (!(p = memchr( get, 0xe8, 80 ))) return NULL;
    use = REL( p, 5 );
    if (use < (BYTE *)nt || use > (BYTE *)nt + 0x1000000) return NULL;
    if (!(p = find( use, 120, "\x48\x8d\x0d", 3 )) || REL( p, 7 ) != *(BYTE **)(peb + 0x38) /* FastPebLock */) return NULL;
    p += 7; if (*p != 0xe8 || REL( p, 5 ) != enter) return NULL;
    if (!(p = find( p + 5, 40, "\x48\x8b\x1d", 3 )) || memcmp( p + 7, "\x48\x85\xdb", 3 )) return NULL;
    return (struct cwd **)REL( p, 7 );
}
#endif
static WCHAR win[MAX_PATH], sys[MAX_PATH], longdir[1000];
static LONG stop, bad, asked, started;
static BOOL known( const WCHAR *d ) { return !wcsicmp( d, win ) || !wcsicmp( d, sys ) || (longdir[0] && !wcsicmp( d, longdir )); }
/* our own program in a directory not named: 0 = it has DIR (or, DIR NULL, one of the three) and its strings are whole */
static int child_in( const WCHAR *mode )
{
    WCHAR cmd[600], self[MAX_PATH], title[] = L"a title behind the directory"; STARTUPINFOW si = { sizeof(si) }; PROCESS_INFORMATION pi; DWORD code = 99;
    GetModuleFileNameW( NULL, self, MAX_PATH ); si.lpTitle = title; swprintf( cmd, 600, L"\"%ls\" %ls the last word", self, mode );
    if (!CreateProcessW( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi )) return 1000 + GetLastError();
    if (WaitForSingleObject( pi.hProcess, 20000 )) { TerminateProcess( pi.hProcess, 98 ); WaitForSingleObject( pi.hProcess, 5000 ); }
    GetExitCodeProcess( pi.hProcess, &code ); CloseHandle( pi.hProcess ); CloseHandle( pi.hThread ); return code;
}
static DWORD WINAPI changer( void *arg ) { int i; for (i = 0; !stop; i++) SetCurrentDirectoryW( i % 3 == 0 ? win : i % 3 == 1 ? sys : longdir ); return i; }
static DWORD WINAPI asker( void *arg )
{
    WCHAR b[1200], *e; DWORD n;
    while (!stop)
    {
        n = GetFullPathNameW( L"x", 1200, b, NULL );
        if (!n || n >= 1200 || !(e = wcsrchr( b, '\\' ))) { InterlockedIncrement( &bad ); continue; }
        *e = 0; if (!known( b )) { if (InterlockedIncrement( &bad ) < 4) printf( "full path %ls\n", b ); }
        n = GetCurrentDirectoryW( 1200, b ); if (!n || n >= 1200 || !known( b )) { if (InterlockedIncrement( &bad ) < 4) printf( "directory %ls\n", b ); }
        InterlockedIncrement( &asked );
    }
    return 0;
}
static DWORD WINAPI starter( void *arg )
{
    int r; while (!stop) { if ((r = child_in( L"any" ))) { printf( "child %d\n", r ); InterlockedIncrement( &bad ); } InterlockedIncrement( &started ); }
    return 0;
}
static void more( const WCHAR *tmp )
{
    static const WCHAR part[] = L"a_part_of_a_long_directory_with_quite_a_lot_of_letters_in_its_name_so_that_few_do";
    WCHAR up[1000], moved[MAX_PATH], buf[1200]; HANDLE t[5]; int i, r; DWORD id;
    /* longer than MAX_PATH */
    swprintf( up, 1000, L"\\\\?\\%ls\\cwdref_long", tmp ); CreateDirectoryW( up, NULL );
    for (i = 0; i < 4; i++) { wcscat( up, L"\\" ); wcscat( up, part ); CreateDirectoryW( up, NULL ); }
    r = SetCurrentDirectoryW( up );
    ok( r && GetCurrentDirectoryW( 1200, buf ) == wcslen( up ) - 4 && !wcsicmp( buf, up + 4 ), "a directory of more than MAX_PATH letters" );
    wcscpy( longdir, buf );
    r = child_in( L"any" ); printf( "long child %d\n", r ); ok( !r, "a child started from it has it, its command line and title whole" );
    /* its name changed under us */
    SetCurrentDirectoryW( win ); swprintf( up, 1000, L"%ls\\cwdref_a", tmp ); CreateDirectoryW( up, NULL ); wcscat( up, L"\\in" ); CreateDirectoryW( up, NULL );
    SetCurrentDirectoryW( up ); *wcsrchr( up, '\\' ) = 0; swprintf( moved, MAX_PATH, L"%ls\\cwdref_b", tmp );
    r = MoveFileW( up, moved ); i = child_in( L"alive" ); printf( "renamed %d child %d\n", r, i );
    ok( GetCurrentDirectoryW( 1200, buf ) && wcsstr( buf, L"cwdref_a" ) && (!i || i > 1000), "with the directory above it renamed: the program goes on, a child starts or is refused" );
    ok( SetCurrentDirectoryW( sys ) && GetCurrentDirectoryW( 1200, buf ) && !wcsicmp( buf, sys ), "and it can leave" );
    if (!r) wcscpy( moved, up ); swprintf( buf, 1200, L"%ls\\in", moved ); RemoveDirectoryW( buf ); RemoveDirectoryW( moved );
    /* one thread changes, others ask and start programs */
    t[0] = CreateThread( NULL, 0, changer, NULL, 0, &id ); for (i = 1; i < 4; i++) t[i] = CreateThread( NULL, 0, asker, NULL, 0, &id );
    t[4] = CreateThread( NULL, 0, starter, NULL, 0, &id ); Sleep( 5000 ); stop = 1;
    r = WaitForMultipleObjects( 5, t, TRUE, 30000 ); GetExitCodeThread( t[0], &id ); printf( "changed %lu asked %ld started %ld wrong %ld\n", id, asked, started, bad );
    ok( !r && id > 100 && asked > 100 && started > 1 && !bad, "five seconds of changes in one thread: full paths and children in others see whole ones" );
    ok( HeapValidate( GetProcessHeap(), 0, NULL ), "and the heap is whole" );
    SetCurrentDirectoryW( win );
}
int main( int argc, char **argv )
{
    struct params *pp = *(struct params **)((BYTE *)NtCurrentTeb()->ProcessEnvironmentBlock + (sizeof(void *) == 8 ? 0x20 : 0x10));
    WCHAR buf[600], tmp[MAX_PATH]; DWORD flags; int i;
#ifdef _WIN64
    struct cwd **ref, *old, *mine; WCHAR deep[MAX_PATH]; CRITICAL_SECTION *lock; HANDLE h;
#endif
    GetSystemDirectoryW( sys, MAX_PATH ); GetWindowsDirectoryW( win, MAX_PATH );
    if (argc > 4 && (!strcmp( argv[1], "any" ) || !strcmp( argv[1], "alive" )))
    {
        STARTUPINFOW si; WCHAR b[1200];
        GetStartupInfoW( &si ); if (wcscmp( si.lpTitle, L"a title behind the directory" ) || strcmp( argv[4], "word" )) return 97;
        if (argv[1][1] == 'l') return 0;
        if (!GetCurrentDirectoryW( 1200, b )) return 96;
        return !wcsicmp( b, win ) || !wcsicmp( b, sys ) || wcslen( b ) > MAX_PATH ? 0 : 95;
    }
    if (argc > 1 && !strcmp( argv[1], "first" ))   /* started from Linux: what the process parameters hold */
    {
        WCHAR b[4200]; GetCurrentDirectoryW( 4200, b );
        printf( "dir=%ls\nparam=%.*ls\nimage=%ls\ncmdline=%ls\n", b, pp->cwd.Length / 2, pp->cwd.Buffer, pp->image.Buffer, pp->cmdline.Buffer ); return 0;
    }
    if (argc > 1) { GetCurrentDirectoryW( 600, buf ); printf( "child %ls\n", buf ); return 0; }
    GetTempPathW( MAX_PATH, tmp ); tmp[wcslen( tmp ) - 1] = 0;
#ifdef _WIN64
    ref = search(); ok( ref != NULL, "the pointer to the current directory is found in RtlGetCurrentDirectory_U" );
#endif
    ok( SetCurrentDirectoryW( sys ) && GetCurrentDirectoryW( 600, buf ) && !wcsicmp( buf, sys ), "SetCurrentDirectory, GetCurrentDirectory" );
    for (i = 0; i < 2000; i++) { SetCurrentDirectoryW( win ); SetCurrentDirectoryW( sys ); }
    GetProcessHandleCount( GetCurrentProcess(), &flags ); ok( flags < 500, "4000 changes leave no handles behind" );
    ok( pp->cwd.Length == wcslen( sys ) * 2 + 2 && !wcsnicmp( pp->cwd.Buffer, sys, wcslen( sys )) && pp->cwd_handle, "the process parameters have it, with a handle" );
#ifdef _WIN64
    if (!ref) { printf( "done %d\n", fails ); return 1; }
    old = *ref;
    ok( old && old->handle == pp->cwd_handle && old->path.Buffer == old->buffer && pp->cwd.Buffer == old->buffer && old->path.Length == pp->cwd.Length, "it is what the process parameters point into" );
    SetCurrentDirectoryW( win ); ok( *ref != old || (*ref)->handle, "a new directory is a new one" );
    /* what Cygwin does for a chdir: its own, just large enough */
    wcscpy( buf, tmp ); wcscat( buf, L"\\" );
    h = CreateFileW( tmp, FILE_TRAVERSE | SYNCHRONIZE, 7, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0 );
    mine = HeapAlloc( GetProcessHeap(), 0, sizeof(*mine) + (wcslen( buf ) + 1) * 2 );
    mine->ref = 1; mine->handle = h; mine->dismount = 0; mine->chars = 0; wcscpy( mine->buffer, buf );
    mine->path.Buffer = mine->buffer; mine->path.Length = wcslen( buf ) * 2; mine->path.MaximumLength = mine->path.Length + 2;
    lock = *(CRITICAL_SECTION **)((BYTE *)NtCurrentTeb()->ProcessEnvironmentBlock + 0x38);
    EnterCriticalSection( lock ); old = *ref; *ref = mine; pp->cwd = mine->path; pp->cwd_handle = h; LeaveCriticalSection( lock );
    if (!InterlockedDecrement( &old->ref )) { CloseHandle( old->handle ); HeapFree( GetProcessHeap(), 0, old ); }
    ok( GetCurrentDirectoryW( 600, buf ) && !wcsicmp( buf, tmp ), "replaced as Cygwin does: GetCurrentDirectory answers the new one" );
    ok( GetFullPathNameW( L"a", 600, buf, NULL ) && !wcsnicmp( buf, tmp, wcslen( tmp ) ), "and relative paths follow it" );
    { STARTUPINFOA si = { sizeof(si) }; PROCESS_INFORMATION pi; char cmd[600]; sprintf( cmd, "\"%s\" child", argv[0] );
      if (CreateProcessA( NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi )) WaitForSingleObject( pi.hProcess, 20000 ); }
    wsprintfW( deep, L"%s\\a_directory_with_quite_a_long_name_so_that_it_needs_more_room_than_the_one_before_it_had_for_its_own", tmp ); CreateDirectoryW( deep, NULL );
    ok( SetCurrentDirectoryW( deep ) && GetCurrentDirectoryW( 600, buf ) && !wcsicmp( buf, deep ), "then SetCurrentDirectory to a longer path" );
    ok( HeapValidate( GetProcessHeap(), 0, NULL ) && *ref != mine, "in room of its own: the heap is whole" );
    ok( !GetHandleInformation( h, &flags ), "and the replaced one's handle was closed" );
    SetCurrentDirectoryW( win ); RemoveDirectoryW( deep );
#endif
    more( tmp );
    printf( "done %d\n", fails ); return fails;
}
