Bmake It — 95: Installation and Packaging

Status: DRAFT, 2026-12-10. `bmake install` (relocatable) implemented; `bmake bundle`
and the per-format packaging targets are decided, not implemented.

## Who the packages are for

Both audiences (`packaging-serves-end-users-and-systems-dec`):

- **System packages** rely on the operating system's own libraries, Qt included:
  a `.deb`, a FreeBSD or NetBSD package, a MacPorts or Homebrew recipe. They are made
  from `bmake install`.
- **Self-contained bundles** carry the third-party runtime with the program: a macOS
  `.app` in a `.dmg`, a Windows installer or zip, a Linux tree or AppImage. They are
  made from `bmake bundle`.

## `bmake install`

`bmake install DESTDIR=<staging root> PREFIX=<prefix> [INSTALL_DEV=yes]`, from a
workspace, a framework or a module (`install-target-exists-req`). It does not build:
installing what is not built is an error that says to build first. `PREFIX` defaults
to `/usr/local`.

- **Recursion.** The workspace installs its frameworks in build order (a `PARENT_WS`
  workspace's frameworks are that workspace's to install); a framework installs its
  modules, never its test modules; each module installs its own products.
- **Relocatable** (`install-relinks-relative-runpaths-req`). A program or shared
  library is relinked for install, from the objects the build made, into
  `build/<KEY>/inst/`, with run paths relative to the installed file only:

  | | Program | Shared library |
  |---|---|---|
  | macOS | `@executable_path/../lib` | `@loader_path` |
  | ELF (Linux, BSD) | `$ORIGIN/../lib` (with `-z origin`) | `$ORIGIN` |

  The build tree's run paths (any ending in `build/<KEY>/lib`) are left out, other
  run paths are kept. The installed tree therefore works wherever it is put, and
  after the build tree is gone. The build link and the install link are one recipe
  (`.USEBEFORE`), so they cannot drift apart. On macOS the linker's ad-hoc signature
  is kept (`packages-ad-hoc-signed-for-now-dec`).
- **Windows** has no run path (`install-windows-dlls-beside-programs-req`): nothing is
  relinked, and a shared library's DLL goes into `bin/`, next to the programs, where
  Windows looks first.
- **Runtime part by default, development part on request**
  (`install-runtime-default-dev-on-request-req`):

  | Part | What |
  |---|---|
  | runtime (always) | programs; versioned shared libraries (`libx.so.1`, `libx.1.dylib`, `x.dll`); Qt translations when `QT_TRANSLATIONS_DIR` is relative (it mirrors the prefix: `bin/translations` by default); each framework's `share/` |
  | development (`INSTALL_DEV=yes`) | public headers (each framework's `include/` and its promoted generated headers) into one `include/`; static libraries; import libraries (Windows); the unversioned link names (`libx.so`, `libx.dylib`) |
  | never | `.linkdeps`, input hashes, copy-up records, objects, test programs |

  Two frameworks installing a header with the same name into `include/` is an error
  that names both.
- **Imported libraries are third-party.** A library built here from its own or from
  fetched sources is installed; an imported prebuilt one (`IMPORT=` with a binary
  artifact, a header-only import) is not: `install` relies on the system for it,
  `bundle` adds it.

Test: case 123 (and the end of case 119, for a Qt program with translations).

## `bmake bundle` (decided, not implemented)

`bundle-target-adds-third-party-runtime-req`: what `install` does, plus the
third-party runtime the programs load, so the tree runs on a machine without them:
the mingw runtime DLLs (`libstdc++-6.dll`, `libgcc_s_seh-1.dll`,
`libwinpthread-1.dll`) or MSVC's (`vcruntime140.dll`, `msvcp140.dll`, which may be
copied next to the program), imported shared libraries, and Qt — `macdeployqt` on
macOS (into a `.app`), `windeployqt` on Windows (DLLs and the `platforms/` plugin),
copying on Linux. This also closes `install-packaging-runtime-distributables-obs`.

## Solutions by operating system

Surveyed 2026-12-10. "On hand" is what the test machines have without a download
(`packaging-tools-on-hand-obs`).

| OS | System package | Self-contained | On hand |
|---|---|---|---|
| macOS | `.pkg` (pkgbuild, productbuild); MacPorts Portfile, Homebrew formula (source recipes) | `.app` with `macdeployqt`, in a `.dmg` (hdiutil) | pkgbuild, productbuild, hdiutil, codesign, notarytool, macdeployqt |
| Windows | MSI (WiX), MSIX (makeappx) | a folder (program, DLLs, runtime, `windeployqt` output) as a zip, or an Inno Setup or NSIS installer | makeappx, signtool (EWDK), windeployqt, zip; Inno Setup 7.1.1 and NSIS 3.11 on Atlas (`/atlas/OSes/tools`) |
| Linux, Debian family | `.deb` (dpkg-deb, fakeroot; `dpkg-shlibdeps` works out `Depends:`) | a tree with `$ORIGIN` run paths; AppImage, Flatpak, Snap | dpkg-deb, dpkg-shlibdeps, fakeroot |
| Linux, RPM family | `.rpm` (rpmbuild) | as above | nothing (no such machine) |
| FreeBSD | `pkg create` with a manifest; a port (`make port`, source recipe) | rare | `pkg` (not rechecked) |
| NetBSD | `pkg_create` (base); a pkgsrc package | rare | base (not rechecked) |

Windows installers (`windows-installers-inno-nsis-msix-dec`): Inno Setup and NSIS
(open source) and MSIX; MSI with WiX is deferred (`wix-deferred-dec`): WiX 3.14 is the
old line, the current line needs the .NET SDK and, for revenue-generating users, the
Open Source Maintenance Fee. The `.msi` WiX makes does not need .NET on the user's
machine; it is .NET only to run WiX.

Signing (`packages-ad-hoc-signed-for-now-dec`): ad-hoc for now. A Developer ID
(Apple, paid, needed for notarization), a Windows certificate, SignPath Foundation
(free for open-source projects) or the Microsoft Store (free for individuals, signs
MSIX) is a later, separate step.

## Packaging targets (decided earlier, not implemented)

One named target per format (`packaging-per-format-targets-req`), not run by a build
(`packaging-native-formats-separate-target`), staging into `distrib/<KEY>/` by
running `install` (or `bundle`) with `DESTDIR` set to it
(`packaging-invokes-install-into-distrib-req-v2`). `port` writes a source recipe
(`port-target-is-source-recipe-not-binary-package-req-v2`). Open: the target names —
"pkg" means a macOS installer to one reader and a FreeBSD package to another.
