/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "SpiralPlanStrategy.h"
#include "SpiralMissionItemBuilder.h"
#include "PlanParameterValidation.h"

#include <QtMath>
#include <QGeoCoordinate>
#include <limits>

SpiralPlanStrategy::SpiralPlanStrategy(QObject* parent)
    : LLMPlanStrategy(parent)
    , _startRadius(0, QStringLiteral("startRadius"), FactMetaData::valueTypeDouble, this)
    , _spacing(0, QStringLiteral("spacing"), FactMetaData::valueTypeDouble, this)
    , _turns(0, QStringLiteral("turns"), FactMetaData::valueTypeDouble, this)
    , _altitude(0, QStringLiteral("altitude"), FactMetaData::valueTypeDouble, this)
    , _direction(0, QStringLiteral("direction"), FactMetaData::valueTypeInt32, this)
    , _flightSpeed(0, QStringLiteral("flightSpeed"), FactMetaData::valueTypeDouble, this)
    , _altitudeMode(0, QStringLiteral("altitudeMode"), FactMetaData::valueTypeInt32, this)
    , _maxBankAngle(0, QStringLiteral("maxBankAngle"), FactMetaData::valueTypeDouble, this)
    , _rotationAngle(0, QStringLiteral("rotationAngle"), FactMetaData::valueTypeDouble, this)
{
    _initMetaData();

    connect(&_startRadius, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_spacing, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_turns, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_altitude, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_direction, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_rotationAngle, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_flightSpeed, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
    connect(&_maxBankAngle, &Fact::valueChanged, this, &SpiralPlanStrategy::_recomputeIfReady);
}

void SpiralPlanStrategy::_initMetaData()
{
    _startRadiusMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _startRadiusMetaData->setShortDescription(tr("First Arc Radius (0 = spacing)"));
    _startRadiusMetaData->setRawMin(0.0);
    _startRadiusMetaData->setRawMax(1000.0);
    _startRadiusMetaData->setRawDefaultValue(0.0);
    _startRadiusMetaData->setDecimalPlaces(1);
    _startRadiusMetaData->setRawUnits("m");
    _startRadius.setMetaData(_startRadiusMetaData, true);

    _spacingMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _spacingMetaData->setShortDescription(tr("Spacing"));
    _spacingMetaData->setRawMin(1.0);
    _spacingMetaData->setRawMax(500.0);
    _spacingMetaData->setRawDefaultValue(25.0);
    _spacingMetaData->setDecimalPlaces(1);
    _spacingMetaData->setRawUnits("m");
    _spacing.setMetaData(_spacingMetaData, true);

    _turnsMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _turnsMetaData->setShortDescription(tr("Turns"));
    _turnsMetaData->setRawMin(0.5);
    _turnsMetaData->setRawMax(50.0);
    _turnsMetaData->setRawDefaultValue(5.0);
    _turnsMetaData->setDecimalPlaces(1);
    _turns.setMetaData(_turnsMetaData, true);

    _altitudeMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _altitudeMetaData->setShortDescription(tr("Altitude"));
    _altitudeMetaData->setRawMin(0.0);
    _altitudeMetaData->setRawMax(400.0);
    _altitudeMetaData->setRawDefaultValue(80.0);
    _altitudeMetaData->setDecimalPlaces(1);
    _altitudeMetaData->setRawUnits("m");
    _altitude.setMetaData(_altitudeMetaData, true);

    _directionMetaData = new FactMetaData(FactMetaData::valueTypeInt32, this);
    _directionMetaData->setShortDescription(tr("Direction"));
    _directionMetaData->setRawDefaultValue(0);
    _directionMetaData->setEnumInfo(QStringList{tr("顺时针"), tr("逆时针")}, {0, 1});
    _direction.setMetaData(_directionMetaData, true);

    _flightSpeedMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _flightSpeedMetaData->setShortDescription(tr("Requested Flight Speed"));
    _flightSpeedMetaData->setRawMin(1.0);
    _flightSpeedMetaData->setRawMax(30.0);
    _flightSpeedMetaData->setRawDefaultValue(8.0);
    _flightSpeedMetaData->setDecimalPlaces(1);
    _flightSpeedMetaData->setRawUnits("m/s");
    _flightSpeed.setMetaData(_flightSpeedMetaData, true);

    _altitudeModeMetaData = new FactMetaData(FactMetaData::valueTypeInt32, this);
    _altitudeModeMetaData->setShortDescription(tr("Altitude Mode"));
    _altitudeModeMetaData->setRawDefaultValue(0);
    _altitudeModeMetaData->setEnumInfo(QStringList{tr("相对起飞点"), tr("海拔"), tr("离地")}, {0, 1, 2});
    _altitudeMode.setMetaData(_altitudeModeMetaData, true);

    _maxBankAngleMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _maxBankAngleMetaData->setShortDescription(tr("Maximum Bank Angle"));
    _maxBankAngleMetaData->setRawMin(5.0);
    _maxBankAngleMetaData->setRawMax(35.0);
    _maxBankAngleMetaData->setRawDefaultValue(25.0);
    _maxBankAngleMetaData->setDecimalPlaces(1);
    _maxBankAngleMetaData->setRawUnits(QStringLiteral("°"));
    _maxBankAngle.setMetaData(_maxBankAngleMetaData, true);

    _rotationAngleMetaData = new FactMetaData(FactMetaData::valueTypeDouble, this);
    _rotationAngleMetaData->setShortDescription(tr("Rotation"));
    _rotationAngleMetaData->setRawMin(0.0);
    _rotationAngleMetaData->setRawMax(360.0);
    _rotationAngleMetaData->setRawDefaultValue(0.0);
    _rotationAngleMetaData->setDecimalPlaces(0);
    _rotationAngleMetaData->setRawUnits(QStringLiteral("°"));
    _rotationAngle.setMetaData(_rotationAngleMetaData, true);
}

QList<Fact*> SpiralPlanStrategy::facts()
{
    return {&_startRadius, &_spacing, &_turns, &_altitude, &_altitudeMode,
            &_direction, &_rotationAngle, &_flightSpeed, &_maxBankAngle};
}

double SpiralPlanStrategy::specifiedFlightSpeed() const
{
    return _flightSpeed.rawValue().toDouble();
}

double SpiralPlanStrategy::firstArcRadius() const
{
    return _firstArcRadius;
}

double SpiralPlanStrategy::safeEntrySpeed() const
{
    return _cruiseSpeed;
}

double SpiralPlanStrategy::requestedEntryBankAngle() const
{
    const double speed = qMax(0.0, specifiedFlightSpeed());
    if (_firstArcRadius <= 1e-6) {
        return 90.0;
    }
    return qRadiansToDegrees(qAtan((speed * speed) / (kGravity * _firstArcRadius)));
}

bool SpiralPlanStrategy::entrySpeedLimited() const
{
    return safeEntrySpeed() + 0.05 < specifiedFlightSpeed();
}

double SpiralPlanStrategy::estimatedFlightTime() const
{
    return _cruiseSpeed > 0.0 ? 0.5 + _complexDistance / _cruiseSpeed : 0.0;
}

void SpiralPlanStrategy::recomputeGeometry(const QGeoCoordinate& center)
{
    _lastCenter = center;
    _recomputeIfReady();
}

void SpiralPlanStrategy::_recomputeIfReady()
{
    if (!_lastCenter.isValid()) {
        return;
    }

    const double spacing = _spacing.rawValue().toDouble();
    const double turns = _turns.rawValue().toDouble();
    const int direction = _direction.rawValue().toInt();
    const double rotation = _rotationAngle.rawValue().toDouble();
    const double configuredFirstRadius = _startRadius.rawValue().toDouble();

    _wingPath.clear();
    if (!PlanParameterValidation::spiral(saveParams())) {
        _displayPath.clear();
        _arcBoundaryPoints.clear();
        _cruiseSpeed = 0.0;
        _arcSegments.clear();
        _lastItemCount = 0;
        _complexDistance = 0.0;
        emit geometryChanged();
        emit complexDistanceChanged();
        emit lastSequenceNumberChanged();
        return;
    }

    // The attachment defines r_k = r_0 + k*s/2. A zero r_0 means "use
    // spacing", which gives the documented r_0=s default without hiding a
    // geometry change from the operator.
    _firstArcRadius = qMax(1.0, configuredFirstRadius > 0.0 ? configuredFirstRadius : spacing);
    const double totalTheta = turns * 2.0 * M_PI;
    const int halfTurnCount = qMax(1, qCeil(turns * 2.0));

    double sampleDistance = qBound(6.0, spacing * 0.25, 12.0);
    double estimatedLength = 0.0;
    for (int arc = 0; arc < halfTurnCount; ++arc) {
        const double arcStart = arc * M_PI;
        const double arcSweep = qMin(M_PI, totalTheta - arcStart);
        const double arcRadius = _firstArcRadius + arc * spacing * 0.5;
        estimatedLength += arcRadius * qMax(arcSweep, 0.0);
    }
    if (sampleDistance > 0.0 && estimatedLength / sampleDistance > kMaxPoints) {
        sampleDistance = estimatedLength / static_cast<double>(kMaxPoints);
    }

    _displayPath.clear();
    _arcSegments.clear();
    _arcBoundaryPoints.clear();
    _complexDistance = 0.0;

    const double directionSign = (direction == 0) ? 1.0 : -1.0;
    const double maxAngularStep = qDegreesToRadians(kMaxAngularStepDeg);
    QGeoCoordinate previousPoint;
    bool firstPoint = true;
    // Very short consecutive legs keep ArduPlane steering toward a moving
    // tangent. Fit longer chords, constrained by the survey line spacing.
    const double maxSagitta = qMin(spacing * 0.5, 10.0);
    bool wingFits = true;

    for (int arc = 0; arc < halfTurnCount; ++arc) {
        const double arcStart = arc * M_PI;
        const double arcSweep = qMin(M_PI, totalTheta - arcStart);
        if (arcSweep <= 1e-9) {
            break;
        }

        // Adjacent circle centres alternate by s/4 about the requested centre.
        // Their separation is s/2, equal to r_(k+1)-r_k, so position and
        // tangent are continuous at every pi boundary.
        const double centerAzimuth = rotation + (arc + 1) * 180.0;
        const QGeoCoordinate arcCenter =
                _lastCenter.atDistanceAndAzimuth(spacing * 0.25, centerAzimuth);
        const double arcRadius = _firstArcRadius + arc * spacing * 0.5;
        const double boundaryAzimuth =
                rotation + directionSign * qRadiansToDegrees(arcStart);
        _arcBoundaryPoints.append(
                arcCenter.atDistanceAndAzimuth(arcRadius, boundaryAzimuth));

        LLMArcSegment segment;
        segment.center = arcCenter;
        segment.radius = arcRadius;
        segment.startAngleDeg =
                rotation + directionSign * qRadiansToDegrees(arcStart);
        segment.sweepAngleDeg = qRadiansToDegrees(arcSweep);
        segment.clockwise = (direction == 0);
        _arcSegments.append(segment);

        if (wingFits) {
            const double step = qMin(qDegreesToRadians(45.0),
                                     2.0 * qAcos(qMax(0.0, 1.0 - maxSagitta / arcRadius)));
            const int legs = qMax(1, qCeil(arcSweep / step));
            if (_wingPath.size() + legs + (arc == 0 ? 1 : 0) > kMaxPoints) {
                _wingPath.clear();
                wingFits = false;
            } else {
                for (int i = arc == 0 ? 0 : 1; i <= legs; ++i) {
                    const double azimuth = boundaryAzimuth + directionSign * segment.sweepAngleDeg * i / legs;
                    _wingPath.append(arcCenter.atDistanceAndAzimuth(arcRadius, azimuth));
                }
            }
        }

        const double angularStep =
                qMin(sampleDistance / qMax(arcRadius, 0.1), maxAngularStep);
        const int samples = qMax(1, static_cast<int>(qCeil(arcSweep / angularStep)));

        for (int sample = (arc == 0 ? 0 : 1); sample <= samples; ++sample) {
            const double localTheta = arcSweep * sample / samples;
            const double pointAzimuth =
                    rotation + directionSign * qRadiansToDegrees(arcStart + localTheta);
            const QGeoCoordinate point =
                    arcCenter.atDistanceAndAzimuth(arcRadius, pointAzimuth);
            _displayPath.append(point);
            if (!firstPoint) {
                _complexDistance += previousPoint.distanceTo(point);
            }
            previousPoint = point;
            firstPoint = false;
        }
    }

    if (!_displayPath.isEmpty()) {
        _arcBoundaryPoints.append(_displayPath.last());
    }
    _updateCruiseSpeed();
    _recomputeMissionItemCount();

    emit geometryChanged();
    emit complexDistanceChanged();
    emit lastSequenceNumberChanged();
}

void SpiralPlanStrategy::_updateCruiseSpeed()
{
    const double requestedSpeed = qMax(0.3, _flightSpeed.rawValue().toDouble());
    const double bankDeg = qBound(5.0, _maxBankAngle.rawValue().toDouble(), 35.0);
    const double lateralBudget =
            qMin(kGravity * qTan(qDegreesToRadians(bankDeg)) * kBankSafetyFactor,
                 kMaxLatAccel);

    _neededAccelCmss = static_cast<float>(lateralBudget * 100.0);
    _plannedJerkMsss = static_cast<float>(qBound(1.0, lateralBudget * 1.25, 6.0));

    // The tightest arc constrains the entire scan. Avoid stepping speed between arcs.
    _cruiseSpeed = qMin(requestedSpeed, qSqrt(lateralBudget * _firstArcRadius));
}

void SpiralPlanStrategy::_recomputeMissionItemCount()
{
    _lastItemCount = SpiralMissionItemBuilder::itemCount(*this, false, {false, true, false});
}

double SpiralPlanStrategy::minAMSLAltitude() const
{
    return _altitude.rawValue().toDouble();
}

double SpiralPlanStrategy::maxAMSLAltitude() const
{
    return _altitude.rawValue().toDouble();
}

QList<MissionItem*> SpiralPlanStrategy::missionItems(double relAlt, MAV_FRAME frame, QObject* parent)
{
    return SpiralMissionItemBuilder::build(*this, false, {false, true, false}, relAlt, frame, parent);
}

QJsonObject SpiralPlanStrategy::saveParams() const
{
    QJsonObject object;
    object[QStringLiteral("startRadius")] = _startRadius.rawValue().toDouble();
    object[QStringLiteral("spacing")] = _spacing.rawValue().toDouble();
    object[QStringLiteral("turns")] = _turns.rawValue().toDouble();
    object[QStringLiteral("altitude")] = _altitude.rawValue().toDouble();
    object[QStringLiteral("direction")] = _direction.rawValue().toInt();
    object[QStringLiteral("flightSpeed")] = _flightSpeed.rawValue().toDouble();
    object[QStringLiteral("altitudeMode")] = _altitudeMode.rawValue().toInt();
    object[QStringLiteral("maxBankAngle")] = _maxBankAngle.rawValue().toDouble();
    object[QStringLiteral("rotationAngle")] = _rotationAngle.rawValue().toDouble();
    return object;
}

bool SpiralPlanStrategy::loadParams(const QJsonObject& params)
{
    if (!PlanParameterValidation::spiral(params)) {
        return false;
    }
    if (params.contains(QStringLiteral("startRadius"))) {
        _startRadius.setRawValue(params[QStringLiteral("startRadius")].toDouble());
    }
    if (params.contains(QStringLiteral("spacing"))) {
        _spacing.setRawValue(params[QStringLiteral("spacing")].toDouble());
    }
    if (params.contains(QStringLiteral("turns"))) {
        _turns.setRawValue(params[QStringLiteral("turns")].toDouble());
    }
    if (params.contains(QStringLiteral("altitude"))) {
        _altitude.setRawValue(params[QStringLiteral("altitude")].toDouble());
    }
    if (params.contains(QStringLiteral("direction"))) {
        _direction.setRawValue(params[QStringLiteral("direction")].toInt());
    }
    if (params.contains(QStringLiteral("flightSpeed"))) {
        _flightSpeed.setRawValue(params[QStringLiteral("flightSpeed")].toDouble());
    }
    if (params.contains(QStringLiteral("altitudeMode"))) {
        _altitudeMode.setRawValue(params[QStringLiteral("altitudeMode")].toInt());
    }
    if (params.contains(QStringLiteral("maxBankAngle"))) {
        _maxBankAngle.setRawValue(params[QStringLiteral("maxBankAngle")].toDouble());
    }
    if (params.contains(QStringLiteral("rotationAngle"))) {
        _rotationAngle.setRawValue(params[QStringLiteral("rotationAngle")].toDouble());
    }
    return true;
}
