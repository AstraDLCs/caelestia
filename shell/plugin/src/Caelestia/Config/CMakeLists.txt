qml_module(caelestia-config
    URI Caelestia.Config
    SOURCES
        common.cpp
        rootnodes.cpp
        configattached.cpp
        appearanceconfig.cpp
        serviceconfig.cpp
        font.cpp
        fontbuilder.cpp
        tokensattached.cpp
        anim.cpp
        enums.hpp
        audioconfig.hpp
        aiconfig.hpp
        backgroundconfig.hpp
        barconfig.hpp
        borderconfig.hpp
        dashboardconfig.hpp
        dockconfig.hpp
        generalconfig.hpp
        launcherconfig.hpp
        lockconfig.hpp
        nexusconfig.hpp
        notifsconfig.hpp
        osdconfig.hpp
        overviewconfig.hpp
        serviceconfig.hpp
        sessionconfig.hpp
        sidebarconfig.hpp
        userpaths.hpp
        utilitiesconfig.hpp
        winfoconfig.hpp
        tabswitchconfig.hpp
        tokens.hpp
    LIBRARIES
        Qt::Quick
        Qt::QuickControls2
    DEPENDENCIES
        Caelestia.Settings
)
target_link_libraries(caelestia-config PUBLIC
    Qt::Gui
    caelestia-core
    caelestia-settings
)
option(CAELESTIA_FAST_CONFIG_METATYPES
    "Compile Caelestia.Config's generated moc and type-registration TUs at -O0" ON)
if(CAELESTIA_FAST_CONFIG_METATYPES)
    foreach(generated
            "${CMAKE_CURRENT_BINARY_DIR}/caelestia-config_autogen/mocs_compilation.cpp"
            "${CMAKE_CURRENT_BINARY_DIR}/caelestia-config_qmltyperegistrations.cpp")
        set_source_files_properties("${generated}" PROPERTIES
            COMPILE_OPTIONS -O0
            SKIP_PRECOMPILE_HEADERS ON)
    endforeach()
endif()
