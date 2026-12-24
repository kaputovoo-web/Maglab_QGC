#include "SimulationRecorder.h"
#include "Common/MagLabPaths.h"
#include "Common/SurveyTaskFolder.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <cmath>

void SimulationRecorder::discard()
{
    _file.reset();
    _samples = 0;
    _complete = false;
}

bool SimulationRecorder::begin()
{
    discard();
    _start = QDateTime::currentDateTime();
    const QString dir = MagLabPaths::instance()->sessionDir("survey", _start.toString("yyyy-MM-dd-hhmmss-RUNNING"), 2, true);
    if (dir.isEmpty()) return false;
    // Keep unfinished runs out of the file picker. A same-volume rename publishes the whole file.
    _file = std::make_unique<QTemporaryFile>(dir + "/.sim-XXXXXX.part");
    const QByteArray header = QStringLiteral("时间(HHMMSS.ms),经度(°),纬度(°),海拔高度(m),定位类型,激光雷达高度(m),"
        "磁通门1_X(nT),磁通门1_Y(nT),磁通门1_Z(nT),磁通门2_X(nT),磁通门2_Y(nT),磁通门2_Z(nT),"
        "陀螺仪X(°/s),陀螺仪Y(°/s),陀螺仪Z(°/s),加速度X(m/s²),加速度Y(m/s²),加速度Z(m/s²),"
        "翻滚角(°),俯仰角(°),偏航角(°),计数,CRC16\n").toUtf8();
    if (!_file->open() || _file->write(header) != header.size()) {
        discard();
        return false;
    }
    return true;
}

void SimulationRecorder::append(const QString& rows)
{
    if (!_file || _complete) return;
    const auto batch = QJsonDocument::fromJson(rows.toUtf8()).array();
    if (batch.isEmpty() || batch.size() > 32) {
        discard();
        return;
    }
    QByteArray data;
    for (const auto& value : batch) {
        const auto sample = value.toArray();
        // Sequence, longitude, latitude, height, two NED triples, roll/pitch/yaw.
        if (sample.size() != 13 || sample.at(0).toDouble(-1) != _samples ||
            std::abs(sample.at(1).toDouble()) > 180 || std::abs(sample.at(2).toDouble()) > 90) {
            discard();
            return;
        }
        data += _start.time().addMSecs(int((qint64(_samples) * 50) % 86400000)).toString("hhmmss.zzz").toLatin1();
        for (int i = 1; i < sample.size(); ++i) {
            if (!sample.at(i).isDouble() || !std::isfinite(sample.at(i).toDouble())) {
                discard();
                return;
            }
            // Unmodelled range, IMU and CRC fields are zero in the 23-column layout.
            if (i == 4) data += ",3,0";
            if (i == 10) data += ",0,0,0,0,0,0";
            data += ',';
            data += QByteArray::number(sample.at(i).toDouble(), 'f', i <= 2 ? 9 : 6);
        }
        data += ',' + QByteArray::number(_samples++) + ",0\n";
    }
    if (_file->write(data) != data.size()) discard();
}

QString SimulationRecorder::finish(int expected)
{
    if (!_file || _complete || _samples == 0 || _samples != expected || !_file->flush()) {
        discard();
        return {};
    }
    _file->close();
    _complete = true;
    return _file->fileName();
}

QString SimulationRecorder::save()
{
    if (!_file || !_complete) return {};
    auto* paths = MagLabPaths::instance();
    const QString stem = paths->reserveSurveyStem(QStringLiteral("sim"));
    if (stem.isEmpty()) return {};
    const QDir day = QFileInfo(_file->fileName()).dir();
    const QString folder = SurveyTaskFolder::create(day, _start.toString("yyyy-MM-dd-hhmmss-RUNNING"), stem);
    if (folder.isEmpty()) return {};
    const QString path = QDir(folder).filePath(stem + ".txt");
    if (!_file->rename(path)) {
        day.rmdir(folder);
        return {};
    }
    _file->setAutoRemove(false);
    discard();
    emit paths->surveySaved(path, QStringLiteral("sim"));
    return path;
}
