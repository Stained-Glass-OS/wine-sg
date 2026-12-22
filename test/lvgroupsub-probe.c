/* lvgroupsub-probe: a report-view list view in group view (two groups, two rows each, two
 * columns). Each row's subitem rect (LVM_GETSUBITEMRECT, subitem 1) must be on the row's
 * own line: the same top and bottom as its item rect (LVM_GETITEMRECT). Prints one line per
 * row: "row I item TOP-BOTTOM sub TOP-BOTTOM". */
#define _WIN32_WINNT 0x0600
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>

int main( void )
{
    INITCOMMONCONTROLSEX icex = { sizeof(icex), ICC_LISTVIEW_CLASSES };
    LVCOLUMNW col = {0};
    LVGROUP group;
    LVITEMW item;
    HWND lv;
    int i;

    InitCommonControlsEx( &icex );
    lv = CreateWindowExW( 0, WC_LISTVIEWW, L"", WS_OVERLAPPEDWINDOW | WS_VISIBLE | LVS_REPORT,
                          0, 0, 400, 400, 0, 0, 0, 0 );
    col.mask = LVCF_WIDTH | LVCF_TEXT;
    col.cx = 150;
    col.pszText = (WCHAR *)L"Name";
    SendMessageW( lv, LVM_INSERTCOLUMNW, 0, (LPARAM)&col );
    col.pszText = (WCHAR *)L"Publisher";
    SendMessageW( lv, LVM_INSERTCOLUMNW, 1, (LPARAM)&col );
    SendMessageW( lv, LVM_ENABLEGROUPVIEW, TRUE, 0 );
    for (i = 0; i < 2; i++)
    {
        memset( &group, 0, sizeof(group) );
        group.cbSize = sizeof(group);
        group.mask = LVGF_HEADER | LVGF_GROUPID;
        group.pszHeader = (WCHAR *)(i ? L"B" : L"A");
        group.iGroupId = i + 1;
        SendMessageW( lv, LVM_INSERTGROUP, -1, (LPARAM)&group );
    }
    for (i = 0; i < 4; i++)
    {
        WCHAR name[16];
        swprintf( name, 16, L"row %d", i );
        memset( &item, 0, sizeof(item) );
        item.mask = LVIF_TEXT | LVIF_GROUPID;
        item.iItem = i;
        item.pszText = name;
        item.iGroupId = i / 2 + 1;
        SendMessageW( lv, LVM_INSERTITEMW, 0, (LPARAM)&item );
        item.mask = LVIF_TEXT;
        item.iSubItem = 1;
        item.pszText = (WCHAR *)L"pub";
        SendMessageW( lv, LVM_SETITEMTEXTW, i, (LPARAM)&item );
    }
    printf( "groupview %d\n", (int)SendMessageW( lv, LVM_ISGROUPVIEWENABLED, 0, 0 ) );
    for (i = 0; i < 4; i++)
    {
        RECT rc, sub;
        rc.left = LVIR_BOUNDS;
        SendMessageW( lv, LVM_GETITEMRECT, i, (LPARAM)&rc );
        sub.top = 1;
        sub.left = LVIR_BOUNDS;
        SendMessageW( lv, LVM_GETSUBITEMRECT, i, (LPARAM)&sub );
        printf( "row %d item %ld-%ld sub %ld-%ld\n", i, rc.top, rc.bottom, sub.top, sub.bottom );
    }
    DestroyWindow( lv );
    return 0;
}
