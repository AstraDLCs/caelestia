qml_module(caelestia-core
    URI Caelestia
    SOURCES
        appidentifiers.cpp
        cutils.cpp
        qalculator.cpp
        circularbuffer.cpp
        requests.cpp
        toaster.cpp
        translations.cpp
    LIBRARIES
        Qt::Gui
        Qt::Quick
        Qt::Concurrent
        Qt::Sql
        PkgConfig::Qalculate
        KF6::WindowSystem
        KF6::GuiAddons
        caelestia-util
)

if(IS_ABSOLUTE "${INSTALL_QSCONFDIR}")
    set(_CAELESTIA_QSCONFDIR "${INSTALL_QSCONFDIR}")
else()
    set(_CAELESTIA_QSCONFDIR "${CMAKE_INSTALL_PREFIX}/${INSTALL_QSCONFDIR}")
endif()

# The installed translations dir, so Translations can find catalogues even when
# the shell is launched from outside its install tree, and the shell version so
# CUtils can expose it without spawning a process. Both live in a generated
# header rather than a target-wide define: DISPLAY_VERSION carries the commit
# hash on development branches, and a define would invalidate every translation unit of this
# target (and its cache entries) on each commit for two values read by two files.
configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/build.h.in"
    "${CMAKE_CURRENT_BINARY_DIR}/caelestia_build.h"
    @ONLY)
target_include_directories(caelestia-core PRIVATE "${CMAKE_CURRENT_BINARY_DIR}")

# Node macros expand to Q_OBJECT, automoc can't see it otherwise
list(APPEND CMAKE_AUTOMOC_MACRO_NAMES
    SETTINGS_NODE SETTINGS_NODE_NO_CTOR SETTINGS_LIST_TYPE
    CONFIG_NODE CONFIG_NODE_NO_CTOR CONFIG_LIST_TYPE
)

add_subdirectory(Components)
add_subdirectory(Config)
add_subdirectory(Settings)
add_subdirectory(Models)
add_subdirectory(Services)
add_subdirectory(Blobs)
add_subdirectory(Images)
add_subdirectory(Layouts)
