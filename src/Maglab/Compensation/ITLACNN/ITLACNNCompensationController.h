#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

/// Vector aeromagnetic compensation using the ITL + ACNN reference model.
///
/// ITL estimates a Tolles-Lawson-style linear model from the three fluxgate
/// axes.  A small fully-connected network then learns the residual that the
/// linear model cannot explain.  The network and the ridge/GCV solve run on
/// the CPU through LibTorch; the rest of the processing (Savitzky-Golay
/// derivatives, adaptive gate and zero-phase low-pass) is pure C++.
class ITLACNNCompensationController : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString trainingPath READ trainingPath WRITE setTrainingPath NOTIFY trainingPathChanged)
    Q_PROPERTY(QString targetPath READ targetPath WRITE setTargetPath NOTIFY targetPathChanged)
    Q_PROPERTY(double sampleRate READ sampleRate WRITE setSampleRate NOTIFY settingsChanged)
    Q_PROPERTY(double cutoff READ cutoff WRITE setCutoff NOTIFY settingsChanged)
    Q_PROPERTY(int epochs READ epochs WRITE setEpochs NOTIFY settingsChanged)
    Q_PROPERTY(int batchSize READ batchSize WRITE setBatchSize NOTIFY settingsChanged)
    Q_PROPERTY(double learningRate READ learningRate WRITE setLearningRate NOTIFY settingsChanged)
    Q_PROPERTY(double weightDecay READ weightDecay WRITE setWeightDecay NOTIFY settingsChanged)
    Q_PROPERTY(double gradClip READ gradClip WRITE setGradClip NOTIFY settingsChanged)
    Q_PROPERTY(bool libtorchAvailable READ libtorchAvailable CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString outputPath READ outputPath NOTIFY outputPathChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)
    Q_PROPERTY(QVariantMap metrics READ metrics NOTIFY metricsChanged)
    Q_PROPERTY(QVariantMap figure READ figure NOTIFY seriesChanged)
    Q_PROPERTY(QVariantList timeSeries READ timeSeries NOTIFY seriesChanged)
    Q_PROPERTY(QVariantList rawSeries READ rawSeries NOTIFY seriesChanged)
    Q_PROPERTY(QVariantList correctedSeries READ correctedSeries NOTIFY seriesChanged)
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY seriesChanged)

public:
    explicit ITLACNNCompensationController(QObject* parent = nullptr);

    QString trainingPath() const { return _trainingPath; }
    QString targetPath() const { return _targetPath; }
    double sampleRate() const { return _sampleRate; }
    double cutoff() const { return _cutoff; }
    int epochs() const { return _epochs; }
    int batchSize() const { return _batchSize; }
    double learningRate() const { return _learningRate; }
    double weightDecay() const { return _weightDecay; }
    double gradClip() const { return _gradClip; }
    bool libtorchAvailable() const;
    bool busy() const { return _busy; }
    QString outputPath() const { return _outputPath; }
    QString errorString() const { return _errorString; }
    QVariantMap metrics() const { return _metrics; }
    QVariantMap figure() const { return _figure; }
    QVariantList timeSeries() const { return _figure.value(QStringLiteral("time")).toList(); }
    QVariantList rawSeries() const { return _figure.value(QStringLiteral("values")).toList(); }
    QVariantList correctedSeries() const { return _figure.value(QStringLiteral("corrected")).toList(); }
    int sampleCount() const { return _sampleCount; }

    void setTrainingPath(const QString& value);
    void setTargetPath(const QString& value);
    void setSampleRate(double value);
    void setCutoff(double value);
    void setEpochs(int value);
    void setBatchSize(int value);
    void setLearningRate(double value);
    void setWeightDecay(double value);
    void setGradClip(double value);

    Q_INVOKABLE void run();

signals:
    void trainingPathChanged();
    void targetPathChanged();
    void settingsChanged();
    void busyChanged();
    void outputPathChanged();
    void errorStringChanged();
    void metricsChanged();
    void seriesChanged();
    void finished(bool success);

private:
    void _setError(const QString& message);
    void _runItlAcnn();

    QString _trainingPath;
    QString _targetPath;
    double _sampleRate = 20.0;
    double _cutoff = 1.0;
    int _epochs = 50;
    int _batchSize = 256;
    double _learningRate = 1e-3;
    double _weightDecay = 0.05;
    double _gradClip = 1.0;
    bool _busy = false;
    QString _outputPath;
    QString _errorString;
    QVariantMap _metrics;
    QVariantMap _figure;
    int _sampleCount = 0;
};
