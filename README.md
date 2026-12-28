# Bmake It

[![Matrix](https://github.com/SylvainSouche/bmake-it/actions/workflows/matrix.yml/badge.svg?branch=main)](https://github.com/SylvainSouche/bmake-it/actions/workflows/matrix.yml)
[![License: BSD-3-Clause](https://img.shields.io/github/license/SylvainSouche/bmake-it)](LICENSE)
[![Latest tag](https://img.shields.io/github/v/tag/SylvainSouche/bmake-it?sort=semver)](https://github.com/SylvainSouche/bmake-it/tags)
[![Last commit](https://img.shields.io/github/last-commit/SylvainSouche/bmake-it)](https://github.com/SylvainSouche/bmake-it/commits/main)
[![Open issues](https://img.shields.io/github/issues/SylvainSouche/bmake-it)](https://github.com/SylvainSouche/bmake-it/issues)
[![Stars](https://img.shields.io/github/stars/SylvainSouche/bmake-it)](https://github.com/SylvainSouche/bmake-it/stargazers)

A BSD-make-based, cross-platform build system for C/C++ (and lex/yacc),
inspired by Dassault Systèmes RADE/`mkmk` concepts (workspaces, frameworks,
modules, prerequisites) while staying idiomatic to BSD make. Shorthand: `bmk`.

## Documentation

| For | Read |
|---|---|
| Learning it, with examples and a settings reference | [docs/manual.pdf](docs/manual.pdf) |
| Looking something up | `man bmake-it`, and a page per `mk` file (`man mk.lib.mk`) |
| The exact rules, with the requirement behind each | [docs/spec/](docs/spec/), starting at [00-overview.md](docs/spec/00-overview.md) |
| What the current level of a project offers | `bmake help` |
| What each version holds | [VERSION.md](VERSION.md) |

[docs/freshness.map](docs/freshness.map) records when each section was last read
against the files it describes. After a change, this lists the sections to read
again, and `stamp` records that you did:

```sh
sh tests/harness/check-docs.sh
sh tests/harness/check-docs.sh stamp docs/manual.tex 'Qt Applications / Finding Qt'
```

## Features

- C, C++, lex and yacc; workspaces, frameworks and modules found by convention,
  built in dependency order; a change rebuilds what it affects.
- macOS, Linux, FreeBSD, NetBSD and Windows (Cygwin, mingw-w64 and MSVC output),
  with cross builds from a sysroot.
- Third-party libraries: from `pkg-config`, from a prefix, or fetched, checked,
  patched and built.
- Qt applications without `qmake` or CMake.
- Unit tests (ATF and Kyua) with JUnit reports, also on a remote target;
  sanitizers; HTML build and test dashboards; Doxygen documentation.
- Relocatable `install`, and `bundle`, which carries the third-party libraries.

## Layout

```
mk/                  # the make files: one per role (workspace, framework, prog,
                     # lib, tst), one per toolchain, one per feature
man/                 # a manual page per mk file; start with bmake-it(7)
include/             # bmk_export.h (portable dllexport/dllimport macros)
scripts/             # helpers the make files call, and install-env.sh
contrib/atf-bmk/     # the ATF that Bmake It can build itself
examples/            # myworkspace (two frameworks), qtedit (a Qt editor)
tests/               # the suite for mk/ itself, and the platform matrix
docs/spec/           # design specification
docs/manual.tex      # the manual
project-model/       # requirements and decisions (see Methodology)
VERSION, VERSION.md  # the current version, and what each holds
```

## Prerequisites

`bmake` itself, plus a C/C++ toolchain. Where `bmake` comes from depends
on the host:

| Host | Get `bmake` via |
|---|---|
| FreeBSD, NetBSD | Already the base system's own `make` — nothing to install |
| macOS | MacPorts `sudo port install bmake`, Homebrew `brew install bmake`, or pkgsrc/pkgin `pkgin install bmake` — pick whichever you already use; the toolchain itself should come from that same package manager too, not Xcode CLT by default. See Toolchain tiers below |
| Debian, Ubuntu, other Linux | `sudo apt install bmake` (or your distro's equivalent package) |
| Windows | Cygwin: select the `bmake` package in Cygwin's own `setup-x86_64.exe` package chooser. `TOOLCHAIN=msvc` finds MSVC by itself from a plain Cygwin shell, in this order: `cl.exe` already on `PATH` (a Visual Studio developer prompt); a mounted **EWDK** given as `BMK_EWDK_ROOT=F:\` (no Visual Studio install needed — the ISO's MSVC and Windows SDK are used in place); an installed Visual Studio or Build Tools found by `vswhere.exe`. See `mk/mk.vcvarsall.mk` and `mk/mk.toolchain.msvc.mk` |

`flex`/`bison` (or `yacc`/`lex`) are only needed if a module has `.y`/
`.l` grammar sources — optional otherwise. `IMPORT=fetch:`/`fetch-bin:`
modules need `curl`, `wget` or the system's own downloader (`fetch` on FreeBSD, `ftp` on NetBSD/OpenBSD), `sha256sum` or `shasum`, `tar` (and
`unzip` for a `.zip` distfile), and `patch` when `FETCH_PATCHES=` is set
— on Cygwin, `unzip` and `patch` are separate packages in its installer;
a missing one is reported by name.

`bmake test` needs ATF (`atf-c`, `atf-c++`, `atf-sh`) and Kyua: the base
system on FreeBSD/NetBSD, the `atf`/`kyua` packages elsewhere. Cygwin
packages neither: build them with `tests/harness/provision/build-atf-kyua.sh`
(ATF 0.23, Lutok 0.6.1, Kyua 0.14.1 into `/usr/local`) after installing the
Cygwin packages `lua` and `liblua-devel` at 5.4.4 (test versions — stable is
5.3, which Lutok 0.6 does not take), `libsqlite3-devel` and `sqlite3`. Bmake
It finds ATF beside the Kyua it runs. On Windows, mingw-w64 and MSVC test
programs run under that Kyua too, with an ATF that Bmake It builds itself
(`BMK_ATF=bundled` asks for it anywhere).

Qt modules need Qt 6 (MacPorts `qt6-qtbase qt6-qttools`; Debian `qt6-base-dev
qt6-base-dev-tools qt6-l10n-tools`; on Windows an unpacked kit named by
`QT_PREFIX=`). `bmake bundle` can need `patchelf` on Linux and the BSDs.

### Toolchain tiers

"Tier 1" means fully supported and searched/preferred first; "tier 2"
means still supported, just lower priority. Two separate tiering
schemes, for two separate concerns:

**macOS — which package manager provides the toolchain**
(`docs/spec/00-overview.md`):

| Tier | Package manager | Notes |
|---|---|---|
| 1 | MacPorts | `/opt/local/bin` — where Bmake It itself originated |
| 1 | Homebrew | `/opt/homebrew/bin` (Apple Silicon) or `/usr/local/bin` (Intel) — broadest macOS adoption |
| 1 | pkgsrc/pkgin | `/opt/pkg/bin` — consistency with the BSD ecosystem Bmake It already depends on for NetBSD |
| 2 | Nix | `~/.nix-profile/bin` — none of the above three reasons apply |
| *(never preferred)* | Apple's own Xcode CLT | `/usr/bin` — searched last, only as a fail-loud-beats-no-detection fallback |

**Windows — which toolchain produces `win`-target output**
(`mk/mk.toolchain.msvc.mk`, `mk/mk.toolchain.llvm.mk`):

| Tier | Toolchain | Notes |
|---|---|---|
| 1 | MSVC (`cl.exe`/`link.exe`) | Run from a Cygwin-hosted `bmake` shell, command-line only |
| 1 | Cygwin-native gcc/llvm | Same Cygwin-hosted workflow |
| 2 | mingw-w64 cross-compilation | From any capable host — no Cygwin required |

All three Windows paths produce genuine `win`-target output; tier 2 here
just means "no Cygwin host needed," not "less capable."

## Using Bmake It in your own project

Every `mk.*.mk` role file needs to find the rest of Bmake It's `mk/`
directory. Inside this repo (`examples/myworkspace/`) that's automatic —
each worked-example makefile hardcodes its own relative path back to
`mk/`. For a project of your own, living somewhere else entirely, run
the setup script once:

```sh
sh /path/to/bmake-it/scripts/install-env.sh
```

This appends a small, clearly-marked block to your shell's own rc file
(`~/.zshrc`, `~/.bashrc`, `~/.config/fish/config.fish`, or `~/.profile`,
detected from `$SHELL`) setting `MAKESYSPATH` — bmake's own native
search path for shared, reusable make files (`.include <file>`, and the
last-resort fallback for `.include "file"` too), not a general-purpose
flags variable. It prints exactly what it's about to change and asks for
confirmation first; pass `-y` to skip the prompt (e.g. in a dotfiles
repo's own setup script). Re-running it is safe — it replaces its own
block in place rather than duplicating it. `--uninstall` removes exactly
what it added. `--system` (Linux only, needs root) writes
`/etc/profile.d/bmake-it.sh` instead, so every user gets it without
touching individual dotfiles — macOS/Windows system-level setup isn't
designed yet, user-level covers every host in the meantime.

Once that's sourced (open a new shell, or `. ~/.zshrc` etc.), any
project's own `makefile` just needs:

```makefile
PARENT_WS=
.include "mk.workspace.mk"
```

No `BMK_MKDIR=` needed at all — it's still supported as an explicit
override (`BMK_MKDIR=/path/to/mk`, in the makefile or on the command
line) if you'd rather not touch shell configuration, but every `mk.*.mk`
file already auto-computes it correctly from wherever it was actually
found, whether that's a local relative path or `MAKESYSPATH`. That `mk/`
directory may be reached through a symlink to it.

### Names with a space or punctuation in them

A workspace, framework or module directory (and any directory above them, and the
one the `mk/` files are in) may have a space, parentheses, an apostrophe, an
ampersand or a hash sign in its name: `My Projects/Fw (x86)/R&D.m`. Where you
write such a name yourself — `PREREQS=` and `PARENT_WS=` — put a backslash before a
space, an apostrophe and a hash sign: `PREREQS = My\ Framework John\'s`. A
character that cannot be carried through every command Bmake It runs (a tab, a
backslash, `" $ ; | < > * ? ! : ,` and a backquote) is
refused before anything is built, by a message that names it. Give the `mk/`
directory to bmake through `MAKESYSPATH` (or `-m`, if its name has a colon).
Details and the reasons: [docs/spec/85-names-and-paths.md](docs/spec/85-names-and-paths.md).

### Parallel builds

`bmake -j8` builds, tests and reports what `bmake` does. Frameworks and modules
are still built one at a time, in order; the files of one module compile in
parallel, so the gain grows with the number of sources per module. As in any
parallel bmake, a command's error messages come out on standard output, among
`--- target ---` lines. `bmake run` is never parallel: the program keeps your
terminal and its own output.

### Installing and bundling

```
bmake install DESTDIR=/tmp/stage PREFIX=/opt/demo
bmake bundle  DESTDIR=/tmp/stage PREFIX=/opt/demo
```

`install` puts a relocatable tree in `DESTDIR` + `PREFIX` and relies on the
system for third-party libraries. `bundle` does the same and copies those
libraries beside the programs, so the tree runs on a machine without them. Qt
comes with its plugins; on macOS the result is an application, `<name>.app`.
On Linux and the BSDs it can need `patchelf`, and says so when it does.
Details and limits:
[docs/spec/95-installation-and-packaging.md](docs/spec/95-installation-and-packaging.md).

## Quick start

```sh
# See Prerequisites above for getting bmake and a toolchain installed
cd examples/myworkspace
bmake                          # build for host OS/arch (e.g. linux-amd64)
bmake TARGET=freebsd TARGET_ARCH=amd64 TOOLCHAIN=gcc   # select target key
bmake clean
bmake install DESTDIR=/tmp/stage PREFIX=/usr/local
```

Run the example binary:

```sh
LD_LIBRARY_PATH=build/linux-amd64/lib ./build/linux-amd64/bin/hello
# → Hello, Bmake It!
```

Start a new workspace by hand, or let Bmake It write the makefiles:

```sh
bmake add-parent WS=/abs/path/to/other/workspace   # build on another workspace
bmake add-prereq FW=System                         # from a framework: use another
```

Set variables **before** the `.include` in every makefile; one set after it may
not be seen.

Generate docs and run unit tests (from a framework or module directory):

```sh
bmake docs             # Doxygen HTML for this framework (or every framework +
                       # a workspace landing page, from the workspace root)
bmake test             # build + run this module's TESTS_CXX=/TESTS_C=/TESTS_SH=
                       # via ATF/Kyua; JUnit XML report
bmake test REPORT=yes  # same, plus a full HTML report
bmake run PROGRAM=lasviewer ARGS="--snapshot out.png"
                       # run any program with the build environment set (PATH,
                       # library path, BMK_*); PROGRAM=sh opens a subshell in it
```

See `docs/spec/70-documentation-generation.md`, `docs/spec/80-unit-testing.md` and,
for `run`, `docs/spec/40-cli-reference.md`.

## Domain model

| Concept    | Role makefile        | Key macros                          |
|------------|-----------------------|-------------------------------------|
| Workspace  | `mk.workspace.mk`    | `PARENT_WS=` (absolute paths)       |
| Framework  | `mk.framework.mk`    | `PREREQS=` (**mandatory**, even empty) |
| Executable | `mk.prog.mk`         | `PROG=`, `LIBS=`                    |
| Library    | `mk.lib.mk`          | `LIB=`, `LIB_SHARED=YES\|NO`, `INCL=`, `SHLIB_MAJOR=` |

- **Module dirs** named `NAME.m`, auto-discovered.
- **Frameworks** auto-discovered via `makefile` containing `PREREQS=`.
- **Header visibility** (3 levels): `fw/include/` (public via PREREQS),
  `fw/local/include/` (all modules of this framework), `module.m/include/`
  (private). Generated headers stay private unless listed in `INCL=`.
- **LIBS=** is link-only; it does not affect header search.
- **Build outputs** under `build/<os>-<arch>[-toolchain]/{bin,lib,share,obj,include}/`.

## Target key

`<os>-<arch>[-<toolchain>][-<abi>]` with defaults omitted (`llvm`, platform
default ABI). Concrete keys include `macos-arm64`, `macos-arm64-gcc`,
`freebsd-amd64`, `freebsd-amd64-gcc`. On `win` the ABI slot is read from
the compiler itself (`-dumpmachine`), never assumed: `win-amd64-msvc`
(MSVC, the default ABI), `win-amd64-cygwin` / `win-amd64-gcc-cygwin`
(Cygwin's own clang/gcc: POSIX output linked against `cygwin1.dll`),
`win-amd64-mingw` / `win-amd64-gcc-mingw` / `win-arm64-mingw` (mingw-w64:
native Windows output). Host builds also work (e.g. `linux-amd64` on a
Linux host).

On a Cygwin host, `ABI=mingw` builds native Windows (mingw-w64) output
instead of Cygwin output — install `mingw64-x86_64-gcc-core` and
`mingw64-x86_64-gcc-g++` (and optionally `lld`):

```sh
bmake ABI=mingw                  # clang --target=x86_64-w64-mingw32 → build/win-amd64-mingw/
bmake TOOLCHAIN=gcc ABI=mingw    # x86_64-w64-mingw32-gcc            → build/win-amd64-gcc-mingw/
```

## Status

In use, and tested by the suite in `tests/` (about 130 cases) on macOS, FreeBSD,
Linux and Windows; NetBSD is covered by the platform matrix. The version is in
`VERSION`. Known limits:

- **Packaging**: `install` and `bundle` work; targets for package formats (`pkg`,
  `deb`, `rpm`, `msi`, `port`) are designed and not implemented. Binaries are
  signed ad hoc only.
- **Cross builds** use LLVM and a sysroot you provide; `gcc` cross-compiles to
  Windows (mingw-w64) only. `FETCH_BUILD=cmake` or `meson` does not carry the
  cross flags to the fetched project (except mingw-w64 output).
- **Headers are not transitive**: a framework lists in `PREREQS=` every framework
  whose headers it includes. Libraries are: `LIBS=` adds a library's own.
- **`REQUIRES=`** checks presence only, not versions.
- **Qt**: no cross builds, no Cygwin runtime, no `TOOLCHAIN=gcc` on FreeBSD; not
  tried with Qt 5 or on NetBSD.
- **ATF for native Windows** lacks what needs `fork(2)`
  ([the matrix of features](docs/spec/81-atf-feature-matrix.md)).

## Methodology

`project-model/` was built with **discovery-driven-dev**, a Claude Code
skill for keeping requirements, decisions, and implementation links in durable
files instead of conversation history. Bmake It was its first real testbed;
link to the skill's own repo to follow once it's published.

### Specs vs. implementation: three layers, one direction of truth

This repo has three places a claim about the build system could live, and
they are not peers:

1. **`project-model/`** is the source of truth. Every requirement (REQ),
   decision (DEC), observation (OBS), and implementation link (IMPL) is a
   machine-checked object — `model.py check --strict` verifies the graph
   is internally consistent (no dangling edges, no tampered frontmatter),
   and `check_impl.py` cross-checks it against the actual code via
   `@impl <IMPL-id>` markers (catching an IMPL claiming code that no
   longer exists, or code with no corresponding model entry).
2. **`mk/*.mk` (and other code)** is the implementation. It either carries
   an `@impl` marker pointing at a real IMPL object, or it doesn't exist
   in the model's eyes yet — `check_impl.py`'s "uncovered leaves" report
   is the honest list of confirmed requirements with no implementation.
3. **`docs/spec/*.md` and `docs/manual.tex`** are a hand-written prose
   *synthesis* of (1), for a human reader who doesn't want to read 300+
   individual model files. Every claim in a `docs/spec/*.md` chapter cites
   the `REQ-`/`CON-`/`NREQ-` alias it comes from — a claim with no
   citation is suspect. This layer is **not** auto-generated and **not**
   authoritative: it is written by hand after a feature lands in (1) and
   (2), which means it can and does lag behind. If `project-model/` and
   `docs/spec/` ever disagree, `project-model/` is right.

Practical discipline: when a feature is implemented and modeled, update
its `docs/spec/*.md` chapter (or add a new one) in the same pass — don't
let the prose synthesis silently drift, the way it did for documentation
generation, local-mk customization, and unit testing before this note was
written.

## License

BSD 3-Clause — see [`LICENSE`](LICENSE).
