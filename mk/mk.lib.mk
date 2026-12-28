# mk.lib.mk — library module role
.if !defined(_MK_LIB_MK_)
_MK_LIB_MK_ = 1

.if !defined(BMK_MKDIR)
.  if exists(${.PARSEDIR}/mk.common.mk)
BMK_MKDIR := ${.PARSEDIR}
.  else
BMK_MKDIR = ${.CURDIR}
.  endif
.endif

.include "${BMK_MKDIR}/mk.common.mk"

# fetch-build-forwarding-fix-req: a snapshot of LDFLAGS taken right here,
# before any of THIS file's own consumer-side additions below (LIBS=/
# PREREQS= -L/-l/-Wl,-rpath, entries) -- so _fetch_build: can forward
# just the toolchain-level contribution (SANITIZE=/OPENMP=) to an
# upstream build, not this module's own link flags for linking against
# sibling frameworks/prereqs. Forwarding the full, later LDFLAGS broke
# CMake's own "Check for working C compiler" step (an unrelated/stale
# -l<name> or -Wl,-rpath, entry made CMake's own trial link fail).
# @impl 0f87-6aba-a53b-3097
_TOOLCHAIN_LDFLAGS = ${LDFLAGS}

# ---------------------------------------------------------------------------
# Local customization hooks (local-mk-hook-files-and-cascade-order-req)
# Module level sees PARENT_WS's mk/ (outermost), workspace's, framework's,
# then its own -- outer to inner, all included, in that order.
# ---------------------------------------------------------------------------
_LOCAL_MK_DIRS =
.for _p in ${_PARENT_WS_E}
_LOCAL_MK_DIRS += ${_p}/mk
.endfor
_LOCAL_MK_DIRS += ${.CURDIR:${_BMK_ENCW}}/../../mk ${.CURDIR:${_BMK_ENCW}}/../mk ${.CURDIR:${_BMK_ENCW}}/mk

_LOCAL_MK_PHASE = pre
.include "${BMK_MKDIR}/mk.local.mk"
.include "${BMK_MKDIR}/mk.resolved.mk"
.include "${BMK_MKDIR}/mk.constraints.mk"
.if ${_BMK_BUILD} == "yes"
# QT_MODULES= (docs/spec/90-qt-development.md), as in mk.prog.mk: before
# mk.requires.mk, which checks the Qt packages like any other REQUIRES= entry.
# @impl 0f87-6b19-e122-2aea
_QT_IN_LIB = yes
.include "${BMK_MKDIR}/mk.qt.mk"
.include "${BMK_MKDIR}/mk.requires.mk"

# @impl 0f87-6a98-5ff4-1b42
.if !defined(LIB) || empty(LIB)
_libdir != basename ${.CURDIR:Q} .m
# Strip leading lib from directory name (libgreet.m → greet) for conventional -lgreet
LIB != echo ${_libdir} | sed 's/^lib//'
.endif

# @impl 0f87-6a9a-b8d2-c192
# <LIB>_BUILDING (uppercased), for the bmk_export.h BMK_DLLEXPORT/
# BMK_DLLIMPORT pattern (REQ-msvc-shared-lib-export-req): only ever
# defined while compiling THIS module's own sources, never for a
# consumer including the same public header elsewhere, so the header's
# own #if resolves to export here and import there. LIB= is a free-form
# name (a fetched project's own upstream name, e.g. "laz-perf"), not
# necessarily a valid C identifier once uppercased -- every character
# that isn't [A-Za-z0-9_] is replaced with _ first (found empirically: a
# dashed LIB= produced -DLAZ-PERF_BUILDING, not one valid macro define
# but two broken compiler arguments).
# @impl 0f87-6aba-a30f-2123
_LIB_MACRO_NAME = ${LIB:tu:C/[^A-Za-z0-9_]/_/g}
CFLAGS   += -D${_LIB_MACRO_NAME}_BUILDING
CXXFLAGS += -D${_LIB_MACRO_NAME}_BUILDING

# @impl 0f87-6a98-77f0-ca62
.if !defined(LIB_SHARED)
LIB_SHARED = YES
.endif

.if ${LIB_SHARED} == "YES" && (!defined(SHLIB_MAJOR) || empty(SHLIB_MAJOR))
SHLIB_MAJOR = 1
.endif

# fetch-import-source-req: SRCS is REQUIRED, not auto-discovered, for
# IMPORT=fetch: -- paths relative to the resolved work tree, not src/.
# Auto-discovering an arbitrary upstream source tree would just as
# easily pull in its own tests/examples/tools. Not required (and
# irrelevant) when FETCH_BUILD= delegates to the upstream project's own
# build system instead of Bmake It's own SRCS= pipeline
# (fetch-build-req).
.if ${IMPORT:Uno:C/:.*//} == "fetch" && (!defined(FETCH_BUILD) || empty(FETCH_BUILD))
.  if !defined(SRCS) || empty(SRCS)
.    error "IMPORT=${IMPORT}: SRCS= is required (paths relative to the fetched work tree) -- it is not auto-discovered for a fetched source, unlike an ordinary module's src/. Set FETCH_BUILD=autotools|cmake|meson|custom instead if this source builds with its own build system."
.  endif
.elif ${IMPORT:Uno:C/:.*//} == "fetch"
.elif !defined(SRCS) || empty(SRCS)
# hidden-files-not-sources-req: `! -path '*/.*'` skips dot-files and
# dot-directories -- macOS AppleDouble sidecars (._raster.cpp, created by a
# tar extraction elsewhere) are not source and failed to compile.
# @impl 0f87-6ac0-c275-ed0e
SRCS != find src -type f \( -name '*.c' -o -name '*.cc' -o -name '*.cpp' -o -name '*.cxx' -o -name '*.y' -o -name '*.l' \) ! -path '*/.*' 2>/dev/null | sed 's|^src/||' || true
.endif

# Link driver selection (cxx-link-driver-selection-req): ${CXX} when SRCS
# contains a C++ source or LINK_CXX=yes overrides it explicitly (e.g. a
# C-sources-only module linking a static C++ library), ${CC} otherwise.
# @impl 0f87-6ab5-7f76-0dcf
_HAS_CXX_SRCS = no
.for _e in ${_CXX_EXTS}
.  if !empty(SRCS:M*.${_e})
_HAS_CXX_SRCS = yes
.  endif
.endfor
.if (defined(LINK_CXX) && ${LINK_CXX} == "yes") || ${_HAS_CXX_SRCS} == "yes"
_CCLINK = ${CXX}
.else
_CCLINK = ${CC}
.endif

_FWDIR = ${.CURDIR}/..
# where headers and libraries are found: the module's, its framework's, the PREREQS= frameworks'
.include "${BMK_MKDIR}/mk.searchpaths.mk"

# fetch-build-forwarding-fix-req: sibling FETCH_BUILD= modules' own
# install prefixes, so a fetch-built module's cmake/meson/autotools
# configure can find_package()/pkg-config another fetch-built module it
# depends on (found empirically: copc-lib's own cmake configure could
# not locate laz-perf, a sibling fetch-built module, without manual
# help) -- no new macro to declare this: every *.m module directory in
# THIS framework and every PREREQS=-visible framework is scanned by
# convention (matching how _LIB_SEARCH_DIRS itself is built) for a
# work/_install it may have already produced. An install prefix that
# doesn't apply to this particular module is harmless noise to a build
# tool's own search path, not an error.
# @impl 0f87-6aba-a53b-3097
_FETCH_SEARCH_FW_DIRS = ${_FWDIR:${_BMK_ENCW}}
.for _p in ${_PREREQS}
.  if defined(_PREREQ_BASE.${_p})
_FETCH_SEARCH_FW_DIRS += ${_PREREQ_BASE.${_p}}/${_p}
.  endif
.endfor
# @impl 0f87-6abf-bef3-d99b
# single-module-visit-req: only prefixes that already exist when this
# module is FIRST parsed may be listed, or the FETCH_BUILD= fingerprint
# differs between a module's first and second build (one spurious cmake
# reconfigure + rebuild on the second run -- found in real use for a
# fetch-built module that is a dependency of a later sibling: laz-perf
# vs copc-lib). So within THIS framework, only modules BEFORE this one in
# the framework's build order (.gen-mod-order.mk: dependencies first) are
# scanned -- never this module's own work/_install, and never a module
# built after it, whose install only appears later. Every PREREQS=-visible
# framework is built before this one, so all of its modules still count.
# If the order file is absent (a module built standalone before its
# framework was ever parsed) no sibling is scanned.
# (The old build-then-copy-up double visit happened to absorb this
# one-time mismatch inside the first workspace build.)
_FETCH_CMAKE_PREFIX_PATH != . ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; _pp=""; \
	_myfw=$$(cd ${_FWDIR:Q} 2>/dev/null && pwd -P); \
	_selfn=$$(bmk_enc "$$(basename "$$(cd ${.CURDIR:Q} && pwd -P)")"); \
	_before=""; \
	for _w in $$(sed -n 's/^MODULE_SUBDIR=//p' ${_FWDIR:Q}/.gen-mod-order.mk 2>/dev/null | head -1); do \
		[ "$$_w" = "$$_selfn" ] && break; \
		_before="$$_before $$_w"; \
	done; \
	for _fw in ${_FETCH_SEARCH_FW_DIRS:@_w@${_w:${_BMK_DEC}:Q}@}; do \
		_fwreal=$$(cd "$$_fw" 2>/dev/null && pwd -P); \
		for _d in "$$_fw"/*.m/work/_install; do \
			[ -d "$$_d" ] || continue; \
			if [ "$$_fwreal" = "$$_myfw" ]; then \
				_mod=$$(bmk_enc "$$(basename "$$(dirname "$$(dirname "$$_d")")")"); \
				case " $$_before " in *" $$_mod "*) ;; *) continue ;; esac; \
			fi; \
			_pp="$$_pp$$_d;"; \
		done; \
	done; \
	printf '%s' "$$_pp"

# fetch-build-forwarding-fix-req: a native macOS build has no explicit
# deployment target anywhere (unlike a CROSS macos build, which already
# derives one from the SDK -- mk.toolchain.llvm.mk's _MACOS_MIN_VERSION)
# -- so a FETCH_BUILD= module's own CMake/Meson/autotools configure is
# free to pick a DIFFERENT default than whatever this project's own
# native objects end up with, producing linker warnings about mismatched
# minimum OS versions (found empirically). BMK_MACOS_MIN_VERSION=, if
# set, wins; otherwise clang's OWN ambient default for an unflagged
# native compile is probed directly (compile a trivial object, read its
# real LC_BUILD_VERSION minos back via otool -l) -- NOT the active SDK's
# own (higher) version, which is a DIFFERENT number (confirmed
# empirically: SDK 27.0, but an unflagged compile's own minos was 26.0
# -- querying the SDK version alone would have "fixed" the mismatch by
# moving it to the opposite side).
.if ${TARGET} == "macos"
.  if defined(BMK_MACOS_MIN_VERSION) && !empty(BMK_MACOS_MIN_VERSION)
_FETCH_MACOS_MIN_VERSION = ${BMK_MACOS_MIN_VERSION}
.  else
_FETCH_MACOS_MIN_VERSION != _t=$$(mktemp 2>/dev/null || echo /tmp/bmk-deploy-probe-$$$$); \
	printf 'int main(void){return 0;}' | ${CC:[1]} -x c - -o "$$_t" 2>/dev/null && \
	otool -l "$$_t" 2>/dev/null | awk '/minos/{print $$2; exit}'; \
	rm -f "$$_t"
.  endif
# A parse-time string, not a `.if` inside _fetch_build:'s own recipe --
# that recipe is one long backslash-continued shell script, and
# splitting it across a `.if`/`.endif` boundary is unproven/risky here;
# a plain variable substitution keeps the recipe a single, uninterrupted
# shell script on every TARGET.
_FETCH_DEPLOY_EXPORT = export MACOSX_DEPLOYMENT_TARGET="${_FETCH_MACOS_MIN_VERSION}";
.else
# fetch-build-prologue-terminated-req: BOTH values end in ';' -- the recipe
# line continues straight into `case "$BUILD" in ...`, so a bare ':' made
# that `: case ...` (case swallowed as an argument of ':'), a syntax error
# under dash on every non-macOS host.
# @impl 0f87-6ac0-c275-64e8
_FETCH_DEPLOY_EXPORT = :;
.endif

_OBJDIR = ${.CURDIR}/${OBJDIR}
_LIBOUT_DIR = ${.CURDIR}/${LIBDIR_LOCAL}

# ---------------------------------------------------------------------------
# IMPORT= -- this module imports a prebuilt library instead of compiling
# SRCS (imported-libraries-are-ordinary-modules-req). LIB_SHARED= is
# ignored for an import: whatever lib${LIB}.{a,so*,dylib} files the
# resolved source actually has are staged, not a choice this project
# makes. Resolution is a four-step ladder, first match wins
# (import-resolution-ladder-req):
#   1. env/CLI: ${LIB:tu}_PREFIX, or ${LIB:tu}_CFLAGS + ${LIB:tu}_LIBS
#   2. mk/ hooks: IMPORT_PREFIX, or IMPORT_CFLAGS + IMPORT_LIBS
#   3. IMPORT=pkg:<name> via pkg-config, or IMPORT=prefix:<dir> directly
#   4. probing mk.paths.<os>.mk's own _TOOL_PREFIXES for lib${LIB}.*
# An unresolved import is a parse-time .error naming what was tried.
# Neither _IMPORT_CFLAGS nor _IMPORT_LIBS is added to this module's own
# CFLAGS/CXXFLAGS/LDFLAGS -- there is no compile/link step for an import,
# only header/library staging; _IMPORT_CFLAGS' -I dirs are where
# IMPORT_HEADERS= is searched, _IMPORT_LIBDIR is where lib${LIB}.* is
# copied from, and _IMPORT_LIBS is recorded for the link-transitivity
# mechanism (import-link-transitivity-req) to consume, not used here.
# @impl 0f87-6ab5-8aa6-c2d0
# ---------------------------------------------------------------------------
IMPORT ?=
IMPORT_HEADERS ?=
# header-only-import-req: IMPORT_LIB=none declares a header-only import
# -- no lib<LIB>.{a,so,dylib} exists anywhere for it, by design (glm is
# the real case this came from: MacPorts' own optional compiled glm lib
# only made step 4's existing lib-file probe succeed by accident; a
# genuinely header-only glm, matching most installs, would never
# resolve). Step 4 probing's own success criterion switches from "a lib
# file exists" to "the first IMPORT_HEADERS= entry exists under this
# prefix's include/", and whatever DID resolve (pkg:/prefix:/probing)
# has its lib-staging suppressed regardless of what pkg-config or a
# probed prefix might otherwise have reported -- reusing
# _stage_import:'s own existing "_IMPORT_LIBDIR empty -> skip lib
# staging" branch (import-staging-req), not a new staging path.
# @impl 0f87-6abe-3f35-6680
IMPORT_LIB ?=
# fetch-import-source-req/fetch-import-binary-req: IMPORT=fetch:<label>
# (source) / fetch-bin:<label> (prebuilt release) -- see
# 26-fetched-external-sources.md. FETCH_URL= is one or more full URLs to
# the SAME distfile, tried in order; FETCH_PATCHES= names files under
# this module's own patches/, applied in order (source kind only).
FETCH_URL ?=
FETCH_PATCHES ?=
# fetch-build-req: when set on an IMPORT=fetch: module, the extracted
# (+patched) source is built with its OWN upstream build system instead
# of SRCS=/Bmake It's compile pipeline -- see 26-fetched-external-
# sources.md. FETCH_BUILD=autotools|cmake|meson runs a built-in default
# recipe installing into a module-local prefix; FETCH_BUILD=custom runs
# FETCH_BUILD_CMD= verbatim instead. Only meaningful together with
# IMPORT=fetch: (source kind) -- fetch-bin: already stages a prebuilt
# artifact directly, nothing to build.
FETCH_BUILD ?=
FETCH_BUILD_ARGS ?=
FETCH_BUILD_CMD ?=

.if !empty(IMPORT)
_IMP_VAR = ${LIB:tu}

.  if defined(${_IMP_VAR}_PREFIX) && !empty(${_IMP_VAR}_PREFIX)
_IMPORT_SOURCE  = env:${_IMP_VAR}_PREFIX=${${_IMP_VAR}_PREFIX}
_IMPORT_CFLAGS  = -I${${_IMP_VAR}_PREFIX:Q}/include
_IMPORT_LIBS    = -L${${_IMP_VAR}_PREFIX:Q}/lib -l${LIB}
_IMPORT_LIBDIR  = ${${_IMP_VAR}_PREFIX}/lib
.  elif defined(${_IMP_VAR}_CFLAGS) || defined(${_IMP_VAR}_LIBS)
_IMPORT_SOURCE  = env:${_IMP_VAR}_CFLAGS/${_IMP_VAR}_LIBS
_IMPORT_CFLAGS  = ${${_IMP_VAR}_CFLAGS}
_IMPORT_LIBS    = ${${_IMP_VAR}_LIBS}
_IMPORT_LIBDIR  =
.  elif defined(IMPORT_PREFIX) && !empty(IMPORT_PREFIX)
_IMPORT_SOURCE  = hook:IMPORT_PREFIX=${IMPORT_PREFIX}
_IMPORT_CFLAGS  = -I${IMPORT_PREFIX:Q}/include
_IMPORT_LIBS    = -L${IMPORT_PREFIX:Q}/lib -l${LIB}
_IMPORT_LIBDIR  = ${IMPORT_PREFIX}/lib
.  elif (defined(IMPORT_CFLAGS) && !empty(IMPORT_CFLAGS)) || (defined(IMPORT_LIBS) && !empty(IMPORT_LIBS))
_IMPORT_SOURCE  = hook:IMPORT_CFLAGS/IMPORT_LIBS
_IMPORT_CFLAGS  = ${IMPORT_CFLAGS}
_IMPORT_LIBS    = ${IMPORT_LIBS}
_IMPORT_LIBDIR  =
.  elif ${IMPORT:C/:.*//} == "fetch" && (!defined(FETCH_BUILD) || empty(FETCH_BUILD))
# fetch-import-source-req: extracted (+patched) source becomes this
# module's own SRCS, compiled through the ordinary pipeline below --
# no _IMPORT_CFLAGS/_IMPORT_LIBS/_IMPORT_LIBDIR of its own (there is no
# prebuilt artifact to point at), only the resolved work-tree root.
# @impl 0f87-6ab6-4fe1-98d2
_IMPORT_FETCH_LABEL = ${IMPORT:C/^[^:]*://}
_IMPORT_SOURCE  = fetch:${_IMPORT_FETCH_LABEL}
_IMPORT_KIND    = source
_IMPORT_WRKSRC  = ${.CURDIR}/work/_resolved
.  elif ${IMPORT:C/:.*//} == "fetch"
# fetch-build-req: FETCH_BUILD= delegates the extracted (+patched)
# source to its OWN upstream build system (autotools/cmake/meson/
# custom) instead of SRCS=, installing into a module-local prefix
# (work/_install) -- then treated exactly like a fetch-bin: import for
# every purpose past this point (_IMPORT_CFLAGS/_IMPORT_LIBS/_IMPORT_LIBDIR
# point at that local prefix, staged via the SAME _stage_import: pkg:/
# prefix:/fetch-bin: already use). See 26-fetched-external-sources.md.
# @impl 0f87-6ab6-6562-0f89
_IMPORT_FETCH_LABEL = ${IMPORT:C/^[^:]*://}
_IMPORT_SOURCE  = fetch:${_IMPORT_FETCH_LABEL}
_IMPORT_KIND    = source-build
_IMPORT_WRKSRC  = ${.CURDIR}/work/_resolved
_FETCH_INSTALL_PREFIX = ${.CURDIR}/work/_install
_FETCH_BUILD_DIR = ${.CURDIR}/work/_build
_IMPORT_CFLAGS  = -I${_FETCH_INSTALL_PREFIX:Q}/include
_IMPORT_LIBS    = -L${_FETCH_INSTALL_PREFIX:Q}/lib -l${LIB}
_IMPORT_LIBDIR  = ${_FETCH_INSTALL_PREFIX}/lib
.  elif ${IMPORT:C/:.*//} == "fetch-bin"
# fetch-import-binary-req: same fetch/verify/extract/patch pipeline,
# but the resolved work tree is treated as a conventional prefix
# (include/, lib/) and staged via the SAME _stage_import: mechanism
# pkg:/prefix: already use -- no compiling.
# @impl 0f87-6ab6-4fe1-98d2
_IMPORT_FETCH_LABEL = ${IMPORT:C/^[^:]*://}
_IMPORT_SOURCE  = fetch-bin:${_IMPORT_FETCH_LABEL}
_IMPORT_KIND    = binary
_IMPORT_WRKSRC  = ${.CURDIR}/work/_resolved
_IMPORT_CFLAGS  = -I${_IMPORT_WRKSRC:Q}/include
_IMPORT_LIBS    = -L${_IMPORT_WRKSRC:Q}/lib -l${LIB}
_IMPORT_LIBDIR  = ${_IMPORT_WRKSRC}/lib
.  elif ${IMPORT:C/:.*//} == "pkg"
_IMPORT_PKGNAME = ${IMPORT:C/^[^:]*://}
# pkg-config-matches-output-abi-req: mingw-w64 output (a cross build to win,
# or ABI=mingw on Cygwin) asks mk.common.mk's _BMK_PKG_CONFIG --
# <triple>-pkg-config, or pkg-config limited to BMK_MINGW_SYSROOT -- never
# the host's own .pc files. This also replaces the cross branch below for
# win, which read a BMK_WIN_SYSROOT nothing else uses (the mingw sysroot
# variable is BMK_MINGW_SYSROOT).
# @impl 7854-6ad1-10ad-4843
.    if ${_BMK_WIN_MINGW:Uno} == "yes"
_IMPORT_PC_PATH = ${_PKG_CONFIG_EXTRA_DIRS} ${PKG_CONFIG_PATH:S/:/ /g}
_IMPORT_PC_ENV  = env ${_BMK_PKG_CONFIG_ENV} PKG_CONFIG_PATH="${_IMPORT_PC_PATH:ts:}"
# Cross-compilation (another OS, or another architecture of the same OS):
# pkg-config limited to the target's own .pc directories in its sysroot,
# chosen in mk.common.mk (_BMK_PKG_CONFIG_ENV) for IMPORT=pkg: and
# REQUIRES= alike -- never the host's .pc files.
# @impl 0f87-6adc-d562-f11c
.    elif ${BMK_IS_NATIVE_BUILD} == "no"
_IMPORT_PC_ENV  = env ${_BMK_PKG_CONFIG_ENV}
.    else
# Additive, not replacing: a real install found via pkg-config's own
# built-in default search paths (e.g. MacPorts pkg-config already
# defaulting to /opt/local/lib/pkgconfig) must keep working with zero
# Bmake It configuration -- PKG_CONFIG_LIBDIR (which REPLACES the
# built-in defaults, unlike PKG_CONFIG_PATH) is deliberately left alone
# here; only the cross-compiling branch above sets it. The caller's own
# inherited PKG_CONFIG_PATH (if any) is kept and extended, not discarded
# -- converted to a bmake word list and back so the join is correct
# whether or not either half is empty. (_BMK_PKG_CONFIG_ENV: empty, except
# for MSVC-runtime output, which reads no default directory -- mk.common.mk.)
_IMPORT_PC_PATH = ${_PKG_CONFIG_EXTRA_DIRS} ${PKG_CONFIG_PATH:S/:/ /g}
_IMPORT_PC_ENV  = env ${_BMK_PKG_CONFIG_ENV} PKG_CONFIG_PATH="${_IMPORT_PC_PATH:ts:}"
.    endif
# @impl 0f87-6ab6-0d63-eb19
# import-resolution-cache-req: "does a second build re-resolve" is a
# real question, distinct from item 4's own staging cache -- pkg-config
# is a subprocess call, worth skipping when nothing relevant to IT
# changed, even though *staging* was already cheap to skip via
# INPUTS_HASH_EXTRA. Cache key: everything the pkg-config call itself
# depends on (IMPORT=, PKG_CONFIG_PATH, the extra-dirs list, TARGET/
# TARGET_ARCH) -- NOT the resolved .pc file's own content/mtime, which
# would need locating the .pc file first (a chicken-and-egg problem: you
# can't skip the lookup to find what you'd need to detect if the lookup
# result changed). So this cache correctly detects a changed env/hook/
# PKG_CONFIG_PATH, but not a package silently upgraded in place with no
# such change -- a known, narrower limitation than a content-aware
# cache, not a correctness bug for what it does cover.
#
# import-resolution-cache-req-v2: only a SUCCESSFUL resolution is cached.
# Caching "not found" too (as this did until 2026-10-15) made the fix the
# resolver's own error recommends -- install the package -- never work:
# installing a package changes nothing in the key above, so the stale miss
# outlived the installation until the cache was deleted by hand (libcurl
# and libtiff on Cygwin). A miss costs one pkg-config call on a build that
# fails anyway; a cache recording one, written by an earlier version, is
# treated as absent and removed.
#
# import-resolution-cache-req-v3: the key also covers OS_ARCH (ABI and
# toolchain), CC and the pkg-config used -- on Cygwin a mingw build reused
# the Cygwin build's answer, both being TARGET=win (2026-10-15). PCENV
# carries a cross build's sysroot and search dirs: a cross build to
# linux-amd64 from an arm64 Linux host reused an answer recorded with
# another environment and staged the host's aarch64 libcurl. And the
# chicken-and-egg above only holds for the FIRST lookup: a hit records the
# .pc file it came from (pcfiledir, which pkgconf and freedesktop
# pkg-config both report) and its mtime, and is discarded when that file
# is gone or changed -- an upgraded or removed package is re-resolved, at
# the cost of an exists() and one stat (not make's :mtime, see _BMK_MTIME). The cache is a
# makefile fragment, .include'd: reading it forks nothing either (it was
# eight sed calls). The old line-based .import-resolve-cache is removed.
# @impl 0f87-6ab6-0d63-eb19
_IMPORT_CACHE_FILE = ${.CURDIR}/${BUILD_ROOT}/.import-resolve-cache.mk
_IMPORT_CACHE_OLD  = ${.CURDIR}/${BUILD_ROOT}/.import-resolve-cache
# @impl 0f87-6adc-d562-f11c
_IMPORT_KEY = V=3 IMPORT=${IMPORT} PKG_CONFIG_PATH=${PKG_CONFIG_PATH} EXTRA=${_PKG_CONFIG_EXTRA_DIRS} TARGET=${TARGET} TARGET_ARCH=${TARGET_ARCH} OS_ARCH=${OS_ARCH} CC=${CC} PC=${_BMK_PKG_CONFIG} PCENV=${_BMK_PKG_CONFIG_ENV}
_IMPORT_FP := ${_IMPORT_KEY:hash}
# A file's modification time in seconds. Not make's :mtime modifier: bmake
# 20200710 (Debian/Ubuntu) and NetBSD's older make do not have it, and an
# unknown modifier is fatal. GNU stat takes -c, BSD stat -f; the one that does
# not apply fails and the other answers. @impl 0f87-6ad7-1f32-4d7a
_BMK_MTIME = stat -c %Y @F@ 2>/dev/null || stat -f %m @F@ 2>/dev/null || echo 0
_IC_FP =
.    if exists(${_IMPORT_CACHE_FILE})
.      include "${_IMPORT_CACHE_FILE}"
.    endif
_IMPORT_CACHE_VALID = no
.    if "${_IC_FP}" == "${_IMPORT_FP}" && "${_IC_FOUND:Uno}" == "yes"
.      if empty(_IC_PCFILE)
_IMPORT_CACHE_VALID = yes
.      elif exists(${_IC_PCFILE})
_IC_PCNOW != ${_BMK_MTIME:S,@F@,${_IC_PCFILE},g}
.        if "${_IC_PCNOW}" == "${_IC_PCMTIME:U0}"
_IMPORT_CACHE_VALID = yes
.        endif
.      endif
.    endif
.    if ${_IMPORT_CACHE_VALID} == "yes"
# Cache hit: the previously-resolved values, no pkg-config call this time.
_IMPORT_PC_FOUND = yes
_IMPORT_VERSION = ${_IC_VERSION}
_IMPORT_SOURCE  = ${_IC_SOURCE}
_IMPORT_CFLAGS  = ${_IC_CFLAGS}
_IMPORT_LIBS    = ${_IC_LIBS}
_IMPORT_LIBDIR  = ${_IC_LIBDIR}
_IMPORT_INCDIR  = ${_IC_INCDIR}
.    elif empty(_BMK_PKG_CONFIG)
# pkg-config-matches-output-abi-req: no pkg-config for this output -- the
# final "cannot resolve" error below says so (_BMK_PKG_CONFIG_MISSING).
_IMPORT_PC_FOUND = no
_IMPORT_PC_NONE  = ${_BMK_PKG_CONFIG_MISSING}
.    else
_IMPORT_PC_FOUND != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --exists ${_IMPORT_PKGNAME} 2>/dev/null && echo yes || echo no
.      if ${_IMPORT_PC_FOUND} == "yes"
# pkg-config-sysroot-only-inside-req: a sysroot-aware pkg-config (the mingw
# wrapper, or PKG_CONFIG_SYSROOT_DIR for a cross build) prefixes the
# sysroot to EVERY path, also those of a .pc file that lies outside the
# sysroot (given through PKG_CONFIG_PATH): its headers were then looked for
# under /usr/x86_64-w64-mingw32/sys-root/tmp/... (2026-10-26). If the .pc
# file it reports does not exist but the one without the prefix does, the
# package is queried without the sysroot. Packages inside it are unaffected.
# @impl 7854-6adf-d52d-a222
_IMPORT_PCDIR_SYS != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --variable=pcfiledir ${_IMPORT_PKGNAME} 2>/dev/null
.        if !empty(_IMPORT_PCDIR_SYS) && !exists(${_IMPORT_PCDIR_SYS}/${_IMPORT_PKGNAME}.pc)
_IMPORT_PCDIR_RAW != ${_IMPORT_PC_ENV} PKG_CONFIG_SYSROOT_DIR= ${_BMK_PKG_CONFIG} --variable=pcfiledir ${_IMPORT_PKGNAME} 2>/dev/null
.          if !empty(_IMPORT_PCDIR_RAW) && exists(${_IMPORT_PCDIR_RAW}/${_IMPORT_PKGNAME}.pc)
_IMPORT_PC_ENV := ${_IMPORT_PC_ENV} PKG_CONFIG_SYSROOT_DIR=
.          endif
.        endif
_IMPORT_VERSION != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --modversion ${_IMPORT_PKGNAME} 2>/dev/null
_IMPORT_SOURCE   = pkg-config:${_IMPORT_PKGNAME}(${_IMPORT_VERSION})
_IMPORT_CFLAGS  != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --cflags ${_IMPORT_PKGNAME} 2>/dev/null
_IMPORT_LIBDIR  != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --variable=libdir ${_IMPORT_PKGNAME} 2>/dev/null
_IMPORT_PCDIR   != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --variable=pcfiledir ${_IMPORT_PKGNAME} 2>/dev/null
.        if !empty(_IMPORT_PCDIR) && exists(${_IMPORT_PCDIR}/${_IMPORT_PKGNAME}.pc)
_IMPORT_PCFILE  = ${_IMPORT_PCDIR}/${_IMPORT_PKGNAME}.pc
_IMPORT_PCMTIME != ${_BMK_MTIME:S,@F@,${_IMPORT_PCFILE},g}
.        endif
# import-system-includedir-fallback-req: pkg-config omits -I<dir> for a
# SYSTEM directory (/usr/include on Linux), so --cflags can be empty for
# a perfectly installed package and header staging had nothing to search
# (found on Ubuntu: glm, glfw3). includedir is where the headers are
# regardless; staging searches it after the -I dirs. Compile flags are
# NOT changed -- the compiler finds a system directory on its own.
# @impl 0f87-6ac0-c275-d578
_IMPORT_INCDIR  != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --variable=includedir ${_IMPORT_PKGNAME} 2>/dev/null
# A cross build's libdir and includedir are in the sysroot. pkg-config
# prefixes the -I/-L it prints with PKG_CONFIG_SYSROOT_DIR, but --variable
# only with pkgconf (Debian's); freedesktop pkg-config (MacPorts 0.29)
# answers /usr/lib and /usr/include -- the host's, where staging would copy
# the host's headers and libraries from. Prefixed here when missing.
# @impl 0f87-6adc-d727-1a3b
.        if !empty(_BMK_PKG_CONFIG_SYSROOT:U)
.          for _v in _IMPORT_LIBDIR _IMPORT_INCDIR
.            if !empty(${_v}) && empty(${_v}:M${_BMK_PKG_CONFIG_SYSROOT}/*)
${_v} := ${_BMK_PKG_CONFIG_SYSROOT}${${_v}}
.            endif
.          endfor
.        endif
# shared-import-link-flags-fix-req: a shared library (.so/.dylib) embeds
# its own dependency references (install_name/rpath on macOS, DT_NEEDED
# on ELF), resolved by the dynamic linker at LOAD time, not link time --
# `--static`'s full transitive closure is both unnecessary for one and
# risky: a Requires.private entry may validly omit its own -L (relying
# on the HOST's own default linker search path, e.g. /opt/local/lib),
# which this project's own build doesn't necessarily share, producing
# `ld: library 'X' not found` for an entirely unrelated transitive
# dependency -- found in real use (gdal's own lz4 dependency). Only a
# STATIC-only import (no .so/.dylib found at the resolved libdir) needs
# the full --static closure (D2, import-link-transitivity-req), since a
# .a carries no dependency info of its own for the final consumer to
# resolve at link time. A mingw-w64 DLL's import library lib<n>.dll.a
# is shared too (lib-file-forms-include-mingw-import-req).
# @impl 0f87-6abe-3ef3-cd79
# @impl 7854-6ad0-fb85-c2c6
# (MSVC: <LIB>.lib is a static or an import library alike; a <LIB>.dll
# beside it, or in the bin/ beside lib/, says shared -- case 71, 2026-10-27)
.      if exists(${_IMPORT_LIBDIR}/lib${LIB}.so) || exists(${_IMPORT_LIBDIR}/lib${LIB}.dylib) || exists(${_IMPORT_LIBDIR}/lib${LIB}.dll.a) || \
          (${_BMK_MSVC_ABI} == "yes" && (exists(${_IMPORT_LIBDIR}/${LIB}.dll) || exists(${_IMPORT_LIBDIR}/../bin/${LIB}.dll)))
_IMPORT_LIBS    != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --libs ${_IMPORT_PKGNAME} 2>/dev/null
.      else
_IMPORT_LIBS    != ${_IMPORT_PC_ENV} ${_BMK_PKG_CONFIG} --libs --static ${_IMPORT_PKGNAME} 2>/dev/null
.      endif
.      endif
# Cache a hit only; a miss removes any cache file (including a stale
# "not found" an earlier version wrote), so the next build asks again.
.      if ${_IMPORT_PC_FOUND} == "yes"
_IMPORT_CACHE_WRITE != mkdir -p ${.CURDIR:Q}/${BUILD_ROOT} && rm -f ${_IMPORT_CACHE_OLD:Q} && { \
	echo '_IC_FP = ${_IMPORT_FP}'; echo '_IC_FOUND = yes'; \
	echo '_IC_VERSION = ${_IMPORT_VERSION}'; echo '_IC_SOURCE = ${_IMPORT_SOURCE}'; \
	echo '_IC_CFLAGS = ${_IMPORT_CFLAGS}'; echo '_IC_LIBS = ${_IMPORT_LIBS}'; \
	echo '_IC_LIBDIR = ${_IMPORT_LIBDIR}'; echo '_IC_INCDIR = ${_IMPORT_INCDIR:U}'; \
	echo '_IC_PCFILE = ${_IMPORT_PCFILE:U}'; echo '_IC_PCMTIME = ${_IMPORT_PCMTIME:U}'; \
	} > ${_IMPORT_CACHE_FILE:Q}; echo ok
.      else
_IMPORT_CACHE_WRITE != rm -f ${_IMPORT_CACHE_FILE:Q} ${_IMPORT_CACHE_OLD:Q}; echo ok
.      endif
.    endif
.  elif ${IMPORT:C/:.*//} == "prefix"
_IMPORT_PREFIX_VAL = ${IMPORT:C/^[^:]*://}
_IMPORT_SOURCE  = prefix:${_IMPORT_PREFIX_VAL}
_IMPORT_CFLAGS  = -I${_IMPORT_PREFIX_VAL:Q}/include
_IMPORT_LIBS    = -L${_IMPORT_PREFIX_VAL:Q}/lib -l${LIB}
_IMPORT_LIBDIR  = ${_IMPORT_PREFIX_VAL}/lib
.  endif

# Step 4: probing, only if still unresolved by any of the above.
# header-only-import-req: IMPORT_LIB=none switches the success criterion
# from "a lib file exists" to "the first IMPORT_HEADERS= entry exists
# under this prefix's include/" -- there is no lib file to probe for.
# pkg-config-matches-output-abi-req: for mingw-w64 output, probe the mingw
# prefixes, never the host's -- Cygwin's own /usr/lib has a libcurl.dll.a
# too, for Cygwin. BMK_MINGW_SYSROOT if set, else the layouts mingw-w64 gcc
# packages use (Cygwin/Fedora sys-root/mingw, Debian /usr/<triple>).
# @impl 7854-6ad1-10ad-4843
# import-probe-prefixes-overridable-req: _IMPORT_PROBE_PREFIXES is the
# prefix list probing searches; a mk/ hook may set it (?=). A hook that only
# re-pointed _TOOL_PREFIXES (the host's) reached no mingw build (2026-10-26).
# @impl 7854-6adf-d52e-121d
.  if ${_BMK_WIN_MINGW:Uno} == "yes"
_IMPORT_PROBE_PREFIXES ?= ${BMK_MINGW_SYSROOT:U/usr/${_MINGW_TRIPLE}/sys-root/mingw /usr/${_MINGW_TRIPLE}}
# MSVC-runtime output has no prefix of its own: the host's holds Cygwin's.
# @impl 7854-6ae8-7be5-7dc2
.  elif ${_BMK_MSVC_ABI:Uno} == "yes"
_IMPORT_PROBE_PREFIXES ?=
.  else
_IMPORT_PROBE_PREFIXES ?= ${_TOOL_PREFIXES:H:O:u}
.  endif
.  if !defined(_IMPORT_SOURCE)
.    for _p in ${_IMPORT_PROBE_PREFIXES}
.      if ${IMPORT_LIB} == "none"
.        if !defined(_IMPORT_SOURCE) && exists(${_p}/include/${IMPORT_HEADERS:[1]})
_IMPORT_SOURCE  = probe:${_p}
_IMPORT_CFLAGS  = -I${_p}/include
.        endif
# Any form in _LIB_FILE_FORMS (mk.common.mk), lib<n>.dll.a included.
# @impl 7854-6ad0-fb85-c2c6
.      else
.        for _f in ${_LIB_FILE_FORMS:S/@/${LIB}/g}
.          if !defined(_IMPORT_SOURCE) && exists(${_p}/lib/${_f})
_IMPORT_SOURCE  = probe:${_p}
_IMPORT_CFLAGS  = -I${_p}/include
_IMPORT_LIBS    = -L${_p}/lib -l${LIB}
_IMPORT_LIBDIR  = ${_p}/lib
.          endif
.        endfor
.      endif
.    endfor
.  endif

# Not during a -V query (the same guard mk.requires.mk and the toolchain
# files use for their own parse-time resolution failures): gen-mod-order.sh
# only asks for LIBS/LIB/PROG, and an unresolvable import must fail THIS
# module's build, loudly and here -- not stop ordering, and so building,
# every other module and framework of the workspace.
# @impl 7854-6ad0-c3e9-3ad5
# requires-preflight-req: in the preflight query, an import that does not
# resolve is one more entry of the list of what is missing.
.  if !defined(_IMPORT_SOURCE) && ${BMK_REQUIRES_CHECK:U} == "yes"
_REQUIRES_MISSING += ${IMPORT}
_REQUIRES_HOW.${IMPORT} = import
.  endif
.  if !defined(_IMPORT_SOURCE) && empty(.MAKEFLAGS:M-V*)
.    if !empty(_IMPORT_PC_NONE)
_IMPORT_ERR_PC = pkg-config (none: ${_IMPORT_PC_NONE})
.    elif !empty(_BMK_PKG_CONFIG_ENV)
_IMPORT_ERR_PC = ${_BMK_PKG_CONFIG} (with ${_BMK_PKG_CONFIG_ENV})
.    else
_IMPORT_ERR_PC = ${_BMK_PKG_CONFIG}
.    endif
.    if ${_BMK_WIN_MINGW:Uno} == "yes"
_IMPORT_ERR_HOW = install it as a mingw-w64 package (on Cygwin: mingw64-${_MINGW_TRIPLE:C/-.*//}-<name>)
.    elif ${_BMK_MSVC_ABI:Uno} == "yes"
_IMPORT_ERR_HOW = it must be built for the MSVC runtime: Cygwin's packages are not read for this output -- build it (IMPORT=fetch:), or give its .pc on PKG_CONFIG_PATH
.    else
_IMPORT_ERR_HOW = install the library via your host's package manager
.    endif
.error "IMPORT=${IMPORT}: cannot resolve module ${_CURNAME} (LIB=${LIB}) for target ${OS_ARCH} -- tried ${_IMP_VAR}_PREFIX/${_IMP_VAR}_CFLAGS+${_IMP_VAR}_LIBS (env), IMPORT_PREFIX/IMPORT_CFLAGS+IMPORT_LIBS (mk/ hooks), ${_IMPORT_ERR_PC}, and probing ${_IMPORT_PROBE_PREFIXES} -- ${_IMPORT_ERR_HOW} (see README.md Prerequisites) or set ${_IMP_VAR}_PREFIX=/path/to/prefix"
.  endif

# header-only-import-req: whatever DID resolve (pkg:/prefix:/env/hook/
# probing), suppress lib-staging regardless of what it reported --
# _stage_import: already treats an empty _IMPORT_LIBDIR as "nothing to
# stage" (import-staging-req), so this reuses that path rather than
# adding a new one.
.  if ${IMPORT_LIB} == "none"
_IMPORT_LIBS    =
_IMPORT_LIBDIR  =
.  endif

# import-staging-req: re-stage whenever the resolved inputs change,
# reusing item 4's own mechanism rather than inventing a second cache.
INPUTS_HASH_EXTRA += IMPORT=${_IMPORT_SOURCE} IMPORT_CFLAGS=${_IMPORT_CFLAGS} IMPORT_LIBS=${_IMPORT_LIBS}
.endif

# fetch-import-source-req: an IMPORT=fetch: module's SRCS= are relative
# to the resolved work tree, not src/ -- _fetch_import: (below) makes
# ${_IMPORT_WRKSRC} real before anything tries to read from it, and re-
# extraction there also clears ${_OBJDIR} so a changed fetch always
# forces a real recompile (not left to a source-mtime race against a
# distfile's own, possibly old, embedded timestamps).
#
# noop-rebuild-fix-req: _FETCH_PREREQ names the REAL stamp file
# (work/.extract-fp), not the phony _fetch_import target itself --
# found empirically that listing a .PHONY target directly as a
# prerequisite of a real .o: rule forces bmake to treat that .o as
# stale on EVERY build, regardless of whether _fetch_import's own
# internal fingerprint decided nothing needed re-extracting (a .PHONY
# prerequisite has no mtime of its own, so make treats anything
# depending on one as unconditionally out of date -- confirmed by a
# fetch: module recompiling and re-archiving on a second, completely
# unchanged build). _fetch_import itself is still listed explicitly on
# all: below (ensuring it runs, and so work/.extract-fp gets created,
# before any .o: rule's own dependency chain is evaluated) -- but
# that's a prerequisite of the PHONY all:, which already runs its own
# recipe every time regardless, so no cascading harm there.
# @impl 0f87-6ab6-4fe1-98d2
# @impl 0f87-6abe-3f12-1050
.if ${_IMPORT_KIND:Uno} == "source"
_SRC_BASE = work/_resolved
_FETCH_PREREQ = work/.extract-fp
# fetch-root-include-req: the resolved work tree's own root is on the
# include search path, so a nested SRCS= entry (Dear ImGui's own
# backends/*.cpp, #include-ing "imgui.h" from the tree root) compiles
# without a hand-written mk/ hook -- found in real use: it only ever
# worked by accident, because an EARLIER build had already staged
# imgui.h into the framework's own public include dir, masking the gap
# on every incremental build after the first.
# @impl 0f87-6abe-3f03-19dd
CFLAGS   += -I${_IMPORT_WRKSRC:Q}
CXXFLAGS += -I${_IMPORT_WRKSRC:Q}
.else
_SRC_BASE = src
_FETCH_PREREQ =
.endif

# @impl 0f87-6a98-76ed-e260
.if ${TARGET} == "macos"
SHLIB_NAME     = lib${LIB}.${SHLIB_MAJOR}.dylib
SHLIB_LINK     = lib${LIB}.dylib
# @impl 0f87-6aa9-448d-537c -- @rpath, not a bare filename, so a matching
# consumer-side -Wl,-rpath (below, and in mk.prog.mk/mk.test.mk) can find it
_SHLIB_LDFLAGS = -dynamiclib -install_name @rpath/${SHLIB_NAME} -compatibility_version ${SHLIB_MAJOR} -current_version ${SHLIB_MAJOR}
# @impl 0f87-6a98-96de-331e
.elif ${TARGET} == "win"
# No "lib" prefix and no SONAME-style major-version suffix (neither is a
# Windows convention -- LIB= already strips a leading "lib" project-wide,
# so this falls out naturally); the toolchain-agnostic -shared/--out-implib
# flags below are translated per-toolchain (msvc-cc-wrapper.sh for
# TOOLCHAIN=msvc, understood natively by Cygwin/mingw gcc or clang).
SHLIB_NAME     = ${LIB}.dll
SHLIB_LINK     = ${LIB}.dll
# (relative: LLVM's linker makes its temporary output by replacing every % in
# the name, so an output's path must not carry the directories above the module)
_SHLIB_LDFLAGS = -shared -Wl,--out-implib,${LIBDIR_LOCAL}/${LIB}.lib
# delay-load-default-by-library-req: the export list, for DATA marks and for
# GNU ld's delay-import library. Under MSVC, msvc-cc-wrapper.sh writes the same
# file when it generates the export list.
.  if ${_DELAYLOAD_KIND} == "lld" || ${_DELAYLOAD_KIND} == "gnu"
_SHLIB_LDFLAGS += -Wl,--output-def,${OBJDIR}/${LIB}.def
.  endif
.else
SHLIB_NAME     = lib${LIB}.so.${SHLIB_MAJOR}
SHLIB_LINK     = lib${LIB}.so
_SHLIB_LDFLAGS = -shared -Wl,-soname,${SHLIB_NAME}
.endif

.if ${TARGET} == "win"
STATIC_NAME = ${LIB}.lib
.else
STATIC_NAME = lib${LIB}.a
.endif

# Relative to the module directory (module-rules-relative-targets-req).
# @impl 0f87-6af0-8ab0-6f2f
# What yacc and lex write is made before anything compiles (see all: below): a
# scanner includes the header the grammar generates, which nothing declares, and
# under -j only this orders them (parallel-build-equals-serial-req).
# @impl 0f87-6b30-ce7d-ded7
_GEN_SRCS =
.for _s in ${SRCS:M*.y} ${SRCS:M*.l}
_GEN_SRCS += ${OBJDIR}/${_s:R}.c
.endfor

OBJS =
.for _s in ${SRCS}
OBJS += ${OBJDIR}/${_s:R}.o
.endfor
# mk.qt.mk: moc_*.o and qrc_*.o join the library; every object waits for the
# generated ui_*.h headers. The objects are position independent like the rest
# (_QT_PIC, read by the compile rule in mk.qt.mk).
# @impl 0f87-6b19-e122-2aea
_QT_PIC = -fPIC
.if defined(_QT_OBJS)
.  if !empty(_QT_UI_HDRS)
${OBJS}: ${_QT_UI_HDRS}
.  endif
OBJS += ${_QT_OBJS}
.endif

_create_dirs:
	@mkdir -p ${_OBJDIR:Q} ${_LIBOUT_DIR:Q} ${.CURDIR:Q}/${INCDIR_LOCAL}
	@rm -f ${_FWDIR:Q}/${BUILD_ROOT}/.skipped/${LIB}
# header-only-import-in-libs-req: a header-only import says so, for the modules
# whose LIBS= names it (mk.searchpaths.mk); any other module takes it back.
# @impl 0f87-6b19-7a31-3030
.if ${IMPORT_LIB:U} == "none"
	@mkdir -p ${_FWDIR:Q}/${BUILD_ROOT}/.header-only && : > ${_FWDIR:Q}/${BUILD_ROOT}/.header-only/${LIB}
.else
	@rm -f ${_FWDIR:Q}/${BUILD_ROOT}/.header-only/${LIB}
.endif

# nested-srcs-objdir-req: each compile rule below mkdir -p's its own
# ${.TARGET:H} (the object's own subdirectory, from a nested SRCS=
# entry like backends/foo.cpp) before invoking the compiler -- found
# empirically that a fetched module's own re-extraction (_fetch_import:'s
# rm -rf/mkdir -p ${_OBJDIR}) only recreates the TOP-LEVEL object dir,
# clearing a subdirectory an external hook had already created, so a
# multi-directory fetched source (Dear ImGui, with backend sources under
# backends/) failed to compile on a first build.
# @impl 0f87-6aba-a54a-f741
.for _s in ${SRCS}
.  if ${_s:E} == "c"
${OBJDIR}/${_s:R}.o: ${_FETCH_PREREQ} ${_SRC_BASE}/${_s} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${CC} ${CFLAGS} ${_DEP_CFLAGS} ${_DEP_CFLAGS:D-MF ${OBJDIR}/${_s:R}.d} -fPIC -c ${_SRC_BASE:Q}/${_s} -o ${.TARGET}
.  elif !empty(_CXX_EXTS:M${_s:E})
${OBJDIR}/${_s:R}.o: ${_FETCH_PREREQ} ${_SRC_BASE}/${_s} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${CXX} ${CXXFLAGS} ${_DEP_CFLAGS} ${_DEP_CFLAGS:D-MF ${OBJDIR}/${_s:R}.d} -fPIC -c ${_SRC_BASE:Q}/${_s} -o ${.TARGET}
.  elif ${_s:E} == "y"
${OBJDIR}/${_s:R}.c: ${_FETCH_PREREQ} ${_SRC_BASE}/${_s}
	@mkdir -p ${.TARGET:H}
	${YACC} ${YFLAGS} -d -o ${.TARGET} ${_SRC_BASE:Q}/${_s}
	@if [ -f y.tab.h ]; then mv y.tab.h ${OBJDIR}/${_s:R}.h; fi
	@mkdir -p ${.CURDIR:Q}/${INCDIR_LOCAL}
	@if [ -f ${_OBJDIR:Q}/${_s:R}.h ]; then cp -f ${_OBJDIR:Q}/${_s:R}.h ${.CURDIR:Q}/${INCDIR_LOCAL}/; fi
${OBJDIR}/${_s:R}.o: ${OBJDIR}/${_s:R}.c ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${CC} ${CFLAGS} ${_DEP_CFLAGS} ${_DEP_CFLAGS:D-MF ${OBJDIR}/${_s:R}.d} -fPIC -c ${OBJDIR}/${_s:R}.c -o ${.TARGET}
.  elif ${_s:E} == "l"
${OBJDIR}/${_s:R}.c: ${_FETCH_PREREQ} ${_SRC_BASE}/${_s}
	@mkdir -p ${.TARGET:H}
	${LEX} ${LFLAGS} -o ${.TARGET} ${_SRC_BASE:Q}/${_s}
${OBJDIR}/${_s:R}.o: ${OBJDIR}/${_s:R}.c ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${CC} ${CFLAGS} ${_DEP_CFLAGS} ${_DEP_CFLAGS:D-MF ${OBJDIR}/${_s:R}.d} -fPIC -c ${OBJDIR}/${_s:R}.c -o ${.TARGET}
.  endif
# header-dependency-tracking-req: see mk.prog.mk's identical comment.
.  if exists(${_OBJDIR}/${_s:R}.d)
.    include "${_OBJDIR}/${_s:R}.d"
.  endif
.endfor

.if ${_IMPORT_KIND:Uno} == "source"
# fetch-import-source-req: an ordinary compiled-library build (SHLIB_NAME/
# STATIC_NAME from OBJS, exactly like a non-IMPORT= module), plus header
# staging from the resolved fetched tree instead of INCL=/generated
# headers. noop-rebuild-fix-req: _fetch_import is listed explicitly
# here (not just via _FETCH_PREREQ on each .o: rule) so it's guaranteed
# to run -- and so work/.extract-fp exists -- before any .o:'s own
# dependency chain is evaluated; all: is itself .PHONY, so a phony
# prerequisite here costs nothing extra.
.  if ${LIB_SHARED} == "YES"
# .WAIT: each step needs the one before it under -j too; the objects of one
# module still compile in parallel (parallel-build-equals-serial-req).
# @impl 0f87-6b30-ce7d-ded7
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT _fetch_import .WAIT ${_GEN_SRCS} .WAIT ${LIBDIR_LOCAL}/${SHLIB_NAME} .WAIT _stage_fetch_headers _write_linkdeps
	@:
.  else
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT _fetch_import .WAIT ${_GEN_SRCS} .WAIT ${LIBDIR_LOCAL}/${STATIC_NAME} .WAIT _stage_fetch_headers _write_linkdeps
	@:
.  endif
.elif ${_IMPORT_KIND:Uno} == "source-build"
# fetch-build-req: the extracted (+patched) source is built by its OWN
# upstream build system (_fetch_build:, after _fetch_import:) and
# installed into a module-local prefix, then staged exactly like a
# fetch-bin: import -- no SRCS=/OBJS=/compile step of Bmake It's own.
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT _fetch_import .WAIT _fetch_build .WAIT _stage_import .WAIT _write_linkdeps
	@:
.elif !empty(IMPORT)
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT _fetch_import .WAIT _stage_import .WAIT _write_linkdeps
	@:
.elif ${LIB_SHARED} == "YES"
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT ${_GEN_SRCS} .WAIT ${LIBDIR_LOCAL}/${SHLIB_NAME} .WAIT _promote_incl _write_linkdeps
	@:
.else
all: _check_inputs_hash _create_dirs .WAIT _create_prereq_links .WAIT ${_GEN_SRCS} .WAIT ${LIBDIR_LOCAL}/${STATIC_NAME} .WAIT _promote_incl _write_linkdeps
	@:
.endif

# import-link-transitivity-req: this module's OWN flattened direct link
# deps -- an imported library's is _IMPORT_LIBS (pkg-config's own
# --libs --static, already the correct transitive set for that package)
# minus its own self -l${LIB}/-L<owndir> tokens; a compiled library's is
# its own LIBS=, computed the SAME way the consumer-side loop above
# does (into a dedicated variable, not by filtering the shared LDFLAGS
# pot, which also holds unrelated things like -Wl,-rpath, entries) --
# recursive by construction: build order guarantees a dependency's own
# .linkdeps already exists by the time this runs.
# @impl 0f87-6ab5-8e46-cfb1
# fetch-import-source-req: a source-fetched (compiled) module is an
# ORDINARY compiled module for linkdeps purposes too -- its own LIBS=
# (unchanged mechanism), not _IMPORT_LIBS (undefined for the source
# kind; there is no prebuilt artifact to derive link flags from).
.if !empty(IMPORT) && ${_IMPORT_KIND:Uno} != "source"
_OWN_LINKDEPS = ${_IMPORT_LIBS:N-l${LIB}:N${:U-L${_IMPORT_LIBDIR}:Q:Q}}
.else
_OWN_LINKDEPS =
.  for _l in ${_LIBS_LINK}
# transitive-linkdeps-missing-L-fix-req: the resolved -L<dir> (link
# time) AND -Wl,-rpath,<dir> (run time, shared libs only -- no rpath
# concept on Windows) travel alongside -l<name>, not just the bare name
# -- a .linkdeps consumer that doesn't *also* happen to put this
# library's own directory on its search path some other way (e.g. by
# listing the same framework in its own PREREQS=) would otherwise link
# only by accident, and even then dyld/ld.so still couldn't LOAD a
# shared lib found only this transitively (confirmed empirically:
# fixing just -L produces a binary that links but dyld can't find at
# run time). _LIB_FILE.${_l} is already resolved above for the
# relink-on-libs-change fix; its own dirname is exactly this directory.
# @impl 0f87-6abe-3f27-cde6
.    if !empty(_LIB_FILE.${_l})
_OWN_LINKDEPS += -L${_LIB_FILE_DIR.${_l}:Q}
.      if ${TARGET} != "win"
_OWN_LINKDEPS += -Wl,-rpath,${_LIB_FILE_DIR.${_l}:Q}
.      endif
.    endif
_OWN_LINKDEPS += -l${_l}
.    for _d in ${_LIB_SEARCH_DIRS}
.      if exists(${_d:${_BMK_DEC}}/lib${_l}.linkdeps)
_OWN_LINKDEPS += ${_LINKDEPS.${_l}}
.      endif
.    endfor
.  endfor
# static-lib-openmp-linkdeps-req: a compiled library built with OPENMP=yes
# also records the OpenMP runtime it needs -- a static library has no
# dependency info of its own, so the consumer must link the runtime. Only
# the compiled branch: an imported library's own -l list already is the
# right transitive set.
# @impl 0f87-6ac1-0a1e-0831
_OWN_LINKDEPS += ${_OPENMP_LDFLAGS}
# A library built with QT_MODULES= records the Qt libraries it needs, for the
# same reason: a static library carries no dependency information of its own, and
# a module that links it would otherwise stop at undefined Qt symbols.
# @impl 0f87-6b19-e122-2aea
_OWN_LINKDEPS += ${_QT_LIBS:U}
.endif

# Translations (.ts to .qm), as for a program: made by `all`.
.if defined(_QT_QMS) && !empty(_QT_QMS)
all: ${_QT_QMS}
.endif

# repeated-messages-fix-req: "built ..." is printed by the recipe that
# actually archives/links (not by all:, which runs on every visit), so a
# visit that rebuilt nothing says nothing.
.if ${_IMPORT_KIND:Uno} == "source"
_BUILT_NOTE = (fetched: ${_IMPORT_SOURCE})
.else
_BUILT_NOTE =
.endif

# linkdeps-write-idempotent-req: _write_linkdeps is .PHONY (runs on every
# all: evaluation), so an unconditional write bumped the file's mtime on
# every visit and fed every downstream copy-up pass. Write only when the
# computed content differs from what is already on disk.
# @impl 0f87-6abe-8e68-fc89
_write_linkdeps:
	@_new="${_OWN_LINKDEPS}"; \
	if [ -f ${_LIBOUT_DIR:Q}/lib${LIB}.linkdeps ] && [ "$$(cat ${_LIBOUT_DIR:Q}/lib${LIB}.linkdeps)" = "$$_new" ]; then \
		exit 0; \
	fi; \
	printf '%s\n' "$$_new" > ${_LIBOUT_DIR:Q}/lib${LIB}.linkdeps

# delay-load-default-by-library-req: what a module linking this library reads
# (mk.delayload.mk). Written after the DLL exists, and rewritten only on a
# change: a consumer relinks when it does. An imported DLL is found under the
# names _stage_import stages, with nothing known about its data exports.
# @impl 7854-6ae5-cb17-4ec0
.if ${DELAYLOAD} == "yes" && empty(IMPORT) && ${LIB_SHARED:Uno} != "YES"
.  error "DELAYLOAD=yes on the static library ${LIB}: only a shared library can be delay-loaded -- set LIB_SHARED=YES, or remove DELAYLOAD"
.endif
.if ${_DELAYLOAD_KIND} != "none"
_write_linkdeps: _write_delayload
.  if !empty(IMPORT) && ${_IMPORT_KIND:Uno} != "source"
_write_delayload: _stage_import
.  elif ${LIB_SHARED:Uno} == "YES"
_write_delayload: ${LIBDIR_LOCAL}/${SHLIB_NAME}
.  endif
_write_delayload:
	@_dll=-; _data=?; _def=${_OBJDIR:Q}/${LIB}.def; \
	for _f in ${_LIBOUT_DIR:Q}/${LIB}.dll ${_LIBOUT_DIR:Q}/lib${LIB}*.dll; do \
		if [ -f "$$_f" ]; then _dll=$$(basename "$$_f"); break; fi; \
	done; \
	if [ "$$_dll" = - ]; then \
		for _f in ${_LIBOUT_DIR:Q}/lib${LIB}.dll.a ${_LIBOUT_DIR:Q}/${LIB}.lib ${_LIBOUT_DIR:Q}/lib${LIB}.a; do \
			[ -f "$$_f" ] || continue; \
			${_WIN_DLL_OF}; \
			[ -n "$$_n" ] && { _dll=$$_n; break; }; \
		done; \
	fi; \
	if [ -f "$$_def" ]; then \
		_data=0; \
		if grep -Eq '[[:space:]]DATA([[:space:]]|$$)' "$$_def"; then _data=1; fi; \
	fi; \
	if [ "${DELAYLOAD}" = yes ]; then \
		if [ "$$_dll" = - ]; then echo "error: DELAYLOAD=yes on ${LIB}: it has no DLL in ${_LIBOUT_DIR}, and only a DLL can be delay-loaded" >&2; exit 1; fi; \
		if [ "$$_data" = 1 ]; then echo "error: DELAYLOAD=yes on ${LIB}: $$_dll exports data, and a DLL that exports data cannot be delay-loaded -- exports marked DATA in $$_def" >&2; exit 1; fi; \
	fi; \
	_new="${DELAYLOAD} $$_dll $$_data"; \
	if [ -f ${_LIBOUT_DIR:Q}/lib${LIB}.delayload ] && [ "$$(cat ${_LIBOUT_DIR:Q}/lib${LIB}.delayload)" = "$$_new" ]; then \
		exit 0; \
	fi; \
	echo "$$_new" > ${_LIBOUT_DIR:Q}/lib${LIB}.delayload
.PHONY: _write_delayload
.endif

# import-staging-req: only IMPORT_HEADERS= is staged (never the whole
# resolved include dir -- that would leak every unrelated package under
# it and defeat PREREQS=-based visibility), copied (not symlinked, D6)
# into the same destination promoted generated headers already use.
# lib${LIB}.* is copied into this module's own build/<KEY>/lib/, exactly
# where a compiled library's own AR/link recipe would have written it --
# so LIBS=<lib> in a consumer needs no changes at all (import-staging-req).
# Every lib${LIB}.* entry is classified by its OWN basename (not by the
# search extension, since macOS puts the version before the extension --
# libfoo.34.dylib -- while ELF puts it after -- libfoo.so.34 -- so an
# extension-anchored glob misses the macOS form entirely): a symlink is
# followed to its real underlying file (relative or absolute target,
# possibly multiple hops) and recreated fresh as a same-directory
# relative symlink pointing at that file's basename, never copied
# verbatim -- copying a real prefix's symlink as-is either goes dangling
# (its target's name doesn't match the glob that found it) or leaks an
# absolute path back into the original install, both observed producing
# broken dylib symlinks in staged builds against real macOS packages
# (PDAL/GDAL/GLFW) before this fix (import-staging-broken-dylib-symlinks-obs).
# @impl 0f87-6ab5-8aa6-c2d0
# @impl 0f87-6ab6-60c6-d25a
# import-staging-idempotent-req: one shell block, guarded by a
# fingerprint of everything that determines WHAT gets staged (IMPORT=,
# IMPORT_HEADERS=, IMPORT_LIB=, and the resolved source/cflags/libdir),
# stored in ${BUILD_ROOT}/.stage-fp (under the build root so `bmake clean` discards it together with the staged outputs it vouches for) -- same idiom _fetch_import: already uses.
# _stage_import is .PHONY and listed directly under all:, so it was
# re-running its whole body (re-copying every header and lib, re-printing
# "imported"/"staged header(s)") on every all: evaluation -- up to 4
# times per build for one imported module (workspace all+copy-up x
# framework all+copy-up). An unchanged fingerprint now exits silently
# before any copy or print. The IMPORT_HEADERS= loop is a shell `for`,
# not a bmake .for, precisely so the whole body is ONE script and the
# early exit actually skips everything (each .for iteration would be its
# own recipe line, which an `exit 0` could not short-circuit).
# import-headers-glob-req: an entry containing a shell glob
# metacharacter (*, ?, [...]) stages every match, not just one exact
# name/directory -- found in real use (GDAL installs ~150 loose headers
# directly in its includedir, no per-package subdirectory to stage
# wholesale the way IMPORT_HEADERS= already could; a real project had
# to hand-list the 49 it actually used). A plain, glob-free entry
# behaves exactly as before: the shell's own glob expansion leaves a
# non-matching literal pattern untouched, so `[ -e ... ]` on it
# correctly reports "not found" the same way it always has.
# @impl 0f87-6abe-3f41-3d0f
# staging-symlink-chain-real-file-req: when the symlink chain ends at a
# real file in ANOTHER directory (a distro's libfoo.so -> libfoo.so.3 ->
# libfoo.so.3.3 -> /usr/lib/<triple>/libfoo.so.3.3), that file is copied
# into the staged lib dir ONCE under its own name and every other name is
# a relative link to it. Linking the real file's own name to itself (what
# this did before, when the real file was never copied because it matched
# no glob in the resolved libdir) produced libfoo.so.3.3 -> libfoo.so.3.3,
# a loop, and "prerequisite library ... has not been built yet".
# @impl 0f87-6ac0-c275-8658
# import-lib-none-quiet-req: no message for IMPORT_LIB=none -- not staging a
# library is exactly what it declared (the message was misleading on Linux).
# @impl 0f87-6ac1-0a1e-546e
# @impl 0f87-6abe-8e68-741b
# The library files staged: lib<LIB>.* everywhere; under TOOLCHAIN=msvc also
# <LIB>.lib (static or import library) and <LIB>.dll, the names link.exe
# looks for and MSVC output carries (cases 47, 56 ... found none, 2026-10-27).
# @impl 0f87-6a9a-b51c-b267
# A package's files may be read-only (FreeBSD's base libraries are) and the copies
# keep that mode: each file is copied once, over what an earlier staging left, and
# a refused copy stops the staging.
# @impl 0f87-6b31-231e-579c
_IMPORT_LIB_GLOBS = lib${LIB}.*
_IMPORT_LIB_NAMES = lib${LIB}.a, lib${LIB}.dll.a, lib${LIB}.so*, lib${LIB}.dylib
_IMPORT_LIB_MSVC_CASE = *.a
.if ${_BMK_MSVC_ABI} == "yes"
_IMPORT_LIB_GLOBS += ${LIB}.lib ${LIB}.dll
_IMPORT_LIB_NAMES := ${LIB}.lib, ${LIB}.dll, ${_IMPORT_LIB_NAMES}
_IMPORT_LIB_MSVC_CASE = *.lib|*.dll
.endif
# staging-skip-checks-outputs-req: an unchanged fingerprint vouches for the
# staging's INPUTS only. Each staging also records the files it produced
# (.stage-out, .stage-fetch-out beside its fingerprint), and is skipped only
# while every one of them is still there -- the framework's build/<key>/
# include/ recreated without them (the module's fingerprint surviving)
# skipped staging and broke every consumer's compile with no word why
# (libglfw's headers, imgui, 2026-10-27). _STAGE_OUT_CHECK sets _miss to the
# first missing file, "-" when there is no record yet, empty when all exist.
# @impl 7854-6ae0-bffd-a6d8
_STAGE_OUT_CHECK = _miss=""; if [ -f "$$_out" ]; then while IFS= read -r _o; do [ -e "$$_o" ] || [ -L "$$_o" ] || { _miss=$$_o; break; }; done < "$$_out"; else _miss=-; fi
# import-dll-staged-req: on Windows the import library matches the names above,
# and its DLL often does not: CMake on Cygwin writes cygfoo.dll beside libfoo.dll.a,
# a mingw-w64 package keeps libfoo-1.dll in bin/. The program then linked and could
# not start (cases 64, 69, CI, 2026-11-02). The import library names its DLL: it is
# staged too, and if it is in neither directory the build says so. _WIN_DLL_OF sets
# _n to the DLL $$_f imports from, empty for a static library.
# @impl 7854-6ae9-07c4-5af8
.if ${_BMK_MSVC_ABI} == "yes"
_WIN_DLL_OF = _n=$$(PATH="${BMK_MSVC_BIN:U}:$$PATH" dumpbin.exe /nologo /headers "$$(cygpath -w "$$_f")" 2>/dev/null | tr -d '\r' | sed -n 's/^ *DLL name *: *//p' | head -1)
.else
_WIN_DLL_OF = _n=""; for _t in ${_MINGW_TRIPLE:U}-dlltool dlltool llvm-dlltool; do if command -v "$$_t" >/dev/null 2>&1; then _n=$$("$$_t" -I "$$_f" 2>/dev/null | head -1); break; fi; done
.endif
_IMPORT_STAGE_DLL =
.if ${TARGET} == "win"
_IMPORT_STAGE_DLL = for _f in "${_IMPORT_LIBDIR}/lib${LIB}.dll.a" "${_IMPORT_LIBDIR}/${LIB}.lib" "${_IMPORT_LIBDIR}/lib${LIB}.a"; do \
			[ -f "$$_f" ] || continue; \
			${_WIN_DLL_OF}; \
			[ -n "$$_n" ] || continue; \
			_dll=""; \
			for _d in "${_IMPORT_LIBDIR}" "${_IMPORT_LIBDIR}/../bin"; do \
				if [ -f "$$_d/$$_n" ]; then _dll=$$_d/$$_n; break; fi; \
			done; \
			if [ -n "$$_dll" ]; then \
				rm -f "${_LIBOUT_DIR}/$$_n"; cp -p "$$_dll" "${_LIBOUT_DIR}/$$_n" || exit 1; echo "${_LIBOUT_DIR}/$$_n" >> "$$_out.tmp"; \
			else \
				echo "note: IMPORT=${IMPORT}: $$(basename "$$_f") needs $$_n, which is neither in ${_IMPORT_LIBDIR} nor in ../bin: a program linking ${LIB} needs it on PATH to start"; \
			fi; \
			break; \
		done;
.endif
_stage_import:
	@mkdir -p ${_FWDIR:Q}/${BUILD_ROOT}/include ${_LIBOUT_DIR:Q}; \
	_fp=$$(printf '%s' "IMPORT=${IMPORT} HEADERS=${IMPORT_HEADERS} LIB=${IMPORT_LIB} SRC=${_IMPORT_SOURCE} CFLAGS=${_IMPORT_CFLAGS} INCDIR=${_IMPORT_INCDIR:U} LIBDIR=${_IMPORT_LIBDIR}" | cksum); \
	_out=${.CURDIR:Q}/${BUILD_ROOT}/.stage-out; \
	if [ -f ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fp ] && [ "$$(cat ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fp)" = "$$_fp" ]; then \
		${_STAGE_OUT_CHECK}; \
		[ -n "$$_miss" ] || exit 0; \
		[ "$$_miss" = - ] || echo "===> IMPORT=${IMPORT}: staged $$_miss is gone (the import itself is unchanged) -- staging again"; \
	fi; \
	: > "$$_out.tmp"; \
	echo "===> IMPORT=${IMPORT}: resolved via ${_IMPORT_SOURCE}"; \
	for _h in ${IMPORT_HEADERS}; do \
		_found=no; \
		for _d in ${_IMPORT_CFLAGS:M-I*:S/-I//} ${_IMPORT_INCDIR:U:Q}; do \
			_matched=no; \
			for _f in "$$_d"/$$_h; do \
				if [ -e "$$_f" ]; then \
					cp -af "$$_f" ${_FWDIR:Q}/${BUILD_ROOT}/include/ || exit 1; \
					echo ${_FWDIR:Q}/${BUILD_ROOT}/include/"$$(basename "$$_f")" >> "$$_out.tmp"; \
					_matched=yes; \
				fi; \
			done; \
			if [ "$$_matched" = yes ]; then \
				echo "===> staged header(s) $$_h from $$_d"; \
				_found=yes; \
				break; \
			fi; \
		done; \
		if [ "$$_found" = no ]; then \
			echo "error: IMPORT_HEADERS=$$_h: not found under any resolved include dir (${_IMPORT_CFLAGS:M-I*:S/-I//} ${_IMPORT_INCDIR:U})" >&2; \
			exit 1; \
		fi; \
	done; \
	if [ -z "${_IMPORT_LIBDIR}" ]; then \
		if [ "${IMPORT_LIB}" != none ]; then \
			echo "===> IMPORT=${IMPORT}: no resolved library directory (env/hook CFLAGS+LIBS mode) -- skipping lib${LIB}.* staging; consumers relying on LIBS=${LIB} need _PREFIX-style resolution instead" >&2; \
		fi; \
	else \
		_found=no; _copied=""; \
		for _f in ${_IMPORT_LIB_GLOBS:@g@"${_IMPORT_LIBDIR}"/${g}@}; do \
			[ -e "$$_f" ] || continue; \
			_base=$$(basename "$$_f"); \
			case "$$_base" in \
				*.a|*.so|*.so.*|*.dylib|${_IMPORT_LIB_MSVC_CASE}) ;; \
				*) continue ;; \
			esac; \
			_found=yes; \
			if [ -L "$$_f" ]; then \
				_real=$$_f; \
				while [ -L "$$_real" ]; do \
					_target=$$(readlink "$$_real"); \
					case "$$_target" in \
						/*) _real=$$_target ;; \
						*) _real=$$(dirname "$$_real")/$$_target ;; \
					esac; \
				done; \
				if [ -f "$$_real" ]; then \
					_rb=$$(basename "$$_real"); \
					case " $$_copied " in \
						*" $$_rb "*) ;; \
						*) rm -f "${_LIBOUT_DIR}/$$_rb"; cp -p "$$_real" "${_LIBOUT_DIR}/$$_rb" || exit 1; _copied="$$_copied $$_rb"; echo "${_LIBOUT_DIR}/$$_rb" >> "$$_out.tmp" ;; \
					esac; \
					if [ "$$_base" != "$$_rb" ]; then ln -sf "$$_rb" "${_LIBOUT_DIR}/$$_base"; echo "${_LIBOUT_DIR}/$$_base" >> "$$_out.tmp"; fi; \
				fi; \
			else \
				case " $$_copied " in \
					*" $$_base "*) ;; \
					*) rm -f "${_LIBOUT_DIR}/$$_base"; cp -a "$$_f" "${_LIBOUT_DIR}/$$_base" || exit 1; _copied="$$_copied $$_base"; echo "${_LIBOUT_DIR}/$$_base" >> "$$_out.tmp" ;; \
				esac; \
			fi; \
		done; \
		if [ "$$_found" = no ]; then \
			echo "error: IMPORT=${IMPORT}: no library file for ${LIB} (${_IMPORT_LIB_NAMES}) in resolved libdir ${_IMPORT_LIBDIR}" >&2; \
			exit 1; \
		fi; \
		${_IMPORT_STAGE_DLL} \
	fi; \
	mv "$$_out.tmp" "$$_out"; \
	echo "$$_fp" > ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fp; \
	echo "===> imported ${LIB} (${_IMPORT_SOURCE})"

# fetch-import-source-req/fetch-import-binary-req/fetch-distinfo-
# checksum-req/fetch-cache-never-committed-req (26-fetched-external-
# sources.md): fetch, verify (SHA-256 against the committed distinfo,
# not this project's own cksum -- a materially weaker guarantee, wrong
# tool for verifying untrusted downloaded content), extract, and patch
# a distfile. distfiles/ (the raw download) and work/ (the extraction,
# including the fixed work/_resolved/ this module's own SRCS=/staging
# read from) are per-module, gitignored, never committed -- only this
# recipe, FETCH_URL=/FETCH_PATCHES=, and the committed distinfo/patches/
# themselves are. A no-op for every IMPORT= kind except fetch:/fetch-bin:
# (always a prerequisite of all: regardless of kind, simplest to keep
# one shared entry point rather than conditionally omitting it).
# Idempotent via a fingerprint marker (work/.extract-fp): re-fetches/
# re-extracts/re-patches only when FETCH_URL=/FETCH_PATCHES= actually
# changed, and clears ${_OBJDIR} on a genuine re-extraction so a stale
# .o can never survive a source change via an mtime race against a
# distfile's own (possibly old) embedded timestamps.
# @impl 0f87-6ab6-4fe1-98d2
# fetch-failure-explained-req: each failed URL is reported with the
# downloader's resolved path, its exit status and its own message, and the
# final error lists every attempt -- "could not fetch any of: <url>" alone
# hid a curl that could not even write its output file (2026-10-15).
# @impl 7854-6ad0-c2db-7d3a
# fetch-native-windows-curl-req: on Cygwin without Cygwin's own curl,
# `curl` is Windows' system32 curl.exe, which cannot open a /cygdrive/...
# path (exit 23). A curl outside Cygwin's own /usr, /bin gets its output
# path through cygpath -w.
# @impl 7854-6ad0-c3e9-e7c9
# fetch-pipeline-steps-checked-req: sha256sum/unzip/tar/patch are each
# checked for before use and their result checked after -- a missing unzip
# once "extracted" nothing, said so, and cached it (2026-10-15).
# @impl 7854-6ad0-c2db-ec05
# @impl 0f87-6ad7-1f32-4d7a
# file:// URLs are copied (cp), never handed to a downloader: NetBSD's ftp(1) cannot
# fetch one ("ftp_strdup: called with NULL argument", empty output) and a machine with
# no curl/wget has nothing else. @impl 0f87-6ad7-1f32-4d7a
# FETCH_URL= is a list of URLs, so a space cannot be in one: a directory with a space,
# an apostrophe or a hash in its path is written in a file:// URL the way names are
# written elsewhere (%20, %27, %23, ...), and decoded here (bmk_dec).
_fetch_import:
.if ${_IMPORT_KIND:Uno} != "source" && ${_IMPORT_KIND:Uno} != "binary" && ${_IMPORT_KIND:Uno} != "source-build"
	@:
.else
	@mkdir -p ${.CURDIR:Q}/distfiles ${.CURDIR:Q}/work
	@. ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; \
	_fp=$$(printf '%s' "URL=${FETCH_URL} PATCHES=${FETCH_PATCHES}" | cksum); \
	if [ -f ${.CURDIR:Q}/work/.extract-fp ] && [ -d ${.CURDIR:Q}/work/_resolved ] && [ "$$(cat ${.CURDIR:Q}/work/.extract-fp)" = "$$_fp" ]; then \
		exit 0; \
	fi; \
	_basename=""; _failed=""; \
	for _url in ${FETCH_URL}; do \
		_base=$$(basename "$$_url"); \
		_dist=${.CURDIR:Q}/distfiles/$$_base; \
		if [ ! -f "$$_dist" ]; then \
			echo "===> fetching $$_url"; \
			_out="$$_dist.tmp"; \
			if case "$$_url" in file://*) true ;; *) false ;; esac; then \
				_dl=cp; _lpath="$$(bmk_dec "$${_url#file://}")"; \
				case "$$_lpath" in localhost/*) _lpath="/$${_lpath#localhost/}" ;; esac; \
				case "$$_lpath" in /[A-Za-z]:*) _lpath="$${_lpath#/}" ;; esac; \
				if _msg=$$(cp "$$_lpath" "$$_out" 2>&1); then _rc=0; else _rc=$$?; fi; \
			elif _dl=$$(command -v curl 2>/dev/null); then \
				case "$$_dl" in \
				/usr/*|/bin/*) ;; \
				*) if command -v cygpath >/dev/null 2>&1; then _out=$$(cygpath -w "$$_dist.tmp"); fi ;; \
				esac; \
				if _msg=$$(curl -fsSL -o "$$_out" "$$_url" 2>&1); then _rc=0; else _rc=$$?; fi; \
			elif _dl=$$(command -v wget 2>/dev/null); then \
				if _msg=$$(wget -nv -O "$$_out" "$$_url" 2>&1); then _rc=0; else _rc=$$?; fi; \
			elif case "$$(uname -s)" in \
				FreeBSD|DragonFly) _dl=$$(command -v fetch 2>/dev/null); _dlq=-q ;; \
				NetBSD|OpenBSD) _dl=$$(command -v ftp 2>/dev/null); _dlq= ;; \
				*) _dl= ;; \
				esac; [ -n "$$_dl" ]; then \
				if _msg=$$("$$_dl" $$_dlq -o "$$_out" "$$_url" 2>&1); then _rc=0; else _rc=$$?; fi; \
			else \
				echo "error: IMPORT=${IMPORT}: cannot fetch $$_url -- none of curl, wget or this system's own fetcher (fetch on FreeBSD, ftp on NetBSD/OpenBSD) is on PATH" >&2; exit 1; \
			fi; \
			if [ "$$_rc" != 0 ]; then \
				rm -f "$$_dist.tmp"; \
				_msg=$$(printf '%s' "$$_msg" | tr '\n' ' '); \
				echo "     $$_dl failed (exit $$_rc): $${_msg:-no message}" >&2; \
				_failed="$$_failed$$(printf '\n    %s\n      %s exited %s: %s' "$$_url" "$$_dl" "$$_rc" "$${_msg:-no message}")"; \
				continue; \
			fi; \
			mv "$$_dist.tmp" "$$_dist"; \
		fi; \
		_basename=$$_base; \
		break; \
	done; \
	if [ -z "$$_basename" ]; then \
		echo "error: IMPORT=${IMPORT}: could not fetch any FETCH_URL:$$_failed" >&2; \
		exit 1; \
	fi; \
	_dist=${.CURDIR:Q}/distfiles/$$_basename; \
	_distinfo=${.CURDIR:Q}/distinfo; \
	if [ ! -f "$$_distinfo" ]; then \
		echo "error: IMPORT=${IMPORT}: no distinfo file at $$_distinfo -- run whatever generates it (see 26-fetched-external-sources.md) before fetching" >&2; \
		exit 1; \
	fi; \
	_expected=$$(awk -v f="$$_basename" '$$1=="SHA256" && $$2=="(" f ")" {print $$4}' "$$_distinfo"); \
	if [ -z "$$_expected" ]; then \
		echo "error: IMPORT=${IMPORT}: no SHA256 entry for $$_basename in $$_distinfo" >&2; \
		exit 1; \
	fi; \
	_need() { command -v "$$1" >/dev/null 2>&1 || { echo "error: IMPORT=${IMPORT}: '$$1' is not installed, and is needed to $$2 -- install it via your host's package manager" >&2; exit 1; }; }; \
	if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then \
		echo "error: IMPORT=${IMPORT}: neither 'sha256sum' nor 'shasum' is installed, and one is needed to verify $$_basename against $$_distinfo" >&2; \
		exit 1; \
	fi; \
	_actual=$$( (sha256sum "$$_dist" 2>/dev/null || shasum -a 256 "$$_dist" 2>/dev/null) | awk '{print $$1}'); \
	if [ "$$_actual" != "$$_expected" ]; then \
		echo "error: IMPORT=${IMPORT}: checksum mismatch for $$_basename -- expected $$_expected, got $$_actual (corrupted download or distinfo out of date)" >&2; \
		rm -f "$$_dist"; \
		exit 1; \
	fi; \
	echo "===> verified $$_basename (sha256 ok)"; \
	rm -rf ${.CURDIR:Q}/work/_extracted ${.CURDIR:Q}/work/_resolved; \
	mkdir -p ${.CURDIR:Q}/work/_extracted; \
	case "$$_basename" in \
		*.zip) _need unzip "extract $$_basename"; \
			if unzip -q "$$_dist" -d ${.CURDIR:Q}/work/_extracted; then _rc=0; else _rc=$$?; fi; _x=unzip ;; \
		*) _need tar "extract $$_basename"; \
			if tar xf "$$_dist" -C ${.CURDIR:Q}/work/_extracted; then _rc=0; else _rc=$$?; fi; _x=tar ;; \
	esac; \
	if [ "$$_rc" != 0 ]; then \
		echo "error: IMPORT=${IMPORT}: $$_x could not extract $$_dist (exit $$_rc, its message is above)" >&2; \
		rm -rf ${.CURDIR:Q}/work/_extracted; \
		exit 1; \
	fi; \
	if [ -z "$$(find ${.CURDIR:Q}/work/_extracted -mindepth 1 -maxdepth 1)" ]; then \
		echo "error: IMPORT=${IMPORT}: extracting $$_dist with $$_x produced no files" >&2; \
		exit 1; \
	fi; \
	_n=$$(find ${.CURDIR:Q}/work/_extracted -mindepth 1 -maxdepth 1 | wc -l | tr -d ' '); \
	_only=$$(find ${.CURDIR:Q}/work/_extracted -mindepth 1 -maxdepth 1); \
	if [ "$$_n" = "1" ] && [ -d "$$_only" ]; then \
		_wrksrc=$$_only; \
	else \
		_wrksrc=${.CURDIR:Q}/work/_extracted; \
	fi; \
	cp -a "$$_wrksrc" ${.CURDIR:Q}/work/_resolved; \
	for _p in ${FETCH_PATCHES}; do \
		_need patch "apply FETCH_PATCHES= ($$_p)"; \
		echo "===> applying patch $$_p"; \
		patch -p1 -d ${.CURDIR:Q}/work/_resolved < ${.CURDIR:Q}/patches/$$_p || { \
			echo "error: IMPORT=${IMPORT}: patch $$_p failed to apply" >&2; exit 1; \
		}; \
	done; \
	rm -rf ${_OBJDIR:Q}; \
	mkdir -p ${_OBJDIR:Q}; \
	echo "$$_fp" > ${.CURDIR:Q}/work/.extract-fp; \
	echo "===> fetched+extracted $$_basename (${IMPORT})"
.endif

# fetch-build-req: when FETCH_BUILD= is set on an IMPORT=fetch: module,
# the extracted (+patched) source (_fetch_import: already ran as an
# earlier prerequisite) is built with its OWN upstream build system
# instead of Bmake It's SRCS= pipeline -- a hand-picked source list
# can't cope with a real autotools/CMake/Meson project. Named presets
# run a sensible default recipe into a module-local prefix
# (work/_install, via a scratch work/_build build directory for the
# out-of-tree cmake/meson presets); FETCH_BUILD=custom runs
# FETCH_BUILD_CMD= verbatim for anything else, with the source dir/
# build dir/install prefix exported as BMK_FETCH_SRCDIR/
# BMK_FETCH_BUILD_DIR/BMK_FETCH_INSTALL_PREFIX. Bmake It's own CC/CXX/
# CFLAGS/CXXFLAGS/LDFLAGS are forwarded as environment variables, so the
# upstream build uses the SAME compiler Bmake It is building with --
# correct for a native build under any preset; correct for a CROSS
# build only under autotools (CC/CXX already carry clang's --target=/
# --sysroot=, and --host=<triple> is derived from the same
# mk.toolchain.llvm.mk _CROSS_FLAGS) -- CMake's -DCMAKE_C_COMPILER=/
# Meson's compiler detection both want a bare executable path, so a
# cross build under FETCH_BUILD=cmake/meson silently loses the cross
# flags rather than erroring; a CMAKE_TOOLCHAIN_FILE/Meson cross-file
# generator is deferred, not implemented (26-fetched-external-sources.md).
# Cached via a fingerprint (work/.build-fp) over FETCH_BUILD=/
# FETCH_BUILD_ARGS=/FETCH_BUILD_CMD=/CC/CXX/CFLAGS/CXXFLAGS AND the
# extraction fingerprint itself, so a source or toolchain change forces
# a real rebuild but nothing else does -- upstream configure+build+
# install can be genuinely slow. Every -I/-L/-Wl,-rpath, path in CFLAGS/
# CXXFLAGS is realpath-normalized before hashing: confirmed (empirically)
# that a bare .CURDIR-derived path can be textually /var/folders/... in
# one bmake invocation and /private/var/folders/... (same real directory
# -- macOS's /tmp and /var are themselves symlinks into /private) in
# another, which otherwise made this fingerprint flap between two
# different values across the SAME unchanged build under a tmpdir-based
# test harness, defeating the cache. MAKEFLAGS/MAKELEVEL/MFLAGS/MAKE are
# unset before delegating -- inherited from the OUTER bmake process
# otherwise, and confirmed (empirically) to silently break CMake's own
# internal make/ninja invocation: `cmake --build` ran, printed nothing,
# and produced no build output at all, exactly the class of bug this
# project's own run-tests.sh harness already clears these same
# variables for when launching a nested bmake.
#
# fetch-build-forwarding-fix-req: this module's own fully-assembled
# LDFLAGS (accumulating -L/-l/-Wl,-rpath, entries for linking against
# SIBLING frameworks/prereqs -- meaningless, and found empirically
# actively harmful, to an INDEPENDENT upstream build) is never
# forwarded; only _TOOLCHAIN_LDFLAGS (a snapshot taken before any of
# that, right after mk.common.mk's own SANITIZE=/OPENMP= contributions)
# is. CMAKE_PREFIX_PATH (a sibling FETCH_BUILD= module's own install
# prefix, so find_package() can see it) and, on macOS,
# MACOSX_DEPLOYMENT_TARGET (so a fetched library never silently picks a
# different minimum OS version than this project's own native objects,
# which caused linker warnings) are also forwarded now.
# @impl 0f87-6ab6-6562-0f89
#
# fetch-cmake-mingw-output-req: mingw-w64 output gets a mingw-w64 library. Given
# only CC's first word, clang lost --target and CMake built a Cygwin DLL, which
# the mingw-w64 program crashed on loading (cases 64, 69, CI, 2026-11-02). A list
# keeps CC's arguments, and CMAKE_SYSTEM_NAME stops Cygwin's cmake configuring
# for Cygwin. The other cross builds still lose their flags, as said above.
# @impl 7854-6ae9-890f-2c28
_FETCH_CMAKE_COMPILERS = -DCMAKE_C_COMPILER="${CC:[1]}" -DCMAKE_CXX_COMPILER="${CXX:[1]}"
.if ${_BMK_WIN_MINGW:Uno} == "yes"
_FETCH_CMAKE_COMPILERS = -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_C_COMPILER="${CC:ts;}" -DCMAKE_CXX_COMPILER="${CXX:ts;}"
.endif
_fetch_build:
.if ${_IMPORT_KIND:Uno} != "source-build"
	@:
.else
	@_ct="${_CROSS_FLAGS:U:M--target=*:C/--target=//}"; \
	_modabs=${.CURDIR:Q}; \
	_qw() { case "$$1" in *[!A-Za-z0-9_./=:,+@%-]*) printf "'%s'" "$$(printf '%s' "$$1" | sed "s/'/'\\\\''/g")" ;; *) printf '%s' "$$1" ;; esac; }; \
	_absflags() { \
		eval "set -- $$1"; _o=""; \
		for _t in "$$@"; do \
			case "$$_t" in \
				-I[!/]*|-L[!/]*) _t="$${_t%"$${_t#-?}"}$$_modabs/$${_t#-?}" ;; \
			esac; \
			_o="$$_o $$(_qw "$$_t")"; \
		done; \
		printf '%s' "$$_o"; \
	}; \
	_normflags() { \
		_out=""; eval "set -- $$1"; \
		for _t in "$$@"; do \
			case "$$_t" in \
				-I/*|-L/*) \
					_p=$${_t#-?}; \
					_r=$$(realpath "$$_p" 2>/dev/null || printf '%s' "$$_p"); \
					_out="$$_out $${_t%%/*}$$_r" ;; \
				-Wl,-rpath,/*) \
					_p=$${_t#-Wl,-rpath,}; \
					_r=$$(realpath "$$_p" 2>/dev/null || printf '%s' "$$_p"); \
					_out="$$_out -Wl,-rpath,$$_r" ;; \
				*) _out="$$_out $$_t" ;; \
			esac; \
		done; \
		printf '%s' "$$_out"; \
	}; \
	_acflags=$$(_absflags "${CFLAGS}"); _acxxflags=$$(_absflags "${CXXFLAGS}"); _aldflags=$$(_absflags "${_TOOLCHAIN_LDFLAGS}"); \
	_ncflags=$$(_normflags "$$_acflags"); \
	_ncxxflags=$$(_normflags "$$_acxxflags"); \
	_ntoolchainldflags=$$(_normflags "$$_aldflags"); \
	_npfxpath=""; \
	for _pp in ${_FETCH_CMAKE_PREFIX_PATH:S/;/ /g}; do \
		_npfxpath="$$_npfxpath$$(realpath "$$_pp" 2>/dev/null || printf '%s' "$$_pp");"; \
	done; \
	_bcc=${CC:Q}; _bcxx=${CXX:Q}; \
	_bfp=$$(printf '%s' "BUILD=${FETCH_BUILD} ARGS=${FETCH_BUILD_ARGS} CMD=${FETCH_BUILD_CMD} CC=$$_bcc CXX=$$_bcxx CFLAGS=$$_ncflags CXXFLAGS=$$_ncxxflags LDFLAGS=$$_ntoolchainldflags PREFIXPATH=$$_npfxpath DEPLOY=${_FETCH_MACOS_MIN_VERSION:U} EXTRACT=$$(cat ${.CURDIR:Q}/work/.extract-fp 2>/dev/null)" | cksum); \
	if [ -f ${.CURDIR:Q}/work/.build-fp ] && [ "$$(cat ${.CURDIR:Q}/work/.build-fp)" = "$$_bfp" ]; then \
		exit 0; \
	fi; \
	_prefix=${_FETCH_INSTALL_PREFIX:Q}; \
	_builddir=${_FETCH_BUILD_DIR:Q}; \
	rm -rf "$$_prefix" "$$_builddir"; \
	mkdir -p "$$_prefix" "$$_builddir"; \
	_njobs=$$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1); \
	unset MAKEFLAGS MAKELEVEL MFLAGS MAKE 2>/dev/null || true; \
	export CC=${CC:Q} CXX=${CXX:Q} CFLAGS="$$_acflags" CXXFLAGS="$$_acxxflags" LDFLAGS="$$_aldflags"; \
	export CMAKE_PREFIX_PATH="${_FETCH_CMAKE_PREFIX_PATH}"; \
	_pcpath=""; \
	for _pp in ${_FETCH_CMAKE_PREFIX_PATH:S/;/ /g}; do _pcpath="$$_pcpath$$_pp/lib/pkgconfig:"; done; \
	[ -n "$$_pcpath" ] && export PKG_CONFIG_PATH="$$_pcpath$${PKG_CONFIG_PATH:-}"; \
	${_FETCH_DEPLOY_EXPORT} \
	case "${FETCH_BUILD}" in \
		autotools) \
			echo "===> FETCH_BUILD=autotools: configure && make && make install"; \
			_host=""; \
			[ -n "$$_ct" ] && _host="--host=$$_ct"; \
			( cd ${_IMPORT_WRKSRC:Q} && \
			  ./configure --prefix="$$_prefix" $$_host ${FETCH_BUILD_ARGS} && \
			  make -j"$$_njobs" && \
			  make install ) || { echo "error: IMPORT=${IMPORT}: autotools build failed" >&2; exit 1; }; \
			;; \
		cmake) \
			command -v cmake >/dev/null 2>&1 || { echo "error: IMPORT=${IMPORT}: FETCH_BUILD=cmake but cmake not found on PATH" >&2; exit 1; }; \
			echo "===> FETCH_BUILD=cmake: configure && build && install"; \
			( cmake -S ${_IMPORT_WRKSRC:Q} -B "$$_builddir" -DCMAKE_INSTALL_PREFIX="$$_prefix" \
				${_FETCH_CMAKE_COMPILERS} \
				-DCMAKE_PREFIX_PATH="${_FETCH_CMAKE_PREFIX_PATH}" \
				${FETCH_BUILD_ARGS} && \
			  cmake --build "$$_builddir" -j"$$_njobs" && \
			  cmake --install "$$_builddir" ) || { echo "error: IMPORT=${IMPORT}: cmake build failed" >&2; exit 1; }; \
			;; \
		meson) \
			command -v meson >/dev/null 2>&1 || { echo "error: IMPORT=${IMPORT}: FETCH_BUILD=meson but meson not found on PATH" >&2; exit 1; }; \
			echo "===> FETCH_BUILD=meson: setup && compile && install"; \
			( meson setup "$$_builddir" ${_IMPORT_WRKSRC:Q} --prefix="$$_prefix" ${FETCH_BUILD_ARGS} && \
			  meson compile -C "$$_builddir" && \
			  meson install -C "$$_builddir" ) || { echo "error: IMPORT=${IMPORT}: meson build failed" >&2; exit 1; }; \
			;; \
		custom) \
			if [ -z "${FETCH_BUILD_CMD}" ]; then \
				echo "error: IMPORT=${IMPORT}: FETCH_BUILD=custom requires FETCH_BUILD_CMD=" >&2; exit 1; \
			fi; \
			echo "===> FETCH_BUILD=custom: ${FETCH_BUILD_CMD}"; \
			( cd ${_IMPORT_WRKSRC:Q} && \
			  BMK_FETCH_SRCDIR=${_IMPORT_WRKSRC:Q} BMK_FETCH_BUILD_DIR="$$_builddir" BMK_FETCH_INSTALL_PREFIX="$$_prefix" \
			  sh -c '${FETCH_BUILD_CMD}' ) || { echo "error: IMPORT=${IMPORT}: FETCH_BUILD_CMD failed" >&2; exit 1; }; \
			;; \
		*) \
			echo "error: IMPORT=${IMPORT}: unknown FETCH_BUILD=${FETCH_BUILD} (expected autotools, cmake, meson, or custom)" >&2; \
			exit 1; \
			;; \
	esac; \
	echo "$$_bfp" > ${.CURDIR:Q}/work/.build-fp; \
	echo "===> built via FETCH_BUILD=${FETCH_BUILD}, installed to $$_prefix"
.endif

# fetch-import-source-req: header staging for the SOURCE kind, reusing
# IMPORT_HEADERS= and the SAME search-and-copy shell logic _stage_import:
# already uses -- just against the fetched work tree instead of a
# resolved prefix, and without the lib${LIB}.* half (compiling produces
# that, via the ordinary ${_LIBOUT_DIR}/${SHLIB_NAME}/${STATIC_NAME}
# recipes below).
# @impl 0f87-6ab6-4fe1-98d2
# repeated-messages-fix-req: fingerprint-guarded like _stage_import: --
# IMPORT_HEADERS= plus the extraction fingerprint (work/.extract-fp), kept
# under the build root. Unchanged => silent, nothing re-copied.
# @impl 0f87-6abf-aeba-e6a2
_stage_fetch_headers:
.if !empty(IMPORT_HEADERS)
	@mkdir -p ${_FWDIR:Q}/${BUILD_ROOT}/include ${.CURDIR:Q}/${BUILD_ROOT}; \
	_fp=$$(printf '%s' "HEADERS=${IMPORT_HEADERS} WRK=${_IMPORT_WRKSRC} EXTRACT=$$(cat ${.CURDIR:Q}/work/.extract-fp 2>/dev/null)" | cksum); \
	_out=${.CURDIR:Q}/${BUILD_ROOT}/.stage-fetch-out; \
	if [ -f ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fetch-fp ] && [ "$$(cat ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fetch-fp)" = "$$_fp" ]; then \
		${_STAGE_OUT_CHECK}; \
		[ -n "$$_miss" ] || exit 0; \
		[ "$$_miss" = - ] || echo "===> IMPORT=${IMPORT}: staged $$_miss is gone (the fetched tree is unchanged) -- staging again"; \
	fi; \
	: > "$$_out.tmp"; \
	for _h in ${IMPORT_HEADERS}; do \
		_found=no; \
		for _d in ${_IMPORT_WRKSRC:Q} ${_IMPORT_WRKSRC:Q}/include; do \
			if [ -e "$$_d/$$_h" ]; then \
				cp -af "$$_d/$$_h" ${_FWDIR:Q}/${BUILD_ROOT}/include/ || exit 1; \
				echo ${_FWDIR:Q}/${BUILD_ROOT}/include/"$$(basename "$$_h")" >> "$$_out.tmp"; \
				echo "===> staged header $$_h from $$_d"; \
				_found=yes; \
				break; \
			fi; \
		done; \
		if [ "$$_found" = no ]; then \
			echo "error: IMPORT_HEADERS=$$_h: not found under the fetched work tree (${_IMPORT_WRKSRC} or its include/)" >&2; \
			exit 1; \
		fi; \
	done; \
	mv "$$_out.tmp" "$$_out"; \
	echo "$$_fp" > ${.CURDIR:Q}/${BUILD_ROOT}/.stage-fetch-fp
.endif

# @impl 0f87-6a98-8b7f-9215
# @impl 7854-6ad0-fb85-c2c6 (any of _LIB_FILE_FORMS, lib<n>.dll.a included)
# _BMK_LINK_SHLIB first: see mk.prog.mk (a source word with "=" ends the line).
${LIBDIR_LOCAL}/${SHLIB_NAME}: _BMK_LINK_SHLIB ${OBJS} ${_LIBS_FILES} ${_DELAYLOAD_FILES}
.if ${_DELAYLOAD_KIND} == "gnu"
	@if command -v ${_MINGW_TRIPLE}-dlltool >/dev/null 2>&1; then \
		${_MINGW_TRIPLE}-dlltool -d ${_OBJDIR:Q}/${LIB}.def -D ${SHLIB_NAME} -y ${_LIBOUT_DIR:Q}/lib${LIB}.delay.a; \
	fi
.endif
	@echo "===> built shared ${SHLIB_NAME}${_BUILT_NOTE:C/^(.)/ \1/}"
# The archive is named relative to the module directory: LLVM's ar (FreeBSD's) writes
# it through a temporary file whose name it makes by replacing every % in the path
# with a random digit, so a % anywhere in the workspace's path -- as it was, absolute,
# here -- stopped the build there (path-characters-supported-req).
.if ${TARGET} != "win"
	@ln -sfn ${SHLIB_NAME} ${_LIBOUT_DIR:Q}/${SHLIB_LINK} 2>/dev/null || cp -f ${.TARGET} ${_LIBOUT_DIR:Q}/${SHLIB_LINK}
	@${AR} rcs ${LIBDIR_LOCAL}/${STATIC_NAME} ${OBJS}
.endif

# The link itself, shared by the build (above) and by install, which relinks the
# library into ${_INST_STAGE} with a run path relative to itself (mk.prog.mk's
# identical comment).
# @impl 0f87-6b1a-8ca1-0e3b
_BMK_LINK_SHLIB: .USEBEFORE
	@mkdir -p ${.TARGET:H}
	@${_DELAYLOAD_NAMED}
.for _l in ${_DELAYLOAD_ERRORS}
	@echo "error: cannot delay-load ${_l} into lib${LIB}: "${_DELAY_ERR.${_l}:Q} >&2; exit 1
.endfor
.for _l in ${_DELAYLOAD_NOTES}
	@echo "note: DELAYLOAD.${_l}=yes has no effect on ${BMK_TARGET_KEY:U${TARGET}}: delay loading exists only for MSVC and mingw-w64 output, so ${_l} loads when lib${LIB} loads"
.endfor
.for _l in ${_LIBS_LINK}
	@_found=no; \
	for _d in ${_LIB_SEARCH_DIRS_SH}; do \
		for _f in ${_LIB_FILE_FORMS:S/@/${_l}/g}; do \
			if [ -f "$$_d/$$_f" ]; then _found=yes; break 2; fi; \
		done; \
	done; \
	if [ "$$_found" = no ]; then \
		for _d in ${_LIB_SEARCH_DIRS_SH}; do \
			if [ -f "$$_d/../.skipped/${_l}" ]; then \
				echo "error: cannot link lib${LIB}: library ${_l} is not built here -- $$(cat "$$_d/../.skipped/${_l}") -- ${_CURNAME} depends on it, so give it the same PLATFORMS=/TOOLCHAINS=" >&2; \
				exit 1; \
			fi; \
		done; \
		echo "error: cannot link lib${LIB}: prerequisite library ${_l} (from LIBS=) has not been built yet -- searched: ${_LIB_SEARCH_DIRS:${_BMK_DEC}}" >&2; \
		exit 1; \
	fi
.endfor
# duplicate-linkdeps-fix-req/ldflags-dedup-hook-timing-fix-req: see
# mk.prog.mk's identical comment -- computed in the recipe (sees
# LDFLAGS after every hook phase, unlike a top-level != assignment),
# restricted to -l*/-L*/-Wl,-rpath,* so a flag+argument pair (e.g.
# -framework X) is never split.
# @impl 0f87-6abe-3f50-0560
# @impl 0f87-6abe-8c3c-9ca3
	@_inst=no; case ${.TARGET:Q} in ${_INST_STAGE}/*) _inst=yes ;; esac; \
	_seen=""; set --; \
	for _f in ${LDFLAGS}; do \
		_skip=no; \
		case "$$_f" in \
			-Wl,-rpath,*/${BUILD_ROOT}/lib|-Wl,-rpath,*/${BUILD_ROOT}/lib/) [ "$$_inst" = yes ] && continue ;; \
		esac; \
		case "$$_f" in \
			-l*|-L*|-Wl,-rpath,*) \
				case " $$_seen " in \
					*" $$_f "*) _skip=yes ;; \
				esac; \
				[ "$$_skip" = no ] && _seen="$$_seen $$_f" ;; \
		esac; \
		[ "$$_skip" = no ] && set -- "$$@" "$$_f"; \
	done; \
	[ "$$_inst" = no ] || { if [ -n "${_BMK_BUNDLE:U}" ]; then set -- ${_INST_RPATH_LIB} "$$@"; else set -- "$$@" ${_INST_RPATH_LIB}; fi; }; \
	echo ${_CCLINK:Q} ${_SHLIB_LDFLAGS} -o ${.TARGET} ${OBJS} "$$@"; \
	${_CCLINK} ${_SHLIB_LDFLAGS} -o ${.TARGET} ${OBJS} "$$@"
# win: SHLIB_LINK == SHLIB_NAME (no separate unversioned symlink target on
# Windows), and STATIC_NAME == the import library link.exe's own
# --out-implib already wrote via _SHLIB_LDFLAGS above -- both lines above
# would be redundant-to-harmful (the AR line would silently overwrite the
# import lib with a plain static archive of the same objects) so are
# skipped entirely for win, not just no-ops.

${LIBDIR_LOCAL}/${STATIC_NAME}: ${OBJS}
	${AR} rcs ${.TARGET} ${OBJS}
	@echo "===> built static ${STATIC_NAME}${_BUILT_NOTE:C/^(.)/ \1/}"

# @impl 0f87-6a98-7718-886d
_promote_incl:
.if defined(INCL) && !empty(INCL)
	@mkdir -p ${_FWDIR:Q}/${BUILD_ROOT}/include
.  for _h in ${INCL}
	@if [ -f ${.CURDIR:Q}/${INCDIR_LOCAL}/${_h} ]; then \
		cp -f ${.CURDIR:Q}/${INCDIR_LOCAL}/${_h} ${_FWDIR:Q}/${BUILD_ROOT}/include/; \
		echo "===> promoted ${_h}"; \
	elif [ -f ${_OBJDIR:Q}/${_h} ]; then \
		cp -f ${_OBJDIR:Q}/${_h} ${_FWDIR:Q}/${BUILD_ROOT}/include/; \
		echo "===> promoted ${_h}"; \
	fi
.  endfor
.endif

# @impl 0f87-6a98-8ee9-ae83
copy-up: all
	@sh ${BMK_MKDIR:Q}/../scripts/diff-aware-copy.sh ${_LIBOUT_DIR:Q} ${_FWDIR:Q}/${LIBDIR_LOCAL}
	@echo "===> copy-up lib${LIB} → framework ${LIBDIR_LOCAL}/"

# install (install-relinks-relative-runpaths-req, install-windows-dlls-beside-programs-req,
# install-runtime-default-dev-on-request-req). A library built here -- from its own
# sources or from fetched ones -- installs its shared library, relinked with a run
# path relative to itself (on Windows the built DLL, into bin/ next to the
# programs), and its translations; with INSTALL_DEV=yes also its static or import
# library and the unversioned link name. An imported library is third-party:
# install leaves it to the system, bmake bundle adds it.
# @impl 0f87-6b1a-8ca1-0e3b
.if empty(IMPORT) || ${_IMPORT_KIND:Uno} == "source"
_INST_COMPILED = yes
.else
_INST_COMPILED = no
.endif
.if ${LIB_SHARED:Uno} == "YES" && ${TARGET} != "win" && ${_INST_COMPILED} == "yes"
_INST_SHLIB = ${_INST_STAGE}/lib/${SHLIB_NAME}
${_INST_SHLIB}: .PHONY _BMK_LINK_SHLIB
.else
_INST_SHLIB =
.endif
.if ${LIB_SHARED:Uno} == "YES"
_INST_BUILT = ${SHLIB_NAME}
.else
_INST_BUILT = ${STATIC_NAME}
.endif
.if ${_BMK_BUILD} == "yes" && ${_INST_COMPILED} == "yes"
install: _install_check .WAIT ${_INST_SHLIB}
.  if ${LIB_SHARED:Uno} == "YES" && ${TARGET} == "win"
	@_d=${_INST_DEST:Q}/bin; mkdir -p "$$_d" && cp -f ${LIBDIR_LOCAL}/${SHLIB_NAME} "$$_d/" && echo "===> installed ${SHLIB_NAME} → $$_d/"
.  elif ${LIB_SHARED:Uno} == "YES"
	@_d=${_INST_DEST:Q}/lib; mkdir -p "$$_d" && cp -f ${_INST_SHLIB} "$$_d/" && echo "===> installed ${SHLIB_NAME} → $$_d/"
.  endif
.  if ${INSTALL_DEV:Uno} == "yes"
	@_d=${_INST_DEST:Q}/lib; mkdir -p "$$_d"; \
	if [ -f ${LIBDIR_LOCAL}/${STATIC_NAME} ]; then cp -f ${LIBDIR_LOCAL}/${STATIC_NAME} "$$_d/" && echo "===> installed ${STATIC_NAME} → $$_d/"; fi
.    if ${LIB_SHARED:Uno} == "YES" && ${TARGET} != "win"
	@ln -sfn ${SHLIB_NAME} ${_INST_DEST:Q}/lib/${SHLIB_LINK}
.    endif
.  endif
.  for _q in ${_QT_TR_INSTALL:D${_QT_QMS}}
	@_d=${_INST_DEST:Q}/${QT_TRANSLATIONS_DIR:Q}; mkdir -p "$$_d" && cp -f ${_q:Q} "$$_d/" && echo "===> installed ${_q:T} → $$_d/"
.  endfor
_install_check:
	@[ -f ${LIBDIR_LOCAL}/${_INST_BUILT} ] || { echo "error: cannot install lib${LIB}: it is not built for ${BUILD_ROOT:T} -- build first (install does not build)" >&2; exit 1; }
.  if !empty(_INST_SHLIB)
.    for _o in ${OBJS}
	@[ -f ${_o:Q} ] || { echo "error: cannot install lib${LIB}: ${_o} is missing -- build first (install relinks from the objects)" >&2; exit 1; }
.    endfor
.  endif
.elif ${_BMK_BUILD} == "yes"
install:
	@echo "===> lib${LIB} not installed: an imported library is third-party (bmake bundle adds it to a self-contained tree)"
.else
install:
	@echo "===> lib${LIB} not installed: it is not built for ${BUILD_ROOT:T}"
.endif

clean:
.if ${CLEAN_ALL_TARGETS} == "yes"
	rm -rf ${.CURDIR:Q}/build
.else
	rm -rf ${.CURDIR:Q}/${BUILD_ROOT}
.endif
	rm -f *.o *.obj *.core *.dylib *.so *.so.* *.a *.lib *.dll 2>/dev/null || true
	rm -f ${.CURDIR:Q}/.gen-mod-order.mk ${.CURDIR:Q}/.depend 2>/dev/null || true
	# fetch-cache-never-committed-req: work/ (extraction scratch) is
	# build-output-like -- always removed. distfiles/ (the downloaded
	# archive itself) is a cache that's expensive to refetch, so it's
	# only dropped under CLEAN_ALL_TARGETS=yes, mirroring real ports'
	# own clean/distclean split. patches/ is committed source, never
	# touched by clean.
	# @impl 0f87-6ab6-4fe1-98d2
	rm -rf ${.CURDIR:Q}/work
.if ${CLEAN_ALL_TARGETS} == "yes"
	rm -rf ${.CURDIR:Q}/distfiles
.endif
# clean-leaves-no-empty-build-dirs-req: an empty build/ left here kept the
# module directory alive after git switch. rmdir only removes it if empty.
# @impl 7854-6ad2-03bb-077e
	@rmdir ${.CURDIR:Q}/build 2>/dev/null || true


.include "${BMK_MKDIR}/mk.test.mk"

_LOCAL_MK_PHASE = local
.include "${BMK_MKDIR}/mk.local.mk"

BMK_HELP_ROLE = lib
.include "${BMK_MKDIR}/mk.help.mk"

.PHONY: all clean help copy-up install _install_check _create_dirs _create_prereq_links _promote_incl _stage_import _fetch_import _fetch_build _stage_fetch_headers _write_linkdeps help
.else
_SK_ROLE = module
.include "${BMK_MKDIR}/mk.skipped.mk"
.endif
.endif

