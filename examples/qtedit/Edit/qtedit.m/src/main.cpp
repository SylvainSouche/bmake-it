#include "I18n.h"
#include "MainWindow.h"
#include "SelfTest.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QLocale>
#include <QTextStream>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("qtedit"));
    QCoreApplication::setApplicationVersion(QStringLiteral("0.1"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("A small Qt text editor, the Qt fixture of Bmake It"));
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption lang({QStringLiteral("l"), QStringLiteral("lang")},
                                  QStringLiteral("Interface language, e.g. fr (default: the system's)."),
                                  QStringLiteral("code"));
    const QCommandLineOption dir(QStringLiteral("i18n-dir"),
                                 QStringLiteral("Look for qtedit_<language>.qm here first."),
                                 QStringLiteral("dir"));
    const QCommandLineOption report(QStringLiteral("i18n-report"),
                                    QStringLiteral("Say which translation file was found, or where it looked."));
    const QCommandLineOption url(QStringLiteral("url"),
                                 QStringLiteral("Open this http or https address at start."),
                                 QStringLiteral("address"));
    const QCommandLineOption pdf(QStringLiteral("print-pdf"),
                                 QStringLiteral("Open the file, print it to this PDF and exit."),
                                 QStringLiteral("file.pdf"));
    const QCommandLineOption self(QStringLiteral("selftest"),
                                  QStringLiteral("Check every feature without a person (use QT_QPA_PLATFORM=offscreen)."));
    const QCommandLineOption cert(QStringLiteral("cert"),
                                  QStringLiteral("Self test: PEM certificate for the local https server."),
                                  QStringLiteral("file"));
    const QCommandLineOption key(QStringLiteral("key"),
                                 QStringLiteral("Self test: its RSA private key, PEM."), QStringLiteral("file"));
    parser.addOptions({lang, dir, report, url, pdf, self, cert, key});
    parser.addPositionalArgument(QStringLiteral("file"), QStringLiteral("Text file to open."));
    parser.process(app);

    MainWindow window;

    if (parser.isSet(self)) {
        window.setInteractive(false);
        SelfTestOptions opt;
        opt.i18nDir = parser.value(dir);
        opt.language = parser.isSet(lang) ? parser.value(lang) : QStringLiteral("fr");
        opt.certFile = parser.value(cert);
        opt.keyFile = parser.value(key);
        return runSelfTest(window, opt);
    }

    const QStringList languages = parser.isSet(lang) ? QStringList{parser.value(lang)}
                                                     : QLocale::system().uiLanguages();
    const I18nResult found = I18n::install(app, languages, parser.value(dir));
    if (parser.isSet(report))
        QTextStream(stdout) << found.explain() << Qt::endl;

    const QStringList files = parser.positionalArguments();
    if (parser.isSet(pdf)) {
        window.setInteractive(false);
        if (files.isEmpty() || !window.loadFile(files.first())) {
            QTextStream(stderr) << "--print-pdf needs a readable text file to print." << Qt::endl;
            return 2;
        }
        return window.printToPdf(parser.value(pdf)) ? 0 : 1;
    }

    window.show();
    if (!files.isEmpty())
        window.loadFile(files.first());
    else if (parser.isSet(url))
        window.openUrl(QUrl::fromUserInput(parser.value(url)));
    return app.exec();
}
