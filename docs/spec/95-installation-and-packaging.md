Bmake It — 95: Installation and Packaging

Status: DRAFT, 2026-12-27. `bmake install` (relocatable) and `bmake bundle` (Qt
included) implemented; the per-format packaging targets are decided, not implemented.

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

## `bmake bundle`

`bmake bundle DESTDIR=<absolute staging directory> PREFIX=<prefix>`, from a workspace,
a framework or a module (`bundle-target-adds-third-party-runtime-req`): `install`, then
every library the installed programs and libraries load that the system does not
provide is copied beside them, so the tree runs on a machine without them. It takes
what `install` takes (`INSTALL_DEV=yes` too) and builds nothing.

- **A staging directory is required.** It reads and may change every program and
  shared library under `DESTDIR` + `PREFIX`, so without `DESTDIR` it is refused
  before anything is installed.
- **What is looked at.** The import list of each program and library, followed from
  library to library (`scripts/bundle-runtime.sh`). A library opened at run time
  (`dlopen`, a plugin) is in no import list and is **not** carried; nor are data files
  a library expects elsewhere on the system.

  | | How the list is read | Left to the system | Carried into | Then |
  |---|---|---|---|---|
  | macOS | `otool` | `/usr/lib`, `/System` | `lib/` | references become `@rpath/<name>`, other run paths are removed, ad-hoc signed again |
  | FreeBSD, NetBSD | `ldd` | the base system's `/lib`, `/usr/lib`; the graphics drivers' libraries (GL, EGL, DRM, GBM, Vulkan) | `lib/` | |
  | Linux | `ldd` | the C library, the compiler runtime (`libgcc_s`, `libstdc++`), the graphics, font, windowing and sound libraries that must match the machine | `lib/` | |
  | Windows | `objdump -p` | what Windows' own system directory has | `bin/` | |

- **Windows runtimes.** The mingw runtime DLLs, and `cygwin1.dll` for `ABI=cygwin`,
  are carried. MSVC output links its runtime into the program, so there is nothing to
  carry; a project compiling with `/MD` gets `vcruntime140.dll`, from the redistributable
  directory of the compiler used. The Universal C Runtime is Windows' own.
- **Cygwin bundles are for machines without Cygwin.** Started from a Cygwin shell, a
  program with its own `cygwin1.dll` beside it fails (exit 127, no message); from
  Windows itself it runs.
- **ELF run paths.** For a bundle the programs are linked with `DT_RPATH`
  (`--disable-new-dtags`), which is also searched for what a carried library loads in
  turn, and the `$ORIGIN` run paths come first, so the carried copies are the ones
  used; `install` alone leaves the linker's default. A carried library whose own run
  path does not lead to the tree needs `patchelf`; without it `bundle` says so and
  fails. That happens to a workspace library when bundling from a module (the other
  modules' libraries keep the run path of their build), and on Debian to any Qt
  program that loads QtNetwork, whose `libproxy` has a run path of its own.
- **NetBSD** looks for what a library loads on that library's own run path only, never
  the program's. A carried library that loads another carried library therefore needs
  `$ORIGIN` in its own run path: a package built without it needs `patchelf`, and
  without `patchelf` `bundle` says so and fails.
- **Cross targets.** `ldd` asks the machine's own loader, so an ELF target this machine
  cannot run is refused before installing; a macOS bundle is made on macOS.
- **Choosing.** `BUNDLE_SYSTEM_LIBS=` (shell patterns over file names) leaves more to
  the system; `BUNDLE_LIBS=` carries a library the defaults would leave.
- **Again.** What was carried, and from where, is recorded in
  `build/<KEY>/.bundle-carried`; a later run copies it from there again, so an updated
  dependency replaces the old copy. A dependency that is no longer loaded stays until
  the staging directory is emptied.
- **Licences** of what is carried are the publisher's to honour; `bundle` adds no
  licence files. For Qt under the LGPL that includes letting the user replace it.

### Qt

A tree in which something loads Qt also gets what Qt opens by itself, its plugins.
`BUNDLE_SYSTEM_LIBS='Qt* libQt*'` leaves Qt to the system instead.

- **macOS: an application.** The tree becomes `<name>.app`: programs in
  `Contents/MacOS`, libraries in `Contents/Frameworks`, `share/` in
  `Contents/share`, translations in `Contents/Resources` (with a link where the
  program looks for them). `macdeployqt`, the one of the Qt the program was linked
  with (`BMK_MACDEPLOYQT=` names another), copies the frameworks and plugins;
  `bundle` writes `qt.conf` (MacPorts' `macdeployqt` does not), removes run paths
  that lead back into the machine, and ad-hoc signs the application. A project's
  `include/` and static libraries (`INSTALL_DEV=yes`) stay outside it.

  | Variable | Meaning | Default |
  |---|---|---|
  | `APP_PROGRAM` | the program the application starts | the only one, or the only one using Qt; otherwise required |
  | `APP_NAME` | the application's name | `APP_PROGRAM` |
  | `APP_ID` | bundle identifier | `local.<APP_NAME>` |
  | `APP_VERSION` | version | `1.0` |
  | `APP_ICON` | an `.icns` file | none |

- **Windows.** `windeployqt` of the kit named by `QT_PREFIX=` puts Qt's DLLs, plugins
  and translations beside the programs, told whether the build is release or debug
  (it can take an MSVC release program for a debug one). The compiler's runtime comes
  from the compiler used, not from the kit.
- **Linux and BSD.** The Qt libraries are carried like any others; the plugins for the
  Qt modules in use are copied to `lib/plugins/`, with `bin/qt.conf` naming them.
  `QT_PLUGINS_DIR=` says where they are when they are not beside Qt's libraries. The
  GTK platform theme is left out (it brings in all of GTK), and so is a plugin whose
  libraries are not on the build machine; both are Qt's to do without. Qt's own
  translations are not copied. On a machine without the fontconfig configuration of
  the build machine's prefix, a carried fontconfig finds no fonts.

Test: case 128 (libraries) and case 129 (a Qt program: platform plugin, translation,
image format plugin, TLS, nothing loaded from outside the tree), on macOS, FreeBSD and
Linux (Debian, with `patchelf`) and Windows (mingw and MSVC; case 128 also Cygwin).
On NetBSD (arm64 and amd64) case 128 runs without `patchelf`: the refusal above, then a
package that looks beside itself; NetBSD with `patchelf`, and Qt there, are untried. No Qt
bundle has yet been tried on a machine without Qt.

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
