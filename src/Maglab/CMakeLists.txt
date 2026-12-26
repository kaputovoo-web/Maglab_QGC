# Migrate independently verified backends first. Planning/UI integration follows separately.
target_sources(${CMAKE_PROJECT_NAME} PRIVATE
    Attitude/Yaw/AttitudeAnglesController.cc
    Attitude/Yaw/AttitudeAnglesController.h
    Archive/MagTwinSession.cc
    Archive/MagTwinSession.h
    Archive/MissionArchiveManager.cc
    Archive/MissionArchiveManager.h
    Survey/SimpleTest/Handle.cpp
    Survey/SimpleTest/Handle.h
    Survey/SimpleTest/SimpleTest.cpp
    Survey/SimpleTest/SimpleTest.h
    Survey/SimpleTest/ScalarFrameParser.h
    Survey/SimpleTest/ScalarBinaryParser.h
    Common/SingletonTest/SingletonTest.cc
    Common/SingletonTest/SingletonTest.h
    Planning/LLMPlan/LLMPlanCreator.cc
    Planning/LLMPlan/LLMPlanCreator.h
    Common/MagFigure.cc
    Common/MagFigure.h
    Compensation/CompensationPlot.h
    Compensation/TRACK/McJre.cc
    Compensation/TRACK/McJre.h
    Compensation/McJreTracker.cc
    Compensation/McJreTracker.h
    Common/MagLabPaths.cc
    Common/MagLabPaths.h
    Compensation/AMC/AMCCompensationController.cc
    Compensation/AMC/AMCCompensationController.h
    Compensation/ITLACNN/ITLACNNCompensationController.cc
    Compensation/ITLACNN/ITLACNNCompensationController.h
    MagMap/MagneticMapController.cc
    MagMap/MagneticMapController.h
    Photo/GeoCameraProjector.cpp
    Photo/GeoCameraProjector.h
    Photo/PhotoOverlayController.cc
    Photo/PhotoOverlayController.h
    Photo/YoloDetectionController.cc
    Photo/YoloDetectionController.h
    Survey/SimpleTest/DataRecorder.cpp
    Survey/SimpleTest/DataRecorder.h
    Survey/MagSurveySettings.cc
    Survey/MagSurveySettings.h
    Planning/Sketch/SketchComplexItem.cc
    Planning/Sketch/SketchComplexItem.h
    Planning/Sketch/SketchPlanCreator.cc
    Planning/Sketch/SketchPlanCreator.h
    Planning/LLMPlan/LLMComplexItem.cc
    Planning/LLMPlan/LLMComplexItem.h
    Planning/LLMPlan/VoicePlanStrategy.cc
    Planning/LLMPlan/VoicePlanStrategy.h
    Planning/LLMPlan/VoiceAudioRecorder.cc
    Planning/LLMPlan/VoiceAudioRecorder.h
    Planning/LLMPlan/LLMPlanStrategy.h
    Planning/LLMPlan/SpiralPlanStrategy.cc
    Planning/LLMPlan/SpiralPlanStrategy.h
    Planning/LLMPlan/SpiralMissionItemBuilder.cc
    Planning/LLMPlan/SpiralMissionItemBuilder.h
    Planning/LLMPlan/CustomPlanStrategy.cc
    Planning/LLMPlan/CustomPlanStrategy.h
    Planning/LLMPlan/SquarePlanStrategy.cc
    Planning/LLMPlan/SquarePlanStrategy.h
    Settings/LLMSettings.cc
    Settings/LLMSettings.h
    Flight/InFlightMissionReplaceController.cc
    Flight/InFlightMissionReplaceController.h
)
target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/Common
    ${CMAKE_CURRENT_SOURCE_DIR}/Compensation
    ${CMAKE_CURRENT_SOURCE_DIR}/Compensation/AMC
    ${CMAKE_CURRENT_SOURCE_DIR}/Compensation/ITLACNN
    ${CMAKE_CURRENT_SOURCE_DIR}/Common/SingletonTest
    ${CMAKE_CURRENT_SOURCE_DIR}/Archive
    ${CMAKE_CURRENT_SOURCE_DIR}/Settings
    ${CMAKE_CURRENT_SOURCE_DIR}/Survey
    ${CMAKE_CURRENT_SOURCE_DIR}/Survey/Scalar
    ${CMAKE_CURRENT_SOURCE_DIR}/Survey/Vector
    ${CMAKE_CURRENT_SOURCE_DIR}/Survey/SimpleTest
    ${CMAKE_CURRENT_SOURCE_DIR}/Attitude/Yaw
    ${CMAKE_CURRENT_SOURCE_DIR}/MagMap
    ${CMAKE_CURRENT_SOURCE_DIR}/Photo
    ${CMAKE_CURRENT_SOURCE_DIR}/Planning/LLMPlan
    ${CMAKE_CURRENT_SOURCE_DIR}/Planning/Sketch
    ${CMAKE_CURRENT_SOURCE_DIR}/Flight
)
target_compile_definitions(${CMAKE_PROJECT_NAME} PRIVATE MAGLAB_MODULES_ENABLED)

# Optional, offline-only desktop ASR package. No downloads at configure/build time.
if(NOT ANDROID AND NOT IOS)
    target_sources(${CMAKE_PROJECT_NAME} PRIVATE Common/MagTargetLibrary.h Models/MagTargetLibrary.cc)
    set_source_files_properties(Models/TargetLibraryPage.qml PROPERTIES QT_RESOURCE_ALIAS TargetLibraryPage.qml)
    qt_add_resources(${CMAKE_PROJECT_NAME} maglab_target_library
        PREFIX "/maglab"
        FILES Models/TargetLibraryPage.qml Models/convert.py Models/solidworks.vbs Images/TargetModel.svg
    )

    set(MAGLAB_VOICE_DIR "${CMAKE_BINARY_DIR}/voice" CACHE PATH "Local whisper.cpp CPU build and GGML model")
    set(_voice_cli "whisper-cli${CMAKE_EXECUTABLE_SUFFIX}")
    if(EXISTS "${MAGLAB_VOICE_DIR}/${_voice_cli}" AND EXISTS "${MAGLAB_VOICE_DIR}/model.bin")
        add_custom_target(maglab_voice_copy
            COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/voice"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${MAGLAB_VOICE_DIR}/${_voice_cli}" "${MAGLAB_VOICE_DIR}/model.bin" "${MAGLAB_VOICE_DIR}/LICENSE"
                "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/voice"
            VERBATIM)
        add_dependencies(${CMAKE_PROJECT_NAME} maglab_voice_copy)
        if(WIN32)
            install(PROGRAMS "${MAGLAB_VOICE_DIR}/${_voice_cli}" DESTINATION "${CMAKE_INSTALL_BINDIR}/voice")
            install(FILES "${MAGLAB_VOICE_DIR}/model.bin" "${MAGLAB_VOICE_DIR}/LICENSE"
                DESTINATION "${CMAKE_INSTALL_BINDIR}/voice")
        endif()
    endif()
endif()

# ITL-ACNN uses the CPU build of LibTorch. Point MAGLAB_LIBTORCH_DIR at the
# extracted libtorch directory, or put it on CMAKE_PREFIX_PATH. When it is not
# available the QML page remains usable and reports that the algorithm is
# unavailable instead of failing the whole application build.
if(ANDROID)
    message(STATUS "MagLab: LibTorch disabled for Android; ITL-ACNN/YOLO use the desktop build")
else()
set(MAGLAB_LIBTORCH_DIR "" CACHE PATH "Path to a CPU LibTorch distribution")
if(NOT MAGLAB_LIBTORCH_DIR AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/Compensation/LibTorch/libtorch/share/cmake/Torch")
    set(MAGLAB_LIBTORCH_DIR "${CMAKE_CURRENT_SOURCE_DIR}/Compensation/LibTorch/libtorch"
        CACHE PATH "Path to a CPU LibTorch distribution" FORCE)
endif()
if(MAGLAB_LIBTORCH_DIR)
    list(PREPEND CMAKE_PREFIX_PATH "${MAGLAB_LIBTORCH_DIR}")
    if(EXISTS "${MAGLAB_LIBTORCH_DIR}/share/cmake/Torch")
        # Avoid silently reusing a Torch_DIR cached from a different install.
        set(Torch_DIR "${MAGLAB_LIBTORCH_DIR}/share/cmake/Torch" CACHE PATH "Torch config" FORCE)
        set(Caffe2_DIR "${MAGLAB_LIBTORCH_DIR}/share/cmake/Caffe2" CACHE PATH "Caffe2 config" FORCE)
    endif()
endif()
set(_maglab_find_package_targets_global "${CMAKE_FIND_PACKAGE_TARGETS_GLOBAL}")
set(CMAKE_FIND_PACKAGE_TARGETS_GLOBAL ON)
find_package(Torch QUIET)
set(CMAKE_FIND_PACKAGE_TARGETS_GLOBAL "${_maglab_find_package_targets_global}")
if(Torch_FOUND)
    message(STATUS "MagLab: LibTorch found; enabling ITL-ACNN and YOLO")
    target_compile_definitions(${CMAKE_PROJECT_NAME} PRIVATE MAGLAB_HAS_LIBTORCH=1)
    target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${TORCH_INCLUDE_DIRS})
    target_link_libraries(${CMAKE_PROJECT_NAME} PRIVATE ${TORCH_LIBRARIES})

    if(WIN32)
        # The official shared-with-deps archive keeps DLLs and import libraries
        # in lib/. windeployqt only knows about the Qt part of our runtime.
        get_filename_component(_maglab_torch_root "${Torch_DIR}/../../.." ABSOLUTE)
        file(GLOB _maglab_torch_dlls CONFIGURE_DEPENDS "${_maglab_torch_root}/lib/*.dll")
        if(NOT _maglab_torch_dlls)
            message(FATAL_ERROR "MagLab: no DLLs in ${_maglab_torch_root}/lib. Use Windows LibTorch shared-with-deps.")
        endif()
        add_custom_target(maglab_torch_runtime
            COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different ${_maglab_torch_dlls}
                "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>"
            COMMENT "Staging the Windows LibTorch runtime"
            VERBATIM)
        add_dependencies(${CMAKE_PROJECT_NAME} maglab_torch_runtime)
        install(FILES ${_maglab_torch_dlls} DESTINATION "${CMAKE_INSTALL_BINDIR}")
    endif()

    # YOLO uses a fixed default model name. Keep it beside the executable so
    # the UI does not need a model picker; the controller also checks the
    # Documents/MagLab/models directory for a user-installed copy.
    set(_maglab_yolo_pt "${CMAKE_CURRENT_SOURCE_DIR}/Compensation/Detect/Yolo/yolo11m-5000.pt")
    set(_maglab_yolo_model "${CMAKE_CURRENT_SOURCE_DIR}/Compensation/Detect/Yolo/yolo11m-5000.torchscript")
    if(EXISTS "${_maglab_yolo_model}")
        add_custom_target(maglab_yolo_model_copy ALL
            COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${_maglab_yolo_model}"
                "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/yolo11m-5000.torchscript"
            COMMENT "Copying the default YOLO TorchScript model")
        if(EXISTS "${_maglab_yolo_pt}")
            add_custom_command(TARGET maglab_yolo_model_copy POST_BUILD
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                    "${_maglab_yolo_pt}"
                    "$<TARGET_FILE_DIR:${CMAKE_PROJECT_NAME}>/yolo11m-5000.pt")
        endif()
        add_dependencies(${CMAKE_PROJECT_NAME} maglab_yolo_model_copy)
        if(WIN32)
            install(FILES "${_maglab_yolo_model}" DESTINATION "${CMAKE_INSTALL_BINDIR}")
        endif()
    else()
        message(STATUS "MagLab: run tools/maglab/prepare_yolo.py and reconfigure to bundle the YOLO model")
    endif()
else()
    message(STATUS "MagLab: LibTorch not found; ITL-ACNN and YOLO disabled")
endif()
endif()

set_source_files_properties(MagMap/qml/MagneticMapView.qml PROPERTIES QT_RESOURCE_ALIAS MagneticMapView.qml)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_map_resources
    PREFIX "/maglab"
    FILES MagMap/qml/MagneticMapView.qml
)

set(_maglab_planning_qml
    Planning/qml/LLMItemEditor.qml
    Planning/qml/LLMMapVisual.qml
    Planning/qml/SketchItemEditor.qml
    Planning/qml/SketchMapVisual.qml
)
foreach(_qml IN LISTS _maglab_planning_qml)
    get_filename_component(_name "${_qml}" NAME)
    set_source_files_properties(${_qml} PROPERTIES QT_RESOURCE_ALIAS "${_name}")
endforeach()
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_planning_resources
    PREFIX "/maglab"
    FILES ${_maglab_planning_qml}
)

set_source_files_properties(Flight/InFlightMissionReplacePanel.qml PROPERTIES QT_RESOURCE_ALIAS InFlightMissionReplacePanel.qml)
set_source_files_properties(Flight/FlightMagneticCurve.qml PROPERTIES QT_RESOURCE_ALIAS FlightMagneticCurve.qml)
set_source_files_properties(Flight/MagLabCapture.qml PROPERTIES QT_RESOURCE_ALIAS MagLabCapture.qml)
set_source_files_properties(Flight/TwinCamera.qml PROPERTIES QT_RESOURCE_ALIAS TwinCamera.qml)
set_source_files_properties(Flight/MissionProgressLine.qml PROPERTIES QT_RESOURCE_ALIAS MissionProgressLine.qml)
set_source_files_properties(Flight/ConfettiBurst.qml PROPERTIES QT_RESOURCE_ALIAS ConfettiBurst.qml)
set_source_files_properties(Flight/MissionRouteEntryArea.qml PROPERTIES QT_RESOURCE_ALIAS MissionRouteEntryArea.qml)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_flight_resources
    PREFIX "/maglab"
    FILES Flight/TwinCamera.qml Flight/MagLabCapture.qml Flight/InFlightMissionReplacePanel.qml Flight/MissionRouteEntryArea.qml Flight/FlightMagneticCurve.qml Flight/MissionProgressLine.qml Flight/ConfettiBurst.qml
)

set_source_files_properties(Archive/qml/FlyMissionArchiveCard.qml PROPERTIES QT_RESOURCE_ALIAS FlyMissionArchiveCard.qml)
set_source_files_properties(Archive/qml/MissionArchivePanel.qml PROPERTIES QT_RESOURCE_ALIAS MissionArchivePanel.qml)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_archive_resources
    PREFIX "/maglab"
    FILES Archive/qml/MissionArchivePanel.qml Archive/qml/FlyMissionArchiveCard.qml
)

set_source_files_properties(Planning/LLMPlan/LLMPlanCreator.png PROPERTIES QT_RESOURCE_ALIAS LLMPlanCreator.png)
set_source_files_properties(Planning/Sketch/SketchPlanCreator.png PROPERTIES QT_RESOURCE_ALIAS SketchPlanCreator.png)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_creator_images
    PREFIX "/maglab"
    FILES Planning/LLMPlan/LLMPlanCreator.png Planning/Sketch/SketchPlanCreator.png
)

set_source_files_properties(Survey/SimpleTest/MediaCapturePage.qml PROPERTIES QT_RESOURCE_ALIAS MediaCapturePage.qml)
set_source_files_properties(ExecutionObserver.qml PROPERTIES QT_RESOURCE_ALIAS ExecutionObserver.qml)
set_source_files_properties(DiagnosticPage.qml PROPERTIES QT_RESOURCE_ALIAS DiagnosticPage.qml)
set_source_files_properties(Survey/SimpleTest/MapSurveyRegion.qml PROPERTIES QT_RESOURCE_ALIAS MapSurveyRegion.qml)
set_source_files_properties(Survey/SimpleTest/CollectionPage.qml PROPERTIES QT_RESOURCE_ALIAS CollectionPage.qml)
set_source_files_properties(Survey/SimpleTest/MagMapGalleryPage.qml PROPERTIES QT_RESOURCE_ALIAS MagMapGalleryPage.qml)
set_source_files_properties(MagLabPanel.qml PROPERTIES QT_RESOURCE_ALIAS MagLabPanel.qml)
set_source_files_properties(Compensation/qml/CompensationPage.qml PROPERTIES QT_RESOURCE_ALIAS CompensationPage.qml)
set_source_files_properties(Photo/qml/PhotoOverlayPage.qml PROPERTIES QT_RESOURCE_ALIAS PhotoOverlayPage.qml)
set_source_files_properties(Photo/qml/ZoomablePreview.qml PROPERTIES QT_RESOURCE_ALIAS ZoomablePreview.qml)
set_source_files_properties(Realtime/qml/RealtimePage.qml PROPERTIES QT_RESOURCE_ALIAS RealtimePage.qml)
set_source_files_properties(Images/MaglabIcon.svg PROPERTIES QT_RESOURCE_ALIAS MaglabIcon.svg)
set_source_files_properties(Images/heu.svg PROPERTIES QT_RESOURCE_ALIAS heu.svg)
set_source_files_properties(Images/xunxun.png PROPERTIES QT_RESOURCE_ALIAS xunxun.png)
set_source_files_properties(Images/hyh.png PROPERTIES QT_RESOURCE_ALIAS hyh.png)
set_source_files_properties(Images/heu_standard.png PROPERTIES QT_RESOURCE_ALIAS heu_standard.png)
set_source_files_properties(Images/maglab_splash.png PROPERTIES QT_RESOURCE_ALIAS maglab_splash.png)
set_source_files_properties(StartupBrandOverlay.qml PROPERTIES QT_RESOURCE_ALIAS StartupBrandOverlay.qml)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_collection_page
    PREFIX "/maglab"
    FILES Survey/SimpleTest/CollectionPage.qml Survey/SimpleTest/MapSurveyRegion.qml Survey/SimpleTest/MediaCapturePage.qml
          Survey/SimpleTest/MagMapGalleryPage.qml MagLabPanel.qml MagUi.qml MagSurveyNamePopup.qml MagTrashPopup.qml MagRecycleBin.qml MagStoragePreview.qml
          MagFileBrowser.qml MagFilePicker.qml MagPlot.qml FigureSaveButton.qml StartupBrandOverlay.qml
          Images/Adjust.svg
          Images/Survey.svg
          Images/Capture.svg
          Images/Archive.svg
          Images/Pulse.svg
          Images/RouteSync.svg
          Images/MagField.svg
          Images/Microphone.svg
          Images/MaglabIcon.svg Images/heu.svg Images/xunxun.png
          Images/hyh.png Images/heu_standard.png Images/maglab_splash.png
          Compensation/qml/CompensationPage.qml
          Photo/qml/PhotoOverlayPage.qml Photo/qml/ZoomablePreview.qml
          Realtime/qml/RealtimePage.qml
          DiagnosticPage.qml ExecutionObserver.qml
)

# Package under distinct names: the LLMSettings backend is a QML type in QGC.
set_source_files_properties(Settings/qml/LLMSettings.qml PROPERTIES QT_RESOURCE_ALIAS LLMSettingsPage.qml)
set_source_files_properties(Settings/qml/TaskNameTimeSettings.qml PROPERTIES QT_RESOURCE_ALIAS TaskNameTimeSettings.qml)
set_source_files_properties(Settings/qml/SurveySettingsPage.qml PROPERTIES QT_RESOURCE_ALIAS SurveySettingsPage.qml)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_settings_pages
    PREFIX "/maglab"
    FILES Settings/qml/LLMSettings.qml Settings/qml/TaskNameTimeSettings.qml Settings/qml/SurveySettingsPage.qml
)

set_source_files_properties(Settings/LLM.SettingsGroup.json PROPERTIES QT_RESOURCE_ALIAS LLM.SettingsGroup.json)
qt_add_resources(${CMAKE_PROJECT_NAME} maglab_settings_resources
    PREFIX "/json"
    FILES Settings/LLM.SettingsGroup.json
)
