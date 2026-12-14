cmake_minimum_required(VERSION 3.21)
project(tempo VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Multimedia ShaderTools Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB tempo_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM tempo_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(tempo_core STATIC ${tempo_sources})
target_include_directories(tempo_core PUBLIC src)
target_link_libraries(tempo_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Multimedia)
target_compile_options(tempo_core PUBLIC -Wall -Wextra)

add_executable(tempo src/main.cpp src/resources.qrc)
target_link_libraries(tempo PRIVATE tempo_core)
# Shaders are compiled at build time into the resources, as :/shaders/*.qsb.
file(GLOB tempo_shaders CONFIGURE_DEPENDS src/shaders/*.frag)
qt_add_shaders(tempo "tempo_shaders" PREFIX "/" BASE src FILES ${tempo_shaders})
# The views, and the types they use, as :/views/*.qml and :/scene/*.qml: a
# view added to src/views is found with no other change (views.h).
file(GLOB tempo_views CONFIGURE_DEPENDS src/views/*.qml src/scene/*.qml)
qt_add_resources(tempo "tempo_views" PREFIX "/" BASE src FILES ${tempo_views})
target_compile_definitions(tempo PRIVATE TEMPO_VERSION="${PROJECT_VERSION}")

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(tempo_tests tests/tempo_tests.cpp src/resources.qrc)
target_link_libraries(tempo_tests PRIVATE tempo_core Qt6::Test)
qt_add_shaders(tempo_tests "tempo_tests_shaders" PREFIX "/" BASE src FILES ${tempo_shaders})
qt_add_resources(tempo_tests "tempo_tests_views" PREFIX "/" BASE src FILES ${tempo_views})
add_test(NAME tempo_tests COMMAND tempo_tests)
set_tests_properties(tempo_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS tempo RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/tempo.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/tempo.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/tempo)
