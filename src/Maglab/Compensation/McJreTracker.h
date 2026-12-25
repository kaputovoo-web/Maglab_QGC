#pragma once

#include <QFutureWatcher>
#include <QObject>
#include <QQueue>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include "TRACK/McJre.h"

class McJreTracker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
public:
    explicit McJreTracker(QObject* parent = nullptr);
    Q_INVOKABLE void submit(const QString& json);
    Q_INVOKABLE void reset();

signals:
    void resultReady(const QVariantMap& packet);

private:
    void _startNext();
    void _finish();
    QFutureWatcher<McJre::Solution> _worker;
    QQueue<McJre::Pass> _pending;
    McJre::Solution _prior;
    McJre::Solution _current;
    int _epoch = 0;
    int _runningEpoch = 0;
    int _runningId = 0;
    int _lastId = 0;
};
