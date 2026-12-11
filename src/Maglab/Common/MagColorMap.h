#pragma once

#include <QColor>

/// The shared MagLab magnetic-map palette. Keep this in sync with the
/// colors_mag configuration used by the external plotting reference.
namespace MagColorMap {
inline QColor color(double normalized)
{
    static const QColor stops[] = {QColor(QStringLiteral("#0D47A1")), QColor(QStringLiteral("#56B4E9")),
                                   QColor(QStringLiteral("#009E73")), QColor(QStringLiteral("#FFC107")),
                                   QColor(QStringLiteral("#D32F2F"))};
    const double t = qBound(0.0, normalized, 1.0) * 4.0;
    const int i = qMin(3, int(t));
    const double f = t - i;
    const QColor& a = stops[i];
    const QColor& b = stops[i + 1];
    return QColor::fromRgbF(a.redF() + (b.redF() - a.redF()) * f, a.greenF() + (b.greenF() - a.greenF()) * f,
                            a.blueF() + (b.blueF() - a.blueF()) * f, 1.0);
}

/// Quantize a normalized value into one of `bands` discrete contour bands.
/// The returned color is the center color of that band, so the raster and the
/// segmented color bar use exactly the same palette.
inline QColor bandColor(double normalized, int bands = 32)
{
    const int count = qMax(1, bands);
    const int band = qBound(0, int(qBound(0.0, normalized, 0.999999) * count), count - 1);
    return color((band + 0.5) / count);
}
}  // namespace MagColorMap
