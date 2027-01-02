cmake_minimum_required(VERSION 3.22.1)
project(anymusic_reverb CXX)

add_library(anymusic_reverb SHARED reverb_output.cpp)
target_compile_features(anymusic_reverb PRIVATE cxx_std_17)
target_compile_options(anymusic_reverb PRIVATE -O2 -Wall -Wextra -fvisibility=hidden)
target_link_libraries(anymusic_reverb PRIVATE OpenSLES log)
