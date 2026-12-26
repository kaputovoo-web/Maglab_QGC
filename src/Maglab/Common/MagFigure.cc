#include "MagFigure.h"

#include <QtConcurrent/QtConcurrentRun>
#include <QtCore/QSaveFile>
#include <QtCore/QTime>
#include <QtGui/QCursor>
#include <QtGui/QMouseEvent>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <algorithm>
#include <cmath>

#include "MagColorMap.h"

namespace {
const QColor blue("#335F87");
const QColor red("#B24D38");
const QColor grid("#DFE3E5");

QFont serif(int pixels)
{
    QFont font(QStringLiteral("Times New Roman"));
    font.setStyleHint(QFont::Serif);
    font.setPixelSize(pixels);
    return font;
}

int tickSize(QSizeF size)
{
    return qBound(13, qRound(std::min(size.width() / 39, size.height() / 15)), 24);
}

int mapTickSize(QSizeF size)
{
    return qBound(12, qRound(std::min(size.width() / 40, size.height() / 31)), 24);
}

double interval(double span, int count)
{
    const double step = span / std::max(1, count);
    const double unit = std::pow(10., std::floor(std::log10(step)));
    for (double v : {1., 2., 2.5, 5., 10.})
        if (v * unit >= step)
            return v * unit;
    return step;
}

QString number(double value, double step)
{
    const int decimals = qBound(0, int(std::ceil(-std::log10(step))) + 1, 9);
    QString label = QString::number(value, 'f', decimals);
    if (decimals) {
        while (label.endsWith('0'))
            label.chop(1);
        if (label.endsWith('.'))
            label.chop(1);
    }
    return label == "-0" ? QStringLiteral("0") : label;
}

QString clockLabel(QString stamp)
{
    stamp = stamp.section('.', 0, 0).section(' ', -1).section('T', -1).remove(':');
    if (stamp.isEmpty() || stamp.size() > 6)
        return {};
    const QString digits = stamp.rightJustified(6, '0');
    return QTime::fromString(digits, "hhmmss").isValid() ? digits : QString();
}

void text(QPainter& p, QPointF center, const QString& label, Qt::Alignment align = Qt::AlignHCenter)
{
    const QFontMetricsF fm(p.font());
    double x = center.x();
    if (align == Qt::AlignRight)
        x -= fm.horizontalAdvance(label);
    else if (align == Qt::AlignHCenter)
        x -= fm.horizontalAdvance(label) / 2;
    p.drawText(QPointF(x, center.y() + (fm.ascent() - fm.descent()) / 2), label);
}

void titles(QPainter& p, const QRectF& r, int fs, qreal left, const QString& x, const QString& y)
{
    p.save();
    p.setPen(Qt::black);
    p.setFont(serif(qRound(fs * 1.18)));
    text(p, {r.center().x(), r.bottom() + fs * 2.25}, x);
    p.translate(left, r.center().y());
    p.rotate(-90);
    text(p, {}, QFontMetricsF(p.font()).elidedText(y, Qt::ElideRight, r.height()));
    p.restore();
}

void drawCurve(QPainter& p, QSizeF size, const QVariantMap& plot, double rate, bool clock, bool turns, bool centered)
{
    const int fs = tickSize(size);
    const auto values = plot.value("values").toList();
    const auto corrected = plot.value("corrected").toList();
    const auto indices = plot.value("indices").toList();
    const auto times = plot.value("time").toList();
    const bool comparison = corrected.size() == values.size();
    if (indices.size() != values.size() || indices.last().toDouble() <= 0)
        return;
    const double duration = indices.last().toDouble() / rate;
    clock = clock && times.size() == values.size() && !clockLabel(times.first().toString()).isEmpty();
    const double b0 = centered ? plot.value("rawMean").toDouble() : 0;
    const double b1 = centered ? plot.value("correctedMean").toDouble() : 0;
    double lo = values.first().toDouble() - b0, hi = lo;
    for (qsizetype i = 0; i < values.size(); ++i) {
        const double a = values.at(i).toDouble() - b0;
        const double b = comparison ? corrected.at(i).toDouble() - b1 : a;
        lo = std::min({lo, a, b});
        hi = std::max({hi, a, b});
    }
    if (!std::isfinite(hi - lo))
        return;
    const double pad = hi > lo ? (hi - lo) * .07 : .5;
    lo -= pad;
    hi += pad;
    if (!(hi > lo))
        return;
    const double step = interval(hi - lo, qBound(3, int(size.height() / fs / 3.1), 7));
    const double first = std::ceil(lo / step) * step;
    p.setFont(serif(fs));
    const QFontMetricsF fm(p.font());
    double left = 0;
    for (int j = 0; j < 12 && first + j * step <= hi; ++j)
        left = std::max(left, fm.horizontalAdvance(number(first + j * step, step)));
    const QRectF r = QRectF({}, size).adjusted(left + fs * 2.2, fs * 1.78, -fs * (clock ? 1.8 : .84), -fs * 3.1);
    if (r.width() < 50 || r.height() < 30)
        return;
    const double xScale = r.width() / (duration * 1.07);
    const auto x = [&](double index) { return r.left() + r.width() * .035 + (index / rate) * xScale; };
    const auto y = [&](double value) { return r.bottom() - (value - lo) * r.height() / (hi - lo); };
    const double stroke = std::max(1.25, fs * .083);
    const double tick = fs * .39;
    if (turns) {
        const auto spans = plot.value("turns").toList();
        for (const auto& span : spans) {
            const auto ends = span.toPointF();
            p.fillRect(QRectF(x(ends.x()), r.top(), x(ends.y()) - x(ends.x()), r.height()), QColor(66, 159, 169, 39));
        }
    }
    for (int j = 0; j < 12 && first + j * step <= hi; ++j) {
        const double v = first + j * step;
        const double py = y(v);
        p.setPen(QPen(grid, .85));
        p.drawLine(QPointF(r.left(), py), QPointF(r.right(), py));
        p.setPen(QPen(Qt::black, stroke));
        p.drawLine(QPointF(r.left(), py), QPointF(r.left() + tick, py));
        text(p, {r.left() - fs * .32, py}, number(v, step), Qt::AlignRight);
    }
    const int nx = qBound(1, int(r.width() / (fs * (clock ? 4.6 : 3.5))), 9);
    const double dx = nx == 1 ? duration : interval(duration, nx);
    qsizetype nearest = 0;
    QString previous;
    double labelRight = -1;
    for (int j = 0; j <= nx; ++j) {
        const double t = clock ? duration * j / nx : dx * j;
        if (t > duration + 1e-9)
            break;
        QString label = number(t, dx);
        if (clock) {
            while (nearest + 1 < indices.size() &&
                   (indices.at(nearest).toDouble() + indices.at(nearest + 1).toDouble()) / 2 < t * rate)
                ++nearest;
            label = clockLabel(times.at(nearest).toString());
            if (label.isEmpty() || label == previous)
                continue;
            previous = label;
        }
        const double px = x(t * rate);
        const double half = fm.horizontalAdvance(label) / 2;
        if (px - half < labelRight || px + half > size.width())
            continue;
        labelRight = px + half + fs * .6;
        p.setPen(QPen(grid, .85));
        p.drawLine(QPointF(px, r.top()), QPointF(px, r.bottom()));
        p.setPen(QPen(Qt::black, stroke));
        p.drawLine(QPointF(px, r.bottom()), QPointF(px, r.bottom() - tick));
        text(p, {px, r.bottom() + fs * .8}, label);
    }
    const QString method = plot.value("method").toString();
    const auto headers = plot.value("headers").toStringList();
    const auto name = headers.value(plot.value("column").toInt());
    QString primary = QStringLiteral("Raw");
    if (!comparison) {
        if (name.startsWith("ITL", Qt::CaseInsensitive))
            primary = QStringLiteral("ITL_ACNN");
        else if (name.startsWith("AMC", Qt::CaseInsensitive))
            primary = QStringLiteral("AMC");
    }
    // Reserve a separate, centered row above the axes in both the preview and export.
    const double key = fs * 2.65;
    const double gap = fs * 1.55;
    const double firstWidth = key + fm.horizontalAdvance(primary);
    const double rowWidth = firstWidth + (comparison ? gap + key + fm.horizontalAdvance(method) : 0);
    const double legendY = fs * .75;
    const double start = std::clamp(r.center().x() - rowWidth / 2, 0., std::max(0., size.width() - rowWidth));
    for (int i = 0; i < (comparison ? 2 : 1); ++i) {
        const double px = start + (i ? firstWidth + gap : 0);
        p.setPen(QPen(i ? red : blue, stroke * 1.15));
        p.drawLine(QPointF(px, legendY), QPointF(px + fs * 2.2, legendY));
        p.setPen(Qt::black);
        text(p, {px + key, legendY}, i ? method : primary, Qt::AlignLeft);
    }
    p.save();
    p.setClipRect(r);
    auto series = [&](const QVariantList& data, double offset, QColor color) {
        QPolygonF points;
        points.reserve(data.size());
        for (qsizetype i = 0; i < data.size(); ++i)
            points.append({x(indices.at(i).toDouble()), y(data.at(i).toDouble() - offset)});
        p.setPen(QPen(color, stroke, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p.drawPolyline(points);
    };
    series(values, b0, blue);
    if (comparison)
        series(corrected, b1, red);
    p.restore();
    p.setPen(QPen(Qt::black, stroke));
    p.drawRect(r);
    QString channel = QStringLiteral("B (nT)");
    if (!comparison && !name.isEmpty() && !name.contains("nT", Qt::CaseInsensitive))
        channel = name;
    titles(p, r, fs, fs * .72, clock ? "Time (HHMMSS)" : "Time (s)", channel);
}

void drawMap(QPainter& p, const QRectF& r, int fs, const QVariantMap& plot, bool showTrajectory)
{
    if (r.width() < 32)
        return;
    const auto raster = plot.value("raster").value<QImage>();
    p.drawImage(r, raster);
    if (showTrajectory) {
        const auto track = plot.value("trajectory").value<QPainterPath>();
        if (!track.isEmpty()) {
            const QTransform toPlot(r.width(), 0, 0, r.height(), r.left(), r.top());
            const auto line = toPlot.map(track);
            p.save();
            p.setClipRect(r);
            const qreal width = std::max(1.1, fs * .085);
            p.strokePath(line, QPen(QColor(255, 255, 255, 195), width * 2.3, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.strokePath(line, QPen(QColor("#13374E"), width, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.restore();
        }
    }
    const double minLon = plot.value("minLon").toDouble(), maxLon = plot.value("maxLon").toDouble();
    const double minLat = plot.value("minLat").toDouble(), maxLat = plot.value("maxLat").toDouble();
    const double minB = plot.value("minValue").toDouble(), maxB = plot.value("maxValue").toDouble();
    const int bands = plot.value("bands").toInt();
    const QRectF bar(r.right() + fs * 1.12, r.top(), fs * .84, r.height());
    for (int i = 0; i < bands; ++i) {
        const double top = bar.top() + i * bar.height() / bands;
        p.fillRect(QRectF(bar.left(), top, bar.width(), bar.height() / bands + .7),
                   MagColorMap::bandColor(1 - (i + .5) / bands, bands));
    }
    const double stroke = std::max(1.25, fs * .08);
    p.setPen(QPen(Qt::black, stroke));
    p.drawRect(r);
    p.setFont(serif(fs));
    p.drawRect(bar);
    text(p, {bar.center().x() + fs * .45, bar.top() - fs * 1.08}, "B (nT)");
    const int nx = qBound(1, int(r.width() / (fs * 6.3)), 5);
    const int ny = qBound(1, int(r.height() / (fs * 2.65)), 5);
    const auto coordinate = [](double v, double span) {
        return QString::number(v, 'f', span < .0001 ? 7 : span < .001 ? 6 : span < .01 ? 5 : 4);
    };
    for (int i = 0; i <= nx; ++i) {
        const double t = double(i) / nx, px = r.left() + t * r.width();
        p.drawLine(QPointF(px, r.bottom()), QPointF(px, r.bottom() - fs * .42));
        text(p, {px, r.bottom() + fs * 1.06}, coordinate(std::lerp(minLon, maxLon, t), maxLon - minLon));
    }
    for (int i = 0; i <= ny; ++i) {
        const double t = double(i) / ny, py = r.bottom() - t * r.height();
        p.drawLine(QPointF(r.left(), py), QPointF(r.left() + fs * .42, py));
        text(p, {r.left() - fs * .34, py}, coordinate(std::lerp(minLat, maxLat, t), maxLat - minLat), Qt::AlignRight);
        p.drawLine(QPointF(bar.right() - fs * .28, py), QPointF(bar.right(), py));
        text(p, {bar.right() + fs * .32, py}, number(std::lerp(minB, maxB, t), std::max(1e-9, (maxB - minB) / ny)),
             Qt::AlignLeft);
    }
    titles(p, r, fs, r.left() - fs * 6.12, "Longitude (°)", "Latitude (°)");
}
}  // namespace

MagFigure::MagFigure(QQuickItem* parent) : QQuickPaintedItem(parent)
{
    connect(this, &MagFigure::plotChanged, this, [this] {
        setAcceptedMouseButtons(isMap() ? Qt::LeftButton : Qt::NoButton);
#if QT_CONFIG(cursor)
        setCursor(QCursor(isMap() ? Qt::CrossCursor : Qt::ArrowCursor));
#endif
        update();
    });
    connect(this, &MagFigure::styleChanged, this, [this] { update(); });
    connect(&_writer, &QFutureWatcher<QString>::finished, this, [this] {
        emit savingChanged();
        emit saved(_writer.result());
    });
}

bool MagFigure::ready() const
{
    return isMap() ? !_plot.value("raster").value<QImage>().isNull() : _plot.value("values").toList().size() > 1;
}

QRectF MagFigure::mapRect(QSizeF size) const
{
    // Keep the same square sampling grid as the map producer, including its north-up orientation.
    const int fs = mapTickSize(size);
    const qreal side = std::max(0., std::min(size.width() - 14.7 * fs, size.height() - 5.1 * fs));
    return {(size.width() - side) / 2 - .37 * fs, (size.height() - side) / 2 - .64 * fs, side, side};
}

void MagFigure::mousePressEvent(QMouseEvent* event)
{
    const auto rect = mapRect(size());
    if (!isMap() || !rect.contains(event->position())) {
        event->ignore();
        return;
    }
    const auto point = event->position() - rect.topLeft();
    emit mapClicked(point.x() / rect.width(), point.y() / rect.height());
}

void MagFigure::draw(QPainter& p, QSizeF size) const
{
    p.fillRect(QRectF({}, size), Qt::white);
    if (!ready())
        return;
    p.setRenderHint(QPainter::Antialiasing);
    if (isMap())
        drawMap(p, mapRect(size), mapTickSize(size), _plot, _showTrajectory);
    else
        drawCurve(p, size, _plot, qMax(1., _plot.value("rate", _sampleRate).toDouble()), _clockLabels, _showTurns,
                  _centered);
}

void MagFigure::paint(QPainter* painter)
{
    draw(*painter, size());
}

void MagFigure::savePng(const QUrl& url)
{
    if (saving())
        return;
    auto path = url.toLocalFile();
    if (!ready() || path.isEmpty()) {
        emit saved(tr("请选择本地保存位置"));
        return;
    }
    if (!path.endsWith(".png", Qt::CaseInsensitive))
        path += QStringLiteral(".png");
    const QSize canvas = isMap() ? QSize(960, 740) : QSize(1024, 435);
    QImage image(canvas * 3, QImage::Format_RGB32);
    if (image.isNull()) {
        emit saved(tr("图像创建失败"));
        return;
    }
    image.setDotsPerMeterX(11811);
    image.setDotsPerMeterY(11811);
    QPainter painter(&image);
    painter.scale(3, 3);
    draw(painter, canvas);
    painter.end();
    _writer.setFuture(QtConcurrent::run([path, image] {
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || !image.save(&file, "PNG") || !file.commit())
            return MagFigure::tr("保存失败") + QStringLiteral(" · ") + file.errorString();
        return QString();
    }));
    emit savingChanged();
}
