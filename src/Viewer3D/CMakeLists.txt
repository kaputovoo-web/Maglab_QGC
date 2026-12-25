# ============================================================================
# Viewer3D Module
# 3D visualization with terrain and city geometry
# ============================================================================



target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        Viewer3DManager.cc
        Viewer3DManager.h
        Viewer3DMapProvider.cc
        Viewer3DMapProvider.h
        Viewer3DTerrainGeometry.cc
        Viewer3DTerrainGeometry.h
        Viewer3DTerrainTexture.cc
        Viewer3DTerrainTexture.h
        Viewer3DTileQuery.cc
        Viewer3DTileQuery.h
        Viewer3DTileInfo.h
        Viewer3DTileStatistics.h
        Viewer3DTileReply.cc
        Viewer3DTileReply.h
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

add_subdirectory(Providers/Osm)

# ----------------------------------------------------------------------------
# 3D QML Module
# QML_ELEMENT classes live here so their MOC + qmltyperegistrar run on this
# smaller target instead of the 47s ${CMAKE_PROJECT_NAME}_autogen step.
# ----------------------------------------------------------------------------
qt_add_library(Viewer3DModule STATIC)

set_source_files_properties(Viewer3DQml/Images/city_3d_map_icon.svg PROPERTIES QT_RESOURCE_ALIAS City3DMapIcon.svg)
set_source_files_properties(Viewer3DQml/Models3D/Shaders/earthMaterial.frag PROPERTIES QT_RESOURCE_ALIAS ShaderFragment/earthMaterial.frag)
set_source_files_properties(Viewer3DQml/Models3D/Shaders/earthMaterial.vert PROPERTIES QT_RESOURCE_ALIAS ShaderVertex/earthMaterial.vert)
set_source_files_properties(Viewer3DQml/Models3D/NativeViewer3D.qml PROPERTIES QT_RESOURCE_ALIAS Models3D/NativeViewer3D.qml)
set_source_files_properties(Viewer3DQml/Models3D/Viewer3DModel.qml PROPERTIES QT_RESOURCE_ALIAS Models3D/Viewer3DModel.qml)

set(VIEWER3D_QML_FILES
    Viewer3DQml/Models3D/CameraLightModel.qml
    Viewer3DQml/Models3D/Viewer3DCameraControls.qml
    Viewer3DQml/Models3D/Viewer3DModel.qml
    Viewer3DQml/Models3D/NativeViewer3D.qml
    Viewer3DQml/Models3D/Viewer3DHUD.qml
    Viewer3DQml/Models3D/MagTwinTheme.qml
    Viewer3DQml/Models3D/MagTwinHUD.qml
    Viewer3DQml/Models3D/Viewer3DScaleBar.qml
    Viewer3DQml/Drones/DronePart.qml
    Viewer3DQml/Drones/AnimatedPropeller.qml
    Viewer3DQml/Drones/DroneModelDjiF450.qml
    Viewer3DQml/Models3D/Viewer3DVehicleItems.qml
    Viewer3DQml/Viewer3DShowAction.qml
)
set(VIEWER3D_QML_IMPORTS
    QtPositioning
    QtQuick
    QtQuick3D
    QtQuick3D.Helpers
)
if(QGC_ENABLE_CESIUM_3D)
    target_sources(${CMAKE_PROJECT_NAME} PRIVATE OfflineVehicleTelemetry.cc OfflineVehicleTelemetry.h)
    if(QGC_CUSTOM_BUILD AND QGC_CUSTOM_DIR STREQUAL "maglab")
        target_sources(${CMAKE_PROJECT_NAME} PRIVATE SimulationRecorder.cc SimulationRecorder.h)
    endif()
    list(APPEND VIEWER3D_QML_FILES Viewer3DQml/Models3D/CesiumView.qml)
    list(APPEND VIEWER3D_QML_FILES Viewer3DQml/Models3D/AmapView.qml)
    list(APPEND VIEWER3D_QML_FILES Viewer3DQml/Models3D/OfflineView.qml)
    list(APPEND VIEWER3D_QML_IMPORTS QtWebEngine)
    set_source_files_properties(Amap/index.html PROPERTIES QT_RESOURCE_ALIAS "index.html")
    set_source_files_properties(Amap/terrain.js PROPERTIES QT_RESOURCE_ALIAS "terrain.js")
    set_source_files_properties(Amap/drone.png PROPERTIES QT_RESOURCE_ALIAS "drone.png")
    set_source_files_properties(Amap/sentinel.jpg PROPERTIES QT_RESOURCE_ALIAS "sentinel.jpg")
    set_source_files_properties(Offline/index.html PROPERTIES QT_RESOURCE_ALIAS "offline/index.html")
    set_source_files_properties(Offline/three.min.js PROPERTIES QT_RESOURCE_ALIAS "offline/three.min.js")
    set_source_files_properties(Offline/MagTwinModels.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinModels.js")
    set_source_files_properties(Offline/QuadPlane3000.js PROPERTIES QT_RESOURCE_ALIAS "offline/QuadPlane3000.js")
    set_source_files_properties(Offline/MagTwinUAVData.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinUAVData.js")
    set_source_files_properties(Offline/MagTwinSceneData.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinSceneData.js")
    set_source_files_properties(Offline/MagTwinSurvey.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinSurvey.js")
    set_source_files_properties(Offline/MagTwinMarine.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinMarine.js")
    set_source_files_properties(Offline/MagTwin.css PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwin.css")
    set_source_files_properties(Offline/SubmarineData.js PROPERTIES QT_RESOURCE_ALIAS "offline/SubmarineData.js")
    set_source_files_properties(Offline/HYH.webp PROPERTIES QT_RESOURCE_ALIAS "offline/HYH.webp")
    set(_maglab_offline_assets "${CMAKE_CURRENT_SOURCE_DIR}/Offline/HYH.webp")
    foreach(_asset IN ITEMS MagTwinHome MagTwinPlan MagTwinField MagTwinSignal MagTwinTrack MagTwinTargets MagTwinPreview MagTwinNed Fishing_Trawler Container_Ship Destroyer Shipwreck)
        set_source_files_properties(Offline/${_asset}.js PROPERTIES QT_RESOURCE_ALIAS "offline/${_asset}.js")
        list(APPEND _maglab_offline_assets "${CMAKE_CURRENT_SOURCE_DIR}/Offline/${_asset}.js")
    endforeach()
    set_source_files_properties(Offline/MagTwinReview.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinReview.js")
    set_source_files_properties(Offline/MagTwinMap.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinMap.js")
    set_source_files_properties(Offline/MagTwinCharts.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinCharts.js")
    set_source_files_properties(Offline/MagTwinReplay.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinReplay.js")
    set_source_files_properties(Offline/MagTwinScene.js PROPERTIES QT_RESOURCE_ALIAS "offline/MagTwinScene.js")
    set_source_files_properties(Offline/OceanRenderer.js PROPERTIES QT_RESOURCE_ALIAS "offline/OceanRenderer.js")
    set_source_files_properties(Amap/qd01.jpg PROPERTIES QT_RESOURCE_ALIAS "qd01.jpg")
endif()

qt_add_qml_module(Viewer3DModule
    URI QGroundControl.Viewer3D
    VERSION 1.0
    RESOURCE_PREFIX /qml
    SOURCES
        Viewer3DCameraController.cc
        Viewer3DCameraController.h
        Viewer3DGeoCoordinateType.cc
        Viewer3DGeoCoordinateType.h
        Viewer3DInstancing.cc
        Viewer3DInstancing.h
    QML_FILES ${VIEWER3D_QML_FILES}
    RESOURCES
        Viewer3DQml/Images/city_3d_map_icon.svg
        Viewer3DQml/Models3D/Shaders/earthMaterial.frag
        Viewer3DQml/Models3D/Shaders/earthMaterial.vert
        Viewer3DQml/Drones/Djif450/DroneModel_arm_1/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_arm_2/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_arm_3/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_arm_4/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_BLDC_1/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_BLDC_2/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_BLDC_3/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_BLDC_4/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_propeller2_2/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_propeller2_7/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_propeller22_1/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_propeller22_2/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_Base_bottom_1/node.mesh
        Viewer3DQml/Drones/Djif450/DroneModel_Base_Top_1/node.mesh
    IMPORTS ${VIEWER3D_QML_IMPORTS}
)

target_link_libraries(Viewer3DModule
    PRIVATE
        QGCLogging
        QGCGeoMath
    PUBLIC
        Qt6::Core
        Qt6::Gui
        Qt6::Positioning
        Qt6::Qml
        Qt6::QmlIntegration
        Qt6::Quick3D
)

if(QGC_ENABLE_CESIUM_3D)
    target_link_libraries(Viewer3DModule PRIVATE Qt6::WebEngineQuick Qt6::WebChannel)
endif()

target_include_directories(Viewer3DModule PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

if(QGC_ENABLE_CESIUM_3D)
    # Ship Cesium as external files. Loading the page through file:// keeps
    # Cesium workers/assets and the imported map under one local origin.
    if(APPLE)
        set(CESIUM_RUNTIME_DIR "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/../Resources/cesium")
    else()
        set(CESIUM_RUNTIME_DIR "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/cesium")
    endif()
    add_custom_target(cesium_runtime ALL
        COMMAND ${CMAKE_COMMAND} -E copy_directory
            "${CMAKE_CURRENT_SOURCE_DIR}/Cesium"
            "${CESIUM_RUNTIME_DIR}"
        COMMENT "Copying Cesium runtime files"
    )
    add_dependencies(${CMAKE_PROJECT_NAME} cesium_runtime)
    qt_add_resources(${CMAKE_PROJECT_NAME} amap_resources
        PREFIX "/amap"
        FILES "${CMAKE_CURRENT_SOURCE_DIR}/Amap/index.html" "${CMAKE_CURRENT_SOURCE_DIR}/Amap/terrain.js" "${CMAKE_CURRENT_SOURCE_DIR}/Amap/drone.png" "${CMAKE_CURRENT_SOURCE_DIR}/Amap/sentinel.jpg"
        "${CMAKE_CURRENT_SOURCE_DIR}/Amap/qd01.jpg"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/index.html"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/three.min.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinModels.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/QuadPlane3000.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinUAVData.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinSceneData.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinSurvey.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinMarine.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwin.css"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/SubmarineData.js"
        ${_maglab_offline_assets}
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinReview.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinMap.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinCharts.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinReplay.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/MagTwinScene.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/Offline/OceanRenderer.js"
    )
    target_compile_definitions(${CMAKE_PROJECT_NAME} PRIVATE QGC_ENABLE_CESIUM_3D)
    target_link_libraries(${CMAKE_PROJECT_NAME} PRIVATE Qt6::WebEngineQuick)
endif()
