cmake_minimum_required(VERSION 3.22)
project(MaglabCompensate LANGUAGES CXX)

# A standalone desktop tool. Reuse the same implementations as the QML panel.
set(COMP "${CMAKE_CURRENT_SOURCE_DIR}/../../../src/Maglab/Compensation")
list(PREPEND CMAKE_PREFIX_PATH "${COMP}/LibTorch/libtorch")
find_package(Qt6 REQUIRED COMPONENTS Core Qml)
find_package(Torch REQUIRED)
add_executable(maglab-compensate main.cpp
    "${COMP}/AMC/AMCCompensationController.cc"
    "${COMP}/ITLACNN/ITLACNNCompensationController.cc")
set_target_properties(maglab-compensate PROPERTIES AUTOMOC ON)
target_compile_features(maglab-compensate PRIVATE cxx_std_20)
target_include_directories(maglab-compensate PRIVATE "${COMP}" ${TORCH_INCLUDE_DIRS})
target_compile_definitions(maglab-compensate PRIVATE MAGLAB_HAS_LIBTORCH=1)
target_link_libraries(maglab-compensate PRIVATE Qt6::Core Qt6::Qml ${TORCH_LIBRARIES})
