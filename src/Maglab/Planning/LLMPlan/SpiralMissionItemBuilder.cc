/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

#include "SpiralMissionItemBuilder.h"
#include "SpiralPlanStrategy.h"

#include <QtMath>

namespace {

MissionItem* changeSpeed(double speed, QObject* parent)
{
    return new MissionItem(0, MAV_CMD_DO_CHANGE_SPEED, MAV_FRAME_MISSION,
                           1, speed, -1, 0, 0, 0, 0,
                           true, false, parent);
}

} // namespace

QGeoCoordinate SpiralMissionItemBuilder::exitGuide(const LLMArcSegment& arc, int index)
{
    // ArduPlane also waits for a heading toward the following NAV command.
    // A target at the next centre can cause a full extra revolution. This
    // empirical QuadPlane SITL lead is not an exact exit constraint in wind.
    const double lead = qMin(26.0, 8.0 + 2.0 * index);
    const double bearing = arc.startAngleDeg + (arc.clockwise ? 1 : -1) * (180.0 + lead);
    return arc.center.atDistanceAndAzimuth(arc.radius, bearing);
}

QList<MissionItem*> SpiralMissionItemBuilder::build(const SpiralPlanStrategy& strategy,
                                                    bool loiterTurns,
                                                    Profile profile,
                                                    double relAlt,
                                                    MAV_FRAME frame,
                                                    QObject* parent)
{
    QList<MissionItem*> items;
    if (itemCount(strategy, loiterTurns, profile) == 0 || !qIsFinite(relAlt)) {
        return items;
    }

    // A rotorcraft ground-speed cap is not an airspeed target for a wing.
    if (!profile.wing) {
        items.append(changeSpeed(strategy.safeEntrySpeed(), parent));
    }

    if (loiterTurns) {
        if (profile.transitionLoiter) {
            items.append(new MissionItem(0, MAV_CMD_DO_VTOL_TRANSITION, MAV_FRAME_MISSION,
                                         4.0, 0, 0, 0, 0, 0, 0,
                                         true, false, parent));
        }

        const auto waypoint = [&](const QGeoCoordinate& point, double hold, double acceptance) {
            items.append(new MissionItem(0, MAV_CMD_NAV_WAYPOINT, frame, hold, acceptance, 0, 0,
                                         point.latitude(), point.longitude(), relAlt, true, false, parent));
        };
        // The loiter command contains the centre only. Establish the start bearing explicitly.
        waypoint(strategy._displayPath.first(), profile.wing ? 0.0 : 0.5, 2.0);
        int index = 0;
        for (const LLMArcSegment& arc : strategy._arcSegments) {
            // 0.5 is exactly representable by ArduPilot's fractional-turn encoding.
            constexpr double kHalfTurn = 0.5;
            const double radius = arc.clockwise ? arc.radius : -arc.radius;
            items.append(new MissionItem(0, MAV_CMD_NAV_LOITER_TURNS, frame,
                                         kHalfTurn, 1.0, radius, 1.0,
                                         arc.center.latitude(), arc.center.longitude(), relAlt,
                                         true, false, parent));
            if (profile.wing) {
                waypoint(exitGuide(arc, index++), 0.0,
                         qBound(2, qRound(arc.radius * 0.5), 255));
            }
        }

        if (profile.transitionLoiter) {
            items.append(new MissionItem(0, MAV_CMD_DO_VTOL_TRANSITION, MAV_FRAME_MISSION,
                                         3.0, 0, 0, 0, 0, 0, 0,
                                         true, false, parent));
        }
        // A VTOL transition alone is neither a destination nor a timed hold.
        const auto& exit = strategy._displayPath.last();
        if (profile.transitionLoiter) {
            waypoint(exit, 0.0, 2.0);
            if (profile.hoverAtEnd) {
                items.append(new MissionItem(0, MAV_CMD_NAV_LOITER_TIME, frame, 5, 0, 0, 0,
                                             exit.latitude(), exit.longitude(), relAlt, true, false, parent));
            }
        } else if (!profile.wing && profile.hoverAtEnd) {
            waypoint(exit, 5.0, 2.0);
        }
        return items;
    }

    const auto& path = profile.wing ? strategy.wingPath() : strategy._displayPath;
    for (int i = 0; i < path.size(); ++i) {
        const auto& point = path.at(i);
        const bool spline = i > 0 && !profile.wing && profile.nativeSpline;
        const bool settle = i == 0 && !profile.wing;
        items.append(new MissionItem(0, spline ? MAV_CMD_NAV_SPLINE_WAYPOINT : MAV_CMD_NAV_WAYPOINT, frame,
                                     settle ? 0.5 : 0.0,
                                     settle ? qBound(1.2, strategy._spacing.rawValue().toDouble() * 0.25, 2.0) : 0.0,
                                     0, 0, point.latitude(), point.longitude(), relAlt, true, false, parent));
    }
    return items;
}

int SpiralMissionItemBuilder::itemCount(const SpiralPlanStrategy& strategy,
                                        bool loiterTurns,
                                        Profile profile)
{
    if (strategy._displayPath.size() < 2 || !(strategy.safeEntrySpeed() > 0.0)) {
        return 0;
    }
    const int speedItems = profile.wing ? 0 : 1;
    if (!loiterTurns) {
        return profile.wing ? strategy.wingPath().size() : speedItems + strategy._displayPath.size();
    }
    if (strategy._arcSegments.isEmpty() || (profile.hoverAtEnd && profile.wing && !profile.transitionLoiter)
        || (!profile.wing && profile.transitionLoiter)) return 0;
    for (const auto& arc : strategy._arcSegments) {
        if (!arc.center.isValid() || !(arc.radius >= 1 && arc.radius <= 2550) || qAbs(arc.sweepAngleDeg - 180.0) > 1e-6) {
            return 0;
        }
    }
    const int arcItems = strategy._arcSegments.size() * (profile.wing ? 2 : 1);
    return speedItems + 1 + arcItems + (profile.transitionLoiter ? 3 : 0) + int(profile.hoverAtEnd);
}
