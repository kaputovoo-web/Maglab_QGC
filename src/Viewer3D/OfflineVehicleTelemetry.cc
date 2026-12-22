#include "OfflineVehicleTelemetry.h"

#include "Fact.h"
#include "LinkInterface.h"
#include "ParameterManager.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

Vehicle* OfflineVehicleTelemetry::vehicle() const
{
    return _vehicle.data();
}

void OfflineVehicleTelemetry::setVehicle(Vehicle* vehicle)
{
    if (_vehicle == vehicle) {
        return;
    }

    disconnect(_messageConnection);
    disconnect(_timeConnection);
    _vehicle = vehicle;
    _position.invalidate();
    _attitude.invalidate();
    _vtolUpdate.invalidate();
    _vtolState = MAV_VTOL_STATE_UNDEFINED;
    _simulation = false;
    _usingQuaternion = false;
    if (vehicle) {
        if (auto* time = vehicle->getFact(QStringLiteral("flightTime"))) {
            _timeConnection = connect(time, &Fact::valueChanged, this, &OfflineVehicleTelemetry::flightTimeTextChanged);
        }
        _messageConnection =
            connect(vehicle, &Vehicle::mavlinkMessageReceived, this, [this](const mavlink_message_t& message) {
                if (!_vehicle || message.sysid != _vehicle->id() || message.compid != _vehicle->compId()) {
                    return;
                }

                // Vehicle already processed the packet. Only track freshness here,
                // leaving coordinate, heading and altitude selection to Vehicle.
                switch (message.msgid) {
                    case MAVLINK_MSG_ID_EXTENDED_SYS_STATE:
                        _vtolState = mavlink_msg_extended_sys_state_get_vtol_state(&message);
                        _vtolUpdate.start();
                        break;
                    case MAVLINK_MSG_ID_SIMSTATE:
                    case MAVLINK_MSG_ID_SIM_STATE:
                        _simulation = true;
                        break;
                    case MAVLINK_MSG_ID_GLOBAL_POSITION_INT:
                        if (mavlink_msg_global_position_int_get_lat(&message) ||
                            mavlink_msg_global_position_int_get_lon(&message)) {
                            _position.start();
                        } else {
                            _position.invalidate();
                        }
                        break;
                    case MAVLINK_MSG_ID_ATTITUDE_QUATERNION:
                        _usingQuaternion = true;
                        _attitude.start();
                        break;
                    case MAVLINK_MSG_ID_ATTITUDE:
                        if (!_usingQuaternion) {
                            _attitude.start();
                        }
                        break;
                    default:
                        break;
                }
            });
    }
    emit vehicleChanged();
    emit flightTimeTextChanged();
}

bool OfflineVehicleTelemetry::isQuadPlane() const
{
    const Vehicle* vehicle = _vehicle.data();
    if (!vehicle) {
        return false;
    }
    if (vehicle->vtol()) {
        return true;
    }
    if (!vehicle->fixedWing()) {
        return false;
    }
    // Standard ArduPlane lift + cruise can advertise MAV_TYPE_FIXED_WING.
    // Read only Facts already received by QGC, including late parameter downloads.
    auto* params = vehicle->parameterManager();
    const auto name = QStringLiteral("Q_ENABLE");
    if (params && params->parameterExists(ParameterManager::defaultComponentId, name)) {
        return params->getParameter(ParameterManager::defaultComponentId, name)->rawValue().toInt() > 0;
    }
    return _vtolState >= MAV_VTOL_STATE_TRANSITION_TO_FW && _vtolState <= MAV_VTOL_STATE_FW;
}

int OfflineVehicleTelemetry::vtolState() const
{
    return _vehicle && _vtolUpdate.isValid() && _vtolUpdate.elapsed() < 3500 ? _vtolState : MAV_VTOL_STATE_UNDEFINED;
}

QString OfflineVehicleTelemetry::flightTimeText() const
{
    // The Fact is embedded in Vehicle. Never return its pointer to the JS garbage collector.
    auto* time = _vehicle ? _vehicle->getFact(QStringLiteral("flightTime")) : nullptr;
    return time ? time->cookedValueString() : QString();
}

bool OfflineVehicleTelemetry::poseFresh() const
{
    constexpr qint64 timeoutMs = 2500;
    return _vehicle && _position.isValid() && _attitude.isValid() && _position.elapsed() < timeoutMs &&
           _attitude.elapsed() < timeoutMs;
}

QString OfflineVehicleTelemetry::source() const
{
    if (!_vehicle) {
        return QStringLiteral("OFFLINE");
    }
    const auto link = _vehicle->vehicleLinkManager()->primaryLink().lock();
    if (link && link->isLogReplay()) {
        return QStringLiteral("REPLAY");
    }
    return _simulation ? QStringLiteral("SITL") : QStringLiteral("LIVE");
}
