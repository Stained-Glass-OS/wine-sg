/* deskthumb-probe.c (wine-sg 8942): tells the shell a file type changed (SHCNE_ASSOCCHANGED), as an
 * installer or uninstaller does. test/deskthumb-gate.sh. */
#include <windows.h>
#include <shlobj.h>

int main( void )
{
    SHChangeNotify( SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL );
    return 0;
}
