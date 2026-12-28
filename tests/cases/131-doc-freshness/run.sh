#!/bin/sh
# docs-freshness-map-req. Every section of the documentation has its line in
# docs/freshness.map, and check-docs.sh reports a section whose sources changed,
# one that has no line and a line whose section is gone. Whether a section of
# this tree is stale is not this case's to say: that is for who edits it.
set -eu
. "$BMK_TESTLIB"
c="$BMK_MKDIR/../tests/harness/check-docs.sh"
command -v git >/dev/null 2>&1 || { echo "skip: no git" >&2; exit 77; }
[ -f "$c" ] || { echo "skip: no $c in this tree" >&2; exit 77; }

# the map of the tree under test
if [ -f "$BMK_MKDIR/../docs/manual.tex" ] && [ -f "$BMK_MKDIR/../docs/freshness.map" ]; then
    sh "$c" map
fi

# the script itself, on a tree of its own
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/tests/harness" "$t/docs" "$t/mk"
cp "$c" "$t/tests/harness/"
d="$t/tests/harness/check-docs.sh"
echo 'one' > "$t/mk/a.mk"
printf '%s\n' '\chapter{C}' '\section{S}' 'text' > "$t/docs/manual.tex"
echo 'never | - | docs/manual.tex | C / S | mk/a.mk' > "$t/docs/freshness.map"

run() {  # run <expected status> <text expected in the output> [args...]
    _want=$1; _text=$2; shift 2
    _rc=0; _out=$(sh "$d" "$@" 2>&1) || _rc=$?
    [ "$_rc" = "$_want" ] || { echo "FAIL: '$*' exit $_rc, not $_want: $_out"; exit 1; }
    case $_out in *"$_text"*) ;; *) echo "FAIL: '$*' lacks '$_text': $_out"; exit 1 ;; esac
}

run 0 '1 never checked'
run 0 'docs/manual.tex | C / S' unchecked
run 0 'stamped 1' stamp docs/manual.tex 'C / S'
run 0 '1 current, 0 stale, 0 never'
run 1 'stamped 0' stamp docs/manual.tex 'C / no such'
echo 'two' > "$t/mk/a.mk"
run 1 'stale: docs/manual.tex: C / S'
run 0 'map OK' map
run 0 'stamped 1' stamp docs/manual.tex
run 0 '1 current, 0 stale'
printf '%s\n' '\section{New}' >> "$t/docs/manual.tex"
run 1 'not in docs/freshness.map' map
printf '%s\n' '\chapter{C}' '\section{New}' > "$t/docs/manual.tex"
run 1 'no such section: docs/manual.tex | C / S' map
echo 'never | - | docs/manual.tex | C / New | mk/gone.mk' > "$t/docs/freshness.map"
run 1 'no such source: mk/gone.mk' map
echo "PASS: doc freshness map"
