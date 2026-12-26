#pragma once

#include <QtCore/QFutureWatcher>
#include <QtCore/QUrl>
#include <QtQuick/QQuickPaintedItem>

/// The workbench preview and PNG share the same layout and data, without the QML controls.
class MagFigure : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVariantMap plot MEMBER _plot NOTIFY plotChanged)
    Q_PROPERTY(double sampleRate MEMBER _sampleRate NOTIFY styleChanged)
    Q_PROPERTY(bool clockLabels MEMBER _clockLabels NOTIFY styleChanged)
    Q_PROPERTY(bool showTurns MEMBER _showTurns NOTIFY styleChanged)
    Q_PROPERTY(bool showTrajectory MEMBER _showTrajectory NOTIFY styleChanged)
    Q_PROPERTY(bool centered MEMBER _centered NOTIFY styleChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY plotChanged)
    Q_PROPERTY(bool saving READ saving NOTIFY savingChanged)

public:
    explicit MagFigure(QQuickItem* parent = nullptr);
    void paint(QPainter* painter) override;
    bool ready() const;

    bool saving() const { return _writer.isRunning(); }

    Q_INVOKABLE QRectF plotArea(qreal w, qreal h) const { return mapRect({w, h}); }
    Q_INVOKABLE void savePng(const QUrl& url);

signals:
    void plotChanged();
    void styleChanged();
    void savingChanged();
    void saved(const QString& error);
    void mapClicked(double x, double y);

protected:
    void mousePressEvent(QMouseEvent* event) override;

private:
    bool isMap() const { return _plot.contains(QStringLiteral("raster")); }

    QRectF mapRect(QSizeF size) const;
    void draw(QPainter& painter, QSizeF size) const;
    QVariantMap _plot;
    double _sampleRate = 20.0;
    bool _clockLabels = false;
    bool _showTrajectory = false;
    bool _showTurns = true;
    bool _centered = true;
    QFutureWatcher<QString> _writer;
};
