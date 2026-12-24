#include "MagTwinSession.h"

#include "MagLabPaths.h"
#include "MissionArchiveManager.h"

#include <QBuffer>
#include <QImageReader>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QUuid>

MagTwinSession::MagTwinSession(QObject* parent)
    : QObject(parent)
{
    connect(MagLabPaths::instance(), &MagLabPaths::fileTrashed, this, [this](const QString& path) {
        bool changed = false;
        if (_evidence.value("data").toString() == path) _evidence.remove("detections");
        if (_evidence.value("overlay").toString() == path) {
            _evidence.remove("image");
            _evidence.remove("corners");
        }
        for (const auto& key : {"raw", "data", "photoData", "original", "corrected", "photo", "map", "overlay"}) {
            if (_evidence.value(key).toString() != path) continue;
            _evidence.remove(key);
            changed = true;
        }
        if (changed) {
            _append("trash", {{"path", path}});
            emit evidenceChanged();
        }
    });
    connect(MagLabPaths::instance(), &MagLabPaths::surveyFileRenamed, this,
            [this](const QString& oldPath, const QString& newPath) {
        bool changed = false;
        for (const auto& key : {"raw", "data", "photoData", "original", "corrected"}) {
            if (_evidence.value(key).toString() == oldPath) {
                _evidence.insert(key, newPath);
                changed = true;
            }
        }
        if (changed) {
            // Preserve the event log and make path changes traceable.
            _append("rename", {{"from", oldPath}, {"to", newPath}});
            emit evidenceChanged();
        }
    });
}

void MagTwinSession::beginSurvey(const QString& path)
{
    if (path.isEmpty() || path == _evidence.value("raw").toString()) return;
    _evidence = {{"raw", path}};
    _archivePath.clear();
    _append("survey", _evidence);
    emit evidenceChanged();
}

void MagTwinSession::publish(const QString& event, const QVariantMap& fields)
{
    if (event == "capture") {
        if (fields.value("photoData").toString().isEmpty() || fields.value("photoData") != _evidence.value("data")) {
            _evidence.remove("detections");
            _evidence.remove("data");
        }
        _evidence.remove("overlay");
        _evidence.remove("image");
        _evidence.remove("corners");
        _evidence.remove("map");
    } else if (event == "detection") {
        if (fields.value("data") != _evidence.value("data")) {
            _evidence.remove("overlay");
            _evidence.remove("image");
            _evidence.remove("corners");
            _evidence.remove("map");
        }
    } else if (event == "overlay") {
        if (fields.value("photo") != _evidence.value("photo")) {
            _evidence.remove("pose");
            _evidence.remove("agl");
        }
        if (fields.value("data") != _evidence.value("data")) _evidence.remove("detections");
        _evidence.remove("image");
        QImageReader reader(fields.value("overlay").toString());
        const QSize size = reader.size();
        if (size.isValid()) {
            if (size.width() > 1024 || size.height() > 1024) {
                reader.setScaledSize(size.scaled(1024, 1024, Qt::KeepAspectRatio));
            }
            QBuffer buffer;
            if (buffer.open(QIODevice::WriteOnly) && reader.read().save(&buffer, "JPG", 88)) {
                _evidence.insert("image", QString::fromLatin1(buffer.data().toBase64()));
            }
        }
    } else if (event != "compensation") {
        return;
    }
    _evidence.insert(fields);
    _append(event, fields);
    emit evidenceChanged();
}

void MagTwinSession::review(const QVariantMap& decision)
{
    if (decision.isEmpty()) return;
    QVariantMap row = decision;
    const QString source = decision.value("sourceFile").toString();
    if (!source.isEmpty() && source == QFileInfo(_evidence.value("data").toString()).fileName()) {
        row.insert("data", _evidence.value("data"));
        if (_evidence.contains("overlay")) {
            row.insert("overlay", _evidence.value("overlay"));
            row.insert("photo", _evidence.value("photo"));
        }
    }
    _append("review", row);
}

void MagTwinSession::_append(const QString& event, QVariantMap fields)
{
    if (_archivePath.isEmpty()) {
        const QString root = MagLabPaths::instance()->missionsDir();
        if (!root.isEmpty() && QDir(root).mkpath("Twin")) {
            _sessionName = MissionArchiveManager::instance()->currentSessionName();
            _archivePath = QDir(root).filePath("Twin/" + QDateTime::currentDateTimeUtc().toString("yyyyMMdd_HHmmss_")
                                                + QUuid::createUuid().toString(QUuid::WithoutBraces) + ".jsonl");
        }
    }
    fields.insert("event", event);
    fields.insert("session", _sessionName);
    fields.insert("utc", QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
    const QByteArray row = QJsonDocument::fromVariant(fields).toJson(QJsonDocument::Compact) + '\n';
    QFile file(_archivePath);
    const bool saved = !_archivePath.isEmpty() && file.open(QIODevice::WriteOnly | QIODevice::Append)
                       && file.write(row) == row.size() && file.flush();
    const QString error = saved ? QString() : tr("融合记录写入失败，请检查存储目录");
    if (_errorString != error) {
        _errorString = error;
        emit archiveStatusChanged();
    }
}
