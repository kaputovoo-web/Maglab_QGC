#pragma once

#include <QObject>
#include <QFutureWatcher>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <limits>

struct YoloDetectionResult;

/// YOLO target detection for the photo-overlay workspace.
///
/// The model must be a TorchScript export of the Ultralytics checkpoint
/// (for example yolo11m-5000.torchscript). Inference runs on the CPU through
/// LibTorch and returns boxes in the original photo pixel coordinate system;
/// the QML page converts those pixels to latitude/longitude through the
/// existing photo camera model.
class YoloDetectionController : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString dataPath READ dataPath WRITE setDataPath NOTIFY dataPathChanged)
    Q_PROPERTY(QString imagePath READ imagePath WRITE setImagePath NOTIFY imagePathChanged)
    Q_PROPERTY(QString modelPath READ modelPath WRITE setModelPath NOTIFY modelPathChanged)
    Q_PROPERTY(double mapMinLon READ mapMinLon WRITE setMapMinLon NOTIFY mapBoundsChanged)
    Q_PROPERTY(double mapMaxLon READ mapMaxLon WRITE setMapMaxLon NOTIFY mapBoundsChanged)
    Q_PROPERTY(double mapMinLat READ mapMinLat WRITE setMapMinLat NOTIFY mapBoundsChanged)
    Q_PROPERTY(double mapMaxLat READ mapMaxLat WRITE setMapMaxLat NOTIFY mapBoundsChanged)
    Q_PROPERTY(double confidence READ confidence WRITE setConfidence NOTIFY settingsChanged)
    Q_PROPERTY(int displayLimit READ displayLimit WRITE setDisplayLimit NOTIFY settingsChanged)
    Q_PROPERTY(double iouThreshold READ iouThreshold WRITE setIouThreshold NOTIFY settingsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)
    Q_PROPERTY(QVariantList detections READ detections NOTIFY detectionsChanged)
    Q_PROPERTY(bool libtorchAvailable READ libtorchAvailable CONSTANT)

public:
    explicit YoloDetectionController(QObject* parent = nullptr);
    ~YoloDetectionController() override;

    QString dataPath() const { return _dataPath; }
    QString imagePath() const { return _imagePath; }
    QString modelPath() const { return _modelPath; }
    double mapMinLon() const { return _mapMinLon; }
    double mapMaxLon() const { return _mapMaxLon; }
    double mapMinLat() const { return _mapMinLat; }
    double mapMaxLat() const { return _mapMaxLat; }
    double confidence() const { return _confidence; }
    int displayLimit() const { return _displayLimit; }
    double iouThreshold() const { return _iouThreshold; }
    bool busy() const { return _busy; }
    QString errorString() const { return _errorString; }
    QVariantList detections() const { return _detections; }
    bool libtorchAvailable() const;

    void setDataPath(const QString& value);
    void setImagePath(const QString& value);
    void setModelPath(const QString& value);
    void setMapMinLon(double value);
    void setMapMaxLon(double value);
    void setMapMinLat(double value);
    void setMapMaxLat(double value);
    void setConfidence(double value);
    void setDisplayLimit(int value);
    void setIouThreshold(double value);

    Q_INVOKABLE QString suggestedModelPath() const;
    Q_INVOKABLE void run();
    Q_INVOKABLE void runForRecording(const QString& path);
    Q_INVOKABLE void runForData(const QString& dataPath);
    Q_INVOKABLE void clear();

signals:
    void dataPathChanged();
    void imagePathChanged();
    void modelPathChanged();
    void mapBoundsChanged();
    void settingsChanged();
    void busyChanged();
    void errorStringChanged();
    void detectionsChanged();
    void finished(bool success);

private slots:
    void _onFinished();

private:
    void _filterDetections();
    void _run(bool recording);
    void _setError(const QString& message);

    QString _dataPath;
    QString _imagePath;
    QString _modelPath;
    double _mapMinLon = std::numeric_limits<double>::quiet_NaN();
    double _mapMaxLon = std::numeric_limits<double>::quiet_NaN();
    double _mapMinLat = std::numeric_limits<double>::quiet_NaN();
    double _mapMaxLat = std::numeric_limits<double>::quiet_NaN();
    double _confidence = 0.50;
    double _iouThreshold = 0.20;
    int _displayLimit = 0;
    bool _discardPending = false;
    bool _busy = false;
    QVariantList _candidates;
    QString _errorString;
    QVariantList _detections;
    QFutureWatcher<YoloDetectionResult>* _watcher = nullptr;
};
