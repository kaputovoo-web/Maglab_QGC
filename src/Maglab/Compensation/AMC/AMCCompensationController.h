#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

/// Single-pump scalar compensation controller.
///
/// The numerical model follows the reference AMC/TL-28 implementation:
/// 28 features from the selected scalar pump, fluxgate direction cosines,
/// geographic coordinates and their derivatives, solved by Huber-Ridge IRLS.
class AMCCompensationController : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString trainingPath READ trainingPath WRITE setTrainingPath NOTIFY trainingPathChanged)
    Q_PROPERTY(QString targetPath READ targetPath WRITE setTargetPath NOTIFY targetPathChanged)
    Q_PROPERTY(int pumpIndex READ pumpIndex WRITE setPumpIndex NOTIFY pumpIndexChanged)
    Q_PROPERTY(QString algorithm READ algorithm WRITE setAlgorithm NOTIFY algorithmChanged)
    Q_PROPERTY(double sampleRate READ sampleRate WRITE setSampleRate NOTIFY settingsChanged)
    Q_PROPERTY(double cutoff READ cutoff WRITE setCutoff NOTIFY settingsChanged)
    Q_PROPERTY(double lambda READ lambda WRITE setLambda NOTIFY settingsChanged)
    Q_PROPERTY(int maxIter READ maxIter WRITE setMaxIter NOTIFY settingsChanged)
    Q_PROPERTY(double huberK READ huberK WRITE setHuberK NOTIFY settingsChanged)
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
    explicit AMCCompensationController(QObject* parent = nullptr);

    QString trainingPath() const { return _trainingPath; }
    QString targetPath() const { return _targetPath; }

    int pumpIndex() const { return _pumpIndex; }

    QString algorithm() const { return _algorithm; }

    double sampleRate() const { return _sampleRate; }

    double cutoff() const { return _cutoff; }

    double lambda() const { return _lambda; }
    int maxIter() const { return _maxIter; }
    double huberK() const { return _huberK; }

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
    void setPumpIndex(int value);
    void setAlgorithm(const QString& value);
    void setSampleRate(double value);
    void setCutoff(double value);
    void setLambda(double value);
    void setMaxIter(int value);
    void setHuberK(double value);

    Q_INVOKABLE void run();

signals:
    void trainingPathChanged();
    void targetPathChanged();
    void pumpIndexChanged();
    void algorithmChanged();
    void settingsChanged();
    void busyChanged();
    void outputPathChanged();
    void errorStringChanged();
    void metricsChanged();
    void seriesChanged();
    void finished(bool success);

private:
    void _setError(const QString& message);

    QString _trainingPath;
    QString _targetPath;
    int _pumpIndex = 0;  // 0 = pump 1, 1 = pump 2
    QString _algorithm = QStringLiteral("amc");
    double _sampleRate = 20.0;
    double _cutoff = 1.0;
    double _lambda = 0.10;
    int _maxIter = 50;
    double _huberK = 1.345;
    bool _busy = false;
    QString _outputPath;
    QString _errorString;
    QVariantMap _metrics;
    QVariantMap _figure;
    int _sampleCount = 0;
};
