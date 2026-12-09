#pragma once
#include <QString>

class MainWindow;

/* Headless checks of every feature, for CI under QT_QPA_PLATFORM=offscreen.
 * Prints one PASS/FAIL/SKIP line per check, with the reason for a skip.
 * Returns 0 when nothing failed. */
struct SelfTestOptions {
    QString i18nDir;      /* directory holding qtedit_<lang>.qm files */
    QString language;     /* language to check, e.g. "fr" */
    QString certFile;     /* PEM certificate for the local https server */
    QString keyFile;      /* PEM private key (RSA) for it */
};
int runSelfTest(MainWindow &window, const SelfTestOptions &opt);
