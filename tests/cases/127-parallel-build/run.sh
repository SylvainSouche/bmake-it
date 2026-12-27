#!/bin/sh
# `bmake -j`: a build in parallel does what a build in sequence does
# (parallel-clean-build-fails-obs). Under -j bmake makes a target's sources at
# once and feeds a whole recipe to one shell. So, before the fix: a clean -j
# build stopped every module with "don't know how to make .inputs-hash", the
# framework's failure check ran before its modules had failed, and the workspace
# reported "build complete" with exit status 0 and nothing built; and a module
# skipped for a failed prerequisite ended its framework's recipe (`exit 0`), so
# the modules after it were never attempted.
# @impl 0f87-6b30-ce7d-ded7
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
W="$ROOT/ws"
mk_fw() { mkdir -p "$W/$1"; printf 'PREREQS=%s\n.include <mk.framework.mk>\n' "$2" > "$W/$1/makefile"; }
mk_mod() { # mk_mod <framework/module> <line>...
    _m=$W/$1; shift; mkdir -p "$_m/src"; { printf '%s\n' "$@"; } > "$_m/makefile"
}
mkdir -p "$W"; printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"

# --- a clean build: a library of several sources, a program in a second
# framework, with a grammar and a scanner whose header the scanner includes
mk_fw Base ""
mk_mod Base/libcalc.m 'LIB=calc' 'LIB_SHARED=NO' '.include <mk.lib.mk>'
mkdir -p "$W/Base/include"
: > "$W/Base/include/calc.h"
sum=0
for i in 1 2 3 4 5 6 7 8; do
    printf 'int calc%s(void);\n' "$i" >> "$W/Base/include/calc.h"
    printf '#include "calc.h"\nint calc%s(void) { return %s; }\n' "$i" "$i" > "$W/Base/libcalc.m/src/c$i.c"
done
mk_fw App "Base"
mk_mod App/app.m 'PROG=app' 'LIBS=calc' '.include <mk.prog.mk>'
A="$W/App/app.m/src"
grammar=no
if command -v yacc >/dev/null 2>&1 && command -v lex >/dev/null 2>&1; then grammar=yes; fi
{
    printf '#include <stdio.h>\n#include "calc.h"\n'
    [ "$grammar" = no ] || printf 'int yyparse(void);\n'
    printf 'int main(int argc, char **argv) {\n    (void)argv;\n'
    [ "$grammar" = no ] || printf '    if (argc > 1) return yyparse();\n'
    printf '    (void)argc;\n    printf("sum=%%d\\n", calc1()+calc2()+calc3()+calc4()+calc5()+calc6()+calc7()+calc8());\n    return 0;\n}\n'
} > "$A/main.c"
if [ "$grammar" = yes ]; then
    # the scanner is listed first: only the rules can make the grammar come first
    printf 'SRCS = main.c scan.l parse.y\n' > "$ROOT/srcs"
    cat "$ROOT/srcs" "$W/App/app.m/makefile" > "$ROOT/mf" && cp "$ROOT/mf" "$W/App/app.m/makefile"
    printf '%%{\n#include <stdio.h>\nint yylex(void);\nstatic void yyerror(const char *s) { fputs(s, stderr); }\n%%}\n%%token NUM\n%%%%\ns: NUM ;\n%%%%\n' > "$A/parse.y"
    printf '%%{\n#include "parse.h"\n%%}\n%%%%\n[0-9]+ return NUM;\n.|\\n ;\n%%%%\nint yywrap(void) { return 1; }\n' > "$A/scan.l"
fi

build() { ( cd "$W" && bmake "$@" ) >"$ROOT/build.log" 2>&1; }
show() { cat "$ROOT/build.log" >&2; }
for round in 1 2 3; do
    build clean || { show; fail "clean failed"; }
    build -j8 || { show; fail "round $round: the clean -j8 build failed"; }
    ! grep -q "don't know how to make" "$ROOT/build.log" || { show; fail "round $round: a prerequisite was asked for before it was made"; }
    ! grep -q 'BUILD FAILED\|build FAILED' "$ROOT/build.log" || { show; fail "round $round: a failure was reported"; }
    P=$(find_prog "$W/build" app)
    [ -n "$P" ] || { show; fail "round $round: -j8 reported success and built no program"; }
    out=$(run_prog "$P") || fail "round $round: the program did not run: $out"
    [ "$out" = sum=36 ] || fail "round $round: the program printed '$out'"
done

# run under -j: the program's own output, nothing of bmake's
( cd "$W" && bmake -j8 run PROGRAM=app ) >"$ROOT/run.log" 2>&1 || { cat "$ROOT/run.log" >&2; fail "bmake -j8 run failed"; }
[ "$(tr -d '\r' < "$ROOT/run.log")" = sum=36 ] || { cat "$ROOT/run.log" >&2; fail "bmake -j8 run printed more than the program's output"; }

# --- failures: they are reported, and everything that can be built still is
mk_fw Bad ""
mk_mod Bad/libbad.m 'LIB=bad' 'LIB_SHARED=NO' '.include <mk.lib.mk>'
printf 'this is not C;\n' > "$W/Bad/libbad.m/src/b.c"
for m in first second; do
    mk_mod "Bad/$m.m" "PROG=$m" 'LIBS=bad' '.include <mk.prog.mk>'
    printf 'int main(void) { return 0; }\n' > "$W/Bad/$m.m/src/main.c"
done
mk_mod Bad/zlast.m 'PROG=zlast' '.include <mk.prog.mk>'
printf 'int main(void) { return 0; }\n' > "$W/Bad/zlast.m/src/main.c"
mk_fw After "Bad"
mk_mod After/a.m 'PROG=after' '.include <mk.prog.mk>'
printf 'int main(void) { return 0; }\n' > "$W/After/a.m/src/main.c"

build clean || { show; fail "clean failed"; }
for round in 1 2; do
    rc=0; build -j8 || rc=$?
    [ "$rc" != 0 ] || { show; fail "round $round: a -j8 build with a compile error exited 0"; }
    ! grep -q 'workspace build complete' "$ROOT/build.log" || { show; fail "round $round: a failed build was reported complete"; }
    for m in first second; do
        grep -q "===> module $m.m skipped: prerequisite module libbad.m failed" "$ROOT/build.log" ||
            { show; fail "round $round: $m.m was not reported skipped"; }
    done
    grep -q '===> framework After skipped: prerequisite Bad failed' "$ROOT/build.log" || { show; fail "round $round: After was not skipped"; }
    [ -n "$(find_prog "$W/Bad/zlast.m/build" zlast)" ] || { show; fail "round $round: an independent module was not built"; }
    [ -n "$(find_prog "$W/build" app)" ] || { show; fail "round $round: an independent framework was not built"; }
done

# --- test under -j, where the test tools are here
if command -v kyua >/dev/null 2>&1; then
    rm -rf "$W/Bad" "$W/After"
    mkdir -p "$W/App/t.tst/src"
    printf 'TEST_PROG=t_test\n.include <mk.tst.mk>\n' > "$W/App/t.tst/makefile"
    printf '#include <atf-c.h>\nATF_TC_WITHOUT_HEAD(ok);\nATF_TC_BODY(ok, tc) { ATF_CHECK(1); }\nATF_TP_ADD_TCS(tp) { ATF_TP_ADD_TC(tp, ok); return atf_no_error(); }\n' > "$W/App/t.tst/src/t_test.c"
    build clean || { show; fail "clean failed"; }
    build -j8 test BMK_ATF=bundled || { show; fail "bmake -j8 test failed"; }
    grep -q 't_test:ok  ->  passed' "$ROOT/build.log" || { show; fail "bmake -j8 test did not run the test"; }
    [ "$(grep -c '===> building ATF ' "$ROOT/build.log")" = 1 ] || { show; fail "the bundled ATF was not built exactly once"; }
fi
echo "parallel build: same result as in sequence (grammar: $grammar)"
