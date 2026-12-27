# mk.test.mk — ATF/Kyua-based unit testing (unit-test-atf-kyua-adoption-req)
# Included by mk.prog.mk / mk.lib.mk. A module declares TESTS_CXX=/
# TESTS_C=/TESTS_SH= naming test programs; sources are looked up by
# convention in tests/<name>.cpp / tests/<name>.c / tests/<name>.sh.
# Compiled tests link against atf-c++/atf-c plus this module's own build
# output; all three kinds are registered in a generated Kyuafile and run
# via `kyua test`, agnostic to which kind produced the pass/fail
# (unit-test-feature-for-built-software-req).
#
# Verified end-to-end against MacPorts atf 0.21 / kyua 0.14.1 / lua 5.3.6
# (2026-09-15): compile+link+run+JUnit+HTML all confirmed on a real
# atf-c++ test case, both passing and (deliberately, temporarily) failing.
# Two real toolchain/product bugs surfaced and were fixed as part of this
# verification, not speculative: libc++'s C++17 mode drops std::auto_ptr,
# which MacPorts' atf-c++ 0.21 headers still use (see
# _LIBCPP_ENABLE_CXX17_REMOVED_AUTO_PTR below); and shared libs need an
# @rpath install name plus a matching consumer-side -Wl,-rpath to be
# loadable at all before any install step (see mk.lib.mk/mk.prog.mk).
#
# Extended 2026-09-16: `test-all` retired as a separate target -- REPORT=yes
# on plain `test` now triggers the HTML report instead (report-flag-uniform-
# trigger), and TEST=<name> narrows a run to one declared test
# (test-single-selection-req).

.if !defined(_MK_TEST_MK_)
_MK_TEST_MK_ = 1

.include "${BMK_MKDIR}/mk.crosstest.mk"

KYUA ?= kyua
TESTS_CXX ?=
TESTS_C ?=
TESTS_SH ?=
TEST ?=

.if !empty(TESTS_CXX) || !empty(TESTS_C) || !empty(TESTS_SH)

_TEST_BINDIR = ${.CURDIR}/${BUILD_ROOT}/tests
_KYUAFILE = ${.CURDIR}/${BUILD_ROOT}/tests/Kyuafile

# TEST=<name>: narrow to one declared test. Errors loudly (most likely a
# typo) if <name> matches none of TESTS_CXX/TESTS_C/TESTS_SH -- framework/
# workspace recursion pre-filters which modules it forwards TEST= to, so a
# direct invocation is the only path that can hit this.
# @impl 0f87-6aaa-697c-4c30
.if !empty(TEST)
.  if empty(TESTS_CXX:M${TEST}) && empty(TESTS_C:M${TEST}) && empty(TESTS_SH:M${TEST})
.    error "TEST=${TEST}: no such test declared in ${_CURNAME} (TESTS_CXX=${TESTS_CXX} TESTS_C=${TESTS_C} TESTS_SH=${TESTS_SH})"
.  endif
_TEST_CXX_SEL = ${TESTS_CXX:M${TEST}}
_TEST_C_SEL   = ${TESTS_C:M${TEST}}
_TEST_SH_SEL  = ${TESTS_SH:M${TEST}}
.else
_TEST_CXX_SEL = ${TESTS_CXX}
_TEST_C_SEL   = ${TESTS_C}
_TEST_SH_SEL  = ${TESTS_SH}
.endif

# atf-c++/atf-c compile+link flags -- via pkg-config, confirmed present on
# MacPorts (atf-c++.pc/atf-c.pc) and NetBSD/FreeBSD base; -latf-c++/-latf-c
# fallback kept for hosts without pkg-config for these.
# (also in the prefix of the Kyua that runs them: mk.atf.mk)
.include "${BMK_MKDIR}/mk.atf.mk"
# The tests' ATF library found, or `bmake test` stops here saying what was
# looked for (atf-not-found-is-explained-req) -- not a linker's "unable to
# find library -latf-c++" after everything else is built.
.if make(test) && ${_XTEST_NATIVE_WIN:Uno} != "yes" && ${_ATF_BUNDLED} != "yes"
.  if !empty(_TEST_CXX_SEL)
_ATF_CXX_HOW != set -- atf-c++ '${CXX}' c++; ${_ATF_FOUND_CMD}
.    if !empty(_ATF_CXX_HOW:Mruntime=*)
.      error "TESTS_CXX=${_TEST_CXX_SEL}: ATF's C++ library atf-c++ ${_ATF_RUNTIME_ONLY:S|@RT@|${_ATF_CXX_HOW:S/^runtime=//}|}"
.    elif ${_ATF_CXX_HOW} == "no"
.      error "TESTS_CXX=${_TEST_CXX_SEL}: ATF's C++ library atf-c++ ${_ATF_NOT_FOUND}"
.    endif
.  endif
.  if !empty(_TEST_C_SEL)
_ATF_C_HOW != set -- atf-c '${CC}' c; ${_ATF_FOUND_CMD}
.    if !empty(_ATF_C_HOW:Mruntime=*)
.      error "TESTS_C=${_TEST_C_SEL}: ATF's C library atf-c ${_ATF_RUNTIME_ONLY:S|@RT@|${_ATF_C_HOW:S/^runtime=//}|}"
.    elif ${_ATF_C_HOW} == "no"
.      error "TESTS_C=${_TEST_C_SEL}: ATF's C library atf-c ${_ATF_NOT_FOUND}"
.    endif
.  endif
.endif
.if ${_ATF_BUNDLED} == "yes"
# the ATF Bmake It carries: a native Windows runtime's, or BMK_ATF=bundled
# (mk.atf.mk, mk.atfbmk.mk)
_ATF_CXX_LIBS = ${_ATFB_CXX_LIBS}
_ATF_CXX_CFLAGS = ${_ATFB_CFLAGS}
_ATF_C_LIBS = ${_ATFB_C_LIBS}
_ATF_C_CFLAGS = ${_ATFB_CFLAGS}
.include "${BMK_MKDIR}/mk.atfbmk.mk"
.else
_ATF_CXX_LIBS != ${_ATF_PC_ENV} pkg-config --libs atf-c++ 2>/dev/null || echo -latf-c++
# -D_LIBCPP_ENABLE_CXX17_REMOVED_AUTO_PTR: MacPorts' atf-c++ 0.21 headers
# (tests.hpp) still use std::auto_ptr, which libc++ drops under C++17 mode
# (clang's default since ~16) though libstdc++/gcc keeps it deprecated-but-
# present. No-op under libstdc++ -- confirmed toolchain gap, harmless fix.
_ATF_CXX_CFLAGS != ${_ATF_PC_ENV} pkg-config --cflags atf-c++ 2>/dev/null || echo ""
_ATF_CXX_CFLAGS += -D_LIBCPP_ENABLE_CXX17_REMOVED_AUTO_PTR
_ATF_C_LIBS != ${_ATF_PC_ENV} pkg-config --libs atf-c 2>/dev/null || echo -latf-c
_ATF_C_CFLAGS != ${_ATF_PC_ENV} pkg-config --cflags atf-c 2>/dev/null || echo ""
.endif

# Runtime search path so the test binary can load the module's own
# just-built shared lib without it being installed anywhere -- same
# reasoning as mk.lib.mk/mk.prog.mk's LIBS= rpath handling. No rpath
# concept on Windows.
# @impl 0f87-6aa9-448d-537c
_TEST_RPATH =
.if ${TARGET} != "win"
_TEST_RPATH = -Wl,-rpath,${.CURDIR:Q}/${BUILD_ROOT}/lib
.endif

# What the test binary links against to reach the code under test: a LIB
# module (LIB= defined) has a real linkable library, -l${LIB} as before.
# A PROG module has no such thing -- PROG= produces an executable, not a
# library -- so its test instead links directly against the module's own
# already-compiled objects (from the normal `all` build), excluding
# main.o so the test binary supplies its own main via ATF_INIT_TEST_CASES
# rather than colliding with the module's entry point. This was never
# exercised until a PROG module first declared TESTS_CXX=/TESTS_C=.
# @impl 0f87-6aa9-0267-4adc
# test-link-objects-req: TEST_LINK=objects does the same for a library, for
# tests that reach internals its DLL or shared object does not export (a
# plugin exporting only its entry: OpenRider, 2026-11-02).
# @impl 7854-6ae8-7e85-ac29
TEST_LINK ?= library
.if ${TEST_LINK} != "library" && ${TEST_LINK} != "objects"
.  error "TEST_LINK=${TEST_LINK}: expected library (the default: tests link the built library) or objects (tests link the module's objects, for internals the library does not export)"
.endif
.if defined(LIB) && !empty(LIB) && ${TEST_LINK} == "library"
_TEST_LINK_LIB  = -l${LIB}
_TEST_LINK_OBJS =
.else
_TEST_LINK_LIB  =
_TEST_LINK_OBJS = ${OBJS:N*/main.o}
.endif

_build_tests: ${_ATFB_LIBFILES:U}
	@mkdir -p ${_TEST_BINDIR:Q}
.for _t in ${_TEST_CXX_SEL}
	@echo "===> building test ${_t} (atf-c++)"
	${CXX} ${CXXFLAGS} ${_ATF_CXX_CFLAGS} -I${.CURDIR:Q}/include \
		${.CURDIR:Q}/tests/${_t}.cpp ${_TEST_LINK_OBJS} -o ${_TEST_BINDIR:Q}/${_t} \
		-L${.CURDIR:Q}/${BUILD_ROOT}/lib ${_TEST_LINK_LIB} ${_TEST_RPATH} ${_ATF_CXX_LIBS} ${LDFLAGS}
.endfor
.for _t in ${_TEST_C_SEL}
	@echo "===> building test ${_t} (atf-c)"
	${CC} ${CFLAGS} ${_ATF_C_CFLAGS} -I${.CURDIR:Q}/include \
		${.CURDIR:Q}/tests/${_t}.c ${_TEST_LINK_OBJS} -o ${_TEST_BINDIR:Q}/${_t} \
		-L${.CURDIR:Q}/${BUILD_ROOT}/lib ${_TEST_LINK_LIB} ${_TEST_RPATH} ${_ATF_C_LIBS} ${LDFLAGS}
.endfor
.for _t in ${_TEST_SH_SEL}
	@echo "===> staging test ${_t} (atf-sh)"
	cp ${.CURDIR:Q}/tests/${_t}.sh ${_TEST_BINDIR:Q}/${_t}
	chmod +x ${_TEST_BINDIR:Q}/${_t}
.endfor

_gen_kyuafile:
	@echo 'syntax(2)' > ${_KYUAFILE:Q}
	@echo 'test_suite("'${_CURNAME:Q}'")' >> ${_KYUAFILE:Q}
.for _t in ${_TEST_CXX_SEL} ${_TEST_C_SEL} ${_TEST_SH_SEL}
	@echo 'atf_test_program{name="${_t}"}' >> ${_KYUAFILE:Q}
.endfor

# test: build + run this module's declared (or TEST=-selected) tests,
# report JUnit XML under runs/<RUN_ID>/ (runs/latest kept pointing at
# it, run-history-not-overwritten-req), and exit non-zero if any test
# failed -- the JUnit report is still written either way (a failure is
# exactly when you most want the report). REPORT=yes additionally builds
# the HTML report there too (report-flag-uniform-trigger-v2) --
# `test-all` no longer exists as a separate target.
# test-rebuilds-module-library-req: `all` comes first, so the library (or
# the program's objects) a test links is current. _build_tests only
# builds the test programs; without this a source edit followed by just
# `bmake test` ran the tests against the OLD library, silently (found in
# real use: a test written to fail on the old code passed).
# @impl 0f87-6ac0-c275-6edd
# @impl 0f87-6aa9-0267-4adc
# @impl 0f87-6aaa-72d2-8ffc
test: _xtest_check .WAIT all .WAIT _build_tests .WAIT _gen_kyuafile
.if !empty(_TEST_SH_SEL)
	@. ${BMK_MKDIR:Q}/../scripts/bmk-names.sh; bmk_atfsh_check ${.CURDIR:Q} || exit 1
.endif
	@_rundir=${.CURDIR:Q}/${BUILD_ROOT}/runs/${RUN_ID}; mkdir -p "$$_rundir"; \
	_rc=0; \
	if [ "${_XTEST_MODE}" = remote ]; then \
		echo "===> running the tests on ${_XTEST_RUNNER}"; \
		sh ${_XTEST_SCRIPT:Q} --runner '${_XTEST_RUNNER}' --tests ${_TEST_BINDIR:Q} --out "$$_rundir" --kyua ${KYUA} \
			$$([ "${REPORT}" = "yes" ] && echo --html) \
			--ship "${_XTEST_LIBVAR}=${_XTEST_LIBDIRS:ts::S/\\//g}" || _rc=$$?; \
	else \
	${_XTEST_LOCAL_ENV} (cd ${_TEST_BINDIR:Q} && ${KYUA} test -r "$$_rundir/kyua.db" -k Kyuafile) || _rc=$$?; \
	(cd ${_TEST_BINDIR:Q} && ${KYUA} report-junit -r "$$_rundir/kyua.db" --output="$$_rundir/test-results.xml"); \
	fi; \
	echo "===> test results: ${BUILD_ROOT}/runs/${RUN_ID}/test-results.xml"; \
	if [ "${REPORT}" = "yes" ] && [ "${_XTEST_MODE}" != remote ]; then \
		(cd ${_TEST_BINDIR:Q} && ${KYUA} report-html -r "$$_rundir/kyua.db" --force --output="$$_rundir/test-report-html"); \
	fi; \
	if [ "${REPORT}" = "yes" ]; then \
		echo "===> full HTML report: ${BUILD_ROOT}/runs/${RUN_ID}/test-report-html/index.html"; \
	fi; \
	rm -rf ${.CURDIR:Q}/${BUILD_ROOT}/runs/latest; \
	cp -a "$$_rundir" ${.CURDIR:Q}/${BUILD_ROOT}/runs/latest; \
	exit $$_rc

.elif !defined(_BMK_TST)
test:
.if !empty(TEST)
	@echo "error: TEST=${TEST} requested but ${_CURNAME} declares no tests at all" >&2; exit 1
.else
	@echo "no TESTS_CXX/TESTS_C/TESTS_SH declared in ${_CURNAME}"
.endif
.endif

.PHONY: test _build_tests _gen_kyuafile

.endif # _MK_TEST_MK_
