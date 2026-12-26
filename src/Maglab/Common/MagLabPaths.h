/****************************************************************************
 *
 * MagLabPaths — single entry point for all MagLab data storage locations and
 * the Android storage-permission flow.
 *
 * Every MagLab feature (survey capture, magnetic map, mission archive, RTSP
 * video) must obtain its directories through this class instead of hardcoding
 * a path. Android uses app-private data without broad storage permissions;
 * desktop preserves Documents/MagLab when writable.
 *
 ****************************************************************************/

#pragma once

#include <QObject>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QVariantMap>
#include <QHash>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>
#include <QtQml/QQmlEngine>

class MagLabPaths : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool storageReady READ storageReady NOTIFY storageReadyChanged)

public:
    static MagLabPaths* instance();
    static MagLabPaths* create(QQmlEngine*, QJSEngine*)
    {
        MagLabPaths* paths = instance();
        QQmlEngine::setObjectOwnership(paths, QQmlEngine::CppOwnership);
        return paths;
    }

    Q_INVOKABLE QString rootDir();
    Q_INVOKABLE QString surveyDir();
    Q_INVOKABLE QString scalarSurveyDir();
    Q_INVOKABLE QString vectorSurveyDir();
    Q_INVOKABLE QString surveyDirForMode(int mode);
    QString compensationFile(const QString& source, int mode);
    Q_INVOKABLE QString sessionDir(const QString& category, const QString& source, int mode, bool recordingParent = false);
    Q_INVOKABLE QVariantList imageFiles(const QString& category);
    Q_INVOKABLE QString magMapDir();
    Q_INVOKABLE QString photoDir();
    Q_INVOKABLE QString photoMetaDir();
    Q_INVOKABLE QString photoOverlayDir();
    Q_INVOKABLE QStringList photoFiles();
    Q_INVOKABLE QString missionsDir();
    Q_INVOKABLE QString videoDir();

    static bool validTaskPrefix(const QString& prefix);
    QString reserveSurveyStem(const QString& prefix);
    Q_INVOKABLE QString newSurveyFile();
    Q_INVOKABLE QString newMagMapFile(const QString& suffix = QStringLiteral("png"));
    /// Newest-first list of generated magnetic map images in the private map directory.
    Q_INVOKABLE QStringList magMapFiles();
    Q_INVOKABLE QVariantList surveyFiles();
    /// Newest-first survey files restricted to scalar (0) or vector (1) data.
    Q_INVOKABLE QVariantList surveyFilesForMode(int mode);
    /// Keep a recording and its task folder in sync without changing the session key.
    Q_INVOKABLE QString renameSurveyFile(const QString& path, const QString& name);
    /// Move one managed data file or image to the local trash. Empty on success.
    Q_INVOKABLE QString trashFile(const QString& path);
    Q_INVOKABLE QString restoreFile(const QString& path);
    void setSurveyFilesInUse(QObject* owner, const QStringList& paths);

    bool storageReady() const { return _storageReady; }

    Q_INVOKABLE void requestStoragePermission();
    Q_INVOKABLE QString diagnostics();

signals:
    void storageReadyChanged();
    void surveyRecordingStarted();
    void surveySaved(const QString& path, const QString& prefix);
    // Path bindings also need to clear references on removal (newPath is empty).
    void surveyPathChanged(const QString& oldPath, const QString& newPath);
    void fileTrashed(const QString& path);
    void fileRestored(const QString& path);
    void surveyFileRenamed(const QString& oldPath, const QString& newPath);

private:
    friend class SurveyNamingTest;
    explicit MagLabPaths(QObject* parent = nullptr);

    bool _fileInUse(const QFileInfo& file) const;
    QString _subDir(const QString& name);
    QString _root;              // Documents/MagLab (resolved on first use)
    QHash<QObject*, QStringList> _surveyUsers;
    bool    _rootResolved = false;
    bool    _storageReady = false;
};

/// One query per independent view. Only the latest request may update that view.
class MagLabFileQuery : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit MagLabFileQuery(QObject* parent = nullptr);
    ~MagLabFileQuery() override;
    bool busy() const { return _busy; }
    Q_INVOKABLE void refresh(const QString& category, int mode);
    Q_INVOKABLE void browse(const QString& category, int preferredMode, bool preview = true);
    Q_INVOKABLE QVariantList page(int mode, const QString& day) const;
    Q_INVOKABLE void loadHistory(const QString& path, int column, bool removeMean, double turnRate = 0);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void purgeTrash(const QStringList& paths);
    static QVariantMap readHistory(const QString& path, int column, bool removeMean,
                                   const QPromise<QVariantMap>* job = nullptr, double turnRate = 0);

signals:
    void ready(const QVariantMap& result);
    void indexed(const QString& category, const QVariantMap& days, bool partial);
    void busyChanged();

private:
    friend class SurveyNamingTest;
    void _browse(const QString& root, const QString& category, int preferredMode, bool preview);
    void _refresh(const QString& root, const QString& category, int mode);
    void _trash(const QString& root, const QStringList& purge);
    void _watch(const QFuture<QVariantMap>& future);
    QFutureWatcher<QVariantMap> _watcher;
    QVariantMap _pages;
    bool _busy = false;
};
