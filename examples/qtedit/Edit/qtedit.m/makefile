# A small Qt text editor used as the Qt fixture for Bmake It. It needs
# mk.qt.mk (docs/spec/90-qt-development.md), which does not exist yet:
# QT_MODULES= is the whole Qt declaration, everything else is discovered.
PROG=qtedit
LIBS=
QT_MODULES = Core Gui Widgets Network PrintSupport
.if !defined(BMK_MKDIR)
BMK_MKDIR := ${.PARSEDIR}/../../../../mk
.endif
.include "${BMK_MKDIR}/mk.prog.mk"
