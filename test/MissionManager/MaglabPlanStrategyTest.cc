#include "MaglabPlanStrategyTest.h"

#include "Planning/LLMPlan/CustomPlanStrategy.h"
#include "Planning/LLMPlan/LLMComplexItem.h"
#include "PlanMasterController.h"
#include "Planning/LLMPlan/SpiralPlanStrategy.h"
#include "Planning/LLMPlan/SpiralMissionItemBuilder.h"
#include "Planning/LLMPlan/SquarePlanStrategy.h"

#include <QJsonArray>
#include <cmath>
#include <memory>

void MaglabPlanStrategyTest::testGeneratedOutput()
{
    for (int strategyIndex = 0; strategyIndex < 3; ++strategyIndex) {
        for (int mode = 0; mode < 3; ++mode) {
            std::unique_ptr<LLMPlanStrategy> strategy;
            switch (strategyIndex) {
            case 0: strategy = std::make_unique<SpiralPlanStrategy>(); break;
            case 1: strategy = std::make_unique<SquarePlanStrategy>(); break;
            default: strategy = std::make_unique<CustomPlanStrategy>(); break;
            }
            QJsonObject params = strategy->saveParams();
            params[QStringLiteral("altitudeMode")] = mode;
            if (strategyIndex == 2) {
                params[QStringLiteral("offsets")] = QJsonArray{
                    QJsonObject{{QStringLiteral("e"), 0}, {QStringLiteral("n"), 0}},
                    QJsonObject{{QStringLiteral("e"), 30}, {QStringLiteral("n"), 50}}};
            }
            QVERIFY(strategy->loadParams(params));
            const QGeoCoordinate center(36.0, 120.0, 50.0);
            strategy->recomputeGeometry(center);
            QVERIFY(strategy->path().size() >= 2);
            const int declaredCount = strategy->lastSequenceNumber();
            QObject owner;
            const auto frame = mode == 0 ? MAV_FRAME_GLOBAL_RELATIVE_ALT :
                               mode == 1 ? MAV_FRAME_GLOBAL : MAV_FRAME_GLOBAL_TERRAIN_ALT;
            const auto items = strategy->missionItems(80.0, frame, &owner);
            QCOMPARE(items.size(), declaredCount);
            QCOMPARE(strategy->lastSequenceNumber(), declaredCount);
            QVERIFY(!items.isEmpty());
            int navigationCount = 0;
            for (const auto* item : items) {
                QVERIFY(item);
                if (item->command() == MAV_CMD_NAV_WAYPOINT || item->command() == MAV_CMD_NAV_SPLINE_WAYPOINT) {
                    ++navigationCount;
                    QCOMPARE(item->frame(), frame);
                    QVERIFY(item->coordinate().isValid());
                    QVERIFY(std::isfinite(item->param7()));
                    QCOMPARE(item->param7(), 80.0);
                } else if (item->command() == MAV_CMD_DO_CHANGE_SPEED) {
                    QVERIFY(std::isfinite(item->param2()) && item->param2() > 0);
                } else {
                    QCOMPARE(item->command(), MAV_CMD_CONDITION_YAW);
                }
            }
            QVERIFY(navigationCount >= 2);
            const auto saved = strategy->saveParams();
            QVERIFY(strategy->loadParams(saved));
            strategy->recomputeGeometry(center);
            QCOMPARE(strategy->lastSequenceNumber(), declaredCount);
        }
    }
}


void MaglabPlanStrategyTest::testSpiralMissionItemBuilders()
{
    SpiralPlanStrategy strategy;
    QJsonObject params = strategy.saveParams();
    params[QStringLiteral("altitudeMode")] = 0;
    params[QStringLiteral("turns")] = 2.0;
    QVERIFY(strategy.loadParams(params));
    strategy.recomputeGeometry(QGeoCoordinate(36.0, 120.0, 50.0));
    QVERIFY(strategy.arcSegments().size() >= 4);

    const SpiralMissionItemBuilder::Profile copter{false, true, false};
    const SpiralMissionItemBuilder::Profile wing{true, false, false};
    const SpiralMissionItemBuilder::Profile transition{true, false, true};
    QObject splineOwner;
    const auto splineItems = SpiralMissionItemBuilder::build(
        strategy, false, copter, 80.0, MAV_FRAME_GLOBAL_RELATIVE_ALT, &splineOwner);
    QCOMPARE(splineItems.size(), SpiralMissionItemBuilder::itemCount(strategy, false, copter));
    QVERIFY(!splineItems.isEmpty());
    QCOMPARE(splineItems.first()->command(), MAV_CMD_DO_CHANGE_SPEED);
    QCOMPARE(splineItems.at(1)->command(), MAV_CMD_NAV_WAYPOINT);
    QCOMPARE(splineItems.at(2)->command(), MAV_CMD_NAV_SPLINE_WAYPOINT);

    QObject multiRotorOwner;
    const auto multiRotorItems = SpiralMissionItemBuilder::build(
        strategy, true, copter, 80.0, MAV_FRAME_GLOBAL_RELATIVE_ALT, &multiRotorOwner);
    QCOMPARE(multiRotorItems.size(), SpiralMissionItemBuilder::itemCount(strategy, true, copter));
    QCOMPARE(multiRotorItems.first()->command(), MAV_CMD_DO_CHANGE_SPEED);
    QCOMPARE(multiRotorItems.at(1)->command(), MAV_CMD_NAV_WAYPOINT);
    for (int i = 2; i < multiRotorItems.size(); ++i) {
        QCOMPARE(multiRotorItems.at(i)->command(), MAV_CMD_NAV_LOITER_TURNS);
        QCOMPARE(multiRotorItems.at(i)->param1(), 0.5);
        QCOMPARE(multiRotorItems.at(i)->param2(), 1.0);
        QVERIFY(std::isfinite(multiRotorItems.at(i)->param3()));
        QCOMPARE(multiRotorItems.at(i)->param4(), 1.0);
    }

    QVERIFY(strategy.wingPath().size() < strategy.path().size());
    QVERIFY(strategy.path().first().distanceTo(strategy.wingPath().first()) < 0.01);
    QVERIFY(strategy.path().last().distanceTo(strategy.wingPath().last()) < 0.01);
    QObject vtolOwner;
    for (bool loiter : {false, true}) {
        const auto items = SpiralMissionItemBuilder::build(strategy, loiter, wing, 80, MAV_FRAME_GLOBAL_RELATIVE_ALT, &vtolOwner);
        QCOMPARE(items.size(), SpiralMissionItemBuilder::itemCount(strategy, loiter, wing));
        QCOMPARE(items.size(), loiter ? 1 + 2 * strategy.arcSegments().size() : strategy.wingPath().size());
        for (int index = 0; index < items.size(); ++index) {
            const auto* item = items[index];
            QCOMPARE(item->command(), loiter && index % 2 ? MAV_CMD_NAV_LOITER_TURNS : MAV_CMD_NAV_WAYPOINT);
            QCOMPARE(item->param7(), 80.0);
            if (loiter && index > 0 && index % 2 == 0) {
                const int arcIndex = index / 2 - 1;
                const auto arc = strategy.arcSegments().at(arcIndex);
                const auto expected = SpiralMissionItemBuilder::exitGuide(arc, arcIndex);
                QVERIFY(item->coordinate().distanceTo(expected) < 0.01);
                QVERIFY(std::abs(expected.distanceTo(arc.center) - arc.radius) < 0.01);
            }
        }
    }
    const auto vtolItems = SpiralMissionItemBuilder::build(
        strategy, true, transition, 80.0, MAV_FRAME_GLOBAL_RELATIVE_ALT, &vtolOwner);
    QCOMPARE(vtolItems.size(), SpiralMissionItemBuilder::itemCount(strategy, true, transition));
    QCOMPARE(vtolItems.first()->command(), MAV_CMD_DO_VTOL_TRANSITION);
    QCOMPARE(vtolItems.first()->param1(), 4.0);
    QCOMPARE(vtolItems.at(vtolItems.size() - 2)->command(), MAV_CMD_DO_VTOL_TRANSITION);
    QCOMPARE(vtolItems.at(vtolItems.size() - 2)->param1(), 3.0);
    QCOMPARE(vtolItems.last()->command(), MAV_CMD_NAV_WAYPOINT);
    for (bool vtol : {false, true}) {
        const SpiralMissionItemBuilder::Profile hold{vtol, !vtol, vtol, true};
        const auto items = SpiralMissionItemBuilder::build(strategy, true, hold, 80, MAV_FRAME_GLOBAL_RELATIVE_ALT, &vtolOwner);
        QCOMPARE(items.size(), SpiralMissionItemBuilder::itemCount(strategy, true, hold));
        QCOMPARE(items.last()->command(), vtol ? MAV_CMD_NAV_LOITER_TIME : MAV_CMD_NAV_WAYPOINT);
        QCOMPARE(items.last()->param1(), 5.0);
        QCOMPARE(items.last()->param5(), strategy.path().last().latitude());
    }
    strategy.turns()->setRawValue(1.2);
    QCOMPARE(SpiralMissionItemBuilder::itemCount(strategy, true, copter), 0);
    QVERIFY(SpiralMissionItemBuilder::build(strategy, true, wing, 80, MAV_FRAME_GLOBAL, &vtolOwner).isEmpty());
    QVERIFY(SpiralMissionItemBuilder::itemCount(strategy, false, wing) > 0);
}

void MaglabPlanStrategyTest::testOfflineVoiceReentry()
{
    PlanMasterController plan;
    plan.start();
    LLMComplexItem item(&plan, false, QString());
    item.setCoordinate(QGeoCoordinate(35.765556, 119.951111, 1));
    const bool previous = item.offlineVoice();
    item.setOfflineVoice(true);
    QVariantMap params;
    int drafts = 0;
    QObject::connect(&item, &LLMComplexItem::draftReady, &item, [&](const QString&, const QVariantMap& fields) {
        params = fields;
        ++drafts;
    });
    for (int run = 0; run < 2; ++run) {
        item.setPlanMode(0);
        item.sendToLLM(QStringLiteral("螺旋三圈，间距二十米，高度八十五米，逆时针"));
        QCOMPARE(drafts, run + 1);
        QCOMPARE(params.value("direction").toInt(), 1);
        QCOMPARE(params.value("spacing").toInt(), 20);
        QCOMPARE(params.value("altitude").toInt(), 85);
        QCOMPARE(item.planMode(), 0);
        item.setPlanMode(1);
    }
    item.setPlanMode(0);
    item.sendToLLM(QStringLiteral("螺旋三圈，一时针"));
    item.sendToLLM(QStringLiteral("螺旋三圈，高度85米，高度20米"));
    item.sendToLLM(QStringLiteral("螺旋三圈，高度负二十米"));
    QCOMPARE(drafts, 2);
    item.setOfflineVoice(previous);
}

UT_REGISTER_TEST(MaglabPlanStrategyTest, TestLabel::Unit)
