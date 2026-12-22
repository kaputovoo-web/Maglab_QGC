#include "SimpleTest.h"
#include "ScalarFrameParser.h"
#include "ScalarBinaryParser.h"
#include <qdebug.h>
#include <QString>
#include <QRegularExpression>
#include <cmath>
#include <QHostAddress>
#include <QUdpSocket>
#include "DataRecorder.h"
#include "Common/MagLabPaths.h"
#include "Archive/MissionArchiveManager.h"

SimpleTest::SimpleTest()
{
    client = new QUdpSocket(this);
    _tcp = new QTcpSocket(this);
    _tcpServer = new QTcpServer(this);
    connect(client, &QUdpSocket::readyRead, this, &SimpleTest::read_data);
    connect(_tcp, &QTcpSocket::readyRead, this, &SimpleTest::read_tcp_data);
    connect(_tcp, &QTcpSocket::connected, this, &SimpleTest::_onTcpConnected);
    connect(_tcp, &QTcpSocket::disconnected, this, &SimpleTest::_onTcpDisconnected);
    connect(_tcpServer, &QTcpServer::newConnection, this, &SimpleTest::acceptTcpClient);
    connect(_tcp, &QTcpSocket::errorOccurred, this, [this](QAbstractSocket::SocketError) {
        if (!_active || _transport != MagSurveySettings::TcpClient) return;
        _listening = false;
        _errorString = tr("TCP 连接失败 · %1").arg(_tcp->errorString());
        emit errorStringChanged();
        emit udpStatusChanged();
        // A probe or the Wi-Fi/Ethernet network may not be available during
        // startup. Keep retrying the TCP client instead of requiring the
        // operator to reopen the survey page or restart MagLab.
        if (!_tcpReconnectTimer.isActive()) {
            _tcpReconnectTimer.start();
        }
    });
    _tcpReconnectTimer.setInterval(3000);
    connect(&_tcpReconnectTimer, &QTimer::timeout, this, [this]() {
        if (!_active || _transport != MagSurveySettings::TcpClient) {
            _tcpReconnectTimer.stop();
            return;
        }
        if (_tcp->state() != QAbstractSocket::UnconnectedState) {
            return;
        }
        _tcp->abort();
        _tcp->connectToHost(MagSurveySettings::instance()->remoteAddress(),
                            quint16(MagSurveySettings::instance()->remotePort()));
    });
    _recordingTimer.setInterval(1000);
    connect(&_recordingTimer, &QTimer::timeout, this, &SimpleTest::recordingElapsedChanged);
    connect(&_requestTimer, &QTimer::timeout, this, &SimpleTest::_requestData);
    _statsTimer.setInterval(1000);
    connect(&_statsTimer, &QTimer::timeout, this, &SimpleTest::_updateStatistics);
    _statsTimer.start();
    connect(MagSurveySettings::instance(), &MagSurveySettings::configurationChanged,
            this, &SimpleTest::reloadConnection);
    reloadConnection();
}

QString SimpleTest::validateEndpoint(int transport, const QString& local, const QString& remote, bool heartbeat) const
{
    if (transport != MagSurveySettings::TcpClient && QHostAddress(local.trimmed()).isNull()) {
        return tr("本地 IP 无效，监听全部 IPv4 地址请填 0.0.0.0");
    }
    if (transport == MagSurveySettings::Udp && heartbeat && QHostAddress(remote.trimmed()).isNull()) {
        return tr("UDP 心跳需要有效的目标 IP");
    }
    if (transport == MagSurveySettings::TcpClient &&
        (remote.trimmed().isEmpty() || remote.trimmed().contains(QRegularExpression(QStringLiteral("[\\s/]"))))) {
        return tr("请输入 TCP 服务端 IP 或主机名");
    }
    return {};
}

void SimpleTest::_closeTransport()
{
    // abort() may emit disconnected synchronously. Disable retries first.
    _active = false;
    _requestTimer.stop();
    _tcpReconnectTimer.stop();
    _listening = false;
    _heartbeatCount = 0;
    _lastHeartbeatMs = 0;
    _autoSaveTriggered = false;
    buffer.clear();
    client->abort();
    _tcp->abort();
    _tcpServer->close();
    while (_tcpServer->hasPendingConnections()) {
        if (auto* pending = _tcpServer->nextPendingConnection()) {
            pending->abort();
            pending->deleteLater();
        }
    }
    if (_serverClient) {
        _serverClient->disconnect(this);
        _serverClient->abort();
        _serverClient->deleteLater();
        _serverClient = nullptr;
    }
    emit heartbeatChanged();
}

void SimpleTest::reloadConnection()
{
    _openTransport(MagSurveySettings::instance()->autoCollect());
}

void SimpleTest::_openTransport(bool start)
{
    if (_saveFlag) {
        _errorString = tr("Stop recording before changing the survey connection mode.");
        emit errorStringChanged();
        return;
    }
    _closeTransport();
    const auto* cfg = MagSurveySettings::instance();
    _mode = cfg->mode();
    _binaryScalar = _mode == MagSurveySettings::Scalar && cfg->scalarProtocol() == MagSurveySettings::FusionBinary;
    _binarySequence = -1;
    _binaryCrcErrors = 0;
    _binaryFormatErrors = 0;
    _transport = cfg->transport();
    _magSamples.clear();
    _vectorSamples.clear();
    ++_sampleRevision;
    ++_vectorRevision;
    _lastSampleMs = 0;
    _sampleRateHz = 0;
    _lastStatsCount = _sampleCount;
    _lastStatsMs = QDateTime::currentMSecsSinceEpoch();
    emit statisticsChanged();
    _errorString = validateEndpoint(_transport, cfg->localAddress(), cfg->remoteAddress(), cfg->heartbeatEnabled());
    if (!start || !_errorString.isEmpty()) {
        emit surveyModeChanged();
        emit errorStringChanged();
        emit udpStatusChanged();
        return;
    }

    _active = true;
    const QHostAddress localAddress(cfg->localAddress());
    if (_transport == MagSurveySettings::Udp) {
        // Vector probes often have a fixed destination port. Use an exclusive
        // bind so a second MagLab/probe process reports a real conflict instead
        // of silently stealing unicast datagrams.
        const auto flags = QUdpSocket::DontShareAddress;
        if (!client->bind(localAddress,
                          quint16(MagSurveySettings::instance()->localPort()), flags)) {
            _errorString = tr("UDP 端口 %1 绑定失败 · %2")
                    .arg(MagSurveySettings::instance()->localPort()).arg(client->errorString());
        } else {
            _listening = true;
        }
    } else if (_transport == MagSurveySettings::TcpClient) {
        // A TCP client should not bind the probe/server port locally. Binding
        // the same port is a common source of "connection refused/occupied"
        // failures and is not required by a network debug assistant client.
        _listening = false;
        _tcp->connectToHost(MagSurveySettings::instance()->remoteAddress(),
                            quint16(MagSurveySettings::instance()->remotePort()));
    } else {
        if (!_tcpServer->listen(localAddress,
                                quint16(MagSurveySettings::instance()->localPort()))) {
            _errorString = tr("TCP 服务端监听失败：%1").arg(_tcpServer->errorString());
        } else {
            _listening = true;
        }
    }

    if (!_listening && _transport != MagSurveySettings::TcpClient) _active = false;
    if (_active && cfg->heartbeatEnabled()) {
        _requestTimer.start(cfg->requestIntervalMs());
        if (_transport == MagSurveySettings::Udp) _requestData();
    }
    emit surveyModeChanged();
    emit errorStringChanged();
    emit udpStatusChanged();
}

void SimpleTest::startCollection()
{
    _openTransport(true);
}

void SimpleTest::stopCollection()
{
    if (_saveFlag) return;
    _closeTransport();
    _errorString.clear();
    emit udpStatusChanged();
    emit errorStringChanged();
}

void SimpleTest::_requestData()
{
    if (!_active || !_listening || !MagSurveySettings::instance()->heartbeatEnabled()) {
        return;
    }
    const QByteArray request("F8");
    qint64 sent = 0;
    if (_transport == MagSurveySettings::TcpClient || _transport == MagSurveySettings::TcpServer) {
        QTcpSocket* active = _transport == MagSurveySettings::TcpServer ? _serverClient : _tcp;
        if (active && active->state() == QAbstractSocket::ConnectedState) {
            sent = active->write(request);
        }
    } else {
        sent = client->writeDatagram(request,
                                     QHostAddress(MagSurveySettings::instance()->remoteAddress()),
                                     quint16(MagSurveySettings::instance()->remotePort()));
    }
    if (sent > 0) {
        ++_heartbeatCount;
        _lastHeartbeatMs = QDateTime::currentMSecsSinceEpoch();
        emit heartbeatChanged();
    }
}

void SimpleTest::acceptTcpClient()
{
    if (!_active || _transport != MagSurveySettings::TcpServer || !_tcpServer) return;
    while (_tcpServer->hasPendingConnections()) {
        QTcpSocket* socket = _tcpServer->nextPendingConnection();
        if (_serverClient) {
            _serverClient->disconnect(this);
            _serverClient->abort();
            _serverClient->deleteLater();
        }
        buffer.clear();
        _serverClient = socket;
        connect(socket, &QTcpSocket::readyRead, this, &SimpleTest::read_tcp_data);
        connect(socket, &QTcpSocket::disconnected, this, [this, socket]() {
            socket->deleteLater();
            if (_serverClient != socket) return;
            _serverClient = nullptr;
            buffer.clear();
            emit udpStatusChanged();
        });
        _listening = true;
        _errorString.clear();
        emit errorStringChanged();
        emit udpStatusChanged();
        if (socket->bytesAvailable()) read_tcp_data();
        if (MagSurveySettings::instance()->heartbeatEnabled()) _requestData();
    }
}

QString SimpleTest::connectionState() const
{
    if (_transport == MagSurveySettings::TcpClient) {
        if (_active && _tcp->state() != QAbstractSocket::ConnectedState)
            return _tcpReconnectTimer.isActive() ? tr("TCP 等待重连") : tr("TCP 连接中");
        return _tcp && _tcp->state() == QAbstractSocket::ConnectedState
                ? tr("TCP 客户端已连接") : tr("TCP 客户端未连接");
    }
    if (_transport == MagSurveySettings::TcpServer) {
        if (!_tcpServer || !_tcpServer->isListening()) return tr("TCP 服务端未监听");
        return _serverClient && _serverClient->state() == QAbstractSocket::ConnectedState
                ? tr("TCP 服务端已连接")
                : tr("TCP 等待客户端");
    }
    return _listening ? tr("UDP 已监听") : tr("UDP 未监听");
}

void SimpleTest::_onTcpConnected()
{
    if (!_active || _transport != MagSurveySettings::TcpClient) return;
    _tcpReconnectTimer.stop();
    _listening = true;
    _errorString.clear();
    emit errorStringChanged();
    emit udpStatusChanged();
    if (MagSurveySettings::instance()->heartbeatEnabled()) _requestData();
}

void SimpleTest::_onTcpDisconnected()
{
    if (!_active || _transport != MagSurveySettings::TcpClient) return;
    _listening = false;
    buffer.clear();
    _tcpReconnectTimer.start();
    emit udpStatusChanged();
}

void SimpleTest::_updateStatistics()
{
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (_lastStatsMs > 0 && nowMs > _lastStatsMs) {
        const qint64 delta = _sampleCount - _lastStatsCount;
        _sampleRateHz = double(delta) * 1000.0 / double(nowMs - _lastStatsMs);
    } else {
        _sampleRateHz = 0.0;
    }
    _lastStatsMs = nowMs;
    _lastStatsCount = _sampleCount;
    emit statisticsChanged();
}

QVariantMap SimpleTest::surveyFileSeries(const QString& path, int columnIndex, bool removeMean)
{
    QVariantMap out;
    out[QStringLiteral("ok")] = false;
    out[QStringLiteral("headers")] = QVariantList();
    out[QStringLiteral("time")] = QVariantList();
    out[QStringLiteral("values")] = QVariantList();
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        out[QStringLiteral("error")] = tr("无法读取数据文件：%1").arg(path);
        return out;
    }
    QTextStream stream(&file);
    const QString headerLine = stream.readLine().trimmed();
    if (headerLine.isEmpty()) {
        out[QStringLiteral("error")] = tr("数据文件为空");
        return out;
    }
    QString cleaned = headerLine;
    if (cleaned.startsWith(QChar(0xFEFF))) cleaned.remove(0, 1);
    const QRegularExpression separator(QStringLiteral("[,;\t]"));
    QStringList headers = cleaned.split(separator, Qt::KeepEmptyParts);
    for (QString& header : headers) header = header.trimmed();
    if (columnIndex < 0 || columnIndex >= headers.size()) {
        out[QStringLiteral("error")] = tr("数据列索引无效");
        out[QStringLiteral("headers")] = headers;
        return out;
    }
    QVariantList times;
    QList<double> values;
    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty()) continue;
        const QStringList fields = line.split(separator, Qt::KeepEmptyParts);
        if (fields.size() <= columnIndex) continue;
        bool ok = false;
        const double value = fields.at(columnIndex).trimmed().toDouble(&ok);
        if (!ok || !std::isfinite(value)) continue;
        times.append(fields.at(0).trimmed());
        values.append(value);
    }
    if (values.size() < 2) {
        out[QStringLiteral("headers")] = headers;
        out[QStringLiteral("error")] = tr("数据点不足，无法绘图");
        return out;
    }
    double mean = 0.0;
    for (double value : values) mean += value;
    mean /= values.size();
    if (removeMean) {
        for (double& value : values) value -= mean;
    }
    // Bound the QML payload; the history plot only needs a few thousand points.
    const int stride = qMax(1, (values.size() + 1999) / 2000);
    QVariantList sampledTimes;
    QVariantList sampledValues;
    for (int i = 0; i < values.size(); i += stride) {
        sampledTimes.append(times.at(i));
        sampledValues.append(values.at(i));
    }
    if ((values.size() - 1) % stride != 0) {
        sampledTimes.append(times.last());
        sampledValues.append(values.last());
    }
    out[QStringLiteral("ok")] = true;
    out[QStringLiteral("headers")] = headers;
    out[QStringLiteral("time")] = sampledTimes;
    out[QStringLiteral("values")] = sampledValues;
    out[QStringLiteral("mean")] = mean;
    out[QStringLiteral("count")] = values.size();
    return out;
}

void SimpleTest::_maybeAutoSave()
{
    if (!_autoSaveTriggered && !_saveFlag && _listening &&
        MagSurveySettings::instance()->autoSave()) {
        // Start once per connection. A manual stop must not be immediately
        // undone by the next incoming frame.
        _autoSaveTriggered = true;
        saveStart();
    }
}

QString SimpleTest::dataDirectory() const
{
    return MagLabPaths::instance()->surveyDirForMode(_mode);
}

SimpleTest::~SimpleTest()
{
    if (_saveFlag) {
        saveStop();
    }
    _closeTransport();
}

void SimpleTest::setSaveFlag(bool saveFlag)
{
    if (saveFlag) {
        saveStart();
    } else if (_saveFlag) {
        saveStop();
    }
}

//bool SimpleTest::requestPermission(const QString &perm)
//{
//    auto result = QtAndroid::checkPermission(perm);
//    if (result == QtAndroid::PermissionResult::Denied) {
//        auto r = QtAndroid::requestPermissionsSync({perm});
//        if (r[perm] == QtAndroid::PermissionResult::Denied) {
//            qWarning() << "Permission denied:" << perm;
//            return false;
//        }
//    }
//    return true;
//}

//QStringList SimpleTest::getAllStoragePaths()
//{
//    QStringList storagePaths;

//    // 1. 获取 Android 上的 context 对象
//    QAndroidJniObject activity = QtAndroid::androidActivity();
//    if (!activity.isValid()) {
//        qWarning() << "Invalid Android activity!";
//        return storagePaths;
//    }

//    // 2. 调用 getExternalFilesDirs(null)
//    QAndroidJniObject dirs = activity.callObjectMethod(
//        "getExternalFilesDirs",
//        "(Ljava/lang/String;)[Ljava/io/File;",
//        nullptr
//        );

//    if (!dirs.isValid()) {
//        qWarning() << "getExternalFilesDirs returned invalid object!";
//        return storagePaths;
//    }

//    QAndroidJniEnvironment env;
//    jobjectArray filesArray = dirs.object<jobjectArray>();
//    jsize len = env->GetArrayLength(filesArray);

//    for (jsize i = 0; i < len; ++i) {
//        jobject fileObj = env->GetObjectArrayElement(filesArray, i);
//        QAndroidJniObject file(fileObj);

//        // 调用 File.getAbsolutePath()
//        QAndroidJniObject absPath = file.callObjectMethod("getAbsolutePath", "()Ljava/lang/String;");
//        QString path = absPath.toString();

//        if (!path.isEmpty() && !storagePaths.contains(path))
//            storagePaths << path;

//        env->DeleteLocalRef(fileObj);
//    }

//    return storagePaths;
//}

void SimpleTest::save_data(QString data)
{
    // 异步写盘：数据交给 DataRecorder 的工作线程，避免在 UDP 高频回调里做磁盘 IO
    DataRecorder::instance()->push(data);
}

void SimpleTest::read_data()
{
    if (!_active || _transport != MagSurveySettings::Udp) return;
    while (client->hasPendingDatagrams()) {
        QByteArray datagram;
        datagram.resize(int(client->pendingDatagramSize()));

        QHostAddress sender;
        quint16 senderPort = 0;
        const qint64 bytesRead = client->readDatagram(datagram.data(), datagram.size(), &sender, &senderPort);
        if (bytesRead < 0) {
            break;
        }
        datagram.truncate(bytesRead);

        if (_binaryScalar) {
            // Never assemble a packet from fragments sent by different boards.
            if (_bufferSender != sender || _bufferSenderPort != senderPort) {
                buffer.clear();
                _bufferSender = sender;
                _bufferSenderPort = senderPort;
            }
        }
        buffer.append(datagram);
        _processBuffer();
    }
}

void SimpleTest::read_tcp_data()
{
    if (!_active || _transport == MagSurveySettings::Udp) return;
    QTcpSocket* active = (_transport == MagSurveySettings::TcpServer) ? _serverClient : _tcp;
    if (!active) return;
    while (active->bytesAvailable() > 0) {
        const QByteArray chunk = active->read(16384);
        if (chunk.isEmpty()) break;
        buffer.append(chunk);
        _processBuffer();
    }
}

void SimpleTest::_processBuffer()
{
    if (_binaryScalar) {
        while (!buffer.isEmpty()) {
            ScalarFrameParser::Frame frame;
            const auto result = ScalarBinaryParser::take(buffer, frame);
            if (result == ScalarBinaryParser::Result::Incomplete) {
                break;
            }
            ++_frameCount;
            if (result == ScalarBinaryParser::Result::BadCrc) {
                ++_binaryCrcErrors;
            } else if (result == ScalarBinaryParser::Result::Invalid) {
                ++_binaryFormatErrors;
            } else {
                _binarySequence = static_cast<int>(frame.count);
                _appendScalarSample(frame);
            }
        }
        return;
    }

    while (true) {
        //找帧头 "UU"
        int headPos = buffer.indexOf("UU");
        if (headPos == -1) {
            // 没有头，清空无效数据
            buffer = buffer.endsWith('U') ? QByteArray("U") : QByteArray();
            return;
        }

        //查找帧尾 '\n'
        int tailPos = buffer.indexOf('\n', headPos);
        if (tailPos == -1) {
            // 没有完整帧，先等下一个UDP包再解析
            if (headPos > 0)
                buffer.remove(0, headPos);  // 清除头之前的垃圾数据
            if (buffer.size() > 4096) {
                buffer = buffer.endsWith('U') ? QByteArray("U") : QByteArray();
            }
            return;
        }

        //提取完整一帧
        QByteArray frame = buffer.mid(headPos, tailPos - headPos + 1);

        //移除已解析的部分
        buffer.remove(0, tailPos + 1);

        ++_frameCount;
        //将字节转字符串
        QString str = QString::fromUtf8(frame).trimmed();

        // 检查是否以 "UU" 开头
        if (!str.startsWith("UU")) {
            qDebug() << "无效帧:" << str.left(10);
                                        continue;
        }

        // === 解析数据 ===
        if (_mode == MagSurveySettings::Scalar && str.count(QLatin1Char('+')) == 24) {
            // A 25-field UU+len frame is the vector protocol. Scalar frames are
            // the 29-field variant and must continue to the scalar parser.
            if (_errorString != tr("收到矢量帧，请在航磁设置切换为矢量")) {
                _errorString = tr("收到矢量帧，请在航磁设置切换为矢量");
                emit errorStringChanged();
            }
            continue;
        }
        if (_mode == MagSurveySettings::Vector) {
            VectorFrameParser::Frame vf;
            if (!VectorFrameParser::parse(frame, vf)) {
                continue;
            }
            _lastVector = vf;
            time = vf.time;
            lon = vf.lon;
            lat = vf.lat;
            altitude = vf.altitude;
            rollAngle = vf.roll;
            pitchAngle = vf.pitch;
            yawAngle = vf.yaw;
            _fg1x = vf.fg1x; _fg1y = vf.fg1y; _fg1z = vf.fg1z;
            _fg2x = vf.fg2x; _fg2y = vf.fg2y; _fg2z = vf.fg2z;
            _gyroX = vf.gyroX; _gyroY = vf.gyroY; _gyroZ = vf.gyroZ;
            _accX = vf.accX; _accY = vf.accY; _accZ = vf.accZ;
            _lidar = vf.lidar;
            _fixType = vf.fixType;
            _scalar1 = std::sqrt(_fg1x * _fg1x + _fg1y * _fg1y + _fg1z * _fg1z);
            _scalar2 = std::sqrt(_fg2x * _fg2x + _fg2y * _fg2y + _fg2z * _fg2z);
            // Scalar three-axis card can show the first gate's raw components
            // without changing the vector protocol.
            fluxgateX = _fg1x;
            fluxgateY = _fg1y;
            fluxgateZ = _fg1z;
            const QString vectorData = QString("%1,%2,%3,%4,%5,%6,%7,%8,%9,%10,%11,%12,%13,%14,%15,%16,%17,%18,%19,%20,%21,%22,%23")
                    .arg(vf.time, 0, 'f')
                    .arg(vf.lon, 0, 'f', DECIMAL_PLACES)
                    .arg(vf.lat, 0, 'f', DECIMAL_PLACES)
                    .arg(vf.altitude, 0, 'f')
                    .arg(vf.fixType)
                    .arg(vf.lidar, 0, 'f')
                    .arg(vf.fg1x, 0, 'f').arg(vf.fg1y, 0, 'f').arg(vf.fg1z, 0, 'f')
                    .arg(vf.fg2x, 0, 'f').arg(vf.fg2y, 0, 'f').arg(vf.fg2z, 0, 'f')
                    .arg(vf.gyroX, 0, 'f').arg(vf.gyroY, 0, 'f').arg(vf.gyroZ, 0, 'f')
                    .arg(vf.accX, 0, 'f').arg(vf.accY, 0, 'f').arg(vf.accZ, 0, 'f')
                    .arg(vf.roll, 0, 'f').arg(vf.pitch, 0, 'f').arg(vf.yaw, 0, 'f')
                    .arg(vf.count)
                    .arg(vf.crc);
            _maybeAutoSave();
            if (_saveFlag) {
                save_data(vectorData);
            }
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
            _vectorSamples.push_back({nowMs, vf.fg1x, vf.fg1y, vf.fg1z,
                                      vf.fg2x, vf.fg2y, vf.fg2z});
            ++_vectorRevision;
            const qint64 vectorOldestMs = nowMs - 105000;
            while (!_vectorSamples.empty() &&
                   (_vectorSamples.front().ms < vectorOldestMs || _vectorSamples.size() > 50000)) {
                _vectorSamples.pop_front();
            }
            _appendVectorSample(vf);
            emit scalar1_changed();
            emit scalar2_changed();
            emit vectorChanged();
            continue;
        }
        ScalarFrameParser::Frame scalarFrame;
        if (ScalarFrameParser::parse(frame, scalarFrame)) {
            _appendScalarSample(scalarFrame);
        }
    }
}

void SimpleTest::_appendScalarSample(const ScalarFrameParser::Frame& scalarFrame)
{
    time = scalarFrame.time;
    lon = scalarFrame.lon;
    lat = scalarFrame.lat;
    altitude = scalarFrame.altitude;
    posAccuracy = scalarFrame.fixType;
    _lidar = scalarFrame.lidar;
    const double scalar = scalarFrame.op1;
    const double scalar2 = scalarFrame.op2;
    fluxgateX = scalarFrame.mx;
    fluxgateY = scalarFrame.my;
    fluxgateZ = scalarFrame.mz;
    rollAngle = scalarFrame.roll;
    pitchAngle = scalarFrame.pitch;
    yawAngle = scalarFrame.yaw;
    Satellite = scalarFrame.satellites;
    Barometer = scalarFrame.barometer;
    Column1 = scalarFrame.column1;
    Column2 = scalarFrame.column2;
    Column3 = scalarFrame.column3;
    _gyroX = scalarFrame.gyroX;
    _gyroY = scalarFrame.gyroY;
    _gyroZ = scalarFrame.gyroZ;
    _accX = scalarFrame.accX;
    _accY = scalarFrame.accY;
    _accZ = scalarFrame.accZ;

    // 更新信号值
    _scalar1 = scalar;
    _scalar2 = scalar2;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    _magSamples.push_back({nowMs, scalar, scalar2});
    _vectorSamples.push_back({nowMs, fluxgateX, fluxgateY, fluxgateZ,
                              fluxgateX, fluxgateY, fluxgateZ});
    _lastSampleMs = nowMs;
    ++_sampleCount;
    ++_sampleRevision;
    ++_vectorRevision;
    const qint64 vectorOldestMs = nowMs - 105000;
    while (!_vectorSamples.empty() &&
           (_vectorSamples.front().ms < vectorOldestMs || _vectorSamples.size() > 50000)) {
        _vectorSamples.pop_front();
    }
    const qint64 oldestMs = nowMs - 105000;
    while (!_magSamples.empty() && (_magSamples.front().ms < oldestMs || _magSamples.size() > 50000)) {
        _magSamples.pop_front();
    }

    _maybeAutoSave();
    if (_saveFlag) {
        const QString fullData = QString("%1,%2,%3,%4,%5,%6,%7,%8,%9,%10,%11,%12,%13,%14,%15,%16,%17,%18,%19,%20,%21,%22,%23,%24,%25")
                           .arg(time, 0, 'f')
                           .arg(lon, 0, 'f', DECIMAL_PLACES)
                           .arg(lat, 0, 'f', DECIMAL_PLACES)
                           .arg(altitude, 0, 'f')
                           .arg(posAccuracy, 0, 'f')
                           .arg(_lidar, 0, 'f')
                           .arg(_scalar1, 0, 'f')
                           .arg(_scalar2, 0, 'f')
                           .arg(fluxgateX, 0, 'f')
                           .arg(fluxgateY, 0, 'f')
                           .arg(fluxgateZ, 0, 'f')
                           .arg(rollAngle, 0, 'f')
                           .arg(pitchAngle, 0, 'f')
                           .arg(yawAngle, 0, 'f')
                           .arg(Satellite, 0, 'f')
                           .arg(Barometer, 0, 'f')
                           .arg(Column1, 0, 'f')
                           .arg(Column2, 0, 'f')
                           .arg(Column3, 0, 'f')
                           .arg(_gyroX, 0, 'f')
                           .arg(_gyroY, 0, 'f')
                           .arg(_gyroZ, 0, 'f')
                           .arg(_accX, 0, 'f')
                           .arg(_accY, 0, 'f')
                           .arg(_accZ, 0, 'f');
        save_data(fullData);
    }
    emit dataUpdated();
    emit scalar1_changed();
    emit scalar2_changed();
    emit vectorChanged();
}

QVariantMap SimpleTest::magSeries(int windowSeconds, bool removeMean, qint64 afterSample)
{
    const int window = qBound(1, windowSeconds, 300);
    if (_seriesCacheAfter == afterSample && _seriesCacheWindow == window &&
        _seriesCacheRemoveMean == removeMean &&
        _seriesCacheRevision == _sampleRevision) {
        return _seriesCache;
    }
    QVariantMap result;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 fromMs = nowMs - qint64(window) * 1000;

    const int total = static_cast<int>(_magSamples.size());
    _seriesCacheAfter = afterSample;
    int first = total - int(qBound(qint64(0), _sampleCount - afterSample, qint64(total)));
    QVariantList times;
    while (first < total && _magSamples.at(first).ms < fromMs) {
        ++first;
    }
    const int count = total - first;
    if (count <= 0) {
        result[QStringLiteral("time")] = QVariantList();
        result[QStringLiteral("count")] = 0;
        result[QStringLiteral("s1")] = QVariantList();
        result[QStringLiteral("s2")] = QVariantList();
        result[QStringLiteral("diff")] = QVariantList();
        result[QStringLiteral("mean1")] = 0.0;
        result[QStringLiteral("mean2")] = 0.0;
        result[QStringLiteral("meanDiff")] = 0.0;
        _seriesCache = result;
        _seriesCacheWindow = window;
        _seriesCacheRemoveMean = removeMean;
        _seriesCacheRevision = _sampleRevision;
        return _seriesCache;
    }

    const int maxPoints = 400;
    const int stride = count > maxPoints ? (count + maxPoints - 1) / maxPoints : 1;
    QVariantList s1;
    QVariantList s2;
    QVariantList diff;
    s1.reserve(count / stride + 1);
    s2.reserve(count / stride + 1);
    diff.reserve(count / stride + 1);

    double sum1 = 0.0;
    double sum2 = 0.0;
    for (int i = first; i < total; ++i) {
        sum1 += _magSamples.at(i).s1;
        sum2 += _magSamples.at(i).s2;
    }
    const double mean1 = sum1 / count;
    const double mean2 = sum2 / count;
    const double meanDiff = mean1 - mean2;

    for (int i = first; i < total; i += stride) {
        const int end = qMin(i + stride, total);
        double bin1 = 0.0;
        double bin2 = 0.0;
        int binCount = 0;
        for (int k = i; k < end; ++k) {
            bin1 += _magSamples.at(k).s1;
            bin2 += _magSamples.at(k).s2;
            ++binCount;
        }
        if (binCount <= 0) {
            continue;
        }
        bin1 /= binCount;
        bin2 /= binCount;
        const double offset1 = removeMean ? mean1 : 0.0;
        const double offset2 = removeMean ? mean2 : 0.0;
        times.append(_magSamples.at(end - 1).ms);
        s1.append(bin1 - offset1);
        s2.append(bin2 - offset2);
        diff.append((bin1 - bin2) - (removeMean ? meanDiff : 0.0));
    }

    result[QStringLiteral("time")] = times;
    result[QStringLiteral("count")] = count;
    result[QStringLiteral("s1")] = s1;
    result[QStringLiteral("s2")] = s2;
    result[QStringLiteral("diff")] = diff;
    result[QStringLiteral("mean1")] = mean1;
    result[QStringLiteral("mean2")] = mean2;
    result[QStringLiteral("meanDiff")] = meanDiff;
    _seriesCache = result;
    _seriesCacheWindow = window;
    _seriesCacheRemoveMean = removeMean;
    _seriesCacheRevision = _sampleRevision;
    return _seriesCache;
}

QVariantMap SimpleTest::magVectorSeries(int windowSeconds, bool removeMean, qint64 afterSample)
{
    const int window = qBound(1, windowSeconds, 300);
    if (_vectorSeriesCacheAfter == afterSample && _vectorSeriesCacheWindow == window &&
        _vectorSeriesCacheRemoveMean == removeMean &&
        _vectorSeriesCacheRevision == _vectorRevision) {
        return _vectorSeriesCache;
    }

    QVariantMap result;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 fromMs = nowMs - qint64(window) * 1000;
    const int total = int(_vectorSamples.size());
    _vectorSeriesCacheAfter = afterSample;
    int first = total - int(qBound(qint64(0), _sampleCount - afterSample, qint64(total)));
    QVariantList times;
    while (first < total && _vectorSamples.at(first).ms < fromMs) {
        ++first;
    }
    const int count = total - first;
    QVariantList s1x, s1y, s1z, s2x, s2y, s2z, dx, dy, dz;
    if (count > 0) {
        const int maxPoints = 400;
        const int stride = count > maxPoints ? (count + maxPoints - 1) / maxPoints : 1;
        QVariantList* lists[] = {&s1x, &s1y, &s1z, &s2x, &s2y, &s2z, &dx, &dy, &dz};
        for (QVariantList* list : lists) {
            list->reserve(count / stride + 1);
        }
        double mean[9] = {};
        for (int i = first; i < total; ++i) {
            const VectorSample& v = _vectorSamples.at(i);
            mean[0] += v.s1x; mean[1] += v.s1y; mean[2] += v.s1z;
            mean[3] += v.s2x; mean[4] += v.s2y; mean[5] += v.s2z;
            mean[6] += v.s1x - v.s2x; mean[7] += v.s1y - v.s2y; mean[8] += v.s1z - v.s2z;
        }
        for (double& value : mean) value /= count;
        for (int i = first; i < total; i += stride) {
            const int end = qMin(i + stride, total);
            double sum[9] = {};
            int bins = 0;
            for (int k = i; k < end; ++k) {
                const VectorSample& v = _vectorSamples.at(k);
                sum[0] += v.s1x; sum[1] += v.s1y; sum[2] += v.s1z;
                sum[3] += v.s2x; sum[4] += v.s2y; sum[5] += v.s2z;
                sum[6] += v.s1x - v.s2x; sum[7] += v.s1y - v.s2y; sum[8] += v.s1z - v.s2z;
                ++bins;
            }
            if (bins <= 0) continue;
            times.append(_vectorSamples.at(end - 1).ms);
            for (int c = 0; c < 9; ++c) {
                sum[c] /= bins;
                if (removeMean) sum[c] -= mean[c];
                lists[c]->append(sum[c]);
            }
        }
    }
    result[QStringLiteral("time")] = times;
    result[QStringLiteral("count")] = count;
    result[QStringLiteral("s1x")] = s1x; result[QStringLiteral("s1y")] = s1y; result[QStringLiteral("s1z")] = s1z;
    result[QStringLiteral("s2x")] = s2x; result[QStringLiteral("s2y")] = s2y; result[QStringLiteral("s2z")] = s2z;
    result[QStringLiteral("dx")] = dx; result[QStringLiteral("dy")] = dy; result[QStringLiteral("dz")] = dz;
    _vectorSeriesCache = result;
    _vectorSeriesCacheWindow = window;
    _vectorSeriesCacheRemoveMean = removeMean;
    _vectorSeriesCacheRevision = _vectorRevision;
    return _vectorSeriesCache;
}

void SimpleTest::_appendVectorSample(const VectorFrameParser::Frame& frame)
{
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    _magSamples.push_back({nowMs, _scalar1, _scalar2});
    _lastSampleMs = nowMs;
    ++_sampleCount;
    ++_sampleRevision;
    const qint64 oldestMs = nowMs - 105000;
    while (!_magSamples.empty() && (_magSamples.front().ms < oldestMs || _magSamples.size() > 50000)) {
        _magSamples.pop_front();
    }
    Q_UNUSED(frame)
    emit dataUpdated();
}

void SimpleTest::saveStop()
{
    DataRecorder::instance()->stopRecord();
    _recordingTimer.stop();
    _saveFlag = false;
    _recordingStartMs = 0;
    emit saveFlagChanged();
    emit recordingElapsedChanged();
    // A settings change made while recording was rejected; apply it once the
    // recorder has safely stopped instead of leaving the old transport active.
    if (_mode != MagSurveySettings::instance()->mode() ||
        _transport != MagSurveySettings::instance()->transport()) {
        reloadConnection();
    }
}

int SimpleTest::recordingElapsedSeconds() const
{
    if (!_saveFlag || _recordingStartMs <= 0) {
        return 0;
    }
    return int((QDateTime::currentMSecsSinceEpoch() - _recordingStartMs) / 1000);
}

QString SimpleTest::recordingDirectory() const
{
    if (_saveFlag) return QFileInfo(_recordingFile).absolutePath();
    return MagLabPaths::instance()->surveyDirForMode(_mode);
}

void SimpleTest::saveStart()
{
    // 异步写盘：启动 DataRecorder 工作线程，写入表头；后续数据由 save_data 推入队列。
    // 文件名由 DataRecorder 按时间戳生成，不再手动拼接 + Append，避免同秒重复写表头。
    if (_saveFlag) {
        return;
    }
    _errorString.clear();
    if (!_listening) {
        _errorString = tr("Sensor listener is unavailable.");
        emit errorStringChanged();
        return;
    }
    const QString task = MissionArchiveManager::instance()->currentSessionName();
    const QString directory = MagLabPaths::instance()->sessionDir("survey", task, _mode, true);
    if (directory.isEmpty()) {
        _errorString = tr("Survey storage is unavailable.");
        emit errorStringChanged();
        return;
    }
    DataRecorder::instance()->startRecord(directory, task);
    if (!DataRecorder::instance()->isRecording()) {
        _errorString = tr("Unable to start the survey recorder.");
        emit errorStringChanged();
        return;
    }
    if (_mode == MagSurveySettings::Vector) {
        DataRecorder::instance()->push(QString::fromUtf8("时间(HHMMSS.ms),经度(°),纬度(°),海拔高度(m),定位类型,激光雷达高度(m),磁通门1_X(nT),磁通门1_Y(nT),磁通门1_Z(nT),磁通门2_X(nT),磁通门2_Y(nT),磁通门2_Z(nT),陀螺仪X(°/s),陀螺仪Y(°/s),陀螺仪Z(°/s),加速度X(m/s²),加速度Y(m/s²),加速度Z(m/s²),翻滚角(°),俯仰角(°),偏航角(°),计数,CRC16"));
    } else {
        DataRecorder::instance()->push(QString::fromUtf8("时间(HHMMSS.ms),经度(°),纬度(°),海拔高度(m),定位类型,激光雷达高度(m),光泵1(nT),光泵2(nT),磁通门X(nT),磁通门Y(nT),磁通门Z(nT),翻滚角(°),俯仰角(°),偏航角(°),卫星数,气压高度(m),column1,column2,column3,陀螺仪X(°/s),陀螺仪Y(°/s),陀螺仪Z(°/s),加速度X(m/s²),加速度Y(m/s²),加速度Z(m/s²)"));
    }

    // Starting manually before the first packet also consumes this
    // connection's auto-start, so a later stop stays stopped.
    _autoSaveTriggered = true;
    _recordingFile = DataRecorder::instance()->filePath();
    _saveFlag = true;
    _recordingStartMs = QDateTime::currentMSecsSinceEpoch();
    _recordingTimer.start();
    emit errorStringChanged();
    emit saveFlagChanged();
    emit recordingElapsedChanged();
}
