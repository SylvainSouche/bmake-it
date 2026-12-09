#pragma once
#include <QByteArray>
#include <QThread>
#include <atomic>
#include <QObject>
#include <QString>

/* Counts lines, words and characters and hashes the text. Lives in its own
 * QThread: the text comes in and the numbers go out by queued signals. */
class TextStatsWorker : public QObject {
    Q_OBJECT
public:
    explicit TextStatsWorker(QObject *parent = nullptr);
    /* The thread the last computation ran in, for the self test. */
    QThread *lastThread() const { return m_lastThread.load(); }

public slots:
    void compute(const QString &text, int generation);

signals:
    void statsReady(int generation, int lines, int words, int chars,
                    const QByteArray &sha256Hex);

private:
    std::atomic<QThread *> m_lastThread{nullptr};
};
