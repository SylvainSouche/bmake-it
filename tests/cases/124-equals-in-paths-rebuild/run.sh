#!/bin/sh
# An "=" in a path that reaches a dependency line: a newer bmake (20260406) reads
# the word as a target-local assignment and drops it and every source after it on
# the line (bmake-equals-source-ends-dependency-line-obs). Nothing failed, but a
# changed library did not relink and a changed header did not recompile: the
# build went stale silently. (1) "=" in the workspace, framework and module names
# and in a PARENT_WS path: a changed library relinks the program, a touched header
# of either prerequisite framework recompiles it. The libraries are static: a
# change must be linked in on every platform (a Windows program need not relink
# for a DLL whose exports did not change, and lld leaves its import library as
# it was), so the program's output says whether it was. (2) the mk files installed in a
# directory named with "=": a header included after bmk_export.h still counts.
# @impl 0f87-6b1a-9850-4413
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
REAL=${BMK_REAL_MAKE:-$(PATH=${PATH#*:} command -v bmake)}   # past the harness wrapper, to choose BMK_MKDIR
fail() { echo "FAIL: $*" >&2; exit 1; }
linked()   { grep -qE -- "-o [^ ]*/bin/$(prog_name x)( |\$)" "$1"; }
compiled() { grep -q "src/main.c" "$1"; }
mk_at() { # mk_at <mk dir> <dir> [args]: bmake in <dir> with the mk files of <mk dir>
    _mk=$1; _d=$2; shift 2
    ( cd "$_d" && env -u BMK_MKDIR MAKESYSPATH="$_mk:${MAKESYSPATH#*:}" "$REAL" BMK_MKDIR="$_mk" "$@" )
}

# --- (1) "=" in names and in a PARENT_WS path ------------------------------------
P="$ROOT/par=ent"; W="$ROOT/p=p/w=w"
mkdir -p "$P/P=P/libh.m/src" "$P/P=P/include" "$W/F=F/libm=m.m/src" "$W/F=F/include" "$W/BF=F/m=m.m/src"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$P/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$P/P=P/makefile"
printf 'LIB=h\nLIB_SHARED=NO\n.include <mk.lib.mk>\n' > "$P/P=P/libh.m/makefile"
printf 'int h(void);\n' > "$P/P=P/include/h.h"
printf '#include "h.h"\nint h(void) { return 1; }\n' > "$P/P=P/libh.m/src/h.c"
printf 'PARENT_WS=%s\n.include <mk.workspace.mk>\n' "$P" > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/F=F/makefile"
printf 'PREREQS=F=F P=P\n.include <mk.framework.mk>\n' > "$W/BF=F/makefile"
printf 'LIB=g\nLIB_SHARED=NO\n.include <mk.lib.mk>\n' > "$W/F=F/libm=m.m/makefile"
printf 'int greet(void);\n' > "$W/F=F/include/greet.h"
printf '#include "greet.h"\nint greet(void) { return 2; }\n' > "$W/F=F/libm=m.m/src/g.c"
printf 'PROG=x\nLIBS=g h\n.include <mk.prog.mk>\n' > "$W/BF=F/m=m.m/makefile"
printf '#include <stdio.h>\n#include "greet.h"\n#include "h.h"\nint main(void) { printf("%%d\\n", greet() * 10 + h()); return 0; }\n' > "$W/BF=F/m=m.m/src/main.c"
( cd "$P" && bmake >"$ROOT/p.log" 2>&1 ) || { tail -20 "$ROOT/p.log" >&2; fail "the parent workspace did not build"; }
( cd "$W" && bmake >"$ROOT/w.log" 2>&1 ) || { tail -20 "$ROOT/w.log" >&2; fail "the workspace did not build"; }
step() { ( cd "$W" && bmake >"$ROOT/$1.log" 2>&1 ) || { tail -20 "$ROOT/$1.log" >&2; fail "$1: the build failed"; }; }
prints() { run_prog "$(find_prog "$W/BF=F/m=m.m/build" x)"; }
[ "$(prints)" = 21 ] || fail "the program prints $(prints), not 21"
step same
if linked "$ROOT/same.log" || compiled "$ROOT/same.log"; then cat "$ROOT/same.log" >&2; fail "nothing changed, and the program was rebuilt"; fi
sleep 1; printf '#include "greet.h"\nint greet(void) { return 3; }\n' > "$W/F=F/libm=m.m/src/g.c"; step lib-g
[ "$(prints)" = 31 ] || { cat "$ROOT/lib-g.log" >&2; fail "a changed library of a framework named with = did not relink the program (it prints $(prints), not 31)"; }
sleep 1; printf '#include "h.h"\nint h(void) { return 5; }\n' > "$P/P=P/libh.m/src/h.c"
( cd "$P" && bmake >"$ROOT/p2.log" 2>&1 ) || fail "the parent workspace did not rebuild"
step lib-h
[ "$(prints)" = 35 ] || { cat "$ROOT/lib-h.log" >&2; fail "a changed library of a PARENT_WS path with = did not relink the program (it prints $(prints), not 35)"; }
for hdr in "$W/F=F/include/greet.h" "$P/P=P/include/h.h"; do
    sleep 1; touch "$hdr"; step header
    compiled "$ROOT/header.log" || { cat "$ROOT/header.log" >&2; fail "touching $hdr did not recompile the program"; }
done

# --- (2) the mk files in a directory named with "=" ------------------------------
M="$ROOT/mk=dir"; mkdir -p "$M"
cp -R "$BMK_MKDIR" "$M/mk"; cp -R "$BMK_MKDIR/../scripts" "$M/scripts"; cp -R "$BMK_MKDIR/../include" "$M/include"
V="$ROOT/ws2"; mkdir -p "$V/Fw/x.m/src" "$V/Fw/include"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$V/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$V/Fw/makefile"
printf 'PROG=x\n.include <mk.prog.mk>\n' > "$V/Fw/x.m/makefile"
printf '#include "bmk_export.h"\n#include "later.h"\n' > "$V/Fw/include/first.h"
printf '#define LATER 1\n' > "$V/Fw/include/later.h"
printf '#include <stdio.h>\n#include "first.h"\nint main(void) { printf("%%d\\n", LATER); return 0; }\n' > "$V/Fw/x.m/src/main.c"
mk_at "$M/mk" "$V" >"$ROOT/m1.log" 2>&1 || { tail -20 "$ROOT/m1.log" >&2; fail "the build with the mk files under mk=dir failed"; }
sleep 1; printf '#define LATER 2\n' > "$V/Fw/include/later.h"
mk_at "$M/mk" "$V" >"$ROOT/m2.log" 2>&1 || { tail -20 "$ROOT/m2.log" >&2; fail "the rebuild with the mk files under mk=dir failed"; }
compiled "$ROOT/m2.log" || { cat "$ROOT/m2.log" >&2; fail "with the mk files under mk=dir, a header included after bmk_export.h did not recompile"; }
echo "equals in paths: rebuilds OK"
