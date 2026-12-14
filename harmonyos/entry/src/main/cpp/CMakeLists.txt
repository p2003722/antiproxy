cmake_minimum_required(VERSION 3.5.0)
project(xraybridge)

set(XRAY_LIB ${CMAKE_CURRENT_SOURCE_DIR}/../../../libs/${OHOS_ARCH}/libxray.so)
if(NOT EXISTS ${XRAY_LIB})
    message(FATAL_ERROR "缺少 ${XRAY_LIB}，请先运行 harmonyos/scripts/build-libxray.ps1")
endif()

add_library(xray SHARED IMPORTED)
set_target_properties(xray PROPERTIES IMPORTED_LOCATION ${XRAY_LIB})

add_library(xraybridge SHARED napi_init.cpp)
target_link_libraries(xraybridge PUBLIC libace_napi.z.so libhilog_ndk.z.so libohweb.so xray)
