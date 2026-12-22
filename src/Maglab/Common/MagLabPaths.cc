#include "MagLabPaths.h"
#include "Archive/MissionArchiveManager.h"
#include "Survey/MagSurveySettings.h"

#include <QtCore/QDateTime>
#include <QtCore/QDirIterator>
#include <QtCore/QRegularExpression>
#include <QtCore/QUrl>
#include <algorithm>
#include <utility>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QTemporaryFile>
#include <QtCore/QHash>
#include <QtCore/QUuid>

namespace {
bool ensureWritable(const QString &path)
{
    if (path.isEmpty() || !QDir().mkpath(path)) {
        return false;
    }
    QTemporaryFile probe(QDir(path).filePath(QStringLiteral(".maglab-write-XXXXXX")));
    return probe.open();
}
}

MagLabPaths::MagLabPaths(QObject *parent)
    : QObject(parent)
{
}

MagLabPaths *MagLabPaths::instance()
{
    static MagLabPaths paths;
    return &paths;
}

QString MagLabPaths::rootDir()
{
    if (!_rootResolved) {
#ifndef Q_OS_ANDROID
        // Preserve the desktop location, without requesting broad Android storage access.
        const QString documents = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
        if (!documents.isEmpty()) {
            const QString candidate = QDir(documents).filePath(QStringLiteral("MagLab"));
            if (ensureWritable(candidate)) {
                _root = candidate;
            }
        }
#endif
        if (_root.isEmpty()) {
            const QString data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
            if (!data.isEmpty()) {
                const QString candidate = QDir(data).filePath(QStringLiteral("MagLab"));
                if (ensureWritable(candidate)) {
                    _root = candidate;
                }
            }
        }
        // Retry failures instead of permanently caching an inaccessible location.
        _rootResolved = !_root.isEmpty();
        const bool ready = _rootResolved;
        if (_storageReady != ready) {
            _storageReady = ready;
            emit storageReadyChanged();
        }
    }
    return _root;
}

QString MagLabPaths::_subDir(const QString &name)
{
    const QString root = rootDir();
    if (root.isEmpty()) {
        return {};
    }
    const QString dir = QDir(root).filePath(name);
    return ensureWritable(dir) ? dir : QString();
}

namespace {
QString modeFolder(int mode)
{
    if (mode == 0) return QStringLiteral("scalar");
    if (mode == 1) return QStringLiteral("vector");
    return QStringLiteral("unclassified");
}

int sourceMode(const QFileInfo& info, int fallback = -1)
{
    if (info.suffix().compare("txt", Qt::CaseInsensitive) == 0 ||
        info.suffix().compare("csv", Qt::CaseInsensitive) == 0) {
        QFile file(info.absoluteFilePath());
        if (file.open(QIODevice::ReadOnly)) {
            const QString header = QString::fromUtf8(file.readLine(4096)).toLower();
            if (header.contains("磁通门1") || header.contains("fg1") || header.contains("fluxgate1")) return 1;
            if (header.contains("光泵") || header.contains("1号磁传感器") || header.contains("scalar1")) return 0;
        }
    }
    const auto parts = info.absolutePath().split('/');
    if (parts.contains("vector")) return 1;
    if (parts.contains("scalar")) return 0;
    return fallback;
}

struct Session {
    QString day;
    QString task;
};

Session sessionFor(const QFileInfo& info)
{
    QString stem = info.completeBaseName();
    static const QRegularExpression suffix(QStringLiteral("(_photo_|_map_|_overlay_|_AMC|_ITLACNN).*"),
                                           QRegularExpression::CaseInsensitiveOption);
    stem.remove(suffix);
    const QDir dir = info.dir();
    // Prefer the actual session folder, including the recorder's collision suffix.
    const QString parent = dir.absolutePath().section('/', -2, -2);
    if (QDate::fromString(parent, Qt::ISODate).isValid()) return {parent, dir.dirName()};
    static const QRegularExpression tag(QStringLiteral("^(\\d{4}-\\d{2}-\\d{2})-(\\d{6})"));
    const auto match = tag.match(stem);
    if (match.hasMatch()) {
        if (dir.dirName().startsWith(stem + "_")) stem = dir.dirName();
        return {match.captured(1), stem};
    }
    const QString day = (info.exists() ? info.lastModified().date() : QDate::currentDate()).toString(Qt::ISODate);
    return {day, stem.isEmpty() ? QStringLiteral("unsorted") : stem};
}

bool sameContents(const QFileInfo& a, const QFileInfo& b)
{
    if (!b.isFile() || a.size() != b.size()) return false;
    QFile left(a.absoluteFilePath()), right(b.absoluteFilePath());
    if (!left.open(QIODevice::ReadOnly) || !right.open(QIODevice::ReadOnly)) return false;
    while (!left.atEnd()) {
        const auto bytes = left.read(65536);
        if (bytes.isEmpty() || bytes != right.read(bytes.size())) return false;
    }
    return right.atEnd();
}

QVariantMap describe(const QFileInfo& info, int mode, const QString& kind)
{
    const auto session = sessionFor(info);
    const auto bytes = info.size();
    const QString size = bytes >= 1048576 ? QStringLiteral("%1 MB").arg(bytes / 1048576.0, 0, 'f', 2)
                                          : QStringLiteral("%1 KB").arg(bytes / 1024.0, 0, 'f', 1);
    QString task = session.task;
    // A task may have been captured as RUNNING and exported again with an end time.
    static const QRegularExpression prefix(QStringLiteral("^\\d{4}-\\d{2}-\\d{2}-(\\d{2})(\\d{2})(\\d{2})(?:-[^_]+)?(.*)$"));
    const auto m = prefix.match(task);
    if (m.hasMatch()) task = m.captured(1) + ":" + m.captured(2) + ":" + m.captured(3) + m.captured(4);
    else if (kind != "survey" && !QDate::fromString(info.absolutePath().section('/', -2, -2), Qt::ISODate).isValid())
        task = QObject::tr("未关联任务");
    const QString name = info.fileName();
    QString type = kind;
    if (kind == "survey") {
        type = name.contains("_ITLACNN.", Qt::CaseInsensitive) ? "ITL-ACNN"
             : name.contains("_AMC.", Qt::CaseInsensitive) ? "AMC" : "raw";
    }
    return {{"name", name}, {"path", info.absoluteFilePath()}, {"directory", info.absolutePath()},
            {"size", size}, {"modified", info.lastModified().toString("yyyy-MM-dd HH:mm:ss")},
            {"day", session.day}, {"task", task}, {"mode", mode}, {"kind", type},
            {"url", QUrl::fromLocalFile(info.absoluteFilePath())}};
}

QFileInfoList filesBelow(const QString& root, const QStringList& filters)
{
    QFileInfoList files;
    if (root.isEmpty() || !QDir(root).exists()) return files;
    QDirIterator it(root, filters, QDir::Files | QDir::Readable | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) files.append(it.nextFileInfo());
    std::sort(files.begin(), files.end(), [](const QFileInfo& a, const QFileInfo& b) {
        if (a.lastModified() != b.lastModified()) return a.lastModified() > b.lastModified();
        return a.absoluteFilePath() < b.absoluteFilePath();
    });
    return files;
}
} // namespace

QString MagLabPaths::surveyDir() { return scalarSurveyDir(); }
QString MagLabPaths::scalarSurveyDir() { return _subDir("survey/scalar"); }
QString MagLabPaths::vectorSurveyDir() { return _subDir("survey/vector"); }
QString MagLabPaths::surveyDirForMode(int mode) { return mode == 1 ? vectorSurveyDir() : scalarSurveyDir(); }
QString MagLabPaths::magMapDir() { return _subDir("magmap"); }
QString MagLabPaths::photoDir() { return _subDir("photos"); }
QString MagLabPaths::photoMetaDir() { return _subDir("photos/metadata"); }
QString MagLabPaths::photoOverlayDir() { return _subDir("photo-overlays"); }

QString MagLabPaths::sessionDir(const QString& category, const QString& source, int mode, bool recordingParent)
{
    if (category != "survey" && category != "photos" && category != "magmap" && category != "photo-overlays") return {};
    const QFileInfo info(source);
    const Session session = sessionFor(info);
    // DataRecorder creates and disambiguates the final task folder itself.
    QString path = category + "/" + modeFolder(sourceMode(info, mode)) + "/" + session.day;
    if (category != "survey" || !recordingParent) {
        QString task = session.task;
        task.replace(QRegularExpression(QStringLiteral("[^\\p{L}\\p{N}_-]")), "_");
        path += "/" + task.left(96);
    }
    return _subDir(path);
}

QString MagLabPaths::compensationFile(const QString& source, int mode)
{
    const QFileInfo info(source);
    const QString directory = sessionDir("survey", info.absoluteFilePath(), mode);
    if (directory.isEmpty()) return {};
    const QString stem = info.completeBaseName();
    const QString suffix = mode == 1 ? "_ITLACNN.csv" : "_AMC.csv";
    // Keep the algorithm suffix for existing consumers, without overwriting a previous run.
    const QDir dir(directory);
    QString path = dir.filePath(stem + suffix);
    for (int i = 2; QFileInfo::exists(path); ++i) {
        path = dir.filePath(stem + "_" + QString::number(i) + suffix);
    }
    return path;
}

QStringList MagLabPaths::photoFiles()
{
    QStringList result;
    const auto files = imageFiles("photos");
    for (const auto& file : files) result.append(file.toMap().value("path").toString());
    return result;
}

QString MagLabPaths::missionsDir() { return _subDir(QStringLiteral("missions")); }
QString MagLabPaths::videoDir() { return _subDir(QStringLiteral("video")); }

QString MagLabPaths::newSurveyFile()
{
    const QString task = MissionArchiveManager::instance()->currentSessionName();
    const int mode = MagSurveySettings::instance()->mode();
    const QString dir = sessionDir("survey", task, mode);
    if (dir.isEmpty()) {
        return {};
    }
    const QString stamp = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd_hhmmss_zzz"));
    return QDir(dir).filePath(QStringLiteral("mag_%1_%2.csv").arg(stamp, QUuid::createUuid().toString(QUuid::Id128)));
}

QString MagLabPaths::newMagMapFile(const QString &suffix)
{
    // A suffix must not introduce path separators or escape the managed directory.
    if (suffix.isEmpty()) {
        return {};
    }
    for (const QChar ch : suffix) {
        if (!ch.isLetterOrNumber()) {
            return {};
        }
    }
    const QString dir = sessionDir("magmap", MissionArchiveManager::instance()->currentSessionName(),
                                   MagSurveySettings::instance()->mode());
    if (dir.isEmpty()) {
        return {};
    }
    return QDir(dir).filePath(QStringLiteral("magmap_%1.%2")
                                 .arg(QUuid::createUuid().toString(QUuid::Id128), suffix));
}

QVariantList MagLabPaths::surveyFiles()
{
    return surveyFilesForMode(-1);
}

QVariantList MagLabPaths::surveyFilesForMode(int mode)
{
    QVariantList result;
    const auto root = rootDir();
    if (root.isEmpty()) return result;
    const QString survey = root + "/survey";
    const auto files = filesBelow(survey, {"*.txt", "*.csv"});
    for (const QFileInfo& info : files) {
        if (info.fileName().endsWith("detection_results.txt", Qt::CaseInsensitive) ||
            info.fileName().startsWith("txtvis", Qt::CaseInsensitive)) continue;
        // Previous releases copied flat files to scalar/ on startup. Hide only verified copies.
        if (info.absolutePath() == survey && sameContents(info, QFileInfo(survey + "/scalar/" + info.fileName()))) continue;
        const int detected = sourceMode(info);
        if (mode >= 0 && detected != mode) continue;
        result.append(describe(info, detected, "survey"));
    }
    return result;
}

QVariantList MagLabPaths::imageFiles(const QString& category)
{
    if (category != "photos" && category != "magmap" && category != "photo-overlays") return {};
    const QString root = rootDir();
    if (root.isEmpty()) return {};
    const QStringList filters = {"*.jpg", "*.jpeg", "*.png"};
    auto files = filesBelow(root + "/" + category, filters);
    if (category == "photos") {
        files += filesBelow(root + "/Photo", filters);
        files += filesBelow(root + "/magmap", {"vis*.jpg", "vis*.jpeg", "vis*.png"});
        std::stable_sort(files.begin(), files.end(), [](const QFileInfo& a, const QFileInfo& b) {
            return a.lastModified() > b.lastModified();
        });
    }
    // Legacy images carry a start time, but not a mode. Infer it only when all
    // matching recordings agree. Never associate by nearest date or list index.
    QHash<QString, int> modes;
    const auto surveys = surveyFiles();
    for (const auto& item : surveys) {
        const auto row = item.toMap();
        const QString key = row.value("day").toString() + "/" + row.value("task").toString();
        const int mode = row.value("mode").toInt();
        modes.insert(key, modes.value(key, mode) == mode ? mode : -1);
    }
    QVariantList result;
    for (const auto& file : std::as_const(files)) {
        const QString name = file.fileName();
        if (category == "magmap" && name.startsWith("vis", Qt::CaseInsensitive)) continue;
        auto row = describe(file, sourceMode(file), category);
        if (row.value("mode").toInt() < 0 && !file.absolutePath().contains("/unclassified/")) {
            const QString key = row.value("day").toString() + "/" + row.value("task").toString();
            row["mode"] = modes.value(key, -1);
        }
        result.append(row);
    }
    return result;
}

QStringList MagLabPaths::magMapFiles()
{
    QStringList result;
    const auto files = imageFiles("magmap");
    for (const auto& file : files) result.append(file.toMap().value("path").toString());
    return result;
}

void MagLabPaths::requestStoragePermission()
{
    // Retained for old callers: managed storage needs no special Android permission.
    const bool ready = ensureWritable(rootDir());
    if (_storageReady != ready) {
        _storageReady = ready;
        emit storageReadyChanged();
    }
}

QString MagLabPaths::diagnostics()
{
    return QStringLiteral("root=%1\nstorage_ready=%2").arg(rootDir(), _storageReady ? QStringLiteral("true")
                                                                                  : QStringLiteral("false"));
}
