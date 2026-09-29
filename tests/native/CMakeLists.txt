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

add_test(NAME graph-ui COMMAND lua-check "${ROOT}/tests/graph-ui.lua" "${ROOT}")
set_tests_properties(graph-ui PROPERTIES TIMEOUT 15)

add_test(NAME graph-new-game COMMAND lua-check "${ROOT}/tests/graph-new-game.lua" "${ROOT}")
set_tests_properties(graph-new-game PROPERTIES TIMEOUT 15)

add_test(NAME tooltips COMMAND lua-check "${ROOT}/tests/tooltips.lua" "${ROOT}")
set_tests_properties(tooltips PROPERTIES TIMEOUT 15)

add_test(NAME startup-reader COMMAND lua-check "${ROOT}/tests/startup-reader.lua" "${ROOT}")
set_tests_properties(startup-reader PROPERTIES TIMEOUT 15)

add_test(NAME gameplay-reader COMMAND lua-check "${ROOT}/tests/gameplay-reader.lua" "${ROOT}")
set_tests_properties(gameplay-reader PROPERTIES TIMEOUT 15)
