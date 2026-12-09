#include "I18n.h"

#include <QCoreApplication>
#include <QDir>
#include <QLocale>
#include <QPair>
#include <QStandardPaths>
#include <QTranslator>

namespace {
using Route = QPair<QString, QString>; /* name, directory */

QList<Route> routes(const QString &explicitDir)
{
    QList<Route> r;
    auto add = [&r](const QString &name, const QString &dir) {
        for (const Route &have : r)
            if (QDir::cleanPath(have.second) == QDir::cleanPath(dir))
                return;
        r << Route(name, dir);
    };
    if (!explicitDir.isEmpty())
        add(QStringLiteral("--i18n-dir"), explicitDir);
    const QString env = qEnvironmentVariable("QTEDIT_I18N_DIR");
    if (!env.isEmpty())
        add(QStringLiteral("QTEDIT_I18N_DIR"), env);
    const QString exe = QCoreApplication::applicationDirPath();
    add(QStringLiteral("next to the program"), exe + QStringLiteral("/translations"));
    add(QStringLiteral("installed share directory"),
        QDir::cleanPath(exe + QStringLiteral("/../share/qtedit/translations")));
    const QStringList data = QStandardPaths::standardLocations(QStandardPaths::AppDataLocation);
    for (const QString &d : data)
        add(QStringLiteral("platform data directory"), d + QStringLiteral("/translations"));
    return r;
}
} // namespace

QString I18nResult::explain() const
{
    if (!file.isEmpty())
        return QStringLiteral("language %1: loaded %2 (found by: %3)").arg(language, file, route);
    if (sourceLanguage)
        return QStringLiteral("language %1: the source language, no translation file needed").arg(language);
    return QStringLiteral("language %1: no translation file qtedit_<language>.qm found, using the "
                          "English source texts. Looked in: %2")
        .arg(language, searched.join(QStringLiteral(", ")));
}

QStringList I18n::searchDirs(const QString &explicitDir)
{
    QStringList dirs;
    for (const Route &r : routes(explicitDir))
        dirs << r.second;
    return dirs;
}

I18nResult I18n::install(QCoreApplication &app, const QStringList &uiLanguages,
                         const QString &explicitDir)
{
    I18nResult result;
    result.language = uiLanguages.value(0);
    const QList<Route> where = routes(explicitDir);
    for (const Route &r : where)
        result.searched << r.second;

    for (const QString &lang : uiLanguages) {
        const QLocale locale(lang);
        if (locale.language() == QLocale::English || locale.language() == QLocale::C) {
            result.language = lang;
            result.sourceLanguage = true;
            return result;
        }
        for (const Route &r : where) {
            auto *translator = new QTranslator(&app);
            if (translator->load(locale, QStringLiteral("qtedit"), QStringLiteral("_"), r.second)) {
                app.installTranslator(translator);
                result.language = lang;
                result.file = translator->filePath();
                result.route = r.first;
                return result;
            }
            delete translator;
        }
    }
    return result;
}
