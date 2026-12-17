cmake_minimum_required(VERSION 3.22)
project(PhotoTranslator VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Plain C++ with no dependencies, so it builds the same for iOS, Android and the Mac.
add_library(pt_engine STATIC
    engine/src/CApi.cpp
    engine/src/Checks.cpp
    engine/src/Colours.cpp
    engine/src/Grouping.cpp
    engine/src/Languages.cpp
    engine/src/Runes.cpp
    engine/src/TextFit.cpp
    engine/src/Tracking.cpp
    engine/src/Transcript.cpp
    engine/src/Utf8.cpp)
target_include_directories(pt_engine PUBLIC engine/include)
set_target_properties(pt_engine PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_compile_options(pt_engine PRIVATE -Wall -Wextra -Werror)

enable_testing()
add_executable(pt_engine_tests tests/EngineTests.cpp)
target_link_libraries(pt_engine_tests PRIVATE pt_engine)
add_test(NAME engine COMMAND pt_engine_tests)

# The C interface the phones call, including a check that pt.h is valid C.
add_executable(pt_capi_tests tests/CApiTests.cpp tests/CHeader.c)
target_link_libraries(pt_capi_tests PRIVATE pt_engine)
add_test(NAME c-interface COMMAND pt_capi_tests)
