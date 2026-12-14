# wine-sg

Wine built for [Stained Glass OS](https://github.com/Stained-Glass-OS/stained-glass),
with one property the packaged builds do not have:

> **A single amd64 installation runs 32-bit Windows applications, with no i386
> Linux libraries and no multiarch.**

That is Wine's "new WoW64" mode, enabled by building with
`--enable-archs=i386,x86_64`. Neither Debian's nor WineHQ's Wine is built that
way — both ship the WoW64 thunk DLLs in their amd64 package while keeping the
32-bit PE set in a separate i386 package, so an amd64-only install appears
capable and then cannot run a 32-bit binary.

Verified, not assumed:

```
PASS  no i386-unix tree (new WoW64, no 32-bit Linux side)
PASS  syswow64 populated (834 files)
PASS  syswow64/cmd.exe is PE32 i386
PASS  32-bit Windows binary executed
PASS  no i386 Linux libraries mapped while running 32-bit code
```

The last line is the one that matters, and it is measured from
`/proc/<pid>/maps` of the live 32-bit process.

## Build

```sh
make deps && make build && sudo make install && make test
```

Installs to `/opt/wine-sg`, alongside a distribution Wine rather than over it.

## It is also smaller than the Wine it replaces

| | installed |
|---|---|
| Debian `wine`, amd64 tree | 717 MB |
| Debian `wine`, i386 tree (needed for 32-bit) | 601 MB |
| **`wine-sg`, both architectures** | **454 MB** |

Debian does not strip its Wine; `build.sh` does, using the matching mingw
`strip` per architecture. Unstripped this is 1.5 GB, roughly 1.1 GB of it DWARF.
The cost is symbolised `winedbg` backtraces — build with `STRIP=0` when chasing
a crash inside Wine.

## A patch series, not a fork

There is no copy of Wine's history here. The build fetches the Wine 10.0
release tarball named in `wine-version`, checks its SHA-256, and applies the
patches in `patches/` in the order `patches/series` gives:

- `patches/fixes/`: a few fixes carried from Debian's Wine packaging, with
  their original authors' attribution intact. `binutils2.44.patch` is
  load-bearing: without it, Wine built on Debian trixie faults during module
  load and cannot start a process at all (WineHQ bug 57819).
- `patches/sg/<group>/`: Stained Glass OS's own work, about 3,200 patches, one
  change each with its reason in the patch header, grouped by the part of Wine
  they change (`ntdll/`, `server/`, `shell32/`, `explorer/`, ...; one section
  of `patches/series` per group). They cover the desktop shell's needs,
  multiple users on one machine, the elevation broker, installers and
  applications that did not run, and stubs implemented. `patches/INDEX.tsv`
  lists every patch with its purpose, what it touches and the gate that proves
  it.

Because each change is its own patch on an unmodified release, what differs
from upstream Wine is always visible and reviewable patch by patch. Moving to
a newer Wine release means changing `wine-version` and re-checking the series
against it.

## License

LGPL-2.1+, Wine's license. The Wine source is fetched at build time and is not
redistributed here.
