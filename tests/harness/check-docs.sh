#!/bin/sh
# check-docs.sh: which parts of the documentation have gone stale.
# docs/freshness.map has one line per section:
#     checked | digest | document | section | sources
# checked  when someone last read the section against its sources (UTC), or
#          never
# digest   what the sources held then; the section is stale once they differ
# sources  files and patterns, from the root of the tree, that the section
#          describes; - for text with nothing to go stale against
#
#   check-docs.sh                        report stale sections and map errors
#   check-docs.sh map                    map errors only (case 131)
#   check-docs.sh unchecked              list the sections never checked
#   check-docs.sh stamp DOC [SECTION]    record that they were checked now
#
# @impl 0f87-6b32-2558-f0cc
# Exits 1 on a stale section or a map error: a section not in the map, a line
# for a section that is gone, a source that matches no file. A section never
# checked is counted and listed, and is not an error.
set -u
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
MAP=docs/freshness.map
cd "$ROOT" || exit 1
command -v git >/dev/null 2>&1 || { echo "check-docs: needs git (git hash-object)" >&2; exit 1; }
[ -f "$MAP" ] || { echo "check-docs: no $ROOT/$MAP" >&2; exit 1; }

T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# the sections of every document, one "document | section" per line
sections() {
    for d in README.md VERSION.md contrib/README.md tests/README.md \
             examples/*/README.md docs/manual.tex docs/spec/*.md \
             man/man5/*.5 man/man7/*.7; do
        [ -f "$d" ] || continue
        case $d in
        docs/manual.tex)
            # "Chapter / Section"; a chapter without sections is itself one
            awk -v d="$d" '
                function title(s) {
                    sub(/^\\(chapter|section)\{/, "", s); sub(/\}[[:space:]]*$/, "", s)
                    gsub(/\\texttt\{/, "", s); gsub(/\}/, "", s)
                    return s
                }
                function flush() { if (ch != "" && n == 0) print d " | " ch }
                /^\\chapter\{/ { flush(); ch = title($0); n = 0 }
                /^\\section\{/ { print d " | " ch " / " title($0); n++ }
                END { flush() }
            ' "$d" ;;
        README.md)
            awk -v d="$d" '
                /^```/ { code = !code }
                !code && /^## / { print d " | " substr($0, 4) }
            ' "$d" ;;
        *)  echo "$d | *" ;;
        esac
    done
}

# digest of the files a source list names; fails naming one that matches nothing
digest() {
    : > "$T/sum"
    set -f; _list=$1; set +f
    for _f in $_list; do
        [ -f "$_f" ] || { echo "$_f"; return 1; }
        echo "$_f $(git hash-object "$_f")" >> "$T/sum"
    done
    git hash-object --stdin < "$T/sum" | cut -c1-12
}

# a map line into ts, dg, doc, sec, src
split() {
    ts=${1%% | *}; _r=${1#* | }
    dg=${_r%% | *}; _r=${_r#* | }
    doc=${_r%% | *}; _r=${_r#* | }
    sec=${_r%% | *}; src=${_r#* | }
}

cmd=${1:-report}
case $cmd in
stamp)
    [ $# -ge 2 ] || { echo "usage: check-docs.sh stamp DOC [SECTION]" >&2; exit 1; }
    want_doc=$2; want_sec=${3:-}
    now=$(date -u +%Y-%m-%dT%H:%MZ)
    n=0; bad=0
    while IFS= read -r line; do
        case $line in ''|'#'*) printf '%s\n' "$line"; continue ;; esac
        split "$line"
        if [ "$doc" = "$want_doc" ] && [ "$src" != - ] &&
           { [ -z "$want_sec" ] || [ "$sec" = "$want_sec" ]; }; then
            if new=$(digest "$src"); then
                line="$now | $new | $doc | $sec | $src"; n=$((n + 1))
            else
                echo "check-docs: $doc: $sec: no such source: $new" >&2; bad=1
            fi
        fi
        printf '%s\n' "$line"
    done < "$MAP" > "$T/map"
    cat "$T/map" > "$MAP"
    echo "check-docs: stamped $n section(s)"
    [ "$n" -gt 0 ] && [ "$bad" = 0 ]
    exit ;;
report|map|unchecked) ;;
*)  echo "check-docs: unknown command: $cmd" >&2; exit 1 ;;
esac

sections > "$T/have"
grep -v -e '^#' -e '^$' "$MAP" > "$T/lines"
awk -F ' [|] ' '{ print $3 " | " $4 }' "$T/lines" > "$T/listed"
errors=0; stale=0; never=0; ok=0
err() { echo "check-docs: $*" >&2; errors=$((errors + 1)); }

sort "$T/have" | uniq -d > "$T/dup"
while IFS= read -r s; do err "two sections have one name: $s"; done < "$T/dup"
grep -v -x -F -f "$T/listed" "$T/have" > "$T/new"
while IFS= read -r s; do
    err "not in $MAP; add: never | - | $s | <sources>"
done < "$T/new"
grep -v -x -F -f "$T/have" "$T/listed" > "$T/gone"
while IFS= read -r s; do err "in $MAP, and no such section: $s"; done < "$T/gone"

while IFS= read -r line; do
    split "$line"
    [ "$src" = - ] && continue
    now=$(digest "$src") || { err "$doc: $sec: no such source: $now"; continue; }
    if [ "$ts" = never ]; then
        never=$((never + 1))
        [ "$cmd" = unchecked ] && echo "$doc | $sec"
    elif [ "$now" != "$dg" ]; then
        stale=$((stale + 1))
        [ "$cmd" = report ] &&
            echo "stale: $doc: $sec (checked $ts; changed since: one of $src)"
    else
        ok=$((ok + 1))
    fi
done < "$T/lines"

case $cmd in
report)    echo "check-docs: $ok current, $stale stale, $never never checked, $errors map error(s)"
           [ "$errors" = 0 ] && [ "$stale" = 0 ] ;;
map)       [ "$errors" = 0 ] && echo "check-docs: map OK" ;;
unchecked) [ "$errors" = 0 ] ;;
esac
