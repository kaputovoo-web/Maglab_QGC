#pragma once

#include <QtQmlIntegration/QtQmlIntegration>

#include "SettingsGroup.h"

class Viewer3DSettings : public SettingsGroup
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
public:
    Viewer3DSettings(QObject* parent = nullptr);

    enum MapProvider {
        MapProviderOSM = 0,
    };
    Q_ENUM(MapProvider)

    DEFINE_SETTING_NAME_GROUP()

    DEFINE_SETTINGFACT(enabled)
    DEFINE_SETTINGFACT(cesiumEnabled)
    DEFINE_SETTINGFACT(map3DMode)
    DEFINE_SETTINGFACT(amapKeyLabel)
    DEFINE_SETTINGFACT(amapEnabled)
    DEFINE_SETTINGFACT(amapKey)
    DEFINE_SETTINGFACT(amapSecurityCode)
    DEFINE_SETTINGFACT(amapTerrainScale)
    DEFINE_SETTINGFACT(amapTerrainOpacity)
    DEFINE_SETTINGFACT(amapFollowHeading)
    DEFINE_SETTINGFACT(amapDemVerticalOffset)
    DEFINE_SETTINGFACT(amapTerrainMode)
    DEFINE_SETTINGFACT(amapTiandituKey)
    DEFINE_SETTINGFACT(cesiumMapPath)
    DEFINE_SETTINGFACT(mapProvider)
    DEFINE_SETTINGFACT(osmFilePath)
    DEFINE_SETTINGFACT(buildingLevelHeight)
    DEFINE_SETTINGFACT(altitudeBias)
    DEFINE_SETTINGFACT(keepSceneAlive)
    DEFINE_SETTINGFACT(terrainPreview)
};
