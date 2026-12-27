# mk.tst.mk -- a <name>.tst test module (tst-module-layout-req,
# tst-scripts-are-tests-req, tst-test-prog-req, tst-test-srcs-req,
# tst-test-environment-req; tst-test-modules-dec).
#
#   raster.tst/
#     makefile      PROG=raster_util  TEST_PROG=raster_test  TEST_SRCS=raster_test.cpp  LIBS=geo
#                   .include <mk.tst.mk>
#     src/          compiled sources
#     testcases/    *.sh -- each one is a test (atf-sh)
#
# - testcases/*.sh are auto-discovered; each is registered with Kyua as an
#   atf-sh test program.
# - PROG=<name> builds a UTILITY the scripts use: built, not registered.
# - TEST_PROG=<name> builds a program that IS an ATF test program: registered.
#   TEST_PROG= alone builds it from all of src/ (or TEST_SRCS=); with PROG=
#   also set, TEST_SRCS= names its sources (relative to src/) and PROG is
#   built from the rest -- setting both without TEST_SRCS= is an error.
# - A module with neither is scripts-only.
# - BUILT by a plain bmake (a compile error in a test surfaces at build
#   time), but never shipped: no copy-up, install or distrib. `test` runs it.
# - The scripts see the RESULTING build output, not just their own module:
#   the module's test dir, its framework's bin, the workspace's bin and each
#   PARENT_WS's bin on PATH, and BMK_SHAREDIR (colon-separated, same order)
#   for shipped helper scripts. Using an executable outside PREREQS= is bad
#   practice, documented as such, and deliberately not diagnosed.
# @impl 0f87-6ac0-d892-bc8f
# @impl 0f87-6ac0-d893-88fa

.if !defined(_MK_TST_MK_)
_MK_TST_MK_ = 1

_BMK_TST = yes

.if !defined(BMK_MKDIR)
.  if exists(${.PARSEDIR}/mk.common.mk)
BMK_MKDIR := ${.PARSEDIR}
.  else
BMK_MKDIR = ${.CURDIR}
.  endif
.endif

TEST_PROG ?=
TEST_SRCS ?=
KYUA ?= kyua

_TST_HAS_PROG = no
.if defined(PROG) && !empty(PROG)
_TST_HAS_PROG = yes
.endif
_TST_HAS_TEST = no
.if !empty(TEST_PROG)
_TST_HAS_TEST = yes
.endif

_TST_ALLSRCS != find src -type f \( -name '*.c' -o -name '*.cc' -o -name '*.cpp' -o -name '*.cxx' \) ! -path '*/.*' 2>/dev/null | sed 's|^src/||' || true

# --- which sources build what -------------------------------------------
.if ${_TST_HAS_PROG} == "yes" && ${_TST_HAS_TEST} == "yes"
.  if empty(TEST_SRCS)
.    error "${_CURNAME}: PROG= and TEST_PROG= are both set, so TEST_SRCS= must name the test program's sources (relative to src/); PROG is built from the rest"
.  endif
_TST_USRCS =
.  for _s in ${_TST_ALLSRCS}
_tst_m = ${TEST_SRCS:M${_s}}
.    if empty(_tst_m)
_TST_USRCS += ${_s}
.    endif
.  endfor
.  if empty(_TST_USRCS)
.    error "${_CURNAME}: PROG=${PROG} has no sources left once TEST_SRCS=${TEST_SRCS} is taken out of src/"
.  endif
SRCS = ${_TST_USRCS}
_TST_TSRCS = ${TEST_SRCS}
.elif ${_TST_HAS_TEST} == "yes"
PROG = ${TEST_PROG}
.  if !empty(TEST_SRCS)
SRCS = ${TEST_SRCS}
_TST_TSRCS = ${TEST_SRCS}
.  else
_TST_TSRCS = ${_TST_ALLSRCS}
.  endif
.endif

# --- ATF flavour: C++ if any test source is C++ -----------------------------
_TST_FLAVOR = c
.if ${_TST_HAS_TEST} == "yes"
.  for _e in cpp cc cxx
_tst_x = ${_TST_TSRCS:M*.${_e}}
.    if !empty(_tst_x)
_TST_FLAVOR = cxx
.    endif
.  endfor
# (also in the prefix of the Kyua that runs them: mk.atf.mk)
.  include "${BMK_MKDIR}/mk.atf.mk"
# A TEST_PROG= links ATF when the module is built (a plain bmake, not only
# `test`): found, or stop here saying what was looked for
# (atf-not-found-is-explained-req) -- OpenRider's perf.tst and scale.tst
# reached the linker with a bare -latf-c++ (FreeBSD, 2026-10-29).
# requires-preflight-req: the preflight asks .tst modules too
# (BMK_REQUIRES_CHECK=yes, under -V): a missing ATF is then one more entry
# in the one list (_REQUIRES_REPORT, mk.requires.mk), before anything is
# built -- it was found only once the build reached the test modules.
# Not for a native Windows runtime (MSVC, mingw -- also a cross build to
# Windows) nor BMK_ATF=bundled: Bmake It builds that ATF (_ATF_BUNDLED,
# mk.atf.mk) -- there is nothing to find. Cygwin output is asked (it was
# skipped there too).
_TST_NATIVE_WIN = no
.  if ${TARGET:U} == "win" && (${_ATFB_MSVC} == "yes" || ${ABI:U} == "mingw" || empty(.MAKE.OS:U:tl:Mcygwin*))
_TST_NATIVE_WIN = yes
.  endif
_TST_ATF_REPORT =
.  if (empty(.MAKEFLAGS:M-V*) || ${BMK_REQUIRES_CHECK:U} == "yes") && !make(clean) && !make(help) && ${_TST_NATIVE_WIN} == "no" && ${_ATF_BUNDLED} == "no"
_TST_ATF_LIB = ${_TST_FLAVOR:S/cxx/atf-c++/:S/^c$/atf-c/}
.    if ${_TST_FLAVOR} == "cxx"
_TST_ATF_HOW != set -- atf-c++ '${CXX}' c++; ${_ATF_FOUND_CMD}
.    else
_TST_ATF_HOW != set -- atf-c '${CC}' c; ${_ATF_FOUND_CMD}
.    endif
.    if ${_TST_ATF_HOW} != "pc" && ${_TST_ATF_HOW} != "lib" && ${BMK_REQUIRES_CHECK:U} == "yes"
_TST_ATF_REPORT = ${_TST_ATF_LIB}%atf${_TST_ATF_HOW:Mruntime=*:S/^runtime=/rt=/}
.    elif !empty(_TST_ATF_HOW:Mruntime=*)
.      error "TEST_PROG=${TEST_PROG}: ATF's ${_TST_FLAVOR:S/cxx/C++/:S/c/C/} library ${_TST_ATF_LIB} ${_ATF_RUNTIME_ONLY:S|@RT@|${_TST_ATF_HOW:S/^runtime=//}|}"
.    elif ${_TST_ATF_HOW} == "no"
.      error "TEST_PROG=${TEST_PROG}: ATF's ${_TST_FLAVOR:S/cxx/C++/:S/c/C/} library ${_TST_ATF_LIB} ${_ATF_NOT_FOUND}"
.    endif
.  endif
.  if ${_ATF_BUNDLED} == "yes"
# the ATF Bmake It carries: a native Windows runtime's, or BMK_ATF=bundled
# (mk.atf.mk, mk.atfbmk.mk)
_TST_ATF_CFLAGS = ${_ATFB_CFLAGS}
.    if ${_TST_FLAVOR} == "cxx"
_TST_ATF_LIBS = ${_ATFB_CXX_LIBS}
.    else
_TST_ATF_LIBS = ${_ATFB_C_LIBS}
.    endif
.  elif ${_TST_FLAVOR} == "cxx"
_TST_ATF_CFLAGS != ${_ATF_PC_ENV} pkg-config --cflags atf-c++ 2>/dev/null || echo ""
_TST_ATF_CFLAGS += -D_LIBCPP_ENABLE_CXX17_REMOVED_AUTO_PTR
_TST_ATF_LIBS != ${_ATF_PC_ENV} pkg-config --libs atf-c++ 2>/dev/null || echo -latf-c++
.  else
_TST_ATF_CFLAGS != ${_ATF_PC_ENV} pkg-config --cflags atf-c 2>/dev/null || echo ""
_TST_ATF_LIBS != ${_ATF_PC_ENV} pkg-config --libs atf-c 2>/dev/null || echo -latf-c
.  endif
.endif

# TEST_PROG= alone: mk.prog.mk builds it, so it needs the ATF flags itself.
.if ${_TST_HAS_TEST} == "yes" && ${_TST_HAS_PROG} == "no"
CFLAGS   += ${_TST_ATF_CFLAGS}
CXXFLAGS += ${_TST_ATF_CFLAGS}
LDFLAGS  += ${_TST_ATF_LIBS}
.endif

_TST_SCRIPTS != ls testcases/*.sh 2>/dev/null | sed 's|^testcases/||' || true
_TST_TESTNAMES = ${TEST_PROG} ${_TST_SCRIPTS}

# --- the module itself ----------------------------------------------------------
.if ${_TST_HAS_PROG} == "yes" || ${_TST_HAS_TEST} == "yes"
.  include "${BMK_MKDIR}/mk.prog.mk"
.else
# Scripts-only: nothing to compile. Still honours PLATFORMS=/TOOLCHAINS=, and
# reads the mk/ hooks like any module (mk.prog.mk does it for the others).
# @impl 7854-6ae8-7be6-c5b1
.  include "${BMK_MKDIR}/mk.common.mk"
_LOCAL_MK_DIRS =
.  for _p in ${_PARENT_WS_E}
_LOCAL_MK_DIRS += ${_p}/mk
.  endfor
_LOCAL_MK_DIRS += ${.CURDIR:${_BMK_ENCW}}/../../mk ${.CURDIR:${_BMK_ENCW}}/../mk ${.CURDIR:${_BMK_ENCW}}/mk
_LOCAL_MK_PHASE = pre
.  include "${BMK_MKDIR}/mk.local.mk"
.  include "${BMK_MKDIR}/mk.resolved.mk"
.  include "${BMK_MKDIR}/mk.constraints.mk"
.  if ${_BMK_BUILD} == "yes"
_FWDIR = ${.CURDIR}/..
.MAIN: all
all:
	@:
clean:
	rm -rf ${.CURDIR:Q}/${BUILD_ROOT}
# @impl 7854-6ad2-03bb-077e (clean-leaves-no-empty-build-dirs-req)
	@rmdir ${.CURDIR:Q}/build 2>/dev/null || true
.PHONY: all clean
.  else
_SK_ROLE = module
.    include "${BMK_MKDIR}/mk.skipped.mk"
.  endif
.endif

.if ${_BMK_BUILD} == "yes"

_TST_BINDIR = ${.CURDIR}/${BUILD_ROOT}/tests
_TST_KYUAFILE = ${_TST_BINDIR}/Kyuafile
_WSROOT = ${.CURDIR}/../..

# PATH and BMK_SHAREDIR: this module's test dir, its framework's output, the
# workspace's, then each PARENT_WS's.
_TST_PATH = ${_TST_BINDIR}:${_FWDIR}/${BINDIR_LOCAL}:${_WSROOT}/${BINDIR_LOCAL}
_TST_SHARE = ${_FWDIR}/${SHAREDIR_LOCAL}:${_WSROOT}/${SHAREDIR_LOCAL}
.  for _p in ${_PARENT_WS_E}
_TST_PATH := ${_TST_PATH}:${_p:${_BMK_DEC}}/${BINDIR_LOCAL}
_TST_SHARE := ${_TST_SHARE}:${_p:${_BMK_DEC}}/${SHAREDIR_LOCAL}
.  endfor

.  if !empty(TEST)
_TST_SEL = ${_TST_TESTNAMES:M${TEST}}
.  else
_TST_SEL = ${_TST_TESTNAMES}
.  endif

.  if ${_TST_HAS_PROG} == "yes" || ${_TST_HAS_TEST} == "yes"
_TST_STAGE_DEPS = all
.  else
_TST_STAGE_DEPS =
.  endif

# The ATF Bmake It carries (mk.atf.mk) is built first: its headers are
# staged with it, so the objects wait for it too, not just the link (they
# compiled against nothing -- or, on Cygwin, silently against an installed
# ATF's headers in /usr/local/include).
.  if ${_TST_HAS_TEST} == "yes" && ${_ATF_BUNDLED} == "yes"
.    include "${BMK_MKDIR}/mk.atfbmk.mk"
.    if ${_TST_HAS_PROG} == "no"
${_BINOUT} ${OBJS}: ${_ATFB_LIBFILES}
.    endif
.  endif

# With PROG= and TEST_PROG= both set, the test program is compiled from
# TEST_SRCS= as part of `all` (a test's compile error surfaces at build
# time), into the module's own bin/ -- never copied up.
.  if ${_TST_HAS_PROG} == "yes" && ${_TST_HAS_TEST} == "yes"
# Relative to the module directory (module-rules-relative-targets-req).
# @impl 0f87-6af0-8ab0-6f2f
_TST_TESTBIN = ${BUILD_ROOT}/bin/${TEST_PROG}
${_TST_TESTBIN}: ${TEST_SRCS:S|^|src/|} ${_LIBS_FILES} ${_ATFB_LIBFILES:U}
	@mkdir -p ${.TARGET:H}
.    if ${_TST_FLAVOR} == "cxx"
	${CXX} ${CXXFLAGS} ${_TST_ATF_CFLAGS} -Iinclude \
		${TEST_SRCS:S|^|src/|} -o ${.TARGET} ${LDFLAGS} ${_TST_ATF_LIBS}
.    else
	${CC} ${CFLAGS} ${_TST_ATF_CFLAGS} -Iinclude \
		${TEST_SRCS:S|^|src/|} -o ${.TARGET} ${LDFLAGS} ${_TST_ATF_LIBS}
.    endif
	@echo "===> built test program ${TEST_PROG}"
all: ${_TST_TESTBIN}
.  endif

# Staged under their own file names: on Windows with the .exe -- only
# Cygwin finds a program without it, and a native test program starting
# its utility (system(), CreateProcess) does not (case 91, mingw/MSVC,
# 2026-10-30). Kyua and the scripts still name them without it.
_TST_EXE =
.  if ${TARGET} == "win"
_TST_EXE = .exe
.  endif
_tst_stage: ${_TST_STAGE_DEPS}
	@rm -rf ${_TST_BINDIR:Q}; mkdir -p ${_TST_BINDIR:Q}
.  if ${_TST_HAS_PROG} == "yes" && ${_TST_HAS_TEST} == "yes"
	cp ${_TST_TESTBIN} ${_TST_BINDIR:Q}/${TEST_PROG}${_TST_EXE}
	cp ${_BINOUT} ${_TST_BINDIR:Q}/${_BINOUT:T}
.  elif ${_TST_HAS_TEST} == "yes"
	cp ${_BINOUT} ${_TST_BINDIR:Q}/${_BINOUT:T}
.  elif ${_TST_HAS_PROG} == "yes"
	cp ${_BINOUT} ${_TST_BINDIR:Q}/${_BINOUT:T}
.  endif
.  for _s in ${_TST_SCRIPTS}
	cp ${.CURDIR:Q}/testcases/${_s} ${_TST_BINDIR:Q}/${_s}
	chmod +x ${_TST_BINDIR:Q}/${_s}
.  endfor
	@echo 'syntax(2)' > ${_TST_KYUAFILE:Q}
	@echo 'test_suite("'${_CURNAME:Q}'")' >> ${_TST_KYUAFILE:Q}
.  for _t in ${_TST_SEL}
	@echo 'atf_test_program{name="${_t}"}' >> ${_TST_KYUAFILE:Q}
.  endfor

.include "${BMK_MKDIR}/mk.crosstest.mk"

# @impl 0f87-6ac0-d892-bc8f
test: _xtest_check .WAIT _tst_stage
.  if empty(_TST_SEL)
.    if !empty(TEST)
	@echo "error: TEST=${TEST} matches no test in ${_CURNAME}" >&2; exit 1
.    else
	@echo "no tests in ${_CURNAME} (no TEST_PROG=, no testcases/*.sh)"
.    endif
.  else
.    if !empty(_TST_SEL:M*.sh)
	@. ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; bmk_atfsh_check ${.CURDIR:Q} || exit 1
.    endif
	@_rundir=${.CURDIR:Q}/${BUILD_ROOT}/runs/${RUN_ID}; mkdir -p "$$_rundir"; \
	_rc=0; \
	if [ "${_XTEST_MODE}" = remote ]; then \
		echo "===> running the tests on ${_XTEST_RUNNER}"; \
		sh ${_XTEST_SCRIPT:Q} --runner '${_XTEST_RUNNER}' --tests ${_TST_BINDIR:Q} --out "$$_rundir" --kyua ${KYUA} \
			$$([ "${REPORT}" = "yes" ] && echo --html) \
			--ship "${_XTEST_LIBVAR}=${_XTEST_LIBDIRS:ts::S/\\//g}" \
			--ship "PATH=${_TST_PATH:S/:/ /g:N${_TST_BINDIR}:ts:}" \
			--ship "BMK_SHAREDIR=${_TST_SHARE}" || _rc=$$?; \
	else \
	export PATH="${_TST_PATH}:$$PATH" BMK_SHAREDIR="${_TST_SHARE}"; \
	${_XTEST_LOCAL_ENV} (cd ${_TST_BINDIR:Q} && ${KYUA} test -r "$$_rundir/kyua.db" -k Kyuafile) || _rc=$$?; \
	(cd ${_TST_BINDIR:Q} && ${KYUA} report-junit -r "$$_rundir/kyua.db" --output="$$_rundir/test-results.xml"); \
	fi; \
	echo "===> test results: ${BUILD_ROOT}/runs/${RUN_ID}/test-results.xml"; \
	if [ "${REPORT}" = "yes" ] && [ "${_XTEST_MODE}" != remote ]; then \
		(cd ${_TST_BINDIR:Q} && ${KYUA} report-html -r "$$_rundir/kyua.db" --force --output="$$_rundir/test-report-html"); \
	fi; \
	if [ "${REPORT}" = "yes" ]; then \
		echo "===> full HTML report: ${BUILD_ROOT}/runs/${RUN_ID}/test-report-html/index.html"; \
	fi; \
	rm -rf ${.CURDIR:Q}/${BUILD_ROOT}/runs/latest; \
	cp -a "$$_rundir" ${.CURDIR:Q}/${BUILD_ROOT}/runs/latest; \
	exit $$_rc
.  endif

.PHONY: test _tst_stage

.  if ${_TST_HAS_PROG} == "no" && ${_TST_HAS_TEST} == "no"
_LOCAL_MK_PHASE = local
.    include "${BMK_MKDIR}/mk.local.mk"
.  endif
.endif

.endif # _MK_TST_MK_
