#include "TextStatsWorker.h"

#include <QCryptographicHash>
#include <QThread>

TextStatsWorker::TextStatsWorker(QObject *parent) : QObject(parent) {}

void TextStatsWorker::compute(const QString &text, int generation)
{
    m_lastThread.store(QThread::currentThread());
    const int lines = text.isEmpty() ? 0 : int(text.count(QLatin1Char('\n'))) + 1;
    const QString flat = text.simplified();
    const int words = flat.isEmpty() ? 0 : int(flat.count(QLatin1Char(' '))) + 1;
    const QByteArray sha = QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Sha256).toHex();
    emit statsReady(generation, lines, words, int(text.size()), sha);
}
