#include "InFlightMissionReplaceController.h"

#include "MissionController.h"
#include "MissionManager.h"
#include "PlanManager.h"
#include "MissionItem.h"
#include "PlanMasterController.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"
#include "LinkConfiguration.h"
#include "VisualMissionItem.h"
#include "ComplexMissionItem.h"
#include "MissionSettingsItem.h"
#include "Planning/MaglabMissionValidation.h"

#include <QDataStream>
#include <cmath>

namespace {
bool missionItemsEqual(const MissionItem* a, const MissionItem* b)
{
    if (!a || !b) return false;
    if (a->command() != b->command() ||
        a->frame() != b->frame() ||
        a->autoContinue() != b->autoContinue()) {
        return false;
    }
    for (int param = 1; param <= 7; ++param) {
        const double av = param == 1 ? a->param1() : param == 2 ? a->param2() :
                          param == 3 ? a->param3() : param == 4 ? a->param4() :
                          param == 5 ? a->param5() : param == 6 ? a->param6() : a->param7();
        const double bv = param == 1 ? b->param1() : param == 2 ? b->param2() :
                          param == 3 ? b->param3() : param == 4 ? b->param4() :
                          param == 5 ? b->param5() : param == 6 ? b->param6() : b->param7();
        if (std::isnan(av) && std::isnan(bv)) continue;
        if (!std::isfinite(av) || !std::isfinite(bv)) return false;
        // MISSION_ITEM_INT quantizes coordinates, other scalar fields use float.
        if (param == 5 || param == 6) {
            if (a->frame() == MAV_FRAME_MISSION ? av != bv : std::abs(av - bv) > 1.e-7) return false;
        } else if (static_cast<float>(av) != static_cast<float>(bv)) {
            return false;
        }
    }
    return true;
}
}

InFlightMissionReplaceController::InFlightMissionReplaceController(QObject* parent)
    : QObject(parent)
{
    _currentTimeout.setSingleShot(true);
    _currentTimeout.setInterval(3000);
    connect(&_currentTimeout, &QTimer::timeout, this, [this]() {
        if (!_busy) {
            return;
        }
        _finishWithError(tr("飞控已接收任务，未确认当前航点。请核对飞机状态。"));
    });
    _appendTimer.setSingleShot(true);
    _appendTimer.setInterval(750);
    connect(&_appendTimer, &QTimer::timeout, this, &InFlightMissionReplaceController::_startPartialUpload);
}

InFlightMissionReplaceController::~InFlightMissionReplaceController()
{
    _detachTransfer();
    _clearPending();
}

void InFlightMissionReplaceController::_detachTransfer()
{
    _currentTimeout.stop();
    _appendTimer.stop();
    _awaitingAck = false;
    disconnect(_currentReport);
    if (_targetVehicle) {
        disconnect(_targetVehicle, nullptr, this, nullptr);
        if (auto* manager = _targetVehicle->missionManager()) disconnect(manager, nullptr, this, nullptr);
    }
    _targetVehicle.clear();
}

bool InFlightMissionReplaceController::_sameTarget() const
{
    auto* vehicle = _vehicle();
    if (!vehicle || vehicle != _targetVehicle || !vehicle->vehicleLinkManager() ||
        vehicle->vehicleLinkManager()->communicationLost() ||
        vehicle->flying() != _preview.value("flying").toBool() ||
        vehicle->armed() != _preview.value("armed").toBool() ||
        vehicle->flightMode() != _preview.value("mode").toString()) return false;
    const auto link = vehicle->vehicleLinkManager()->primaryLink().lock();
    return link && link->linkConfiguration() && !link->linkConfiguration()->isHighLatency();
}

static QByteArray serializeItems(const QList<MissionItem*>& items)
{
    QByteArray bytes;
    QDataStream out(&bytes, QIODevice::WriteOnly);
    out << qint64(items.size());
    for (const auto* item : items) {
        out << item->sequenceNumber() << int(item->command()) << int(item->frame()) << item->autoContinue()
            << item->param1() << item->param2() << item->param3() << item->param4()
            << item->param5() << item->param6() << item->param7();
    }
    return bytes;
}

QByteArray InFlightMissionReplaceController::_snapshot() const
{
    return serializeItems(_pendingItems) + serializeItems(_partialReplaceItems) + serializeItems(_partialAppendItems);
}

QByteArray InFlightMissionReplaceController::_baseline() const
{
    auto* vehicle = _vehicle();
    auto* manager = vehicle ? vehicle->missionManager() : nullptr;
    return manager ? serializeItems(manager->missionItems()) : QByteArray();
}

void InFlightMissionReplaceController::setPlanMasterController(QObject* controller)
{
    if (_planMasterController == controller) {
        return;
    }
    _clearPending();
    _ready = false;
    _preview.clear();
    if (_busy) _finishWithError(tr("规划控制器已切换，请重新读取任务"));
    if (_planMasterController) disconnect(_planMasterController, nullptr, this, nullptr);
    _planMasterController = qobject_cast<PlanMasterController*>(controller);
    if (_planMasterController) {
        connect(_planMasterController, &PlanMasterController::managerVehicleChanged, this, [this]() {
            if (_busy) _finishWithError(tr("目标飞机已更换，已停止后续操作。请核对原飞机任务。"));
            else reset();
        });
    }
    emit planMasterControllerChanged();
    emit previewChanged();
}

void InFlightMissionReplaceController::setCurrentMissionController(MissionController* controller)
{
    if (_currentMissionController == controller) {
        return;
    }
    _currentMissionController = controller;
    emit currentMissionControllerChanged();
    if (_ready && !_busy) {
        _ready = false;
        _preview.clear();
        emit previewChanged();
    }
}

void InFlightMissionReplaceController::setPlanOnly(bool planOnly)
{
    if (_busy) return;
    if (_planOnly != planOnly) {
        _planOnly = planOnly;
        _ready = false;
        _hasChanges = false;
        _preview.clear();
        if (_planOnly && _updateMode == 1) {
            _updateMode = 0;
            emit updateModeChanged();
        }
        emit planOnlyChanged();
        emit previewChanged();
    }
}

void InFlightMissionReplaceController::setUpdateMode(int mode)
{
    if (_busy) return;
    mode = mode == 1 ? 1 : 0;
    if (_updateMode != mode) {
        _updateMode = mode;
        _ready = false;
        _hasChanges = false;
        _preview.clear();
        _clearPending();
        emit updateModeChanged();
        emit previewChanged();
    }
}

Vehicle* InFlightMissionReplaceController::_vehicle() const
{
    return _planMasterController ? _planMasterController->managerVehicle() : nullptr;
}

void InFlightMissionReplaceController::_setBusy(bool busy)
{
    if (_busy != busy) {
        _busy = busy;
        emit busyChanged();
    }
}

void InFlightMissionReplaceController::_setStatus(const QString& status)
{
    if (_statusText != status) {
        _statusText = status;
        emit statusTextChanged();
    }
}

void InFlightMissionReplaceController::_setError(const QString& error)
{
    if (_errorString != error) {
        _errorString = error;
        emit errorStringChanged();
    }
}

void InFlightMissionReplaceController::_clearPending()
{
    qDeleteAll(_pendingItems);
    _pendingItems.clear();
    qDeleteAll(_partialReplaceItems);
    _partialReplaceItems.clear();
    qDeleteAll(_partialAppendItems);
    _partialAppendItems.clear();
    _partialUploading = false;
    _partialUpdateStart = -1;
    _partialAppendStart = -1;
}

void InFlightMissionReplaceController::_finishWithError(const QString& error)
{
    _detachTransfer();
    _clearPending();
    _ready = false;
    _uploading = false;
    _currentCommandSent = false;
    _hasChanges = false;
    _partialUploading = false;
    _preview.clear();
    _setBusy(false);
    _setError(error);
    _setStatus({});
    emit previewChanged();
    emit finished(false);
}

void InFlightMissionReplaceController::reset()
{
    if (_busy) {
        return;
    }
    _currentCommandSent = false;
    _clearPending();
    _ready = false;
    _preview.clear();
    _preparedCurrent = -1;
    _targetCurrent = -1;
    _hasChanges = false;
    _setBusy(false);
    _setError({});
    _setStatus({});
    emit previewChanged();
}

bool InFlightMissionReplaceController::_buildSplice(QString& error)
{
    _clearPending();
    _ready = false;
    _preview.clear();
    _preparedCurrent = -1;
    _targetCurrent = -1;
    _hasChanges = false;

    PlanMasterController* pmc = _planMasterController.data();
    Vehicle* vehicle = _vehicle();
    if (!pmc || !vehicle) {
        error = tr("没有可用的飞控连接");
        return false;
    }
    if (pmc->offline() || vehicle->isOfflineEditingVehicle()) {
        error = tr("当前没有在线飞控");
        return false;
    }
    // A full replacement can be prepared on the ground. If the vehicle is
    // armed, it must not be in the middle of a non-mission flight mode.
    if (vehicle->armed() && (vehicle->missionFlightMode().isEmpty() || vehicle->flightMode() != vehicle->missionFlightMode())) {
        error = tr("全量替换只能在未解锁状态或任务模式下执行");
        return false;
    }
    if (vehicle->firmwareType() != MAV_AUTOPILOT_ARDUPILOTMEGA) {
        error = tr("飞行中航线替换首版仅支持 ArduPilot");
        return false;
    }

    const auto* planned = pmc->controllerVehicle();
    if (!planned || planned->firmwareType() != vehicle->firmwareType() || planned->vehicleClass() != vehicle->vehicleClass()) {
        error = tr("计划机型或固件不匹配，请重新读取飞控任务");
        return false;
    }
    MissionManager* manager = vehicle->missionManager();
    MissionController* mission = pmc->missionController();
    if (!manager || !mission) {
        error = tr("任务控制器不可用");
        return false;
    }
    if (manager->inProgress() || pmc->syncInProgress()) {
        error = tr("飞控任务正在同步，请稍后再试");
        return false;
    }
    if (mission->readyForSaveState() != VisualMissionItem::ReadyForSave) {
        error = tr("航线数据未就绪");
        return false;
    }
    if (!MaglabMissionValidation::validate(mission->visualItems())) {
        error = tr("计划包含无效的 LLM 输出，无法上传");
        return false;
    }
    const SharedLinkInterfacePtr sharedLink = vehicle->vehicleLinkManager()->primaryLink().lock();
    if (vehicle->vehicleLinkManager()->communicationLost() || !sharedLink || !sharedLink->linkConfiguration() || sharedLink->linkConfiguration()->isHighLatency()) {
        error = tr("当前链路不支持可靠的任务替换");
        return false;
    }

    int current = manager->currentIndex();
    if (vehicle->armed() && (current < 0 || current >= manager->missionItems().size())) {
        error = tr("当前任务序号无效");
        return false;
    }
    if (current < 0) {
        current = 0;
    }
    const int oldCount = manager->missionItems().count();
    if (oldCount <= 0) {
        error = tr("飞控任务没有可用的 Home 位置");
        return false;
    }

    MissionItem* oldHome = nullptr;
    for (MissionItem* item : manager->missionItems()) {
        if (item->sequenceNumber() == 0) {
            oldHome = item;
            break;
        }
    }
    if (!oldHome) {
        error = tr("飞控任务没有可用的 Home 位置");
        return false;
    }

    QObject owner;
    const QList<MissionItem*> newItems = mission->createMissionItems(&owner);

    // Full replacement re-executes the uploaded route from its first
    // waypoint. Preserve the planned takeoff on the ground only.
    _pendingItems.append(new MissionItem(*oldHome));
    int nextSequence = 1;
    int routeCount = 0;
    for (const MissionItem* newItem : newItems) {
        if (newItem->sequenceNumber() == 0) {
            continue;
        }
        if (newItem->command() == MAV_CMD_NAV_TAKEOFF || newItem->command() == MAV_CMD_NAV_VTOL_TAKEOFF) {
            if (nextSequence != 1) {
                error = tr("全量替换不支持航线中途起飞");
                _clearPending();
                return false;
            }
            if (vehicle->flying()) continue;
        }
        if (newItem->command() == MAV_CMD_DO_JUMP) {
            error = tr("暂不支持新航线中的 DO_JUMP 指令");
            _clearPending();
            return false;
        }
        MissionItem* copy = new MissionItem(*newItem);
        copy->setSequenceNumber(nextSequence++);
        _pendingItems.append(copy);
        ++routeCount;
    }
    if (routeCount <= 0) {
        error = tr("新航线没有可执行航点");
        _clearPending();
        return false;
    }

    // Full replacement always sets current to the first uploaded route item.
    const int newCurrent = 1;
    _hasChanges = _pendingItems.size() != oldCount;
    for (int i = 1; !_hasChanges && i < oldCount; ++i) {
        _hasChanges = !missionItemsEqual(_pendingItems.at(i), manager->missionItems().at(i));
    }

    _targetVehicle = vehicle;
    _preview["flying"] = vehicle->flying();
    _preview["vehicleId"] = vehicle->id();
    _preview["revision"] = ++_revision;
    _preview[QStringLiteral("armed")] = vehicle->armed();
    _preview[QStringLiteral("mode")] = vehicle->flightMode();
    _preview[QStringLiteral("currentIndex")] = current;
    _preview[QStringLiteral("oldCount")] = oldCount;
    _preview[QStringLiteral("prefixEnd")] = 0;
    _preview[QStringLiteral("newStart")] = 1;
    _preview[QStringLiteral("newCurrent")] = newCurrent;
    _preview[QStringLiteral("newCount")] = _pendingItems.count();
    _preview[QStringLiteral("complexBoundary")] = false;
    _preview[QStringLiteral("complexName")] = QString();
    _preview[QStringLiteral("planOnly")] = _planOnly;
    _preview[QStringLiteral("hasChanges")] = _hasChanges;

    _preparedCurrent = current;
    _targetCurrent = newCurrent;
    _ready = true;
    _setError({});
    _setStatus(_hasChanges ? QString() : tr("航线未变化"));
    emit previewChanged();
    return true;
}

bool InFlightMissionReplaceController::_buildPartialSplice(QString& error)
{
    _clearPending();
    _ready = false;
    _preview.clear();
    _preparedCurrent = -1;
    _targetCurrent = -1;
    _hasChanges = false;

    PlanMasterController* pmc = _planMasterController.data();
    Vehicle* vehicle = _vehicle();
    if (!pmc || !vehicle) {
        error = tr("没有可用的飞控连接");
        return false;
    }
    if (pmc->offline() || vehicle->isOfflineEditingVehicle()) {
        error = tr("当前没有在线飞控");
        return false;
    }
    if (_planOnly) {
        error = tr("部分更新要求编辑计划与飞控当前任务对齐；独立新航线请使用全量替换");
        return false;
    }
    // Ground preparation is safe and useful for SITL/mission setup. In
    // flight, partial writes are only allowed in mission mode.
    if (vehicle->armed() && (vehicle->missionFlightMode().isEmpty() || vehicle->flightMode() != vehicle->missionFlightMode())) {
        error = tr("部分更新只能在未解锁状态或任务模式下执行");
        return false;
    }
    if (vehicle->firmwareType() != MAV_AUTOPILOT_ARDUPILOTMEGA) {
        error = tr("部分任务更新首版仅支持 ArduPilot");
        return false;
    }

    const auto* planned = pmc->controllerVehicle();
    if (!planned || planned->firmwareType() != vehicle->firmwareType() || planned->vehicleClass() != vehicle->vehicleClass()) {
        error = tr("计划机型或固件不匹配，请重新读取飞控任务");
        return false;
    }
    MissionManager* manager = vehicle->missionManager();
    MissionController* mission = pmc->missionController();
    if (!manager || !mission) {
        error = tr("任务控制器不可用");
        return false;
    }
    if (manager->inProgress() || pmc->syncInProgress()) {
        error = tr("飞控任务正在同步，请稍后再试");
        return false;
    }
    if (mission->readyForSaveState() != VisualMissionItem::ReadyForSave) {
        error = tr("航线数据未就绪");
        return false;
    }
    if (!MaglabMissionValidation::validate(mission->visualItems())) {
        error = tr("计划包含无效的 LLM 输出，无法更新");
        return false;
    }
    const SharedLinkInterfacePtr sharedLink = vehicle->vehicleLinkManager()->primaryLink().lock();
    if (vehicle->vehicleLinkManager()->communicationLost() || !sharedLink || !sharedLink->linkConfiguration() || sharedLink->linkConfiguration()->isHighLatency()) {
        error = tr("当前链路不支持可靠的部分任务更新");
        return false;
    }

    int current = manager->currentIndex();
    const int oldCount = manager->missionItems().count();
    if (current < 0 && !vehicle->armed()) {
        current = 0;
    }
    if (current < 0 || oldCount <= 0 || current >= oldCount) {
        error = tr("无法读取有效的当前任务序号");
        return false;
    }

    auto findItem = [](const QList<MissionItem*>& items, int sequence) -> MissionItem* {
        for (MissionItem* item : items) {
            if (item->sequenceNumber() == sequence) return item;
        }
        return nullptr;
    };
    auto isTakeoff = [](const MissionItem* item) {
        return item && (item->command() == MAV_CMD_NAV_TAKEOFF ||
                        item->command() == MAV_CMD_NAV_VTOL_TAKEOFF);
    };

    MissionItem* oldHome = findItem(manager->missionItems(), 0);
    if (!oldHome) {
        error = tr("飞控任务没有可用的 Home 位置");
        return false;
    }

    QObject owner;
    const QList<MissionItem*> sourceItems = mission->createMissionItems(&owner);
    if (sourceItems.count() < 2) {
        error = tr("新计划没有可用的任务项");
        return false;
    }

    // Align an independently edited plan that omitted the vehicle Takeoff.
    // The vehicle Takeoff stays at sequence 1 and all edited route items are
    // shifted one slot. Prefix items are never written by a partial update.
    QList<MissionItem*> newItems = sourceItems;
    MissionItem* oldTakeoff = findItem(manager->missionItems(), 1);
    MissionItem* newSeq1 = findItem(sourceItems, 1);
    if (isTakeoff(oldTakeoff) && newSeq1 && !isTakeoff(newSeq1)) {
        newItems.clear();
        if (MissionItem* newHome = findItem(sourceItems, 0)) {
            MissionItem* homeCopy = new MissionItem(*newHome, &owner);
            homeCopy->setSequenceNumber(0);
            newItems.append(homeCopy);
        }
        MissionItem* takeoffCopy = new MissionItem(*oldTakeoff, &owner);
        takeoffCopy->setSequenceNumber(1);
        newItems.append(takeoffCopy);
        int nextSeq = 2;
        for (MissionItem* item : sourceItems) {
            if (item->sequenceNumber() == 0) {
                continue;
            }
            MissionItem* copy = new MissionItem(*item, &owner);
            copy->setSequenceNumber(nextSeq++);
            newItems.append(copy);
        }
    }

    // Partial update owns only the suffix after current. Prefix and current
    // must match the cached mission and are never written.
    const int updateStart = qMin(oldCount, qMax(current + 1, isTakeoff(oldTakeoff) ? 2 : 1));
    const int oldSuffixCount = oldCount - updateStart;
    const int newCount = newItems.count();
    const int newSuffixCount = newCount - updateStart;
    if (newSuffixCount < 0 || newSuffixCount < oldSuffixCount) {
        error = tr("部分更新不支持减少任务项；请使用全量替换");
        return false;
    }

    // Never splice the tail of a separate plan at the same numeric index.
    // A transmitted WGS84 coordinate is rounded to 1e-7 degrees.
    for (int seq = 1; seq < updateStart; ++seq) {
        const auto* old = findItem(manager->missionItems(), seq);
        const auto* next = findItem(newItems, seq);
        if (!missionItemsEqual(old, next)) {
            error = tr("当前及之前的航点与飞机不一致。独立航线请核对全量替换。");
            return false;
        }
    }
    int firstChanged = oldCount;
    int lastChanged = -1;
    for (int seq = updateStart; seq < newCount; ++seq) {
        auto* newItem = findItem(newItems, seq);
        auto* oldItem = seq < oldCount ? findItem(manager->missionItems(), seq) : nullptr;
        if (!newItem || (seq < oldCount && !oldItem)) {
            error = tr("任务序号不连续");
            return false;
        }
        if (isTakeoff(newItem) || newItem->command() == MAV_CMD_DO_JUMP) {
            error = tr("部分更新不支持起飞或跳转指令");
            return false;
        }
        if (oldItem && !missionItemsEqual(oldItem, newItem)) {
            firstChanged = qMin(firstChanged, seq);
            lastChanged = seq;
        }
    }
    // Allocate only after all validation succeeds. Do not rewrite an unchanged
    // suffix on append-only updates.
    for (int seq = firstChanged; seq <= lastChanged; ++seq) {
        _partialReplaceItems.append(new MissionItem(*findItem(newItems, seq)));
    }
    for (int seq = oldCount; seq < newCount; ++seq) {
        _partialAppendItems.append(new MissionItem(*findItem(newItems, seq)));
    }
    _partialUpdateStart = firstChanged;
    _partialAppendStart = oldCount;
    _preparedCurrent = current;
    _targetCurrent = current;
    _hasChanges = !_partialReplaceItems.isEmpty() || !_partialAppendItems.isEmpty();

    _targetVehicle = vehicle;
    _preview["flying"] = vehicle->flying();
    _preview["vehicleId"] = vehicle->id();
    _preview["revision"] = ++_revision;
    _preview[QStringLiteral("armed")] = vehicle->armed();
    _preview[QStringLiteral("mode")] = vehicle->flightMode();
    _preview[QStringLiteral("currentIndex")] = current;
    _preview[QStringLiteral("oldCount")] = oldCount;
    _preview[QStringLiteral("prefixEnd")] = firstChanged - 1;
    _preview[QStringLiteral("newStart")] = firstChanged;
    _preview[QStringLiteral("newCurrent")] = current;
    _preview[QStringLiteral("newCount")] = newCount;
    _preview[QStringLiteral("updateStart")] = firstChanged;
    _preview[QStringLiteral("updateEnd")] = lastChanged;
    _preview[QStringLiteral("replaceCount")] = _partialReplaceItems.count();
    _preview[QStringLiteral("appendStart")] = oldCount;
    _preview[QStringLiteral("appendCount")] = _partialAppendItems.count();
    _preview[QStringLiteral("partial")] = true;
    _preview[QStringLiteral("appendOnly")] = _partialReplaceItems.isEmpty() && !_partialAppendItems.isEmpty();
    _preview[QStringLiteral("complexBoundary")] = false;
    _preview[QStringLiteral("complexName")] = QString();
    _preview[QStringLiteral("planOnly")] = false;
    _preview[QStringLiteral("hasChanges")] = _hasChanges;
    _ready = true;
    _setError({});
    _setStatus(_hasChanges ? QString() : tr("未检测到后续航点变化"));
    emit previewChanged();
    return true;
}

void InFlightMissionReplaceController::refreshBaseline()
{
    if (_busy) return;
    reset();
    auto* vehicle = _vehicle();
    auto* manager = vehicle ? vehicle->missionManager() : nullptr;
    auto* links = vehicle ? vehicle->vehicleLinkManager() : nullptr;
    const auto link = links ? links->primaryLink().lock() : SharedLinkInterfacePtr();
    if (!manager || _planMasterController->offline() || _planMasterController->syncInProgress()
        || manager->inProgress() || !link || !link->linkConfiguration() || link->linkConfiguration()->isHighLatency()
        || links->communicationLost()) {
        _finishWithError(tr("当前连接无法刷新任务"));
        return;
    }
    _targetVehicle = vehicle;
    _lastVehicleError.clear();
    _setBusy(true);
    _setStatus(tr("正在核对飞控任务…"));
    connect(vehicle, &QObject::destroyed, this, [this]() { _finishWithError(tr("飞机已断开")); });
    connect(manager, &PlanManager::error, this, &InFlightMissionReplaceController::_planError);
    connect(manager, &PlanManager::newMissionItemsAvailable, this, [this, manager](bool removed) {
        if (removed || !_targetVehicle || _vehicle() != _targetVehicle || !_lastVehicleError.isEmpty()
            || manager->missionItems().isEmpty()) {
            _finishWithError(_lastVehicleError.isEmpty() ? tr("飞控没有可用任务") : _lastVehicleError);
            return;
        }
        _detachTransfer();
        _setBusy(false);
        prepare();
    });
    // Reading via PlanMasterController requests replacement of the editing model
    // (plus fence/rally). Refresh only the per-vehicle mission cache here.
    manager->loadFromVehicle();
}

void InFlightMissionReplaceController::prepare()
{
    if (_busy) return;
    _setBusy(true);
    QString error;
    _confirmedBaseline = _baseline();
    const bool ok = _updateMode == 1 ? _buildPartialSplice(error) : _buildSplice(error);
    _setBusy(false);
    if (!ok) {
        _finishWithError(error);
    }
}

void InFlightMissionReplaceController::uploadReplacement()
{
    if (_busy) {
        return;
    }
    const bool partialRequested = _updateMode == 1;
    if (!_ready || (partialRequested
                    ? (_partialReplaceItems.isEmpty() && _partialAppendItems.isEmpty())
                    : _pendingItems.isEmpty())) {
        _finishWithError(tr("请先预览并确认替换方案"));
        return;
    }
    if (!_hasChanges) {
        _finishWithError(tr("未检测到航线修改，不需要上传"));
        return;
    }

    if (!_sameTarget()) {
        _finishWithError(tr("飞机、链路或飞行状态已变化，请重新预览"));
        return;
    }
    if (_confirmedBaseline != _baseline()) {
        _finishWithError(tr("飞控任务已变化，请刷新预览"));
        return;
    }
    auto confirmed = _preview;
    const auto sentItems = _snapshot();
    QString rebuildError;
    if (!(partialRequested ? _buildPartialSplice(rebuildError) : _buildSplice(rebuildError))) {
        _finishWithError(rebuildError);
        return;
    }
    confirmed["revision"] = _preview.value("revision");
    if (_preview != confirmed || sentItems != _snapshot()) {
        _finishWithError(tr("计划或当前航点已变化，请重新预览"));
        return;
    }
    if (!_hasChanges) {
        _finishWithError(tr("未检测到航线修改，不需要上传"));
        return;
    }

    Vehicle* vehicle = _vehicle();
    MissionManager* manager = vehicle ? vehicle->missionManager() : nullptr;
    if (!vehicle || !manager) {
        _finishWithError(tr("飞控任务管理器不可用"));
        return;
    }
    const int managerCurrent = manager->currentIndex();
    if (manager->inProgress() ||
        (managerCurrent >= 0 && managerCurrent != _preparedCurrent)) {
        _finishWithError(tr("当前任务序号已变化，请重新预览"));
        return;
    }

    _setBusy(true);
    _uploading = true;
    _partialUploading = partialRequested;
    _setError({});
    _setStatus(partialRequested ? tr("正在执行 MAVLink 部分任务更新…")
                                : tr("正在全量上传替换后的任务…"));
    emit previewChanged();

    disconnect(manager, &MissionManager::sendComplete, this, &InFlightMissionReplaceController::_sendComplete);
    disconnect(manager, &MissionManager::currentIndexChanged, this, &InFlightMissionReplaceController::_currentIndexChanged);
    disconnect(manager, &PlanManager::error, this, &InFlightMissionReplaceController::_planError);
    _lastVehicleError.clear();
    connect(vehicle, &QObject::destroyed, this, [this]() {
        if (_busy) _finishWithError(tr("目标飞机已断开，请核对任务"));
    });
    connect(manager, &MissionManager::sendComplete, this, &InFlightMissionReplaceController::_sendComplete);
    connect(manager, &MissionManager::currentIndexChanged, this, &InFlightMissionReplaceController::_currentIndexChanged);
    connect(manager, &PlanManager::error, this, &InFlightMissionReplaceController::_planError);

    if (partialRequested) {
        _startPartialUpload();
        return;
    }

    // PlanManager takes ownership of the items; do not delete them after this call.
    const QList<MissionItem*> items = _pendingItems;
    _pendingItems.clear();
    _awaitingAck = true;
    manager->writeMissionItems(items);
}

void InFlightMissionReplaceController::_startPartialUpload()
{
    MissionManager* manager = _vehicle() ? _vehicle()->missionManager() : nullptr;
    if (!manager) {
        _finishWithError(tr("飞控任务管理器不可用"));
        return;
    }

    if (!_sameTarget() || manager->inProgress() ||
        (_targetVehicle->armed() && manager->currentIndex() != _preparedCurrent) ||
        (!_partialAppendItems.isEmpty() && manager->missionItems().size() != _partialAppendStart)) {
        _finishWithError(tr("任务状态已变化，已停止后续写入。请重新读取飞控任务。"));
        return;
    }
    // Replace an existing contiguous range first.
    if (!_partialReplaceItems.isEmpty()) {
        const QList<MissionItem*> items = _partialReplaceItems;
        _partialReplaceItems.clear();
        _setStatus(tr("部分更新：替换序号 %1..%2")
                   .arg(_partialUpdateStart).arg(_partialUpdateStart + items.count() - 1));
        _awaitingAck = true;
        manager->writePartialMissionItems(_partialUpdateStart, items);
        return;
    }

    // ArduPilot only permits one appended item per partial-list transaction.
    if (!_partialAppendItems.isEmpty()) {
        MissionItem* item = _partialAppendItems.takeFirst();
        const int sequence = _partialAppendStart++;
        _setStatus(tr("部分更新：追加序号 %1").arg(sequence));
        _awaitingAck = true;
        manager->writePartialMissionItems(sequence, QList<MissionItem*>{ item });
        return;
    }

    _finishPartialSuccess();
}

void InFlightMissionReplaceController::_finishPartialSuccess()
{
    _detachTransfer();
    _uploading = false;
    _partialUploading = false;
    _ready = false;
    _preview.clear();
    _setBusy(false);
    _setStatus(tr("飞控已确认部分更新 · 未切换执行序号"));
    _hasChanges = false;
    emit previewChanged();
    emit finished(true);
}

void InFlightMissionReplaceController::_finishSuccess(int currentIndex)
{
    _detachTransfer();
    _uploading = false;
    _currentCommandSent = false;
    _ready = false;
    _preview.clear();
    _setBusy(false);
    _setStatus(tr("替换完成，当前任务序号为 %1").arg(currentIndex));
    _hasChanges = false;
    emit previewChanged();
    emit finished(true);
}

void InFlightMissionReplaceController::_planError(int errorCode, const QString& errorMsg)
{
    Q_UNUSED(errorCode)
    _lastVehicleError = errorMsg;
}

void InFlightMissionReplaceController::_sendComplete(bool error)
{
    if (!_uploading || !_awaitingAck) return;
    _awaitingAck = false;
    if (error || !_sameTarget()) {
        const auto detail = _lastVehicleError.isEmpty() ? tr("传输中断或飞机状态变化") : _lastVehicleError;
        _finishWithError(tr("%1。请重新读取任务，核对已写入项。").arg(detail));
        return;
    }
    if (_partialUploading) {
        if (_partialAppendItems.isEmpty()) {
            _finishPartialSuccess();
        } else {
            _appendTimer.start();
        }
        return;
    }

    Vehicle* vehicle = _vehicle();
    // currentIndexChanged alone cannot confirm a repeated sequence number.
    _currentReport = connect(vehicle, &Vehicle::mavlinkMessageReceived, this, [this](const mavlink_message_t& message) {
        if (message.msgid == MAVLINK_MSG_ID_MISSION_CURRENT && _targetVehicle &&
            message.sysid == _targetVehicle->id() && message.compid == _targetVehicle->defaultComponentId()) {
            _currentIndexChanged(mavlink_msg_mission_current_get_seq(&message));
        }
    });
    _setStatus(tr("上传完成，正在设置当前航点…"));
    _currentCommandSent = true;
    _currentTimeout.start();
    vehicle->setCurrentMissionSequence(_targetCurrent);
}

void InFlightMissionReplaceController::_currentIndexChanged(int index)
{
    if (!_busy || !_currentCommandSent || _targetCurrent < 0 || index != _targetCurrent) {
        return;
    }
    if (_sameTarget()) _finishSuccess(index);
}
