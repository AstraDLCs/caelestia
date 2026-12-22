qml_module(caelestia-components
    URI Caelestia.Components
    SOURCES
        animatedrepeater.cpp
        lazylistview.cpp
        wavyline.cpp
        buttonrow.cpp
        circularindicatormanager.cpp
        linearindicatormanager.cpp
        sparklineitem.cpp
        visualiserbars.cpp
        roundedmask.cpp
    LIBRARIES
        Qt::Gui
        Qt::Quick
        caelestia-core
    DEPENDENCIES
        Caelestia
)

qt_add_shaders(caelestia-components "components_shaders"
    BATCHABLE OPTIMIZED NOHLSL NOMSL
    GLSL "300es,330"
    PREFIX "/"
    FILES
        shaders/roundedmask.frag
        shaders/roundedmask.vert
        shaders/liquidglass.frag
        shaders/musicsnow.frag
)

if(CAELESTIA_BUILD_VISUALISERBARS_TESTS)
    qt_add_executable(caelestia-visualiserbars-test ../../../tests/visualiserbars-test.cpp)
    target_include_directories(caelestia-visualiserbars-test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(caelestia-visualiserbars-test PRIVATE caelestia-components Qt6::Gui Qt6::Quick Qt6::Test Qt6::Qml caelestia-cxx-flags)
    add_test(NAME visualiser-bars COMMAND caelestia-visualiserbars-test)
    set_tests_properties(visualiser-bars PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
