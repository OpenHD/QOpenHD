cmake_minimum_required(VERSION 3.16)

project(QOpenHDProject VERSION 3.0.0 LANGUAGES C CXX)

set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(X_QT_VERSION 6.4)
option(QOPENHD_RPI_NATIVE "Qt 6 Raspberry Pi ground display with native Wayland video" OFF)
set(QOPENHD_MAIN_QRC qml/qml.qrc)
if(QOPENHD_RPI_NATIVE OR (APPLE AND NOT IOS))
    find_package(Python3 REQUIRED COMPONENTS Interpreter)
    if(APPLE AND NOT IOS)
        set(QOPENHD_QML_PREPARE_OPTIONS --maps-only)
    endif()
    file(GLOB_RECURSE QOPENHD_QML_RESOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.qml")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/tools/prepare-qt6-qml.py"
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/qml.qrc"
        ${QOPENHD_QML_RESOURCES})
    execute_process(COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/prepare-qt6-qml.py"
        "${CMAKE_CURRENT_SOURCE_DIR}/qml" "${CMAKE_CURRENT_BINARY_DIR}/qt6-qml"
        ${QOPENHD_QML_PREPARE_OPTIONS} COMMAND_ERROR_IS_FATAL ANY)
    set(QOPENHD_MAIN_QRC "${CMAKE_CURRENT_BINARY_DIR}/qt6-qml/qml-qt6.qrc")
endif()


find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Core)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Quick)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Gui)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Widgets)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Network)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS Sql)
find_package(Qt6 ${X_QT_VERSION} REQUIRED COMPONENTS LinguistTools)
find_package(Qt6 ${X_QT_VERSION} QUIET COMPONENTS Multimedia)
find_package(Qt6 ${X_QT_VERSION} QUIET COMPONENTS TextToSpeech)

qt_standard_project_setup(REQUIRES ${X_QT_VERSION})

set(QOPENHD_SOURCE_FILES_LIST
    app/main.cpp
    #
    app/adsb/adsbvehicle.cpp
    app/adsb/adsbvehiclemanager.cpp
    app/adsb/qmlobjectlistmodel.cpp
    #
    app/util/WorkaroundMessageBox.cpp
    app/util/mousehelper.cpp
    app/util/uisimulator.cpp
    app/util/qopenhd.cpp
    app/util/audioannouncements.cpp
    app/util/settingsbackup.cpp
    app/util/asynccommandrunner.cpp
    app/util/qrenderstats.cpp
    app/map/offlinemaptileprovider.cpp
    app/map/offlinemapbuilder.cpp
    app/fleetcontrol/fleetcontrollte.cpp
    app/util/restartqopenhdmessagebox.cpp
    #
    app/osd/altitudeladder.cpp
    app/osd/aoagauge.cpp
    app/osd/flightpathvector.cpp
    app/osd/headingladder.cpp
    app/osd/horizonladder.cpp
    app/osd/speedladder.cpp
    #
    app/logging/hudlogmessagesmodel.cpp
    app/logging/logmessagesmodel.cpp
    app/logging/supportlogs.cpp
    #
    app/telemetry/MavlinkTelemetry.cpp
    app/telemetry/connection/lan_platform_discovery.cpp
    app/telemetry/action/fcaction.cpp
    app/telemetry/action/fcmissionhandler.cpp
    app/telemetry/action/fcmsgintervalhandler.cpp
    app/telemetry/action/ohdaction.cpp
    app/telemetry/action/impl/cmdsender.cpp
    app/telemetry/action/impl/xparam.cpp
    app/telemetry/connection/mavlinkchannel.cpp
    app/telemetry/connection/tcp_connection.cpp
    app/telemetry/connection/udp_connection.cpp
    app/telemetry/models/aohdsystem.cpp
    app/telemetry/models/camerastreammodel.cpp
    app/telemetry/models/fcmapmodel.cpp
    app/telemetry/models/fcmavlinkmissionitemsmodel.cpp
    app/telemetry/models/fcmavlinksystem.cpp
    app/telemetry/models/mavlinkmessagestatsmodel.cpp
    app/telemetry/models/markermodel.cpp
    app/telemetry/models/rcchannelsmodel.cpp
    app/telemetry/models/wificard.cpp
    app/telemetry/settings/documentedparam.cpp
    app/telemetry/settings/frequencyhelper.cpp
    app/telemetry/settings/improvedintsetting.cpp
    app/telemetry/settings/improvedstringsetting.cpp
    app/telemetry/settings/mavlinksettingsmodel.cpp
    app/telemetry/settings/mlrscontroller.cpp
    app/telemetry/settings/pollutionhelper.cpp
    app/telemetry/settings/wblinksettingshelper.cpp
    app/telemetry/tutil/geodesi_helper.cpp
    #
    #app/videostreaming/vscommon/custom/rawreceiver.cpp
    #app/videostreaming/vscommon/rtp/rtpreceiver.cpp
    #app/videostreaming/vscommon/rtp/ParseRTP.cpp
    app/videostreaming/vscommon/decodingstatistcs.cpp
    app/videostreaming/vscommon/audio_playback.cpp
    app/videostreaming/vscommon/rtp/ParseRTP.cpp
    app/videostreaming/vscommon/rtp/rtpreceiver.cpp
    app/videostreaming/vscommon/udp/UDPReceiver.cpp
    app/videostreaming/vscommon/decodingstatistcs.cpp
)

qt_add_executable(QOpenHDApp
    MANUAL_FINALIZATION
    ${QOPENHD_SOURCE_FILES_LIST}
    ##
    lib/geographiclib-c-2.0/src/geodesic.c
    ##
    ${QOPENHD_MAIN_QRC}
    app/map/offline-vector.qrc
    qml/qml_assets_credits.qrc
    qml/qml_assets_cursors.qrc
    qml/qml_assets_fonts.qrc
    qml/qml_assets_images.qrc
    ##
    $<$<BOOL:${ANDROID}>:androidqt6/AndroidManifest.xml>
)

# Translation files
set(QOPENHD_TS_FILES
    translations/QOpenHD_en.ts
    translations/QOpenHD_de.ts
    translations/QOpenHD_uk.ts
    translations/QOpenHD_ru.ts
    translations/QOpenHD_nl.ts
    translations/QOpenHD_es.ts
    translations/QOpenHD_fr.ts
    translations/QOpenHD_zh.ts
    translations/QOpenHD_it.ts
    translations/QOpenHD_ro.ts
)

qt_add_translations(QOpenHDApp
    TS_FILES ${QOPENHD_TS_FILES}
    QM_FILES_OUTPUT_VARIABLE QOPENHD_QM_FILES
    LUPDATE_OPTIONS -no-obsolete
    LRELEASE_OPTIONS -compress
)

target_include_directories(QOpenHDApp PUBLIC app)
if(APPLE AND NOT IOS)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Multimedia)
    target_compile_definitions(QOpenHDApp PRIVATE __macos__ __apple__ QOPENHD_ENABLE_MAC_VIDEO)
    target_sources(QOpenHDApp PRIVATE
        app/videostreaming/macos/macvideostream.cpp
        app/videostreaming/macos/macvideostream.h
        icons/macos.icns
    )
    set_source_files_properties(icons/macos.icns PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
    target_link_libraries(QOpenHDApp PRIVATE "-framework VideoToolbox" "-framework CoreMedia"
        "-framework CoreVideo" "-framework CoreFoundation")
    set_target_properties(QOpenHDApp PROPERTIES
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/mac/Info.cmake.plist.in"
        MACOSX_BUNDLE_GUI_IDENTIFIER "org.openhd.QOpenHD"
        MACOSX_BUNDLE_BUNDLE_NAME "QOpenHD Albatros"
        MACOSX_BUNDLE_ICON_FILE "macos.icns"
        MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
        MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
    )
endif()
target_include_directories(QOpenHDApp PUBLIC app/common)
target_include_directories(QOpenHDApp PUBLIC app/adsb)
target_include_directories(QOpenHDApp PUBLIC app/logging)
target_include_directories(QOpenHDApp PUBLIC app/osd)
target_include_directories(QOpenHDApp PUBLIC app/util)
target_include_directories(QOpenHDApp PUBLIC app/telemetry)
target_include_directories(QOpenHDApp PUBLIC app/telemetry/util)

target_include_directories(QOpenHDApp PUBLIC app/videostreaming/vscommon)
target_include_directories(QOpenHDApp PUBLIC lib)
target_include_directories(QOpenHDApp PUBLIC lib/geographiclib-c-2.0/src)

#qt_add_qml_module(QOpenHDApp
#    URI hello
#    VERSION 1.0
#    QML_FILES
#        qml/main.qml
#        qml/ui/AnyParamBusyIndicator.qml
#        qml/ui/HUDOverlayGrid.qml
#        qml/ui/elements/
#        qml/ui/sidebar/
#        qml/ui/widgets/
#)
#qt6_add_resources(qml_QRC
#    PREFIX "/"
#    qml/qml.qrc)


target_link_libraries(QOpenHDApp
    PRIVATE Qt6::Core Qt6::Quick Qt6::Gui Qt6::Widgets Qt6::Network Qt6::Sql
)
if(WIN32)
    target_link_libraries(QOpenHDApp PRIVATE crypt32)
endif()
if(QOPENHD_RPI_NATIVE OR (APPLE AND NOT IOS))
    find_package(Qt6 REQUIRED COMPONENTS ShaderTools)
    qt_add_shaders(QOpenHDApp qt6_ui_shaders
        PREFIX "/qt6-shaders" BASE "${CMAKE_CURRENT_SOURCE_DIR}/app/videostreaming/rpi/shaders"
        FILES app/videostreaming/rpi/shaders/map-mask.frag
              app/videostreaming/rpi/shaders/color-wheel.vert
              app/videostreaming/rpi/shaders/color-wheel.frag)
endif()
if(QOPENHD_RPI_NATIVE)
    include(app/videostreaming/rpi/rpi_video.cmake)
endif()
if(TARGET Qt6::TextToSpeech)
    target_link_libraries(QOpenHDApp PRIVATE Qt6::TextToSpeech)
    target_compile_definitions(QOpenHDApp PRIVATE ENABLE_SPEECH)
endif()
if(TARGET Qt6::Multimedia)
    target_sources(QOpenHDApp PRIVATE
        app/videostreaming/vscommon/qt_audio_player.cpp
        app/videostreaming/vscommon/qt_audio_player.h
    )
    target_link_libraries(QOpenHDApp PRIVATE Qt6::Multimedia)
    target_compile_definitions(QOpenHDApp PRIVATE QOPENHD_ENABLE_QT_AUDIO)
endif()

if(NOT QOPENHD_RPI_NATIVE)
add_executable(qopenhd-offline-map-test
    tests/offline_map_provider_test.cpp
    app/map/offlinemaptileprovider.cpp
    app/map/offline-vector.qrc
)
target_include_directories(qopenhd-offline-map-test PRIVATE app)
target_link_libraries(qopenhd-offline-map-test PRIVATE Qt6::Core Qt6::Network Qt6::Sql)
endif()

set_property(TARGET QOpenHDApp APPEND PROPERTY QT_ANDROID_PACKAGE_SOURCE_DIR
             ${CMAKE_CURRENT_SOURCE_DIR}/androidqt6)

include(lib/h264/h264.cmake)
#include(app/videostreaming/avcodec/avcodec_video.cmake)
#include(app/videostreaming/android/videostreamingandroid.cmake)
#include(app/videostreaming/gstreamer/gst_video.cmake)

qt_finalize_executable(QOpenHDApp)

# Copy generated .qm files to qml directory for qml.qrc
foreach(QM_FILE ${QOPENHD_QM_FILES})
    get_filename_component(QM_FILENAME ${QM_FILE} NAME)
    add_custom_command(OUTPUT ${CMAKE_CURRENT_SOURCE_DIR}/qml/${QM_FILENAME}
        COMMAND ${CMAKE_COMMAND} -E copy ${QM_FILE} ${CMAKE_CURRENT_SOURCE_DIR}/qml/${QM_FILENAME}
        DEPENDS ${QM_FILE}
        COMMENT "Copying ${QM_FILENAME} to qml directory for qrc inclusion"
    )
    list(APPEND QM_COPY_FILES ${CMAKE_CURRENT_SOURCE_DIR}/qml/${QM_FILENAME})
endforeach()

add_custom_target(copy_qm_files ALL DEPENDS ${QM_COPY_FILES})

# Ensure generated translation files exist before processing the qml.qrc resource
if(TARGET QOpenHDApp_autogen)
    add_dependencies(QOpenHDApp_autogen copy_qm_files)
endif()

#include(GNUInstallDirs)
#install(TARGETS QOpenHD
#    BUNDLE DESTINATION .
#    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
#    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
#)
