#include "YoloDetectionController.h"
#ifdef MAGLAB_MODULES_ENABLED
#include "Common/MagLabPaths.h"
#endif

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QColor>
#include <QRegularExpression>
#include <QFutureWatcher>
#include <QImage>
#include <QPainter>
#include <QStandardPaths>
#include <QTextStream>
#include <QtConcurrent/QtConcurrent>
#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>
#include <vector>

#ifdef MAGLAB_HAS_LIBTORCH
#ifdef slots
#undef slots
#endif
#include <torch/script.h>
#endif

struct YoloDetectionResult
{
    bool ok = false;
    QString error;
    QVariantList detections;
};

namespace {

#ifdef MAGLAB_HAS_LIBTORCH

struct Detection
{
    double x1 = 0.0, y1 = 0.0, x2 = 0.0, y2 = 0.0;
    double confidence = 0.0;
    int classId = 0;
};

double iou(const Detection& a, const Detection& b)
{
    const double x1 = std::max(a.x1, b.x1);
    const double y1 = std::max(a.y1, b.y1);
    const double x2 = std::min(a.x2, b.x2);
    const double y2 = std::min(a.y2, b.y2);
    const double intersection = std::max(0.0, x2 - x1) * std::max(0.0, y2 - y1);
    const double areaA = std::max(0.0, a.x2 - a.x1) * std::max(0.0, a.y2 - a.y1);
    const double areaB = std::max(0.0, b.x2 - b.x1) * std::max(0.0, b.y2 - b.y1);
    const double denominator = areaA + areaB - intersection;
    return denominator > 1e-12 ? intersection / denominator : 0.0;
}

std::vector<Detection> nonMaximumSuppression(std::vector<Detection> detections, double threshold)
{
    std::stable_sort(detections.begin(), detections.end(), [](const Detection& a, const Detection& b) {
        return a.confidence > b.confidence;
    });
    std::vector<Detection> kept;
    for (const Detection& candidate : detections) {
        bool keep = true;
        for (const Detection& selected : kept) {
            if (candidate.classId == selected.classId && iou(candidate, selected) > threshold) {
                keep = false;
                break;
            }
        }
        if (keep) {
            kept.push_back(candidate);
            if (kept.size() >= 100)
                break;
        }
    }
    return kept;
}

QString resolvedTorchScriptModel(const QString& modelPath)
{
    if (modelPath.endsWith(QStringLiteral(".torchscript"), Qt::CaseInsensitive))
        return modelPath;
    if (modelPath.endsWith(QStringLiteral(".pt"), Qt::CaseInsensitive)) {
        const QFileInfo info(modelPath);
        return info.dir().filePath(info.completeBaseName() + QStringLiteral(".torchscript"));
    }
    return modelPath;
}

#ifdef MAGLAB_HAS_LIBTORCH
struct SurveyPoint
{
    double x = 0.0;
    double y = 0.0;
    double b = 0.0;
};

int findHeaderColumn(const QStringList& headers, const QStringList& needles)
{
    for (int i = 0; i < headers.size(); ++i) {
        const QString h = headers.at(i).trimmed().toLower();
        for (const QString& needle : needles) {
            if (h.contains(needle.toLower()))
                return i;
        }
    }
    return -1;
}

QStringList splitDataLine(const QString& line)
{
    if (line.contains(QLatin1Char(',')))
        return line.split(QLatin1Char(','), Qt::KeepEmptyParts);
    if (line.contains(QLatin1Char(';')))
        return line.split(QLatin1Char(';'), Qt::KeepEmptyParts);
    return line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
}

bool readSurveyData(const QString& path, std::vector<SurveyPoint>& points, QString& error, bool recording)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        error = QObject::tr("无法读取磁测数据：%1").arg(path);
        return false;
    }
    QTextStream stream(&file);
    QString firstLine;
    while (!stream.atEnd()) {
        firstLine = stream.readLine().trimmed();
        if (firstLine.startsWith(QChar(0xFEFF)))
            firstLine.remove(0, 1);
        if (!firstLine.isEmpty() && !firstLine.startsWith(QLatin1Char('#')))
            break;
    }
    if (firstLine.isEmpty()) {
        error = QObject::tr("磁测数据为空：%1").arg(path);
        return false;
    }

    QStringList headers;
    bool hasHeader = false;
    {
        const QStringList probe = splitDataLine(firstLine);
        bool numeric = !probe.isEmpty();
        for (const QString& field : probe) {
            bool ok = false;
            field.trimmed().toDouble(&ok);
            if (!ok) { numeric = false; break; }
        }
        if (!numeric) {
            headers = probe;
            hasHeader = true;
        }
    }

    int xColumn = 0, yColumn = 1;
    int b1Column = 2, b2Column = 3;
    int compColumn = -1;
    bool vectorDifference = false;
    int fg1x = -1, fg1y = -1, fg1z = -1, fg2x = -1, fg2y = -1, fg2z = -1;
    if (hasHeader) {
        xColumn = findHeaderColumn(headers, {QStringLiteral("经度"), QStringLiteral("lon"), QStringLiteral("x坐标")});
        yColumn = findHeaderColumn(headers, {QStringLiteral("纬度"), QStringLiteral("lat"), QStringLiteral("y坐标")});
        if (xColumn < 0) xColumn = 0;
        if (yColumn < 0) yColumn = 1;
        b1Column = findHeaderColumn(headers, {QStringLiteral("1号磁传感器"), QStringLiteral("光泵1"),
                                              QStringLiteral("pump1"), QStringLiteral("scalar1"), QStringLiteral("s1")});
        b2Column = findHeaderColumn(headers, {QStringLiteral("2号磁传感器"), QStringLiteral("光泵2"),
                                              QStringLiteral("pump2"), QStringLiteral("scalar2"), QStringLiteral("s2")});
        compColumn = findHeaderColumn(headers, {QStringLiteral("AMC"), QStringLiteral("ITLACNN"),
                                                QStringLiteral("补偿后"), QStringLiteral("corrected")});
        // 3D replay defaults to the appended compensation channel, even for
        // recordings that still contain all six raw vector components.
        if (recording) {
            const int itl = findHeaderColumn(headers, {QStringLiteral("ITL-ACNN"), QStringLiteral("ITLACNN")});
            if (itl >= 0) compColumn = itl;
        }
        fg1x = findHeaderColumn(headers, {QStringLiteral("磁通门1_X"), QStringLiteral("fg1x")});
        fg1y = findHeaderColumn(headers, {QStringLiteral("磁通门1_Y"), QStringLiteral("fg1y")});
        fg1z = findHeaderColumn(headers, {QStringLiteral("磁通门1_Z"), QStringLiteral("fg1z")});
        fg2x = findHeaderColumn(headers, {QStringLiteral("磁通门2_X"), QStringLiteral("fg2x")});
        fg2y = findHeaderColumn(headers, {QStringLiteral("磁通门2_Y"), QStringLiteral("fg2y")});
        fg2z = findHeaderColumn(headers, {QStringLiteral("磁通门2_Z"), QStringLiteral("fg2z")});
        vectorDifference = fg1x >= 0 && fg1y >= 0 && fg1z >= 0 && fg2x >= 0 && fg2y >= 0 && fg2z >= 0;
        if (b1Column < 0 || b2Column < 0) {
            if (compColumn < 0 && !vectorDifference) {
                b1Column = 2;
                b2Column = 3;
            }
        }
    }

    const int fixColumn = findHeaderColumn(headers, {QStringLiteral("定位类型"), QStringLiteral("fix")});
    auto parseLine = [&](const QString& line) {
        const QStringList fields = splitDataLine(line);
        const int required = std::max({xColumn, yColumn, b1Column, b2Column,
                                       compColumn, fg1x, fg1y, fg1z, fg2x, fg2y, fg2z, 0});
        if (fields.size() <= required)
            return;
        if (recording && fixColumn >= 0 && fields.value(fixColumn).toDouble() < 3) return;
        bool okX = false, okY = false, okB = false;
        SurveyPoint point;
        point.x = fields[xColumn].trimmed().toDouble(&okX);
        point.y = fields[yColumn].trimmed().toDouble(&okY);
        if (vectorDifference && (!recording || compColumn < 0)) {
            const auto number = [&fields](int col) {
                bool valid = false;
                const auto value = fields[col].trimmed().toDouble(&valid);
                return valid ? value : std::numeric_limits<double>::quiet_NaN();
            };
            const double a[] = {number(fg1x), number(fg1y), number(fg1z)};
            const double b[] = {number(fg2x), number(fg2y), number(fg2z)};
            {
                const double n1 = std::sqrt(a[0]*a[0] + a[1]*a[1] + a[2]*a[2]);
                const double n2 = std::sqrt(b[0]*b[0] + b[1]*b[1] + b[2]*b[2]);
                point.b = n1 - n2;
                okB = true;
            }
        } else if (b1Column >= 0 && b2Column >= 0 && compColumn < 0) {
            const double v1 = fields[b1Column].trimmed().toDouble(&okB);
            if (!okB) return;
            const double v2 = fields[b2Column].trimmed().toDouble(&okB);
            point.b = v1 - v2;
        } else {
            const int column = compColumn >= 0 ? compColumn : b1Column;
            if (column >= 0)
                point.b = fields[column].trimmed().toDouble(&okB);
        }
        if (!okX || !okY)
            return;
        if (recording && (std::abs(point.x) > 180 || std::abs(point.y) > 90 || (point.x == 0 && point.y == 0))) return;
        if (!okB)
            return;
        if (!std::isfinite(point.x) || !std::isfinite(point.y) || !std::isfinite(point.b))
            return;
        points.push_back(point);
    };

    if (!hasHeader)
        parseLine(firstLine);
    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        parseLine(line);
    }
    if (points.size() < 4) {
        error = QObject::tr("磁测数据有效点不足，无法生成 YOLO 磁图：%1").arg(path);
        return false;
    }
    return true;
}

QColor jetColor(double normalized)
{
    const double t = std::clamp(normalized, 0.0, 1.0);
    const double r = std::clamp(1.5 - std::abs(4.0 * t - 3.0), 0.0, 1.0);
    const double g = std::clamp(1.5 - std::abs(4.0 * t - 2.0), 0.0, 1.0);
    const double b = std::clamp(1.5 - std::abs(4.0 * t - 1.0), 0.0, 1.0);
    return QColor::fromRgbF(r, g, b);
}

/// Mirror YOLO_Txt02.py:generate_magnetic_map():
/// Rbf(multiquadric, smooth=0.1), 200x200 grid, base_size=8 and jet colormap.
bool buildYoloMagneticMap(const QString& dataPath, QImage& image,
                          double& minX, double& maxX, double& minY, double& maxY,
                          QString& error, bool recording)
{
    std::vector<SurveyPoint> points;
    if (!readSurveyData(dataPath, points, error, recording))
        return false;
    minX = maxX = points[0].x;
    minY = maxY = points[0].y;
    double meanB = 0.0;
    for (const SurveyPoint& p : points) {
        minX = std::min(minX, p.x); maxX = std::max(maxX, p.x);
        minY = std::min(minY, p.y); maxY = std::max(maxY, p.y);
        meanB += p.b;
    }
    meanB /= double(points.size());
    if (maxX - minX < 1e-12 || maxY - minY < 1e-12) {
        error = QObject::tr("磁测数据坐标范围无效，无法生成 YOLO 磁图");
        return false;
    }
    // Dense RBF solve is quadratic in memory. Compact long 3D recordings
    // spatially, using the full source bounds for the pixel-to-WGS84 mapping.
    constexpr int side = 40;
    if (recording && points.size() > side * side) {
        struct Cell { SurveyPoint sum; size_t count = 0; };
        std::vector<Cell> cells(side * side);
        for (const auto& p : points) {
            const int x = std::clamp(int((p.x - minX) / (maxX - minX) * side), 0, side - 1);
            const int y = std::clamp(int((p.y - minY) / (maxY - minY) * side), 0, side - 1);
            auto& cell = cells[y * side + x];
            cell.sum.x += p.x;
            cell.sum.y += p.y;
            cell.sum.b += p.b;
            ++cell.count;
        }
        points.clear();
        for (const auto& cell : cells) {
            const double count = double(cell.count);
            if (cell.count) points.push_back({cell.sum.x / count, cell.sum.y / count, cell.sum.b / count});
        }
        if (points.size() < 4) {
            error = QObject::tr("有效测区不足");
            return false;
        }
    }
    const size_t n = points.size();
    std::vector<double> values(n);
    for (size_t i = 0; i < n; ++i)
        values[i] = points[i].b - meanB;

    const double xSpan = maxX - minX;
    const double ySpan = maxY - minY;
    const double epsilon = std::sqrt((xSpan * ySpan) / double(n));
    try {
        torch::NoGradGuard noGrad;
        torch::Tensor matrix = torch::empty({long(n), long(n)}, torch::kFloat64);
        auto accessor = matrix.accessor<double, 2>();
        for (size_t i = 0; i < n; ++i) {
            for (size_t j = 0; j < n; ++j) {
                const double dx = points[i].x - points[j].x;
                const double dy = points[i].y - points[j].y;
                const double r = std::sqrt(dx * dx + dy * dy);
                double value = std::sqrt((r / epsilon) * (r / epsilon) + 1.0);
                if (i == j)
                    value -= 0.1;  // smooth=0.1, matching Rbf's A = h(r) - smooth*I
                accessor[long(i)][long(j)] = value;
            }
        }
        torch::Tensor rhs = torch::empty({long(n)}, torch::kFloat64);
        auto rhsAccessor = rhs.accessor<double, 1>();
        for (size_t i = 0; i < n; ++i)
            rhsAccessor[long(i)] = values[i];
        const torch::Tensor solution = torch::linalg_solve(matrix, rhs);
        const torch::Tensor solutionContiguous = solution.contiguous();
        auto solutionAccessor = solutionContiguous.accessor<double, 1>();
        std::vector<double> weights(n);
        for (size_t i = 0; i < n; ++i)
            weights[i] = solutionAccessor[long(i)];

        constexpr int gridSize = 200;
        std::vector<double> grid(size_t(gridSize * gridSize), 0.0);
        double gridMin = std::numeric_limits<double>::infinity();
        double gridMax = -std::numeric_limits<double>::infinity();
        for (int row = 0; row < gridSize; ++row) {
            const double y = minY + ySpan * row / double(gridSize - 1);
            for (int col = 0; col < gridSize; ++col) {
                const double x = minX + xSpan * col / double(gridSize - 1);
                double sum = 0.0;
                for (size_t k = 0; k < n; ++k) {
                    const double dx = x - points[k].x;
                    const double dy = y - points[k].y;
                    const double r = std::sqrt(dx * dx + dy * dy);
                    sum += weights[k] * std::sqrt((r / epsilon) * (r / epsilon) + 1.0);
                }
                grid[size_t(row * gridSize + col)] = sum;
                gridMin = std::min(gridMin, sum);
                gridMax = std::max(gridMax, sum);
            }
        }
        if (!(gridMax > gridMin)) {
            error = QObject::tr("YOLO 磁图数值范围无效");
            return false;
        }
        const double ratio = xSpan / ySpan;
        int imageWidth, imageHeight;
        if (ratio > 1.0) {
            imageWidth = std::max(1, int(std::round(800.0 * ratio)));
            imageHeight = 800;
        } else {
            imageWidth = 800;
            imageHeight = std::max(1, int(std::round(800.0 / ratio)));
        }
        image = QImage(imageWidth, imageHeight, QImage::Format_RGB888);
        for (int py = 0; py < imageHeight; ++py) {
            uchar* scan = image.scanLine(py);
            const int gy = std::clamp(gridSize - 1 - int((double(py) + 0.5) / imageHeight * gridSize),
                                      0, gridSize - 1);
            for (int px = 0; px < imageWidth; ++px) {
                const int gx = std::clamp(int((double(px) + 0.5) / imageWidth * gridSize),
                                          0, gridSize - 1);
                const double value = grid[size_t(gy * gridSize + gx)];
                const QColor c = jetColor((value - gridMin) / (gridMax - gridMin));
                scan[px * 3] = uchar(c.red());
                scan[px * 3 + 1] = uchar(c.green());
                scan[px * 3 + 2] = uchar(c.blue());
            }
        }
        return true;
    } catch (const std::exception& e) {
        error = QObject::tr("YOLO 磁图生成失败：%1").arg(QString::fromUtf8(e.what()));
        return false;
    }
}

YoloDetectionResult detectImage(const QImage& image, const QString& modelPath,
                                double confidenceThreshold, double iouThreshold,
                                double mapMinLon, double mapMaxLon,
                                double mapMinLat, double mapMaxLat)
{
    YoloDetectionResult result;
    if (image.isNull()) {
        result.error = QObject::tr("YOLO 输入图像为空");
        return result;
    }
    const QString runtimeModelPath = resolvedTorchScriptModel(modelPath);
    if (runtimeModelPath.isEmpty() || !QFileInfo::exists(runtimeModelPath)) {
        result.error = QObject::tr("无法读取 YOLO 模型。请将 .pt 导出为同名 .torchscript：%1")
                .arg(runtimeModelPath.isEmpty() ? modelPath : runtimeModelPath);
        return result;
    }

    try {
        constexpr int inputSize = 640;
        const double scale = std::min(double(inputSize) / image.width(),
                                      double(inputSize) / image.height());
        const int scaledWidth = std::max(1, int(std::round(image.width() * scale)));
        const int scaledHeight = std::max(1, int(std::round(image.height() * scale)));
        const int padX = (inputSize - scaledWidth) / 2;
        const int padY = (inputSize - scaledHeight) / 2;
        QImage canvas(inputSize, inputSize, QImage::Format_RGB888);
        canvas.fill(Qt::black);
        {
            QPainter painter(&canvas);
            painter.drawImage(QRect(padX, padY, scaledWidth, scaledHeight),
                              image.convertToFormat(QImage::Format_RGB888));
        }

        torch::NoGradGuard noGrad;
        torch::jit::script::Module module = torch::jit::load(runtimeModelPath.toStdString(), torch::kCPU);
        module.eval();
        torch::Tensor input = torch::empty({1, 3, inputSize, inputSize}, torch::kFloat32);
        auto accessor = input.accessor<float, 4>();
        for (int y = 0; y < inputSize; ++y) {
            const uchar* line = canvas.constScanLine(y);
            for (int x = 0; x < inputSize; ++x) {
                const int offset = x * 3;
                accessor[0][0][y][x] = line[offset] / 255.0f;
                accessor[0][1][y][x] = line[offset + 1] / 255.0f;
                accessor[0][2][y][x] = line[offset + 2] / 255.0f;
            }
        }
        std::vector<torch::jit::IValue> inputs{input};
        torch::Tensor output = module.forward(inputs).toTensor();
        if (output.dim() != 3 || output.size(1) < 5) {
            result.error = QObject::tr("YOLO 模型输出维度不支持");
            return result;
        }
        const int rows = int(output.size(2));
        const int classCount = int(output.size(1)) - 4;
        const torch::Tensor firstPrediction = output[0];
        auto predictions = firstPrediction.accessor<float, 2>();
        std::vector<Detection> candidates;
        for (int i = 0; i < rows; ++i) {
            double bestScore = -1.0;
            int bestClass = 0;
            for (int c = 0; c < classCount; ++c) {
                const double score = predictions[4 + c][i];
                if (score > bestScore) {
                    bestScore = score;
                    bestClass = c;
                }
            }
            if (bestScore < confidenceThreshold || !std::isfinite(bestScore) || bestScore > 1.0)
                continue;
            // The Ultralytics TorchScript detector returns [cx, cy, w, h]
            // in the 640x640 letterboxed input, not [x1, y1, x2, y2].
            // Decode the box before mapping it back to the original image.
            const double cx = (predictions[0][i] - padX) / scale;
            const double cy = (predictions[1][i] - padY) / scale;
            const double bw = predictions[2][i] / scale;
            const double bh = predictions[3][i] / scale;
            const double x1 = cx - bw * 0.5;
            const double y1 = cy - bh * 0.5;
            const double x2 = cx + bw * 0.5;
            const double y2 = cy + bh * 0.5;
            if (!(x2 > x1 && y2 > y1) || x2 <= 0 || y2 <= 0 ||
                x1 >= image.width() - 1 || y1 >= image.height() - 1)
                continue;
            candidates.push_back({std::clamp(x1, 0.0, double(image.width() - 1)),
                                  std::clamp(y1, 0.0, double(image.height() - 1)),
                                  std::clamp(x2, 0.0, double(image.width() - 1)),
                                  std::clamp(y2, 0.0, double(image.height() - 1)),
                                  bestScore, bestClass});
        }
        const auto kept = nonMaximumSuppression(std::move(candidates), iouThreshold);
        for (size_t i = 0; i < kept.size(); ++i) {
            const Detection& d = kept[i];
            QVariantMap item;
            item[QStringLiteral("index")] = int(i + 1);
            item[QStringLiteral("label")] = QStringLiteral("UXO");
            item[QStringLiteral("classId")] = d.classId;
            item[QStringLiteral("confidence")] = d.confidence;
            item[QStringLiteral("x1")] = d.x1;
            item[QStringLiteral("y1")] = d.y1;
            item[QStringLiteral("x2")] = d.x2;
            item[QStringLiteral("y2")] = d.y2;
            item[QStringLiteral("centerX")] = (d.x1 + d.x2) * 0.5;
            item[QStringLiteral("centerY")] = (d.y1 + d.y2) * 0.5;
            const bool hasBounds = std::isfinite(mapMinLon) && std::isfinite(mapMaxLon) &&
                                   std::isfinite(mapMinLat) && std::isfinite(mapMaxLat) &&
                                   mapMaxLon > mapMinLon && mapMaxLat > mapMinLat;
            if (hasBounds) {
                const double x1 = d.x1 / std::max(1, image.width());
                const double x2 = d.x2 / std::max(1, image.width());
                const double y1 = d.y1 / std::max(1, image.height());
                const double y2 = d.y2 / std::max(1, image.height());
                item[QStringLiteral("lon1")] = mapMinLon + x1 * (mapMaxLon - mapMinLon);
                item[QStringLiteral("lat1")] = mapMaxLat - y1 * (mapMaxLat - mapMinLat);
                item[QStringLiteral("lon2")] = mapMinLon + x2 * (mapMaxLon - mapMinLon);
                item[QStringLiteral("lat2")] = mapMaxLat - y2 * (mapMaxLat - mapMinLat);
                item[QStringLiteral("centerLon")] = mapMinLon +
                        ((d.x1 + d.x2) * 0.5 / std::max(1, image.width())) * (mapMaxLon - mapMinLon);
                item[QStringLiteral("centerLat")] = mapMaxLat -
                        ((d.y1 + d.y2) * 0.5 / std::max(1, image.height())) * (mapMaxLat - mapMinLat);
            }
            result.detections.append(item);
        }
        result.ok = true;
        return result;
    } catch (const std::exception& e) {
        result.error = QObject::tr("YOLO 推理失败：%1").arg(QString::fromUtf8(e.what()));
        return result;
    }
}

YoloDetectionResult detectPhoto(const QString& imagePath, const QString& modelPath,
                                double confidenceThreshold, double iouThreshold)
{
    YoloDetectionResult result;
    QImage image(imagePath);
    if (image.isNull()) {
        result.error = QObject::tr("无法读取图像：%1").arg(imagePath);
        return result;
    }
    return detectImage(image, modelPath, confidenceThreshold, iouThreshold,
                       std::numeric_limits<double>::quiet_NaN(),
                       std::numeric_limits<double>::quiet_NaN(),
                       std::numeric_limits<double>::quiet_NaN(),
                       std::numeric_limits<double>::quiet_NaN());
}

YoloDetectionResult detectData(const QString& dataPath, const QString& modelPath,
                               double confidenceThreshold, double iouThreshold, bool recording)
{
    YoloDetectionResult result;
    QImage map;
    double minX = 0.0, maxX = 0.0, minY = 0.0, maxY = 0.0;
    QString mapError;
    if (!buildYoloMagneticMap(dataPath, map, minX, maxX, minY, maxY, mapError, recording)) {
        result.error = mapError;
        return result;
    }
    return detectImage(map, modelPath, confidenceThreshold, iouThreshold,
                       minX, maxX, minY, maxY);
}
#endif

#endif  // MAGLAB_HAS_LIBTORCH

} // namespace

YoloDetectionController::YoloDetectionController(QObject* parent)
    : QObject(parent)
{
#ifdef MAGLAB_MODULES_ENABLED
    connect(MagLabPaths::instance(), &MagLabPaths::surveyPathChanged, this,
            [this](const QString& oldPath, const QString& newPath) {
        if (_dataPath == oldPath) setDataPath(newPath);
    });
    connect(this, &YoloDetectionController::busyChanged, this, [this]() {
        MagLabPaths::instance()->setSurveyFilesInUse(this, _busy ? QStringList{_dataPath} : QStringList{});
    });
#endif
    _watcher = new QFutureWatcher<YoloDetectionResult>(this);
    connect(_watcher, &QFutureWatcher<YoloDetectionResult>::finished,
            this, &YoloDetectionController::_onFinished);
}

YoloDetectionController::~YoloDetectionController()
{
    if (_watcher) {
        _watcher->waitForFinished();
        delete _watcher;
        _watcher = nullptr;
    }
}

bool YoloDetectionController::libtorchAvailable() const
{
#ifdef MAGLAB_HAS_LIBTORCH
    return true;
#else
    return false;
#endif
}

void YoloDetectionController::setDataPath(const QString& value)
{
    if (_dataPath == value) return;
    _dataPath = value;
    emit dataPathChanged();
}

void YoloDetectionController::setImagePath(const QString& value)
{
    if (_imagePath == value) return;
    _imagePath = value;
    emit imagePathChanged();
}

void YoloDetectionController::setModelPath(const QString& value)
{
    if (_modelPath == value) return;
    _modelPath = value;
    emit modelPathChanged();
}

void YoloDetectionController::setMapMinLon(double value)
{
    if (qFuzzyCompare(_mapMinLon, value)) return;
    _mapMinLon = value;
    emit mapBoundsChanged();
}

void YoloDetectionController::setMapMaxLon(double value)
{
    if (qFuzzyCompare(_mapMaxLon, value)) return;
    _mapMaxLon = value;
    emit mapBoundsChanged();
}

void YoloDetectionController::setMapMinLat(double value)
{
    if (qFuzzyCompare(_mapMinLat, value)) return;
    _mapMinLat = value;
    emit mapBoundsChanged();
}

void YoloDetectionController::setMapMaxLat(double value)
{
    if (qFuzzyCompare(_mapMaxLat, value)) return;
    _mapMaxLat = value;
    emit mapBoundsChanged();
}

void YoloDetectionController::setConfidence(double value)
{
    if (!std::isfinite(value)) return;
    const double clamped = std::clamp(value, 0.01, 0.99);
    if (qFuzzyCompare(_confidence, clamped)) return;
    _confidence = clamped;
    _filterDetections();
    emit settingsChanged();
}

void YoloDetectionController::setDisplayLimit(int value)
{
    if (value < 0 || value > 2 || value == _displayLimit) return;
    _displayLimit = value;
    _filterDetections();
    emit settingsChanged();
}

void YoloDetectionController::setIouThreshold(double value)
{
    if (!std::isfinite(value)) return;
    const double clamped = std::clamp(value, 0.01, 0.99);
    if (qFuzzyCompare(_iouThreshold, clamped)) return;
    _iouThreshold = clamped;
    clear();
    emit settingsChanged();
}

QString YoloDetectionController::suggestedModelPath() const
{
    QStringList candidates;
    const QString dataDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    if (!dataDir.isEmpty())
        candidates << QDir(dataDir).filePath(QStringLiteral("MagLab/models/yolo11m-5000.pt"));
    candidates << QDir(dataDir).filePath(QStringLiteral("MagLab/models/yolo11m-5000.torchscript"));
    candidates << QDir(QCoreApplication::applicationDirPath()).filePath(
                   QStringLiteral("yolo11m-5000.pt"));
    candidates << QDir(QCoreApplication::applicationDirPath()).filePath(
                   QStringLiteral("yolo11m-5000.torchscript"));
    candidates << QDir(QCoreApplication::applicationDirPath()).filePath(
                   QStringLiteral("../Resources/yolo11m-5000.pt"));
    candidates << QDir(QCoreApplication::applicationDirPath()).filePath(
                   QStringLiteral("../Resources/yolo11m-5000.torchscript"));
    candidates << QDir::current().filePath(
                   QStringLiteral("src/Maglab/Compensation/Detect/Yolo/yolo11m-5000.pt"));
    candidates << QDir::current().filePath(
                   QStringLiteral("src/Maglab/Compensation/Detect/Yolo/yolo11m-5000.torchscript"));
    for (const QString& candidate : candidates) {
        if (QFileInfo::exists(candidate))
            return candidate;
    }
    return {};
}

void YoloDetectionController::runForData(const QString& dataPath)
{
    if (_busy) return;
    setDataPath(dataPath);
    setImagePath(QString());
    run();
}

void YoloDetectionController::runForRecording(const QString& path)
{
    if (_busy) return;
    setImagePath({});
    setDataPath(path);
    setModelPath(suggestedModelPath());
    _run(true);
}

void YoloDetectionController::run()
{
    _run(false);
}

void YoloDetectionController::_run(bool recording)
{
    Q_UNUSED(recording)
    if (_busy) return;
    clear();
    const bool useData = !_dataPath.isEmpty();
    if (useData) {
        if (!QFileInfo::exists(_dataPath)) {
            _setError(tr("磁测数据不存在：%1").arg(_dataPath));
            emit finished(false);
            return;
        }
    } else if (_imagePath.isEmpty() || !QFileInfo::exists(_imagePath)) {
        _setError(tr("请先选择磁测数据"));
        emit finished(false);
        return;
    }
    if (_modelPath.isEmpty() || !QFileInfo::exists(_modelPath)) {
        _setError(tr("YOLO 模型不存在：%1").arg(_modelPath));
        emit finished(false);
        return;
    }
#ifdef MAGLAB_HAS_LIBTORCH
    _discardPending = false;
    _busy = true;
    emit busyChanged();
    const QString dataPath = _dataPath;
    const QString imagePath = _imagePath;
    const QString modelPath = _modelPath;
    // Greedy NMS processes highest scores first. Keeping its tail allows a
    // lower display threshold later without another TorchScript inference.
    constexpr double confidence = 0.01;
    const double iou = _iouThreshold;
    _watcher->setFuture(QtConcurrent::run([=] {
        if (!dataPath.isEmpty())
            return detectData(dataPath, modelPath, confidence, iou, recording);
        return detectPhoto(imagePath, modelPath, confidence, iou);
    }));
#else
    _setError(tr("当前构建未启用 LibTorch"));
    emit finished(false);
#endif
}

void YoloDetectionController::clear()
{
    _discardPending = _busy;
    _candidates.clear();
    if (_detections.isEmpty() && _errorString.isEmpty()) return;
    _detections.clear();
    _setError({});
    emit detectionsChanged();
}

void YoloDetectionController::_setError(const QString& message)
{
    if (_errorString == message) return;
    _errorString = message;
    emit errorStringChanged();
}

void YoloDetectionController::_onFinished()
{
    const YoloDetectionResult result = _watcher->result();
    _busy = false;
    const bool discarded = _discardPending;
    emit busyChanged();
    if (discarded) {
        emit finished(false);
        return;
    }
    if (!result.ok) {
        _setError(result.error);
        emit finished(false);
        return;
    }
    _candidates = result.detections;
    _filterDetections();
    emit finished(true);
}

void YoloDetectionController::_filterDetections()
{
    QVariantList filtered;
    for (const auto& item : std::as_const(_candidates)) {
        if (item.toMap().value(QStringLiteral("confidence")).toDouble() < _confidence) break;
        filtered.append(item);
        if (_displayLimit && filtered.size() >= _displayLimit) break;
    }
    if (_detections == filtered) return;
    _detections = std::move(filtered);
    emit detectionsChanged();
}
