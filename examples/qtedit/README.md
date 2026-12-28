# qtedit: the Qt fixture

A small Qt 6 text editor that exercises the parts of Qt a Bmake It build has
to handle, with no `qmake` and no CMake. It is the target for `mk.qt.mk`
(`docs/spec/90-qt-development.md`, `mk/mk.qt.mk`): `bmake` in `Edit/qtedit.m`
builds it, including the `.qm` translations (`bin/translations/`, next to the
program; `QT_TRANSLATIONS_DIR` in the makefile moves them, for example to
`share/qtedit/translations`). The whole Qt declaration is one line,
`QT_MODULES = Core Gui Widgets Network PrintSupport` in `Edit/qtedit.m/makefile`.
On Windows, add `QT_PREFIX=<folder of the unpacked Qt kit>` and use the compiler
the kit was built for (see "Windows" below). Test case `119-qt-qtedit` builds it
and runs its self test.
`bmake -j8` builds it too.

| Feature | Qt parts | What the build must do |
|---|---|---|
| Signals and slots, worker thread, queued connections | `Q_OBJECT` in four headers | `moc` on every header that has it |
| Open-from-address dialog | `src/UrlDialog.ui` | `uic`, header into the build tree |
| Built-in help and a UTF-8 sample document | `src/resources.qrc` | `rcc` |
| Translations (French, German), plural forms | `src/qtedit_fr.ts`, `qtedit_de.ts` | `lrelease` (run by the build) turns each into a `.qm` that is found at run time |
| Open, save, copy, paste | `QPlainTextEdit`, `QFile`, `QSaveFile`, clipboard | nothing special |
| Printing, also to a PDF file | `QtPrintSupport` | module flags |
| Open over https, refusing unknown certificates | `QtNetwork`, a TLS backend | module flags |

## Running it

```
qtedit [--lang fr] [--i18n-dir DIR] [--i18n-report] [--url ADDRESS] [FILE]
qtedit --print-pdf OUT.pdf FILE
```

Translation files are looked for in this order: `--i18n-dir`, `$QTEDIT_I18N_DIR`,
`<program>/translations`, `<program>/../share/qtedit/translations`, the
platform data directories. A language with no file falls back to English and
`--i18n-report` says where it looked.

## Installing and bundling

```
bmake install DESTDIR=/tmp/stage PREFIX=/opt/qtedit   # uses the system's Qt
bmake bundle  DESTDIR=/tmp/stage PREFIX=/opt/qtedit   # carries Qt with it
```

On macOS the bundle is `qtedit.app`. It holds the platform plugin the program
needs on screen, not the `offscreen` one, so the self test below is for the
build tree. See `docs/spec/95-installation-and-packaging.md`.

## Self test (no display, no network)

```
QT_QPA_PLATFORM=offscreen qtedit --selftest --lang fr --i18n-dir DIR \
    --cert cert.pem --key key.pem
```

It prints one `PASS`, `FAIL` or `SKIP` line per check, with the reason for a
skip, and exits 1 if anything failed. It covers translation lookup (found,
missing, English), the embedded resource, file round trip, a missing file,
invalid UTF-8, clipboard, the worker thread, printing to PDF, and https against
a server the test starts itself on 127.0.0.1: an unknown certificate must be
refused, a trusted one must deliver the document. Without `--cert` and `--key`
the https checks are skipped. A throwaway pair:

```
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=qtedit test" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" -keyout key.pem -out cert.pem
```

## What a build has to do (by hand, for reference; mk.qt.mk does all of it)

```
moc include/<Header>.h -o moc_<Header>.cpp        (MainWindow, TextStatsWorker, UrlFetcher, UrlDialog)
uic src/UrlDialog.ui -o ui_UrlDialog.h
rcc src/resources.qrc -o qrc_resources.cpp        (run in src/: paths in the .qrc are relative)
lrelease src/qtedit_fr.ts -qm qtedit_fr.qm        (same for de)
c++ -std=c++17 -fPIC -Iinclude -I<generated> $(pkg-config --cflags Qt6Core Qt6Gui Qt6Widgets Qt6Network Qt6PrintSupport) \
    src/*.cpp moc_*.cpp qrc_resources.cpp $(pkg-config --libs ...)
```

## Windows

`bmake` runs from Cygwin; give it the folder of an unpacked Qt 6 kit and the compiler that kit
was built for (kits and unpacking: `/atlas/OSes/README.md`, section "qt/"):

```
QT_PREFIX=C:/soft/qt/qt6/6.12.0/mingw_64    bmake TOOLCHAIN=llvm ABI=mingw
QT_PREFIX=C:/soft/qt/qt6/6.12.0/msvc2022_64 bmake TOOLCHAIN=msvc
QT_PREFIX=C:/soft/qt/qt6/6.12.0/msvc2022_64 bmake TOOLCHAIN=llvm ABI=msvc
```

To run it, the kit's `bin` must be on `PATH` (Qt's DLLs). The https self-test needs a TLS server of its
own, and Qt's default TLS backend on Windows (Schannel) cannot serve from a PEM key: the self test says
so and skips those two checks. For them, put `libssl-3-x64.dll` and `libcrypto-3-x64.dll` on `PATH` and
set `QT_TLS_BACKEND=openssl`. The Cygwin runtime (plain `TOOLCHAIN=gcc`, or llvm without an ABI) is
refused with a message: the Qt kits are built for MinGW-w64 or MSVC.

## Checked

2026-12-09, Qt 6, `bmake` builds it without warnings and the self test passes 16 of 16 (the https
checks use OpenSSL):

| Platform | Qt | Compiler |
|---|---|---|
| macOS arm64 (MacPorts, frameworks) | 6.12.0 | clang; also under `-fsanitize=address,undefined` |
| Debian 13 amd64 (Debian's bmake 20200710) | 6.8.2 | gcc |
| FreeBSD 15.1 amd64 (ports) | Qt 6 from packages | clang; `TOOLCHAIN=gcc` is refused (libc++ against libstdc++) |
| Windows 10 under Cygwin | 6.12.0 mingw kit | clang, `ABI=mingw` |
| Windows 10 under Cygwin | 6.12.0 msvc2022_64 kit | `TOOLCHAIN=msvc` (cl.exe, EWDK) |
| Windows 10 under Cygwin | 6.12.0 msvc2022_64 kit | `TOOLCHAIN=llvm ABI=msvc` (clang-cl) |

Not yet checked: Qt 5, NetBSD. On macOS and Debian pkg-config's `host_bins` is empty; `moc`,
`uic` and `rcc` are in its `libexecdir` and `lrelease` in its `bindir`.
