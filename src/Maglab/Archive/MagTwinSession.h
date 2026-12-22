#pragma once

#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Shared by the offline view and the lazily loaded MagLab pages. Only a bounded
// preview crosses the QML/JavaScript bridge. Originals stay on disk.
class MagTwinSession : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantMap evidence READ evidence NOTIFY evidenceChanged)
    Q_PROPERTY(QString archivePath READ archivePath NOTIFY evidenceChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY archiveStatusChanged)

public:
    explicit MagTwinSession(QObject* parent = nullptr);
    QVariantMap evidence() const { return _evidence; }
    QString archivePath() const { return _archivePath; }
    QString errorString() const { return _errorString; }

    Q_INVOKABLE void beginSurvey(const QString& path);
    Q_INVOKABLE void publish(const QString& event, const QVariantMap& fields);
    Q_INVOKABLE void review(const QVariantMap& decision);

signals:
    void evidenceChanged();
    void archiveStatusChanged();

private:
    void _append(const QString& event, QVariantMap fields);
    QVariantMap _evidence;
    QString _archivePath;
    QString _sessionName;
    QString _errorString;
};
