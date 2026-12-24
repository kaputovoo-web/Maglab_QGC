#pragma once

#include <QDateTime>
#include <QObject>
#include <QTemporaryFile>
#include <QtQmlIntegration/QtQmlIntegration>
#include <memory>

// One isolated spool per offline view, independent of the receiver and its recorder.
class SimulationRecorder : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    using QObject::QObject;
    Q_INVOKABLE bool begin();
    Q_INVOKABLE void append(const QString& rows);
    Q_INVOKABLE QString finish(int expected);
    Q_INVOKABLE QString save();
    Q_INVOKABLE void discard();

private:
    QDateTime _start;
    std::unique_ptr<QTemporaryFile> _file;
    int _samples = 0;
    bool _complete = false;
};
