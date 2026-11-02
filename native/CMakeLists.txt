# Native enemy cores (GDExtension). Build:
#   cmake -S native -B native/build -DCMAKE_BUILD_TYPE=Release && cmake --build native/build -j
# Output: bin/librogue_native.<platform>.<target>.<ext>, loaded through rogue_native.gdextension.
cmake_minimum_required(VERSION 3.17)
project(rogue_native LANGUAGES CXX)

set(GODOTCPP_BUILD_PROFILE "${CMAKE_CURRENT_SOURCE_DIR}/build_profile.json" CACHE PATH "")
add_subdirectory(godot-cpp)

add_library(rogue_native SHARED
    src/register_types.cpp
    src/enemy_data.cpp
    src/enemy.cpp
    src/enemy_grid.cpp
    src/swarm_core.cpp
)
target_link_libraries(rogue_native PRIVATE godot-cpp)
get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)

set(OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../bin/")
set_target_properties(rogue_native PROPERTIES
    CXX_STANDARD 17
    CXX_EXTENSIONS OFF
    CXX_VISIBILITY_PRESET ${GODOTCPP_SYMBOL_VISIBILITY}
    POSITION_INDEPENDENT_CODE ON
    LIBRARY_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    RUNTIME_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    PREFIX "lib"
    OUTPUT_NAME "rogue_native${GODOTCPP_SUFFIX}"
)
