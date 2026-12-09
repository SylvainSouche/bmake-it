#include "UrlFetcher.h"

#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSslConfiguration>

UrlFetcher::UrlFetcher(QObject *parent) : QObject(parent)
{
    m_net.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
}

void UrlFetcher::addTrustedCertificates(const QList<QSslCertificate> &certs)
{
    m_extraCas = certs;
}

void UrlFetcher::fetch(const QUrl &url)
{
    cancel();
    if (!url.isValid() || (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https"))) {
        emit failed(tr("Only http and https addresses can be opened, not \"%1\".").arg(url.toString()));
        return;
    }
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    request.setHeader(QNetworkRequest::UserAgentHeader, QByteArrayLiteral("qtedit"));
    if (!m_extraCas.isEmpty()) {
        QSslConfiguration config = QSslConfiguration::defaultConfiguration();
        config.addCaCertificates(m_extraCas);
        request.setSslConfiguration(config);
    }
    m_reply = m_net.get(request);
    connect(m_reply, &QNetworkReply::downloadProgress, this, &UrlFetcher::progress);
    connect(m_reply, &QNetworkReply::finished, this, &UrlFetcher::onFinished);
}

void UrlFetcher::cancel()
{
    if (!m_reply)
        return;
    m_reply->disconnect(this);
    m_reply->abort();
    m_reply->deleteLater();
    m_reply = nullptr;
}

void UrlFetcher::onFinished()
{
    QNetworkReply *reply = m_reply;
    m_reply = nullptr;
    if (!reply)
        return;
    reply->deleteLater();
    m_tlsRefused = false;
    if (reply->error() != QNetworkReply::NoError) {
        QString why = reply->errorString();
        if (reply->error() == QNetworkReply::SslHandshakeFailedError) {
            m_tlsRefused = true;
            why = tr("%1: the secure connection was refused, nothing was ignored.").arg(why);
        }
        emit failed(why);
        return;
    }
    emit finished(reply->readAll());
}
