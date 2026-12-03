cmake_minimum_required(VERSION 3.14)

add_executable(axis_service
  axis_service.cpp
)

apply_standard_settings(axis_service)

target_link_libraries(axis_service PRIVATE
  advapi32
  kernel32
)
