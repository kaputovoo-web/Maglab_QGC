# Enable with -DQGC_CUSTOM_DIR=maglab; leave upstream builds unchanged.
if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Darwin")
    # Wait until the toolchain has identified the target (including Android and iOS).
    list(APPEND CMAKE_PROJECT_TOP_LEVEL_INCLUDES "${CMAKE_CURRENT_LIST_DIR}/MaglabMacOS.cmake")
endif()

set(QGC_APP_NAME "Maglab" CACHE STRING "Application name" FORCE)
set(QGC_MACOS_ICON_PATH "${CMAKE_CURRENT_LIST_DIR}/../res/maglab.icns" CACHE FILEPATH "Maglab macOS application icon" FORCE)
get_filename_component(_maglab_windows_icon "${CMAKE_CURRENT_LIST_DIR}/../res/maglab.ico" ABSOLUTE)
set(QGC_WINDOWS_ICON_PATH "${_maglab_windows_icon}" CACHE FILEPATH "Maglab Windows application and installer icon" FORCE)
unset(_maglab_windows_icon)
# Local testing only; choose the production application ID before release.
set(QGC_ANDROID_PACKAGE_NAME "org.maglab.groundcontrol.test" CACHE STRING "Android package identifier" FORCE)

# Maglab is a branded stable-style build; do not create a "Daily" app/settings namespace.
set(QGC_STABLE_BUILD ON CACHE BOOL "Stable Maglab build" FORCE)
