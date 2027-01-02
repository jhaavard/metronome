cmake_minimum_required(VERSION 3.21)
project(tempo VERSION 0.2.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_SKIP_INSTALL_RPATH ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Multimedia ShaderTools Test)
qt_standard_project_setup(REQUIRES 6.5)
# The QML in src/views and src/scene each get a qmldir, so files there see
# each other's types.
qt_policy(SET QTP0004 NEW)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB tempo_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM tempo_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(tempo_core STATIC ${tempo_sources})
target_include_directories(tempo_core PUBLIC src)
target_link_libraries(tempo_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Multimedia)
target_compile_options(tempo_core PUBLIC -Wall -Wextra)
# Sound straight to PipeWire, which says when it is heard; without it, Qt's output.
find_package(PkgConfig REQUIRED)
pkg_check_modules(PIPEWIRE REQUIRED IMPORTED_TARGET libpipewire-0.3)
# And libpulse, which Qt Multimedia uses too, for a speaker's own volume.
pkg_check_modules(PULSE REQUIRED IMPORTED_TARGET libpulse)
target_link_libraries(tempo_core PUBLIC PkgConfig::PIPEWIRE PkgConfig::PULSE)
# Automoc reruns only when a file it already knew changes, so a new header
# with Q_OBJECT, older than its last run, would never get its moc and fail
# to link. When the sources come or go, its timestamp is dropped so it runs.
list(JOIN tempo_sources "\n" tempo_source_list)
set(tempo_source_record ${CMAKE_CURRENT_BINARY_DIR}/tempo_sources.txt)
if(EXISTS ${tempo_source_record})
  file(READ ${tempo_source_record} tempo_known_sources)
endif()
if(NOT tempo_known_sources STREQUAL tempo_source_list)
  file(WRITE ${tempo_source_record} "${tempo_source_list}")
  file(REMOVE ${CMAKE_CURRENT_BINARY_DIR}/tempo_core_autogen/timestamp)
endif()

# The QML, as the Tempo module: the window and its parts (src/ui), the
# views and the types they use, compiled as it builds and checked by `cmake --build build --target
# all_qmllint`. A view added to src/views is found with no other change
# (views.h). The C++ types marked QML_ELEMENT join it.
file(GLOB tempo_views CONFIGURE_DEPENDS src/views/*.qml)
file(GLOB tempo_scene CONFIGURE_DEPENDS src/scene/*.qml)
file(GLOB tempo_ui CONFIGURE_DEPENDS src/ui/*.qml)
foreach(file ${tempo_views} ${tempo_scene} ${tempo_ui})
  file(RELATIVE_PATH alias ${CMAKE_SOURCE_DIR}/src ${file})
  set_source_files_properties(${file} PROPERTIES QT_RESOURCE_ALIAS ${alias})
endforeach()
set_source_files_properties(src/Main.qml PROPERTIES QT_RESOURCE_ALIAS Main.qml)
set_source_files_properties(src/ui/Style.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(tempo_core
  URI Tempo
  VERSION 1.0
  OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/Tempo
  QML_FILES src/Main.qml ${tempo_ui} ${tempo_scene} ${tempo_views})

add_executable(tempo src/main.cpp src/resources.qrc)
target_link_libraries(tempo PRIVATE tempo_core tempo_coreplugin)
# The app is Tempo, but the command, icon, app id and package are
# tempo-metronome: Arch's `tempo` is Grafana's.
set_target_properties(tempo PROPERTIES OUTPUT_NAME tempo-metronome)
# Shaders are compiled at build time into the resources, as :/shaders/*.qsb.
file(GLOB tempo_shaders CONFIGURE_DEPENDS src/shaders/*.frag)
qt_add_shaders(tempo "tempo_shaders" PREFIX "/" BASE src FILES ${tempo_shaders})
target_compile_definitions(tempo PRIVATE TEMPO_VERSION="${PROJECT_VERSION}")

# The tests load the real window, so they carry the module and resources too.
enable_testing()
add_executable(tempo_tests tests/tempo_tests.cpp src/resources.qrc)
target_link_libraries(tempo_tests PRIVATE tempo_core tempo_coreplugin Qt6::Test)
qt_add_shaders(tempo_tests "tempo_tests_shaders" PREFIX "/" BASE src FILES ${tempo_shaders})
add_test(NAME tempo_tests COMMAND tempo_tests)
set_tests_properties(tempo_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# The sound's output, against a silent PipeWire server of the test's own.
add_executable(audio_tests tests/audio_tests.cpp)
target_link_libraries(audio_tests PRIVATE tempo_core Qt6::Test)
add_test(NAME audio_tests COMMAND audio_tests)
set_tests_properties(audio_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS tempo RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/tempo-metronome.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/tempo-metronome.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/tempo-metronome)
