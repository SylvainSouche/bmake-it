#pragma once
#include <QDialog>
#include <QUrl>

namespace Ui { class UrlDialog; }

/* Asks for an address to open. Layout and texts come from UrlDialog.ui. */
class UrlDialog : public QDialog {
    Q_OBJECT
public:
    explicit UrlDialog(QWidget *parent = nullptr);
    ~UrlDialog() override;
    QUrl url() const;

private slots:
    void validate();

private:
    Ui::UrlDialog *ui;
};
