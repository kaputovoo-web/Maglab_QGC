#include "MagLabPaths.h"
#include "SurveyTaskFolder.h"
#include "Archive/MissionArchiveManager.h"
#include "Compensation/CompensationPlot.h"
#include "Survey/MagSurveySettings.h"

#include <QtCore/QDateTime>
#include <QtCore/QDirIterator>
#include <QtCore/QRegularExpression>
#include <QtCore/QUrl>
#include <algorithm>
#include <cmath>
#include <limits>
#include <QPromise>
#include <QTextStream>
#include <QtConcurrent/QtConcurrentRun>
#include <utility>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QTemporaryFile>
#include <QtCore/QHash>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QLockFile>
#include <QtCore/QSaveFile>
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
    connect(this, &MagLabPaths::surveyFileRenamed, this, &MagLabPaths::surveyPathChanged);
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
    if (mode == 2) return QStringLiteral("sim");
    return QStringLiteral("unclassified");
}

int sourceMode(const QFileInfo& info, int fallback = -1)
{
    // Simulated NED data uses the vector layout but must not enter real survey lists.
    const QString path = info.absoluteFilePath();
    if (path.contains("/survey/sim/") || path.contains("/magmap/sim/")) return 2;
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
    if (QDate::fromString(parent, Qt::ISODate).isValid()) {
        const QString key = SurveyTaskFolder::key(dir.dirName());
        return {parent, key.isEmpty() ? dir.dirName() : parent + "-" + key};
    }
    static const QRegularExpression tag(QStringLiteral("^(\\d{4}-\\d{2}-\\d{2})-(\\d{6})"));
    const auto match = tag.match(stem);
    if (match.hasMatch()) {
        if (dir.dirName().startsWith(stem + "_")) stem = dir.dirName();
        return {match.captured(1), stem};
    }
    const QString day = (info.exists() ? info.lastModified().date() : QDate::currentDate()).toString(Qt::ISODate);
    return {day, stem.isEmpty() ? QStringLiteral("unsorted") : stem};
}

// A renamed flat legacy file no longer contains its timestamp. Keep the original
// session key separately, using relative paths so a copied MagLab tree still works.
QString nameIndex(const QDir& survey)
{
    return survey.filePath(QStringLiteral(".task-names.json"));
}

bool readNames(const QDir& survey, QJsonObject& names)
{
    QFile file(nameIndex(survey));
    if (!file.exists()) return true;
    if (!file.open(QIODevice::ReadOnly)) return false;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject()) return false;
    names = doc.object();
    return true;
}

Session storedSession(const QFileInfo& info, const QJsonObject& entry)
{
    const QString day = entry.value("day").toString();
    const QString task = entry.value("task").toString();
    if (QDate::fromString(day, Qt::ISODate).isValid() && !task.isEmpty()) return {day, task};
    return sessionFor(info);
}

QString surveyKind(const QString& name)
{
    if (name.contains("_ITLACNN.", Qt::CaseInsensitive)) return QStringLiteral("ITL-ACNN");
    if (name.contains("_AMC.", Qt::CaseInsensitive)) return QStringLiteral("AMC");
    return QStringLiteral("raw");
}

bool surveyData(const QFileInfo& info)
{
    const QString suffix = info.suffix().toLower();
    return (suffix == "txt" || suffix == "csv")
        && !info.fileName().endsWith("detection_results.txt", Qt::CaseInsensitive)
        && !info.fileName().startsWith("txtvis", Qt::CaseInsensitive);
}

bool validSurveyStem(const QString& stem)
{
    static const QRegularExpression invalid(QStringLiteral(R"rx([<>:"/\\|?*\x00-\x1f]|^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$))rx"),
                                             QRegularExpression::CaseInsensitiveOption);
    return !(stem.isEmpty() || stem.startsWith('.') || stem.endsWith('.') || stem.endsWith(' ')
        || invalid.match(stem).hasMatch() || stem.size() > 64 || stem.toUtf8().size() > 200);
}

QString taskKey(const QVariantMap& row)
{
    return row.value("day").toString() + "/" + row.value("taskTime").toString();
}

QString modeKey(const QVariantMap& row)
{
    return row.value("mode").toString() + "/" + taskKey(row);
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

QVariantMap describe(const QFileInfo& info, int mode, const QString& kind, const QJsonObject& entry = {})
{
    const auto session = storedSession(info, entry);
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
    const QString type = kind == "survey" ? surveyKind(name) : kind;
    return {{"name", name}, {"path", info.absoluteFilePath()}, {"directory", info.absolutePath()},
            {"size", size}, {"modified", info.lastModified().toString("yyyy-MM-dd HH:mm:ss")},
            {"day", session.day}, {"task", task}, {"taskTime", task}, {"mode", mode}, {"kind", type},
            {"url", QUrl::fromLocalFile(info.absoluteFilePath())}};
}

QFileInfoList filesBelow(const QString& root, const QStringList& filters, const QPromise<QVariantMap>* job = nullptr)
{
    QFileInfoList files;
    if (root.isEmpty() || !QDir(root).exists()) return files;
    QDirIterator it(root, filters, QDir::Files | QDir::Readable | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        if (job && job->isCanceled()) return {};
        files.append(it.nextFileInfo());
    }
    // Compare UTC instants. Local timezone conversion in every comparator call
    // contends with the GUI clock when thousands of recordings are indexed.
    std::sort(files.begin(), files.end(), [](const QFileInfo& a, const QFileInfo& b) {
        if (a.lastModified(QTimeZone::UTC) != b.lastModified(QTimeZone::UTC)) return a.lastModified(QTimeZone::UTC) > b.lastModified(QTimeZone::UTC);
        return a.absoluteFilePath() < b.absoluteFilePath();
    });
    return files;
}
} // namespace

QString MagLabPaths::surveyDir() { return scalarSurveyDir(); }
QString MagLabPaths::scalarSurveyDir() { return _subDir("survey/scalar"); }
QString MagLabPaths::vectorSurveyDir() { return _subDir("survey/vector"); }
QString MagLabPaths::surveyDirForMode(int mode)
{
    if (mode == 2) return _subDir("survey/sim");
    return mode == 1 ? vectorSurveyDir() : scalarSurveyDir();
}
QString MagLabPaths::magMapDir() { return _subDir("magmap"); }
QString MagLabPaths::photoDir() { return _subDir("photos"); }
QString MagLabPaths::photoMetaDir() { return _subDir("photos/metadata"); }
QString MagLabPaths::photoOverlayDir() { return _subDir("photo-overlays"); }

QString MagLabPaths::sessionDir(const QString& category, const QString& source, int mode, bool recordingParent)
{
    if (category != "survey" && category != "photos" && category != "magmap" && category != "photo-overlays") return {};
    const QFileInfo info(source);
    const QDir survey(rootDir() + "/survey");
    QJsonObject names;
    if (info.isAbsolute() && info.absoluteFilePath().startsWith(survey.absolutePath() + "/")) {
        readNames(survey, names);
    }
    // A compensation result belongs beside its raw recording, even after a task rename.
    if (category == "survey" && !recordingParent && info.isAbsolute() && info.isFile()
        && !SurveyTaskFolder::key(info.dir().dirName()).isEmpty()
        && QDate::fromString(info.absolutePath().section('/', -2, -2), Qt::ISODate).isValid()
        && !survey.canonicalPath().isEmpty() && info.canonicalFilePath().startsWith(survey.canonicalPath() + "/")
        && info.absoluteFilePath().startsWith(survey.absolutePath() + "/")) {
        return info.absolutePath();
    }
    const Session session = storedSession(info, names.value(survey.relativeFilePath(info.absoluteFilePath())).toObject());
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

bool MagLabPaths::validTaskPrefix(const QString& prefix)
{
    // Leave room for the separator and a growing sequence, including on Windows.
    const QString sample = prefix + "_001.txt";
    return prefix.size() <= 48 && validSurveyStem(prefix) && surveyData(QFileInfo(sample))
        && surveyKind(sample) == "raw" && !prefix.endsWith(".txt", Qt::CaseInsensitive)
        && !prefix.endsWith(".csv", Qt::CaseInsensitive);
}

QString MagLabPaths::reserveSurveyStem(const QString& prefix)
{
    if (!validTaskPrefix(prefix)) return {};
    const QString folder = _subDir("survey");
    if (folder.isEmpty()) return {};
    const QDir survey(folder);
    // Serialize with manual edits. A failed or interrupted recording may leave a gap,
    // but its number must never be handed out again, even after a manual rename.
    QLockFile lock(nameIndex(survey) + ".lock");
    if (!lock.tryLock()) return {};
    const QString path = survey.filePath(QStringLiteral(".task-sequences.json"));
    QJsonObject counters;
    QFile file(path);
    if (file.exists()) {
        if (!file.open(QIODevice::ReadOnly)) return {};
        const auto doc = QJsonDocument::fromJson(file.readAll());
        if (!doc.isObject()) return {};
        counters = doc.object();
        file.close();
    }
    const QString key = prefix.toCaseFolded();
    int last = counters.contains(key) ? counters.value(key).toInt(-1) : 0;
    if (last < 0) return {};
    // Include pre-existing manual names without opening historical data files.
    QJsonObject names;
    if (!readNames(survey, names)) return {};
    for (auto it = names.constBegin(); it != names.constEnd(); ++it) {
        const QString stem = QFileInfo(it.key()).completeBaseName().toCaseFolded();
        if (!stem.startsWith(key + '_')) continue;
        bool ok = false;
        const int suffix = stem.mid(key.size() + 1).toInt(&ok);
        if (ok) last = qMax(last, suffix);
    }
    if (last >= 999999999) return {};
    counters.insert(key, last + 1);
    const auto data = QJsonDocument(counters).toJson(QJsonDocument::Compact);
    QSaveFile output(path);
    if (!output.open(QIODevice::WriteOnly) || output.write(data) != data.size() || !output.commit()) return {};
    return prefix + '_' + QString::number(last + 1).rightJustified(3, '0');
}

void MagLabPaths::setSurveyFilesInUse(QObject* owner, const QStringList& paths)
{
    if (!_surveyUsers.contains(owner)) {
        if (paths.isEmpty()) return;
        connect(owner, &QObject::destroyed, this, [this](QObject* user) { _surveyUsers.remove(user); });
    }
    _surveyUsers.insert(owner, paths);
}

bool MagLabPaths::_fileInUse(const QFileInfo& src) const
{
    for (const auto& paths : std::as_const(_surveyUsers)) {
        for (const auto& used : paths) {
            if (!used.isEmpty() && QFileInfo(used) == src) return true;
        }
    }
    return false;
}

namespace {
bool managedFile(const QString& relative)
{
    if (!QDir::isRelativePath(relative) || relative != QDir::cleanPath(relative)
        || relative.contains("/.") || relative.contains('\\') || !relative.contains('/')) return false;
    const auto category = relative.section('/', 0, 0);
    const QFileInfo info(relative);
    if (category == "survey") return surveyData(info);
    return (category == "photos" || category == "Photo" || category == "magmap" || category == "photo-overlays")
        && QStringList{"jpg", "jpeg", "png"}.contains(info.suffix().toLower());
}

bool matchesRoot(const QDir& base, const QFileInfo& file, const QString& relative)
{
    const auto canonical = base.canonicalPath();
    return !canonical.isEmpty() && !file.isSymLink()
        && file.canonicalFilePath().normalized(QString::NormalizationForm_C)
            == (canonical + "/" + relative).normalized(QString::NormalizationForm_C);
}

struct TrashEntry {
    QString batch;
    QString relative;

    QString metadata() const { return batch + "/.session.json"; }

    // Only prune empty directories within this batch. Never remove an entire subtree.
    void prune() const
    {
        QString dir = QFileInfo(batch + "/" + relative).absolutePath();
        while (dir.startsWith(batch + "/") && QDir().rmdir(dir)) dir = QFileInfo(dir).absolutePath();
        if (dir != batch) return;
        QFile file(metadata());
        if (!QFileInfo(file).isSymLink() && file.open(QIODevice::ReadOnly)
            && QJsonDocument::fromJson(file.readAll()).object().value("source").toString() == relative) {
            file.remove();
        }
        QDir().rmdir(batch);
    }
};

bool trashEntry(const QDir& base, const QFileInfo& file, TrashEntry& entry)
{
    const QString path = base.relativeFilePath(file.absoluteFilePath());
    static const QRegularExpression batchName(QStringLiteral("^Trash/[0-9]{8}-[0-9]{6}-[a-f0-9]{8}$"));
    const auto batch = path.section('/', 0, 1);
    const auto relative = path.section('/', 2);
    if (!file.isAbsolute() || file.filePath() != QDir::cleanPath(file.filePath())
        || !batchName.match(batch).hasMatch() || !managedFile(relative)
        || !file.isFile() || file.isHidden() || !matchesRoot(base, file, path)) return false;
    entry = {base.filePath(batch), relative};
    return true;
}

QVariantList trashRows(const QString& root, const QPromise<QVariantMap>& job)
{
    QVariantList rows;
    const QDir base(root);
    const QFileInfo trash(base, "Trash");
    if (root.isEmpty() || !trash.isDir() || !matchesRoot(base, trash, "Trash")) return rows;
    QDirIterator files(trash.filePath(), QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (files.hasNext()) {
        if (job.isCanceled()) return {};
        const auto info = files.nextFileInfo();
        TrashEntry entry;
        if (!trashEntry(base, info, entry)) continue;
        const auto batch = QFileInfo(entry.batch).fileName();
        rows.append(QVariantMap{{"path", info.absoluteFilePath()}, {"name", info.fileName()},
                                {"relative", entry.relative},
                                {"deleted", QDateTime::fromString(batch.left(15), "yyyyMMdd-hhmmss").toString("yyyy-MM-dd HH:mm:ss")}});
    }
    std::sort(rows.begin(), rows.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value("path").toString() > b.toMap().value("path").toString();
    });
    return rows;
}
} // namespace

QString MagLabPaths::trashFile(const QString& path)
{
    const QString root = rootDir();
    const QDir base(root);
    const QFileInfo src(path);
    const QString relative = base.relativeFilePath(src.absoluteFilePath());
    const bool data = relative.startsWith("survey/");
    if (root.isEmpty() || !managedFile(relative) || !src.isAbsolute() || !src.isFile()
        || src.isHidden() || !matchesRoot(base, src, relative)) {
        return tr("文件不存在或不在数据目录内");
    }
    if (_fileInUse(src)) return tr("文件正在录制或处理，请稍后再试");

    const QDir survey(base.filePath("survey"));
    QLockFile lock(nameIndex(survey) + ".lock");
    QSaveFile index(nameIndex(survey));
    QJsonValue session(QJsonValue::Undefined);
    if (data) {
        if (!lock.tryLock()) return tr("任务正在更新，请稍后再试");
        QJsonObject names;
        if (!readNames(survey, names)) return tr("无法读取任务索引");
        session = names.take(survey.relativeFilePath(src.absoluteFilePath()));
        if (session.isObject()) {
            const auto json = QJsonDocument(names).toJson(QJsonDocument::Compact);
            if (!index.open(QIODevice::WriteOnly) || index.write(json) != json.size()) return tr("无法写入任务索引");
        }
    }

    // One private directory per operation keeps the original hierarchy and never
    // overwrites an earlier deletion. No permanent-delete fallback on any platform.
    const QDir trash(base.filePath("Trash"));
    if (QFileInfo(trash.path()).isSymLink() || !base.mkpath("Trash")
        || !matchesRoot(base, QFileInfo(trash.path()), "Trash")) {
        return tr("回收站不可用");
    }
    const QString batch = QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss-")
        + QUuid::createUuid().toString(QUuid::Id128).left(8);
    const QString destination = trash.filePath(batch + "/" + relative);
    const TrashEntry entry{trash.filePath(batch), relative};
    if (!trash.mkdir(batch)) return tr("无法创建回收站目录");
    if (session.isObject()) {
        QSaveFile meta(entry.metadata());
        const auto json = QJsonDocument(QJsonObject{{"source", relative}, {"session", session}}).toJson(QJsonDocument::Compact);
        if (!meta.open(QIODevice::WriteOnly) || meta.write(json) != json.size() || !meta.commit())
            return tr("无法保存任务信息");
    }
    if (!QDir().mkpath(QFileInfo(destination).absolutePath()) || !QFile::rename(src.absoluteFilePath(), destination)) {
        entry.prune();
        return tr("移动失败，请检查权限或文件占用");
    }
    const bool committed = !session.isObject() || index.commit();
    if (!committed && QFile::rename(destination, src.absoluteFilePath())) {
        entry.prune();
        return tr("任务索引更新失败，已恢复文件");
    }
    if (data) {
        lock.unlock();
        emit surveyPathChanged(src.absoluteFilePath(), {});
    }
    emit fileTrashed(src.absoluteFilePath());
    return committed ? QString() : tr("文件已移至回收站，任务索引更新失败");
}

QString MagLabPaths::restoreFile(const QString& path)
{
    const QString root = rootDir();
    const QDir base(root);
    TrashEntry entry;
    if (root.isEmpty() || !trashEntry(base, QFileInfo(path), entry)) return tr("回收站文件已失效");

    // Validate existing ancestors before creating missing task folders.
    QDir parent(base);
    const auto parts = entry.relative.split('/');
    for (qsizetype i = 0; i + 1 < parts.size(); ++i) {
        const auto& part = parts[i];
        const QFileInfo next(parent, part);
        if (next.isSymLink() || (!next.exists() && !parent.mkdir(part))
            || !parent.cd(part) || !matchesRoot(base, QFileInfo(parent.absolutePath()), entry.relative.section('/', 0, i))) {
            return tr("原目录不可用");
        }
    }
    const auto destination = base.filePath(entry.relative);
    if (QFileInfo::exists(destination) || QFileInfo(destination).isSymLink()) return tr("原位置已有同名文件，请先改名");
    if (_fileInUse(QFileInfo(destination))) return tr("文件正在使用");

    const QDir survey(base.filePath("survey"));
    QLockFile lock(nameIndex(survey) + ".lock");
    QSaveFile index(nameIndex(survey));
    bool update = false;
    if (parts.first() == "survey") {
        if (!lock.tryLock()) return tr("任务正在更新，请稍后再试");
        // Older batches have no sidecar. Their original hierarchy is sufficient.
        QFile meta(entry.metadata());
        if (meta.exists()) {
            if (QFileInfo(meta).isSymLink() || !meta.open(QIODevice::ReadOnly)) return tr("无法读取任务信息");
            const auto record = QJsonDocument::fromJson(meta.readAll()).object();
            if (record.value("source").toString() != entry.relative || !record.value("session").isObject())
                return tr("任务信息不匹配");
            QJsonObject names;
            if (!readNames(survey, names)) return tr("无法读取任务索引");
            names.insert(survey.relativeFilePath(destination), record.value("session"));
            const auto json = QJsonDocument(names).toJson(QJsonDocument::Compact);
            if (!index.open(QIODevice::WriteOnly) || index.write(json) != json.size()) return tr("无法写入任务索引");
            update = true;
        }
    }
    if (!QFile::rename(path, destination)) return tr("恢复失败，请检查权限或文件占用");
    const bool committed = !update || index.commit();
    if (!committed && QFile::rename(destination, path)) return tr("任务索引更新失败，文件仍在回收站");
    if (lock.isLocked()) lock.unlock();
    entry.prune();
    emit fileRestored(destination);
    return committed ? QString() : tr("文件已恢复，任务索引更新失败");
}

QString MagLabPaths::renameSurveyFile(const QString& path, const QString& name)
{
    const QString root = rootDir();
    const QDir survey(root + "/survey");
    const QFileInfo src(path);
    const QString base = survey.canonicalPath();
    if (root.isEmpty() || base.isEmpty() || !src.isAbsolute() || src.isSymLink() || !src.isFile()
        || !surveyData(src) || !src.canonicalFilePath().startsWith(base + "/")
        || !src.absoluteFilePath().startsWith(survey.absolutePath() + "/")) {
        return tr("只能修改数据目录中的航磁文件");
    }
    if (_fileInUse(src)) return tr("文件正在录制或处理，请稍后再试");

    QString stem = name.trimmed().normalized(QString::NormalizationForm_C);
    const QString extension = "." + src.suffix();
    if (stem.endsWith(extension, Qt::CaseInsensitive)) stem.chop(extension.size());
    if (survey.relativeFilePath(src.absoluteFilePath()).startsWith("sim/")) {
        if (!stem.startsWith("sim_")) stem.prepend("sim_");
        if (stem.mid(4).trimmed().isEmpty()) return tr("请输入任务名称");
    }
    const QString kind = surveyKind(src.fileName());
    const QString tag = kind == "AMC" ? "_AMC" : kind == "ITL-ACNN" ? "_ITLACNN" : "";
    if (!tag.isEmpty() && stem.endsWith(tag, Qt::CaseInsensitive)) stem.chop(tag.size());
    if (!validSurveyStem(stem)) {
        return tr("请输入有效名称，最多 64 个字符");
    }
    const QString oldDir = src.absolutePath();
    const QDir day(src.dir().absolutePath() + "/..");
    const QString key = SurveyTaskFolder::key(src.dir().dirName());
    const bool compact = kind == "raw" && !key.isEmpty()
        && QDate::fromString(src.absolutePath().section('/', -2, -2), Qt::ISODate).isValid()
        && !QFileInfo(oldDir).isSymLink();
    const QString newDir = compact ? QDir::cleanPath(day.filePath(key + "-" + stem)) : oldDir;
    const bool moveFolder = oldDir != newDir;
    const QFileInfo dst(QDir(newDir), stem + tag + extension);
    if (!surveyData(dst) || surveyKind(dst.fileName()) != kind
        || stem.endsWith(".csv", Qt::CaseInsensitive) || stem.endsWith(".txt", Qt::CaseInsensitive)) {
        return tr("请保留原数据类型和扩展名");
    }
    if (src.absoluteFilePath() == dst.absoluteFilePath()) return {};
    QLockFile lock(nameIndex(survey) + ".lock");
    if (!lock.tryLock()) return tr("其他任务正在改名，请稍后再试");
    if (moveFolder && (QFileInfo::exists(newDir) || QFileInfo(newDir).isSymLink())) return tr("已有同名任务目录");
    const QString intermediate = src.dir().filePath(dst.fileName());
    if (intermediate != src.absoluteFilePath() &&
        (QFileInfo::exists(intermediate) || QFileInfo(intermediate).isSymLink())) {
        return tr("同一目录下已有该文件名");
    }
    QJsonObject names;
    if (!readNames(survey, names)) return tr("无法读取任务索引，原文件未修改");
    QList<QPair<QString, QString>> changes;
    changes.append({src.absoluteFilePath(), dst.absoluteFilePath()});
    if (moveFolder) {
        for (const auto& paths : std::as_const(_surveyUsers)) {
            for (const auto& used : paths) {
                if (!used.isEmpty() && QFileInfo(used).dir() == src.dir()) return tr("任务中有文件正在使用");
            }
        }
        const auto files = src.dir().entryInfoList(QDir::Files | QDir::NoSymLinks);
        for (const auto& file : files) {
            if (file == src || !surveyData(file)) continue;
            if (surveyKind(file.fileName()) == "raw") return tr("任务目录含多份原始数据，请分别整理");
            changes.append({file.absoluteFilePath(), QDir(newDir).filePath(file.fileName())});
        }
    }
    for (const auto& [from, to] : std::as_const(changes)) {
        const auto session = storedSession(QFileInfo(from), names.take(survey.relativeFilePath(from)).toObject());
        names.insert(survey.relativeFilePath(to), QJsonObject{{"day", session.day}, {"task", session.task}});
    }
    QSaveFile index(nameIndex(survey));
    const auto data = QJsonDocument(names).toJson(QJsonDocument::Compact);
    if (!index.open(QIODevice::WriteOnly) || index.write(data) != data.size()) return tr("无法写入任务索引");
    const bool moveFile = intermediate != src.absoluteFilePath();
    if (moveFile && !QFile::rename(src.absoluteFilePath(), intermediate)) return tr("改名失败，请检查文件权限或占用状态");
    const bool moved = moveFolder && QDir().rename(oldDir, newDir);
    const bool success = (!moveFolder || moved) && index.commit();
    if (!success) {
        const bool restored = !moved || QDir().rename(newDir, oldDir);
        if (restored && (!moveFile || QFile::rename(intermediate, src.absoluteFilePath()))) {
            return tr("目录或索引写入失败，已恢复原名");
        }
        if (restored) changes = {{src.absoluteFilePath(), intermediate}};
    }
    lock.unlock();
    for (const auto& [from, to] : std::as_const(changes)) emit surveyFileRenamed(from, to);
    return success ? QString() : tr("任务仅部分改名，请检查数据目录");
}

QVariantList MagLabPaths::surveyFiles()
{
    return surveyFilesForMode(-1);
}

namespace {
QVariantList surveyRows(const QString& root, int mode, const QPromise<QVariantMap>* job = nullptr,
                        const QFileInfoList* subset = nullptr)
{
    QVariantList result;
    if (root.isEmpty()) return result;
    const QString survey = root + "/survey";
    QJsonObject names;
    const QDir directory(survey);
    readNames(directory, names);
    QHash<QString, QString> labels;
    const auto files = subset ? *subset : filesBelow(survey, {"*.txt", "*.csv"}, job);
    for (const QFileInfo& info : files) {
        if (job && job->isCanceled()) return {};
        if (!surveyData(info)) continue;
        // Previous releases copied flat files to scalar/ on startup. Hide only verified copies.
        if (info.absolutePath() == survey && sameContents(info, QFileInfo(survey + "/scalar/" + info.fileName()))) continue;
        const int detected = sourceMode(info);
        if (mode >= 0 && detected != mode) continue;
        const auto entry = names.value(directory.relativeFilePath(info.absoluteFilePath())).toObject();
        const auto row = describe(info, detected, "survey", entry);
        // Named recordings can use either a legacy timestamp folder or a compact task folder.
        const bool namedRecording = QDate::fromString(info.absolutePath().section('/', -2, -2), Qt::ISODate).isValid()
                && !info.dir().dirName().startsWith(info.completeBaseName());
        if ((!entry.isEmpty() || namedRecording) && row.value("kind") == "raw") {
            labels.insert(modeKey(row), info.completeBaseName() + " · " + row.value("taskTime").toString());
        }
        result.append(row);
    }
    if (!labels.isEmpty()) {
        for (auto& item : result) {
            auto row = item.toMap();
            row["task"] = labels.value(modeKey(row), row.value("task").toString());
            item = row;
        }
    }
    return result;
}

QVariantList imageRows(const QString& root, const QString& category, const QVariantList& surveys,
                       const QPromise<QVariantMap>* job = nullptr, const QFileInfoList* subset = nullptr)
{
    if (category != "photos" && category != "magmap" && category != "photo-overlays") return {};
    if (root.isEmpty()) return {};
    const QStringList filters = {"*.jpg", "*.jpeg", "*.png"};
    auto files = subset ? *subset : filesBelow(root + "/" + category, filters, job);
    if (!subset && category == "photos") {
        files += filesBelow(root + "/Photo", filters, job);
        files += filesBelow(root + "/magmap", {"vis*.jpg", "vis*.jpeg", "vis*.png"}, job);
        std::stable_sort(files.begin(), files.end(), [](const QFileInfo& a, const QFileInfo& b) {
            return a.lastModified(QTimeZone::UTC) > b.lastModified(QTimeZone::UTC);
        });
    }
    // Legacy images carry a start time, but not a mode. Infer it only when all
    // matching recordings agree. Never associate by nearest date or list index.
    QHash<QString, int> modes;
    QHash<QString, QString> labels;
    for (const auto& item : surveys) {
        const auto row = item.toMap();
        const QString key = taskKey(row);
        const int mode = row.value("mode").toInt();
        labels.insert(modeKey(row), row.value("task").toString());
        modes.insert(key, modes.value(key, mode) == mode ? mode : -1);
    }
    QVariantList result;
    for (const auto& file : std::as_const(files)) {
        if (job && job->isCanceled()) return {};
        const QString name = file.fileName();
        if (category == "magmap" && name.startsWith("vis", Qt::CaseInsensitive)) continue;
        auto row = describe(file, sourceMode(file), category);
        if (row.value("mode").toInt() < 0 && !file.absolutePath().contains("/unclassified/")) {
            const QString key = taskKey(row);
            row["mode"] = modes.value(key, -1);
        }
        row["task"] = labels.value(modeKey(row), row.value("task").toString());
        result.append(row);
    }
    return result;
}

// Fast first page for the current date-tree layout. The exhaustive second pass
// still resolves legacy names, loose files and cross-category associations.
QFileInfoList firstPage(const QString& root, const QString& category, int mode, const QPromise<QVariantMap>& job)
{
    const QDir base(root + "/" + (category.isEmpty() ? QStringLiteral("survey") : category) + "/" + modeFolder(mode));
    const auto dirs = QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks;
    const QStringList filters = category.isEmpty() ? QStringList{"*.txt", "*.csv"} : QStringList{"*.jpg", "*.jpeg", "*.png"};
    QFileInfoList result;
    for (const auto& day : base.entryList(dirs, QDir::Name | QDir::Reversed)) {
        if (job.isCanceled()) return {};
        if (!QDate::fromString(day, Qt::ISODate).isValid()) continue;
        const QDir dateDir(base.filePath(day));
        for (const auto& task : dateDir.entryList(dirs, QDir::Name | QDir::Reversed)) {
            QDirIterator it(dateDir.filePath(task), filters, QDir::Files | QDir::Readable | QDir::NoSymLinks);
            while (it.hasNext()) {
                if (job.isCanceled()) return {};
                result.append(it.nextFileInfo());
                if (result.size() == 64) return result;
            }
        }
        if (!result.isEmpty()) break;
    }
    return result;
}

QVariantMap pageIndex(QVariantList rows, const QString& category, bool partial)
{
    // Sort once on the worker. QML receives only the date keys and requested page.
    std::stable_sort(rows.begin(), rows.end(), [](const QVariant& l, const QVariant& r) {
        const auto a = l.toMap(), b = r.toMap();
        for (const auto& key : {"day", "taskTime", "modified"}) {
            const int order = a.value(key).toString().compare(b.value(key).toString());
            if (order) return order > 0;
        }
        return false;
    });
    QHash<QString, QVariantList> pages;
    QHash<QString, QStringList> days;
    for (const auto& row : std::as_const(rows)) {
        const auto data = row.toMap();
        const QString mode = data.value("mode").toString(), day = data.value("day").toString();
        auto& page = pages[mode + "/" + day];
        if (page.isEmpty()) days[mode].append(day);
        page.append(row);
    }
    QVariantMap index, dates;
    for (auto it = pages.cbegin(); it != pages.cend(); ++it) index.insert(it.key(), it.value());
    for (auto it = days.cbegin(); it != days.cend(); ++it) dates.insert(it.key(), it.value());
    return {{"index", index}, {"days", dates}, {"category", category}, {"partial", partial}};
}

} // namespace

QVariantList MagLabPaths::surveyFilesForMode(int mode)
{
    return surveyRows(rootDir(), mode);
}

QVariantList MagLabPaths::imageFiles(const QString& category)
{
    return imageRows(rootDir(), category, surveyFiles());
}

MagLabFileQuery::MagLabFileQuery(QObject* parent) : QObject(parent)
{
    connect(&_watcher, &QFutureWatcher<QVariantMap>::resultReadyAt, this, [this](int i) {
        if (!_busy || _watcher.isCanceled()) return;
        const auto result = _watcher.resultAt(i);
        if (!result.contains("index")) return;
        _pages = result.value("index").toMap();
        emit indexed(result.value("category").toString(), result.value("days").toMap(), result.value("partial").toBool());
    });
    connect(&_watcher, &QFutureWatcher<QVariantMap>::finished, this, [this] {
        if (!_busy || _watcher.isCanceled()) return;
        const auto result = _watcher.future().resultCount() ? _watcher.result() : QVariantMap{};
        _busy = false;
        emit busyChanged();
        if (!_busy && !result.isEmpty() && !result.contains("index")) emit ready(result);
    });
}

MagLabFileQuery::~MagLabFileQuery()
{
    _watcher.cancel();
}

void MagLabFileQuery::cancel()
{
    if (!_busy) return;
    _watcher.cancel();
    _busy = false;
    emit busyChanged();
}

void MagLabFileQuery::_watch(const QFuture<QVariantMap>& future)
{
    // setFuture detaches queued notifications from a superseded request.
    _watcher.cancel();
    _watcher.setFuture(future);
    if (!_busy) {
        _busy = true;
        emit busyChanged();
    }
}

void MagLabFileQuery::refresh(const QString& category, int mode)
{
    // Resolve the singleton on its owning thread. Workers receive only immutable inputs.
    _refresh(MagLabPaths::instance()->rootDir(), category, mode);
}

void MagLabFileQuery::browse(const QString& category, int preferredMode, bool preview)
{
    _browse(MagLabPaths::instance()->rootDir(), category, preferredMode, preview);
}

void MagLabFileQuery::_browse(const QString& root, const QString& category, int preferredMode, bool preview)
{
    if (root.isEmpty() || (!category.isEmpty() && category != "photos" && category != "magmap" && category != "photo-overlays")) {
        cancel();
        _pages.clear();
        emit indexed(category, {}, false);
        return;
    }
    _watch(QtConcurrent::run([root, category, preferredMode, preview](QPromise<QVariantMap>& job) {
        const auto files = preview ? firstPage(root, category, preferredMode, job) : QFileInfoList{};
        if (job.isCanceled()) return;
        if (!files.isEmpty()) {
            auto quick = category.isEmpty() ? surveyRows(root, -1, &job, &files) : imageRows(root, category, {}, &job, &files);
            if (!quick.isEmpty()) job.addResult(pageIndex(std::move(quick), category, true));
        }
        if (job.isCanceled()) return;
        auto surveys = surveyRows(root, -1, &job);
        if (!category.isEmpty() && !job.isCanceled()) surveys = imageRows(root, category, surveys, &job);
        if (!job.isCanceled()) job.addResult(pageIndex(std::move(surveys), category, false));
    }));
}

QVariantList MagLabFileQuery::page(int mode, const QString& day) const
{
    const QString prefix = QString::number(mode) + "/";
    if (!day.isEmpty()) return _pages.value(prefix + day).toList();
    QVariantList all;
    auto it = _pages.cend();
    while (it != _pages.cbegin()) {
        --it;
        if (it.key().startsWith(prefix)) all.append(it.value().toList());
    }
    return all;
}

void MagLabFileQuery::purgeTrash(const QStringList& paths)
{
    if (!busy() && !paths.isEmpty()) _trash(MagLabPaths::instance()->rootDir(), paths);
}

void MagLabFileQuery::_trash(const QString& root, const QStringList& purge)
{
    // Only remove entries in the confirmed snapshot, never a new arrival or a whole directory.
    _watch(QtConcurrent::run([root, purge](QPromise<QVariantMap>& job) {
        const QDir base(root);
        int failed = 0;
        for (const auto& path : purge) {
            if (job.isCanceled()) return;
            TrashEntry entry;
            if (root.isEmpty() || !trashEntry(base, QFileInfo(path), entry) || !QFile::remove(path)) {
                ++failed;
                continue;
            }
            entry.prune();
        }
        job.addResult(QVariantMap{{"category", "trash"}, {"entries", trashRows(root, job)}, {"failed", failed}});
    }));
}

void MagLabFileQuery::_refresh(const QString& root, const QString& category, int mode)
{
    if (category == "trash") {
        _trash(root, {});
        return;
    }
    _watch(QtConcurrent::run([root, category, mode](QPromise<QVariantMap>& job) {
        if (job.isCanceled()) return;
        const auto surveys = surveyRows(root, mode, &job);
        if (job.isCanceled()) return;
        QVariantMap rows{{"surveys", surveys}, {"category", category}, {"mode", mode}};
        if (!category.isEmpty()) rows.insert("images", imageRows(root, category, surveys, &job));
        job.addResult(rows);
    }));
}

void MagLabFileQuery::loadHistory(const QString& path, int column, bool removeMean, double turnRate)
{
    _watch(QtConcurrent::run([path, column, removeMean, turnRate](QPromise<QVariantMap>& job) {
        if (!job.isCanceled()) job.addResult(readHistory(path, column, removeMean, &job, turnRate));
    }));
}

QVariantMap MagLabFileQuery::readHistory(const QString& path, int columnIndex, bool removeMean,
                                          const QPromise<QVariantMap>* job, double turnRate)
{
    QVariantMap out;
    out[QStringLiteral("ok")] = false;
    out[QStringLiteral("headers")] = QVariantList();
    out[QStringLiteral("time")] = QVariantList();
    out[QStringLiteral("values")] = QVariantList();
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        out[QStringLiteral("error")] = tr("无法读取数据文件");
        return out;
    }
    QTextStream stream(&file);
    const QString headerLine = stream.readLine().trimmed();
    if (headerLine.isEmpty()) {
        out[QStringLiteral("error")] = tr("数据文件为空");
        return out;
    }
    QString cleaned = headerLine;
    if (cleaned.startsWith(QChar(0xFEFF))) cleaned.remove(0, 1);
    const QRegularExpression separator(QStringLiteral("[,;\t]"));
    QStringList headers = cleaned.split(separator, Qt::KeepEmptyParts);
    for (QString& header : headers) header = header.trimmed();
    // -1 selects a magnetic channel for the storage preview.
    if (columnIndex == -1) {
        static const QRegularExpression magnetic(QStringLiteral("光泵|磁通门|\\bnT\\b|^(?:fg|scalar|pump)[12]"),
                                                  QRegularExpression::CaseInsensitiveOption);
        // Compensation exporters append a corrected channel to the full raw table.
        const QString last = headers.last();
        if (last == "AMC(nT)" || last == "ITLACNN(nT)") {
            columnIndex = headers.size() - 1;
        } else {
            columnIndex = headers.size() > 1 ? 1 : 0;
            for (int i = 1; i < headers.size(); ++i) {
                if (headers[i].contains(magnetic)) {
                    columnIndex = i;
                    break;
                }
            }
        }
    }
    out[QStringLiteral("column")] = columnIndex;
    if (columnIndex < 0 || columnIndex >= headers.size()) {
        out[QStringLiteral("error")] = tr("数据列索引无效");
        out[QStringLiteral("headers")] = headers;
        return out;
    }
    // Only compensation requests turn shading. Keep the accepted channel's sample
    // indices aligned with the full-resolution coordinates, even on a missing fix.
    const auto coordinateColumn = [&](const QString& names) {
        const QRegularExpression pattern(names, QRegularExpression::CaseInsensitiveOption);
        for (int i = 0; i < headers.size(); ++i) {
            if (pattern.match(headers.at(i)).hasMatch()) return i;
        }
        return -1;
    };
    const int east = coordinateColumn(QStringLiteral(R"(^(?:经度|lon|lng|longitude)(?:$|[^a-z]))"));
    const int north = coordinateColumn(QStringLiteral(R"(^(?:纬度|lat|latitude)(?:$|[^a-z]))"));
    const bool locate = turnRate > 0 && east >= 0 && north >= 0;
    std::vector<double> longitude, latitude;
    QVariantList times;
    QList<double> values;
    while (!stream.atEnd()) {
        if (job && job->isCanceled()) return {};
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty()) continue;
        const QStringList fields = line.split(separator, Qt::KeepEmptyParts);
        if (fields.size() <= columnIndex) continue;
        bool ok = false;
        const double value = fields.at(columnIndex).trimmed().toDouble(&ok);
        if (!ok || !std::isfinite(value)) continue;
        times.append(fields.at(0).trimmed());
        values.append(value);
        if (locate) {
            const auto coordinate = [&](int index) {
                bool valid = false;
                const double v = fields.value(index).toDouble(&valid);
                return valid ? v : std::numeric_limits<double>::quiet_NaN();
            };
            longitude.push_back(coordinate(east));
            latitude.push_back(coordinate(north));
        }
    }
    if (locate) out[QStringLiteral("turns")] = CompensationPlot::turns(longitude, latitude, turnRate);
    if (values.size() < 2) {
        out[QStringLiteral("headers")] = headers;
        const auto& header = headers.at(columnIndex);
        out[QStringLiteral("error")] = (header == "ITLACNN(nT)" || header == "AMC(nT)")
            ? tr("补偿列无有效曲线，请用原始数据重新补偿") : tr("数据点不足，无法绘图");
        return out;
    }
    double mean = 0.0;
    for (double value : values) mean += value;
    mean /= values.size();
    if (removeMean) {
        for (double& value : values) value -= mean;
    }
    // Preserve narrow anomalies and their order without shipping every sample to QML.
    QVariantList sampledTimes;
    QVariantList sampledValues;
    QVariantList indices;
    auto append = [&](qsizetype i) {
        indices.append(i);
        sampledTimes.append(times.at(i));
        sampledValues.append(values.at(i));
    };
    append(0);
    const qsizetype stride = values.size() <= 2000 ? 1 : (values.size() - 2 + 998) / 999;
    for (qsizetype i = 1; i < values.size() - 1; i += stride) {
        const auto begin = values.cbegin();
        const auto end = begin + std::min(i + stride, values.size() - 1);
        const auto [low, high] = std::minmax_element(begin + i, end);
        append(std::min(low, high) - begin);
        if (low != high) append(std::max(low, high) - begin);
    }
    append(values.size() - 1);
    out[QStringLiteral("indices")] = indices;
    out[QStringLiteral("ok")] = true;
    out[QStringLiteral("headers")] = headers;
    out[QStringLiteral("time")] = sampledTimes;
    out[QStringLiteral("values")] = sampledValues;
    const auto [minimum, maximum] = std::minmax_element(values.cbegin(), values.cend());
    out[QStringLiteral("peakToPeak")] = *maximum - *minimum;
    out[QStringLiteral("mean")] = mean;
    out[QStringLiteral("count")] = values.size();
    return out;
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
