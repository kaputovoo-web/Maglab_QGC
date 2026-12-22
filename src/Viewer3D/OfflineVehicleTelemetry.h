#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtQmlIntegration/QtQmlIntegration>

class Vehicle;

/// Track packet arrival separately from Fact changes. A stationary vehicle can
/// keep sending identical coordinates while an unrelated heartbeat cannot
/// establish that either position or attitude is still current.
class OfflineVehicleTelemetry : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_MOC_INCLUDE("Vehicle.h")
    Q_PROPERTY(Vehicle* vehicle READ vehicle WRITE setVehicle NOTIFY vehicleChanged)
    Q_PROPERTY(QString flightTimeText READ flightTimeText NOTIFY flightTimeTextChanged)

public:
    QString flightTimeText() const;
    Vehicle* vehicle() const;
    void setVehicle(Vehicle* vehicle);
    Q_INVOKABLE QString source() const;
    Q_INVOKABLE bool poseFresh() const;
    Q_INVOKABLE bool isQuadPlane() const;
    Q_INVOKABLE int vtolState() const;

signals:
    void vehicleChanged();
    void flightTimeTextChanged();

private:
    QPointer<Vehicle> _vehicle;
    QMetaObject::Connection _messageConnection;
    QMetaObject::Connection _timeConnection;
    QElapsedTimer _position;
    QElapsedTimer _attitude;
    QElapsedTimer _vtolUpdate;
    int _vtolState = 0;
    bool _simulation = false;
    bool _usingQuaternion = false;
};
