#pragma once
#include <QMainWindow>
#include <QSslCertificate>
#include <QThread>
#include <QTimer>
#include <QUrl>

class QLabel;
class QPlainTextEdit;
class TextStatsWorker;
class UrlFetcher;

class MainWindow : public QMainWindow {
    Q_OBJECT
public:
    explicit MainWindow(QWidget *parent = nullptr);
    ~MainWindow() override;

    /* Interactive (default): problems are shown in dialogs. Not interactive:
     * they go to the log and unsaved changes are dropped without asking. */
    void setInteractive(bool on) { m_interactive = on; }
    bool loadFile(const QString &path);
    bool saveFile(const QString &path);
    /* Print the document to a PDF file: the print path without a printer. */
    bool printToPdf(const QString &path);
    void addTrustedCertificates(const QList<QSslCertificate> &certs);
    void openUrl(const QUrl &url);

    QPlainTextEdit *editor() const { return m_edit; }
    UrlFetcher *fetcher() const { return m_fetcher; }
    TextStatsWorker *worker() const { return m_worker; }
    int statsGeneration() const { return m_shownGeneration; }
    QString statsText() const;

protected:
    void closeEvent(QCloseEvent *event) override;

private slots:
    void newDocument();
    void openDialog();
    void openUrlDialog();
    bool save();
    bool saveAs();
    void print();
    void about();
    void documentEdited();
    void requestStats();
    void showStats(int generation, int lines, int words, int chars,
                   const QByteArray &sha256Hex);

signals:
    void needStats(const QString &text, int generation);

private:
    bool maybeSave();
    void report(const QString &title, const QString &message);
    bool decodeInto(const QByteArray &bytes, const QString &origin);
    void setCurrentFile(const QString &path);
    void createActions();

    QPlainTextEdit *m_edit;
    QLabel *m_statsLabel;
    QString m_path;
    QThread m_thread;
    TextStatsWorker *m_worker;
    UrlFetcher *m_fetcher;
    QTimer m_statsTimer;
    QList<QSslCertificate> m_trusted;
    bool m_interactive = true;
    int m_generation = 0;
    int m_shownGeneration = -1;
};
