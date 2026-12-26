#include "SurveyNamingTest.h"

#include "Common/MagLabPaths.h"
#include "Compensation/CompensationData.h"
#include "Compensation/CompensationPlot.h"
#include "Survey/SimpleTest/DataRecorder.h"

#include <QDir>
#include <QFile>
#include <QSet>
#include <QSignalSpy>
#include <QTemporaryDir>

namespace {
bool createFile(const QString& path, const QByteArray& data = "scalar1,scalar2\n1,2\n")
{
    QFile file(path);
    return file.open(QIODevice::WriteOnly | QIODevice::NewOnly) && file.write(data) == data.size();
}
}

void SurveyNamingTest::_recordAndRename()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const QString key = QStringLiteral("2026-12-23-142301-RUNNING");
    const QString parent = paths.sessionDir("survey", key, 1, true);
    auto* recorder = DataRecorder::instance();
    QVERIFY(!recorder->isRecording());
    recorder->startRecord(parent, key);
    const QString first = recorder->filePath();
    recorder->push("fg1,fg2");
    recorder->push("5,3");
    QVERIFY(recorder->stopRecord());
    QVERIFY(!first.isEmpty());
    const auto photos = paths.sessionDir("photos", first, 1);
    const auto maps = paths.sessionDir("magmap", first, 1);
    QVERIFY(createFile(photos + "/frame.jpg"));
    QVERIFY(createFile(maps + "/map.png"));
    recorder->startRecord(parent, key);
    const QString second = recorder->filePath();
    recorder->push("fg1,fg2");
    recorder->push("7,4");
    QVERIFY(recorder->stopRecord());
    QVERIFY(!second.isEmpty() && second != first);

    QSignalSpy updates(&paths, &MagLabPaths::surveyFileRenamed);
    QVERIFY(paths.renameSurveyFile(first, "海试 A01").isEmpty());
    QCOMPARE(updates.size(), 1);
    const QString renamed = updates.first().at(1).toString();
    QCOMPARE(renamed, parent + "/142301-RUNNING-海试 A01/海试 A01.txt");
    QCOMPARE(QFileInfo(second).dir().dirName(), QStringLiteral("142301-RUNNING_2"));
    QVERIFY(!QFile::exists(first));
    QFile f(renamed);
    QVERIFY(f.open(QIODevice::ReadOnly | QIODevice::Text));
    QCOMPARE(f.readAll(), QByteArray("fg1,fg2\n5,3\n"));
    f.close();

    MagLabPaths reopened;
    reopened._root = tmp.path();
    reopened._rootResolved = true;
    QCOMPARE(reopened.sessionDir("photos", renamed, 1), photos);
    QCOMPARE(reopened.sessionDir("magmap", renamed, 1), maps);
    QCOMPARE(reopened.surveyFilesForMode(1).size(), 2);
    for (const auto& item : reopened.surveyFilesForMode(1)) {
        const auto row = item.toMap();
        QCOMPARE(row.value("task").toString().startsWith("海试 A01"), row.value("path").toString() == renamed);
    }
    for (const auto& category : {"photos", "magmap"}) {
        const auto files = reopened.imageFiles(category);
        QCOMPARE(files.size(), 1);
        QCOMPARE(files.first().toMap().value("task").toString(), QStringLiteral("海试 A01 · 14:23:01"));
    }
    QVERIFY(reopened.renameSurveyFile(renamed, "复测.txt").isEmpty());
    QVERIFY(QFile::exists(parent + "/142301-RUNNING-复测/复测.txt"));
    QFile next(second);
    QVERIFY(next.open(QIODevice::ReadOnly | QIODevice::Text));
    QCOMPARE(next.readAll(), QByteArray("fg1,fg2\n7,4\n"));
}

void SurveyNamingTest::_legacyAndCompensation()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const auto source = paths.scalarSurveyDir() + "/2025-04-03-154900-RUNNING.txt";
    QVERIFY(createFile(source));
    const auto output = paths.compensationFile(source, 0);
    QVERIFY(createFile(output));
    QVERIFY(paths.renameSurveyFile(source, "旧测线").isEmpty());
    QVERIFY(paths.renameSurveyFile(output, "补偿后").isEmpty());
    const auto rows = paths.surveyFilesForMode(0);
    QCOMPARE(rows.size(), 2);
    for (const auto& item : rows) {
        const auto row = item.toMap();
        QCOMPARE(row.value("day").toString(), QStringLiteral("2025-04-03"));
        QCOMPARE(row.value("task").toString(), QStringLiteral("旧测线 · 15:49:00"));
        if (row.value("name").toString() == "旧测线.txt") {
            QCOMPARE(QFileInfo(paths.compensationFile(row.value("path").toString(), 0)).absolutePath(), QFileInfo(output).absolutePath());
        } else {
            QCOMPARE(row.value("name").toString(), QStringLiteral("补偿后_AMC.csv"));
            QCOMPARE(row.value("kind").toString(), QStringLiteral("AMC"));
        }
    }
    const auto vec = paths.vectorSurveyDir() + "/test_ITLACNN.csv";
    QVERIFY(createFile(vec, "fg1,fg2\n3,4\n"));
    QVERIFY(paths.renameSurveyFile(vec, "V2_ITLACNN.csv").isEmpty());
    QVERIFY(QFile::exists(paths.vectorSurveyDir() + "/V2_ITLACNN.csv"));
}

void SurveyNamingTest::_rejectUnsafeNames()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const QString file = paths.scalarSurveyDir() + "/source.txt";
    QVERIFY(createFile(file));
    QVERIFY(createFile(paths.scalarSurveyDir() + "/taken.txt"));
    QVERIFY(createFile(tmp.filePath("external.txt")));
    QSignalSpy updates(&paths, &MagLabPaths::surveyFileRenamed);
    {
        QObject writer;
        paths.setSurveyFilesInUse(&writer, {file});
        QVERIFY(!paths.renameSurveyFile(file, "active").isEmpty());
    }
    for (const auto& invalid : {"", "..", "../escape", "a\\b", "CON", "aux.txt", "a:b", "A.", "taken",
                                "wrong.csv", "test_AMC", "txtvis1", "detection_results"}) {
        QVERIFY2(!paths.renameSurveyFile(file, invalid).isEmpty(), invalid);
    }
    QVERIFY(!paths.renameSurveyFile(tmp.filePath("external.txt"), "outside").isEmpty());
    QVERIFY(!paths.renameSurveyFile(file, QString(65, 'a')).isEmpty());
    QVERIFY(createFile(tmp.filePath("survey/.task-names.json"), "invalid"));
    QVERIFY(!paths.renameSurveyFile(file, "damaged").isEmpty());
    QVERIFY(QFile::exists(file));
    QCOMPARE(updates.size(), 0);
}

void SurveyNamingTest::_numberedTasks()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    for (const auto& invalid : {"", "../xx", "txtvis", "A:1", "a_AMC.txt", "NUL", ".hidden"}) {
        QVERIFY2(paths.reserveSurveyStem(invalid).isEmpty(), invalid);
    }
    const QString prefix = QStringLiteral("海试 A");
    const QString session = QStringLiteral("2026-12-23-142301-RUNNING");
    const auto name = paths.reserveSurveyStem(prefix);
    QCOMPARE(name, QStringLiteral("海试 A_001"));
    auto* recorder = DataRecorder::instance();
    recorder->startRecord(paths.sessionDir("survey", session, 0, true), session, name);
    recorder->push("scalar1,scalar2");
    recorder->push("12,13");
    const QString file = recorder->filePath();
    QVERIFY(recorder->stopRecord());
    QCOMPARE(QFileInfo(file).fileName(), name + ".txt");
    QCOMPARE(QFileInfo(file).dir().dirName(), "142301-RUNNING-" + name);
    const auto photos = paths.sessionDir("photos", file, 0);
    QVERIFY(createFile(photos + "/frame.jpg"));
    QCOMPARE(paths.imageFiles("photos").first().toMap().value("task").toString(), name + " · 14:23:01");
    const auto derived = paths.compensationFile(file, 0);
    QVERIFY(createFile(derived));
    const auto renamedStem = prefix + "_重点复测";
    const auto parent = paths.sessionDir("survey", session, 0, true);
    const auto renamed = parent + "/142301-RUNNING-" + renamedStem + "/" + renamedStem + ".txt";
    {
        QObject worker;
        paths.setSurveyFilesInUse(&worker, {derived});
        QVERIFY(!paths.renameSurveyFile(file, renamedStem).isEmpty());
        QVERIFY(QFileInfo::exists(file));
    }
    QSignalSpy moved(&paths, &MagLabPaths::surveyFileRenamed);
    QVERIFY(paths.renameSurveyFile(file, renamedStem).isEmpty());
    QCOMPARE(moved.size(), 2);
    QVERIFY(QFileInfo::exists(renamed));
    QVERIFY(QFileInfo::exists(moved.at(1).at(1).toString()));
    QCOMPARE(paths.sessionDir("photos", renamed, 0), photos);
    QCOMPARE(paths.sessionDir("survey", renamed, 0), QFileInfo(renamed).absolutePath());
    QCOMPARE(paths.imageFiles("photos").first().toMap().value("task").toString(), renamedStem + " · 14:23:01");

    MagLabPaths reopened;
    reopened._root = tmp.path();
    reopened._rootResolved = true;
    QCOMPARE(reopened.reserveSurveyStem("另一海区"), QStringLiteral("另一海区_001"));
    QCOMPARE(reopened.reserveSurveyStem("海试 a"), QStringLiteral("海试 a_002"));
    const auto manual = paths.vectorSurveyDir() + "/existing.txt";
    QVERIFY(createFile(manual, "fg1,fg2\n1,2\n"));
    QVERIFY(paths.renameSurveyFile(manual, prefix + "_009").isEmpty());
    QCOMPARE(reopened.reserveSurveyStem(prefix), prefix + "_010");
    const auto counter = tmp.filePath("survey/.task-sequences.json");
    QFile damaged(counter);
    QVERIFY(damaged.open(QIODevice::WriteOnly | QIODevice::Truncate));
    damaged.write("broken");
    damaged.close();
    QVERIFY(reopened.reserveSurveyStem(prefix).isEmpty());
}

void SurveyNamingTest::_simulationIsolation()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const QString dir = paths.sessionDir("survey", "2026-12-24-142301-RUNNING", 2, true);
    QCOMPARE(dir, tmp.path() + "/survey/sim/2026-12-24");
    QVERIFY(QDir(dir).mkdir("142301-RUNNING-sim_001"));
    const QString file = dir + "/142301-RUNNING-sim_001/sim_001.txt";
    QVERIFY(createFile(file, "fg1x,fg2x\n1,2\n"));
    QVERIFY(paths.surveyFilesForMode(0).isEmpty());
    QVERIFY(paths.surveyFilesForMode(1).isEmpty());
    QCOMPARE(paths.surveyFilesForMode(2).size(), 1);
    QVERIFY(paths.renameSurveyFile(file, "trial").isEmpty());
    const QString renamed = dir + "/142301-RUNNING-sim_trial/sim_trial.txt";
    QVERIFY(QFile::exists(renamed));
    QVERIFY(!paths.renameSurveyFile(renamed, "sim_").isEmpty());
    QVERIFY(paths.trashFile(renamed).isEmpty());
    QVERIFY(paths.surveyFilesForMode(2).isEmpty());
}

void SurveyNamingTest::_asyncFilesAndHistory()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const auto path = paths.vectorSurveyDir() + "/vector.txt";
    QVERIFY(createFile(path, "time,fg1,fg2\n100000,1,10\n100001,3,30\n"));
    QVERIFY(createFile(paths.scalarSurveyDir() + "/scalar.txt"));
    const auto sim = paths.surveyDirForMode(2) + "/sim_001.txt";
    QVERIFY(createFile(sim, "time,fg1x,fg1y,fg1z\n100000,21,22,23\n100001,31,32,33\n"));
    QVERIFY(createFile(paths.photoDir() + "/photo.jpg"));
    MagLabFileQuery query;
    QSignalSpy ready(&query, &MagLabFileQuery::ready);
    query._refresh(tmp.path(), "", 0);
    query._refresh(tmp.path(), "photos", -1);
    QTRY_COMPARE_WITH_TIMEOUT(ready.count(), 1, 5000);
    const auto rows = ready.takeFirst().first().toMap();
    const auto surveys = rows.value("surveys").toList();
    QCOMPARE(surveys.size(), 3);
    QSet<int> modes;
    for (const auto& file : surveys) modes.insert(file.toMap().value("mode").toInt());
    QCOMPARE(modes, QSet<int>({0, 1, 2}));
    QCOMPARE(rows.value("images").toList().size(), 1);
    query.loadHistory(sim, -1, false);
    QTRY_COMPARE_WITH_TIMEOUT(ready.count(), 1, 5000);
    const auto simHistory = ready.takeFirst().first().toMap();
    QCOMPARE(simHistory.value("column").toInt(), 1);
    QCOMPARE(simHistory.value("values").toList(), QVariantList({21.0, 31.0}));
    QVERIFY(!query.busy());
    query.loadHistory(path, 1, false);
    query.loadHistory(path, 2, true);
    QTRY_COMPARE_WITH_TIMEOUT(ready.count(), 1, 5000);
    const auto history = ready.takeFirst().first().toMap();
    QVERIFY(history.value("ok").toBool());
    QCOMPARE(history.value("mean").toDouble(), 20.0);
    QCOMPARE(history.value("values").toList(), QVariantList({-10.0, 10.0}));
    query.loadHistory(path, 1, false);
    query.cancel();
    QVERIFY(!query.busy());
    query._refresh(tmp.path(), "", 1);
    QTRY_COMPARE_WITH_TIMEOUT(ready.count(), 1, 5000);
    QCOMPARE(ready.takeFirst().first().toMap().value("surveys").toList().size(), 1);
}

void SurveyNamingTest::_storagePages()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto latest = tmp.filePath("survey/vector/2026-12-24/145900-RUNNING");
    const auto previous = tmp.filePath("survey/vector/2026-12-23/125900-RUNNING");
    QVERIFY(QDir().mkpath(latest));
    QVERIFY(QDir().mkpath(previous));
    for (int i = 0; i < 70; ++i)
        QVERIFY(createFile(latest + "/" + QString::number(i) + ".txt", "fg1,fg2\n1,2\n"));
    QVERIFY(createFile(previous + "/older.txt", "fg1,fg2\n1,2\n"));

    MagLabFileQuery query;
    QList<int> counts;
    connect(&query, &MagLabFileQuery::indexed, &query, [&](const QString& category, const QVariantMap& days, bool partial) {
        QVERIFY(category.isEmpty());
        QCOMPARE(days.value("1").toStringList().value(0), QStringLiteral("2026-12-24"));
        QCOMPARE(partial, counts.isEmpty());
        counts.append(query.page(1, "2026-12-24").size());
    });
    query._browse(tmp.path(), "photos", 1, true);
    query._browse(tmp.path(), "", 1, true);
    QTRY_VERIFY_WITH_TIMEOUT(!query.busy(), 5000);
    QCOMPARE(counts, (QList<int>{64, 70}));
    QCOMPARE(query.page(1, "").size(), 71);
    QVERIFY(query.page(0, "").isEmpty());
    QVERIFY(createFile(latest + "/new.txt", "fg1,fg2\n1,2\n"));
    query._browse(tmp.path(), "", 1, false);
    QTRY_VERIFY_WITH_TIMEOUT(!query.busy(), 5000);
    QCOMPARE(counts, (QList<int>{64, 70, 71}));
}

void SurveyNamingTest::_trashSingleFile()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const QString dir = paths.vectorSurveyDir();
    const QString raw = dir + "/海试_001.txt";
    const QString derived = dir + "/other_ITLACNN.csv";
    const QString photo = paths.photoDir() + "/shot.jpg";
    QCOMPARE(paths.reserveSurveyStem("海试"), QStringLiteral("海试_001"));
    QVERIFY(createFile(dir + "/original.txt"));
    QVERIFY(paths.renameSurveyFile(dir + "/original.txt", "海试_001").isEmpty());
    QVERIFY(createFile(derived));
    QVERIFY(createFile(photo));
    QSignalSpy updates(&paths, &MagLabPaths::fileTrashed);
    QSignalSpy changes(&paths, &MagLabPaths::surveyPathChanged);
    QObject owner;
    paths.setSurveyFilesInUse(&owner, {raw, photo});
    QVERIFY(!paths.trashFile(raw).isEmpty());
    QVERIFY(!paths.trashFile(photo).isEmpty());
    QVERIFY(!paths.trashFile(dir).isEmpty());
    QVERIFY(!paths.trashFile(tmp.filePath("survey/.task-names.json")).isEmpty());
    QVERIFY(createFile(tmp.filePath("external.txt")));
    QVERIFY(!paths.trashFile(tmp.filePath("external.txt")).isEmpty());
#ifdef Q_OS_UNIX
    QVERIFY(QFile::link(raw, dir + "/link.txt"));
    QVERIFY(!paths.trashFile(dir + "/link.txt").isEmpty());
    QVERIFY(QFile::link(dir, tmp.filePath("survey/alias")));
    QVERIFY(!paths.trashFile(tmp.filePath("survey/alias/海试_001.txt")).isEmpty());
#endif
    QCOMPARE(updates.count(), 0);
    paths.setSurveyFilesInUse(&owner, {});
    QVERIFY(paths.trashFile(raw).isEmpty());
    QCOMPARE(changes.count(), 1);
    QCOMPARE(changes.first().at(0).toString(), raw);
    QVERIFY(changes.first().at(1).toString().isEmpty());
    QVERIFY(!QFile::exists(raw));
    QVERIFY(QFile::exists(derived));
    QVERIFY(QFile::exists(photo));
    QVERIFY(!paths.trashFile(raw).isEmpty());
    QCOMPARE(paths.surveyFiles().size(), 1);
    QCOMPARE(paths.reserveSurveyStem("海试"), QStringLiteral("海试_002"));
    QFile index(tmp.filePath("survey/.task-names.json"));
    QVERIFY(index.open(QIODevice::ReadOnly));
    QVERIFY(!index.readAll().contains("海试_001"));
    QVERIFY(createFile(raw, "second"));
    QVERIFY(paths.trashFile(raw).isEmpty());
    const QDir trash(tmp.filePath("Trash"));
    const auto batches = trash.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    QCOMPARE(batches.size(), 2);
    for (const auto& batch : batches) {
        const auto copy = trash.filePath(batch + "/survey/vector/海试_001.txt");
        QVERIFY(QFile::exists(copy));
        QVERIFY(!paths.trashFile(copy).isEmpty());
    }
    QVERIFY(paths.trashFile(photo).isEmpty());
    QCOMPARE(updates.count(), 3);
    QCOMPARE(changes.count(), 2);
    QVERIFY(paths.imageFiles("photos").isEmpty());
}

void SurveyNamingTest::_recoverTrash()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const auto original = paths.scalarSurveyDir() + "/2025-04-03-154900-RUNNING.txt";
    QVERIFY(createFile(original, "time,scalar1\n123400,50231\n"));
    QVERIFY(paths.renameSurveyFile(original, "旧测线").isEmpty());
    const auto renamed = paths.scalarSurveyDir() + "/旧测线.txt";
    QVERIFY(paths.trashFile(renamed).isEmpty());
    MagLabFileQuery query;
    QSignalSpy ready(&query, &MagLabFileQuery::ready);
    QSignalSpy restored(&paths, &MagLabPaths::fileRestored);
    query._refresh(tmp.path(), "trash", -1);
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    auto rows = ready.takeFirst().first().toMap().value("entries").toList();
    QCOMPARE(rows.size(), 1);
    const auto stored = rows.first().toMap().value("path").toString();
    QVERIFY(!paths.restoreFile(renamed).isEmpty());
    QVERIFY(createFile(renamed, "conflict"));
    QVERIFY(!paths.restoreFile(stored).isEmpty());
    QVERIFY(QFile::exists(stored));
    QFile existing(renamed);
    QVERIFY(existing.open(QIODevice::ReadOnly));
    QCOMPARE(existing.readAll(), QByteArray("conflict"));
    existing.close();
    QVERIFY(existing.remove());
    QVERIFY(paths.restoreFile(stored).isEmpty());
    QCOMPARE(restored.size(), 1);
    QCOMPARE(restored.first().first().toString(), renamed);
    QVERIFY(QFile::exists(renamed));
    QVERIFY(!QFile::exists(stored));
    QCOMPARE(paths.surveyFiles().first().toMap().value("day").toString(), QStringLiteral("2025-04-03"));
    QVERIFY(QDir(tmp.filePath("Trash")).isEmpty());

    // First-generation bins contain only the original relative path.
    const auto relative = QStringLiteral("survey/sim/2026-12-24/214117-RUNNING-sim_003/sim_003.txt");
    const auto old = tmp.filePath("Trash/20261224-214122-6990fc0c/" + relative);
    QVERIFY(QDir().mkpath(QFileInfo(old).absolutePath()));
    QVERIFY(createFile(old));
    QVERIFY(paths.restoreFile(old).isEmpty());
    QVERIFY(QFile::exists(tmp.filePath(relative)));
    QCOMPARE(paths.surveyFilesForMode(2).size(), 1);
    QVERIFY(QDir(tmp.filePath("Trash")).isEmpty());
}

void SurveyNamingTest::_purgeSnapshot()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    MagLabPaths paths;
    paths._root = tmp.path();
    paths._rootResolved = true;
    const QString photo = paths.photoDir() + "/photo.png";
    const QString raw = paths.vectorSurveyDir() + "/raw.txt";
    const QString map = paths.magMapDir() + "/map.png";
    const QString external = tmp.filePath("outside.txt");
    for (const auto& file : {photo, raw, map, external}) QVERIFY(createFile(file));
    QVERIFY(paths.trashFile(photo).isEmpty());
    QVERIFY(paths.trashFile(raw).isEmpty());
    const auto unrelated = tmp.filePath("Trash/other.txt");
    QVERIFY(createFile(unrelated));
    MagLabFileQuery query;
    QSignalSpy ready(&query, &MagLabFileQuery::ready);
    query._trash(tmp.path(), {});
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    const auto entries = ready.takeFirst().first().toMap().value("entries").toList();
    QCOMPARE(entries.size(), 2);
    QStringList targets;
    for (const auto& entry : entries) targets << entry.toMap().value("path").toString();
    QVERIFY(paths.trashFile(map).isEmpty());
    query._trash(tmp.path(), {targets.first()});
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    const auto result = ready.takeFirst().first().toMap();
    QCOMPARE(result.value("failed").toInt(), 0);
    QCOMPARE(result.value("entries").toList().size(), 2);
    QVERIFY(!QFile::exists(targets.first()));
    QVERIFY(QFile::exists(targets.last()));
    QStringList remove{external, unrelated, targets.last()};
#ifdef Q_OS_UNIX
    const auto link = tmp.filePath("Trash/20261224-220000-aabbccdd/survey");
    QVERIFY(QDir().mkpath(QFileInfo(link).absolutePath()));
    QVERIFY(QFile::link(tmp.path(), link));
    remove << (link + "/outside.txt");
    QVERIFY(!paths.restoreFile(remove.last()).isEmpty());
#endif
    query._trash(tmp.path(), remove);
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    const auto final = ready.takeFirst().first().toMap();
    QCOMPARE(final.value("failed").toInt(), remove.size() - 1);
    QVERIFY(QFile::exists(external));
    QVERIFY(QFile::exists(unrelated));
    const auto remaining = final.value("entries").toList();
    QCOMPARE(remaining.size(), 1);
    const auto retained = remaining.first().toMap().value("path").toString();
    QVERIFY(paths.restoreFile(retained).isEmpty());
    QVERIFY(QFile::exists(map));
}

void SurveyNamingTest::_compensationRows()
{
    QCOMPARE(CompensationData::readRow("101010,123,345", 4).join(','), QStringLiteral("101010,123,345,"));
    QCOMPARE(CompensationData::readRow("101010,123,345,00FF,", 4).size(), 4);
    QVERIFY(CompensationData::readRow("101010,123,345,00FF,17", 4).isEmpty());
    QVERIFY(CompensationData::readRow(QStringLiteral("101010,123,345,A\0B"), 4).isEmpty());
    double value = 0;
    QVERIFY(!CompensationData::number("nan", value));
    QVERIFY(!CompensationData::number("", value));
    QVERIFY(CompensationData::number("-4278.125", value));
    QCOMPARE(value, -4278.125);

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto old = tmp.filePath("invalid_ITLACNN.csv");
    QVERIFY(createFile(old, "time,fg1x,ITLACNN(nT)\n100000,321,nan\n100001,432,nan\n"));
    const auto result = MagLabFileQuery::readHistory(old, -1, false);
    QVERIFY(!result.value("ok").toBool());
    QVERIFY(!result.value("error").toString().isEmpty());
    QVERIFY(MagLabFileQuery::readHistory(old, 1, false).value("ok").toBool());
}

void SurveyNamingTest::_previewPeaks()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto corrected = tmp.filePath("corrected_AMC.csv");
    QVERIFY(createFile(corrected, "time,lon,光泵1(nT),AMC(nT)\n1,119,50000,3\n2,119,50010,1\n"));
    const auto comp = MagLabFileQuery::readHistory(corrected, -1, false);
    QCOMPARE(comp.value("column").toInt(), 3);
    QCOMPARE(comp.value("values").toList(), QVariantList({3.0, 1.0}));
    QCOMPARE(MagLabFileQuery::readHistory(corrected, 2, false).value("mean").toDouble(), 50005.0);
    const auto path = tmp.filePath("survey.txt");
    QByteArray text("time,lon,磁通门1_X(nT),磁通门1_Y(nT)\n");
    for (int i = 0; i < 10000; ++i) {
        text += "130001,120,";
        text += QByteArray::number(i == 3031 ? -22 : i == 3032 ? 38 : 0);
        text += ",1\n";
    }
    QVERIFY(createFile(path, text));
    const auto out = MagLabFileQuery::readHistory(path, -1, true);
    QVERIFY(out.value("ok").toBool());
    QCOMPARE(out.value("column").toInt(), 2);
    QCOMPARE(out.value("count").toInt(), 10000);
    QCOMPARE(out.value("peakToPeak").toDouble(), 60.0);
    const auto ids = out.value("indices").toList();
    QCOMPARE(ids.size(), out.value("values").toList().size());
    QCOMPARE(ids.size(), out.value("time").toList().size());
    QVERIFY(ids.size() <= 2000);
    QCOMPARE(ids.first().toInt(), 0);
    QCOMPARE(ids.last().toInt(), 9999);
    QVERIFY(ids.contains(3031));
    QVERIFY(ids.contains(3032));
    for (int i = 1; i < ids.size(); ++i) QVERIFY(ids[i].toInt() > ids[i - 1].toInt());
}

void SurveyNamingTest::_compensationTrackTurns()
{
    for (const int hz : {1, 5, 20, 100, 200}) {
        const int n = hz * 20;
        std::vector<double> lon(n), lat(n);
        for (int i = 0; i < n; ++i) {
            lon[i] = std::remainder(179.999 + i * 0.000083 / hz, 360.);
            lat[i] = 35.6 + i * 0.000063 / hz;
        }
        // An oblique straight line crossing the antimeridian is still straight.
        QVERIFY(CompensationPlot::turns(lon, lat, hz).isEmpty());
        for (int i = n / 2; i < n; ++i) lat[i] = lat[n - i - 1];
        const auto turns = CompensationPlot::turns(lon, lat, hz);
        QCOMPARE(turns.size(), 1);
        QVERIFY(turns.first().toPointF().x() < n / 2);
        QVERIFY(turns.first().toPointF().y() > n / 2);
        for (int i = n / 2; i < n; ++i) lon[i] = lon[n - i - 1];
        QCOMPARE(CompensationPlot::turns(lon, lat, hz).size(), 1);
        lon[n / 2] = lat[n / 2] = 0;
        QVERIFY(CompensationPlot::turns(lon, lat, hz).isEmpty());
        for (int i = 0; i < n; ++i) {
            lon[i] = 119 + 0.000002 * std::sin(i);
            lat[i] = 35 + 0.000002 * std::cos(i);
        }
        QVERIFY(CompensationPlot::turns(lon, lat, hz).isEmpty());
    }
}

void SurveyNamingTest::_comparisonPeaks()
{
    std::vector<double> raw(10000), corrected(10000);
    raw[3031] = 240;
    corrected[3032] = -25;
    const std::vector<QString> rows(raw.size(), QStringLiteral("120000,119,35"));
    const auto figure = CompensationPlot::make(raw, corrected, rows, {}, {}, 20, QStringLiteral("AMC"), 0, 0);
    const auto ids = figure.value("indices").toList();
    QVERIFY(!ids.isEmpty());
    QVERIFY(ids.size() <= 4098);
    QCOMPARE(ids.first().toInt(), 0);
    QCOMPARE(ids.last().toInt(), 9999);
    QVERIFY(ids.contains(3031));
    QVERIFY(ids.contains(3032));
    QCOMPARE(figure.value("corrected").toList().size(), ids.size());
    QCOMPARE(figure.value("values").toList().size(), ids.size());
    QVERIFY(figure.value("turns").toList().isEmpty());
    for (int i = 1; i < ids.size(); ++i) QVERIFY(ids[i].toInt() > ids[i - 1].toInt());
}

UT_REGISTER_TEST(SurveyNamingTest, TestLabel::Unit, TestLabel::Utilities)
