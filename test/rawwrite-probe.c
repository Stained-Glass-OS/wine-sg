/* rawwrite-probe: writes to a disk and its volumes, and Windows' guards for a
 * mounted volume (FSCTL_LOCK_VOLUME, FSCTL_DISMOUNT_VOLUME), volume reads, the
 * MBR's logical partitions -- for wine-sg's test/rawwrite-gate.sh (QA VM
 * scratch disks only). One command per run; prints key=value.
 *   layout N                      IOCTL_DISK_GET_DRIVE_LAYOUT(_EX) of PhysicalDriveN
 *   vread N OFF SECTOR            read a sector of the volume at OFF on disk N
 *   dwrite N LBA BYTE             write 512 x BYTE at LBA of PhysicalDriveN
 *   vwrite N OFF SECTOR BYTE how  write on the volume, how = none|lock|dismount
 *   lockpair N OFF                lock on one handle; another may not read, nor lock
 *   vopen N OFF                   open the volume for reading (a standard user: refused)
 *   update N                      IOCTL_DISK_UPDATE_PROPERTIES
 *   direct N                      IDENTIFY through IOCTL_ATA_PASS_THROUGH_DIRECT and IOCTL_SCSI_PASS_THROUGH_DIRECT */
#include <windows.h>
#include <winioctl.h>
#include <ntddscsi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>

static WCHAR volname[MAX_PATH];

/* the volume whose one extent starts at OFF on disk N */
static BOOL find_volume( DWORD disk, LONGLONG off )
{
    WCHAR name[MAX_PATH];
    HANDLE f = FindFirstVolumeW( name, MAX_PATH );
    if (f == INVALID_HANDLE_VALUE) return FALSE;
    do
    {
        VOLUME_DISK_EXTENTS ext;
        DWORD r;
        HANDLE h;
        size_t l = wcslen( name );
        if (l && name[l - 1] == '\\') name[l - 1] = 0;
        h = CreateFileW( name, 0, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
        if (h == INVALID_HANDLE_VALUE) continue;
        if (DeviceIoControl( h, IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS, NULL, 0, &ext, sizeof(ext), &r, NULL ) &&
            ext.Extents[0].DiskNumber == disk && ext.Extents[0].StartingOffset.QuadPart == off)
        {
            CloseHandle( h );
            wcscpy( volname, name );
            FindVolumeClose( f );
            return TRUE;
        }
        CloseHandle( h );
    } while (FindNextVolumeW( f, name, MAX_PATH ));
    FindVolumeClose( f );
    return FALSE;
}

static HANDLE open_disk( DWORD n, DWORD access )
{
    char path[32];
    sprintf( path, "\\\\.\\PhysicalDrive%lu", n );
    return CreateFileA( path, access, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
}

static BOOL rw_at( HANDLE h, LONGLONG off, BYTE *buf, BOOL write )
{
    OVERLAPPED ov;
    DWORD done = 0;
    memset( &ov, 0, sizeof(ov) );
    ov.Offset = (DWORD)off;
    ov.OffsetHigh = (DWORD)(off >> 32);
    return write ? WriteFile( h, buf, 512, &done, &ov ) && done == 512 : ReadFile( h, buf, 512, &done, &ov ) && done == 512;
}

#define RESULT(ok) ((ok) ? "ok" : "fail"), ((ok) ? 0 : GetLastError())

int main( int argc, char **argv )
{
    DWORD n = argc > 2 ? strtoul( argv[2], NULL, 10 ) : 0, r;
    LONGLONG off = argc > 3 ? _strtoi64( argv[3], NULL, 10 ) : 0;
    BYTE buf[512];
    HANDLE h, h2;
    BOOL ok;

    setvbuf( stdout, NULL, _IONBF, 0 );
    if (argc < 3) return 2;
    if (!strcmp( argv[1], "layout" ))
    {
        static BYTE out[65536];
        DRIVE_LAYOUT_INFORMATION_EX *l = (DRIVE_LAYOUT_INFORMATION_EX *)out;
        DRIVE_LAYOUT_INFORMATION *old = (DRIVE_LAYOUT_INFORMATION *)out;
        DWORD i, numbered = 0;
        h = open_disk( n, 0 );
        ok = DeviceIoControl( h, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, NULL, 0, out, sizeof(out), &r, NULL );
        if (!ok) { printf( "layout=fail error=%lu\n", GetLastError() ); return 0; }
        printf( "layout=ok style=%lu count=%lu\n", l->PartitionStyle, l->PartitionCount );
        for (i = 0; i < l->PartitionCount; i++)
        {
            PARTITION_INFORMATION_EX *p = &l->PartitionEntry[i];
            if (p->PartitionStyle == PARTITION_STYLE_MBR && p->Mbr.PartitionType)
                printf( "entry%lu=number:%lu type:%02x start:%lld length:%lld\n", i, p->PartitionNumber,
                        p->Mbr.PartitionType, p->StartingOffset.QuadPart, p->PartitionLength.QuadPart );
            if (p->PartitionNumber) numbered++;
        }
        printf( "numbered=%lu\n", numbered );
        CloseHandle( h );
        h = open_disk( n, GENERIC_READ );  /* the old form takes FILE_READ_ACCESS */
        ok = DeviceIoControl( h, IOCTL_DISK_GET_DRIVE_LAYOUT, NULL, 0, out, sizeof(out), &r, NULL );
        printf( "oldlayout=%s count=%lu\n", ok ? "ok" : "fail", ok ? old->PartitionCount : GetLastError() );
        return 0;
    }
    if (!strcmp( argv[1], "update" ))
    {
        h = open_disk( n, GENERIC_READ | GENERIC_WRITE );
        ok = DeviceIoControl( h, IOCTL_DISK_UPDATE_PROPERTIES, NULL, 0, NULL, 0, &r, NULL );
        printf( "update=%s error=%lu\n", RESULT( ok ) );
        return 0;
    }
    if (!strcmp( argv[1], "direct" ))
    {
        ATA_PASS_THROUGH_DIRECT apt;
        struct { SCSI_PASS_THROUGH_DIRECT spt; BYTE sense[32]; } sb;
        BYTE *id = VirtualAlloc( NULL, 4096, MEM_COMMIT, PAGE_READWRITE );
        char model[41];
        int i;

        h = open_disk( n, GENERIC_READ | GENERIC_WRITE );
        memset( &apt, 0, sizeof(apt) );
        apt.Length = sizeof(apt);
        apt.AtaFlags = ATA_FLAGS_DATA_IN;
        apt.DataTransferLength = 512;
        apt.TimeOutValue = 2;
        apt.DataBuffer = id;
        apt.CurrentTaskFile[5] = 0xa0;
        apt.CurrentTaskFile[6] = 0xec;
        ok = DeviceIoControl( h, IOCTL_ATA_PASS_THROUGH_DIRECT, &apt, sizeof(apt), &apt, sizeof(apt), &r, NULL );
        for (i = 0; i < 40; i += 2) { model[i] = id[54 + i + 1]; model[i + 1] = id[54 + i]; }
        model[40] = 0;
        for (i = 39; i >= 0 && model[i] == ' '; i--) model[i] = 0;
        if (ok) printf( "ata_direct=ok model=%s\n", model ); else printf( "ata_direct=fail error=%lu\n", GetLastError() );
        memset( id, 0, 512 );
        memset( &sb, 0, sizeof(sb) );
        sb.spt.Length = sizeof(sb.spt);
        sb.spt.CdbLength = 16;
        sb.spt.SenseInfoLength = sizeof(sb.sense);
        sb.spt.DataIn = SCSI_IOCTL_DATA_IN;
        sb.spt.DataTransferLength = 512;
        sb.spt.TimeOutValue = 2;
        sb.spt.DataBuffer = id;
        sb.spt.SenseInfoOffset = offsetof( typeof(sb), sense );
        sb.spt.Cdb[0] = 0x85; sb.spt.Cdb[1] = 4 << 1; sb.spt.Cdb[2] = 0x0e; sb.spt.Cdb[6] = 1;
        sb.spt.Cdb[13] = 0xa0; sb.spt.Cdb[14] = 0xec;
        ok = DeviceIoControl( h, IOCTL_SCSI_PASS_THROUGH_DIRECT, &sb, sizeof(sb), &sb, sizeof(sb), &r, NULL );
        for (i = 0; i < 40; i += 2) { model[i] = id[54 + i + 1]; model[i + 1] = id[54 + i]; }
        for (i = 39; i >= 0 && model[i] == ' '; i--) model[i] = 0;
        if (ok) printf( "scsi_direct=ok model=%s\n", model ); else printf( "scsi_direct=fail error=%lu\n", GetLastError() );
        return 0;
    }
    if (!strcmp( argv[1], "dwrite" ) && argc > 4)
    {
        LONGLONG lba = off;
        memset( buf, strtoul( argv[4], NULL, 16 ), 512 );
        h = open_disk( n, GENERIC_READ | GENERIC_WRITE );
        if (h == INVALID_HANDLE_VALUE) { printf( "dwrite=fail error=%lu\n", GetLastError() ); return 0; }
        ok = rw_at( h, lba * 512, buf, TRUE );
        printf( "dwrite=%s error=%lu\n", RESULT( ok ) );
        return 0;
    }
    if (!find_volume( n, off )) { printf( "volume=none\n" ); return 0; }
    printf( "volume=%ls\n", volname );
    if (!strcmp( argv[1], "vopen" ))
    {
        h = CreateFileW( volname, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
        printf( "vopen=%s error=%lu\n", RESULT( h != INVALID_HANDLE_VALUE ) );
        return 0;
    }
    h = CreateFileW( volname, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
    if (h == INVALID_HANDLE_VALUE) { printf( "open=fail error=%lu\n", GetLastError() ); return 0; }
    if (!strcmp( argv[1], "vread" ) && argc > 4)
    {
        ok = rw_at( h, _strtoi64( argv[4], NULL, 10 ) * 512, buf, FALSE );
        if (ok) printf( "vread=ok bytes56=%02x%02x\n", buf[0x38], buf[0x39] );
        else printf( "vread=fail error=%lu\n", GetLastError() );
    }
    else if (!strcmp( argv[1], "vwrite" ) && argc > 6)
    {
        if (!strcmp( argv[6], "lock" ))
        {
            ok = DeviceIoControl( h, FSCTL_LOCK_VOLUME, NULL, 0, NULL, 0, &r, NULL );
            printf( "lock=%s error=%lu\n", RESULT( ok ) );
        }
        else if (!strcmp( argv[6], "dismount" ))
        {
            ok = DeviceIoControl( h, FSCTL_DISMOUNT_VOLUME, NULL, 0, NULL, 0, &r, NULL );
            printf( "dismount=%s error=%lu\n", RESULT( ok ) );
        }
        memset( buf, strtoul( argv[5], NULL, 16 ), 512 );
        ok = rw_at( h, _strtoi64( argv[4], NULL, 10 ) * 512, buf, TRUE );
        printf( "vwrite=%s error=%lu\n", RESULT( ok ) );
        if (!strcmp( argv[6], "lock" ))
        {
            ok = DeviceIoControl( h, FSCTL_UNLOCK_VOLUME, NULL, 0, NULL, 0, &r, NULL );
            printf( "unlock=%s error=%lu\n", RESULT( ok ) );
        }
    }
    else if (!strcmp( argv[1], "lockpair" ))
    {
        ok = DeviceIoControl( h, FSCTL_LOCK_VOLUME, NULL, 0, NULL, 0, &r, NULL );
        printf( "lock=%s error=%lu\n", RESULT( ok ) );
        h2 = CreateFileW( volname, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
        ok = rw_at( h2, 0, buf, FALSE );
        printf( "other_read=%s error=%lu\n", RESULT( ok ) );
        ok = DeviceIoControl( h2, FSCTL_LOCK_VOLUME, NULL, 0, NULL, 0, &r, NULL );
        printf( "other_lock=%s error=%lu\n", RESULT( ok ) );
        ok = rw_at( h, 0, buf, FALSE );
        printf( "own_read=%s error=%lu\n", RESULT( ok ) );
        CloseHandle( h );
        ok = rw_at( h2, 0, buf, FALSE );
        printf( "after_close_read=%s error=%lu\n", RESULT( ok ) );
    }
    return 0;
}
