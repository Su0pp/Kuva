cmake_minimum_required(VERSION 3.21)
project(kuva VERSION 0.21.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.4 REQUIRED COMPONENTS Gui DBus Network Qml Quick ShaderTools)
qt_standard_project_setup()

qt_add_executable(kuva
    src/main.cpp
    src/imagelist.h src/imagelist.cpp
    src/settings.h
    src/thumbnails.h src/thumbnails.cpp
    src/exif.h src/exif.cpp
    src/editor.h src/editor.cpp
    src/adjust.h src/adjust.cpp
    src/markup.h src/markup.cpp
    src/ocr.h src/ocr.cpp
    src/batch.h src/batch.cpp
    src/imagestats.h src/imagestats.cpp
    src/duplicates.h src/duplicates.cpp
    src/colours.h
    src/colourpicker.h src/colourpicker.cpp
    src/curves.h src/curves.cpp
    src/cutout.h src/cutout.cpp
    src/cutouttool.h src/cutouttool.cpp
    src/systempicker.h src/systempicker.cpp
    src/shellstate.h src/scaledload.h
    src/actions.h src/actions.cpp
    src/colorscheme.h src/colorscheme.cpp
    src/bigimages.h src/bigimages.cpp
)

set(KUVA_QML
    qml/Main.qml
    qml/Theme.qml
    qml/Icons.qml
    qml/Icon.qml
    qml/IconButton.qml
    qml/Pill.qml
    qml/Tooltip.qml
    qml/ExpressiveShape.qml
    qml/Viewer.qml
    qml/EmptyState.qml
    qml/Thumb.qml
    qml/ButtonGroup.qml
    qml/GridPage.qml
    qml/GridCell.qml
    qml/FilterChip.qml
    qml/DuplicatesView.qml
    qml/TextButton.qml
    qml/CropOverlay.qml
    qml/DetailsPane.qml
    qml/AmbientBackground.qml
    qml/WavyProgress.qml
    qml/MoreMenu.qml
    qml/Switch.qml
    qml/SettingsPage.qml
    qml/TextField.qml
    qml/Slider.qml
    qml/ExportPage.qml
    qml/AdjustPane.qml
    qml/MarkupOverlay.qml
    qml/TextOverlay.qml
    qml/PickerOverlay.qml
    qml/PathDialog.qml
    qml/RatioMenu.qml
    qml/ColourMenu.qml
    qml/CurvesCard.qml
    qml/CutOverlay.qml
)
set_source_files_properties(qml/Theme.qml qml/Icons.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# Put the QML next to the module's qmldir (qrc:/Kuva/Main.qml) on every Qt 6 version.
foreach(f ${KUVA_QML})
    get_filename_component(name ${f} NAME)
    set_source_files_properties(${f} PROPERTIES QT_RESOURCE_ALIAS ${name})
endforeach()
set_source_files_properties(qml/checker.png PROPERTIES QT_RESOURCE_ALIAS checker.png)
set_source_files_properties(data/kuva.svg PROPERTIES QT_RESOURCE_ALIAS kuva.svg)

qt_add_qml_module(kuva
    URI Kuva
    VERSION 1.0
    RESOURCE_PREFIX /
    QML_FILES ${KUVA_QML}
    RESOURCES qml/checker.png data/kuva.svg
)

target_include_directories(kuva PRIVATE src)
target_include_directories(kuva SYSTEM PRIVATE third_party/onnxruntime)
target_compile_definitions(kuva PRIVATE PROJECT_VERSION_STRING="${PROJECT_VERSION}")

# Shaders: colour adjustments and blur markup (qrc:/Kuva/*.frag.qsb).
qt_add_shaders(kuva "kuva_shaders"
    PREFIX "/Kuva"
    BASE shaders
    FILES shaders/adjust.frag shaders/blur.frag
        shaders/cutbrush.frag
)

target_link_libraries(kuva PRIVATE ${CMAKE_DL_LIBS} Qt6::Gui Qt6::DBus Qt6::Network Qt6::Qml Qt6::Quick)

include(GNUInstallDirs)
install(TARGETS kuva RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES kuva.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES data/kuva.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
