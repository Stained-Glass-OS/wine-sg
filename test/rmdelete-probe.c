/* rmdelete-probe: "probe <path> [ask]" deletes <path> with FOF_ALLOWUNDO (to the Recycle Bin
 * where there is one), as File Explorer's Delete does: without "ask" silently
 * (FOF_NOCONFIRMATION), with "ask" as File Explorer (FOF_NOCONFIRMATION | FOF_WANTNUKEWARNING:
 * asked only where it would be deleted for good). Prints the drive's type and the result. */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

int wmain(int argc, WCHAR **argv)
{
    SHFILEOPSTRUCTW op = {0};
    WCHAR from[MAX_PATH + 2] = {0}, root[4] = L"?:\\";
    int ret;

    if (argc < 2) return 2;
    lstrcpynW(from, argv[1], MAX_PATH);
    root[0] = from[0];
    printf("type %u\n", GetDriveTypeW(root));
    op.wFunc = FO_DELETE;
    op.pFrom = from;
    op.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_NOERRORUI;
    if (argc > 2 && !lstrcmpW(argv[2], L"ask")) op.fFlags |= FOF_WANTNUKEWARNING;
    else op.fFlags |= FOF_SILENT;
    ret = SHFileOperationW(&op);
    printf("ret %d aborted %d gone %d\n", ret, op.fAnyOperationsAborted,
           GetFileAttributesW(from) == INVALID_FILE_ATTRIBUTES);
    fflush(stdout);
    return 0;
}
