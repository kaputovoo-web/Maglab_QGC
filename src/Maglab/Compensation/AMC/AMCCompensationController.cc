#include "AMCCompensationController.h"

#include "../CompensationData.h"

#ifdef MAGLAB_MODULES_ENABLED
#include "Common/MagLabPaths.h"
#endif

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTextStream>
#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <vector>

namespace {

constexpr int kFeatureCount = 28;
constexpr double kPi = 3.14159265358979323846;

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
    // Fourth-order Butterworth as two cascaded biquads. The Q values are the
    // standard pole pair values for a 4th-order low-pass prototype.
    const std::array<double, 2> qValues{0.541196100146197, 1.306562964876377};
    // scipy.signal.filtfilt uses a default odd padding of 3*max(len(a),len(b)).
    // Reproduce that boundary treatment so edge samples do not differ from the
    // reference Python model.
    constexpr int pad = 15;
    std::vector<double> padded;
    padded.reserve(input.size() + 2 * pad);
    for (int i = pad; i > 0; --i)
        padded.push_back(2.0 * input.front() - input[size_t(i)]);
    padded.insert(padded.end(), input.begin(), input.end());
    for (int i = 1; i <= pad; ++i)
        padded.push_back(2.0 * input.back() - input[input.size() - 1 - size_t(i)]);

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
    return std::vector<double>(forward.begin() + pad, forward.end() - pad);
}

std::vector<double> gradient(const std::vector<double>& x, double dt)
{
    std::vector<double> g(x.size(), 0.0);
    if (x.size() < 2)
        return g;
    const double inv2dt = 1.0 / (2.0 * dt);
    g.front() = (x[1] - x[0]) / dt;
    g.back() = (x.back() - x[x.size() - 2]) / dt;
    for (size_t i = 1; i + 1 < x.size(); ++i) {
        g[i] = (x[i + 1] - x[i - 1]) * inv2dt;
    }
    return g;
}

bool solveLinearSystem(std::array<std::array<double, kFeatureCount>, kFeatureCount> a,
                       std::array<double, kFeatureCount> b, std::array<double, kFeatureCount>& x)
{
    for (int col = 0; col < kFeatureCount; ++col) {
        int pivot = col;
        double best = std::abs(a[col][col]);
        for (int row = col + 1; row < kFeatureCount; ++row) {
            if (std::abs(a[row][col]) > best) {
                best = std::abs(a[row][col]);
                pivot = row;
            }
        }
        if (best < 1e-12)
            return false;
        if (pivot != col) {
            std::swap(a[pivot], a[col]);
            std::swap(b[pivot], b[col]);
        }
        const double diag = a[col][col];
        for (int row = col + 1; row < kFeatureCount; ++row) {
            const double factor = a[row][col] / diag;
            if (factor == 0.0)
                continue;
            for (int k = col; k < kFeatureCount; ++k)
                a[row][k] -= factor * a[col][k];
            b[row] -= factor * b[col];
        }
    }
    for (int row = kFeatureCount - 1; row >= 0; --row) {
        double sum = b[row];
        for (int col = row + 1; col < kFeatureCount; ++col)
            sum -= a[row][col] * x[col];
        x[row] = sum / a[row][row];
    }
    return true;
}

void buildFeatureRow(const std::vector<double>& l, const std::vector<double>& m, const std::vector<double>& n,
                     const std::vector<double>& dl, const std::vector<double>& dm, const std::vector<double>& dn,
                     const std::vector<double>& lonN, const std::vector<double>& latN,
                     const std::vector<double>& heightN, const std::vector<double>& dLonN,
                     const std::vector<double>& dLatN, size_t k, std::array<double, kFeatureCount>& row)
{
    row[0] = l[k];
    row[1] = m[k];
    row[2] = n[k];
    row[3] = l[k] * l[k];
    row[4] = m[k] * m[k];
    row[5] = l[k] * m[k];
    row[6] = l[k] * n[k];
    row[7] = m[k] * n[k];
    row[8] = l[k] * dl[k];
    row[9] = l[k] * dm[k];
    row[10] = l[k] * dn[k];
    row[11] = m[k] * dl[k];
    row[12] = m[k] * dm[k];
    row[13] = m[k] * dn[k];
    row[14] = n[k] * dl[k];
    row[15] = n[k] * dm[k];
    row[16] = lonN[k];
    row[17] = latN[k];
    row[18] = heightN[k];
    row[19] = lonN[k] * heightN[k];
    row[20] = latN[k] * heightN[k];
    row[21] = latN[k] * lonN[k];
    row[22] = heightN[k] * heightN[k];
    row[23] = lonN[k] * lonN[k];
    row[24] = n[k] * heightN[k];
    row[25] = latN[k] * latN[k];
    row[26] = dLonN[k];
    row[27] = dLatN[k];
}

bool huberRidge(const std::vector<std::array<double, kFeatureCount>>& x,
                const std::vector<double>& target, double k, double lambda, int maxIter,
                std::array<double, kFeatureCount>& beta)
{
    const double tol = 1e-6;
    for (int iter = 0; iter < maxIter; ++iter) {
        std::array<std::array<double, kFeatureCount>, kFeatureCount> matrix{};
        std::array<double, kFeatureCount> rhs{};
        for (int j = 0; j < kFeatureCount; ++j)
            matrix[j][j] = lambda;
        for (size_t i = 0; i < x.size(); ++i) {
            double residual = target[i];
            for (int j = 0; j < kFeatureCount; ++j)
                residual -= x[i][j] * beta[j];
            const double w = std::abs(residual) > k ? k / std::abs(residual) : 1.0;
            for (int r = 0; r < kFeatureCount; ++r) {
                const double wv = w * x[i][r];
                rhs[r] += wv * target[i];
                for (int c = 0; c < kFeatureCount; ++c)
                    matrix[r][c] += wv * x[i][c];
            }
        }
        std::array<double, kFeatureCount> next{};
        if (!solveLinearSystem(matrix, rhs, next))
            return false;
        double delta = 0.0;
        for (int j = 0; j < kFeatureCount; ++j)
            delta += std::abs(next[j] - beta[j]);
        beta = next;
        if (delta < tol)
            break;
    }
    return true;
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

struct Dataset
{
    QString headerLine;
    QStringList headers;
    std::vector<double> b, fx, fy, fz, lon, lat, height;
    std::vector<QString> rows;
    qsizetype inputRows = 0;
};

bool readDataset(const QString& path, int pumpIndex, Dataset& data, QString& error)
{
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        error = QObject::tr("无法读取数据文件：%1").arg(path);
        return false;
    }
    QTextStream stream(&file);
    data.headerLine = stream.readLine().trimmed();
    if (data.headerLine.startsWith(QChar(0xFEFF))) data.headerLine.remove(0, 1);
    data.headers = data.headerLine.split(QLatin1Char(','));
    const int pumpColumn = findColumn(
        data.headers, pumpIndex == 1
                          ? QStringList{QStringLiteral("光泵2"), QStringLiteral("pump2"), QStringLiteral("scalar2")}
                          : QStringList{QStringLiteral("光泵1"), QStringLiteral("pump1"), QStringLiteral("scalar1")});
    const int fxColumn = findColumn(data.headers, {QStringLiteral("磁通门X"), QStringLiteral("fg1x"), QStringLiteral("fluxgate_x")});
    const int fyColumn = findColumn(data.headers, {QStringLiteral("磁通门Y"), QStringLiteral("fg1y"), QStringLiteral("fluxgate_y")});
    const int fzColumn = findColumn(data.headers, {QStringLiteral("磁通门Z"), QStringLiteral("fg1z"), QStringLiteral("fluxgate_z")});
    const int heightColumn = findColumn(data.headers, {QStringLiteral("海拔高度"), QStringLiteral("高度"), QStringLiteral("altitude")});
    if (pumpColumn < 0 || fxColumn < 0 || fyColumn < 0 || fzColumn < 0 || heightColumn < 0) {
        error = QObject::tr("数据缺少光泵、磁通门 X/Y/Z 或高度列：%1").arg(path);
        return false;
    }
    while (!stream.atEnd()) {
        const QString line = stream.readLine();
        if (line.trimmed().isEmpty()) continue;
        ++data.inputRows;
        const auto fields = CompensationData::readRow(line, data.headers.size());
        if (fields.size() <= std::max({pumpColumn, fxColumn, fyColumn, fzColumn, heightColumn, 2})) continue;
        bool okLon = false, okLat = false, ok = false;
        const double lonValue = fields.at(1).trimmed().toDouble(&okLon);
        const double latValue = fields.at(2).trimmed().toDouble(&okLat);
        const double bValue = fields.at(pumpColumn).trimmed().toDouble(&ok);
        if (!okLon || !okLat || !ok || !std::isfinite(lonValue) || !std::isfinite(latValue) || !std::isfinite(bValue)) continue;
        const double heightValue = fields.at(heightColumn).trimmed().toDouble(&ok);
        if (!ok || !std::isfinite(heightValue)) continue;
        double fx, fy, fz;
        if (!CompensationData::number(fields.at(fxColumn), fx)
            || !CompensationData::number(fields.at(fyColumn), fy)
            || !CompensationData::number(fields.at(fzColumn), fz)) continue;
        data.b.push_back(bValue);
        data.fx.push_back(fx);
        data.fy.push_back(fy);
        data.fz.push_back(fz);
        data.lon.push_back(lonValue);
        data.lat.push_back(latValue);
        data.height.push_back(heightValue);
        data.rows.push_back(fields.join(QLatin1Char(',')));
    }
    if (data.b.size() < 32) {
        error = QObject::tr("有效数据点不足（至少 32 点）：%1").arg(path);
        return false;
    }
    return true;
}

void appendSample(QVariantList& list, double value)
{
    list.append(value);
}

}  // namespace

AMCCompensationController::AMCCompensationController(QObject* parent) : QObject(parent)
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
    connect(this, &AMCCompensationController::busyChanged, this, [this]() {
        MagLabPaths::instance()->setSurveyFilesInUse(this, _busy ? QStringList{_trainingPath, _targetPath} : QStringList{});
    });
#endif
}

void AMCCompensationController::setTrainingPath(const QString& value)
{
    if (_trainingPath == value) return;
    _trainingPath = value;
    emit trainingPathChanged();
}

void AMCCompensationController::setTargetPath(const QString& value)
{
    if (_targetPath == value) return;
    _targetPath = value;
    emit targetPathChanged();
}

void AMCCompensationController::setPumpIndex(int value)
{
    const int clamped = value == 1 ? 1 : 0;
    if (_pumpIndex == clamped)
        return;
    _pumpIndex = clamped;
    emit pumpIndexChanged();
}

void AMCCompensationController::setAlgorithm(const QString& value)
{
    const QString normalized = value.trimmed().toLower();
    if (_algorithm == normalized) return;
    _algorithm = normalized;
    emit algorithmChanged();
}

void AMCCompensationController::setSampleRate(double value)
{
    const double clamped = std::clamp(value, 1.0, 200.0);
    if (qFuzzyCompare(_sampleRate, clamped))
        return;
    _sampleRate = clamped;
    emit settingsChanged();
}

void AMCCompensationController::setCutoff(double value)
{
    const double clamped = std::clamp(value, 0.01, 20.0);
    if (qFuzzyCompare(_cutoff, clamped))
        return;
    _cutoff = clamped;
    emit settingsChanged();
}

void AMCCompensationController::setLambda(double value)
{
    const double clamped = std::clamp(value, 0.0, 1000.0);
    if (qFuzzyCompare(_lambda, clamped))
        return;
    _lambda = clamped;
    emit settingsChanged();
}

void AMCCompensationController::setMaxIter(int value)
{
    const int clamped = std::clamp(value, 1, 500);
    if (_maxIter == clamped)
        return;
    _maxIter = clamped;
    emit settingsChanged();
}

void AMCCompensationController::setHuberK(double value)
{
    const double clamped = std::clamp(value, 0.1, 20.0);
    if (qFuzzyCompare(_huberK, clamped))
        return;
    _huberK = clamped;
    emit settingsChanged();
}

void AMCCompensationController::_setError(const QString& message)
{
    if (_errorString == message)
        return;
    _errorString = message;
    emit errorStringChanged();
}

void AMCCompensationController::run()
{
    if (_busy) return;
    _setError({});
    if (!_outputPath.isEmpty()) {
        _outputPath.clear();
        emit outputPathChanged();
    }
    if (_algorithm != QStringLiteral("amc") && _algorithm != QStringLiteral("tl28")) {
        _setError(tr("不支持的补偿算法：%1").arg(_algorithm));
        emit finished(false);
        return;
    }
    _metrics.clear();
    _timeSeries.clear();
    _rawSeries.clear();
    _correctedSeries.clear();
    _sampleCount = 0;
    emit metricsChanged();
    emit seriesChanged();
    _busy = true;
    emit busyChanged();

    const QString trainingPath = _trainingPath.isEmpty() ? _targetPath : _trainingPath;
    const QString targetPath = _targetPath.isEmpty() ? _trainingPath : _targetPath;
    Dataset training;
    Dataset target;
    QString error;
    if (!readDataset(trainingPath, _pumpIndex, training, error) ||
        !readDataset(targetPath, _pumpIndex, target, error)) {
        _setError(error);
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }

    const double fs = _sampleRate;
    const double dt = 1.0 / fs;
    auto mean = [](const std::vector<double>& v) {
        double sum = 0.0;
        for (double x : v) sum += x;
        return sum / std::max<size_t>(1, v.size());
    };
    auto stddev = [&mean](const std::vector<double>& v) {
        const double mu = mean(v);
        double sum = 0.0;
        for (double x : v) sum += (x - mu) * (x - mu);
        return std::sqrt(sum / std::max<size_t>(1, v.size()));
    };

    // Train the AMC/TL-28 coefficients on the training dataset.
    const std::vector<double> tfx = butterworthFiltfilt(training.fx, fs, _cutoff);
    const std::vector<double> tfy = butterworthFiltfilt(training.fy, fs, _cutoff);
    const std::vector<double> tfz = butterworthFiltfilt(training.fz, fs, _cutoff);
    std::vector<double> tl(training.b.size()), tm(training.b.size()), tn(training.b.size());
    for (size_t i = 0; i < training.b.size(); ++i) {
        const double fm = std::max(1e-6, std::sqrt(tfx[i] * tfx[i] + tfy[i] * tfy[i] + tfz[i] * tfz[i]));
        tl[i] = tfx[i] / fm; tm[i] = tfy[i] / fm; tn[i] = tfz[i] / fm;
    }
    const std::vector<double> tdl = gradient(tl, dt);
    const std::vector<double> tdm = gradient(tm, dt);
    const std::vector<double> tdn = gradient(tn, dt);
    const double lonMean = mean(training.lon);
    const double latMean = mean(training.lat);
    const double heightMean = mean(training.height);
    const double lonStd = std::max(1e-6, stddev(training.lon));
    const double latStd = std::max(1e-6, stddev(training.lat));
    const double heightStd = std::max(1e-6, stddev(training.height));
    std::vector<double> tlonN(training.b.size()), tlatN(training.b.size()), theightN(training.b.size());
    for (size_t i = 0; i < training.b.size(); ++i) {
        tlonN[i] = (training.lon[i] - lonMean) / lonStd;
        tlatN[i] = (training.lat[i] - latMean) / latStd;
        theightN[i] = (training.height[i] - heightMean) / heightStd;
    }
    const std::vector<double> tdLonN = butterworthFiltfilt(gradient(tlonN, dt), fs, _cutoff);
    const std::vector<double> tdLatN = butterworthFiltfilt(gradient(tlatN, dt), fs, _cutoff);
    std::vector<std::array<double, kFeatureCount>> trainingFeatures(training.b.size());
    for (size_t i = 0; i < training.b.size(); ++i) {
        buildFeatureRow(tl, tm, tn, tdl, tdm, tdn, tlonN, tlatN, theightN,
                        tdLonN, tdLatN, i, trainingFeatures[i]);
    }
    const double trainingMean = mean(training.b);
    std::vector<double> trainingTarget(training.b.size());
    for (size_t i = 0; i < training.b.size(); ++i) trainingTarget[i] = training.b[i] - trainingMean;
    std::array<double, kFeatureCount> beta{};
    if (!huberRidge(trainingFeatures, trainingTarget, _huberK, _lambda, _maxIter, beta)) {
        _setError(tr("AMC 求解失败，请检查训练数据或增大 λ"));
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }

    // Apply the training coefficients to the target dataset. The target uses
    // the training means/std and the same low-pass parameters.
    const std::vector<double> pfx = butterworthFiltfilt(target.fx, fs, _cutoff);
    const std::vector<double> pfy = butterworthFiltfilt(target.fy, fs, _cutoff);
    const std::vector<double> pfz = butterworthFiltfilt(target.fz, fs, _cutoff);
    std::vector<double> pl(target.b.size()), pm(target.b.size()), pn(target.b.size());
    for (size_t i = 0; i < target.b.size(); ++i) {
        const double fm = std::max(1e-6, std::sqrt(pfx[i] * pfx[i] + pfy[i] * pfy[i] + pfz[i] * pfz[i]));
        pl[i] = pfx[i] / fm; pm[i] = pfy[i] / fm; pn[i] = pfz[i] / fm;
    }
    const std::vector<double> pdl = gradient(pl, dt);
    const std::vector<double> pdm = gradient(pm, dt);
    const std::vector<double> pdn = gradient(pn, dt);
    std::vector<double> plonN(target.b.size()), platN(target.b.size()), pheightN(target.b.size());
    for (size_t i = 0; i < target.b.size(); ++i) {
        plonN[i] = (target.lon[i] - lonMean) / lonStd;
        platN[i] = (target.lat[i] - latMean) / latStd;
        pheightN[i] = (target.height[i] - heightMean) / heightStd;
    }
    const std::vector<double> pdLonN = butterworthFiltfilt(gradient(plonN, dt), fs, _cutoff);
    const std::vector<double> pdLatN = butterworthFiltfilt(gradient(platN, dt), fs, _cutoff);
    std::vector<std::array<double, kFeatureCount>> targetFeatures(target.b.size());
    for (size_t i = 0; i < target.b.size(); ++i) {
        buildFeatureRow(pl, pm, pn, pdl, pdm, pdn, plonN, platN, pheightN,
                        pdLonN, pdLatN, i, targetFeatures[i]);
    }

    std::vector<double> corrected(target.b.size());
    for (size_t i = 0; i < target.b.size(); ++i) {
        double predicted = 0.0;
        for (int j = 0; j < kFeatureCount; ++j) predicted += targetFeatures[i][j] * beta[j];
        corrected[i] = target.b[i] - predicted;
    }

    const double rawMean = mean(target.b), corrMean = mean(corrected);
    double rawSq = 0.0, corrSq = 0.0;
    for (size_t i = 0; i < target.b.size(); ++i) {
        rawSq += (target.b[i] - rawMean) * (target.b[i] - rawMean);
        corrSq += (corrected[i] - corrMean) * (corrected[i] - corrMean);
    }
    const double rawRmse = std::sqrt(rawSq / target.b.size());
    const double corrRmse = std::sqrt(corrSq / target.b.size());
    if (!std::isfinite(rawRmse) || !std::isfinite(corrRmse)) {
        _setError(tr("AMC 补偿结果无效，请检查数据与参数"));
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }

#ifdef MAGLAB_MODULES_ENABLED
    const QString output = MagLabPaths::instance()->compensationFile(targetPath, 0);
#else
    // The standalone compensation CLI keeps results next to its input.
    const QFileInfo info(targetPath);
    const QString output = info.dir().filePath(info.completeBaseName() + QStringLiteral("_AMC.csv"));
#endif
    QSaveFile out(output);
    if (output.isEmpty() || !out.open(QIODevice::WriteOnly | QIODevice::Text)) {
        _setError(tr("无法创建 AMC 结果文件"));
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }
    QTextStream writer(&out);
    writer << target.headerLine << QStringLiteral(",AMC(nT)\n");
    for (size_t i = 0; i < target.rows.size(); ++i) {
        writer << target.rows[i] << QLatin1Char(',') << QString::number(corrected[i], 'f', 6) << QLatin1Char('\n');
    }
    writer.flush();
    if (writer.status() != QTextStream::Ok || !out.commit()) {
        _setError(tr("AMC 结果写入失败"));
        _busy = false;
        emit busyChanged();
        emit finished(false);
        return;
    }
    _metrics[QStringLiteral("pump")] = _pumpIndex + 1;
    _metrics[QStringLiteral("algorithm")] = QStringLiteral("AMC");
    _metrics[QStringLiteral("trainingSamples")] = int(training.b.size());
    _metrics[QStringLiteral("targetSamples")] = int(target.b.size());
    _metrics[QStringLiteral("skippedRows")] = target.inputRows - qsizetype(target.rows.size());
    _metrics[QStringLiteral("rawRmse")] = rawRmse;
    _metrics[QStringLiteral("correctedRmse")] = corrRmse;
    _metrics[QStringLiteral("improvement")] = rawRmse > 1e-12 ? (1.0 - corrRmse / rawRmse) * 100.0 : 0.0;
    _metrics[QStringLiteral("rawMean")] = rawMean;
    _metrics[QStringLiteral("correctedMean")] = corrMean;
    emit metricsChanged();

    const int stride = std::max(1, int(target.b.size() / 2048));
    for (size_t i = 0; i < target.b.size(); i += size_t(stride)) {
        _timeSeries.append(target.rows[i].section(QLatin1Char(','), 0, 0).trimmed());
        appendSample(_rawSeries, target.b[i]);
        appendSample(_correctedSeries, corrected[i]);
    }
    _sampleCount = int(target.b.size());
    emit seriesChanged();

    _outputPath = output;
    emit outputPathChanged();
    _busy = false;
    emit busyChanged();
    emit finished(true);
}
