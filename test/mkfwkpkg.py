#!/usr/bin/env python3
# mkfwkpkg.py OUTDIR APP.exe THEME.xbf: two small packages of our own for test/fwkres-gate.sh, unsigned (the
# gate signs them with a certificate of its own):
#   controls.msix  the framework StainedGlass.Controls: Themes/Plain.xaml (text; it merges Sub/Rel.xaml
#                  beside it and /Root.xaml from the package's root), Themes/Compiled.xbf only inside its
#                  resources.pri, as WinUI 2's framework has its themes, a picture, a string custom/Title
#   app.msix       an application that depends on it: its App.xaml merges the framework's dictionaries by
#                  ms-appx://StainedGlass.Controls/...; a Root.xaml, a picture and a custom/Title of its
#                  own, all different, tell a mix-up of the two packages
# SPDX-License-Identifier: LGPL-2.1-or-later
import os
import struct
import subprocess
import sys
import zipfile
import zlib

import mkappx

HERE = os.path.dirname(os.path.abspath(__file__))
NS = ('xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" '
      'xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"')
FWK = 'ms-appx://StainedGlass.Controls/'


def manifest(name, extra_properties, dependency, applications):
    return f'''<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
         xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10">
  <Identity Name="{name}" ProcessorArchitecture="x64" Publisher="{mkappx.PUBLISHER}" Version="1.2.3.4" />
  <Properties>{extra_properties}<DisplayName>{name}</DisplayName>
    <PublisherDisplayName>Stained Glass OS</PublisherDisplayName><Logo>Assets\\pic.png</Logo></Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.22621.0" />
    {dependency}
  </Dependencies>{applications}
</Package>
'''.encode()


def dictionary(merged, key, colour):
    sources = ''.join(f'<ResourceDictionary Source="{m}"/>' for m in merged)
    if sources:
        sources = f'<ResourceDictionary.MergedDictionaries>{sources}</ResourceDictionary.MergedDictionaries>'
    return f'<ResourceDictionary {NS}>{sources}<SolidColorBrush x:Key="{key}" Color="{colour}"/></ResourceDictionary>'.encode()


def png(rgb):   # 8x8, one colour
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 8, 8, 8, 2, 0, 0, 0)) +
            chunk(b'IDAT', zlib.compress((b'\0' + bytes(rgb) * 8) * 8)) + chunk(b'IEND', b''))


def write(out, files):
    files = [(name, data, zipfile.ZIP_DEFLATED) for name, data in files]
    with zipfile.ZipFile(out, 'w') as z:
        for name, data, method in files + [('AppxBlockMap.xml', mkappx.blockmap(files), zipfile.ZIP_DEFLATED),
                                           ('[Content_Types].xml', TYPES, zipfile.ZIP_DEFLATED)]:
            z.writestr(zipfile.ZipInfo(name.replace('\\', '/'), (2026, 1, 1, 0, 0, 0)), data, compress_type=method)


TYPES = mkappx.CONTENT_TYPES.replace(b'<Default Extension="xml"', b''.join(
    b'<Default Extension="%s" ContentType="application/octet-stream"/>' % e for e in (b'exe', b'xaml', b'pri')) +
    b'<Default Extension="xml"')


def index(out, *args):
    path = os.path.join(out, 'fixture.pri')
    subprocess.run([sys.executable, os.path.join(HERE, 'mkpri.py'), path, *args], check=True)
    with open(path, 'rb') as f:
        data = f.read()
    os.unlink(path)
    return data


def main():
    out, app, theme = sys.argv[1:4]
    write(os.path.join(out, 'controls.msix'), [
        ('Themes\\Plain.xaml', dictionary(['Sub/Rel.xaml', '/Root.xaml'], 'FwkBrush', '#FF00FF00')),
        ('Themes\\Sub\\Rel.xaml', dictionary([], 'RelBrush', '#FF0000FF')),
        ('Root.xaml', dictionary([], 'RootBrush', '#FFFFFF00')),
        ('Assets\\pic.png', png((255, 0, 255))),
        ('resources.pri', index(out, theme, 'Framework title')),
        ('AppxManifest.xml', manifest('StainedGlass.Controls', '<Framework>true</Framework>', '', '')),
    ])
    with open(app, 'rb') as f:
        exe = f.read()
    write(os.path.join(out, 'app.msix'), [
        ('fwkres-probe.exe', exe),
        ('App.xaml', (f'<Application {NS}><Application.Resources><ResourceDictionary>'
                      f'<ResourceDictionary.MergedDictionaries><ResourceDictionary Source="{FWK}Themes/Plain.xaml"/>'
                      f'<ResourceDictionary Source="ms-appx://stainedglass.controls/Themes/Compiled.xaml"/>'
                      f'</ResourceDictionary.MergedDictionaries></ResourceDictionary></Application.Resources>'
                      f'</Application>').encode()),
        ('Root.xaml', dictionary([], 'RootBrush', '#FFFF0000')),
        ('Assets\\pic.png', png((255, 0, 0))),
        ('resources.pri', index(out)),
        ('AppxManifest.xml', manifest(
            'StainedGlass.ControlsUser', '',
            f'<PackageDependency Name="StainedGlass.Controls" MinVersion="1.0.0.0" Publisher="{mkappx.PUBLISHER}" />',
            '\n  <Applications><Application Id="App" Executable="fwkres-probe.exe" EntryPoint="Windows.FullTrustApplication">'
            '<uap:VisualElements DisplayName="Framework resources" Description="test" BackgroundColor="transparent" '
            'Square150x150Logo="Assets\\pic.png" Square44x44Logo="Assets\\pic.png" /></Application></Applications>')),
    ])


if __name__ == '__main__':
    main()
