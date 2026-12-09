#include "MainWindow.h"
#include "TextStatsWorker.h"
#include "UrlDialog.h"
#include "UrlFetcher.h"

#include <QAction>
#include <QApplication>
#include <QCloseEvent>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QKeySequence>
#include <QLabel>
#include <QDebug>
#include <QMenu>
#include <QMenuBar>
#include <QMessageBox>
#include <QPlainTextEdit>
#include <QPrintDialog>
#include <QPrinter>
#include <QSaveFile>
#include <QStatusBar>
#include <QStringDecoder>

MainWindow::MainWindow(QWidget *parent)
    : QMainWindow(parent),
      m_edit(new QPlainTextEdit(this)),
      m_statsLabel(new QLabel(this)),
      m_worker(new TextStatsWorker),
      m_fetcher(new UrlFetcher(this))
{
    setCentralWidget(m_edit);
    statusBar()->addPermanentWidget(m_statsLabel);
    resize(720, 480);

    /* The statistics are computed in their own thread. The text goes over
     * by value in a queued signal, the numbers come back the same way. */
    m_worker->moveToThread(&m_thread);
    connect(&m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
    connect(this, &MainWindow::needStats, m_worker, &TextStatsWorker::compute);
    connect(m_worker, &TextStatsWorker::statsReady, this, &MainWindow::showStats);
    m_thread.start();

    m_statsTimer.setSingleShot(true);
    m_statsTimer.setInterval(300);
    connect(&m_statsTimer, &QTimer::timeout, this, &MainWindow::requestStats);
    connect(m_edit->document(), &QTextDocument::contentsChanged, this, &MainWindow::documentEdited);

    connect(m_fetcher, &UrlFetcher::progress, this, [this](qint64 got, qint64 total) {
        statusBar()->showMessage(total > 0 ? tr("Downloading... %1 of %2 bytes").arg(got).arg(total)
                                           : tr("Downloading... %1 bytes").arg(got));
    });
    connect(m_fetcher, &UrlFetcher::finished, this, [this](const QByteArray &body) {
        if (decodeInto(body, tr("The downloaded document"))) {
            setCurrentFile(QString());
            statusBar()->showMessage(tr("Downloaded %1 bytes").arg(body.size()), 3000);
        }
    });
    connect(m_fetcher, &UrlFetcher::failed, this, [this](const QString &why) {
        statusBar()->clearMessage();
        report(tr("Open from address"), why);
    });

    createActions();
    setCurrentFile(QString());
    requestStats();
}

MainWindow::~MainWindow()
{
    m_thread.quit();
    m_thread.wait();
}

void MainWindow::createActions()
{
    QMenu *file = menuBar()->addMenu(tr("&File"));
    file->addAction(tr("&New"), QKeySequence::New, this, &MainWindow::newDocument);
    file->addAction(tr("&Open..."), QKeySequence::Open, this, &MainWindow::openDialog);
    file->addAction(tr("Open from &address..."), this, &MainWindow::openUrlDialog);
    file->addSeparator();
    file->addAction(tr("&Save"), QKeySequence::Save, this, &MainWindow::save);
    file->addAction(tr("Save &As..."), QKeySequence::SaveAs, this, &MainWindow::saveAs);
    file->addSeparator();
    file->addAction(tr("&Print..."), QKeySequence::Print, this, &MainWindow::print);
    file->addSeparator();
    file->addAction(tr("&Quit"), QKeySequence::Quit, this, &QWidget::close);

    QMenu *edit = menuBar()->addMenu(tr("&Edit"));
    QAction *undo = edit->addAction(tr("&Undo"), QKeySequence::Undo, m_edit, &QPlainTextEdit::undo);
    QAction *redo = edit->addAction(tr("&Redo"), QKeySequence::Redo, m_edit, &QPlainTextEdit::redo);
    edit->addSeparator();
    QAction *cut = edit->addAction(tr("Cu&t"), QKeySequence::Cut, m_edit, &QPlainTextEdit::cut);
    QAction *copy = edit->addAction(tr("&Copy"), QKeySequence::Copy, m_edit, &QPlainTextEdit::copy);
    edit->addAction(tr("&Paste"), QKeySequence::Paste, m_edit, &QPlainTextEdit::paste);
    edit->addSeparator();
    edit->addAction(tr("Select &All"), QKeySequence::SelectAll, m_edit, &QPlainTextEdit::selectAll);
    for (QAction *a : {undo, redo, cut, copy})
        a->setEnabled(false);
    connect(m_edit, &QPlainTextEdit::undoAvailable, undo, &QAction::setEnabled);
    connect(m_edit, &QPlainTextEdit::redoAvailable, redo, &QAction::setEnabled);
    connect(m_edit, &QPlainTextEdit::copyAvailable, cut, &QAction::setEnabled);
    connect(m_edit, &QPlainTextEdit::copyAvailable, copy, &QAction::setEnabled);

    QMenu *help = menuBar()->addMenu(tr("&Help"));
    help->addAction(tr("&About qtedit"), this, &MainWindow::about);
}

void MainWindow::report(const QString &title, const QString &message)
{
    if (m_interactive)
        QMessageBox::warning(this, title, message);
    else
        qWarning().noquote() << title << ":" << message;
}

bool MainWindow::decodeInto(const QByteArray &bytes, const QString &origin)
{
    if (!maybeSave())
        return false;
    QStringDecoder decoder(QStringDecoder::Utf8);
    const QString text = decoder(bytes);
    if (decoder.hasError()) {
        report(tr("Open"), tr("%1 is not valid UTF-8 text, so it was not opened.").arg(origin));
        return false;
    }
    m_edit->setPlainText(text);
    m_edit->document()->setModified(false);
    setWindowModified(false);
    return true;
}

bool MainWindow::loadFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        report(tr("Open"), tr("Cannot read %1: %2").arg(QDir::toNativeSeparators(path), f.errorString()));
        return false;
    }
    if (!decodeInto(f.readAll(), QDir::toNativeSeparators(path)))
        return false;
    setCurrentFile(path.startsWith(QLatin1Char(':')) ? QString() : path);
    statusBar()->showMessage(tr("Opened %1").arg(QDir::toNativeSeparators(path)), 3000);
    return true;
}

bool MainWindow::saveFile(const QString &path)
{
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(m_edit->toPlainText().toUtf8()) < 0 || !f.commit()) {
        report(tr("Save"), tr("Cannot write %1: %2").arg(QDir::toNativeSeparators(path), f.errorString()));
        return false;
    }
    setCurrentFile(path);
    statusBar()->showMessage(tr("Saved %1").arg(QDir::toNativeSeparators(path)), 3000);
    return true;
}

bool MainWindow::printToPdf(const QString &path)
{
    QPrinter printer(QPrinter::HighResolution);
    printer.setOutputFormat(QPrinter::PdfFormat);
    printer.setOutputFileName(path);
    m_edit->print(&printer);
    return QFileInfo(path).size() > 0;
}

void MainWindow::addTrustedCertificates(const QList<QSslCertificate> &certs)
{
    m_fetcher->addTrustedCertificates(certs);
}

void MainWindow::openUrl(const QUrl &url)
{
    if (!maybeSave())
        return;
    statusBar()->showMessage(tr("Contacting %1...").arg(url.host()));
    m_fetcher->fetch(url);
}

QString MainWindow::statsText() const { return m_statsLabel->text(); }

bool MainWindow::maybeSave()
{
    if (!m_interactive || !m_edit->document()->isModified())
        return true;
    const auto answer = QMessageBox::warning(this, tr("qtedit"),
        tr("The document has unsaved changes. Save them?"),
        QMessageBox::Save | QMessageBox::Discard | QMessageBox::Cancel);
    if (answer == QMessageBox::Save)
        return save();
    return answer == QMessageBox::Discard;
}

void MainWindow::setCurrentFile(const QString &path)
{
    m_path = path;
    setWindowFilePath(path);
    const QString name = path.isEmpty() ? tr("untitled") : QFileInfo(path).fileName();
    setWindowTitle(tr("%1[*] - qtedit").arg(name));
    m_edit->document()->setModified(false);
    setWindowModified(false);
}

void MainWindow::newDocument()
{
    if (!maybeSave())
        return;
    m_edit->clear();
    setCurrentFile(QString());
}

void MainWindow::openDialog()
{
    if (!maybeSave())
        return;
    const QString path = QFileDialog::getOpenFileName(this, tr("Open"));
    if (!path.isEmpty())
        loadFile(path);
}

void MainWindow::openUrlDialog()
{
    UrlDialog dialog(this);
    if (dialog.exec() == QDialog::Accepted)
        openUrl(dialog.url());
}

bool MainWindow::save() { return m_path.isEmpty() ? saveAs() : saveFile(m_path); }

bool MainWindow::saveAs()
{
    const QString path = QFileDialog::getSaveFileName(this, tr("Save As"), m_path);
    return !path.isEmpty() && saveFile(path);
}

void MainWindow::print()
{
    QPrinter printer(QPrinter::HighResolution);
    QPrintDialog dialog(&printer, this);
    dialog.setWindowTitle(tr("Print document"));
    if (m_edit->textCursor().hasSelection())
        dialog.setOption(QAbstractPrintDialog::PrintSelection);
    if (dialog.exec() == QDialog::Accepted)
        m_edit->print(&printer);
}

void MainWindow::about()
{
    QFile help(QStringLiteral(":/help.txt"));
    const QString body = help.open(QIODevice::ReadOnly) ? QString::fromUtf8(help.readAll())
                                                         : tr("(the built-in help text is missing)");
    QMessageBox::about(this, tr("About qtedit"), body);
}

void MainWindow::documentEdited()
{
    setWindowModified(m_edit->document()->isModified());
    m_statsTimer.start();
}

void MainWindow::requestStats() { emit needStats(m_edit->toPlainText(), ++m_generation); }

void MainWindow::showStats(int generation, int lines, int words, int chars, const QByteArray &sha256Hex)
{
    if (generation < m_shownGeneration)
        return;
    m_shownGeneration = generation;
    m_statsLabel->setText(tr("%n line(s)", "", lines) + QStringLiteral(", ")
                          + tr("%n word(s)", "", words) + QStringLiteral(", ")
                          + tr("%n character(s)", "", chars) + QStringLiteral(", SHA-256 ")
                          + QString::fromLatin1(sha256Hex.left(12)));
}

void MainWindow::closeEvent(QCloseEvent *event)
{
    if (maybeSave())
        event->accept();
    else
        event->ignore();
}
