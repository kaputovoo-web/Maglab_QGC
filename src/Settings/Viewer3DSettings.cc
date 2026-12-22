#include "Viewer3DSettings.h"

DECLARE_SETTINGGROUP(Viewer3D, "Viewer3D")
{
#if defined(Q_OS_ANDROID) && !defined(MAGLAB_ANDROID_3D_EXPERIMENTAL)
    // 3D view is disabled on Android (see QGCCorePlugin::adjustSettingMetaData);
    // hide the whole 3D View settings page
    setUserVisible(false);
#endif
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    // The Cesium backend is desktop-only.
    if (auto* fact = qobject_cast<SettingsFact*>(cesiumEnabled())) {
        fact->setUserVisible(false);
    }
#endif
}

DECLARE_SETTINGSFACT(Viewer3DSettings, enabled)
DECLARE_SETTINGSFACT(Viewer3DSettings, cesiumEnabled)
DECLARE_SETTINGSFACT(Viewer3DSettings, map3DMode)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapKeyLabel)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapEnabled)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapKey)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapSecurityCode)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapTerrainScale)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapTerrainOpacity)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapFollowHeading)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapDemVerticalOffset)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapTerrainMode)
DECLARE_SETTINGSFACT(Viewer3DSettings, amapTiandituKey)
DECLARE_SETTINGSFACT(Viewer3DSettings, cesiumMapPath)
DECLARE_SETTINGSFACT(Viewer3DSettings, mapProvider)
DECLARE_SETTINGSFACT(Viewer3DSettings, osmFilePath)
DECLARE_SETTINGSFACT(Viewer3DSettings, buildingLevelHeight)
DECLARE_SETTINGSFACT(Viewer3DSettings, altitudeBias)
DECLARE_SETTINGSFACT(Viewer3DSettings, keepSceneAlive)
DECLARE_SETTINGSFACT(Viewer3DSettings, terrainPreview)
