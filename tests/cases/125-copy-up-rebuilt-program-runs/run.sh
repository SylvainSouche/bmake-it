#!/bin/sh
# A program run from the framework's and the workspace's bin/ after a rebuild:
# copy-up used to write onto the old file (same inode), and macOS then killed the
# rebuilt program at exec, exit 137 and no output
# (copy-up-overwrites-binary-in-place-obs). Each copy is now a new file renamed
# over the old one: the program runs and prints the new value, and its copies are
# new files.
# @impl 0f87-6b1a-9ff1-7307
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
W="$ROOT/ws"; mkdir -p "$W/Fw/hello.m/src"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Fw/makefile"
printf 'PROG=hello\n.include <mk.prog.mk>\n' > "$W/Fw/hello.m/makefile"
version() { printf '#include <stdio.h>\nint main(void) { printf("v%s\\n"); return 0; }\n' "$1" > "$W/Fw/hello.m/src/main.c"; }
build() { ( cd "$W" && bmake >"$ROOT/build.log" 2>&1 ) || { tail -20 "$ROOT/build.log" >&2; fail "the build failed"; }; }
inode() { ls -i "$1" | awk '{print $1}'; }
version 1; build
FW=$(find_prog "$W/Fw/build" hello); WS=$(find_prog "$W/build" hello)
[ -n "$FW" ] && [ -n "$WS" ] || fail "no copied-up program in the framework's or the workspace's bin/"
for p in "$FW" "$WS"; do
    out=$(run_prog "$p") || fail "$p did not run: $out"
    [ "$out" = v1 ] || fail "$p printed '$out', not v1"
done
i_fw=$(inode "$FW"); i_ws=$(inode "$WS")
sleep 1; version 2; build
for p in "$FW" "$WS"; do
    rc=0; out=$(run_prog "$p") || rc=$?
    [ "$rc" = 0 ] || fail "the rebuilt $p did not run (exit $rc): $out"
    [ "$out" = v2 ] || fail "the rebuilt $p printed '$out', not v2"
done
[ "$(inode "$FW")" != "$i_fw" ] && [ "$(inode "$WS")" != "$i_ws" ] || fail "copy-up wrote onto the old file instead of a new one"
ls -a "$W/Fw/build"/*/bin "$W/build"/*/bin | grep -q '^\.copy-up\.' && fail "a temporary copy was left behind"
echo "copy-up: the rebuilt program runs from every bin/"
