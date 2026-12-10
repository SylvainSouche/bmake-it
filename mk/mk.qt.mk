# mk.qt.mk -- Qt support for a module (docs/spec/90-qt-development.md).
# Included by mk.prog.mk right before mk.requires.mk, so the Qt packages are
# checked by the same REQUIRES= machinery (explained errors, preflight list).
#
# QT_MODULES=Core Widgets Gui   Qt module names without the Qt5/Qt6 prefix.
#                               Empty: nothing here applies.
# QT_VERSION=6                  Qt major version (5 or 6).
# MOC= UIC= RCC= LRELEASE=      tool paths, found when not given.
# QT_TRANSLATIONS_DIR=bin/translations
#                               where the .qm files go: relative to the build
#                               output folder (build/<KEY>/), or absolute.
# QT_PREFIX=<folder>            Windows only: the folder of an unpacked Qt kit
#                               (the one holding bin, include and lib).
#
# No qmake and no CMake. On macOS, Linux and the BSDs the compiler flags come
# from pkg-config (Qt${QT_VERSION}<Module>); on Windows, where the kits have
# no (or no usable) .pc files, from the kit's folder layout. The tools moc,
# uic and rcc are run directly.
#   src/<name>.ui            -> ui_<name>.h       (uic, included by a .cpp)
#   src/<name>.qrc           -> qrc_<name>.cpp    (rcc, compiled and linked)
#   include/<name>.h that has Q_OBJECT, Q_GADGET or Q_NAMESPACE
#                            -> moc_<name>.cpp    (moc, compiled and linked)
#   src/<name>.ts            -> ${QT_TRANSLATIONS_DIR}/<name>.qm   (lrelease; by
#                               default next to the program, where a Qt program
#                               looks for it)
# Everything generated lives in the module's obj directory. Two files of
# different directories with the same base name would clash: the output name
# is the base name, as Qt's own tools name it.
#
# What this file does not do yet, and says so instead of failing late: a
# cross build, and a Windows build for the Cygwin runtime (both are refused
# below). A library module (mk.lib.mk) takes QT_MODULES= the same way: its Qt
# link flags go into its .linkdeps, so a module that links it needs no
# QT_MODULES= of its own unless it includes Qt headers. lupdate, which writes
# the .ts files from the sources, is not run by a build.
QT_MODULES ?=
.if !empty(QT_MODULES)
QT_VERSION ?= 6

QT_TRANSLATIONS_DIR ?= bin/translations
.if ${TARGET} == "win"
_QT_WIN = yes
.else
_QT_WIN = no
.endif

# Qt${QT_VERSION}Core is always needed (the tools and every module use it).
_QT_MODS = Core ${QT_MODULES:NCore}
_QT_PCS = ${_QT_MODS:@m@Qt${QT_VERSION}${m}@}
# On Windows there is no pkg-config to ask: QT_PREFIX is checked below.
.  if ${_QT_WIN} == "no"
REQUIRES += ${_QT_PCS}
.  endif
LINK_CXX ?= yes

.  if !make(clean) && !make(help) && (empty(.MAKEFLAGS:M-V*) || ${BMK_REQUIRES_CHECK:U} == "yes")
# @impl 0f87-6b19-389d-9e0a
.    if ${BMK_IS_NATIVE_BUILD} == "no"
.      error "QT_MODULES=${QT_MODULES}: building a Qt program for ${TARGET}-${TARGET_ARCH} from this host is not supported yet (moc, uic and rcc are host tools while the Qt libraries belong to the target, and no sysroot recipe for that exists). Build natively on ${TARGET}-${TARGET_ARCH}, or leave QT_MODULES= empty for this target"
.    endif

# @impl 0f87-6b19-d978-02c0
.    if ${_BMK_HOST_OS:Uunknown} == "freebsd" && ${TOOLCHAIN:Uunknown} == "gcc"
.      error "QT_MODULES=${QT_MODULES}: a Qt program cannot be built with TOOLCHAIN=gcc on FreeBSD: FreeBSD's Qt packages are built with clang against libc++, and gcc's libstdc++ cannot link them (undefined references to std::chrono types). Build with TOOLCHAIN=llvm, the default."
.    endif

.    if ${_QT_WIN} == "yes"
# @impl 0f87-6b19-5ecd-8997
.      if ${_WIN_ABI:Uunknown} == "cygwin"
.        error "QT_MODULES=${QT_MODULES}: Qt is not supported for the Cygwin runtime (the Qt kits from qt.io are built for MinGW-w64 or MSVC, and Cygwin has no Qt 6). Build for the MinGW-w64 runtime with TOOLCHAIN=llvm ABI=mingw, or for MSVC with TOOLCHAIN=msvc or TOOLCHAIN=llvm ABI=msvc"
.      endif
# QT_PREFIX may be given on the command line, in the makefile or in the
# environment; a Windows path (C:\Qt\...) is turned into a Cygwin one.
QT_PREFIX ?=
_QT_PFX =
_QT_PROBLEM =
.      if empty(QT_PREFIX)
_QT_PROBLEM = QT_PREFIX is not set
.      else
_QT_PFX != cygpath -u '${QT_PREFIX}' 2>/dev/null || echo '${QT_PREFIX}'
.        if !exists(${_QT_PFX}/include/QtCore)
_QT_PROBLEM = QT_PREFIX=${QT_PREFIX} holds no Qt (there is no include/QtCore in it)
.        elif ${_WIN_ABI:Uunknown} == "mingw" && !exists(${_QT_PFX}/lib/libQt${QT_VERSION}Core.a)
_QT_PROBLEM = QT_PREFIX=${QT_PREFIX} has no lib/libQt${QT_VERSION}Core.a, the Qt library for ABI=mingw (it looks like a kit for another compiler)
.        elif ${_WIN_ABI:Uunknown} == "msvc" && !exists(${_QT_PFX}/lib/Qt${QT_VERSION}Core.lib)
_QT_PROBLEM = QT_PREFIX=${QT_PREFIX} has no lib/Qt${QT_VERSION}Core.lib, the Qt library for ABI=msvc (it looks like a kit for another compiler)
.        endif
.      endif
.      if !empty(_QT_PROBLEM) && ${BMK_REQUIRES_CHECK:U} != "yes"
.        error "QT_MODULES=${QT_MODULES}: ${_QT_PROBLEM}. On Windows, Qt is taken from an unpacked Qt kit: give its folder, the one holding bin, include and lib, as QT_PREFIX=C:/path/to/kit. Use the kit built for the compiler in use (mingw_64 for ABI=${_WIN_ABI:Uunknown} mingw, msvc2022_64 for msvc)"
.      endif
.      if empty(_QT_PROBLEM)
_QT_HAVE = yes
.      else
_QT_HAVE = no
.      endif
.    elif !empty(_BMK_PKG_CONFIG)
_QT_PC = env ${_BMK_PKG_CONFIG_ENV} ${_BMK_PKG_CONFIG}
_QT_HAVE != ${_QT_PC} --exists ${_QT_PCS} 2>/dev/null && echo yes || echo no
.    else
_QT_HAVE = no
.    endif

# @impl 0f87-6b19-389d-712e
.    if ${_QT_HAVE} == "no" && ${_QT_WIN} == "no" && ${BMK_REQUIRES_CHECK:U} != "yes"
.      if empty(_BMK_PKG_CONFIG)
.        error "QT_MODULES=${QT_MODULES}: Qt cannot be looked for -- ${_BMK_PKG_CONFIG_MISSING:Upkg-config is not available for this target}"
.      endif
_QT_PCPROG != command -v ${_BMK_PKG_CONFIG:[1]} >/dev/null 2>&1 && echo yes || echo no
.      if ${_QT_PCPROG} == "no"
.        error "QT_MODULES=${QT_MODULES}: Qt cannot be looked for, ${_BMK_PKG_CONFIG:[1]} is not installed (the package is usually named pkgconf or pkg-config); install it, then build again"
.      endif
_QT_NOPC =
.      for _pc in ${_QT_PCS}
_QT_PC_OK.${_pc} != ${_QT_PC} --exists ${_pc} 2>/dev/null && echo yes || echo no
.        if ${_QT_PC_OK.${_pc}} != "yes"
_QT_NOPC += ${_pc}
.        endif
.      endfor
.      error "QT_MODULES=${QT_MODULES}: ${_QT_NOPC:O:u:[*]} not found via ${_BMK_PKG_CONFIG} (QT_VERSION=${QT_VERSION}). Install the Qt ${QT_VERSION} development packages (for Qt 6: Debian qt6-base-dev, FreeBSD qt6-base, MacPorts qt6-qtbase), or set QT_VERSION= to a version that is installed, or add the directory holding its .pc files to PKG_CONFIG_PATH. QT_MODULES= names modules without the Qt${QT_VERSION} prefix (Core Gui Widgets ...)"
.    endif
.    if ${_QT_HAVE} == "yes"
# @impl 0f87-6b19-389d-9e0a
.      if ${_QT_WIN} == "yes"
# The kit's layout: include/<Module> and include for the headers, lib for
# the import libraries (libQt6Core.a for mingw, Qt6Core.lib for msvc; the
# msvc wrapper turns -L and -l into /LIBPATH and Qt6Core.lib). The Gui and
# the other modules come before Core, which they all use.
# The headers are -isystem: Qt's own headers draw warnings on some compilers
# that are not the module's to fix. moc, which does not know -isystem, gets
# the same folders as -I.
_QT_INC_WIN = -I${_QT_PFX}/include ${_QT_MODS:@m@-I${_QT_PFX}/include/Qt${m}@}
_QT_CFLAGS = ${_QT_INC_WIN:S/^-I/-isystem /:S/ -I/ -isystem /g} ${_QT_MODS:@m@-DQT_${m:tu}_LIB@} -DUNICODE -D_UNICODE
# Qt's headers refuse MSVC without /Zc:__cplusplus (cl.exe reports 199711L
# otherwise); /permissive- and /utf-8 are what Qt's own build uses.
.        if ${_WIN_ABI:Uunknown} == "msvc"
_QT_CFLAGS += /Zc:__cplusplus /permissive- /utf-8
.        endif
_QT_LIBS   = -L${_QT_PFX}/lib ${_QT_MODS:NCore:@m@-lQt${QT_VERSION}${m}@} -lQt${QT_VERSION}Core
_QT_VERSION_FOUND = ${QT_PREFIX}
.      else
_QT_CFLAGS != ${_QT_PC} --cflags ${_QT_PCS}
_QT_LIBS   != ${_QT_PC} --libs ${_QT_PCS}
_QT_VERSION_FOUND != ${_QT_PC} --modversion Qt${QT_VERSION}Core
.      endif
CXXFLAGS += ${_QT_CFLAGS}
LDFLAGS  += ${_QT_LIBS}
# A different Qt, or a different tool, must rebuild what was built before.
INPUTS_HASH_EXTRA += qt=${_QT_VERSION_FOUND}:${MOC:U}:${UIC:U}:${RCC:U}:${LRELEASE:U}

# Where the tools are: the directories pkg-config names for Qt (host_bins,
# host_libexecs, libexecdir, bindir; each Qt packaging fills a different
# one: MacPorts leaves host_bins empty and puts moc in libexecdir), then PATH,
# with the versioned name (moc-qt6) tried before the plain one.
.      if ${_QT_WIN} == "yes"
_QT_DIRS = ${_QT_PFX}/bin
.      else
_QT_DIRS != for v in host_bins host_libexecs libexecdir bindir; do ${_QT_PC} --variable=$$v Qt${QT_VERSION}Core 2>/dev/null; done | awk 'NF && !seen[$$0]++'
.      endif
.      for _t in moc uic rcc lrelease
.        if !defined(${_t:tu}) || empty(${_t:tu})
${_t:tu} != for d in ${_QT_DIRS}; do for n in ${_t}-qt${QT_VERSION} ${_t}; do if [ -x "$$d/$$n" ]; then echo "$$d/$$n"; exit 0; fi; done; done; for n in ${_t}-qt${QT_VERSION} ${_t}; do command -v $$n && exit 0; done; true
.        endif
.      endfor

# What to generate. Relative names, found the way mk.prog.mk finds SRCS.
_QT_UIS  != find src -type f -name '*.ui' ! -path '*/.*' 2>/dev/null | sed 's|^src/||' | sort || true
_QT_QRCS != find src -type f -name '*.qrc' ! -path '*/.*' 2>/dev/null | sed 's|^src/||' | sort || true
_QT_TS   != find src -type f -name '*.ts' ! -path '*/.*' 2>/dev/null | sed 's|^src/||' | sort || true
_QT_MOC_HDRS != find include -type f \( -name '*.h' -o -name '*.hh' -o -name '*.hpp' -o -name '*.hxx' \) ! -path '*/.*' -exec grep -lE 'Q_OBJECT|Q_GADGET|Q_NAMESPACE' {} + 2>/dev/null | sort || true
# A library's public headers live in the framework (../include, and
# ../local/include for the framework's own modules), not in the module. The
# library runs moc on the ones it implements: a header with Q_OBJECT whose name
# is a source file's (Counter.h for src/Counter.cpp), plus any named in
# QT_MOC_HEADERS= (relative to those folders) for a header several files implement.
# @impl 0f87-6b19-e122-2aea
.      if defined(_QT_IN_LIB)
_QT_MOC_PUB != { for h in ${QT_MOC_HEADERS:U}; do for d in ../include ../local/include; do [ -f "$$d/$$h" ] && { echo "$$d/$$h"; break; }; done; done; for s in $$(find src -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' -o -name '*.C' \) ! -path '*/.*' 2>/dev/null); do b=$$(basename "$$s"); b=$${b%.*}; for d in ../include ../local/include; do for e in h hh hpp hxx; do f="$$d/$$b.$$e"; if [ -f "$$f" ] && grep -qE 'Q_OBJECT|Q_GADGET|Q_NAMESPACE' "$$f"; then echo "$$f"; fi; done; done; done; } | sort -u || true
_QT_MOC_HDRS += ${_QT_MOC_PUB}
_QT_MOC_FLAGS_PUB = -I../include -I../local/include
.      endif

_QT_NEED.moc = ${_QT_MOC_HDRS}
_QT_NEED.uic = ${_QT_UIS}
_QT_NEED.rcc = ${_QT_QRCS}
_QT_NEED.lrelease = ${_QT_TS}
_QT_TOOLS_MISSING =
.      for _t in moc uic rcc lrelease
.        if !empty(_QT_NEED.${_t}) && empty(${_t:tu})
_QT_TOOLS_MISSING += ${_t}
.        endif
.      endfor
.      if !empty(_QT_TOOLS_MISSING) && ${BMK_REQUIRES_CHECK:U} != "yes"
.        if ${_QT_WIN} == "yes"
_QT_LOOKED = in ${_QT_DIRS} (QT_PREFIX=${QT_PREFIX}/bin)
.        elif empty(_QT_DIRS)
_QT_LOOKED = nowhere (pkg-config names no directory for Qt${QT_VERSION}Core)
.        else
_QT_LOOKED = in ${_QT_DIRS:O:u:[*]} (named by pkg-config for Qt${QT_VERSION}Core)
.        endif
.        error "QT_MODULES=${QT_MODULES}: ${_QT_TOOLS_MISSING:O:u:[*]} not found -- looked ${_QT_LOOKED} and on PATH. Install Qt's development tools (for Qt 6: Debian qt6-base-dev-tools, and qt6-l10n-tools for lrelease; FreeBSD qt6-base and qt6-tools; MacPorts qt6-qtbase and qt6-qttools; on Windows the kit needs its qtbase and qttools archives unpacked), or give the path: ${_QT_TOOLS_MISSING:O:u:tu:@t@${t}=<path>@:[*]}"
.      endif

# @impl 0f87-6b19-389d-0387
_QT_OBJDIR = ${OBJDIR}
_QT_OBJS =
_QT_UI_HDRS =
_QT_MOC_FLAGS = -Iinclude ${_QT_MOC_FLAGS_PUB:U} ${_QT_INC_WIN:U}
# The tools run through qt-tool.sh, which hands Windows paths to the native
# Qt tools of a Cygwin host and does nothing elsewhere.
_QT_RUN = sh ${BMK_MKDIR}/../scripts/qt-tool.sh
# moc reads -D, -I and -F to see the same declarations the compiler will;
# taken at run time, when CXXFLAGS is complete.
.      for _h in ${_QT_MOC_HDRS}
_QT_OBJS += ${_QT_OBJDIR}/moc_${_h:T:R}.o
${_QT_OBJDIR}/moc_${_h:T:R}.cpp: ${_h} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${_QT_RUN} ${MOC} ${_QT_MOC_FLAGS} ${CXXFLAGS:M-[DIF]*} ${_h} -o ${.TARGET}
.      endfor
.      for _u in ${_QT_UIS}
_QT_UI_HDRS += ${_QT_OBJDIR}/ui_${_u:T:R}.h
${_QT_OBJDIR}/ui_${_u:T:R}.h: src/${_u} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${_QT_RUN} ${UIC} src/${_u} -o ${.TARGET}
.      endfor
.      for _q in ${_QT_QRCS}
_QT_OBJS += ${_QT_OBJDIR}/qrc_${_q:T:R}.o
# The files the resource file names are prerequisites too (rcc --list).
_QT_QRC_FILES.${_q} != ${_QT_RUN} ${RCC} --list src/${_q} 2>/dev/null || true
${_QT_OBJDIR}/qrc_${_q:T:R}.cpp: src/${_q} ${_QT_QRC_FILES.${_q}} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${_QT_RUN} ${RCC} src/${_q} -o ${.TARGET}
.      endfor
.      for _o in ${_QT_OBJS}
${_o}: ${_o:R}.cpp ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${CXX} ${CXXFLAGS} ${_DEP_CFLAGS} ${_DEP_CFLAGS:D-MF ${.TARGET:R}.d} ${_QT_PIC:U} -c ${_o:R}.cpp -o ${.TARGET}
.        if exists(${_o:R}.d)
.          include "${_o:R}.d"
.        endif
.      endfor
# @impl 0f87-6b19-5ecd-8601
# Translations: one .qm per .ts, in QT_TRANSLATIONS_DIR (made by `all`, see
# mk.prog.mk). A language is a file: nothing is listed anywhere.
.      if !empty(QT_TRANSLATIONS_DIR:M/*) || !empty(QT_TRANSLATIONS_DIR:M[A-Za-z]\:*)
_QT_TRDIR = ${QT_TRANSLATIONS_DIR}
.      else
_QT_TRDIR = ${BUILD_ROOT}/${QT_TRANSLATIONS_DIR}
# relative: it mirrors the install prefix, so install puts the .qm files there too
_QT_TR_INSTALL = yes
.      endif
_QT_QMS =
.      for _t in ${_QT_TS}
_QT_QMS += ${_QT_TRDIR}/${_t:T:R}.qm
${_QT_TRDIR}/${_t:T:R}.qm: src/${_t} ${_INPUTS_HASH_FILE}
	@mkdir -p ${.TARGET:H}
	${_QT_RUN} ${LRELEASE} -silent src/${_t} -qm ${.TARGET}
.      endfor
# A generated header is found next to the generated sources.
.      if !empty(_QT_UI_HDRS)
CXXFLAGS += -I${_QT_OBJDIR}
.      endif
.    endif
.  endif
.endif
