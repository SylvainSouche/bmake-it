#include "SelfTest.h"
#include "I18n.h"
#include "MainWindow.h"
#include "TextStatsWorker.h"
#include "UrlFetcher.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QHostAddress>
#include <QPlainTextEdit>
#include <QSslCertificate>
#include <QSslConfiguration>
#include <QSslKey>
#include <QSslSocket>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTextStream>
#include <QThread>
#include <QTimer>
#include <memory>

#if QT_VERSION >= QT_VERSION_CHECK(6, 4, 0)
#include <QSslServer>
#define QTEDIT_HAVE_SSLSERVER 1
#endif

namespace {

struct Report {
    int passed = 0, failed = 0, skipped = 0;
    QTextStream out{stdout};
    void pass(const QString &name, const QString &detail = QString())
    {
        ++passed;
        out << "PASS " << name << (detail.isEmpty() ? QString() : QStringLiteral(": ") + detail) << Qt::endl;
    }
    void fail(const QString &name, const QString &why)
    {
        ++failed;
        out << "FAIL " << name << ": " << why << Qt::endl;
    }
    void skip(const QString &name, const QString &why)
    {
        ++skipped;
        out << "SKIP " << name << ": " << why << Qt::endl;
    }
    void check(bool ok, const QString &name, const QString &okDetail, const QString &why)
    {
        if (ok)
            pass(name, okDetail);
        else
            fail(name, why);
    }
};

QByteArray readAll(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

void checkI18n(Report &r, const SelfTestOptions &opt)
{
    /* A language nobody translated: must be explained, must not break. */
    const I18nResult missing = I18n::install(*QCoreApplication::instance(), {QStringLiteral("sw")}, opt.i18nDir);
    r.check(missing.file.isEmpty() && !missing.sourceLanguage && !missing.searched.isEmpty()
                && missing.explain().contains(QStringLiteral("Looked in")),
            QStringLiteral("i18n: missing language is explained"), missing.explain(),
            QStringLiteral("expected no file and a list of searched directories, got: ") + missing.explain());

    const I18nResult english = I18n::install(*QCoreApplication::instance(), {QStringLiteral("en-US")}, opt.i18nDir);
    r.check(english.sourceLanguage && english.file.isEmpty(), QStringLiteral("i18n: English needs no file"),
            english.explain(), QStringLiteral("English should be the source language: ") + english.explain());

    const QString before = MainWindow::tr("&Open...");
    const I18nResult found = I18n::install(*QCoreApplication::instance(), {opt.language}, opt.i18nDir);
    if (found.file.isEmpty()) {
        r.fail(QStringLiteral("i18n: file lookup (%1)").arg(opt.language), found.explain());
        return;
    }
    r.pass(QStringLiteral("i18n: file lookup (%1)").arg(opt.language), found.explain());
    const QString after = MainWindow::tr("&Open...");
    r.check(after != before, QStringLiteral("i18n: tr() uses the file"),
            QStringLiteral("\"%1\" -> \"%2\"").arg(before, after),
            QStringLiteral("\"%1\" was not translated").arg(before));
    const QString one = MainWindow::tr("%n line(s)", "", 1), two = MainWindow::tr("%n line(s)", "", 2);
    r.check(one != two && two != QStringLiteral("2 line(s)"), QStringLiteral("i18n: plural forms"),
            QStringLiteral("\"%1\" / \"%2\"").arg(one, two),
            QStringLiteral("plural forms not applied: \"%1\" / \"%2\"").arg(one, two));
}

void checkFiles(Report &r, MainWindow &w, const QString &dir)
{
    const QByteArray resource = readAll(QStringLiteral(":/sample.txt"));
    r.check(QString::fromUtf8(resource).contains(QStringLiteral("日本語")), QStringLiteral("resource: :/sample.txt"),
            QStringLiteral("%1 bytes").arg(resource.size()), QStringLiteral("embedded resource missing or damaged"));

    const bool opened = w.loadFile(QStringLiteral(":/sample.txt"));
    r.check(opened && w.editor()->toPlainText().toUtf8() == resource, QStringLiteral("file: open"),
            QStringLiteral("UTF-8 text loaded unchanged"), QStringLiteral("text differs from the resource"));

    const QString out = dir + QStringLiteral("/saved.txt");
    const bool saved = w.saveFile(out);
    r.check(saved && readAll(out) == resource, QStringLiteral("file: save and read back"),
            QStringLiteral("byte for byte"), QStringLiteral("saved file differs from what was opened"));

    r.check(!w.loadFile(dir + QStringLiteral("/does-not-exist.txt")), QStringLiteral("file: missing file refused"),
            QStringLiteral("returned false with a message"), QStringLiteral("opening a missing file succeeded"));

    const QString bad = dir + QStringLiteral("/binary.txt");
    QFile f(bad);
    if (f.open(QIODevice::WriteOnly))
        f.write("ok \xff\xfe broken");
    f.close();
    r.check(!w.loadFile(bad), QStringLiteral("file: invalid UTF-8 refused"),
            QStringLiteral("not opened, explained"), QStringLiteral("invalid UTF-8 was opened"));
}

void checkClipboard(Report &r, MainWindow &w)
{
    QPlainTextEdit *e = w.editor();
    e->setPlainText(QStringLiteral("copy me — ça"));
    e->selectAll();
    e->copy();
    const QString onClipboard = QGuiApplication::clipboard()->text();
    e->clear();
    e->paste();
    r.check(onClipboard == QStringLiteral("copy me — ça") && e->toPlainText() == onClipboard,
            QStringLiteral("clipboard: copy and paste"),
            QStringLiteral("platform \"%1\"").arg(QGuiApplication::platformName()),
            QStringLiteral("clipboard held \"%1\", editor holds \"%2\" (platform \"%3\")")
                .arg(onClipboard, e->toPlainText(), QGuiApplication::platformName()));
}

void checkThread(Report &r, MainWindow &w)
{
    const QString text = QStringLiteral("one two\nthree\n");
    const int generation = 4242;
    bool got = false;
    int lines = -1, words = -1, chars = -1;
    QByteArray sha;
    QEventLoop loop;
    QObject::connect(w.worker(), &TextStatsWorker::statsReady, &loop,
                     [&](int g, int l, int wd, int c, const QByteArray &h) {
                         if (g != generation)
                             return;
                         got = true;
                         lines = l; words = wd; chars = c; sha = h;
                         loop.quit();
                     });
    QTimer::singleShot(5000, &loop, &QEventLoop::quit);
    emit w.needStats(text, generation);
    loop.exec();
    if (!got) {
        r.fail(QStringLiteral("thread: statistics"), QStringLiteral("no answer from the worker thread in 5 s"));
        return;
    }
    const QByteArray want = QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Sha256).toHex();
    r.check(lines == 3 && words == 3 && chars == 14 && sha == want, QStringLiteral("thread: statistics"),
            QStringLiteral("%1 lines, %2 words, %3 characters").arg(lines).arg(words).arg(chars),
            QStringLiteral("got %1/%2/%3 and a %4 hash").arg(lines).arg(words).arg(chars)
                .arg(sha == want ? QStringLiteral("right") : QStringLiteral("wrong")));
    QThread *ran = w.worker()->lastThread();
    r.check(ran && ran != QThread::currentThread(), QStringLiteral("thread: ran off the main thread"),
            QStringLiteral("worker thread differs from the main thread"),
            QStringLiteral("the computation ran on the main thread"));
}

void checkPrint(Report &r, MainWindow &w, const QString &dir)
{
    w.editor()->setPlainText(QStringLiteral("Printed by qtedit\nsecond line\n"));
    const QString pdf = dir + QStringLiteral("/out.pdf");
    const bool ok = w.printToPdf(pdf);
    const QByteArray head = readAll(pdf).left(5);
    r.check(ok && head == "%PDF-", QStringLiteral("print: to a PDF file"),
            QStringLiteral("%1 bytes").arg(QFile(pdf).size()),
            QStringLiteral("no valid PDF written (starts with \"%1\")").arg(QString::fromLatin1(head)));
}

#ifdef QTEDIT_HAVE_SSLSERVER
void checkHttps(Report &r, MainWindow &w, const SelfTestOptions &opt)
{
    const QString name = QStringLiteral("https: download");
    if (!QSslSocket::supportsSsl()) {
        r.skip(name, QStringLiteral("this Qt has no TLS backend (available: %1)")
                         .arg(QSslSocket::availableBackends().join(QStringLiteral(", "))));
        return;
    }
    /* Qt's Schannel backend (the default on Windows) cannot serve TLS from a PEM
     * key, and the test needs a server of its own: say so, instead of failing. */
    if (QSslSocket::activeBackend() == QLatin1String("schannel")) {
        const QString why = QStringLiteral(
            "the test server needs Qt's OpenSSL backend, and this run uses Schannel, which cannot serve TLS "
            "from a PEM key; set QT_TLS_BACKEND=openssl and put libssl-3-x64.dll and libcrypto-3-x64.dll on the PATH");
        r.skip(QStringLiteral("https: unknown certificate refused"), why);
        r.skip(name, why);
        return;
    }
    if (opt.certFile.isEmpty() || opt.keyFile.isEmpty()) {
        r.skip(name, QStringLiteral("no test certificate given: pass --cert and --key "
                                    "(self-signed, RSA, subjectAltName IP:127.0.0.1)"));
        return;
    }
    QFile cf(opt.certFile), kf(opt.keyFile);
    if (!cf.open(QIODevice::ReadOnly) || !kf.open(QIODevice::ReadOnly)) {
        r.fail(name, QStringLiteral("cannot read the certificate or key file"));
        return;
    }
    const QSslCertificate cert(&cf, QSsl::Pem);
    const QSslKey key(&kf, QSsl::Rsa, QSsl::Pem);
    if (cert.isNull() || key.isNull()) {
        r.fail(name, QStringLiteral("the certificate or the key is not valid PEM (the key must be RSA)"));
        return;
    }

    const QString body = QStringLiteral("Hello over https — é 日本語\n");
    QSslServer server;
    QSslConfiguration config = QSslConfiguration::defaultConfiguration();
    config.setLocalCertificate(cert);
    config.setPrivateKey(key);
    server.setSslConfiguration(config);
    if (!server.listen(QHostAddress::LocalHost, 0)) {
        r.fail(name, QStringLiteral("cannot listen on 127.0.0.1: %1").arg(server.errorString()));
        return;
    }
    QObject::connect(&server, &QSslServer::pendingConnectionAvailable, &server, [&server, body] {
        while (QTcpSocket *s = server.nextPendingConnection()) {
            auto request = std::make_shared<QByteArray>();
            QObject::connect(s, &QTcpSocket::readyRead, s, [s, request, body] {
                request->append(s->readAll());
                if (!request->contains("\r\n\r\n") || !s->isOpen())
                    return;
                const QByteArray payload = body.toUtf8();
                s->write("HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: "
                         + QByteArray::number(payload.size()) + "\r\nConnection: close\r\n\r\n" + payload);
                s->disconnectFromHost();
                request->clear();
            });
            QObject::connect(s, &QTcpSocket::disconnected, s, &QObject::deleteLater);
        }
    });
    const QUrl url(QStringLiteral("https://127.0.0.1:%1/doc.txt").arg(server.serverPort()));

    /* A client that does not know the certificate must refuse it. */
    {
        UrlFetcher stranger;
        QString why;
        bool done = false;
        QEventLoop loop;
        QObject::connect(&stranger, &UrlFetcher::failed, &loop, [&](const QString &m) { why = m; done = true; loop.quit(); });
        QObject::connect(&stranger, &UrlFetcher::finished, &loop, [&] { done = true; loop.quit(); });
        QTimer::singleShot(10000, &loop, &QEventLoop::quit);
        stranger.fetch(url);
        loop.exec();
        r.check(done && stranger.refusedByTls(), QStringLiteral("https: unknown certificate refused"), why,
                !done ? QStringLiteral("no answer in 10 s")
                      : (why.isEmpty() ? QStringLiteral("a certificate nobody vouched for was accepted")
                                       : QStringLiteral("the connection failed, but not as a refused certificate: ") + why));
    }

    /* A client told to trust it gets the document. */
    w.addTrustedCertificates({cert});
    bool done = false;
    QString failure;
    QEventLoop loop;
    QObject::connect(w.fetcher(), &UrlFetcher::finished, &loop, [&] { done = true; loop.quit(); });
    QObject::connect(w.fetcher(), &UrlFetcher::failed, &loop, [&](const QString &m) { failure = m; loop.quit(); });
    QTimer::singleShot(10000, &loop, &QEventLoop::quit);
    w.openUrl(url);
    loop.exec();
    /* The window's own slot runs first: it has put the text in the editor. */
    r.check(done && w.editor()->toPlainText() == body, name,
            QStringLiteral("opened %1 over TLS").arg(url.toString()),
            done ? QStringLiteral("the text differs from what the server sent")
                 : (failure.isEmpty() ? QStringLiteral("no answer in 10 s") : failure));
}
#else
void checkHttps(Report &r, MainWindow &, const SelfTestOptions &)
{
    r.skip(QStringLiteral("https: download"),
           QStringLiteral("built with Qt older than 6.4: no QSslServer to serve the test document"));
}
#endif

} // namespace

int runSelfTest(MainWindow &window, const SelfTestOptions &opt)
{
    Report r;
    QTemporaryDir tmp;
    if (!tmp.isValid()) {
        r.fail(QStringLiteral("setup"), QStringLiteral("cannot create a temporary directory"));
        return 1;
    }
    const QString dir = tmp.path();
    r.out << "qtedit self test, Qt " << qVersion() << ", platform " << QGuiApplication::platformName() << Qt::endl;
    r.out << "TLS: active backend \"" << QSslSocket::activeBackend() << "\", available "
          << QSslSocket::availableBackends().join(QStringLiteral(", ")) << ", library "
          << QSslSocket::sslLibraryVersionString() << Qt::endl;
    checkI18n(r, opt);
    checkFiles(r, window, dir);
    checkClipboard(r, window);
    checkThread(r, window);
    checkPrint(r, window, dir);
    checkHttps(r, window, opt);
    r.out << r.passed << " passed, " << r.failed << " failed, " << r.skipped << " skipped" << Qt::endl;
    return r.failed ? 1 : 0;
}
