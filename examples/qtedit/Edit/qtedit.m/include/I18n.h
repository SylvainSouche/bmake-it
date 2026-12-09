#pragma once
#include <QString>
#include <QStringList>

class QCoreApplication;

/* Result of looking for a translation: says what was searched and what was
 * found, so a missing file is explained instead of silently ignored. */
struct I18nResult {
    QString language;      /* language that was asked for, e.g. "fr-FR" */
    QString file;          /* translation file that was loaded, empty if none */
    QString route;         /* which search route found it */
    QStringList searched;  /* every directory looked in, in order */
    bool sourceLanguage = false; /* English: the strings in the code, no file */
    QString explain() const;
};

namespace I18n {
/* Search order: --i18n-dir, $QTEDIT_I18N_DIR, <exe>/translations,
 * <exe>/../share/qtedit/translations, then the platform data directories. */
QStringList searchDirs(const QString &explicitDir);
I18nResult install(QCoreApplication &app, const QStringList &uiLanguages,
                   const QString &explicitDir);
}
