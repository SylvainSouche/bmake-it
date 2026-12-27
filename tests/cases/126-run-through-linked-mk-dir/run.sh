#!/bin/sh
# The mk files reached through a symlink to mk/ in a directory that has no
# scripts/ beside it: `run` found its script with a `cd` that collapsed "mk/.."
# as text, looked for scripts/ beside the link and failed ("cd: .../scripts: No
# such file or directory", "sh: /run-exec.sh"). A build and a run, from the
# workspace and from a module directory.
# @impl 0f87-6a98-7946-1d85
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
REAL=${BMK_REAL_MAKE:-$(PATH=${PATH#*:} command -v bmake)}   # past the harness wrapper, which sets BMK_MKDIR
fail() { echo "FAIL: $*" >&2; exit 1; }
mkdir -p "$ROOT/alias"; ln -s "$BMK_MKDIR" "$ROOT/alias/mk"
linked() { # linked <dir> [args]: bmake in <dir> with the mk files found through the link
    _d=$1; shift
    ( cd "$_d" && env -u BMK_MKDIR MAKESYSPATH="$ROOT/alias/mk:${MAKESYSPATH#*:}" "$REAL" "$@" )
}
W="$ROOT/ws"; mkdir -p "$W/Fw/hello.m/src"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Fw/makefile"
printf 'PROG=hello\n.include <mk.prog.mk>\n' > "$W/Fw/hello.m/makefile"
printf '#include <stdio.h>\nint main(void) { printf("ran-through-link\\n"); return 0; }\n' > "$W/Fw/hello.m/src/main.c"
linked "$W" >"$ROOT/build.log" 2>&1 || { tail -20 "$ROOT/build.log" >&2; fail "the build through the link failed"; }
for d in "$W" "$W/Fw/hello.m"; do
    linked "$d" run PROGRAM=hello >"$ROOT/run.log" 2>&1 || { cat "$ROOT/run.log" >&2; fail "bmake run from $d failed"; }
    grep -q '^ran-through-link' "$ROOT/run.log" || { cat "$ROOT/run.log" >&2; fail "bmake run from $d did not run the program"; }
done

# The ATF Bmake It carries is built by a script that finds contrib/ from its own
# path: the same "mk/.." through the link.
mkdir -p "$W/Fw/t.tst/src"
printf 'TEST_PROG=t_test\n.include <mk.tst.mk>\n' > "$W/Fw/t.tst/makefile"
printf '#include <atf-c.h>\nATF_TC_WITHOUT_HEAD(ok);\nATF_TC_BODY(ok, tc) { ATF_CHECK(1); }\nATF_TP_ADD_TCS(tp) { ATF_TP_ADD_TC(tp, ok); return atf_no_error(); }\n' > "$W/Fw/t.tst/src/t_test.c"
linked "$W" BMK_ATF=bundled >"$ROOT/atf.log" 2>&1 || { tail -20 "$ROOT/atf.log" >&2; fail "building the bundled ATF through the link failed"; }
grep -q '===> building ATF ' "$ROOT/atf.log" || { cat "$ROOT/atf.log" >&2; fail "the bundled ATF was not built"; }
echo "run and bundled ATF: work with the mk files reached through a symlink"
