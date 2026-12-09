#pragma once
#include <QByteArray>
#include <QList>
#include <QNetworkAccessManager>
#include <QObject>
#include <QSslCertificate>
#include <QUrl>

class QNetworkReply;

/* Downloads one document over http or https. TLS errors are never ignored:
 * they come back as a readable message through failed(). */
class UrlFetcher : public QObject {
    Q_OBJECT
public:
    explicit UrlFetcher(QObject *parent = nullptr);
    /* Extra certificate authorities to trust, for a private test server. */
    void addTrustedCertificates(const QList<QSslCertificate> &certs);
    void fetch(const QUrl &url);
    void cancel();
    /* True when the last failure was a TLS handshake that was refused (a
     * certificate nobody vouched for), not a connection that merely dropped. */
    bool refusedByTls() const { return m_tlsRefused; }

signals:
    void progress(qint64 received, qint64 total);
    void finished(const QByteArray &body);
    void failed(const QString &reason);

private slots:
    void onFinished();

private:
    QNetworkAccessManager m_net;
    QNetworkReply *m_reply = nullptr;
    QList<QSslCertificate> m_extraCas;
    bool m_tlsRefused = false;
};
