#include "ITLACNNCompensationController.h"

#include "../CompensationData.h"

#ifdef MAGLAB_MODULES_ENABLED
#include "Common/MagLabPaths.h"
#endif

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QTextStream>
#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <numeric>
#include <vector>

#ifdef MAGLAB_HAS_LIBTORCH
// Qt's qobjectdefs.h defines `slots` as a macro; ATen has an IValue member
// with the same name.  The controller header has already been parsed, so the
// macro is no longer needed in this translation unit.
#ifdef slots
#undef slots
#endif
#include <torch/torch.h>
#endif

namespace {

#ifdef MAGLAB_HAS_LIBTORCH

constexpr double kPi = 3.14159265358979323846;
constexpr int kDesignColumns = 16;
constexpr int kFeatureCount = 8;
constexpr int kSavgolWindow = 11;

struct Biquad
{
    double b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0;
};

Biquad lowpassBiquad(double fs, double cutoff, double q)
{
    const double fc = std::clamp(cutoff, 0.01, fs * 0.49);
    const double w0 = 2.0 * kPi * fc / fs;
    const double c = std::cos(w0);
    const double s = std::sin(w0);
    const double alpha = s / (2.0 * q);
    const double a0 = 1.0 + alpha;
    Biquad b;
    b.b0 = (1.0 - c) * 0.5 / a0;
    b.b1 = (1.0 - c) / a0;
    b.b2 = b.b0;
    b.a1 = -2.0 * c / a0;
    b.a2 = (1.0 - alpha) / a0;
    return b;
}

void applyBiquad(const std::vector<double>& input, std::vector<double>& output, const Biquad& b)
{
    output.assign(input.size(), 0.0);
    double x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    for (size_t i = 0; i < input.size(); ++i) {
        const double x = input[i];
        const double y = b.b0 * x + b.b1 * x1 + b.b2 * x2 - b.a1 * y1 - b.a2 * y2;
        output[i] = y;
        x2 = x1;
        x1 = x;
        y2 = y1;
        y1 = y;
    }
}

std::vector<double> butterworthFiltfilt(const std::vector<double>& input, double fs, double cutoff)
{
    if (input.size() < 4)
        return input;
    // scipy initializes filtfilt with the steady state for the first sample.
    // Removing the DC offset here has the same effect for a sensor signal
    // carrying a large absolute field, and avoids a multi-thousand-nT startup
    // transient that a zero-initial-state biquad would otherwise create.
    const double offset = std::accumulate(input.begin(), input.end(), 0.0) /
                          double(std::max<size_t>(1, input.size()));
    std::vector<double> centered(input.size());
    for (size_t i = 0; i < input.size(); ++i)
        centered[i] = input[i] - offset;

    const std::array<double, 2> qValues{0.541196100146197, 1.306562964876377};
    const int pad = std::min(15, int(input.size()) - 1);
    std::vector<double> padded;
    padded.reserve(centered.size() + 2 * pad);
    for (int i = pad; i > 0; --i)
        padded.push_back(2.0 * centered.front() - centered[size_t(i)]);
    padded.insert(padded.end(), centered.begin(), centered.end());
    for (int i = 1; i <= pad; ++i)
        padded.push_back(2.0 * centered.back() - centered[centered.size() - 1 - size_t(i)]);

    std::vector<double> forward = padded;
    std::vector<double> stage;
    for (double q : qValues) {
        applyBiquad(forward, stage, lowpassBiquad(fs, cutoff, q));
        forward.swap(stage);
    }
    std::reverse(forward.begin(), forward.end());
    for (double q : qValues) {
        applyBiquad(forward, stage, lowpassBiquad(fs, cutoff, q));
        forward.swap(stage);
    }
    std::reverse(forward.begin(), forward.end());
    std::vector<double> result(forward.begin() + pad, forward.end() - pad);
    for (double& value : result)
        value += offset;
    return result;
}

std::vector<double> gradient(const std::vector<double>& x, double dt)
{
    std::vector<double> g(x.size(), 0.0);
    if (x.size() < 2)
        return g;
    const double inv2dt = 1.0 / (2.0 * dt);
    g.front() = (x[1] - x[0]) / dt;
    g.back() = (x.back() - x[x.size() - 2]) / dt;
    for (size_t i = 1; i + 1 < x.size(); ++i)
        g[i] = (x[i + 1] - x[i - 1]) * inv2dt;
    return g;
}

bool solveSmallSystem(std::array<std::array<double, 4>, 4> a,
                      std::array<double, 4> b, std::array<double, 4>& x)
{
    for (int col = 0; col < 4; ++col) {
        int pivot = col;
        double best = std::abs(a[col][col]);
        for (int row = col + 1; row < 4; ++row) {
            if (std::abs(a[row][col]) > best) {
                best = std::abs(a[row][col]);
                pivot = row;
            }
        }
        if (best < 1e-14)
            return false;
        if (pivot != col) {
            std::swap(a[pivot], a[col]);
            std::swap(b[pivot], b[col]);
        }
        for (int row = col + 1; row < 4; ++row) {
            const double factor = a[row][col] / a[col][col];
            for (int k = col; k < 4; ++k)
                a[row][k] -= factor * a[col][k];
            b[row] -= factor * b[col];
        }
    }
    for (int row = 3; row >= 0; --row) {
        double sum = b[row];
        for (int col = row + 1; col < 4; ++col)
            sum -= a[row][col] * x[col];
        x[row] = sum / a[row][row];
    }
    return true;
}

std::array<double, 4> polynomialFit(const std::vector<double>& y, int start, int count)
{
    std::array<std::array<double, 4>, 4> matrix{};
    std::array<double, 4> rhs{};
    for (int k = 0; k < count; ++k) {
        const double x = k;
        std::array<double, 4> powers{1.0, x, x * x, x * x * x};
        for (int r = 0; r < 4; ++r) {
            rhs[r] += powers[r] * y[size_t(start + k)];
            for (int c = 0; c < 4; ++c)
                matrix[r][c] += powers[r] * powers[c];
        }
    }
    std::array<double, 4> coeff{};
    if (!solveSmallSystem(matrix, rhs, coeff)) {
        coeff = {y[size_t(start)], 0.0, 0.0, 0.0};
    }
    return coeff;
}

double evaluatePolynomial(const std::array<double, 4>& coeff, double x)
{
    return coeff[0] + coeff[1] * x + coeff[2] * x * x + coeff[3] * x * x * x;
}

/// scipy.signal.savgol_filter(window_length=11, polyorder=3, mode="interp").
/// The interior uses the standard convolution coefficients; the first/last
/// half windows are evaluated from a local cubic polynomial, matching the
/// interpolation boundary mode used by the Python reference.
bool savgolFilter(const std::vector<double>& input, std::vector<double>& output, QString& error)
{
    const int n = int(input.size());
    if (n < kSavgolWindow) {
        error = QObject::tr("有效数据点不足：Savitzky-Golay 至少需要 %1 点").arg(kSavgolWindow);
        return false;
    }

    // Centre weights for the 11-point cubic least-squares fit. The four
    // polynomial coefficients are not the eleven convolution weights.
    constexpr std::array<double, kSavgolWindow> weights{
        -36, 9, 44, 69, 84, 89, 84, 69, 44, 9, -36
    };
    output.assign(input.size(), 0.0);
    constexpr int half = kSavgolWindow / 2;
    for (int i = half; i < n - half; ++i) {
        double value = 0.0;
        for (int k = 0; k < kSavgolWindow; ++k)
            value += weights[size_t(k)] * input[size_t(i - half + k)];
        output[size_t(i)] = value / 429.0;
    }

    const std::array<double, 4> first = polynomialFit(input, 0, kSavgolWindow);
    for (int i = 0; i < half; ++i)
        output[size_t(i)] = evaluatePolynomial(first, i);
    const int lastStart = n - kSavgolWindow;
    const std::array<double, 4> last = polynomialFit(input, lastStart, kSavgolWindow);
    for (int i = n - half; i < n; ++i)
        output[size_t(i)] = evaluatePolynomial(last, i - lastStart);
    return true;
}

std::vector<double> savgolGradient(const std::vector<double>& input, double dt, QString& error)
{
    std::vector<double> g = gradient(input, dt);
    std::vector<double> filtered;
    if (!savgolFilter(g, filtered, error))
        return {};
    return filtered;
}

int findColumn(const QStringList& headers, const QStringList& needles)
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

struct VectorDataset
{
    QString headerLine;
    QStringList headers;
    std::vector<double> fx, fy, fz, lon, lat, height;
    std::vector<QString> rows;
    qsizetype inputRows = 0;
};

bool readVectorDataset(const QString& path, VectorDataset& data, QString& error)
{
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        error = QObject::tr("无法读取矢量数据文件：%1").arg(path);
        return false;
    }
    QTextStream stream(&file);
    data.headerLine = stream.readLine().trimmed();
    if (data.headerLine.startsWith(QChar(0xFEFF)))
        data.headerLine.remove(0, 1);
    data.headers = data.headerLine.split(QLatin1Char(','));
    const int fxColumn = findColumn(data.headers, {QStringLiteral("磁通门1_X"), QStringLiteral("磁通门X"),
                                                   QStringLiteral("fg1x"), QStringLiteral("fluxgate_x")});
    const int fyColumn = findColumn(data.headers, {QStringLiteral("磁通门1_Y"), QStringLiteral("磁通门Y"),
                                                   QStringLiteral("fg1y"), QStringLiteral("fluxgate_y")});
    const int fzColumn = findColumn(data.headers, {QStringLiteral("磁通门1_Z"), QStringLiteral("磁通门Z"),
                                                   QStringLiteral("fg1z"), QStringLiteral("fluxgate_z")});
    const int heightColumn = findColumn(data.headers, {QStringLiteral("海拔高度"), QStringLiteral("高度"),
                                                       QStringLiteral("altitude")});
    if (fxColumn < 0 || fyColumn < 0 || fzColumn < 0) {
        error = QObject::tr("数据缺少磁通门 1 的 X/Y/Z 列：%1").arg(path);
        return false;
    }
    const int maxColumn = std::max({fxColumn, fyColumn, fzColumn, heightColumn, 2});
    while (!stream.atEnd()) {
        const QString line = stream.readLine();
        if (line.trimmed().isEmpty()) continue;
        ++data.inputRows;
        const auto fields = CompensationData::readRow(line, data.headers.size());
        if (fields.size() <= maxColumn)
            continue;
        bool okLon = false, okLat = false, ok = false;
        const double lonValue = fields.at(1).trimmed().toDouble(&okLon);
        const double latValue = fields.at(2).trimmed().toDouble(&okLat);
        if (!okLon || !okLat || !std::isfinite(lonValue) || !std::isfinite(latValue))
            continue;
        double fx, fy, fz;
        if (!CompensationData::number(fields.at(fxColumn), fx)
            || !CompensationData::number(fields.at(fyColumn), fy)
            || !CompensationData::number(fields.at(fzColumn), fz)) continue;
        double height = 0.0;
        if (heightColumn >= 0) {
            height = fields.at(heightColumn).trimmed().toDouble(&ok);
            if (!ok || !std::isfinite(height))
                height = 0.0;
        }
        data.fx.push_back(fx);
        data.fy.push_back(fy);
        data.fz.push_back(fz);
        data.lon.push_back(lonValue);
        data.lat.push_back(latValue);
        data.height.push_back(height);
        data.rows.push_back(fields.join(QLatin1Char(',')));
    }
    if (data.fx.size() < size_t(kSavgolWindow + 2)) {
        error = QObject::tr("有效矢量数据点不足（至少 %1 点）：%2")
                    .arg(kSavgolWindow + 2).arg(path);
        return false;
    }
    return true;
}

struct Kinematics
{
    std::vector<double> fx, fy, fz, ft, u, v, w, du, dv, dw, rot;
};

bool buildKinematics(const VectorDataset& data, Kinematics& k, double dt, QString& error)
{
    const size_t n = data.fx.size();
    k.fx = data.fx;
    k.fy = data.fy;
    k.fz = data.fz;
    k.ft.assign(n, 0.0);
    k.u.assign(n, 0.0);
    k.v.assign(n, 0.0);
    k.w.assign(n, 0.0);
    for (size_t i = 0; i < n; ++i) {
        k.ft[i] = std::sqrt(data.fx[i] * data.fx[i] + data.fy[i] * data.fy[i] +
                            data.fz[i] * data.fz[i]);
        const double safe = std::max(1e-6, k.ft[i]);
        k.u[i] = data.fx[i] / safe;
        k.v[i] = data.fy[i] / safe;
        k.w[i] = data.fz[i] / safe;
    }
    k.du = savgolGradient(k.u, dt, error);
    if (k.du.empty())
        return false;
    k.dv = savgolGradient(k.v, dt, error);
    if (k.dv.empty())
        return false;
    k.dw = savgolGradient(k.w, dt, error);
    if (k.dw.empty())
        return false;
    k.rot.resize(n);
    for (size_t i = 0; i < n; ++i)
        k.rot[i] = std::sqrt(k.du[i] * k.du[i] + k.dv[i] * k.dv[i] + k.dw[i] * k.dw[i]);
    return true;
}

std::array<double, kDesignColumns> designRow(const Kinematics& k, size_t i)
{
    const double u = k.u[i], v = k.v[i], w = k.w[i];
    const double du = k.du[i], dv = k.dv[i], dw = k.dw[i];
    return {u * u, u * v, u * w, v * v, v * w,
            u * du, u * dv, u * dw,
            v * du, v * dv, v * dw,
            w * du, w * dv,
            u, v, w};
}

std::vector<std::array<double, kDesignColumns>> designMatrix(const Kinematics& k)
{
    std::vector<std::array<double, kDesignColumns>> result(k.u.size());
    for (size_t i = 0; i < result.size(); ++i)
        result[i] = designRow(k, i);
    return result;
}

double mean(const std::vector<double>& values)
{
    double sum = 0.0;
    for (double value : values)
        sum += value;
    return sum / std::max<size_t>(1, values.size());
}

std::vector<std::array<double, kFeatureCount>> nnFeatures(const Kinematics& k,
                                                          const std::vector<double>& compTl)
{
    std::vector<std::array<double, kFeatureCount>> result(k.u.size());
    for (size_t i = 0; i < result.size(); ++i) {
        result[i] = {k.u[i], k.v[i], k.w[i], k.du[i], k.dv[i], k.dw[i],
                     compTl[i], k.rot[i]};
    }
    return result;
}

std::vector<double> adaptiveGate(const std::vector<double>& rot)
{
    const size_t n = rot.size();
    std::vector<double> weights(n, 1.0);
    if (n < 2)
        return weights;
    const auto limits = std::minmax_element(rot.begin(), rot.end());
    const double range = *limits.second - *limits.first;
    if (range < 1e-12)
        return weights;

    std::vector<double> normalized(n);
    for (size_t i = 0; i < n; ++i)
        normalized[i] = (rot[i] - *limits.first) / range;

    std::vector<double> sorted = normalized;
    std::sort(sorted.begin(), sorted.end());
    const double y0 = sorted.front();
    const double yEnd = sorted.back();
    const double a = yEnd - y0;
    const double b = double(n > 1 ? n - 1 : 0);
    const double c = b * y0 - a;
    const double denominator = std::sqrt(a * a + b * b);
    size_t kneeIndex = 0;
    double bestDistance = -1.0;
    for (size_t i = 0; i < n; ++i) {
        const double distance = denominator > 1e-15
                                    ? std::abs(a * double(i + 1) + b * sorted[i] + c) / denominator
                                    : 0.0;
        if (distance > bestDistance) {
            bestDistance = distance;
            kneeIndex = i;
        }
    }
    const double threshold = sorted[kneeIndex];
    for (size_t i = 0; i < n; ++i) {
        const double z = std::clamp(100.0 * (normalized[i] - threshold), -60.0, 60.0);
        weights[i] = 1.0 / (1.0 + std::exp(-z));
    }
    return weights;
}

void appendSample(QVariantList& list, double value)
{
    list.append(value);
}

#ifdef MAGLAB_HAS_LIBTORCH

torch::Tensor tensorFromMatrix(const std::vector<std::array<double, kDesignColumns>>& rows)
{
    auto tensor = torch::empty({long(rows.size()), kDesignColumns}, torch::kFloat64);
    auto accessor = tensor.accessor<double, 2>();
    for (size_t i = 0; i < rows.size(); ++i) {
        for (int j = 0; j < kDesignColumns; ++j)
            accessor[long(i)][j] = rows[i][size_t(j)];
    }
    return tensor;
}

torch::Tensor tensorFromFeatures(const std::vector<std::array<double, kFeatureCount>>& rows)
{
    auto tensor = torch::empty({long(rows.size()), kFeatureCount}, torch::kFloat64);
    auto accessor = tensor.accessor<double, 2>();
    for (size_t i = 0; i < rows.size(); ++i) {
        for (int j = 0; j < kFeatureCount; ++j)
            accessor[long(i)][j] = rows[i][size_t(j)];
    }
    return tensor;
}

torch::Tensor tensorFromVector(const std::vector<double>& values)
{
    auto tensor = torch::empty({long(values.size())}, torch::kFloat64);
    auto accessor = tensor.accessor<double, 1>();
    for (size_t i = 0; i < values.size(); ++i)
        accessor[long(i)] = values[i];
    return tensor;
}

std::vector<double> vectorFromTensor(const torch::Tensor& tensor)
{
    auto flat = tensor.to(torch::kCPU).contiguous().to(torch::kFloat64).view(-1);
    auto accessor = flat.accessor<double, 1>();
    std::vector<double> values(size_t(flat.numel()));
    for (size_t i = 0; i < values.size(); ++i)
        values[i] = accessor[long(i)];
    return values;
}

bool ridgeGcv(const std::vector<std::array<double, kDesignColumns>>& design,
              const std::vector<double>& berr, std::vector<double>& coefficients, QString& error)
{
    const size_t n = design.size();
    if (n < size_t(kDesignColumns + 1)) {
        error = QObject::tr("ITL 训练点不足，至少需要 %1 点").arg(kDesignColumns + 1);
        return false;
    }
    try {
        torch::NoGradGuard noGrad;
        const torch::Tensor a = tensorFromMatrix(design);
        std::vector<double> columnNorms(kDesignColumns, 0.0);
        for (int column = 0; column < kDesignColumns; ++column) {
            double sum = 0.0;
            for (size_t row = 0; row < n; ++row)
                sum += design[row][size_t(column)] * design[row][size_t(column)];
            columnNorms[size_t(column)] = std::max(1e-15, std::sqrt(sum));
        }
        auto norms = tensorFromVector(columnNorms);
        const torch::Tensor xn = a / norms;

        auto svd = torch::linalg_svd(xn, false);
        const torch::Tensor u = std::get<0>(svd);
        const torch::Tensor s = std::get<1>(svd);
        const torch::Tensor vh = std::get<2>(svd);
        const torch::Tensor v = vh.t();
        const torch::Tensor y = tensorFromVector(berr);
        const torch::Tensor uy = u.t().matmul(y);
        const torch::Tensor ySquared = y.dot(y);
        const torch::Tensor uySquared = uy.dot(uy);
        const torch::Tensor singularSquared = s * s;

        torch::Tensor bestP;
        double bestGcv = std::numeric_limits<double>::infinity();
        for (int i = 0; i < 200; ++i) {
            const double lambda = std::pow(10.0, -8.0 + 11.0 * double(i) / 199.0);
            const torch::Tensor f = singularSquared / (singularSquared + lambda);
            const torch::Tensor residual = (1.0 - f) * uy;
            const torch::Tensor rss = residual.dot(residual) + (ySquared - uySquared);
            const double denominator = 1.0 - f.sum().item<double>() / double(n);
            const double gcv = (rss.item<double>() / double(n)) /
                               std::max(1e-15, denominator * denominator);
            if (gcv < bestGcv) {
                bestGcv = gcv;
                bestP = v.matmul(f * uy / s.clamp_min(1e-300)) / norms;
            }
        }
        if (!bestP.defined()) {
            error = QObject::tr("ITL 岭回归求解失败");
            return false;
        }
        coefficients = vectorFromTensor(bestP);
        if (coefficients.size() != size_t(kDesignColumns)
            || !std::all_of(coefficients.begin(), coefficients.end(), [](double x) { return std::isfinite(x); })) {
            error = QObject::tr("ITL 系数无效");
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        error = QObject::tr("ITL LibTorch 求解失败：%1").arg(QString::fromUtf8(e.what()));
        return false;
    }
}

struct ACNNImpl : torch::nn::Module
{
    explicit ACNNImpl(int numFeatures)
        : fc1(register_module("fc1", torch::nn::Linear(numFeatures, 32))),
          fc2(register_module("fc2", torch::nn::Linear(32, 16))),
          fcOut(register_module("fc_out", torch::nn::Linear(16, 1)))
    {
    }

    torch::Tensor forward(torch::Tensor x)
    {
        x = torch::relu(fc1(x));
        x = torch::relu(fc2(x));
        return fcOut(x);
    }

    torch::nn::Linear fc1{nullptr};
    torch::nn::Linear fc2{nullptr};
    torch::nn::Linear fcOut{nullptr};
};
TORCH_MODULE(ACNN);

struct Normalizer
{
    std::vector<double> meanX, stdX;
    double meanY = 0.0;
    double stdY = 1.0;
};

Normalizer fitNormalizer(const std::vector<std::array<double, kFeatureCount>>& x,
                         const std::vector<double>& y)
{
    Normalizer result;
    result.meanX.assign(kFeatureCount, 0.0);
    result.stdX.assign(kFeatureCount, 0.0);
    for (const auto& row : x) {
        for (int j = 0; j < kFeatureCount; ++j)
            result.meanX[size_t(j)] += row[size_t(j)];
    }
    for (int j = 0; j < kFeatureCount; ++j)
        result.meanX[size_t(j)] /= double(x.size());
    for (const auto& row : x) {
        for (int j = 0; j < kFeatureCount; ++j) {
            const double d = row[size_t(j)] - result.meanX[size_t(j)];
            result.stdX[size_t(j)] += d * d;
        }
    }
    for (int j = 0; j < kFeatureCount; ++j) {
        result.stdX[size_t(j)] = std::sqrt(result.stdX[size_t(j)] /
                                           double(std::max<size_t>(2, x.size()) - 1));
        if (result.stdX[size_t(j)] < 1e-12)
            result.stdX[size_t(j)] = 1.0;
    }
    result.meanY = mean(y);
    double sum = 0.0;
    for (double value : y)
        sum += (value - result.meanY) * (value - result.meanY);
    result.stdY = std::sqrt(sum / double(std::max<size_t>(2, y.size()) - 1));
    if (result.stdY < 1e-12)
        result.stdY = 1.0;
    return result;
}

std::vector<std::array<double, kFeatureCount>> normalizeFeatures(
    const std::vector<std::array<double, kFeatureCount>>& x, const Normalizer& normalizer)
{
    std::vector<std::array<double, kFeatureCount>> result = x;
    for (auto& row : result) {
        for (int j = 0; j < kFeatureCount; ++j)
            row[size_t(j)] = (row[size_t(j)] - normalizer.meanX[size_t(j)]) /
                             normalizer.stdX[size_t(j)];
    }
    return result;
}

bool trainAcnn(const std::vector<std::array<double, kFeatureCount>>& features,
               const std::vector<double>& target, int epochs, int batchSize,
               double learningRate, double weightDecay, double gradClip,
               ACNN& model, Normalizer& normalizer, QString& error)
{
    if (features.size() != target.size() || features.size() < 2) {
        error = QObject::tr("ACNN 训练样本不足或维度不一致");
        return false;
    }
    try {
        torch::manual_seed(42);
        normalizer = fitNormalizer(features, target);
        auto normalizedFeatures = normalizeFeatures(features, normalizer);
        std::vector<double> normalizedTarget(target.size());
        for (size_t i = 0; i < target.size(); ++i)
            normalizedTarget[i] = (target[i] - normalizer.meanY) / normalizer.stdY;

        auto x = tensorFromFeatures(normalizedFeatures).to(torch::kFloat32);
        auto y = tensorFromVector(normalizedTarget).to(torch::kFloat32).view({-1, 1});

        model = ACNN(kFeatureCount);
        model->to(torch::kCPU);
        torch::optim::Adam optimizer(model->parameters(),
                                     torch::optim::AdamOptions(learningRate)
                                         .weight_decay(weightDecay));
        const long n = long(features.size());
        const int actualBatch = std::max(1, std::min(batchSize, int(features.size())));
        for (int epoch = 0; epoch < epochs; ++epoch) {
            model->train();
            const torch::Tensor permutation = torch::randperm(n, torch::TensorOptions().dtype(torch::kLong));
            for (long start = 0; start < n; start += actualBatch) {
                const long count = std::min<long>(actualBatch, n - start);
                const torch::Tensor index = permutation.narrow(0, start, count);
                const torch::Tensor xb = x.index_select(0, index);
                const torch::Tensor yb = y.index_select(0, index);
                optimizer.zero_grad();
                const torch::Tensor prediction = model->forward(xb);
                const torch::Tensor loss = torch::mse_loss(prediction, yb);
                if (!std::isfinite(loss.item<float>())) {
                    error = QObject::tr("ITL-ACNN 训练出现非有限值，请检查输入与学习率");
                    return false;
                }
                loss.backward();
                torch::nn::utils::clip_grad_norm_(model->parameters(), gradClip);
                optimizer.step();
            }
        }
        model->eval();
        return true;
    } catch (const std::exception& e) {
        error = QObject::tr("ACNN LibTorch 训练失败：%1").arg(QString::fromUtf8(e.what()));
        return false;
    }
}

bool predictAcnn(ACNN& model, const std::vector<std::array<double, kFeatureCount>>& features,
                 const Normalizer& normalizer, std::vector<double>& predictions, QString& error)
{
    try {
        torch::NoGradGuard noGrad;
        const auto normalized = normalizeFeatures(features, normalizer);
        const torch::Tensor x = tensorFromFeatures(normalized).to(torch::kFloat32);
        const torch::Tensor y = model->forward(x).to(torch::kFloat64).view(-1);
        predictions = vectorFromTensor(y);
        for (double& value : predictions)
            value = value * normalizer.stdY + normalizer.meanY;
        return true;
    } catch (const std::exception& e) {
        error = QObject::tr("ACNN LibTorch 推理失败：%1").arg(QString::fromUtf8(e.what()));
        return false;
    }
}

#endif  // MAGLAB_HAS_LIBTORCH

#endif  // MAGLAB_HAS_LIBTORCH

}  // namespace

ITLACNNCompensationController::ITLACNNCompensationController(QObject* parent) : QObject(parent)
{
#ifdef MAGLAB_MODULES_ENABLED
    connect(MagLabPaths::instance(), &MagLabPaths::surveyPathChanged, this,
            [this](const QString& oldPath, const QString& newPath) {
        if (_trainingPath == oldPath) setTrainingPath(newPath);
        if (_targetPath == oldPath) setTargetPath(newPath);
        if (_outputPath == oldPath) {
            _outputPath = newPath;
            emit outputPathChanged();
        }
    });
    connect(this, &ITLACNNCompensationController::busyChanged, this, [this]() {
        MagLabPaths::instance()->setSurveyFilesInUse(this, _busy ? QStringList{_trainingPath, _targetPath} : QStringList{});
    });
#endif
}

bool ITLACNNCompensationController::libtorchAvailable() const
{
#ifdef MAGLAB_HAS_LIBTORCH
    return true;
#else
    return false;
#endif
}

void ITLACNNCompensationController::setTrainingPath(const QString& value)
{
    if (_trainingPath == value)
        return;
    _trainingPath = value;
    emit trainingPathChanged();
}

void ITLACNNCompensationController::setTargetPath(const QString& value)
{
    if (_targetPath == value)
        return;
    _targetPath = value;
    emit targetPathChanged();
}

void ITLACNNCompensationController::setSampleRate(double value)
{
    const double clamped = std::clamp(value, 1.0, 200.0);
    if (qFuzzyCompare(_sampleRate, clamped))
        return;
    _sampleRate = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setCutoff(double value)
{
    const double clamped = std::clamp(value, 0.01, 20.0);
    if (qFuzzyCompare(_cutoff, clamped))
        return;
    _cutoff = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setEpochs(int value)
{
    const int clamped = std::clamp(value, 1, 1000);
    if (_epochs == clamped)
        return;
    _epochs = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setBatchSize(int value)
{
    const int clamped = std::clamp(value, 1, 8192);
    if (_batchSize == clamped)
        return;
    _batchSize = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setLearningRate(double value)
{
    const double clamped = std::clamp(value, 1e-7, 1.0);
    if (qFuzzyCompare(_learningRate, clamped))
        return;
    _learningRate = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setWeightDecay(double value)
{
    const double clamped = std::clamp(value, 0.0, 10.0);
    if (qFuzzyCompare(_weightDecay, clamped))
        return;
    _weightDecay = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::setGradClip(double value)
{
    const double clamped = std::clamp(value, 0.01, 100.0);
    if (qFuzzyCompare(_gradClip, clamped))
        return;
    _gradClip = clamped;
    emit settingsChanged();
}

void ITLACNNCompensationController::_setError(const QString& message)
{
    if (_errorString == message)
        return;
    _errorString = message;
    emit errorStringChanged();
}

void ITLACNNCompensationController::run()
{
    if (_busy) return;
    _setError({});
    if (!_outputPath.isEmpty()) {
        _outputPath.clear();
        emit outputPathChanged();
    }
    _metrics.clear();
    _timeSeries.clear();
    _rawSeries.clear();
    _correctedSeries.clear();
    _sampleCount = 0;
    emit metricsChanged();
    emit seriesChanged();

#ifdef MAGLAB_HAS_LIBTORCH
    _busy = true;
    emit busyChanged();
    try {
        _runItlAcnn();
    } catch (const std::exception& e) {
        _busy = false;
        emit busyChanged();
        _setError(tr("ITL-ACNN 运行失败：%1").arg(QString::fromUtf8(e.what())));
        emit finished(false);
    }
#else
    _setError(tr("当前构建未启用 LibTorch；请使用 -DMAGLAB_LIBTORCH_DIR=... 重新配置。"));
    emit finished(false);
#endif
}

#ifdef MAGLAB_HAS_LIBTORCH
void ITLACNNCompensationController::_runItlAcnn()
{
    const QString trainingPath = _trainingPath.isEmpty() ? _targetPath : _trainingPath;
    const QString targetPath = _targetPath.isEmpty() ? _trainingPath : _targetPath;
    VectorDataset trainingData;
    VectorDataset targetData;
    QString error;
    if (!readVectorDataset(trainingPath, trainingData, error) ||
        !readVectorDataset(targetPath, targetData, error)) {
        _busy = false;
        emit busyChanged();
        _setError(error);
        emit finished(false);
        return;
    }

    Kinematics trainingKinematics;
    Kinematics targetKinematics;
    if (!buildKinematics(trainingData, trainingKinematics, 1.0 / _sampleRate, error) ||
        !buildKinematics(targetData, targetKinematics, 1.0 / _sampleRate, error)) {
        _busy = false;
        emit busyChanged();
        _setError(error);
        emit finished(false);
        return;
    }

    const std::vector<std::array<double, kDesignColumns>> trainingDesign = designMatrix(trainingKinematics);
    const double reference = mean(trainingKinematics.ft);
    std::vector<double> trainingError(trainingKinematics.ft.size());
    for (size_t i = 0; i < trainingError.size(); ++i)
        trainingError[i] = trainingKinematics.ft[i] - reference;

    std::vector<double> coefficients;
    if (!ridgeGcv(trainingDesign, trainingError, coefficients, error)) {
        _busy = false;
        emit busyChanged();
        _setError(error);
        emit finished(false);
        return;
    }

    std::vector<double> trainingComp(trainingKinematics.ft.size());
    for (size_t i = 0; i < trainingComp.size(); ++i) {
        double predicted = 0.0;
        for (int j = 0; j < kDesignColumns; ++j)
            predicted += trainingDesign[i][size_t(j)] * coefficients[size_t(j)];
        trainingComp[i] = trainingKinematics.ft[i] - predicted;
    }

    const std::vector<std::array<double, kFeatureCount>> trainingFeatures =
        nnFeatures(trainingKinematics, trainingComp);
    const double trainingCompMean = mean(trainingComp);
    std::vector<double> trainingTarget(trainingComp.size());
    for (size_t i = 0; i < trainingTarget.size(); ++i)
        trainingTarget[i] = trainingComp[i] - trainingCompMean;

    ACNN model{nullptr};
    Normalizer normalizer;
    if (!trainAcnn(trainingFeatures, trainingTarget, _epochs, _batchSize,
                   _learningRate, _weightDecay, _gradClip,
                   model, normalizer, error)) {
        _busy = false;
        emit busyChanged();
        _setError(error);
        emit finished(false);
        return;
    }

    const std::vector<std::array<double, kDesignColumns>> targetDesign = designMatrix(targetKinematics);
    std::vector<double> targetComp(targetKinematics.ft.size());
    for (size_t i = 0; i < targetComp.size(); ++i) {
        double predicted = 0.0;
        for (int j = 0; j < kDesignColumns; ++j)
            predicted += targetDesign[i][size_t(j)] * coefficients[size_t(j)];
        targetComp[i] = targetKinematics.ft[i] - predicted;
    }
    const auto targetFeatures = nnFeatures(targetKinematics, targetComp);
    std::vector<double> networkPrediction;
    if (!predictAcnn(model, targetFeatures, normalizer, networkPrediction, error)) {
        _busy = false;
        emit busyChanged();
        _setError(error);
        emit finished(false);
        return;
    }
    const std::vector<double> gate = adaptiveGate(targetKinematics.rot);
    std::vector<double> withoutLowpass(targetComp.size());
    for (size_t i = 0; i < withoutLowpass.size(); ++i)
        withoutLowpass[i] = targetComp[i] - networkPrediction[i] * gate[i];
    const std::vector<double> corrected = butterworthFiltfilt(withoutLowpass, _sampleRate, _cutoff);

    const double rawMean = mean(targetKinematics.ft);
    const double correctedMean = mean(corrected);
    double rawSquared = 0.0;
    double correctedSquared = 0.0;
    for (size_t i = 0; i < corrected.size(); ++i) {
        rawSquared += (targetKinematics.ft[i] - rawMean) * (targetKinematics.ft[i] - rawMean);
        correctedSquared += (corrected[i] - correctedMean) * (corrected[i] - correctedMean);
    }
    const double rawRmse = std::sqrt(rawSquared / std::max<size_t>(1, corrected.size()));
    const double correctedRmse = std::sqrt(correctedSquared / std::max<size_t>(1, corrected.size()));

    if (!std::isfinite(rawRmse) || !std::isfinite(correctedRmse)) {
        _setError(tr("ITL-ACNN 补偿结果无效，请检查数据与参数"));
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }

#ifdef MAGLAB_MODULES_ENABLED
    const QString output = MagLabPaths::instance()->compensationFile(targetPath, 1);
#else
    // The standalone compensation CLI keeps results next to its input.
    const QFileInfo info(targetPath);
    const QString output = info.dir().filePath(info.completeBaseName() + QStringLiteral("_ITLACNN.csv"));
#endif
    QSaveFile out(output);
    if (output.isEmpty() || !out.open(QIODevice::WriteOnly | QIODevice::Text)) {
        _busy = false;
        emit busyChanged();
        _setError(tr("无法创建 ITL-ACNN 结果文件"));
        emit finished(false);
        return;
    }
    QTextStream writer(&out);
    writer << targetData.headerLine << QStringLiteral(",ITLACNN(nT)\n");
    for (size_t i = 0; i < targetData.rows.size(); ++i) {
        writer << targetData.rows[i] << QLatin1Char(',') << QString::number(corrected[i], 'f', 6) << QLatin1Char('\n');
    }
    writer.flush();
    if (writer.status() != QTextStream::Ok || !out.commit()) {
        _busy = false;
        emit busyChanged();
        _setError(tr("ITL-ACNN 结果写入失败"));
        emit finished(false);
        return;
    }
    _metrics[QStringLiteral("algorithm")] = QStringLiteral("ITL-ACNN");
    _metrics[QStringLiteral("trainingSamples")] = int(trainingData.fx.size());
    _metrics[QStringLiteral("targetSamples")] = int(targetData.fx.size());
    _metrics[QStringLiteral("skippedRows")] = targetData.inputRows - qsizetype(targetData.rows.size());
    _metrics[QStringLiteral("rawRmse")] = rawRmse;
    _metrics[QStringLiteral("correctedRmse")] = correctedRmse;
    _metrics[QStringLiteral("improvement")] =
        rawRmse > 1e-12 ? (1.0 - correctedRmse / rawRmse) * 100.0 : 0.0;
    _metrics[QStringLiteral("rawMean")] = rawMean;
    _metrics[QStringLiteral("correctedMean")] = correctedMean;
    emit metricsChanged();

    const int stride = std::max(1, int(corrected.size() / 2048));
    for (size_t i = 0; i < corrected.size(); i += size_t(stride)) {
        _timeSeries.append(targetData.rows[i].section(QLatin1Char(','), 0, 0).trimmed());
        appendSample(_rawSeries, targetKinematics.ft[i]);
        appendSample(_correctedSeries, corrected[i]);
    }
    _sampleCount = int(corrected.size());
    emit seriesChanged();

    _outputPath = output;
    emit outputPathChanged();
    _busy = false;
    emit busyChanged();
    emit finished(true);
}
#endif
