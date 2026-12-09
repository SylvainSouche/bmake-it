#include "UrlDialog.h"
#include "ui_UrlDialog.h"

#include <QPushButton>

UrlDialog::UrlDialog(QWidget *parent) : QDialog(parent), ui(new Ui::UrlDialog)
{
    ui->setupUi(this);
    connect(ui->urlEdit, &QLineEdit::textChanged, this, &UrlDialog::validate);
    validate();
}

UrlDialog::~UrlDialog() { delete ui; }

QUrl UrlDialog::url() const { return QUrl::fromUserInput(ui->urlEdit->text().trimmed()); }

void UrlDialog::validate()
{
    const QUrl u = url();
    const bool ok = u.isValid() && (u.scheme() == QLatin1String("http") || u.scheme() == QLatin1String("https"))
                    && !u.host().isEmpty();
    ui->buttonBox->button(QDialogButtonBox::Open)->setEnabled(ok);
}
