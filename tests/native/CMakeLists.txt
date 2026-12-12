cmake_minimum_required(VERSION 3.24)
project(BG3AccessTests LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")
get_filename_component(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(CLIENT "${ROOT}/external/bg3se/BG3Extender/Extender/Client")
add_executable(speech-tests speech-tests.cpp "${CLIENT}/Speech.cpp")
target_include_directories(speech-tests PRIVATE "${CLIENT}"
    "${ROOT}/external/prism/include" "${ROOT}/build/native/prism/generated/include")
target_link_libraries(speech-tests PRIVATE ole32)
enable_testing()
add_test(NAME speech-missing-library COMMAND speech-tests missing)
set_tests_properties(speech-missing-library PROPERTIES TIMEOUT 15)

# A stand-in prism.dll whose braille fails, as ZDSR's does without a display. It and
# its test get their own directory, so speech-missing-library still finds no prism.dll.
set(FAKE_PRISM_DIR "${CMAKE_CURRENT_BINARY_DIR}/fake-prism")
add_library(fake-prism SHARED fake-prism.cpp)
set_target_properties(fake-prism PROPERTIES OUTPUT_NAME prism RUNTIME_OUTPUT_DIRECTORY "${FAKE_PRISM_DIR}")
target_include_directories(fake-prism PRIVATE
    "${ROOT}/external/prism/include" "${ROOT}/build/native/prism/generated/include")
target_compile_definitions(fake-prism PRIVATE PRISM_BUILDING)
add_executable(speech-braille-tests speech-braille-tests.cpp "${CLIENT}/Speech.cpp")
set_target_properties(speech-braille-tests PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${FAKE_PRISM_DIR}")
target_include_directories(speech-braille-tests PRIVATE "${CLIENT}"
    "${ROOT}/external/prism/include" "${ROOT}/build/native/prism/generated/include")
target_link_libraries(speech-braille-tests PRIVATE ole32)
add_dependencies(speech-braille-tests fake-prism)
add_test(NAME speech-braille-best-effort COMMAND speech-braille-tests)
set_tests_properties(speech-braille-best-effort PROPERTIES TIMEOUT 15)

# Compile the same Lua dialect used by SE for parser and adapter checks.
file(GLOB LUA_SOURCES "${ROOT}/external/bg3se/External/lua/src/*.c")
list(FILTER LUA_SOURCES EXCLUDE REGEX "/(lua|luac|ltests)\\.c$")
set_source_files_properties(${LUA_SOURCES} PROPERTIES LANGUAGE CXX)
add_executable(lua-check ${LUA_SOURCES} lua-host.cpp)
target_include_directories(lua-check PRIVATE "${ROOT}/external/bg3se/External/lua/src")
target_compile_definitions(lua-check PRIVATE LUA_USE_WINDOWS)
add_test(NAME speech-lua-adapter COMMAND lua-check
    "${ROOT}/tests/speech-adapter.lua" "${ROOT}")
set_tests_properties(speech-lua-adapter PROPERTIES TIMEOUT 15)

add_test(NAME graph-kernel COMMAND lua-check
    "${ROOT}/tests/graph-kernel.lua" "${ROOT}")
set_tests_properties(graph-kernel PROPERTIES TIMEOUT 15)

add_executable(graph-input-tests graph-input-tests.cpp)
target_include_directories(graph-input-tests PRIVATE "${CLIENT}")
add_test(NAME graph-input COMMAND graph-input-tests)
set_tests_properties(graph-input PROPERTIES TIMEOUT 15)

add_executable(pad-input-tests pad-input-tests.cpp)
target_include_directories(pad-input-tests PRIVATE "${CLIENT}")
add_test(NAME pad-input COMMAND pad-input-tests)
set_tests_properties(pad-input PROPERTIES TIMEOUT 15)

add_executable(graph-value-tests graph-value-tests.cpp)
target_include_directories(graph-value-tests PRIVATE "${CLIENT}"
    "${ROOT}/external/bg3se/External/NoesisGUI-NativeSDK-win-3.1.7-Indie/Include")
add_test(NAME graph-value COMMAND graph-value-tests)
set_tests_properties(graph-value PROPERTIES TIMEOUT 15)

add_test(NAME graph-ui COMMAND lua-check "${ROOT}/tests/graph-ui.lua" "${ROOT}")
set_tests_properties(graph-ui PROPERTIES TIMEOUT 15)

add_test(NAME graph-new-game COMMAND lua-check "${ROOT}/tests/graph-new-game.lua" "${ROOT}")
set_tests_properties(graph-new-game PROPERTIES TIMEOUT 15)

add_test(NAME graph-dialogue COMMAND lua-check "${ROOT}/tests/graph-dialogue.lua" "${ROOT}")
set_tests_properties(graph-dialogue PROPERTIES TIMEOUT 15)
add_test(NAME graph-loot COMMAND lua-check "${ROOT}/tests/graph-loot.lua" "${ROOT}")
set_tests_properties(graph-loot PROPERTIES TIMEOUT 15)
add_test(NAME graph-tutorial COMMAND lua-check "${ROOT}/tests/graph-tutorial.lua" "${ROOT}")
add_test(NAME graph-imgui COMMAND lua-check "${ROOT}/tests/graph-imgui.lua" "${ROOT}")
set_tests_properties(graph-imgui PROPERTIES TIMEOUT 15)
set_tests_properties(graph-tutorial PROPERTIES TIMEOUT 15)
add_test(NAME graph-saves COMMAND lua-check "${ROOT}/tests/graph-saves.lua" "${ROOT}")
set_tests_properties(graph-saves PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow COMMAND lua-check "${ROOT}/tests/graph-follow.lua" "${ROOT}")
set_tests_properties(graph-follow PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-menus COMMAND lua-check "${ROOT}/tests/graph-follow-menus.lua" "${ROOT}")
set_tests_properties(graph-follow-menus PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-inventory COMMAND lua-check "${ROOT}/tests/graph-follow-inventory.lua" "${ROOT}")
set_tests_properties(graph-follow-inventory PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-dialogue COMMAND lua-check "${ROOT}/tests/graph-follow-dialogue.lua" "${ROOT}")
set_tests_properties(graph-follow-dialogue PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-screens COMMAND lua-check "${ROOT}/tests/graph-follow-screens.lua" "${ROOT}")
set_tests_properties(graph-follow-screens PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-panels COMMAND lua-check "${ROOT}/tests/graph-follow-panels.lua" "${ROOT}")
set_tests_properties(graph-follow-panels PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-character COMMAND lua-check "${ROOT}/tests/graph-follow-character.lua" "${ROOT}")
set_tests_properties(graph-follow-character PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-reader COMMAND lua-check "${ROOT}/tests/graph-follow-reader.lua" "${ROOT}")
set_tests_properties(graph-follow-reader PROPERTIES TIMEOUT 15)
add_test(NAME graph-follow-popups COMMAND lua-check "${ROOT}/tests/graph-follow-popups.lua" "${ROOT}")
set_tests_properties(graph-follow-popups PROPERTIES TIMEOUT 15)
add_test(NAME graph-journal COMMAND lua-check "${ROOT}/tests/graph-journal.lua" "${ROOT}")
set_tests_properties(graph-journal PROPERTIES TIMEOUT 15)
add_test(NAME graph-inventory COMMAND lua-check "${ROOT}/tests/graph-inventory.lua" "${ROOT}")
set_tests_properties(graph-inventory PROPERTIES TIMEOUT 15)
add_test(NAME graph-panels COMMAND lua-check "${ROOT}/tests/graph-panels.lua" "${ROOT}")
set_tests_properties(graph-panels PROPERTIES TIMEOUT 15)

add_test(NAME guide-coverage COMMAND lua-check "${ROOT}/tests/guide-coverage.lua" "${ROOT}")
set_tests_properties(guide-coverage PROPERTIES TIMEOUT 15)

add_test(NAME playtest COMMAND lua-check "${ROOT}/tests/playtest.lua" "${ROOT}")
set_tests_properties(playtest PROPERTIES TIMEOUT 15)
add_test(NAME log COMMAND lua-check "${ROOT}/tests/log.lua" "${ROOT}")
set_tests_properties(log PROPERTIES TIMEOUT 15)

add_test(NAME tooltips COMMAND lua-check "${ROOT}/tests/tooltips.lua" "${ROOT}")
set_tests_properties(tooltips PROPERTIES TIMEOUT 15)

add_test(NAME startup-reader COMMAND lua-check "${ROOT}/tests/startup-reader.lua" "${ROOT}")
set_tests_properties(startup-reader PROPERTIES TIMEOUT 15)

add_test(NAME gameplay-reader COMMAND lua-check "${ROOT}/tests/gameplay-reader.lua" "${ROOT}")
set_tests_properties(gameplay-reader PROPERTIES TIMEOUT 15)

add_executable(navigation-tests navigation-tests.cpp)
target_include_directories(navigation-tests PRIVATE "${CLIENT}")
add_test(NAME navigation-native COMMAND navigation-tests "${ROOT}/assets/world-navigation/audio")
set_tests_properties(navigation-native PROPERTIES TIMEOUT 15)
add_test(NAME world-navigation COMMAND lua-check "${ROOT}/tests/world-navigation.lua" "${ROOT}")
set_tests_properties(world-navigation PROPERTIES TIMEOUT 15)
add_test(NAME graph-combat COMMAND lua-check "${ROOT}/tests/graph-combat.lua" "${ROOT}")
set_tests_properties(graph-combat PROPERTIES TIMEOUT 15)
add_test(NAME combat COMMAND lua-check "${ROOT}/tests/combat.lua" "${ROOT}")
set_tests_properties(combat PROPERTIES TIMEOUT 15)
add_test(NAME world-host COMMAND lua-check "${ROOT}/tests/world-host.lua" "${ROOT}")
set_tests_properties(world-host PROPERTIES TIMEOUT 15)
add_test(NAME world-frontier COMMAND lua-check "${ROOT}/tests/world-frontier.lua" "${ROOT}")
set_tests_properties(world-frontier PROPERTIES TIMEOUT 15)
add_test(NAME world-rooms COMMAND lua-check "${ROOT}/tests/world-rooms.lua" "${ROOT}")
set_tests_properties(world-rooms PROPERTIES TIMEOUT 15)
add_test(NAME world-radar COMMAND lua-check "${ROOT}/tests/world-radar.lua" "${ROOT}")
set_tests_properties(world-radar PROPERTIES TIMEOUT 15)
add_test(NAME world-jumps COMMAND lua-check "${ROOT}/tests/world-jumps.lua" "${ROOT}")
set_tests_properties(world-jumps PROPERTIES TIMEOUT 15)
add_test(NAME nav-routes COMMAND lua-check "${ROOT}/tests/nav-routes.lua" "${ROOT}")
set_tests_properties(nav-routes PROPERTIES TIMEOUT 15)
add_test(NAME world-field COMMAND lua-check "${ROOT}/tests/world-field.lua" "${ROOT}")
set_tests_properties(world-field PROPERTIES TIMEOUT 15)

add_test(NAME localization COMMAND lua-check "${ROOT}/tests/localization.lua" "${ROOT}")
set_tests_properties(localization PROPERTIES TIMEOUT 15)
# find_program keeps a cached path even after that install is removed (an MSI
# PowerShell replaced by the Store one under WindowsApps); search again then.
if(POWERSHELL_EXECUTABLE AND NOT EXISTS "${POWERSHELL_EXECUTABLE}")
    unset(POWERSHELL_EXECUTABLE CACHE)
endif()
find_program(POWERSHELL_EXECUTABLE NAMES pwsh REQUIRED)
add_test(NAME trigger-index COMMAND "${POWERSHELL_EXECUTABLE}" -NoProfile
    -File "${ROOT}/tests/trigger-index.ps1" -Root "${ROOT}")
set_tests_properties(trigger-index PROPERTIES TIMEOUT 120)

add_test(NAME playtest-report COMMAND "${POWERSHELL_EXECUTABLE}" -NoProfile
    -File "${ROOT}/tests/playtest-report.ps1" -Root "${ROOT}")
set_tests_properties(playtest-report PROPERTIES TIMEOUT 30)

add_test(NAME localization-install COMMAND "${POWERSHELL_EXECUTABLE}" -NoProfile
    -File "${ROOT}/tests/localization-install.ps1" -Root "${ROOT}")
set_tests_properties(localization-install PROPERTIES TIMEOUT 15)
