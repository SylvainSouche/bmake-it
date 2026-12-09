#!/bin/sh
# qt-tool.sh <tool> [args...] -- runs a Qt tool (moc, uic, rcc) for mk.qt.mk.
#
# On Cygwin the Qt tools are native Windows programs: they do not understand
# /cygdrive/c/... or /tmp/..., so every absolute path among the arguments
# (also after -I, -F and -o) is turned into its C:/... form first, and the
# file names `rcc --list` prints are turned back, so make can use them as
# prerequisites. Anywhere else the tool is simply run.
# @impl 0f87-6b19-389d-0387
case "$(uname -s)" in
    CYGWIN*|MSYS*|MINGW*) ;;
    *) exec "$@" ;;
esac
tool=$1; shift
list=no
n=$#
while [ "$n" -gt 0 ]; do
    a=$1; shift
    case "$a" in
        --list) list=yes ;;
        -[IFo]/*) p=${a#-?}; a=${a%"$p"}$(cygpath -m "$p") ;;
        /*) a=$(cygpath -m "$a") ;;
    esac
    set -- "$@" "$a"
    n=$((n - 1))
done
if [ "$list" = yes ]; then
    "$tool" "$@" | while IFS= read -r l; do cygpath -u "$l"; done
    exit 0
fi
exec "$tool" "$@"
