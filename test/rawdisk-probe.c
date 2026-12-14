/* rawdisk-probe: what a Windows program sees of the machine's disks --
 * PhysicalDriveN, geometry, descriptors, SMART (ATA and NVMe), raw reads at
 * the file position, the partition table -- one key=value line each, for
 * wine-sg's test/rawdisk-gate.sh. Built with mingw. It never writes (writes
 * are test/rawwrite-gate.sh's, on a scratch disk only). */
#include <windows.h>
#include <winioctl.h>
#include <ntddscsi.h>
#include <stdio.h>
#include <string.h>
#include <stddef.h>

#ifndef IOCTL_STORAGE_QUERY_PROPERTY
#define IOCTL_STORAGE_QUERY_PROPERTY CTL_CODE(IOCTL_STORAGE_BASE, 0x0500, METHOD_BUFFERED, FILE_ANY_ACCESS)
#endif

/* the protocol-specific query, laid out as CrystalDiskInfo does */
typedef struct
{
    DWORD PropertyId, QueryType;
    DWORD ProtocolType, DataType, RequestValue, RequestSubValue, DataOffset, DataLength,
          FixedReturn, Sub2, Sub3, Sub4;
    BYTE  Buffer[4096];
} PROTO_QUERY;

typedef struct
{
    ATA_PASS_THROUGH_EX apt;
    ULONG filler;
    BYTE buf[512];
} ATA_PT_BUF;

typedef struct
{
    SCSI_PASS_THROUGH spt;
    ULONG filler;
    BYTE sense[32];
    BYTE buf[512];
} SCSI_PT_BUF;

static void ata_string( const BYTE *id, int word, int words, char *out )
{
    int i, n = 0;
    for (i = 0; i < words; i++)
    {
        out[n++] = id[(word + i) * 2 + 1];
        out[n++] = id[(word + i) * 2];
    }
    out[n] = 0;
    while (n && out[n - 1] == ' ') out[--n] = 0;
}

static void trim_copy( const BYTE *p, int len, char *out )
{
    int n;
    memcpy( out, p, len );
    out[len] = 0;
    n = len;
    while (n && (out[n - 1] == ' ' || !out[n - 1])) out[--n] = 0;
}

static int checksum_ok( const BYTE *b )
{
    BYTE sum = 0;
    int i;
    for (i = 0; i < 512; i++) sum += b[i];
    return sum == 0;
}

static void probe_ata( int n, HANDLE h )
{
    GETVERSIONINPARAMS ver;
    BYTE in[sizeof(SENDCMDINPARAMS)], out[sizeof(SENDCMDOUTPARAMS) + 512];
    SENDCMDINPARAMS *cmd = (SENDCMDINPARAMS *)in;
    SENDCMDOUTPARAMS *res = (SENDCMDOUTPARAMS *)out;
    ATA_PT_BUF ab;
    SCSI_PT_BUF sb;
    DWORD ret = 0;
    char model[64];
    BOOL ok;

    ok = DeviceIoControl( h, SMART_GET_VERSION, NULL, 0, &ver, sizeof(ver), &ret, NULL );
    printf( "drive%d.smart_version=%s caps=%lu\n", n, ok ? "ok" : "fail", ok ? ver.fCapabilities : GetLastError() );

    memset( &ab, 0, sizeof(ab) );
    ab.apt.Length = sizeof(ab.apt);
    ab.apt.AtaFlags = ATA_FLAGS_DATA_IN;
    ab.apt.DataTransferLength = 512;
    ab.apt.TimeOutValue = 2;
    ab.apt.DataBufferOffset = offsetof( ATA_PT_BUF, buf );
    ab.apt.CurrentTaskFile[6] = 0xec;
    ab.apt.CurrentTaskFile[5] = 0xa0;
    ok = DeviceIoControl( h, IOCTL_ATA_PASS_THROUGH, &ab, sizeof(ab), &ab, sizeof(ab), &ret, NULL );
    if (ok)
    {
        ata_string( ab.buf, 27, 20, model );
        printf( "drive%d.ata_identify=ok model=%s status=%02x returned=%lu\n", n, model, ab.apt.CurrentTaskFile[6], ret );
    }
    else printf( "drive%d.ata_identify=fail error=%lu\n", n, GetLastError() );

    memset( in, 0, sizeof(in) );
    cmd->cBufferSize = 512;
    cmd->irDriveRegs.bFeaturesReg = READ_ATTRIBUTES;
    cmd->irDriveRegs.bSectorCountReg = 1;
    cmd->irDriveRegs.bSectorNumberReg = 1;
    cmd->irDriveRegs.bCylLowReg = SMART_CYL_LOW;
    cmd->irDriveRegs.bCylHighReg = SMART_CYL_HI;
    cmd->irDriveRegs.bDriveHeadReg = 0xa0;
    cmd->irDriveRegs.bCommandReg = SMART_CMD;
    ok = DeviceIoControl( h, SMART_RCV_DRIVE_DATA, in, sizeof(in), out, sizeof(out), &ret, NULL );
    if (ok && ret == sizeof(out) - 1)
        printf( "drive%d.smart_data=ok checksum=%s first_attr=%u returned=%lu\n", n,
                checksum_ok( res->bBuffer ) ? "valid" : "bad", res->bBuffer[2], ret );
    else printf( "drive%d.smart_data=fail error=%lu returned=%lu\n", n, ok ? 0 : GetLastError(), ret );

    cmd->irDriveRegs.bFeaturesReg = READ_THRESHOLDS;
    ok = DeviceIoControl( h, SMART_RCV_DRIVE_DATA, in, sizeof(in), out, sizeof(out), &ret, NULL );
    printf( "drive%d.smart_thresholds=%s checksum=%s\n", n, ok && ret == sizeof(out) - 1 ? "ok" : "fail",
            ok && checksum_ok( res->bBuffer ) ? "valid" : "bad" );

    cmd->irDriveRegs.bFeaturesReg = RETURN_SMART_STATUS;
    cmd->cBufferSize = 0;
    ok = DeviceIoControl( h, SMART_SEND_DRIVE_COMMAND, in, sizeof(in), out, sizeof(out), &ret, NULL );
    if (ok)
    {
        IDEREGS *r = (IDEREGS *)res->bBuffer;
        printf( "drive%d.smart_status=%s regs=%02x%02x\n", n,
                r->bCylLowReg == 0x4f && r->bCylHighReg == 0xc2 ? "healthy" :
                r->bCylLowReg == 0xf4 && r->bCylHighReg == 0x2c ? "failing" : "unknown",
                r->bCylLowReg, r->bCylHighReg );
    }
    else printf( "drive%d.smart_status=fail error=%lu\n", n, GetLastError() );

    memset( &sb, 0, sizeof(sb) );
    sb.spt.Length = sizeof(sb.spt);
    sb.spt.CdbLength = 16;
    sb.spt.SenseInfoLength = sizeof(sb.sense);
    sb.spt.DataIn = SCSI_IOCTL_DATA_IN;
    sb.spt.DataTransferLength = 512;
    sb.spt.TimeOutValue = 2;
    sb.spt.DataBufferOffset = offsetof( SCSI_PT_BUF, buf );
    sb.spt.SenseInfoOffset = offsetof( SCSI_PT_BUF, sense );
    sb.spt.Cdb[0] = 0x85;
    sb.spt.Cdb[1] = 4 << 1;
    sb.spt.Cdb[2] = 0x0e;
    sb.spt.Cdb[6] = 1;
    sb.spt.Cdb[13] = 0xa0;
    sb.spt.Cdb[14] = 0xec;
    ok = DeviceIoControl( h, IOCTL_SCSI_PASS_THROUGH, &sb, sizeof(sb), &sb, sizeof(sb), &ret, NULL );
    if (ok)
    {
        ata_string( sb.buf, 27, 20, model );
        printf( "drive%d.sat_identify=ok model=%s\n", n, model );
    }
    else printf( "drive%d.sat_identify=fail error=%lu\n", n, GetLastError() );
}

/* a USB disk: SMART only through its bridge's SAT (ATA PASS-THROUGH in a SCSI command) */
static void probe_sat( int n, HANDLE h )
{
    GETVERSIONINPARAMS ver;
    SCSI_PT_BUF sb;
    DWORD ret = 0, err;
    char model[64];
    BOOL ok;

    ok = DeviceIoControl( h, SMART_GET_VERSION, NULL, 0, &ver, sizeof(ver), &ret, NULL );
    err = ok ? 0 : GetLastError();
    printf( "drive%d.smart_version=%s error=%lu\n", n, ok ? "ok" : "fail", err );
    memset( &sb, 0, sizeof(sb) );
    sb.spt.Length = sizeof(sb.spt);
    sb.spt.CdbLength = 16;
    sb.spt.SenseInfoLength = sizeof(sb.sense);
    sb.spt.DataIn = SCSI_IOCTL_DATA_IN;
    sb.spt.DataTransferLength = 512;
    sb.spt.TimeOutValue = 2;
    sb.spt.DataBufferOffset = offsetof( SCSI_PT_BUF, buf );
    sb.spt.SenseInfoOffset = offsetof( SCSI_PT_BUF, sense );
    sb.spt.Cdb[0] = 0x85;
    sb.spt.Cdb[1] = 4 << 1;
    sb.spt.Cdb[2] = 0x0e;
    sb.spt.Cdb[6] = 1;
    sb.spt.Cdb[13] = 0xa0;
    sb.spt.Cdb[14] = 0xec;
    ok = DeviceIoControl( h, IOCTL_SCSI_PASS_THROUGH, &sb, sizeof(sb), &sb, sizeof(sb), &ret, NULL );
    err = ok ? 0 : GetLastError();
    if (ok)
    {
        ata_string( sb.buf, 27, 20, model );
        printf( "drive%d.sat_identify=ok model=%s\n", n, model );
    }
    else printf( "drive%d.sat_identify=fail error=%lu\n", n, err );
}

static BOOL proto_query( HANDLE h, DWORD type, DWORD value, DWORD sub, PROTO_QUERY *q, DWORD *ret )
{
    memset( q, 0, sizeof(*q) );
    q->PropertyId = 49;  /* StorageAdapterProtocolSpecificProperty */
    q->QueryType = 0;
    q->ProtocolType = 3; /* NVMe */
    q->DataType = type;
    q->RequestValue = value;
    q->RequestSubValue = sub;
    q->DataOffset = 40;
    q->DataLength = 4096;
    return DeviceIoControl( h, IOCTL_STORAGE_QUERY_PROPERTY, q, sizeof(*q), q, sizeof(*q), ret, NULL );
}

static void probe_nvme( int n, HANDLE h )
{
    static PROTO_QUERY q;
    DWORD ret = 0;
    char model[64], serial[32];

    if (proto_query( h, 1, 1, 0, &q, &ret ))
    {
        trim_copy( q.Buffer + 24, 40, model );
        trim_copy( q.Buffer + 4, 20, serial );
        printf( "drive%d.nvme_identify=ok model=%s serial=%s length=%lu\n", n, model, serial, q.DataLength );
    }
    else printf( "drive%d.nvme_identify=fail error=%lu\n", n, GetLastError() );

    if (proto_query( h, 2, 2, 0, &q, &ret ))
    {
        int kelvin = q.Buffer[1] | (q.Buffer[2] << 8);
        printf( "drive%d.nvme_health=ok critical=%u temperature_c=%d used=%u length=%lu\n", n, q.Buffer[0],
                kelvin - 273, q.Buffer[5], q.DataLength );
    }
    else printf( "drive%d.nvme_health=fail error=%lu\n", n, GetLastError() );
}

static void probe_read( int n, HANDLE h )
{
    BYTE sector[512], sector2[512];
    LARGE_INTEGER pos, now;
    OVERLAPPED ov;
    DWORD got = 0;
    BOOL ok;

    pos.QuadPart = 512;
    ok = SetFilePointerEx( h, pos, NULL, FILE_BEGIN ) && ReadFile( h, sector, 512, &got, NULL );
    if (ok) printf( "drive%d.read_lba1=ok bytes=%lu head=%02x%02x%02x%02x%02x%02x%02x%02x\n", n, got, sector[0],
                    sector[1], sector[2], sector[3], sector[4], sector[5], sector[6], sector[7] );
    else printf( "drive%d.read_lba1=fail error=%lu\n", n, GetLastError() );

    ok = ReadFile( h, sector2, 512, &got, NULL );
    now.QuadPart = -1;
    pos.QuadPart = 0;
    SetFilePointerEx( h, pos, &now, FILE_CURRENT );
    if (ok) printf( "drive%d.read_next=ok head=%02x%02x%02x%02x%02x%02x%02x%02x position=%lld\n", n, sector2[0],
                    sector2[1], sector2[2], sector2[3], sector2[4], sector2[5], sector2[6], sector2[7], now.QuadPart );
    else printf( "drive%d.read_next=fail error=%lu\n", n, GetLastError() );

    memset( &ov, 0, sizeof(ov) );
    ok = ReadFile( h, sector, 512, &got, &ov );
    if (ok) printf( "drive%d.read_lba0=ok signature=%02x%02x\n", n, sector[510], sector[511] );
    else printf( "drive%d.read_lba0=fail error=%lu\n", n, GetLastError() );

    ok = ReadFile( h, sector, 100, &got, &ov );
    printf( "drive%d.read_unaligned=%s error=%lu\n", n, ok ? "ok" : "refused", ok ? 0 : GetLastError() );

}

static void probe_layout( int n, HANDLE h )
{
    static BYTE buf[sizeof(DRIVE_LAYOUT_INFORMATION_EX) + 128 * sizeof(PARTITION_INFORMATION_EX)];
    DRIVE_LAYOUT_INFORMATION_EX *layout = (DRIVE_LAYOUT_INFORMATION_EX *)buf;
    DWORD ret, i;

    if (!DeviceIoControl( h, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, NULL, 0, buf, sizeof(buf), &ret, NULL ))
    {
        printf( "drive%d.layout=fail error=%lu\n", n, GetLastError() );
        return;
    }
    printf( "drive%d.layout=ok style=%s count=%lu\n", n, layout->PartitionStyle == PARTITION_STYLE_GPT ? "gpt" :
            layout->PartitionStyle == PARTITION_STYLE_MBR ? "mbr" : "raw", layout->PartitionCount );
    for (i = 0; i < layout->PartitionCount; i++)
    {
        PARTITION_INFORMATION_EX *p = &layout->PartitionEntry[i];
        if (!p->PartitionNumber) continue;
        printf( "drive%d.partition%lu=start:%lld length:%lld\n", n, p->PartitionNumber,
                p->StartingOffset.QuadPart, p->PartitionLength.QuadPart );
    }
}

int main( int argc, char **argv )
{
    int n;

    setvbuf( stdout, NULL, _IONBF, 0 );
    for (n = 0; n < 8; n++)
    {
        char path[32];
        HANDLE h, q;
        DISK_GEOMETRY_EX geo;
        BYTE desc[1024];
        STORAGE_PROPERTY_QUERY query;
        STORAGE_DEVICE_DESCRIPTOR *d = (STORAGE_DEVICE_DESCRIPTOR *)desc;
        STORAGE_PREDICT_FAILURE predict;
        static PROTO_QUERY pq;
        DWORD ret, bus = 0;

        sprintf( path, "\\\\.\\PhysicalDrive%d", n );
        /* anyone may ask a disk what it is */
        q = CreateFileA( path, 0, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL );
        if (q == INVALID_HANDLE_VALUE)
        {
            if (GetLastError() == ERROR_FILE_NOT_FOUND || GetLastError() == ERROR_PATH_NOT_FOUND) break;
            printf( "drive%d.query_open=fail error=%lu\n", n, GetLastError() );
            continue;
        }
        memset( &query, 0, sizeof(query) );
        query.PropertyId = StorageDeviceProperty;
        memset( desc, 0, sizeof(desc) );
        if (DeviceIoControl( q, IOCTL_STORAGE_QUERY_PROPERTY, &query, sizeof(query), desc, sizeof(desc), &ret, NULL ))
        {
            bus = d->BusType;
            printf( "drive%d.descriptor=ok bus=%lu removable=%u product=%s serial=%s\n", n, bus, d->RemovableMedia,
                    d->ProductIdOffset ? (char *)desc + d->ProductIdOffset : "",
                    d->SerialNumberOffset ? (char *)desc + d->SerialNumberOffset : "" );
        }
        else printf( "drive%d.descriptor=fail error=%lu\n", n, GetLastError() );
        /* ...but not for its health, nor its sectors */
        {
            BOOL ok = proto_query( q, 2, 2, 0, &pq, &ret );
            DWORD err = ok ? 0 : GetLastError();
            printf( "drive%d.query_health=%s error=%lu\n", n, ok ? "GIVEN" : "refused", err );
            ok = DeviceIoControl( q, IOCTL_STORAGE_PREDICT_FAILURE, NULL, 0, &predict, sizeof(predict), &ret, NULL );
            err = ok ? 0 : GetLastError();
            printf( "drive%d.query_predict=%s error=%lu\n", n, ok ? "GIVEN" : "refused", err );
        }
        CloseHandle( q );

        h = CreateFileA( path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                         OPEN_EXISTING, 0, NULL );
        if (h == INVALID_HANDLE_VALUE)
        {
            printf( "drive%d.open=fail error=%lu\n", n, GetLastError() );
            continue;
        }
        printf( "drive%d.open=ok\n", n );
        if (DeviceIoControl( h, IOCTL_DISK_GET_DRIVE_GEOMETRY_EX, NULL, 0, &geo, sizeof(geo), &ret, NULL ))
            printf( "drive%d.geometry=ok sector=%lu size=%lld media=%s\n", n, geo.Geometry.BytesPerSector,
                    geo.DiskSize.QuadPart, geo.Geometry.MediaType == FixedMedia ? "fixed" :
                    geo.Geometry.MediaType == RemovableMedia ? "removable" : "other" );
        else printf( "drive%d.geometry=fail error=%lu\n", n, GetLastError() );
        if (DeviceIoControl( h, IOCTL_STORAGE_PREDICT_FAILURE, NULL, 0, &predict, sizeof(predict), &ret, NULL ))
            printf( "drive%d.predict=ok failing=%lu\n", n, predict.PredictFailure );
        else printf( "drive%d.predict=fail error=%lu\n", n, GetLastError() );
        if (bus == 11 || bus == 3) probe_ata( n, h );
        else if (bus == 7) probe_sat( n, h );
        else if (bus == 17) probe_nvme( n, h );
        probe_read( n, h );
        probe_layout( n, h );
        CloseHandle( h );
    }
    printf( "drives=%d\n", n );
    return 0;
}
