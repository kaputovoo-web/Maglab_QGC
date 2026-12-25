#include "McJreTracker.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtConcurrent/QtConcurrentRun>

McJreTracker::McJreTracker(QObject* parent) : QObject(parent)
{
    connect(&_worker, &QFutureWatcher<McJre::Solution>::finished, this, &McJreTracker::_finish);
}

void McJreTracker::reset()
{
    _pending.clear();
    _prior = {};
    _current = {};
    _epoch = 0;
    _runningEpoch = 0;
    _lastId = 0;
}

void McJreTracker::submit(const QString& json)
{
    if (json.size() > 16384)
        return;
    const auto obj = QJsonDocument::fromJson(json.toUtf8()).object();
    const int epoch = obj.value(QStringLiteral("epoch")).toInt();
    if (epoch <= 0 || epoch < _epoch)
        return;
    if (epoch != _epoch) {
        reset();
        _epoch = epoch;
    }
    McJre::Pass pass{};
    pass.id = obj.value(QStringLiteral("id")).toInt();
    const auto earth = obj.value(QStringLiteral("earth")).toArray();
    const auto samples = obj.value(QStringLiteral("samples")).toArray();
    if (pass.id <= 0 || pass.id < _lastId || earth.size() != 3 || samples.size() != qsizetype(pass.samples.size()))
        return;
    for (int j = 0; j < 3; ++j)
        pass.earth[j] = earth.at(j).toDouble(qQNaN());
    for (int i = 0; i < samples.size(); ++i) {
        const auto row = samples.at(i).toArray();
        if (row.size() != 5)
            return;
        auto& s = pass.samples[i];
        s.time = row.at(0).toDouble(qQNaN()) / 1000.;
        for (int j = 0; j < 3; ++j)
            s.sensor[j] = row.at(j + 1).toDouble(qQNaN());
        s.field = row.at(4).toDouble(qQNaN());
    }
    // Coalesce stronger centres from the same OBF pass. Never queue frames.
    if (!_pending.isEmpty() && _pending.back().id == pass.id)
        _pending.back() = pass;
    else {
        if (_pending.size() >= 8)
            _pending.dequeue();
        _pending.enqueue(pass);
    }
    _startNext();
}

void McJreTracker::_startNext()
{
    if (_runningId || _pending.isEmpty())
        return;
    const auto pass = _pending.dequeue();
    if (pass.id != _lastId) {
        _prior = _current;
        _lastId = pass.id;
    }
    _runningId = pass.id;
    _runningEpoch = _epoch;
    _worker.setFuture(QtConcurrent::run([prior = _prior, pass] { return McJre::solve(prior, pass); }));
}

void McJreTracker::_finish()
{
    const auto id = _runningId;
    _runningId = 0;
    if (_runningEpoch == _epoch && _epoch > 0) {
        const auto result = _worker.result();
        if (!result.estimates.empty()) {
            _current = result;
            QVariantList points;
            for (const auto& e : result.estimates) {
                points.append(QVariantMap{{QStringLiteral("id"), e.pass.id},
                                          {QStringLiteral("ms"), e.time * 1000.},
                                          {QStringLiteral("x"), e.position[0]},
                                          {QStringLiteral("y"), e.position[1]},
                                          {QStringLiteral("vx"), e.velocity[0]},
                                          {QStringLiteral("vy"), e.velocity[1]}});
            }
            QVariantList covariance;
            for (const auto& row : result.horizontalCovariance) {
                for (double value : row) {
                    covariance.append(value);
                }
            }
            emit resultReady({{QStringLiteral("epoch"), _epoch},
                              {QStringLiteral("id"), id},
                              {QStringLiteral("points"), points},
                              {QStringLiteral("covariance"), covariance},
                              {QStringLiteral("fit"), result.fit}});
        }
    }
    _startNext();
}
