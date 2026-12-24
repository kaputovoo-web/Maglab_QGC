# Loaded after platform detection and before enabling the project languages.
if(NOT CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    return()
endif()

# The desktop LibTorch runtime requires macOS 14. Keep higher deployment targets.
if(NOT CMAKE_OSX_DEPLOYMENT_TARGET OR CMAKE_OSX_DEPLOYMENT_TARGET VERSION_LESS "14.0")
    set(CMAKE_OSX_DEPLOYMENT_TARGET "14.0" CACHE STRING "Maglab minimum macOS version" FORCE)
endif()

# Cache the user's selection, not the path returned by xcrun on this machine.
set(CMAKE_OSX_SYSROOT "" CACHE STRING "macOS SDK name or path (empty selects the active SDK)")
if(NOT CMAKE_OSX_SYSROOT AND (IS_DIRECTORY "$ENV{SDKROOT}" OR "$ENV{SDKROOT}" MATCHES "^macosx"))
    set(CMAKE_OSX_SYSROOT "$ENV{SDKROOT}")
endif()

# Resolve MacOSX.sdk each configure so Ninja rebuilds LTO objects after SDK upgrades.
if(NOT CMAKE_OSX_SYSROOT OR CMAKE_OSX_SYSROOT STREQUAL "macosx")
    execute_process(COMMAND xcrun --sdk macosx --show-sdk-path
        OUTPUT_VARIABLE _maglab_sdk OUTPUT_STRIP_TRAILING_WHITESPACE
        COMMAND_ERROR_IS_FATAL ANY)
    file(REAL_PATH "${_maglab_sdk}" CMAKE_OSX_SYSROOT)
    unset(_maglab_sdk)
elseif(IS_DIRECTORY "${CMAKE_OSX_SYSROOT}")
    file(REAL_PATH "${CMAKE_OSX_SYSROOT}" CMAKE_OSX_SYSROOT)
endif()
