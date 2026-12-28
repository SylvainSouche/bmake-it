# Bmake It — 90: Qt Development

Status: DRAFT, synthesized from confirmed `project-model/req/` objects.
First implementation: `mk/mk.qt.mk`, included by `mk.prog.mk` (a PROG
module) and, from 2026-12-10, by `mk.lib.mk` (a LIB module); written 2026-12-09 and checked against `examples/qtedit` on macOS
(MacPorts Qt 6.12), Debian 13 amd64 (Qt 6.8.2, Debian's own bmake) and Windows
(the 6.12.0 kits from qt.io: `ABI=mingw`, `TOOLCHAIN=msvc`, `TOOLCHAIN=llvm ABI=msvc`,
from Cygwin, with `QT_PREFIX=` naming the unpacked kit). Done: `QT_MODULES=`
flags, `moc`, `uic` and `rcc` generation, translations (`.ts` to
`*.qm` by `lrelease`, into `QT_TRANSLATIONS_DIR`, default `bin/translations`), tool lookup, explained errors, refusal
of a cross build, of the Cygwin runtime and of `TOOLCHAIN=gcc` on FreeBSD, test case 119 (builds `qtedit`,
checks rebuilds, runs its self test headless; skips with a stated reason where
Qt is missing). FreeBSD 15.1 (Qt 6 from ports) passes with `TOOLCHAIN=llvm`; with
`TOOLCHAIN=gcc` it is refused before the build, because FreeBSD's Qt is built
with clang against libc++ and gcc's libstdc++ cannot link it. Libraries
(test case 122): see "Qt in a library module" below. Not done: NetBSD and Qt 5
untested.

## Scope and stance

Qt application development is supported **without depending on Qt's own
build-system plumbing** — no `qmake`, no CMake's Qt integration modules
(`AUTOMOC`/`AUTOUIC`/`AUTORCC`). Only the real toolchain tools are
invoked directly: `moc`, `uic`, `rcc`, and the C++ compiler/linker
Bmake It already drives. Qt is a C++ *toolkit*, not a new language, so
this sits inside the existing C/C++ scope (`REQ-supported-languages`),
not an expansion of it (`REQ-qt-development-without-plumbing-req`).

**Original implementation, not adapted from prior art.** Real BSD-make
precedent was checked before designing this (FreeBSD ports'
`Mk/Uses/qt.mk`) and found to be dependency/path plumbing that still
hands off to `qmake` for the actual build — not a moc/uic/rcc mechanism
to adapt. A couple of small community example Makefiles were also
checked, purely to confirm moc/uic's documented behavior (moc operates
on a *header*, not a source file; uic on a `.ui` file). `mk.qt.mk` is
written from Qt's own public, documented tool contracts, not copied from
either — no text or code from any third-party project, regardless of
that project's own license (`qt-mechanism-original-implementation`).

## Declaring Qt usage

```
QT_MODULES = Core Widgets Gui
```

`QT_MODULES=<name> [<name> ...]` — Qt module names **without** the
`Qt5`/`Qt6` prefix (`Core`, `Widgets`, `Gui`, `Network`, ...). Resolved
via `pkg-config Qt${QT_VERSION}<name> --cflags --libs` — the same
pkg-config-based discovery already used for `atf-c++`/`atf-c`
(`mk.test.mk`), not `qmake -query`. `QT_VERSION ?= 6`, overridable to
`5` for a Qt5-only environment. Empty (unset) `QT_MODULES=` means the
mechanism is inactive for that module, mirroring how `TESTS_CXX=` gates
`mk.test.mk` (`REQ-qt-mk-mechanism-req`).

Tool locations (`MOC`, `UIC`, `RCC`) default to the versioned tools
pkg-config's own Qt `.pc` files expose (`pkg-config --variable=host_bins
Qt${QT_VERSION}Core` names the directory containing the *right* Qt
version's `moc`/`uic`/`rcc`, since a host can have Qt5 and Qt6
installed side by side) with a bare-PATH-lookup fallback, matching the
existing `MOC ?=`-style override pattern already used for `YACC`/`LEX`.

## Discovery: three different triggers for three different tools

| Input | Trigger | Matches yacc/lex how |
|---|---|---|
| `.ui` files | file extension, auto-discovered from `src/` | Identical: same auto-discovery loop as `.y`/`.l` |
| `.qrc` files | file extension, auto-discovered from `src/` | Identical |
| MOC input | **file content** — any `include/*.h` containing `Q_OBJECT`, `Q_GADGET`, or `Q_NAMESPACE` | New: no `.y`/`.l` precedent is content-triggered. No declared macro (`MOC_HEADERS=` or similar) — auto-discovered by scanning, matching this project's general preference for auto-discovery over explicit listing (`REQ-modules-and-frameworks-auto-discovered-req`) |

## Qt in a library module

A `LIB=` module takes `QT_MODULES=` exactly as a program does (`mk.lib.mk`
includes `mk.qt.mk`): Qt's flags, `moc`, `uic`, `rcc` and translations, the same
tool lookup and the same refusals, and its objects are position independent
like the rest of the library. Three things differ.

- **Public headers.** A library's public headers live in the framework
  (`fw/include/`, or `fw/local/include/` for the framework's own modules), not in
  the module. The library runs `moc` on a header there that contains `Q_OBJECT`,
  `Q_GADGET` or `Q_NAMESPACE` and has the base name of one of the module's
  sources (`Counter.h` for `src/Counter.cpp`), as well as on the module's own
  `include/*.h`. A header several sources implement is named in
  `QT_MOC_HEADERS=` (relative to those folders).
- **Link flags travel.** The Qt libraries a library was built with are written to
  its `lib<name>.linkdeps` like OpenMP's, so a program or library that lists it in
  `LIBS=` links Qt without a `QT_MODULES=` of its own. It declares `QT_MODULES=`
  only to compile against Qt's headers, which a library whose public headers
  include Qt's imposes on its consumers.
- **Run time.** A shared library built against Qt needs Qt where the program that
  loads it finds it; on Windows that is `PATH`, as for a program.

Paths: the Qt rules use paths relative to the module, as the rest of the build
does, so a directory name with a space or punctuation works for programs and
libraries alike (case 122 builds both in `sp dir (1) & co's #x`).

MOC's content-based trigger is the one genuinely new discovery mechanism
here — everything else reuses the extension-based `SRCS` auto-discovery
loop already in place.

## Generated-file destinations — closely mirroring yacc/lex

Every generated Qt artifact follows the **existing** rule for generated
files exactly: private by default in the module's own
`build/<KEY>/include/`, explicitly promoted to the framework's shared
`build/<KEY>/include/` only via `INCL=` (`REQ-generated-headers-in-build-tree-req`).

| Qt input | Generated | Staged | Compiled? | `INCL=`-promotable? |
|---|---|---|---|---|
| `src/foo.ui` | `ui_foo.h` | `build/<KEY>/obj/`, then copied to `build/<KEY>/include/` — identical two-step to `.y`'s generated header | No — `#include`d by a hand-written `.cpp` | Yes, same mechanism as a `.y`'s `-d` header |
| `include/foo.h` (contains `Q_OBJECT`/etc.) | `moc_foo.cpp` | `build/<KEY>/obj/` only | Yes → `.o`, linked | N/A — not a header, same as `.y`'s generated `.c` half |
| `src/foo.qrc` | `qrc_foo.cpp` | `build/<KEY>/obj/` only | Yes → `.o`, linked | N/A |

No new destination convention is introduced — a `.ui` header is treated
exactly like a yacc header, and `moc_*.cpp`/`qrc_*.cpp` are treated
exactly like a yacc `.c` file: compiled in place, never promoted.

## Progressive test harness

Verifying this mechanism needs real Qt applications, not just unit
tests of the `.mk` logic — and every level must be runnable headlessly
(no real display server), so it works in the same CI context as the
rest of the test harness. Four levels, each adding exactly one new
piece of the mechanism (`REQ-qt-progressive-test-harness-req`):

| Level | App | Proves | Headless via |
|---|---|---|---|
| 0 | `QCoreApplication` console app (`QString`, `qDebug()`) | `QT_MODULES=Core` linking/include resolution only — zero code generation | Naturally headless (no GUI module at all) |
| 1 | Adds a `QObject`-derived class with a signal connected to a slot, run inside a `QCoreApplication` event loop | MOC discovery, generation, compile, link | Still `QtCore`-only, naturally headless |
| 2 | A `QWidget` driven by a `.ui` file (`QT_MODULES=Core Widgets Gui`) | UIC | `QT_QPA_PLATFORM=offscreen` — Qt's own supported headless platform plugin, not a workaround |
| 3 | Level 2 plus an embedded icon via `.qrc` | RCC | Same `offscreen` platform |

QML/Qt Quick is explicitly out of scope for this initial harness — a
further level if ever needed, not designed here.

## Translations

Each `src/<name>.ts` is one language. A build runs `lrelease` on it and writes
`<name>.qm` into `QT_TRANSLATIONS_DIR`, a path relative to `build/<KEY>/`
(default `bin/translations`, next to the program) or an absolute one; a relative
one is mirrored into the prefix by `install`. Finding the file at run time is
the program's business (`examples/qtedit` shows one order of places). `lupdate`
is not run by a build.

## Finding the tools

`moc`, `uic`, `rcc` and `lrelease` are looked for in `QT_PREFIX/bin` on Windows,
elsewhere in the directories `pkg-config` names for the Core module
(`host_bins`, `host_libexecs`, `libexecdir`, `bindir`), then on `PATH`.
`host_bins` alone is not enough: it is empty in the Qt 6.12.0 `.pc` files of
MacPorts, where `moc`, `uic` and `rcc` are in `libexecdir` and `lrelease` in
`bindir`.

## Not yet decided

- The four level apps above were not written as such. `examples/qtedit`
  (test cases 119 and 122) covers what they were to prove and more: a worker
  thread, translations, `QtNetwork` (https), `QtPrintSupport` and a headless
  `--selftest`.
- Qt 5: untried.

## Distributing a Qt program

`bmake bundle` carries Qt and its plugins with the program (on macOS as
`<name>.app`): see `95-installation-and-packaging.md`, "Qt".
