# mk.common.mk — shared definitions for Bmake It
# Included by workspace / framework / prog / lib roles.

.if !defined(_MK_COMMON_MK_)
_MK_COMMON_MK_ = 1

# A module makefile may .include this file first, before any role file, to
# read TARGET, TARGET_ARCH and _TARGET_KEY in its own top section -- no role
# file has set BMK_MKDIR yet, so it is this file's own directory
# (common-includable-first-req). Settings this file reads at parse time
# (TOOLCHAIN, ABI, OPENMP, SANITIZE, ...) must then come BEFORE the include,
# or on the command line: mk.resolved.mk stops the build on a later change.
# @impl 0f87-6aea-ddec-7e01
.if !defined(BMK_MKDIR)
BMK_MKDIR := ${.PARSEDIR}
.endif

# Stop, before anything else runs, in a directory whose name -- or whose mk
# directory's name -- carries a character Bmake It cannot (yet) carry through
# every command it runs: a space, a colon, an equals sign in a name used to
# end in a shell error, a build that did nothing, or an unquoted rm -rf of the
# wrong directory (path-characters-refused-upfront-req). The script reads the
# directory from the shell and the mk directory from the environment, never from
# a command line or a make variable (make expands a variable's value again each
# time it is used, so a $ in a name would already be gone).
# Not skipped for clean or a -V query: clean is the dangerous one.
# @impl 0f87-6aee-e982-0f20
.export BMK_MKDIR
_BMK_PATH_CHECK != sh "$$BMK_MKDIR/../scripts/check-names.sh" 2>&1 || true
.if !empty(_BMK_PATH_CHECK)
.  error "${_BMK_PATH_CHECK}"
.endif
_BMK_PARSE_TIME_VARS = TOOLCHAIN ABI TARGET TARGET_ARCH OPENMP SANITIZE

# ---------------------------------------------------------------------------
# Names and paths in word lists (path-characters-supported-req)
#
# Make splits a value at a space, reads # as a comment and ' as a quote, and a
# variable name cannot carry =. A directory name that has any of these --
# "My Framework", "C#", "John's", "R&D", "Fw (x86)" -- is therefore written, in
# every word list and in every variable name made from it, with each of them
# as %XX (percent-encoding; % itself is %25): SUBDIR_FRAMEWORKS, SUBDIR_MODULES,
# the module dependency lists, _PREREQS_E, _PARENT_WS_E. A name without those
# characters is unchanged, so nothing else looks different.
#   ${name:${_BMK_DEC}}      the name back, for a message or a path in make
#   ${name:${_BMK_DEC}:Q}    ... quoted for the shell, for a recipe
#   ${list:${_BMK_ENC}}      a list as the user writes it (a space, an apostrophe
#                            written \ and \') as encoded words
#   ${path:${_BMK_ENCW}}     ONE string, spaces and all (a directory), as one word
# scripts/bmk-names.sh does the same in the shell (bmk_enc, bmk_dec); case 117
# checks that the two agree. The user writes a name with a space in PREREQS= or
# PARENT_WS= as My\ Framework, an apostrophe as John\'s, a hash as C\#.
# @impl 0f87-6af0-c379-4dfe
# ---------------------------------------------------------------------------
_BMK_E1 = S/%/%25/g:S/\\ /%20/g:S/\\'/%27/g:S/'/%27/g:S/\#/%23/g:S/&/%26/g:S/(/%28/g:S/)/%29/g:S/=/%3D/g
_BMK_E2 = S/[/%5B/g:S/]/%5D/g:S/~/%7E/g:S/{/%7B/g:S/}/%7D/g
_BMK_ENC = ${_BMK_E1}:${_BMK_E2}
_BMK_W1 = S/%/%25/gW:S/ /%20/gW:S/'/%27/gW:S/\#/%23/gW:S/&/%26/gW:S/(/%28/gW:S/)/%29/gW:S/=/%3D/gW
_BMK_W2 = S/[/%5B/gW:S/]/%5D/gW:S/~/%7E/gW:S/{/%7B/gW:S/}/%7D/gW
_BMK_ENCW = ${_BMK_W1}:${_BMK_W2}
# (the space comes back last, and % after it as one word (W): every modifier after
# a space is in the value splits it again and joins the pieces with ONE space, so
# a name with two adjacent spaces would lose one)
_BMK_D1 = S/%23/\#/g:S/%27/'/g:S/%26/\&/g:S/%28/(/g:S/%29/)/g:S/%3D/=/g
_BMK_D2 = S/%5B/[/g:S/%5D/]/g:S/%7E/~/g:S/%7B/{/g:S/%7D/}/g:S/%20/ /g:S/%25/%/gW
_BMK_DEC = ${_BMK_D1}:${_BMK_D2}
_PARENT_WS_E = ${PARENT_WS:${_BMK_ENC}}
# The directory's own name. ${.CURDIR:T} alone is wrong with a space in the path:
# a modifier works on each word of a value, so it returns the last piece of every
# word ("p Fw" for /tmp/p p/Fw); :tW makes the whole path one word.
_CURNAME = ${.CURDIR:tW:T}

# ---------------------------------------------------------------------------
# Host detection → default TARGET / TARGET_ARCH / TOOLCHAIN
# ---------------------------------------------------------------------------
# Computed unconditionally (not just when TARGET is unset): the host OS is
# also what selects mk.paths.<os>.mk below, for locating the HOST-native
# compiler when not cross-compiling -- that's needed even when TARGET was
# explicitly given (e.g. TARGET=freebsd for cross, or TARGET=all for clean).
#
# pass-values-down-req: a value worked out by asking the system is exported, so
# the bmake runs below this one take it instead of asking again: one build runs
# bmake many times, and a process start is slow on Cygwin (11 ms each, 2026-11-02).
# It lasts as long as the build. Named apart from host-target.mk's _HOST_ARCH.
# @impl 7854-6ae8-fb43-5b08
.if !defined(_BMK_HOST_OS) || !defined(_BMK_HOST_ARCH)
_BMK_HOST_OS != uname -s | tr '[:upper:]' '[:lower:]'
_BMK_HOST_ARCH != uname -m
.  export _BMK_HOST_OS _BMK_HOST_ARCH
.endif
_HOST_OS := ${_BMK_HOST_OS}
_HOST_ARCH := ${_BMK_HOST_ARCH}

# Host OS/arch normalized to this project's own labels -- computed
# unconditionally (not just as a TARGET/TARGET_ARCH default) because cross
# compilation detection below needs to compare the REQUESTED target against
# what the host actually is, regardless of whether TARGET was defaulted or
# explicitly given.
.if ${_HOST_OS} == "darwin"
_HOST_OS_LABEL = macos
.elif ${_HOST_OS} == "freebsd"
_HOST_OS_LABEL = freebsd
.elif ${_HOST_OS} == "linux"
_HOST_OS_LABEL = linux
# Cygwin's own `uname -s` is not a clean "cygwin" -- it's version-suffixed
# (e.g. "CYGWIN_NT-10.0-19045", varies by Windows build), so it can never
# be matched with a plain ==. Glob-match the prefix instead.
# @impl 0f87-6a98-96de-1355
.elif ${_HOST_OS:Mcygwin*}
_HOST_OS_LABEL = win
.else
_HOST_OS_LABEL = ${_HOST_OS}
.endif

.if ${_HOST_ARCH} == "x86_64" || ${_HOST_ARCH} == "amd64"
_HOST_ARCH_LABEL = amd64
.elif ${_HOST_ARCH} == "aarch64" || ${_HOST_ARCH} == "arm64"
_HOST_ARCH_LABEL = arm64
.else
_HOST_ARCH_LABEL = ${_HOST_ARCH}
.endif

.if !defined(TARGET) || empty(TARGET)
TARGET = ${_HOST_OS_LABEL}
.endif

.if !defined(TARGET_ARCH) || empty(TARGET_ARCH)
TARGET_ARCH = ${_HOST_ARCH_LABEL}
.endif

.if !defined(TOOLCHAIN) || empty(TOOLCHAIN)
TOOLCHAIN = llvm
.endif

# pass-values-down-req: what the values below depend on. A run where this differs
# from the run above it (another PATH, another toolchain or target) asks again.
# @impl 7854-6ae8-fb43-5b08
_BMK_PASS_KEY := ${PATH}|${TOOLCHAIN}|${ABI:U}|${TARGET}|${TARGET_ARCH}|${BMK_EWDK_ROOT:U}|${BMK_MINGW_SYSROOT:U}
.if "${_BMK_PASS_FOR:U}" == "${_BMK_PASS_KEY}"
_BMK_PASS_OK = yes
.else
_BMK_PASS_OK = no
_BMK_PASS_FOR := ${_BMK_PASS_KEY}
.  export _BMK_PASS_FOR
.endif

# Are we actually cross-compiling? (REQ-target-arch-toolchain-selection-is-custom-req)
.if ${TARGET} == ${_HOST_OS_LABEL} && ${TARGET_ARCH} == ${_HOST_ARCH_LABEL}
BMK_IS_NATIVE_BUILD = yes
.else
BMK_IS_NATIVE_BUILD = no
.endif

# ---------------------------------------------------------------------------
# Target key  (REQ-target-key-omit-defaults-req)
# <os>-<arch>[-<toolchain>][-<abi>]
# Defaults omitted: toolchain=llvm, abi = platform default (glibc on linux)
# ---------------------------------------------------------------------------
# (computed after the toolchain file below: on win the ABI slot comes from
# the compiler itself)

# lib-file-forms-include-mingw-import-req: every file name a library <n>
# can have on disk, one list for every lookup (LIBS= existence check and
# relink prerequisite in mk.prog.mk/mk.lib.mk, IMPORT= probing) -- `@`
# stands for <n>, expanded with ${_LIB_FILE_FORMS:S/@/<n>/g}. Five copies
# of a list without lib<n>.dll.a, mingw-w64's DLL import library, used to
# reject e.g. a staged libcurl.dll.a as "not built yet" although GNU ld and
# lld both link it (2026-10-15).
# @impl 7854-6ad0-fb85-c2c6
_LIB_FILE_FORMS = lib@.a lib@.dll.a lib@.so lib@.dylib @.lib

# mingw-on-cygwin-req: does this build produce mingw-w64 output? Always when
# cross-compiling to win with a non-MSVC toolchain (tier 2); on a Cygwin
# host also for its own arch when asked with ABI=mingw -- without it, a
# Cygwin host's gcc/clang give Cygwin (cygwin1.dll) output. Decided here,
# before the toolchain file, which picks the compiler and flags from it.
# @impl 7854-6ad0-e970-479a
_BMK_WIN_MINGW = no
.if ${TARGET} == "win" && ${TOOLCHAIN} != "msvc" && ${ABI:U} != "msvc"
.  if ${BMK_IS_NATIVE_BUILD} == "no" || ${ABI:U} == "mingw"
_BMK_WIN_MINGW = yes
.  endif
.endif
# clang-msvc-toolchain-req: does this build produce MSVC-runtime output?
# TOOLCHAIN=msvc (cl.exe), or TOOLCHAIN=llvm ABI=msvc (clang-cl and lld-link
# against the same MSVC headers and libraries, mk.toolchain.msvc.mk). Every
# branch about the MSVC runtime -- library names, imports, the ATF built for
# it, its sanitizer and OpenMP limits -- tests this, not TOOLCHAIN.
# @impl 7854-6ae5-dc2f-8e71
_BMK_MSVC_ABI = no
.if ${TARGET} == "win" && (${TOOLCHAIN} == "msvc" || (${TOOLCHAIN} == "llvm" && ${ABI:U} == "msvc"))
_BMK_MSVC_ABI = yes
.endif
.if ${TARGET} == "win" && ${ABI:U} == "msvc" && ${TOOLCHAIN} == "gcc" && empty(.MAKEFLAGS:M-V*)
.  error "ABI=msvc with TOOLCHAIN=gcc: gcc does not build for the MSVC runtime -- use TOOLCHAIN=msvc (cl.exe) or TOOLCHAIN=llvm ABI=msvc (clang); gcc gives Cygwin output, or mingw-w64 with ABI=mingw"
.endif

.if ${TARGET_ARCH} == "amd64"
_MINGW_TRIPLE = x86_64-w64-mingw32
.elif ${TARGET_ARCH} == "arm64"
_MINGW_TRIPLE = aarch64-w64-mingw32
.else
_MINGW_TRIPLE = ${TARGET_ARCH}-w64-mingw32
.endif

# ---------------------------------------------------------------------------
# Build / distrib roots
# ---------------------------------------------------------------------------
BUILD_ROOT   = build/${OS_ARCH}
DISTRIB_ROOT = distrib/${OS_ARCH}

# ---------------------------------------------------------------------------
# clean scope (REQ-clean-removes-all-derived-artifacts-req / target-selection
# semantics unchanged from clean-target-scope-req): plain `clean` touches only
# the current/selected target's build/<KEY>/ and distrib/<KEY>/; the special
# value TARGET=all wipes every target's output at once.
# ---------------------------------------------------------------------------
.if ${TARGET} == "all"
CLEAN_ALL_TARGETS = yes
.else
CLEAN_ALL_TARGETS = no
.endif

# Relative to current makefile's directory
OBJDIR   = ${BUILD_ROOT}/obj
BINDIR_LOCAL = ${BUILD_ROOT}/bin
LIBDIR_LOCAL = ${BUILD_ROOT}/lib
INCDIR_LOCAL = ${BUILD_ROOT}/include
SHAREDIR_LOCAL = ${BUILD_ROOT}/share

# install (install-relinks-relative-runpaths-req): where it puts things, where a
# module relinks what it installs, and the run paths an installed binary gets --
# relative to the binary itself, so the installed tree works wherever it is put
# and once the build tree is gone. Windows has no run path (its DLLs go next to
# the programs). -z origin marks the binary for loaders that want it told.
# @impl 0f87-6b1a-8ca1-0e3b
_INST_DEST  = ${DESTDIR}${PREFIX:U/usr/local}
_INST_STAGE = ${BUILD_ROOT}/inst
.if ${TARGET} == "macos"
_INST_RPATH_PROG = -Wl,-rpath,@executable_path/../lib
_INST_RPATH_LIB  = -Wl,-rpath,@loader_path
.else
# For a bundle, DT_RPATH rather than DT_RUNPATH: only DT_RPATH is also searched
# for what the carried libraries load in turn.
_INST_RPATH_PROG = -Wl,-z,origin -Wl,-rpath,\$$ORIGIN/../lib ${_BMK_BUNDLE:D-Wl,--disable-new-dtags}
_INST_RPATH_LIB  = -Wl,-z,origin -Wl,-rpath,\$$ORIGIN
.endif

# bmk_export.h (portable dllexport/dllimport macro, REQ-msvc-shared-lib-export-req)
# lives alongside mk/ in the project root -- put it on every module's
# include path unconditionally, not just when TARGET=win, since it's a
# harmless no-op include on every other platform too.
# FreeBSD's sys.mk sets CXXFLAGS ?= ${CFLAGS:N-std=*:...}, a lazy copy of
# CFLAGS: everything added to both below reached C++ compiles twice (the
# -include of a forced header, -std=, every -I -- OpenRider on FreeBSD 15,
# 2026-10-29). Fixed to its value now, it keeps what the system and the
# module gave it and gets each addition once.
CXXFLAGS := ${CXXFLAGS:U}
# Where the mk files' directory holds an "=", it is a system directory: the
# compiler then leaves bmk_export.h out of the .d files it writes, so the
# absolute path never reaches a dependency line, where a newer bmake would read
# the word as a target-local assignment and drop every source after it on the
# line (bmake-equals-source-ends-dependency-line-obs).
# @impl 0f87-6b1a-9850-4413
.if !empty(BMK_MKDIR:M*=*)
_BMK_INC = -isystem ${BMK_MKDIR:Q}/../include
.else
_BMK_INC = -I${BMK_MKDIR:Q}/../include
.endif
CFLAGS   += ${_BMK_INC}
CXXFLAGS += ${_BMK_INC}

# ---------------------------------------------------------------------------
# Host tool-search prefixes (REQ-toolchain-mk-must-set-explicit-cc-paths-req-v5)
# One mk.paths.<os>.mk per host OS, declaring where that platform's package
# manager(s) actually put compilers -- e.g. pkgsrc on NetBSD lands in
# /usr/pkg/bin, not /usr/bin. mk.toolchain.*.mk consume _TOOL_PREFIXES
# instead of guessing a single shared list for every OS.
# ---------------------------------------------------------------------------
.if exists(${BMK_MKDIR}/mk.paths.${_HOST_OS}.mk)
.  include "${BMK_MKDIR}/mk.paths.${_HOST_OS}.mk"
.else
.  include "${BMK_MKDIR}/mk.paths.default.mk"
.endif

# ---------------------------------------------------------------------------
# Toolchain selection (REQ-toolchain-triggers-dedicated-mk-file-req)
# ---------------------------------------------------------------------------
.if exists(${BMK_MKDIR}/mk.toolchain.${TOOLCHAIN}.mk)
.  include "${BMK_MKDIR}/mk.toolchain.${TOOLCHAIN}.mk"
.elif exists(${.CURDIR}/../mk/mk.toolchain.${TOOLCHAIN}.mk)
.  include "${.CURDIR}/../mk/mk.toolchain.${TOOLCHAIN}.mk"
.elif exists(mk.toolchain.${TOOLCHAIN}.mk)
# Fallback: found relative to the current search path
.  include "mk.toolchain.${TOOLCHAIN}.mk"
.else
# unknown-toolchain-names-valid-ones-req: say what exists, and translate the
# names people type (found when OpenRider was built with TOOLCHAIN=clang on
# NetBSD: "Could not find mk.toolchain.clang.mk" did not say llvm was the name).
# @impl 0f87-6ad7-d974-4a81
_BMK_TC_HINT =
.  if !empty(TOOLCHAIN:Mclang*) || !empty(TOOLCHAIN:Mlld*)
_BMK_TC_HINT = The clang toolchain is called llvm: use TOOLCHAIN=llvm.
.  elif !empty(TOOLCHAIN:Mgnu*) || !empty(TOOLCHAIN:Mg++) || !empty(TOOLCHAIN:Mgcc*)
_BMK_TC_HINT = The GNU toolchain is called gcc: use TOOLCHAIN=gcc.
.  elif !empty(TOOLCHAIN:Mcl) || !empty(TOOLCHAIN:Mvc*) || !empty(TOOLCHAIN:Mmicrosoft*)
_BMK_TC_HINT = The Microsoft toolchain is called msvc: use TOOLCHAIN=msvc.
.  endif
.  error "TOOLCHAIN=${TOOLCHAIN}: there is no toolchain of that name (no mk.toolchain.${TOOLCHAIN}.mk). Known: llvm (clang and lld), gcc, msvc. ${_BMK_TC_HINT}"
.endif

# ---------------------------------------------------------------------------
# Target key  (REQ-target-key-omit-defaults-req)
# <os>-<arch>[-<toolchain>][-<abi>]
# Defaults omitted: toolchain=llvm, abi = platform default (glibc on linux,
# msvc on win). Computed here, after the toolchain file, because on win the
# ABI is read from the compiler the toolchain file chose. Everything above
# that uses it (BUILD_ROOT, OBJDIR, ...) is a deferred `=`, so it sees this.
# ---------------------------------------------------------------------------
_TARGET_KEY := ${TARGET}-${TARGET_ARCH}
.if ${TOOLCHAIN} != "llvm"
_TARGET_KEY := ${_TARGET_KEY}-${TOOLCHAIN}
.endif
# win-abi-from-compiler-req: win has three runtimes, and the key must say
# which one this build really produces -- the omitted slot means msvc.
# Filled only from an explicit ABI= until 2026-10-15 (Cygwin and mingw
# output both labelled as MSVC's win-amd64), then briefly from a rule
# (toolchain/host/cross) that a CC= override could still fool. Now the
# compiler is asked: -dumpmachine. Cygwin clang says x86_64-pc-windows-
# cygnus, Cygwin gcc x86_64-pc-cygwin, clang for mingw x86_64-w64-windows-
# gnu, mingw gcc x86_64-w64-mingw32. cl.exe has no such option; TOOLCHAIN=msvc
# is msvc. The answer is cached in the environment per CC, so the nested
# makes of one build ask once, not once per parse (forks are slow on Cygwin).
# @impl 7854-6ad0-e1c5-0fcc
.if ${TARGET} == "win"
# (clang-cl, like cl.exe, has no -dumpmachine: _BMK_MSVC_ABI says it)
.  if ${_BMK_MSVC_ABI} == "yes"
_WIN_ABI = msvc
.  else
.    if "${_BMK_WIN_CC_FOR:U}" == "${CC}"
_WIN_CC_MACHINE := ${_BMK_WIN_CC_MACHINE:U}
.    else
_WIN_CC_MACHINE != ${CC} -dumpmachine 2>/dev/null || true
_BMK_WIN_CC_FOR := ${CC}
_BMK_WIN_CC_MACHINE := ${_WIN_CC_MACHINE}
.      export _BMK_WIN_CC_FOR _BMK_WIN_CC_MACHINE
.    endif
.    if !empty(_WIN_CC_MACHINE:M*cygwin*) || !empty(_WIN_CC_MACHINE:M*cygnus*)
_WIN_ABI = cygwin
.    elif !empty(_WIN_CC_MACHINE:M*mingw32*) || !empty(_WIN_CC_MACHINE:M*windows-gnu*)
_WIN_ABI = mingw
.    elif !empty(_WIN_CC_MACHINE:M*windows-msvc*)
_WIN_ABI = msvc
.    elif empty(.MAKEFLAGS:M-V*)
.      error "TARGET=win: cannot tell which Windows runtime ${CC} produces -- '${CC} -dumpmachine' answered '${_WIN_CC_MACHINE}', expected a triple containing cygwin, cygnus, mingw32, windows-gnu or windows-msvc"
.    elif ${_BMK_WIN_MINGW} == "yes"
_WIN_ABI = mingw
.    else
_WIN_ABI = cygwin
.    endif
.  endif
.  if defined(ABI) && !empty(ABI) && ${ABI} != ${_WIN_ABI} && empty(.MAKEFLAGS:M-V*)
.    error "ABI=${ABI} contradicts this build: TOOLCHAIN=${TOOLCHAIN} (CC=${CC}${_WIN_CC_MACHINE:D, which says ${_WIN_CC_MACHINE}}) for TARGET=win-${TARGET_ARCH} on a ${_HOST_OS_LABEL} host produces ${_WIN_ABI} output -- drop ABI= (it is derived), or change TOOLCHAIN=/CC= to get ${ABI} output (on a Cygwin host, ABI=mingw selects mingw-w64 with TOOLCHAIN=gcc or llvm)"
.  endif
# Into a variable of our own: a command-line ABI= would override any
# makefile assignment to ABI itself.
_KEY_ABI := ${_WIN_ABI}
.else
_KEY_ABI := ${ABI:U}
# abi-valid-for-target-req: an ABI the target OS does not have is an error,
# not a key suffix -- ABI=mingw with TARGET=linux silently gave the key
# linux-amd64-mingw (2026-10-26). Linux: glibc or musl; macOS and the BSDs
# have one ABI and take none. In a -V query: a warning, and it is ignored.
# @impl 7854-6adf-d52d-366a
.  if ${TARGET} == "linux"
_ABI_VALID = glibc musl
.  else
_ABI_VALID =
.  endif
# (TARGET=all names no target: `clean TARGET=all` only wipes every output)
.  if !empty(_KEY_ABI) && empty(_ABI_VALID:M${_KEY_ABI}) && ${TARGET} != "all"
.    if empty(.MAKEFLAGS:M-V*)
.      if empty(_ABI_VALID)
.        error "ABI=${_KEY_ABI} does not exist for TARGET=${TARGET}: ${TARGET} has a single ABI and takes no ABI= (mingw, cygwin and msvc are Windows ABIs)"
.      else
.        error "ABI=${_KEY_ABI} does not exist for TARGET=${TARGET}: its ABIs are ${_ABI_VALID} (mingw, cygwin and msvc are Windows ABIs)"
.      endif
.    else
.      warning "ABI=${_KEY_ABI} does not exist for TARGET=${TARGET}; ignored"
_KEY_ABI :=
.    endif
.  endif
.endif
# @impl 0f87-6a98-772e-6156
.if !empty(_KEY_ABI)
.  if ${TARGET} == "linux" && ${_KEY_ABI} != "glibc"
_TARGET_KEY := ${_TARGET_KEY}-${_KEY_ABI}
.  elif ${TARGET} == "win" && ${_KEY_ABI} != "msvc"
_TARGET_KEY := ${_TARGET_KEY}-${_KEY_ABI}
.  endif
.endif
OS_ARCH := ${_TARGET_KEY}

# native-curdir-req: the module's directory as a program built for the target
# can open it, for a path compiled into it: -DDATA='"${NATIVE_CURDIR}/data"'.
# A native Windows program cannot open /cygdrive/c/... (OpenRider, 2026-11-02).
# Forward slashes: C:/... needs no escaping in a C string. Set before the role
# file is included, the reference stays until here (bmake's := keeps a
# reference to an undefined variable).
# @impl 7854-6ae8-7e86-7959
NATIVE_CURDIR := ${.CURDIR}
.if (${_BMK_MSVC_ABI} == "yes" || ${_BMK_WIN_MINGW:Uno} == "yes") && !empty(.MAKE.OS:U:tl:Mcygwin*)
NATIVE_CURDIR != cygpath -m ${.CURDIR:Q}
.endif

# pkg-config-matches-output-abi-req: the pkg-config IMPORT=pkg: and REQUIRES=
# ask must describe the libraries of the output being built. On a Cygwin
# host, plain pkg-config describes Cygwin's libraries -- with ABI=mingw it
# resolved libcurl to Cygwin's libcurl.pc (2026-10-15). mingw-w64 output
# uses <triple>-pkg-config (Cygwin's pkg-config package ships
# x86_64-w64-mingw32-pkg-config, reading sys-root/mingw/lib/pkgconfig), or
# plain pkg-config limited to BMK_MINGW_SYSROOT's lib/pkgconfig; PKG_CONFIG=
# overrides both. Empty _BMK_PKG_CONFIG means "none usable" -- consumers
# fail naming it rather than fall back to the host's .pc files.
# Any other cross build (another OS, or another architecture of the same
# OS: linux-amd64 from an arm64 Linux host read the host's aarch64 .pc
# files when only the OS was compared) uses pkg-config limited to the .pc
# directories of the target's own packages in BMK_<OS>_SYSROOT -- found
# cross-building OpenRider (GLFW, libcurl, libtiff, OpenGL): Debian and
# Ubuntu under usr/lib/<multiarch>/pkgconfig, FreeBSD's packages under
# usr/local/libdata/pkgconfig (the base system's under usr/libdata),
# NetBSD's pkgsrc under usr/pkg/lib/pkgconfig and its X11 (OpenGL) under
# usr/X11R7/lib/pkgconfig; usr/lib/pkgconfig and usr/share/pkgconfig (musl
# distributions, architecture-independent files) everywhere. pkg-config
# prefixes the -I and -L it prints with PKG_CONFIG_SYSROOT_DIR.
# @impl 7854-6ad1-10ad-4843
# @impl 0f87-6adc-d727-1a3b
_BMK_PKG_CONFIG_ENV =
.if defined(PKG_CONFIG) && !empty(PKG_CONFIG)
_BMK_PKG_CONFIG = ${PKG_CONFIG}
.elif ${_BMK_WIN_MINGW} == "yes"
.  if !empty(BMK_MINGW_SYSROOT)
_BMK_PKG_CONFIG = pkg-config
_BMK_PKG_CONFIG_ENV = PKG_CONFIG_LIBDIR=${BMK_MINGW_SYSROOT}/lib/pkgconfig
.  else
_BMK_PKG_CONFIG != command -v ${_MINGW_TRIPLE}-pkg-config 2>/dev/null || true
.  endif
# MSVC-runtime output: no package manager provides .pc files for it, and the
# ones pkg-config finds by default are Cygwin's -- IMPORT=pkg:curl resolved to
# them and only failed at the link (OpenRider, 2026-11-02). An empty
# PKG_CONFIG_LIBDIR removes the default directories; PKG_CONFIG_PATH, a library
# really built for MSVC, still answers.
# @impl 7854-6ae8-7be5-7dc2
.elif ${_BMK_MSVC_ABI} == "yes"
_BMK_PKG_CONFIG = pkg-config
_BMK_PKG_CONFIG_ENV = PKG_CONFIG_LIBDIR=
.elif ${BMK_IS_NATIVE_BUILD} == "no"
_BMK_PKG_CONFIG = pkg-config
_BMK_PKG_CONFIG_SYSROOT = ${BMK_${TARGET:tu}_SYSROOT:U}
.  if ${TARGET} == "linux"
# Debian's multiarch names (dpkg-architecture's DEB_HOST_MULTIARCH) for
# Bmake It's architecture names; another arch is taken as <arch>-linux-gnu.
_BMK_MULTIARCH.amd64   = x86_64-linux-gnu
_BMK_MULTIARCH.arm64   = aarch64-linux-gnu
_BMK_MULTIARCH.i386    = i386-linux-gnu
_BMK_MULTIARCH.arm     = arm-linux-gnueabihf
_BMK_MULTIARCH.armv7   = arm-linux-gnueabihf
_BMK_MULTIARCH.armhf   = arm-linux-gnueabihf
_BMK_MULTIARCH.riscv64 = riscv64-linux-gnu
_BMK_MULTIARCH.ppc64le = powerpc64le-linux-gnu
_BMK_MULTIARCH.s390x   = s390x-linux-gnu
_BMK_PKG_CONFIG_DIRS = usr/lib/${_BMK_MULTIARCH.${TARGET_ARCH}:U${TARGET_ARCH}-linux-gnu}/pkgconfig usr/lib/pkgconfig usr/share/pkgconfig
.  elif ${TARGET} == "freebsd"
_BMK_PKG_CONFIG_DIRS = usr/local/libdata/pkgconfig usr/libdata/pkgconfig usr/local/share/pkgconfig usr/lib/pkgconfig usr/share/pkgconfig
.  elif ${TARGET} == "netbsd"
_BMK_PKG_CONFIG_DIRS = usr/pkg/lib/pkgconfig usr/X11R7/lib/pkgconfig usr/pkg/share/pkgconfig usr/lib/pkgconfig usr/share/pkgconfig
.  else
_BMK_PKG_CONFIG_DIRS = usr/lib/pkgconfig usr/share/pkgconfig
.  endif
_BMK_PKG_CONFIG_ENV = PKG_CONFIG_SYSROOT_DIR=${_BMK_PKG_CONFIG_SYSROOT} PKG_CONFIG_LIBDIR=${_BMK_PKG_CONFIG_DIRS:S|^|${_BMK_PKG_CONFIG_SYSROOT}/|:ts:} PKG_CONFIG_PATH=
.else
_BMK_PKG_CONFIG = pkg-config
.endif
_BMK_PKG_CONFIG_MISSING = no pkg-config for ${_MINGW_TRIPLE} output: ${_MINGW_TRIPLE}-pkg-config is not on PATH (Cygwin: package pkg-config), and neither BMK_MINGW_SYSROOT= nor PKG_CONFIG= is set -- the build host's own pkg-config would describe its libraries, not mingw-w64 ones

# ---------------------------------------------------------------------------
# Common flags reuse (REQ-flags-reuse-bsd-native-vars-req-v2)
# ---------------------------------------------------------------------------
# @impl 0f87-6a98-5ff4-5d24
CFLAGS   += ${DEBUG_FLAGS}
CXXFLAGS += ${DEBUG_FLAGS}

# ---------------------------------------------------------------------------
# WARN= (warn-macro-req): -Wall -Wextra is the default compile-warning
# baseline (there was none before this -- confirmed by grep, not assumed;
# see no-default-warning-baseline). WARN=none suppresses it for a module
# compiling vendored third-party source via -w, a genuine master switch
# that fully suppresses warnings regardless of whether it's added before
# or after -Wall -Wextra on the command line (verified: `-Wall -Wextra
# -w` and `-w -Wall -Wextra` both suppress a real, deliberately-triggered
# warning) -- so ordering here doesn't matter. A sibling module with no
# WARN= override keeps reporting its own warnings normally.
# @impl 0f87-6ab6-02b1-4336
# ---------------------------------------------------------------------------
WARN ?=
CFLAGS   += -Wall -Wextra
CXXFLAGS += -Wall -Wextra
.if ${WARN} == "none"
CFLAGS   += -w
CXXFLAGS += -w
.endif

# ---------------------------------------------------------------------------
# C++ source extensions (cxx-link-driver-selection-req) -- the single shared
# list mk.prog.mk/mk.lib.mk use both to dispatch a source file to ${CXX} at
# compile time and to decide whether a module's final link needs ${CXX}
# instead of ${CC} (mk.common.mk's own _CCLINK, computed per-role after SRCS
# is known). Deliberately NOT sys.mk's own CXX_SUFFIXES (.C .cc .cpp .cxx,
# free on every bmake invocation with zero .include) -- reusing it would
# silently widen SRCS auto-discovery to a fourth extension (.C) neither
# mk.prog.mk's nor mk.lib.mk's `find src ...` looks for today.
# @impl 0f87-6ab5-7f76-0dcf
# ---------------------------------------------------------------------------
_CXX_EXTS = cc cpp cxx

# ---------------------------------------------------------------------------
# Header dependency tracking (header-dependency-tracking-req): -MMD -MP
# alongside -MF <obj>.d, per source, added by each compile recipe in
# mk.prog.mk/mk.lib.mk (the -MF path is per-source, so it can't live here).
# Every toolchain: under TOOLCHAIN=msvc, msvc-cc-wrapper.sh writes the same
# file from cl.exe's /showIncludes (it was left out there until 2026-10-27,
# msvc-header-dependency-tracking-deferred). ${_OBJDIR} already lives under
# ${BUILD_ROOT}, which clean: already removes entirely -- no separate
# cleanup needed for the .d files.
# @impl 0f87-6ab5-8442-b2dc
# ---------------------------------------------------------------------------
_DEP_CFLAGS = -MMD -MP

# ---------------------------------------------------------------------------
# Inputs-hash rebuild (inputs-hash-rebuild-req): bmake's staleness model is
# purely file-timestamp based -- it has no notion that a .o was compiled
# with different flags than requested this time. `bmake` then `bmake
# SANITIZE=address` leaves every already-built .o untouched (no source
# changed), so the final binary silently links stale, non-instrumented
# objects -- SANITIZE=address requested and never actually applied, with
# no error. INPUTS_HASH_EXTRA= (empty by default) lets any future
# mechanism needing the same "rebuild when this input changes" guarantee
# (e.g. IMPORT= resolution) append its own value instead of inventing a
# second stamp-file mechanism.
#
# _INPUTS_HASH_FILE is a real file every compiled .o depends on
# (mk.prog.mk/mk.lib.mk add it as an extra prerequisite); _check_inputs_
# hash: is .PHONY (always runs, a phony target is never "up to date" by
# file existence) and rewrites the file ONLY when the fingerprint
# actually changed -- an unconditional rewrite every build would bump the
# file's mtime every time and defeat incremental compilation entirely.
# cksum (POSIX, present identically on every phase-1 target) rather than
# md5/md5sum, whose binary NAME differs across macOS/Linux/BSD.
# @impl 0f87-6ab5-867f-373b
# ---------------------------------------------------------------------------
INPUTS_HASH_EXTRA ?=
# Relative to the module directory (module-rules-relative-targets-req).
# @impl 0f87-6af0-8ab0-6f2f
_INPUTS_HASH_FILE = ${BUILD_ROOT}/.inputs-hash

# msvc-cc-shell-quoting-req: the hashed string is handed to the shell with
# :Q, never pasted inside "...": under TOOLCHAIN=msvc, CC carries
# INCLUDE="F:\Program Files\...;..." -- its own quotes ended the outer
# string and the ;s split the line into commands ("F:Program: command not
# found", 2026-10-26). Same characters as before, so the same hash.
# @impl 7854-6adf-d52c-bc05
# (BMK_MSVC_BIN: the MSVC toolset's own directory, which TOOLCHAIN=msvc
# hands its wrappers outside CC -- another toolset version rebuilds too)
_INPUTS_HASH_STR = CC=${CC} CXX=${CXX} CFLAGS=${CFLAGS} CXXFLAGS=${CXXFLAGS} LDFLAGS=${LDFLAGS} SANITIZE=${SANITIZE} TOOLCHAIN=${TOOLCHAIN} MSVC=${BMK_MSVC_BIN:U} EXTRA=${INPUTS_HASH_EXTRA}
.PHONY: _check_inputs_hash
_check_inputs_hash:
	@mkdir -p ${.CURDIR:Q}/${BUILD_ROOT}
	@_new=$$(printf '%s' ${_INPUTS_HASH_STR:Q} | cksum); \
	if [ ! -f ${_INPUTS_HASH_FILE} ] || [ "$$(cat ${_INPUTS_HASH_FILE} 2>/dev/null)" != "$$_new" ]; then \
		echo "$$_new" > ${_INPUTS_HASH_FILE}; \
	fi

# ---------------------------------------------------------------------------
# IMPORT= support (import-resolution-ladder-req): extra pkg-config search
# directories per host, mirroring _TOOL_PREFIXES's own per-OS extension
# point in mk.paths.<os>.mk. Empty by default -- no real per-OS entry is
# populated here (a concrete need, e.g. lasviewer's own PROJ-via-GDAL
# case, is project-specific to that acceptance target, not a generic
# Bmake It default, and couldn't be verified from this host anyway).
# ---------------------------------------------------------------------------
_PKG_CONFIG_EXTRA_DIRS ?=

# ---------------------------------------------------------------------------
# REPORT= uniform report/dashboard trigger (report-flag-uniform-trigger,
# build-workspace-aggregation-req, test-workspace-aggregation-req)
# One flag for build, test, and sanitizing-test runs alike -- not a
# separate target name per action. Purely about the dashboard: REPORT=yes
# additionally generates the workspace-level dashboard (build-report/ or
# test-report/) from the logs/results any run -- reported or not --
# already leaves behind; REPORT unset just skips that step. See
# FAIL_FAST= below for whether a failure stops the run.
# ---------------------------------------------------------------------------
REPORT ?= no

# ---------------------------------------------------------------------------
# FAIL_FAST= whether one module's failure stops a workspace/framework
# `all`/`test` run. Default (unset/no): a build or test failure in one
# module does NOT prevent every other module from still being built/
# tested -- the failure is recorded (build.failed marker; test's own
# non-zero exit) and the run continues, matching how `test` already
# behaved before REPORT= existed. FAIL_FAST=yes opts into the traditional
# stop-immediately-on-first-failure behavior instead, for a quick dev
# loop where seeing every other module's result isn't useful. Orthogonal
# to REPORT=: whether the run continues past a failure and whether a
# dashboard gets built from what happened are two independent questions.
# A bare single-module `bmake all`/`test` (not via workspace/framework
# recursion) is unaffected either way -- there's nothing else to continue
# past.
# ---------------------------------------------------------------------------
FAIL_FAST ?= no

# ---------------------------------------------------------------------------
# RUN_ID= identifies one run's logs/reports so re-running the same
# arch-toolchain target doesn't silently overwrite the previous run's
# build.log/test-results.xml/dashboards (run-history-not-overwritten-req).
# Default: timestamp + PID (collision-safe across near-simultaneous runs
# without needing a GNU-only `date` extension like %N, which macOS/BSD
# date doesn't have). Overridable so an external CI can pass its own
# build number or commit SHA instead -- Bmake It itself stays VCS-blind
# (ci-integration-scope-boundary). Computed once and forwarded through
# the same recursive calls as SANITIZE=/REPORT=/FAIL_FAST=, so every
# module/framework touched by one run shares the same RUN_ID.
# @impl 0f87-6aaa-72d2-8ffc
# ---------------------------------------------------------------------------
.if !defined(RUN_ID) || empty(RUN_ID)
RUN_ID != date +%Y%m%d-%H%M%S-$$$$ 2>/dev/null
.  export RUN_ID
.endif

# ---------------------------------------------------------------------------
# SANITIZE= sanitizer instrumentation (sanitizer-support-req)
# A plain compile/link-flag concern, not test-specific -- CFLAGS/CXXFLAGS/
# LDFLAGS are shared by every role that .includes this file, so this
# composes with `run` and `test` automatically. gcc/clang take a single
# -fsanitize=a,b flag directly; MSVC only supports AddressSanitizer,
# translated by msvc-cc-wrapper.sh (which forwards the gcc-style spelling
# to cl.exe as /fsanitize=address). mingw/Cygwin gcc support is real but
# patchy per-sanitizer -- not blocked here, just not guaranteed.
# ---------------------------------------------------------------------------
SANITIZE ?=
# @impl 0f87-6aaa-4155-c8fd
.if !empty(SANITIZE)
_SANITIZE_WORDS = ${SANITIZE:S/,/ /g}

# address/thread/memory instrument the runtime in mutually incompatible
# ways -- at most one of the three. undefined and leak compose with any
# of them (leak is folded into address by default on Linux/macOS, but a
# bare SANITIZE=leak is also valid standalone).
.  if !empty(_SANITIZE_WORDS:Maddress) && !empty(_SANITIZE_WORDS:Mthread)
.    error "SANITIZE=${SANITIZE}: address and thread sanitizers are mutually exclusive"
.  endif
.  if !empty(_SANITIZE_WORDS:Maddress) && !empty(_SANITIZE_WORDS:Mmemory)
.    error "SANITIZE=${SANITIZE}: address and memory sanitizers are mutually exclusive"
.  endif
.  if !empty(_SANITIZE_WORDS:Mthread) && !empty(_SANITIZE_WORDS:Mmemory)
.    error "SANITIZE=${SANITIZE}: thread and memory sanitizers are mutually exclusive"
.  endif

.  if ${_BMK_MSVC_ABI} == "yes"
.    for _s in ${_SANITIZE_WORDS}
.      if ${_s} != "address"
.        error "SANITIZE=${_s}: MSVC only supports AddressSanitizer (SANITIZE=address) -- see docs/spec/40-cli-reference.md for toolchain limits"
.      endif
.    endfor
.  endif

CFLAGS   += -fsanitize=${SANITIZE}
CXXFLAGS += -fsanitize=${SANITIZE}
LDFLAGS  += -fsanitize=${SANITIZE}
.  if ${_BMK_MSVC_ABI} != "yes"
# Preserve frame pointers for readable sanitizer stack traces -- standard
# companion flag, no-op cost-wise compared to what instrumentation already
# costs. Not applicable to the MSVC line (cl.exe has no equivalent switch
# the wrapper would need to translate).
CFLAGS   += -fno-omit-frame-pointer
CXXFLAGS += -fno-omit-frame-pointer
.  endif

# UndefinedBehaviorSanitizer's default is to log a diagnostic and KEEP
# RUNNING, not abort -- found empirically: a deliberate signed-integer-
# overflow test case still reported "passed" under SANITIZE=undefined,
# the diagnostic sitting unnoticed in stderr. That defeats the entire
# point of a sanitizer-catch test (or `run`/`test` failing loudly on a
# real bug), so make every undefined-behavior check fatal on first hit,
# matching how AddressSanitizer already aborts by default. Not an MSVC
# concern -- MSVC's /fsanitize=address has no UBSan-equivalent switch.
.  if !empty(_SANITIZE_WORDS:Mundefined) && ${_BMK_MSVC_ABI} != "yes"
CFLAGS   += -fno-sanitize-recover=undefined
CXXFLAGS += -fno-sanitize-recover=undefined
.  endif
.endif

# Suppress man pages by default (project is userland tools/libs)
MAN =

# Every role file defines `all:` as its conceptual default target, but
# common.mk is .include'd before any role-specific target is parsed -- and
# bmake's default goal is simply the first target encountered unless told
# otherwise. Without this, the run: target below (also defined here) would
# silently become the default goal for a bare `bmake` invocation.
# ---------------------------------------------------------------------------
# A sub-build, under -j (parallel-build-equals-serial-req): without the job
# token pool it would inherit. One failed job poisons that pool, and every
# later make sharing it stops at once, silently -- a module that compiles
# failed because another one had not. Levels run their sub-builds one at a
# time, so a pool of its own (-j stays in MAKEFLAGS) keeps the limit of N.
# @impl 0f87-6b30-ce7d-ded7
# ---------------------------------------------------------------------------
_BMK_SUBMAKE = MAKEFLAGS=$$(printf '%s\n' "$$MAKEFLAGS" | sed 's/ -J [-0-9]*,[-0-9]*//g') ${MAKE}

.MAIN: all

# ---------------------------------------------------------------------------
# bundle: install, then carry into the installed tree every third-party library
# its programs load, so it runs on a machine without them
# (bundle-target-adds-third-party-runtime-req; scripts/bundle-runtime.sh). It
# changes every program and library under DESTDIR+PREFIX, hence DESTDIR, a
# staging directory, is required. The libraries are looked for in the build's
# own lib/ and bin/: here, in the workspace above and in each PARENT_WS.
# A tree using Qt also gets Qt's plugins; on macOS it becomes an application,
# APP_NAME.app (APP_PROGRAM, APP_ID, APP_VERSION, APP_ICON describe it).
# @impl 0f87-6b30-fe63-1b5e
# ---------------------------------------------------------------------------
.if make(bundle)
.MAKEFLAGS: _BMK_BUNDLE=yes
.endif
.if ${TARGET} == "macos" || ${TARGET} == "win" || ${TARGET} == "linux"
_BUNDLE_PLATFORM = ${TARGET}
.else
_BUNDLE_PLATFORM = bsd
.endif

bundle: _bundle_check .WAIT install .WAIT _bundle_runtime

# refused before anything is installed
_bundle_check:
	@case x${DESTDIR:Q} in \
		x/*[!/]*) ;; \
		*) echo "error: bmake bundle needs DESTDIR=<absolute staging directory>: it changes every program and library under DESTDIR+PREFIX" >&2; exit 1 ;; \
	esac
.if ${_BUNDLE_PLATFORM} == "macos"
	@[ "$$(uname -s)" = Darwin ] || { echo "error: bmake bundle makes a macOS bundle on macOS only (install_name_tool, codesign)" >&2; exit 1; }
.elif ${_BUNDLE_PLATFORM} != "win" && ${BMK_IS_NATIVE_BUILD} != "yes"
	@echo "error: bmake bundle cannot bundle ${OS_ARCH} from this machine: it asks the system's own loader (ldd) what a program loads -- run it on a ${TARGET} ${TARGET_ARCH} machine" >&2; exit 1
.endif

_bundle_runtime:
	@_d=${.CURDIR:Q}; _ws=""; \
	while :; do \
		if [ -f "$$_d/makefile" ] && grep -q 'mk\.workspace\.mk' "$$_d/makefile" 2>/dev/null; then _ws=$$_d; break; fi; \
		_up=$$(dirname "$$_d"); [ "$$_up" = "$$_d" ] && break; _d=$$_up; \
	done; \
	. ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; \
	set -- ${.CURDIR:Q}/${LIBDIR_LOCAL} ${.CURDIR:Q}/${BINDIR_LOCAL}; \
	if [ -n "$$_ws" ]; then \
		set -- "$$@" "$$_ws/${LIBDIR_LOCAL}" "$$_ws/${BINDIR_LOCAL}"; \
		for _pw in $$(${MAKE} -C "$$_ws" -V '$${_PARENT_WS_E}' TARGET=${TARGET} TARGET_ARCH=${TARGET_ARCH} TOOLCHAIN=${TOOLCHAIN} ${ABI:DABI=${ABI}}); do \
			_p=$$(bmk_dec "$$_pw"); set -- "$$@" "$$_p/${LIBDIR_LOCAL}" "$$_p/${BINDIR_LOCAL}"; \
		done; \
	fi; \
	for _m in ${_RUN_MINGW_BIN}; do set -- "$$@" "$$_m"; done; \
	_icon=${APP_ICON:U:Q}; case $$_icon in ""|/*) ;; *) _icon=${.CURDIR:Q}/$$_icon ;; esac; \
	BUNDLE_LIBS=${BUNDLE_LIBS:U:Q} BUNDLE_SYSTEM_LIBS=${BUNDLE_SYSTEM_LIBS:U:Q} \
	BMK_MSVC_BIN=${BMK_MSVC_BIN:U:Q} BMK_BUNDLE_RECORD=${.CURDIR:Q}/${BUILD_ROOT}/.bundle-carried \
	APP_NAME=${APP_NAME:U:Q} APP_PROGRAM=${APP_PROGRAM:U:Q} APP_ID=${APP_ID:U:Q} APP_VERSION=${APP_VERSION:U:Q} APP_ICON="$$_icon" \
	BMK_QT_PREFIX=${QT_PREFIX:U:Q} BMK_QT_PLUGINS=${QT_PLUGINS_DIR:U:Q} BMK_MACDEPLOYQT=${BMK_MACDEPLOYQT:U:Q} \
		sh ${BMK_MKDIR:Q}/../scripts/bundle-runtime.sh ${_BUNDLE_PLATFORM} ${_INST_DEST:Q} "$$@"

.PHONY: bundle _bundle_check _bundle_runtime

# ---------------------------------------------------------------------------
# run: convenience target (REQ-run-target-req / REQ-run-target-any-workspace-dir-req)
# Defined here (not in mk.workspace.mk) so it is reachable from a bmake
# invoked in ANY role's directory -- framework, module, or workspace itself --
# per the correction that `run` is conceptually workspace-level but should
# work from anywhere inside the workspace tree. The recipe walks up from
# .CURDIR looking for the nearest ancestor makefile that pulls in
# mk.workspace.mk, then re-execs `make run` there so PROGRAM=/ARGS= are
# resolved against the workspace's own BINDIR_LOCAL/LIBDIR_LOCAL (where
# copy-up already aggregated every framework's outputs).
# ---------------------------------------------------------------------------
.if ${TARGET} == "macos"
_RUN_LDPATH_VAR = DYLD_LIBRARY_PATH
.elif ${TARGET} == "win"
_RUN_LDPATH_VAR = PATH
.else
_RUN_LDPATH_VAR = LD_LIBRARY_PATH
.endif

# run-build-environment-req (run-any-program-in-build-env-dec): `run` executes
# PROGRAM through the build environment, so a built program, `sh` (an
# interactive subshell with that environment), `env` or any other command
# works -- no separate shell/env target. PROGRAM is resolved through PATH:
# the workspace bin, then each PARENT_WS bin, then the caller's PATH, so a
# project binary shadows a system one of the same name. The library search
# variable gets the lib chain; BMK_BINDIR/BMK_LIBDIR/BMK_SHAREDIR are the
# colon-separated bin/lib/share chains and BMK_TARGET the target key.
# stdin/stdout/exit status pass through (exec). run does not build.
# The library value travels in BMK_LIBVAL, not in the variable itself:
# macOS strips DYLD_* from any process launched through a SIP-protected
# binary (/bin/sh), so the real variable is set only by the final `exec env`
# in scripts/run-exec.sh.
# mingw-run-path-includes-runtime-req: a mingw-w64 program also needs the
# mingw runtime's DLLs -- libstdc++-6.dll, libgcc_s_seh-1.dll,
# libwinpthread-1.dll, and mingw packages' own (libcurl-4.dll, ...) --
# which live in the mingw sysroot's bin/, not in the workspace; without it
# on PATH OpenRider's run failed loading libstdc++-6.dll (2026-10-15).
# BMK_MINGW_SYSROOT/bin when given, else the installed mingw-w64 gcc's
# <sysroot>/mingw/bin (Cygwin, Fedora) and /usr/<triple>/bin, whichever
# exist. Computed only for `run` and `test`, so ordinary builds pay no
# subprocess. Placed after the workspace's own lib and bin chains (lib, bin,
# then this, then the caller's PATH): a project DLL or program of the same
# name wins. `test` uses it too (mk.crosstest.mk): OpenRider's tests could not
# find the curl and tiff DLLs without a hook of its own (2026-11-02).
# @impl 7854-6ad1-437f-70a7
# @impl 7854-6ae8-7be4-0b3e
_RUN_MINGW_BIN =
.if (make(run) || make(test) || make(bundle)) && ${_BMK_WIN_MINGW} == "yes"
.  if !empty(BMK_MINGW_SYSROOT)
_RUN_MINGW_CAND = ${BMK_MINGW_SYSROOT}/bin
.  else
_RUN_MINGW_SYSROOT != ${_MINGW_TRIPLE}-gcc -print-sysroot 2>/dev/null || true
_RUN_MINGW_CAND = ${_RUN_MINGW_SYSROOT:D${_RUN_MINGW_SYSROOT}/mingw/bin} /usr/${_MINGW_TRIPLE}/bin
.  endif
.  for _b in ${_RUN_MINGW_CAND}
.    if exists(${_b})
_RUN_MINGW_BIN += ${_b}
.    endif
.  endfor
.endif
.if !empty(_RUN_MINGW_BIN)
_RUN_MINGW_PATH = :${_RUN_MINGW_BIN:ts:}
.else
_RUN_MINGW_PATH =
.endif
.if ${_RUN_LDPATH_VAR} == "PATH"
_RUN_LIBSET = PATH="$$_libs:$$PATH"; BMK_LIBVAL=
.else
_RUN_LIBSET = eval "_old=\$$${_RUN_LDPATH_VAR}"; BMK_LIBVAL="$$_libs$${_old:+:$$_old}"
.endif

# run-shell-keeps-environment-req: scripts/run-exec.sh is the last step -- an
# ordinary program is simply exec'd with the inherited environment; an
# interactive shell also gets a shim so its own startup files cannot
# override the entries above.
# @impl 0f87-6ac1-4ffc-37ef
# @impl 0f87-6a98-7946-1d85
# run-keeps-caller-directory-req: the program starts in the directory run
# was typed in (BMK_RUN_CWD across the re-exec), not the workspace root: a
# `run PROGRAM=sh` from a framework opened in the root, whose build/<key>/bin
# lacked the program the user had just seen in the framework's -- it looked
# deleted (2026-10-29). Relative ARGS= resolve there too.
# run-not-found-is-explained-req: scripts/run-not-found.sh says whether the
# program was built somewhere in the workspace and why it is not in its bin.
# @impl 7854-6ae3-2cb7-83bb
# @impl 7854-6ae3-2cb6-9d43
# run builds nothing, and in jobs mode the program's output would go through
# bmake's pipe, with "--- run ---" lines in it and no terminal: -B even under -j
# (parallel-build-equals-serial-req).
# @impl 0f87-6b30-ce7d-ded7
.if make(run)
.MAKEFLAGS: -B
.endif
run:
.if !defined(PROGRAM) || empty(PROGRAM)
	@echo "usage: make run PROGRAM=<name> [ARGS=<args>]" >&2; exit 1
.endif
	@_d=${.CURDIR:Q}; \
	while [ ! -f "$$_d/makefile" ] || ! grep -q 'mk\.workspace\.mk' "$$_d/makefile" 2>/dev/null; do \
		_parent=$$(dirname "$$_d"); \
		if [ "$$_parent" = "$$_d" ]; then \
			echo "error: could not locate a workspace root above ${.CURDIR}" >&2; exit 1; \
		fi; \
		_d=$$_parent; \
	done; \
	if [ "$$_d" != "${.CURDIR}" ]; then \
		exec ${MAKE} -C "$$_d" run PROGRAM=${PROGRAM} ARGS="${ARGS}" \
			TARGET=${TARGET} TARGET_ARCH=${TARGET_ARCH} TOOLCHAIN=${TOOLCHAIN} \
			${ABI:DABI=${ABI}} BMK_MKDIR=${BMK_MKDIR:Q} BMK_RUN_CWD="${.CURDIR}"; \
	fi; \
	_bins="$$_d/${BINDIR_LOCAL}"; _libs="$$_d/${LIBDIR_LOCAL}"; _shares="$$_d/${SHAREDIR_LOCAL}"; \
	. ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; \
	for _pw in ${_PARENT_WS_E}; do \
		_p=$$(bmk_dec "$$_pw"); \
		_bins="$$_bins:$$_p/${BINDIR_LOCAL}"; _libs="$$_libs:$$_p/${LIBDIR_LOCAL}"; _shares="$$_shares:$$_p/${SHAREDIR_LOCAL}"; \
	done; \
	PATH="$$_bins${_RUN_MINGW_PATH}$${PATH:+:$$PATH}"; \
	if ! command -v "${PROGRAM}" >/dev/null 2>&1; then \
		exec sh ${BMK_MKDIR:Q}/../scripts/run-not-found.sh "$$_d" "$$_bins" "${PROGRAM}" "${BUILD_ROOT}"; \
	fi; \
	${_RUN_LIBSET}; \
	export PATH BMK_BINDIR="$$_bins" BMK_LIBDIR="$$_libs" BMK_SHAREDIR="$$_shares" BMK_TARGET="${OS_ARCH}" BMK_LIBVAR="${_RUN_LDPATH_VAR}" BMK_LIBVAL; \
	_rx=$$(cd -P ${BMK_MKDIR:Q}/../scripts && pwd)/run-exec.sh; \
	cd "${BMK_RUN_CWD:U${.CURDIR}}"; \
	exec sh "$$_rx" "$$_d/${BUILD_ROOT}/.run-shell" ${PROGRAM} ${ARGS}

.PHONY: run

# ---------------------------------------------------------------------------
# CXXSTD= C++ language standard (cxxstd-macro-req). -std=<value> for
# gcc/clang; msvc-cc-wrapper.sh translates the same spelling to
# /std:<value> for cl.exe (cl.exe's own /std: flag already uses the
# identical "c++17"/"c++20" spelling, no translation table needed).
# @impl 0f87-6ab6-00e8-b2f8
# ---------------------------------------------------------------------------
CXXSTD ?= c++17
CXXFLAGS += -std=${CXXSTD}

# ---------------------------------------------------------------------------
# OPENMP= (openmp-macro-req). Real -fopenmp acceptance is PROBED, not
# assumed, for gcc/clang -- a compile-only check (no #include, no
# pragma; just confirms the flag itself is accepted) against a trivial
# empty main. Skipped for TOOLCHAIN=msvc: cl.exe's own /openmp support
# (added via msvc-cc-wrapper.sh translating -fopenmp) has been stable
# for a very long time, and couldn't be probed from this host either
# way (no Cygwin+MSVC available to test against).
#
# MacPorts' own libomp path is added explicitly WHEN IT EXISTS ON DISK
# -- belt-and-suspenders, empirically found unnecessary on this exact
# MacPorts LLVM 22 install (confirmed via `clang -fopenmp -### ...`:
# the driver itself already injects -I/opt/local/include/libomp and
# -L/opt/local/lib/libomp -lomp for -fopenmp, MacPorts' own LLVM package
# configuration, not generic clang behavior) but not guaranteed for
# every MacPorts LLVM version, and Apple's own Xcode clang has no such
# wiring at all. Homebrew's/pkgsrc's own libomp layouts were not
# checked (not installed on this host) -- OPENMP=yes there may need an
# explicit mk/ hook adding -I/-L until a real Homebrew/pkgsrc host can
# confirm whether the same belt-and-suspenders treatment is needed.
# @impl 0f87-6ab6-00e8-b2f8
# ---------------------------------------------------------------------------
OPENMP ?= no
# static-lib-openmp-linkdeps-req: exactly what this block adds to LDFLAGS,
# kept apart so mk.lib.mk can record it in lib<LIB>.linkdeps -- a static
# library carries no dependency info of its own, so a consumer linking it
# through LIBS= needs the OpenMP runtime named for it.
_OPENMP_LDFLAGS =
.if ${OPENMP} == "yes"
.  if ${_BMK_MSVC_ABI} == "yes"
_OPENMP_SUPPORTED = yes
.  else
_OPENMP_PROBE != printf 'int main(void){return 0;}' | ${CC} -fopenmp -x c - -c -o /dev/null 2>/dev/null && echo yes || echo no
_OPENMP_SUPPORTED = ${_OPENMP_PROBE}
.  endif
.  if ${_OPENMP_SUPPORTED} != "yes"
.    error "OPENMP=yes requested but ${CC} does not accept -fopenmp -- install an OpenMP-capable compiler (MacPorts/Homebrew llvm or gcc both bundle libomp/libgomp; Apple's own Xcode clang does not) or unset OPENMP="
.  endif
CFLAGS   += -fopenmp
CXXFLAGS += -fopenmp
LDFLAGS  += -fopenmp
_OPENMP_LDFLAGS = -fopenmp
.  if exists(/opt/local/include/libomp) && exists(/opt/local/lib/libomp)
CFLAGS   += -I/opt/local/include/libomp
CXXFLAGS += -I/opt/local/include/libomp
LDFLAGS  += -L/opt/local/lib/libomp
_OPENMP_LDFLAGS += -L/opt/local/lib/libomp
.  endif
.endif

# REQUIRES= checking lives in mk.requires.mk (included by mk.prog.mk/
# mk.lib.mk after the "pre" hook phase) -- see requires-header-prefix-probe-req.

# What this file has resolved, for mk.resolved.mk to compare with later
# (late-setting-error-req). Recorded last, after every default and derived
# value above.
# @impl 0f87-6aea-ddec-454d
.for _v in ${_BMK_PARSE_TIME_VARS}
_BMK_RESOLVED.${_v} := ${${_v}:U}
.endfor

.endif # _MK_COMMON_MK_
