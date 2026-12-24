#include "MagSurveySettings.h"
#include "Common/MagLabPaths.h"

#include <QCoreApplication>

MagSurveySettings* MagSurveySettings::instance()
{
    static MagSurveySettings settings;
    return &settings;
}

MagSurveySettings::MagSurveySettings(QObject* parent)
    : QObject(parent)
    , _settings(QSettings::IniFormat, QSettings::UserScope,
                QCoreApplication::organizationName(), QCoreApplication::applicationName())
{
    _load();
}

void MagSurveySettings::_load()
{
    _settings.beginGroup(QStringLiteral("MagLab/Survey"));
    _mode = qBound(0, _settings.value(QStringLiteral("mode"), _mode).toInt(), 1);
    _scalarProtocol = _settings.value(QStringLiteral("scalarProtocol"), int(Ascii)).toInt() == FusionBinary
            ? FusionBinary : Ascii;
    _transport = qBound(0, _settings.value(QStringLiteral("transport"), _transport).toInt(), 2);
    _localAddress = _settings.value(QStringLiteral("localAddress"), _localAddress).toString();
    _localPort = qBound(1, _settings.value(QStringLiteral("localPort"), _localPort).toInt(), 65535);
    _remoteAddress = _settings.value(QStringLiteral("remoteAddress"), _remoteAddress).toString();
    _remotePort = qBound(1, _settings.value(QStringLiteral("remotePort"), _remotePort).toInt(), 65535);
    _requestIntervalMs = qBound(100, _settings.value(QStringLiteral("requestIntervalMs"), _requestIntervalMs).toInt(), 60000);
    // Scalar installations historically do not send F8; keep that behavior
    // unless the user explicitly enables the optional scalar heartbeat.
    _heartbeatEnabled = _settings.value(QStringLiteral("heartbeatEnabled"), _mode == Vector).toBool();
    _autoCollect = _settings.value(QStringLiteral("autoCollect"), _autoCollect).toBool();
    _autoSave = _settings.value(QStringLiteral("autoSave"), _autoSave).toBool();
    _taskPrefix = _settings.value(QStringLiteral("taskPrefix")).toString();
    _autoNumberTasks = _settings.value(QStringLiteral("autoNumberTasks"), false).toBool()
            && MagLabPaths::validTaskPrefix(_taskPrefix);
    _magMapInterpolation = _settings.value(QStringLiteral("magMapInterpolation"), _magMapInterpolation).toString();
    if (_magMapInterpolation != QStringLiteral("tri") &&
        _magMapInterpolation != QStringLiteral("linear") &&
        _magMapInterpolation != QStringLiteral("nearest") &&
        _magMapInterpolation != QStringLiteral("cubic") &&
        _magMapInterpolation != QStringLiteral("rbf")) {
        _magMapInterpolation = QStringLiteral("tri");
    }
    _magMapLevels = qBound(8, _settings.value(QStringLiteral("magMapLevels"), _magMapLevels).toInt(), 128);
    _magMapGridSize = qBound(64, _settings.value(QStringLiteral("magMapGridSize"), _magMapGridSize).toInt(), 512);
    _photoAttitudeMode = _settings.value(QStringLiteral("photoAttitudeMode"), _photoAttitudeMode).toString();
    if (_photoAttitudeMode != QStringLiteral("full")) _photoAttitudeMode = QStringLiteral("yaw");
    _photoHfov = qBound(1.0, _settings.value(QStringLiteral("photoHfov"), _photoHfov).toDouble(), 179.0);
    _photoVfov = qBound(1.0, _settings.value(QStringLiteral("photoVfov"), _photoVfov).toDouble(), 179.0);
    _photoMagMin = _settings.value(QStringLiteral("photoMagMin"), _photoMagMin).toString().trimmed();
    _photoMagMax = _settings.value(QStringLiteral("photoMagMax"), _photoMagMax).toString().trimmed();
    const bool explicitPorts = _settings.value(QStringLiteral("portsConfigured"), false).toBool();
    _settings.endGroup();

    // Do not reinterpret explicitly configured asymmetric endpoints on restart.
    if (explicitPorts) return;
    // Migrate the old shared default remotePort=13551 for scalar installs.
    if (_mode == Scalar && _localPort == 14551 && _remotePort == 13551) {
        _remotePort = 14551;
        _save(QStringLiteral("remotePort"), _remotePort);
    } else if (_mode == Vector && _localPort == 13551 && _remotePort == 14551) {
        _remotePort = 13551;
        _save(QStringLiteral("remotePort"), _remotePort);
    }
}

void MagSurveySettings::_save(const QString& key, const QVariant& value)
{
    _settings.beginGroup(QStringLiteral("MagLab/Survey"));
    _settings.setValue(key, value);
    _settings.endGroup();
    _settings.sync();
}

bool MagSurveySettings::applyTaskNaming(bool enabled, const QString& prefix)
{
    QString value = prefix.trimmed().normalized(QString::NormalizationForm_C);
    if (!MagLabPaths::validTaskPrefix(value)) {
        if (enabled) return false;
        value.clear();
    }
    if (enabled == _autoNumberTasks && value == _taskPrefix) return true;
    _settings.beginGroup(QStringLiteral("MagLab/Survey"));
    _settings.setValue(QStringLiteral("taskPrefix"), value);
    _settings.setValue(QStringLiteral("autoNumberTasks"), enabled);
    _settings.endGroup();
    _settings.sync();
    if (_settings.status() != QSettings::NoError) return false;
    _autoNumberTasks = enabled;
    _taskPrefix = value;
    // Naming changes must not reconnect the receiver or trigger auto-save.
    emit taskNamingChanged();
    return true;
}

void MagSurveySettings::setMode(int value)
{
    value = qBound(0, value, 1);
    if (_mode == value) return;
    _mode = value;
    _save(QStringLiteral("mode"), value);
    // Follow the legacy default ports when the user has not chosen custom ones.
    // Scalar keeps the historical 14551; Vector uses 13551.
    if (_mode == Vector) {
        if (_localPort == 14551) {
            setLocalPort(13551);
        }
        if (_remotePort == 14551) {
            setRemotePort(13551);
        }
    } else {
        if (_localPort == 13551) {
            setLocalPort(14551);
        }
        if (_remotePort == 13551) {
            setRemotePort(14551);
        }
    }
    emit modeChanged();
    emit configurationChanged();
}

void MagSurveySettings::setTransport(int value)
{
    value = qBound(0, value, 2);
    if (_transport == value) return;
    _transport = value;
    _save(QStringLiteral("transport"), value);
    emit transportChanged();
    emit configurationChanged();
}

void MagSurveySettings::setLocalAddress(const QString& value)
{
    if (_localAddress == value) return;
    _localAddress = value;
    _save(QStringLiteral("localAddress"), value);
    emit localAddressChanged();
    emit configurationChanged();
}

void MagSurveySettings::setLocalPort(int value)
{
    value = qBound(1, value, 65535);
    if (_localPort == value) return;
    _localPort = value;
    _save(QStringLiteral("localPort"), value);
    emit localPortChanged();
    emit configurationChanged();
}

void MagSurveySettings::setRemoteAddress(const QString& value)
{
    if (_remoteAddress == value) return;
    _remoteAddress = value;
    _save(QStringLiteral("remoteAddress"), value);
    emit remoteAddressChanged();
    emit configurationChanged();
}

void MagSurveySettings::setRemotePort(int value)
{
    value = qBound(1, value, 65535);
    if (_remotePort == value) return;
    _remotePort = value;
    _save(QStringLiteral("remotePort"), value);
    emit remotePortChanged();
    emit configurationChanged();
}

void MagSurveySettings::setRequestIntervalMs(int value)
{
    value = qBound(100, value, 60000);
    if (_requestIntervalMs == value) return;
    _requestIntervalMs = value;
    _save(QStringLiteral("requestIntervalMs"), value);
    emit requestIntervalChanged();
    emit configurationChanged();
}

void MagSurveySettings::setHeartbeatEnabled(bool value)
{
    if (_heartbeatEnabled == value) return;
    _heartbeatEnabled = value;
    _save(QStringLiteral("heartbeatEnabled"), value);
    emit heartbeatEnabledChanged();
    emit configurationChanged();
}

void MagSurveySettings::setAutoCollect(bool value)
{
    if (_autoCollect == value) return;
    _autoCollect = value;
    _save(QStringLiteral("autoCollect"), value);
    emit autoCollectChanged();
    emit configurationChanged();
}

void MagSurveySettings::setAutoSave(bool value)
{
    if (_autoSave == value) return;
    _autoSave = value;
    _save(QStringLiteral("autoSave"), value);
    emit autoSaveChanged();
    emit configurationChanged();
}

void MagSurveySettings::setMagMapInterpolation(const QString& value)
{
    const QString normalized = value.trimmed().toLower();
    const QStringList allowed{QStringLiteral("tri"), QStringLiteral("linear"),
                              QStringLiteral("nearest"), QStringLiteral("cubic"),
                              QStringLiteral("rbf")};
    if (!allowed.contains(normalized) || _magMapInterpolation == normalized) return;
    _magMapInterpolation = normalized;
    _save(QStringLiteral("magMapInterpolation"), normalized);
    emit magMapSettingsChanged();
}

void MagSurveySettings::setMagMapLevels(int value)
{
    const int clamped = qBound(8, value, 128);
    if (_magMapLevels == clamped) return;
    _magMapLevels = clamped;
    _save(QStringLiteral("magMapLevels"), clamped);
    emit magMapSettingsChanged();
}

void MagSurveySettings::setMagMapGridSize(int value)
{
    const int clamped = qBound(64, value, 512);
    if (_magMapGridSize == clamped) return;
    _magMapGridSize = clamped;
    _save(QStringLiteral("magMapGridSize"), clamped);
    emit magMapSettingsChanged();
}

void MagSurveySettings::setPhotoAttitudeMode(const QString& value)
{
    const QString normalized = value == QStringLiteral("full")
            ? QStringLiteral("full") : QStringLiteral("yaw");
    if (_photoAttitudeMode == normalized) return;
    _photoAttitudeMode = normalized;
    _save(QStringLiteral("photoAttitudeMode"), normalized);
    emit photoAttitudeModeChanged();
    emit photoOverlaySettingsChanged();
}

void MagSurveySettings::setPhotoHfov(double value)
{
    const double clamped = qBound(1.0, value, 179.0);
    if (qFuzzyCompare(_photoHfov, clamped)) return;
    _photoHfov = clamped;
    _save(QStringLiteral("photoHfov"), clamped);
    emit photoOverlaySettingsChanged();
}

void MagSurveySettings::setPhotoVfov(double value)
{
    const double clamped = qBound(1.0, value, 179.0);
    if (qFuzzyCompare(_photoVfov, clamped)) return;
    _photoVfov = clamped;
    _save(QStringLiteral("photoVfov"), clamped);
    emit photoOverlaySettingsChanged();
}

void MagSurveySettings::setPhotoMagMin(const QString& value)
{
    const QString normalized = value.trimmed();
    if (_photoMagMin == normalized) return;
    _photoMagMin = normalized;
    _save(QStringLiteral("photoMagMin"), normalized);
    emit photoOverlaySettingsChanged();
}

void MagSurveySettings::setPhotoMagMax(const QString& value)
{
    const QString normalized = value.trimmed();
    if (_photoMagMax == normalized) return;
    _photoMagMax = normalized;
    _save(QStringLiteral("photoMagMax"), normalized);
    emit photoOverlaySettingsChanged();
}

void MagSurveySettings::applyConfiguration(int mode, int transport,
                                           const QString& localAddress, int localPort,
                                           const QString& remoteAddress, int remotePort,
                                           int requestIntervalMs, bool heartbeatEnabled,
                                           bool autoCollect, bool autoSave, int scalarProtocol)
{
    const int newMode = qBound(0, mode, 1);
    const int protocol = scalarProtocol == Ascii || scalarProtocol == FusionBinary ? scalarProtocol : _scalarProtocol;
    const int newTransport = qBound(0, transport, 2);
    const int newLocalPort = qBound(1, localPort, 65535);
    const int newRemotePort = qBound(1, remotePort, 65535);
    const int newInterval = qBound(100, requestIntervalMs, 60000);

    const bool modeChanged = _mode != newMode;
    const bool protocolChanged = _scalarProtocol != protocol;
    const bool transportChanged = _transport != newTransport;
    const bool localAddressChanged = _localAddress != localAddress;
    const bool localPortChanged = _localPort != newLocalPort;
    const bool remoteAddressChanged = _remoteAddress != remoteAddress;
    const bool remotePortChanged = _remotePort != newRemotePort;
    const bool intervalChanged = _requestIntervalMs != newInterval;
    const bool heartbeatChanged = _heartbeatEnabled != heartbeatEnabled;
    const bool autoCollectChanged = _autoCollect != autoCollect;
    const bool autoSaveChanged = _autoSave != autoSave;

    _mode = newMode;
    _scalarProtocol = protocol;
    _transport = newTransport;
    _localAddress = localAddress.trimmed();
    _localPort = newLocalPort;
    _remoteAddress = remoteAddress.trimmed();
    _remotePort = newRemotePort;
    _requestIntervalMs = newInterval;
    _heartbeatEnabled = heartbeatEnabled;
    _autoCollect = autoCollect;
    _autoSave = autoSave;

    _settings.beginGroup(QStringLiteral("MagLab/Survey"));
    _settings.setValue(QStringLiteral("mode"), _mode);
    _settings.setValue(QStringLiteral("scalarProtocol"), _scalarProtocol);
    _settings.setValue(QStringLiteral("transport"), _transport);
    _settings.setValue(QStringLiteral("localAddress"), _localAddress);
    _settings.setValue(QStringLiteral("localPort"), _localPort);
    _settings.setValue(QStringLiteral("remoteAddress"), _remoteAddress);
    _settings.setValue(QStringLiteral("remotePort"), _remotePort);
    _settings.setValue(QStringLiteral("portsConfigured"), true);
    _settings.setValue(QStringLiteral("requestIntervalMs"), _requestIntervalMs);
    _settings.setValue(QStringLiteral("heartbeatEnabled"), _heartbeatEnabled);
    _settings.setValue(QStringLiteral("autoCollect"), _autoCollect);
    _settings.setValue(QStringLiteral("autoSave"), _autoSave);
    _settings.endGroup();
    _settings.sync();

    if (modeChanged) emit this->modeChanged();
    if (protocolChanged) emit scalarProtocolChanged();
    if (transportChanged) emit this->transportChanged();
    if (localAddressChanged) emit this->localAddressChanged();
    if (localPortChanged) emit this->localPortChanged();
    if (remoteAddressChanged) emit this->remoteAddressChanged();
    if (remotePortChanged) emit this->remotePortChanged();
    if (intervalChanged) emit this->requestIntervalChanged();
    if (heartbeatChanged) emit this->heartbeatEnabledChanged();
    if (autoCollectChanged) emit this->autoCollectChanged();
    if (autoSaveChanged) emit this->autoSaveChanged();
    emit configurationChanged();
}
