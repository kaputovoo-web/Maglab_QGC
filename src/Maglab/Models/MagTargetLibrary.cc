#include "MagTargetLibrary.h"

#include <QtConcurrent/QtConcurrentRun>
#include <QtCore/QDir>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QProcess>
#include <QtCore/QRegularExpression>
#include <QtCore/QSaveFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QTemporaryDir>
#include <QtCore/QUuid>
#include <QtCore/QtEndian>
#include <QtGui/QMatrix4x4>
#include <QtGui/QPainter>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <vector>

#include "MagLabPaths.h"

namespace {
constexpr int maxFaces = 120000;
constexpr int faceBytes = 48;
constexpr int packetBytes = 96 * 1024;

QString blenderPath()
{
#ifdef Q_OS_MACOS
    const QString bundle = QStringLiteral("/Applications/Blender.app/Contents/MacOS/Blender");
    if (QFileInfo(bundle).isExecutable())
        return bundle;
#elif defined(Q_OS_WIN)
    QDir base(qEnvironmentVariable("ProgramFiles") + "/Blender Foundation");
    for (const auto& folder : base.entryList({"Blender *"}, QDir::Dirs, QDir::Name | QDir::Reversed)) {
        const QString path = base.filePath(folder + "/blender.exe");
        if (QFileInfo(path).isFile())
            return path;
    }
#endif
    return QStandardPaths::findExecutable("blender");
}

bool store(const QString& path, const QByteArray& bytes)
{
    QSaveFile out(path);
    return out.open(QIODevice::WriteOnly) && out.write(bytes) == bytes.size() && out.commit();
}

bool writeInfo(const QString& dir, const QVariantMap& info)
{
    return store(dir + "/" + info.value("id").toString() + ".json", QJsonDocument::fromVariant(info).toJson());
}

// Binary and text STL both carry unscaled coordinates. Common CAD exports use millimetres.
QByteArray readStl(QFile& in)
{
    QByteArray data;
    const QByteArray header = in.peek(84);
    const auto count = header.size() == 84 ? qFromLittleEndian<quint32>(header.constData() + 80) : 0;
    if (84LL + 50LL * count == in.size()) {
        if (count > maxFaces || !in.seek(84))
            return {};
        data.reserve(count * faceBytes);
        char record[50];
        for (quint32 i = 0; i < count; ++i) {
            if (in.read(record, 50) != 50)
                return {};
            for (int j = 12; j < 48; j += 12) {
                data.append(record + j, 12);
                data.append("\x87\xa1\xb2\xff", 4);
            }
        }
    } else {
        if (!header.trimmed().toLower().startsWith("solid"))
            return {};
        int vertices = 0;
        while (!in.atEnd()) {
            const auto line = in.readLine(2048).simplified().toLower();
            if (line.startsWith("vertex ")) {
                const auto parts = line.split(' ');
                if (++vertices > 3 || parts.size() != 4 || data.size() >= maxFaces * faceBytes)
                    return {};
                for (int j = 1; j < 4; ++j) {
                    bool ok = false;
                    const float value = parts[j].toFloat(&ok);
                    if (!ok)
                        return {};
                    char buf[4];
                    qToLittleEndian(value, buf);
                    data.append(buf, 4);
                }
                data.append("\x87\xa1\xb2\xff", 4);
            } else if (line == "endfacet") {
                if (vertices != 3)
                    return {};
                vertices = 0;
            }
        }
        if (vertices)
            return {};
    }
    return data;
}

QVariantMap convert(const QString& dir, const QString& path, QVariantMap info, double length)
{
    auto fail = [](const QString& message) { return QVariantMap{{"error", message}}; };
    const QFileInfo src(path);
    const QString ext = src.suffix().toLower();
    const bool solid = ext == "sldprt" || ext == "sldasm";
    const bool stl = ext == "stl" || solid;
    if (!src.isFile() || !src.isReadable() || src.size() <= 0 || src.size() > 256 * 1024 * 1024)
        return fail(QObject::tr("请选择可读的本地文件（最大 256 MB）"));
    const QStringList supported{"blend", "obj", "glb", "gltf", "fbx", "ply"};
    if (!stl && !supported.contains(ext))
        return fail(QObject::tr("不支持此格式"));
    if (dir.isEmpty() || !QDir().mkpath(dir))
        return fail(QObject::tr("模型目录不可用"));
    QTemporaryDir work;
    if (!work.isValid())
        return fail(QObject::tr("无法创建临时目录"));
    QString file = path;
    if (ext != "stl") {
        const QString script = solid ? "solidworks.vbs" : "convert.py";
        const QString local = work.filePath(script);
        if (!QFile::copy(":/maglab/Models/" + script, local))
            return fail(QObject::tr("缺少模型转换组件"));
        QProcess proc;
        proc.setWorkingDirectory(work.path());
        proc.setProcessChannelMode(QProcess::MergedChannels);
        if (solid) {
#ifdef Q_OS_WIN
            file = work.filePath("model.stl");
            proc.start(qEnvironmentVariable("SystemRoot") + "/System32/cscript.exe",
                       {"//B", "//NoLogo", local, QDir::toNativeSeparators(path), QDir::toNativeSeparators(file)});
#else
            return fail(QObject::tr("原生文件需要 Windows 版 SOLIDWORKS，请先导出 STL"));
#endif
        } else {
            const QString blender = blenderPath();
            if (blender.isEmpty())
                return fail(QObject::tr("未找到 Blender，请安装或导出 STL"));
            file = work.filePath("model.bin");
            proc.start(blender, {"--background", "--factory-startup", "--disable-autoexec", "--offline-mode",
                                 "--threads", "1", "--python-exit-code", "2", "--python", local, "--", path, file});
        }
        if (!proc.waitForStarted(10000) || !proc.waitForFinished(120000)) {
            proc.kill();
            proc.waitForFinished(3000);
            return fail(QObject::tr("转换工具无法启动或已超时"));
        }
        if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
            if (solid)
                return fail(proc.exitCode() == 3 ? QObject::tr("请先关闭已打开的源模型")
                                                 : QObject::tr("请检查 SOLIDWORKS 安装与装配体引用，或导出单个 STL"));
            return fail(proc.readAll().contains("MAGLAB_FACE_LIMIT")
                            ? QObject::tr("请将模型简化至 12 万个三角面以内")
                            : QObject::tr("转换失败，请检查模型与 Blender 版本"));
        }
        if (solid && QDir(work.path()).entryList({"*.stl"}, QDir::Files).size() != 1)
            return fail(QObject::tr("请将装配体导出为单个 STL"));
    }
    QFile in(file);
    if (!in.open(QIODevice::ReadOnly) || in.size() > (stl ? 64 * 1024 * 1024 : maxFaces * faceBytes))
        return fail(QObject::tr("转换结果不可用或超出大小限制"));
    QByteArray mesh = stl ? readStl(in) : in.readAll();
    if (mesh.isEmpty() || mesh.size() % faceBytes || mesh.size() > maxFaces * faceBytes)
        return fail(QObject::tr("网格无效或超过 12 万个三角面"));
    double low[3] = {1e20, 1e20, 1e20}, high[3] = {-1e20, -1e20, -1e20};
    for (qsizetype i = 0; i < mesh.size(); i += 16) {
        for (int j = 0; j < 3; ++j) {
            const double p = qFromLittleEndian<float>(mesh.constData() + i + j * 4);
            if (!std::isfinite(p) || std::abs(p) > 1e12)
                return fail(QObject::tr("顶点坐标无效"));
            low[j] = std::min(low[j], p);
            high[j] = std::max(high[j], p);
        }
    }
    const double span = std::max({high[0] - low[0], high[1] - low[1], high[2] - low[2]});
    if (length == 0)
        length = span * (stl ? .001 : 1);
    if (span <= 0 || !std::isfinite(length) || length < .001 || length > 5000)
        return fail(QObject::tr("最长边应为 0.001 至 5000 米"));
    const int upAxis = info.value("upAxis", 2).toInt();
    for (qsizetype i = 0; i < mesh.size(); i += 16) {
        float vertex[3];
        for (int j = 0; j < 3; ++j) {
            const auto* ptr = mesh.data() + i + j * 4;
            const double center = (low[j] + high[j]) * .5;
            vertex[j] = float((qFromLittleEndian<float>(ptr) - center) * length / span);
        }
        // Convert CAD Y-up or X-up coordinates to right-handed Z-up before applying heading.
        if (upAxis != 2) {
            std::swap(vertex[upAxis], vertex[2]);
            vertex[upAxis] = -vertex[upAxis];
        }
        for (int j = 0; j < 3; ++j)
            qToLittleEndian(vertex[j], mesh.data() + i + j * 4);
    }
    info["faces"] = mesh.size() / faceBytes;
    info["length"] = length;
    info["format"] = ext.toUpper();
    const QString bin = dir + "/" + info.value("id").toString() + ".bin";
    if (!store(bin, mesh) || !writeInfo(dir, info)) {
        QFile::remove(bin);
        return fail(QObject::tr("无法保存模型"));
    }
    return info;
}
}  // namespace

MagTargetLibrary::MagTargetLibrary(QObject* parent) : QObject(parent)
{
    const QString root = MagLabPaths::instance()->rootDir();
    if (!root.isEmpty()) {
        _dir = root + "/models";
        const QDir directory(_dir);
        const QRegularExpression pattern("^user_[0-9a-f]{32}$");
        for (const auto& f : directory.entryInfoList({"user_*.json"}, QDir::Files | QDir::NoSymLinks, QDir::Time)) {
            const auto id = f.completeBaseName();
            QFile in(f.filePath());
            if (!pattern.match(id).hasMatch() || f.size() > 4096 || !in.open(QIODevice::ReadOnly))
                continue;
            const auto info = QJsonDocument::fromJson(in.readAll()).object().toVariantMap();
            const int faces = info.value("faces").toInt();
            const QFileInfo bin(directory.filePath(id + ".bin"));
            const auto category = info.value("category").toString();
            const auto length = info.value("length").toDouble();
            const auto title = info.value("title").toString().trimmed();
            if (title.isEmpty() || title.size() > 40 || !std::isfinite(length) || length < .001 || length > 5000 ||
                (category != "surface" && category != "underwater" && category != "fixed"))
                continue;
            if (info.value("id").toString() == id && faces > 0 && faces <= maxFaces && bin.isFile() &&
                !bin.isSymLink() && bin.size() == faces * faceBytes)
                _models.prepend(QVariantMap{{"id", id},
                                            {"title", title},
                                            {"category", category},
                                            {"faces", faces},
                                            {"length", length},
                                            {"format", info.value("format").toString().left(8)},
                                            {"bow", info.value("bow").toInt()},
                                            {"upAxis", info.value("upAxis", 2).toInt()}});
        }
    }
    connect(&_watcher, &QFutureWatcher<QVariantMap>::finished, this, [this] {
        const auto info = _watcher.result();
        const QString id = info.value("id").toString();
        if (!id.isEmpty()) {
            _models.append(info);
            emit modelsChanged();
        }
        _busy = false;
        emit busyChanged();
        emit completed(id, info.value("error").toString());
    });
}

int MagTargetLibrary::_index(const QString& id) const
{
    for (int i = 0; i < _models.size(); ++i)
        if (_models.at(i).toMap().value("id") == id)
            return i;
    return -1;
}

QString MagTargetLibrary::_check(const QString& name, const QString& except) const
{
    if (name.isEmpty() || name.size() > 40 || name.contains(QRegularExpression("[\\x00-\\x1f]")))
        return tr("请输入 1 至 40 个字符的名称");
    for (const auto& v : _models) {
        const auto info = v.toMap();
        if (info.value("id") != except && !info.value("title").toString().compare(name, Qt::CaseInsensitive))
            return tr("已有同名模型");
    }
    return {};
}

void MagTargetLibrary::importFile(const QUrl& url, const QString& name, const QString& category, double length, int bow,
                                  int upAxis)
{
    if (_busy)
        return;
    const QString title = name.trimmed();
    const QString error = _check(title);
    if (!error.isEmpty() || !url.isLocalFile() ||
        (category != "surface" && category != "underwater" && category != "fixed") || !std::isfinite(length) ||
        length < 0 || upAxis < 0 || upAxis > 2 || bow % 90 || std::abs(double(bow)) > 180) {
        emit completed({}, error.isEmpty() ? tr("请检查文件与模型参数") : error);
        return;
    }
    const QString id = "user_" + QUuid::createUuid().toString(QUuid::Id128);
    QVariantMap info{{"id", id}, {"title", title}, {"category", category}, {"bow", bow}, {"upAxis", upAxis}};
    _busy = true;
    emit busyChanged();
    _watcher.setFuture(QtConcurrent::run(convert, _dir, url.toLocalFile(), info, length));
}

QString MagTargetLibrary::renameModel(const QString& id, const QString& name)
{
    const int index = _index(id);
    if (_busy || index < 0)
        return tr("模型不可用");
    const auto title = name.trimmed();
    const QString error = _check(title, id);
    if (!error.isEmpty())
        return error;
    auto info = _models.at(index).toMap();
    info["title"] = title;
    if (!writeInfo(_dir, info))
        return tr("无法保存名称");
    _models[index] = info;
    emit modelsChanged();
    return {};
}

QString MagTargetLibrary::removeModel(const QString& id)
{
    const int index = _index(id);
    if (_busy || index < 0)
        return tr("模型不可用");

    // Only the imported copy belongs to the library. Never accept a source path from QML.
    const QString base = _dir + "/" + id;
    const QFileInfo metadata(base + ".json");
    const QFileInfo mesh(base + ".bin");
    if (QFileInfo(_dir).isSymLink() || metadata.isSymLink() || mesh.isSymLink())
        return tr("模型路径异常");

    // The small catalogue record can be restored if a locked mesh cannot be removed.
    const bool hadMetadata = metadata.exists();
    if (hadMetadata && !QFile::remove(metadata.filePath()))
        return tr("无法删除模型信息");
    if (mesh.exists() && !QFile::remove(mesh.filePath())) {
        if (hadMetadata && !writeInfo(_dir, _models.at(index).toMap()))
            return tr("模型信息恢复失败，请检查目录权限");
        return tr("无法删除模型，请检查文件占用或目录权限");
    }
    _models.removeAt(index);
    emit modelsChanged();
    return {};
}

QString MagTargetLibrary::chunk(const QString& id, int offset) const
{
    const int index = _index(id);
    if (index < 0 || offset < 0 || offset % packetBytes)
        return {};
    QFile in(_dir + "/" + id + ".bin");
    const qint64 total = _models.at(index).toMap().value("faces").toInt() * faceBytes;
    if (offset >= total || QFileInfo(in).isSymLink() || !in.open(QIODevice::ReadOnly) || in.size() != total ||
        !in.seek(offset))
        return {};
    return QString::fromLatin1(in.read(packetBytes).toBase64());
}

namespace {
struct PreviewVertex
{
    float position[3];
    float normal[3];
    float color[4];
};

// Read the same Z-up, packed mesh used by MagTwinTargets. Work only on local copies:
// the view can be destroyed at any time, including during an import or deletion.
QByteArray previewVertices(const QString& path, int faces)
{
    QFile file(path);
    if (faces < 1 || faces > maxFaces || QFileInfo(file).isSymLink() || !file.open(QIODevice::ReadOnly) ||
        file.size() != faces * faceBytes)
        return {};
    const auto mesh = file.read(faces * faceBytes);
    if (mesh.size() != faces * faceBytes)
        return {};
    const auto* data = reinterpret_cast<const uchar*>(mesh.constData());
    float radius2 = 0;
    for (int i = 0; i < faces * 3; ++i) {
        float r2 = 0;
        for (int j = 0; j < 3; ++j) {
            const float v = qFromLittleEndian<float>(data + i * 16 + j * 4);
            if (!std::isfinite(v) || std::abs(v) > 5000)
                return {};
            r2 += v * v;
        }
        radius2 = std::max(radius2, r2);
    }
    if (radius2 < 1e-10f)
        return {};
    const float scale = 50.f / std::sqrt(radius2);
    QByteArray bytes(faces * 3 * sizeof(PreviewVertex), Qt::Uninitialized);
    for (int face = 0; face < faces; ++face) {
        QVector3D v[3];
        const auto* triangle = data + face * faceBytes;
        for (int i = 0; i < 3; ++i)
            for (int j = 0; j < 3; ++j)
                v[i][j] = scale * qFromLittleEndian<float>(triangle + 16 * i + 4 * j);
        const QVector3D normal = QVector3D::normal(v[0], v[1], v[2]);
        for (int i = 0; i < 3; ++i) {
            PreviewVertex vertex{};
            for (int j = 0; j < 3; ++j) {
                vertex.position[j] = v[i][j];
                vertex.normal[j] = normal[j];
                vertex.color[j] = triangle[16 * i + 12 + j] / 255.f;
            }
            vertex.color[3] = 1.f;
            std::memcpy(bytes.data() + (face * 3 + i) * sizeof(vertex), &vertex, sizeof(vertex));
        }
    }
    return bytes;
}
}  // namespace

MagTargetGeometry::MagTargetGeometry(QQuick3DObject* parent) : QQuick3DGeometry(parent)
{
    connect(&_reader, &QFutureWatcher<QByteArray>::finished, this, [this] {
        if (_pending) {
            _start();
            return;
        }
        const auto bytes = _reader.result();
        if (!bytes.isEmpty()) {
            setStride(sizeof(PreviewVertex));
            setPrimitiveType(PrimitiveType::Triangles);
            addAttribute(Attribute::PositionSemantic, offsetof(PreviewVertex, position), Attribute::F32Type);
            addAttribute(Attribute::NormalSemantic, offsetof(PreviewVertex, normal), Attribute::F32Type);
            addAttribute(Attribute::ColorSemantic, offsetof(PreviewVertex, color), Attribute::F32Type);
            setBounds({-50, -50, -50}, {50, 50, 50});
            setVertexData(bytes);
            update();
        }
        _loading = false;
        emit statusChanged();
    });
}

void MagTargetGeometry::load(MagTargetLibrary* library, const QString& id)
{
    clear();
    update();
    const int index = library ? library->_index(id) : -1;
    _path = index < 0 ? QString() : library->_dir + "/" + id + ".bin";
    _faces = index < 0 ? 0 : library->_models.at(index).toMap().value("faces").toInt();
    // Coalesce rapid selections, never publish the previous model under a new name.
    if (_loading)
        _pending = true;
    else
        _start();
}

void MagTargetGeometry::_start()
{
    _pending = false;
    _loading = !_path.isEmpty();
    if (_loading)
        _reader.setFuture(QtConcurrent::run(previewVertices, _path, _faces));
    emit statusChanged();
}

MagSoftwarePreview::MagSoftwarePreview(QQuickItem* parent) : QQuickPaintedItem(parent)
{
    connect(this, &MagSoftwarePreview::viewChanged, this, [this] { update(); });
}

void MagSoftwarePreview::useMesh(MagTargetGeometry* geometry)
{
    _vertices = geometry && geometry->ready() ? geometry->vertexData() : QByteArray{};
    update();
}

void MagSoftwarePreview::paint(QPainter* painter)
{
    if (_vertices.isEmpty() || width() < 1 || height() < 1)
        return;
    // Orthographic projection, identical orientation and fit to the Quick 3D camera.
    const QSize pixels = size().toSize().boundedTo({1024, 1024});
    const int w = pixels.width(), h = pixels.height();
    QImage frame(pixels, QImage::Format_ARGB32_Premultiplied);
    frame.fill(Qt::transparent);
    std::vector<float> depth(w * h, -std::numeric_limits<float>::infinity());
    QMatrix4x4 view;
    view.translate(w * .5f, h * .5f);
    const float scale = std::min(w, h) * _zoom / 118.f;
    view.scale(scale, -scale, scale);
    view.rotate(_angles.x(), 1, 0, 0);
    view.rotate(_angles.y(), 0, 1, 0);
    view.rotate(-90, 1, 0, 0);
    view.rotate(_angles.z(), 0, 0, 1);
    const QMatrix4x4 normalMatrix(view.normalMatrix());
    auto cross = [](QVector3D a, QVector3D b) { return a.x() * b.y() - a.y() * b.x(); };
    const auto light = QVector3D(-.35f, -.63f, .70f).normalized();
    for (qsizetype offset = 0; offset < _vertices.size(); offset += 3 * qsizetype(sizeof(PreviewVertex))) {
        PreviewVertex face[3];
        std::memcpy(face, _vertices.constData() + offset, sizeof(face));
        auto project = [&](int i) {
            const auto* p = face[i].position;
            return view.map(QVector3D(p[0], p[1], p[2]));
        };
        const auto a = project(0), b = project(1), c = project(2);
        const auto u = b - a, v = c - a;
        const float det = cross(u, v);
        if (std::abs(det) < 1e-5f)
            continue;
        const int x0 = std::max(0, qFloor(std::min({a.x(), b.x(), c.x()})));
        const int x1 = std::min(w - 1, qCeil(std::max({a.x(), b.x(), c.x()})));
        const int y0 = std::max(0, qFloor(std::min({a.y(), b.y(), c.y()})));
        const int y1 = std::min(h - 1, qCeil(std::max({a.y(), b.y(), c.y()})));
        const auto* n = face[0].normal;
        const auto normal = normalMatrix.mapVector({n[0], n[1], n[2]}).normalized();
        const float shading = .42f + .66f * std::abs(QVector3D::dotProduct(normal, light));
        auto channel = [&](int j) {
            const float color = (face[0].color[j] + face[1].color[j] + face[2].color[j]) / 3.f;
            return qBound(0, qRound(255 * std::sqrt(color * shading)), 255);
        };
        const QRgb color = qRgb(channel(0), channel(1), channel(2));
        for (int y = y0; y <= y1; ++y) {
            auto* row = reinterpret_cast<QRgb*>(frame.scanLine(y));
            for (int x = x0; x <= x1; ++x) {
                const QVector3D d(x + .5f - a.x(), y + .5f - a.y(), 0);
                const float s = cross(d, v) / det, t = cross(u, d) / det;
                if (s < 0 || t < 0 || s + t > 1)
                    continue;
                const float z = a.z() + s * u.z() + t * v.z();
                auto& nearest = depth[y * w + x];
                if (z > nearest) {
                    nearest = z;
                    row[x] = color;
                }
            }
        }
    }
    painter->drawImage(boundingRect(), frame);
}
