# CMake toolchain for the iPadOS device and Apple-Silicon Simulator builds.
# The Xcode scheme pre-action exports these values from the selected SDK.
set(CMAKE_SYSTEM_NAME iOS)
# Pin the Apple Clang drivers explicitly: the iOS platform file does not reliably infer them when invoked from the Xcode pre-build script.
set(CMAKE_C_COMPILER "/usr/bin/clang" CACHE FILEPATH "Apple Clang C compiler")
set(CMAKE_CXX_COMPILER "/usr/bin/clang++" CACHE FILEPATH "Apple Clang C++ compiler")
set(CMAKE_SYSTEM_PROCESSOR "$ENV{ORCA_IPAD_ARCH}")
# Autotools dependencies need an explicit Apple target triplet for iOS cross-compilation.
set(TOOLCHAIN_PREFIX aarch64-apple-darwin)
set(CMAKE_OSX_SYSROOT "$ENV{ORCA_IPAD_SDKROOT}" CACHE STRING "iOS SDK" FORCE)
set(CMAKE_OSX_ARCHITECTURES "$ENV{ORCA_IPAD_ARCH}" CACHE STRING "iOS architecture" FORCE)
set(CMAKE_OSX_DEPLOYMENT_TARGET "$ENV{ORCA_IPAD_DEPLOYMENT_TARGET}" CACHE STRING "iOS deployment target" FORCE)
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

# Find host build tools on the Mac, but resolve headers and libraries from the iOS SDK.
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)