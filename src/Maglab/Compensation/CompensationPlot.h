#pragma once

#include <QtCore/QPointF>
#include <QtCore/QVariantMap>
#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>
#include <vector>

namespace CompensationPlot {

// Compare the two local ground-track bearings, not the slope against a map axis.
// Intervals use the original sample indices, even when the logged time repeats.
inline QVariantList turns(const std::vector<double>& lon, const std::vector<double>& lat, double rate)
{
    QVariantList result;
    const int count = int(lon.size());
    if (lon.size() != lat.size() || !(rate >= 1 && rate <= 200))
        return result;
    const int leg = qRound(2 * rate);
    const int persistence = qMax(1, qRound(0.35 * rate));
    const int gap = qRound(0.6 * rate);
    constexpr double radians = std::numbers::pi / 180;
    constexpr double metres = 6378137.0 * radians;
    constexpr double threshold = 18 * radians;
    int start = -1, last = -1;
    bool continuous = false;
    auto finish = [&](bool valid) {
        // Only merge short gaps between confirmed turns, never isolated heading spikes.
        if (start >= 0 && last - start + 1 >= persistence) {
            if (continuous && start - result.last().toPointF().y() <= gap)
                result.last() = QPointF(result.last().toPointF().x(), last + 1);
            else
                result.append(QPointF(start, last + 1));
            continuous = true;
        }
        if (!valid)
            continuous = false;
        start = last = -1;
    };
    int validFrom = 0;
    for (int end = 0; end < count; ++end) {
        if (!(std::abs(lon[end]) <= 180 && std::abs(lat[end]) <= 90) || (lon[end] == 0 && lat[end] == 0)) {
            finish(false);
            validFrom = end + 1;
            continue;
        }
        if (end - validFrom < 2 * leg)
            continue;
        const int i = end - leg;
        const double east = metres * std::cos(lat[i] * radians);
        const auto delta = [&](int a, int b) {
            return QPointF(std::remainder(lon[b] - lon[a], 360.) * east, (lat[b] - lat[a]) * metres);
        };
        const auto a = delta(i - leg, i);
        const auto b = delta(i, end);
        const auto moving = [](const QPointF& d) {
            const double d2 = QPointF::dotProduct(d, d);
            return d2 >= 2.0 * 2.0 && d2 <= 120.0 * 120.0;
        };
        if (!moving(a) || !moving(b)) {
            finish(false);
            continue;
        }
        const double angle = std::atan2(std::abs(a.x() * b.y() - a.y() * b.x()), QPointF::dotProduct(a, b));
        if (angle >= threshold) {
            if (start < 0)
                start = i;
            last = i;
        } else if (start >= 0) {
            finish(true);
        }
    }
    finish(true);
    return result;
}

// Preserve narrow peaks on BOTH curves. Use a common, sorted set of x positions.
inline QVariantMap make(const std::vector<double>& raw, const std::vector<double>& corrected,
                        const std::vector<QString>& rows, const std::vector<double>& lon,
                        const std::vector<double>& lat, double rate, const QString& method, double rawMean,
                        double correctedMean)
{
    if (raw.size() < 2 || raw.size() != corrected.size() || rows.size() != raw.size())
        return {};
    QVariantList values, output, time, indices;
    auto append = [&](int i) {
        indices.append(i);
        values.append(raw[i]);
        output.append(corrected[i]);
        time.append(rows[i].section(QLatin1Char(','), 0, 0).trimmed());
    };
    const int last = int(raw.size()) - 1;
    const int stride = last < 4096 ? 1 : (last - 1 + 1023) / 1024;
    append(0);
    for (int i = 1; i < last; i += stride) {
        if (stride == 1) {
            append(i);
            continue;
        }
        const int end = std::min(i + stride, last);
        const auto [a, b] = std::minmax_element(raw.begin() + i, raw.begin() + end);
        const auto [c, d] = std::minmax_element(corrected.begin() + i, corrected.begin() + end);
        std::array points{a - raw.begin(), b - raw.begin(), c - corrected.begin(), d - corrected.begin()};
        std::sort(points.begin(), points.end());
        const auto uniqueEnd = std::unique(points.begin(), points.end());
        for (auto it = points.begin(); it != uniqueEnd; ++it)
            append(int(*it));
    }
    append(last);
    return {{"values", values}, {"corrected", output}, {"indices", indices},
            {"time", time},     {"rate", rate},        {"turns", turns(lon, lat, rate)},
            {"method", method}, {"rawMean", rawMean},  {"correctedMean", correctedMean}};
}
}  // namespace CompensationPlot
