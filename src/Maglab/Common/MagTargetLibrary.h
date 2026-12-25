#pragma once

#include <QtCore/QFutureWatcher>
#include <QtCore/QUrl>
#include <QtCore/QVariantMap>
#include <QtGui/QVector3D>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickPaintedItem>
#include <QtQuick3D/QQuick3DGeometry>

/// Desktop library. The web view only receives opaque IDs and locally converted triangle data.
class MagTargetLibrary : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList models READ models NOTIFY modelsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit MagTargetLibrary(QObject* parent = nullptr);

    QVariantList models() const { return _models; }

    bool busy() const { return _busy; }

    Q_INVOKABLE void importFile(const QUrl& url, const QString& name, const QString& category, double length, int bow,
                                int upAxis = 2);
    Q_INVOKABLE QString renameModel(const QString& id, const QString& name);
    Q_INVOKABLE QString removeModel(const QString& id);
    Q_INVOKABLE QString chunk(const QString& id, int offset) const;

signals:
    void modelsChanged();
    void busyChanged();
    void completed(const QString& id, const QString& error);

private:
    friend class MagTargetGeometry;
    QString _check(const QString& name, const QString& except = {}) const;
    int _index(const QString& id) const;
    QString _dir;
    QVariantList _models;
    QFutureWatcher<QVariantMap> _watcher;
    bool _busy = false;
};

/// Only the selected library mesh is expanded for the desktop inspector.
class MagTargetGeometry : public QQuick3DGeometry
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY statusChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY statusChanged)

public:
    explicit MagTargetGeometry(QQuick3DObject* parent = nullptr);
    Q_INVOKABLE void load(MagTargetLibrary* library, const QString& id);

    bool busy() const { return _loading; }

    bool ready() const { return !_loading && !vertexData().isEmpty(); }

signals:
    void statusChanged();

private:
    void _start();
    QFutureWatcher<QByteArray> _reader;
    QString _path;
    int _faces = 0;
    bool _loading = false;
    bool _pending = false;
};

/// Qt Quick's software scene graph has no View3D render pass.
class MagSoftwarePreview : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVector3D angles MEMBER _angles NOTIFY viewChanged)
    Q_PROPERTY(float zoom MEMBER _zoom NOTIFY viewChanged)

public:
    explicit MagSoftwarePreview(QQuickItem* parent = nullptr);
    Q_INVOKABLE void useMesh(MagTargetGeometry* geometry);
    void paint(QPainter* painter) override;

signals:
    void viewChanged();

private:
    QByteArray _vertices;
    QVector3D _angles;
    float _zoom = 1;
};
