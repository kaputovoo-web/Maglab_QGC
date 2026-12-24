/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "MagneticMapController.h"

#include "Common/MagColorMap.h"

#include "Common/MagLabPaths.h"
#include "Survey/MagSurveySettings.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QRegularExpression>
#include <QTextStream>
#include <QtConcurrent/QtConcurrentRun>
#include <QtMath>

#include <QVector>
#include <algorithm>
#include <cmath>

namespace {

constexpr double kEarthRadiusMeters = 6378137.0;
constexpr double kGeometryEpsilon = 1e-9;
constexpr double kMercatorLatitudeLimit = 85.05112878;

double mercatorNorthing(double latitude)
{
    return kEarthRadiusMeters * std::log(std::tan(qDegreesToRadians(45.0 + latitude / 2.0)));
}

struct Sample {
    double x = 0.0;
    double y = 0.0;
    double value = 0.0;
    double latitude = 0.0;
    double longitude = 0.0;
};

struct Edge { int a = -1; int b = -1; };
struct Triangle { int a = -1; int b = -1; int c = -1; };

bool sameEdge(const Edge& lhs, const Edge& rhs)
{
    return (lhs.a == rhs.a && lhs.b == rhs.b) ||
           (lhs.a == rhs.b && lhs.b == rhs.a);
}

double median(QVector<double> values)
{
    if (values.isEmpty()) {
        return 0.0;
    }
    std::sort(values.begin(), values.end());
    const int middle = values.size() / 2;
    return values.size() % 2 ? values[middle]
                             : (values[middle - 1] + values[middle]) * 0.5;
}

void hampelFilter(QVector<Sample>& samples)
{
    if (samples.size() < 5) {
        return;
    }

    QVector<double> filtered;
    filtered.reserve(samples.size());
    for (int i = 0; i < samples.size(); ++i) {
        QVector<double> window;
        for (int j = qMax(0, i - 3); j <= qMin(static_cast<int>(samples.size()) - 1, i + 3); ++j) {
            window.append(samples[j].value);
        }
        const double localMedian = median(window);
        QVector<double> deviations;
        deviations.reserve(window.size());
        for (double value : window) {
            deviations.append(qAbs(value - localMedian));
        }
        const double mad = median(deviations);
        const double threshold = qMax(100.0, 3.0 * 1.4826 * mad);
        filtered.append(qAbs(samples[i].value - localMedian) > threshold
                        ? localMedian : samples[i].value);
    }
    for (int i = 0; i < samples.size(); ++i) {
        samples[i].value = filtered[i];
    }
}

bool circumcircleContains(const QVector<Sample>& points, const Triangle& triangle, const Sample& point)
{
    const Sample& a = points[triangle.a];
    const Sample& b = points[triangle.b];
    const Sample& c = points[triangle.c];
    const double d = 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y));
    if (qAbs(d) < kGeometryEpsilon) {
        return false;
    }

    const double aa = a.x * a.x + a.y * a.y;
    const double bb = b.x * b.x + b.y * b.y;
    const double cc = c.x * c.x + c.y * c.y;
    const double ux = (aa * (b.y - c.y) + bb * (c.y - a.y) + cc * (a.y - b.y)) / d;
    const double uy = (aa * (c.x - b.x) + bb * (a.x - c.x) + cc * (b.x - a.x)) / d;
    const double radiusSquared = (ux - a.x) * (ux - a.x) + (uy - a.y) * (uy - a.y);
    const double distanceSquared = (ux - point.x) * (ux - point.x) + (uy - point.y) * (uy - point.y);
    return distanceSquared <= radiusSquared + qMax(1.0, radiusSquared) * 1e-10;
}

QVector<Triangle> delaunayTriangulation(const QVector<Sample>& input)
{
    QVector<Sample> points = input;
    double minX = input.first().x;
    double maxX = minX;
    double minY = input.first().y;
    double maxY = minY;
    for (const Sample& sample : input) {
        minX = qMin(minX, sample.x);
        maxX = qMax(maxX, sample.x);
        minY = qMin(minY, sample.y);
        maxY = qMax(maxY, sample.y);
    }

    const double span = qMax(maxX - minX, maxY - minY);
    const double centerX = (minX + maxX) * 0.5;
    const double centerY = (minY + maxY) * 0.5;
    const double scale = qMax(1.0, span) * 32.0;
    const int superA = points.size();
    points.append({centerX - 2.0 * scale, centerY - scale, 0.0, 0.0, 0.0});
    const int superB = points.size();
    points.append({centerX, centerY + 2.0 * scale, 0.0, 0.0, 0.0});
    const int superC = points.size();
    points.append({centerX + 2.0 * scale, centerY - scale, 0.0, 0.0, 0.0});

    QVector<Triangle> triangles;
    triangles.append({superA, superB, superC});

    for (int pointIndex = 0; pointIndex < input.size(); ++pointIndex) {
        QVector<Edge> polygon;
        QVector<Triangle> retained;
        for (const Triangle& triangle : triangles) {
            if (circumcircleContains(points, triangle, points[pointIndex])) {
                polygon.append({triangle.a, triangle.b});
                polygon.append({triangle.b, triangle.c});
                polygon.append({triangle.c, triangle.a});
            } else {
                retained.append(triangle);
            }
        }

        QVector<Edge> boundary;
        for (int i = 0; i < polygon.size(); ++i) {
            bool shared = false;
            for (int j = 0; j < polygon.size(); ++j) {
                if (i != j && sameEdge(polygon[i], polygon[j])) {
                    shared = true;
                    break;
                }
            }
            if (!shared) {
                boundary.append(polygon[i]);
            }
        }

        triangles = retained;
        for (const Edge& edge : boundary) {
            triangles.append({edge.a, edge.b, pointIndex});
        }
    }

    QVector<Triangle> result;
    for (const Triangle& triangle : triangles) {
        if (triangle.a < input.size() && triangle.b < input.size() && triangle.c < input.size()) {
            result.append(triangle);
        }
    }
    return result;
}

bool interpolate(const QVector<Sample>& samples, const Triangle& triangle,
                 double x, double y, double& value)
{
    const Sample& a = samples[triangle.a];
    const Sample& b = samples[triangle.b];
    const Sample& c = samples[triangle.c];
    const double denominator = (b.y - c.y) * (a.x - c.x) +
                               (c.x - b.x) * (a.y - c.y);
    if (qAbs(denominator) < kGeometryEpsilon) {
        return false;
    }
    const double wA = ((b.y - c.y) * (x - c.x) + (c.x - b.x) * (y - c.y)) / denominator;
    const double wB = ((c.y - a.y) * (x - c.x) + (a.x - c.x) * (y - c.y)) / denominator;
    const double wC = 1.0 - wA - wB;
    if (wA < -1e-7 || wB < -1e-7 || wC < -1e-7) {
        return false;
    }
    value = wA * a.value + wB * b.value + wC * c.value;
    return true;
}

QRgb jetColor(double normalized)
{
    const int bands = MagSurveySettings::instance()->magMapLevels();
    const QColor c = MagColorMap::bandColor(normalized, bands);
    return qRgba(c.red(), c.green(), c.blue(), 230);
}

} // namespace

MagneticMapController::MagneticMapController(QObject* parent)
    : QObject(parent)
{
    connect(MagLabPaths::instance(), &MagLabPaths::surveyPathChanged, this,
            [this](const QString& oldPath, const QString& newPath) {
        if (_sourceFile == oldPath) {
            _sourceFile = newPath;
            emit mapChanged();
        }
    });
    QDir().mkpath(defaultFolder());
    _watcher = new QFutureWatcher<MagneticMapResult>(this);
    connect(_watcher, &QFutureWatcher<MagneticMapResult>::finished,
            this, &MagneticMapController::_onLoadFinished);
}

QString MagneticMapController::defaultFolder() const
{
    // Survey CSV data is written by MagSurveyController into
    // Documents/MagLab/survey; default the file picker there.
    return MagLabPaths::instance()->surveyDirForMode(MagSurveySettings::instance()->mode());
}

void MagneticMapController::_setError(const QString& error)
{
    if (_errorString == error) {
        return;
    }
    _errorString = error;
    emit errorStringChanged();
}

void MagneticMapController::_setBusy(bool busy)
{
    if (_busy == busy) {
        return;
    }
    _busy = busy;
    emit busyChanged();
}

void MagneticMapController::setDataMode(const QString& mode)
{
    const QString normalized = (mode == QStringLiteral("pump1") ||
                                mode == QStringLiteral("pump2") ||
                                mode == QStringLiteral("amc") ||
                                mode == QStringLiteral("compensated") ||
                                mode == QStringLiteral("itlacnn"))
            ? mode : QStringLiteral("difference");
    if (_dataMode == normalized) return;
    _dataMode = normalized;
    emit dataModeChanged();
    if (!_sourceFile.isEmpty() && !_busy) {
        loadFile(_sourceFile, 256);
    }
}

void MagneticMapController::setRemoveMean(bool remove)
{
    if (_removeMean == remove) return;
    _removeMean = remove;
    emit removeMeanChanged();
    if (!_sourceFile.isEmpty() && !_busy) {
        loadFile(_sourceFile, 256);
    }
}

void MagneticMapController::clear()
{
    if (_cancel) {
        _cancel->store(true);
    }
    _imageUrl = QUrl();
    _raster.reset();
    _northWest = QGeoCoordinate();
    _southEast = QGeoCoordinate();
    _sourceFile.clear();
    _sampleCount = 0;
    _minimumValue = 0.0;
    _maximumValue = 0.0;
    _setError(QString());
    emit mapChanged();
}

MagneticMapResult buildMagneticMap(const QString& filePath, int resolution,
                                   const QString& dataMode, bool removeMean,
                                   const std::shared_ptr<std::atomic_bool>& cancel)
{
    MagneticMapResult result;
    const QString localPath = filePath.startsWith(QStringLiteral("file:"))
            ? QUrl(filePath).toLocalFile() : filePath;
    result.sourcePath = localPath;
    QFile file(localPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        result.error = QStringLiteral("Unable to open %1").arg(QFileInfo(localPath).fileName());
        return result;
    }

    QVector<Sample> samples;
    constexpr int kMaxImportSamples = 60000;
    QTextStream stream(&file);
    const QRegularExpression whitespaceSeparator(QStringLiteral("\\s+"));
    const QString headerLine = stream.readLine().trimmed();
    const QStringList headers = headerLine.split(QLatin1Char(','));
    auto findColumn = [&headers](const QStringList& needles) {
        for (int i = 0; i < headers.size(); ++i) {
            const QString h = headers.at(i).trimmed().toLower();
            for (const QString& needle : needles) {
                if (h.contains(needle.toLower())) return i;
            }
        }
        return -1;
    };
    const int pump1Column = findColumn({QStringLiteral("光泵1"), QStringLiteral("pump1"),
                                        QStringLiteral("scalar1"), QStringLiteral("s1")});
    const int pump2Column = findColumn({QStringLiteral("光泵2"), QStringLiteral("pump2"),
                                        QStringLiteral("scalar2"), QStringLiteral("s2")});
    const int amcColumn = findColumn({QStringLiteral("AMC"), QStringLiteral("补偿后"),
                                      QStringLiteral("compensated"), QStringLiteral("corrected")});
    const int itlacnnColumn = findColumn({QStringLiteral("ITLACNN"), QStringLiteral("ITL-ACNN"),
                                          QStringLiteral("ITL_ACNN")});
    const bool vectorFormat = headerLine.contains(QStringLiteral("磁通门1_X")) ||
                              headerLine.contains(QStringLiteral("fg1x"), Qt::CaseInsensitive) ||
                              headerLine.contains(QStringLiteral("vector"), Qt::CaseInsensitive);
    while (!stream.atEnd()) {
        if (cancel && cancel->load()) {
            result.cancelled = true;
            return result;
        }
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        // Preserve empty delimited columns: dropping one shifts sensor/coordinate indices.
        // Whitespace-only TXT files use a separate splitting rule.
        const QChar delimiter = line.contains(QLatin1Char(',')) ? QLatin1Char(',')
                              : line.contains(QLatin1Char(';')) ? QLatin1Char(';')
                              : QLatin1Char('\t');
        const QStringList fields = line.contains(delimiter)
                ? line.split(delimiter, Qt::KeepEmptyParts)
                : line.split(whitespaceSeparator, Qt::SkipEmptyParts);

        bool lonOk = false;
        bool latOk = false;
        bool valueOk = false;
        double longitude = 0.0;
        double latitude = 0.0;
        double value = 0.0;

        if (vectorFormat && fields.size() >= 12) {
            longitude = fields[1].toDouble(&lonOk);
            latitude = fields[2].toDouble(&latOk);
            bool ok = true;
            double fg1[3];
            double fg2[3];
            for (int i = 0; i < 3; ++i) {
                fg1[i] = fields[6 + i].toDouble(&ok);
                fg2[i] = fields[9 + i].toDouble(&ok);
                if (!ok || !qIsFinite(fg1[i]) || !qIsFinite(fg2[i])) {
                    valueOk = false;
                    break;
                }
                valueOk = true;
            }
            if (valueOk) {
                const double first = std::sqrt(fg1[0] * fg1[0] + fg1[1] * fg1[1] + fg1[2] * fg1[2]);
                const double second = std::sqrt(fg2[0] * fg2[0] + fg2[1] * fg2[1] + fg2[2] * fg2[2]);
                const int compensatedColumn = dataMode == QStringLiteral("itlacnn")
                        ? itlacnnColumn : (amcColumn >= 0 ? amcColumn : itlacnnColumn);
                const bool compensatedMode = dataMode == QStringLiteral("amc") ||
                        dataMode == QStringLiteral("compensated") ||
                        dataMode == QStringLiteral("itlacnn");
                if (compensatedMode) {
                    if (compensatedColumn >= 0 && fields.size() > compensatedColumn) {
                        value = fields[compensatedColumn].toDouble(&valueOk);
                        valueOk = valueOk && std::isfinite(value);
                    } else {
                        valueOk = false;
                    }
                } else {
                    value = dataMode == QStringLiteral("pump1") ? first :
                            dataMode == QStringLiteral("pump2") ? second : first - second;
                }
            }
        } else if (fields.size() >= 3) {
            longitude = fields[1].toDouble(&lonOk);
            latitude = fields[2].toDouble(&latOk);
            double first = qQNaN();
            double second = qQNaN();
            double amc = qQNaN();
            bool ok = false;
            if (!vectorFormat && fields.size() >= 8) {
                if (pump1Column >= 0 && fields.size() > pump1Column)
                    first = fields[pump1Column].toDouble(&ok);
                if (pump2Column >= 0 && fields.size() > pump2Column)
                    second = fields[pump2Column].toDouble(&ok);
                const int compensatedColumn = dataMode == QStringLiteral("itlacnn")
                        ? itlacnnColumn : (amcColumn >= 0 ? amcColumn : itlacnnColumn);
                if (compensatedColumn >= 0 && fields.size() > compensatedColumn)
                    amc = fields[compensatedColumn].toDouble(&ok);
            }
            if (dataMode == QStringLiteral("amc") || dataMode == QStringLiteral("compensated") ||
                dataMode == QStringLiteral("itlacnn")) {
                value = amc;
                valueOk = std::isfinite(amc);
            } else if (dataMode == QStringLiteral("pump1")) {
                value = first;
                valueOk = std::isfinite(first);
            } else if (dataMode == QStringLiteral("pump2")) {
                value = second;
                valueOk = std::isfinite(second);
            } else if (fields.size() >= 8) {
                value = first - second;
                valueOk = std::isfinite(value);
            } else if (fields.size() >= 7) {
                const double olderFirst = fields[5].toDouble(&ok);
                const double olderSecond = fields[6].toDouble(&ok);
                value = olderFirst - olderSecond;
                valueOk = std::isfinite(value);
            } else {
                value = fields[2].toDouble(&valueOk);
            }
        }
        if (!lonOk || !latOk || !valueOk || !qIsFinite(value)
                || !qIsFinite(latitude) || !qIsFinite(longitude)
                || qAbs(latitude) > kMercatorLatitudeLimit || qAbs(longitude) > 180.0) {
            continue;
        }
        if (samples.size() >= kMaxImportSamples) {
            result.error = QStringLiteral("Too many magnetic samples (limit %1); split the survey before import.")
                    .arg(kMaxImportSamples);
            return result;
        }
        samples.append({0.0, 0.0, value, latitude, longitude});
    }

    if (samples.size() < 3) {
        result.error = QStringLiteral("At least three valid magnetic samples are required.");
        return result;
    }

    if (removeMean) {
        double meanValue = 0.0;
        for (const Sample& sample : samples) meanValue += sample.value;
        meanValue /= samples.size();
        for (Sample& sample : samples) sample.value -= meanValue;
    }

    hampelFilter(samples);

    double minLatitude = samples.first().latitude;
    double maxLatitude = minLatitude;
    double minLongitude = samples.first().longitude;
    double maxLongitude = minLongitude;
    double minValue = samples.first().value;
    double maxValue = minValue;
    double meanLatitude = 0.0;
    double meanLongitude = 0.0;
    for (const Sample& sample : samples) {
        minLatitude = qMin(minLatitude, sample.latitude);
        maxLatitude = qMax(maxLatitude, sample.latitude);
        minLongitude = qMin(minLongitude, sample.longitude);
        maxLongitude = qMax(maxLongitude, sample.longitude);
        minValue = qMin(minValue, sample.value);
        maxValue = qMax(maxValue, sample.value);
        meanLatitude += sample.latitude;
        meanLongitude += sample.longitude;
    }
    meanLatitude /= samples.size();
    meanLongitude /= samples.size();

    if (qFuzzyCompare(minLatitude, maxLatitude) || qFuzzyCompare(minLongitude, maxLongitude)) {
        result.error = QStringLiteral("Magnetic samples must cover a two-dimensional geographic area.");
        return result;
    }

    if (maxLongitude - minLongitude >= 180.0) {
        result.error = QStringLiteral("Magnetic maps crossing the antimeridian are not supported.");
        return result;
    }

    // Raster rows must use the same Web Mercator projection as MapQuickItem.
    // Subtract a local origin to retain precision in the triangulation.
    const double referenceNorthing = mercatorNorthing(meanLatitude);
    for (Sample& sample : samples) {
        sample.x = kEarthRadiusMeters * qDegreesToRadians(sample.longitude - meanLongitude);
        sample.y = mercatorNorthing(sample.latitude) - referenceNorthing;
    }

    const QVector<Triangle> triangles = delaunayTriangulation(samples);
    if (triangles.isEmpty()) {
        result.error = QStringLiteral("The sample geometry cannot be triangulated.");
        return result;
    }

    double minX = samples.first().x;
    double maxX = minX;
    double minY = samples.first().y;
    double maxY = minY;
    for (const Sample& sample : samples) {
        minX = qMin(minX, sample.x);
        maxX = qMax(maxX, sample.x);
        minY = qMin(minY, sample.y);
        maxY = qMax(maxY, sample.y);
    }

    resolution = qBound(96, resolution, 768);
    QImage image(resolution, resolution, QImage::Format_ARGB32);
    image.fill(Qt::transparent);
    const double valueSpan = maxValue - minValue;
    for (int row = 0; row < resolution; ++row) {
        if ((row & 7) == 0 && cancel && cancel->load()) {
            result.cancelled = true;
            return result;
        }
        const double y = maxY - (maxY - minY) * row / qMax(1, resolution - 1);
        QRgb* scanLine = reinterpret_cast<QRgb*>(image.scanLine(row));
        for (int column = 0; column < resolution; ++column) {
            const double x = minX + (maxX - minX) * column / qMax(1, resolution - 1);
            double interpolated = 0.0;
            bool found = false;
            for (const Triangle& triangle : triangles) {
                if (interpolate(samples, triangle, x, y, interpolated)) {
                    found = true;
                    break;
                }
            }
            if (found) {
                const double normalized = qAbs(valueSpan) < kGeometryEpsilon
                        ? 0.5 : (interpolated - minValue) / valueSpan;
                scanLine[column] = jetColor(normalized);
            }
        }
    }

    result.ok = true;
    result.image = image;
    result.north = maxLatitude;
    result.south = minLatitude;
    result.west = minLongitude;
    result.east = maxLongitude;
    result.sampleCount = samples.size();
    result.minimumValue = minValue;
    result.maximumValue = maxValue;
    return result;
}

bool MagneticMapController::loadFile(const QString& filePath, int resolution)
{
    if (_busy) {
        return false;
    }
    _setBusy(true);
    _setError(QString());
    _cancel = std::make_shared<std::atomic_bool>(false);
    const auto cancel = _cancel;
    const QString localPath = filePath.startsWith(QStringLiteral("file:"))
            ? QUrl(filePath).toLocalFile() : filePath;
    MagLabPaths::instance()->setSurveyFilesInUse(this, {localPath});
    const QString selectedMode = _dataMode;
    const bool removeMean = _removeMean;
    if (_watcher) {
        _watcher->setFuture(QtConcurrent::run([localPath, resolution, selectedMode, removeMean, cancel] {
            return buildMagneticMap(localPath, resolution, selectedMode, removeMean, cancel);
        }));
    }
    return true;
}

void MagneticMapController::_onLoadFinished()
{
    if (!_watcher) {
        return;
    }
    MagLabPaths::instance()->setSurveyFilesInUse(this, {});
    const MagneticMapResult result = _watcher->result();
    if (_cancel && _cancel->load()) {
        _setBusy(false);
        return;
    }
    // Missing compensation columns or a storage error must leave the
    // selector consistent with the last successfully displayed image.
    const auto fail = [this](const QString& message) {
        if (_raster && _dataMode != _renderedMode) {
            _dataMode = _renderedMode;
            emit dataModeChanged();
        }
        if (_raster && _removeMean != _renderedRemoveMean) {
            _removeMean = _renderedRemoveMean;
            emit removeMeanChanged();
        }
        _setError(message);
        _setBusy(false);
    };
    if (!result.ok) {
        fail(result.error.isEmpty() ? tr("Unable to generate the magnetic map.") : result.error);
        return;
    }

    // A URL query cannot protect an older layer if a later worker overwrites
    // the same PNG. Own one temporary file per completed raster instead.
    auto raster = std::make_unique<QTemporaryFile>(QDir::temp().filePath(QStringLiteral("maglab-fly-XXXXXX.png")));
    if (!raster->open() || !result.image.save(raster.get(), "PNG") || !raster->flush()) {
        fail(tr("Unable to save the generated magnetic map."));
        return;
    }
    raster->close();
    _imageUrl = QUrl::fromLocalFile(raster->fileName());
    _raster = std::move(raster);
    _renderedMode = _dataMode;
    _renderedRemoveMean = _removeMean;
    _sourceFile = result.sourcePath;
    _northWest = QGeoCoordinate(result.north, result.west);
    _southEast = QGeoCoordinate(result.south, result.east);
    _sampleCount = result.sampleCount;
    _minimumValue = result.minimumValue;
    _maximumValue = result.maximumValue;
    _setBusy(false);
    emit mapChanged();
}
