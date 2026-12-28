if(NOT DEFINED ORCA_SOURCE_DIR)
    message(FATAL_ERROR "ORCA_SOURCE_DIR must point to the pinned OrcaSlicer checkout")
endif()

set(_root_file "${ORCA_SOURCE_DIR}/CMakeLists.txt")
set(_deps_file "${ORCA_SOURCE_DIR}/deps/CMakeLists.txt")
file(READ "${_root_file}" _root)
file(READ "${_deps_file}" _deps)

string(FIND "${_root}" "ORCA_IPAD_PREVIEW_BUILD_V1" _root_marker)
if(_root_marker EQUAL -1)
    set(_old_gl [=[set(OpenGL_GL_PREFERENCE "LEGACY")
find_package(OpenGL REQUIRED)

if(APPLE AND CMAKE_VERSION VERSION_GREATER_EQUAL "4.0")
    set(OPENGL_LIBRARIES "-framework OpenGL" CACHE STRING "OpenGL framework" FORCE)
endif()

find_package(glfw3 REQUIRED)]=])
    set(_new_gl [=[if (SLIC3R_GUI)
    set(OpenGL_GL_PREFERENCE "LEGACY")
    find_package(OpenGL REQUIRED)

    if(APPLE AND CMAKE_VERSION VERSION_GREATER_EQUAL "4.0")
        set(OPENGL_LIBRARIES "-framework OpenGL" CACHE STRING "OpenGL framework" FORCE)
    endif()

    find_package(glfw3 REQUIRED)
endif()]=])
    string(FIND "${_root}" "${_old_gl}" _gl_pos)
    if(_gl_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate the desktop OpenGL/GLFW block in Orca CMakeLists.txt")
    endif()
    string(REPLACE "${_old_gl}" "${_new_gl}" _root "${_root}")

    string(FIND "${_root}" "# Use bundled Python from deps instead of system Python" _py_start)
    set(_py_end_marker [=[

if (SLIC3R_OPENVDB)]=])
    string(FIND "${_root}" "${_py_end_marker}" _py_end)
    if(_py_start EQUAL -1 OR _py_end EQUAL -1 OR _py_end LESS _py_start)
        message(FATAL_ERROR "Could not locate the desktop embedded-Python block in Orca CMakeLists.txt")
    endif()
    math(EXPR _py_length "${_py_end} - ${_py_start}")
    string(SUBSTRING "${_root}" 0 ${_py_start} _root_prefix)
    string(SUBSTRING "${_root}" ${_py_start} ${_py_length} _python_block)
    string(SUBSTRING "${_root}" ${_py_end} -1 _root_suffix)
    set(_root "${_root_prefix}if (SLIC3R_GUI)\n${_python_block}\nendif()${_root_suffix}")
    set(_root "# ORCA_IPAD_PREVIEW_BUILD_V1\n${_root}")
    file(WRITE "${_root_file}" "${_root}")
endif()

string(FIND "${_deps}" "ORCA_IPAD_PREVIEW_BUILD_V1" _deps_marker)
if(_deps_marker EQUAL -1)
    set(_old_glfw [=[include(GLFW/GLFW.cmake)]=])
    set(_new_glfw [=[if (SLIC3R_GUI)
    include(GLFW/GLFW.cmake)
endif()]=])
    string(FIND "${_deps}" "${_old_glfw}" _pos)
    if(_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GLFW dependency in deps/CMakeLists.txt")
    endif()
    string(REPLACE "${_old_glfw}" "${_new_glfw}" _deps "${_deps}")

    set(_old_media [=[include(FFMPEG/FFMPEG.cmake)
include(Assimp/Assimp.cmake)

include(DataChannel/DataChannel.cmake)
set(DATACHANNEL_PKG dep_DataChannel)

include(AsyncMqtt/AsyncMqtt.cmake)]=])
    set(_new_media [=[include(Assimp/Assimp.cmake)
if (SLIC3R_GUI)
    include(FFMPEG/FFMPEG.cmake)
    include(DataChannel/DataChannel.cmake)
    set(DATACHANNEL_PKG dep_DataChannel)
    include(AsyncMqtt/AsyncMqtt.cmake)
endif()]=])
    string(FIND "${_deps}" "${_old_media}" _pos)
    if(_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GUI media/device dependencies in deps/CMakeLists.txt")
    endif()
    string(REPLACE "${_old_media}" "${_new_media}" _deps "${_deps}")

    set(_old_wx [=[# flatpak builds wxwidgets separately, so it is not included in the deps target
set(WXWIDGETS_PKG "")
include(wxWidgets/wxWidgets.cmake)
if (NOT FLATPAK)
    set(WXWIDGETS_PKG "dep_wxWidgets")
endif()]=])
    set(_new_wx [=[set(WXWIDGETS_PKG "")
if (SLIC3R_GUI)
    # Desktop wxWidgets is not part of the iPad Preview core.
    include(wxWidgets/wxWidgets.cmake)
    if (NOT FLATPAK)
        set(WXWIDGETS_PKG "dep_wxWidgets")
    endif()
endif()]=])
    string(FIND "${_deps}" "${_old_wx}" _pos)
    if(_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate wxWidgets dependency block in deps/CMakeLists.txt")
    endif()
    string(REPLACE "${_old_wx}" "${_new_wx}" _deps "${_deps}")

    set(_old_python [=[include(OpenCV/OpenCV.cmake)
include(python3/python3.cmake)
include(wxInspector/wxInspector.cmake)]=])
    set(_new_python [=[include(OpenCV/OpenCV.cmake)
if (SLIC3R_GUI)
    include(python3/python3.cmake)
    include(wxInspector/wxInspector.cmake)
endif()]=])
    string(FIND "${_deps}" "${_old_python}" _pos)
    if(_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GUI Python/wxInspector dependencies in deps/CMakeLists.txt")
    endif()
    string(REPLACE "${_old_python}" "${_new_python}" _deps "${_deps}")

    set(_old_list [=[set(_dep_list
    dep_Boost
    dep_TBB
    ${OPENSSL_PKG}
    ${CURL_PKG}
    ${WXWIDGETS_PKG}
    dep_Cereal
    dep_Draco
    dep_NLopt
    ${OPENVDB_PKG}
    ${SLVS_PKG}
    dep_OpenCV
    dep_Eigen
    dep_CGAL
    dep_GLFW
    dep_OCCT
    ${PNG_PKG}
    ${ZLIB_PKG}
    ${EXPAT_PKG}
    dep_libnoise
    dep_python3
    dep_wxInspector
    dep_FFMPEG
    dep_Assimp
    ${DATACHANNEL_PKG}
    dep_AsyncMqtt
    )]=])
    set(_new_list [=[set(_dep_list
    dep_Boost
    dep_TBB
    ${OPENSSL_PKG}
    ${CURL_PKG}
    dep_Cereal
    dep_Draco
    dep_NLopt
    ${OPENVDB_PKG}
    ${SLVS_PKG}
    dep_OpenCV
    dep_Eigen
    dep_CGAL
    dep_OCCT
    ${PNG_PKG}
    ${ZLIB_PKG}
    ${EXPAT_PKG}
    dep_libnoise
    dep_Assimp
    )

if (SLIC3R_GUI)
    list(APPEND _dep_list
        ${WXWIDGETS_PKG}
        dep_GLFW
        dep_python3
        dep_wxInspector
        dep_FFMPEG
        ${DATACHANNEL_PKG}
        dep_AsyncMqtt
    )
endif()]=])
    string(FIND "${_deps}" "${_old_list}" _pos)
    if(_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate dependency target list in deps/CMakeLists.txt")
    endif()
    string(REPLACE "${_old_list}" "${_new_list}" _deps "${_deps}")
    set(_deps "# ORCA_IPAD_PREVIEW_BUILD_V1\n${_deps}")
    file(WRITE "${_deps_file}" "${_deps}")
endif()

message(STATUS "Applied iPad-only build-system adaptations; Orca core C++ sources are unchanged.")

set(_openssl_file "${ORCA_SOURCE_DIR}/deps/OpenSSL/OpenSSL.cmake")
file(READ "${_openssl_file}" _openssl)
string(FIND "${_openssl}" "ORCA_IPAD_OPENSSL_V2" _openssl_marker)
if(_openssl_marker EQUAL -1)
    string(FIND "${_openssl}" "ORCA_IPAD_OPENSSL_V1" _old_marker)
    if(NOT _old_marker EQUAL -1)
        string(REPLACE "ORCA_IPAD_OPENSSL_V1" "ORCA_IPAD_OPENSSL_V2" _openssl "${_openssl}")
    else()
        set(_old_arch [=[        set(_cross_arch "darwin64-${CMAKE_OSX_ARCHITECTURES}-cc")]=])
        set(_new_arch [=[        if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
            if (CMAKE_OSX_SYSROOT MATCHES "Simulator")
                set(_cross_arch "iossimulator-arm64-xcrun")
            else()
                set(_cross_arch "ios64-xcrun")
            endif()
        else()
            set(_cross_arch "darwin64-${CMAKE_OSX_ARCHITECTURES}-cc")
        endif()]=])
        string(FIND "${_openssl}" "${_old_arch}" _arch_pos)
        if(_arch_pos EQUAL -1)
            message(FATAL_ERROR "Could not locate the OpenSSL Apple architecture selection")
        endif()
        string(REPLACE "${_old_arch}" "${_new_arch}" _openssl "${_openssl}")

        set(_old_conf [=[        set(_conf_cmd env "MACOSX_DEPLOYMENT_TARGET=${CMAKE_OSX_DEPLOYMENT_TARGET}" "CC=${DEP_CC}" ./Configure -mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET})]=])
        set(_new_conf [=[        if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
            # Let OpenSSL's ios64/iossimulator xcrun target select the proper SDK compiler.
            set(_conf_cmd ./Configure)
        else()
            set(_conf_cmd env "MACOSX_DEPLOYMENT_TARGET=${CMAKE_OSX_DEPLOYMENT_TARGET}" "CC=${DEP_CC}" ./Configure -mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET})
        endif()]=])
        string(FIND "${_openssl}" "${_old_conf}" _conf_pos)
        if(_conf_pos EQUAL -1)
            message(FATAL_ERROR "Could not locate the OpenSSL Apple Configure command")
        endif()
        string(REPLACE "${_old_conf}" "${_new_conf}" _openssl "${_openssl}")

        set(_old_dir [=[        set(_openssl_dir /etc/ssl)]=])
        set(_new_dir [=[        if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
            set(_openssl_dir ${DESTDIR})
        else()
            set(_openssl_dir /etc/ssl)
        endif()]=])
        string(FIND "${_openssl}" "${_old_dir}" _dir_pos)
        if(_dir_pos EQUAL -1)
            message(FATAL_ERROR "Could not locate the OpenSSL runtime directory")
        endif()
        string(REPLACE "${_old_dir}" "${_new_dir}" _openssl "${_openssl}")

        set(_old_cross [=[    if (CMAKE_CROSSCOMPILING)]=])
        set(_new_cross [=[    if (CMAKE_CROSSCOMPILING AND NOT (APPLE AND CMAKE_SYSTEM_NAME STREQUAL "iOS"))]=])
        string(FIND "${_openssl}" "${_old_cross}" _cross_pos)
        if(_cross_pos EQUAL -1)
            message(FATAL_ERROR "Could not locate the OpenSSL cross-compile override")
        endif()
        string(REPLACE "${_old_cross}" "${_new_cross}" _openssl "${_openssl}")

        set(_openssl "# ORCA_IPAD_OPENSSL_V2\n${_openssl}")
    endif()
    file(WRITE "${_openssl_file}" "${_openssl}")
endif()

set(_qhull_file "${ORCA_SOURCE_DIR}/deps/Qhull/Qhull.cmake")
file(READ "${_qhull_file}" _qhull)
string(FIND "${_qhull}" "ORCA_IPAD_QHULL_V1" _qhull_marker)
if(_qhull_marker EQUAL -1)
    set(_old_qhull_args [=[        -DINCLUDE_INSTALL_DIR=${CMAKE_INSTALL_INCLUDEDIR}]=])
    set(_new_qhull_args [=[        -DINCLUDE_INSTALL_DIR=${CMAKE_INSTALL_INCLUDEDIR}
        -DCMAKE_MACOSX_BUNDLE=OFF
        -DBUILD_SHARED_LIBS=OFF]=])
    string(FIND "${_qhull}" "${_old_qhull_args}" _qhull_pos)
    if(_qhull_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate Qhull dependency CMake arguments")
    endif()
    string(REPLACE "${_old_qhull_args}" "${_new_qhull_args}" _qhull "${_qhull}")
    set(_qhull "# ORCA_IPAD_QHULL_V1\n${_qhull}")
    file(WRITE "${_qhull_file}" "${_qhull}")
endif()


# GMP is an Autotools dependency. Its upstream macOS recipe uses -mmacosx-version-min
# even when the target is iOS; give it the iOS SDK and deployment-minimum flags instead.
set(_deps_cmake_file "${ORCA_SOURCE_DIR}/deps/CMakeLists.txt")
file(READ "${_deps_cmake_file}" _deps_cmake)
string(FIND "${_deps_cmake}" "ORCA_IPAD_CROSS_TARGET_V1" _cross_target_marker)
if(_cross_target_marker EQUAL -1)
    set(_old_cross_target [=[set(IS_CROSS_COMPILE FALSE)]=])
    set(_new_cross_target [=[set(IS_CROSS_COMPILE FALSE)
if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
    # Host and target can both be arm64; the OS still differs, so this is a cross build.
    set(IS_CROSS_COMPILE TRUE)
endif()
# ORCA_IPAD_CROSS_TARGET_V1]=])
    string(FIND "${_deps_cmake}" "${_old_cross_target}" _cross_target_pos)
    if(_cross_target_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate Orca dependency cross-target flag")
    endif()
    string(REPLACE "${_old_cross_target}" "${_new_cross_target}" _deps_cmake "${_deps_cmake}")
    file(WRITE "${_deps_cmake_file}" "${_deps_cmake}")
endif()

set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp)
string(FIND "${_gmp}" "ORCA_IPAD_GMP_V1" _gmp_marker)
if(_gmp_marker EQUAL -1)
    set(_old_gmp_apple [=[    if (APPLE)]=])
    set(_new_gmp_apple [=[    if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
        if (CMAKE_OSX_SYSROOT MATCHES "Simulator")
            set(_ios_min_flag "-mios-simulator-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
        else()
            set(_ios_min_flag "-miphoneos-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
        endif()
        set(_gmp_ccflags "${_gmp_ccflags} -arch arm64 -isysroot ${CMAKE_OSX_SYSROOT} ${_ios_min_flag}")
        set(_gmp_build_tgt "--build=aarch64-apple-darwin")
    elseif (APPLE)]=])
    string(FIND "${_gmp}" "${_old_gmp_apple}" _gmp_pos)
    if(_gmp_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP Apple build flags")
    endif()
    string(REPLACE "${_old_gmp_apple}" "${_new_gmp_apple}" _gmp "${_gmp}")
    set(_gmp "# ORCA_IPAD_GMP_V1\n${_gmp}")
    file(WRITE "${_gmp_file}" "${_gmp}")
endif()

# OCCT 8.0.1 no longer contains the source file targeted by Orca's older desktop
# seam-pcurve patch. The second patch is an MSVC-only workaround. Neither applies to
# this iOS build, so skip that desktop patch queue while still building the same OCCT toolkits.
set(_occt_file "${ORCA_SOURCE_DIR}/deps/OCCT/OCCT.cmake")
file(READ "${_occt_file}" _occt)
string(FIND "${_occt}" "ORCA_IPAD_OCCT_PATCH_SKIP_V1" _occt_marker)
if(_occt_marker EQUAL -1)
    set(_old_occt_patch [=[    PATCH_COMMAND git apply ${OCCT_DIRECTORY_FLAG} --verbose --ignore-space-change --whitespace=fix
        ${CMAKE_CURRENT_LIST_DIR}/0001-BRepMesh-seam-pcurve-selection.patch
        ${CMAKE_CURRENT_LIST_DIR}/0002-BRepGraph-MSVC-ARM64-ICE-workaround.patch]=])
    set(_new_occt_patch [=[
    # ORCA_IPAD_OCCT_PATCH_SKIP_V1: desktop-only patches do not apply to OCCT 8.0.1 iOS source layout.
    PATCH_COMMAND ${CMAKE_COMMAND} -E echo "Skipping desktop-only OCCT patches for iOS"
]=])
    string(FIND "${_occt}" "${_old_occt_patch}" _occt_patch_pos)
    if(_occt_patch_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate OCCT desktop patch command")
    endif()
    string(REPLACE "${_old_occt_patch}" "${_new_occt_patch}" _occt "${_occt}")
    file(WRITE "${_occt_file}" "${_occt}")
endif()

message(STATUS "Applied iOS-specific GMP flags and skipped obsolete desktop-only OCCT patches.")

# Ensure Autotools dependencies use an iOS host triplet, not the macOS host triplet.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp)
string(FIND "${_gmp}" "ORCA_IPAD_GMP_V2" _gmp_v2_marker)
if(_gmp_v2_marker EQUAL -1)
    set(_old_gmp_flags [=[    set(_gmp_ccflags "-O2 -DNDEBUG -fPIC -DPIC -Wall -Wmissing-prototypes -Wpointer-arith -pedantic -fomit-frame-pointer -fno-common")]=])
    set(_new_gmp_flags [=[    set(_gmp_ccflags "-O2 -DNDEBUG -fPIC -DPIC -Wall -Wmissing-prototypes -Wpointer-arith -pedantic -fomit-frame-pointer -fno-common")
    set(_gmp_ldflags "${CMAKE_EXE_LINKER_FLAGS}")]=])
    string(FIND "${_gmp}" "${_old_gmp_flags}" _gmp_flags_pos)
    if(NOT _gmp_flags_pos EQUAL -1)
        string(REPLACE "${_old_gmp_flags}" "${_new_gmp_flags}" _gmp "${_gmp}")
    endif()

    set(_old_gmp_build [=[        set(_gmp_build_tgt "--build=aarch64-apple-darwin")]=])
    set(_new_gmp_build [=[        set(_gmp_build_tgt "--build=aarch64-apple-darwin")
        set(_gmp_ldflags "${_gmp_ccflags} ${CMAKE_EXE_LINKER_FLAGS}")]=])
    string(FIND "${_gmp}" "${_old_gmp_build}" _gmp_build_pos)
    if(NOT _gmp_build_pos EQUAL -1)
        string(REPLACE "${_old_gmp_build}" "${_new_gmp_build}" _gmp "${_gmp}")
    endif()

    set(_old_gmp_cross [=[    if (CMAKE_CROSSCOMPILING)
        # TOOLCHAIN_PREFIX should be defined in the toolchain file
        set(_cross_compile_arg --host=${TOOLCHAIN_PREFIX})
    endif ()]=])
    set(_new_gmp_cross [=[    if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
        # Autotools must distinguish the iOS target from the macOS build host, even on arm64.
        set(_cross_compile_arg --host=aarch64-apple-ios)
    elseif (CMAKE_CROSSCOMPILING)
        set(_cross_compile_arg --host=${TOOLCHAIN_PREFIX})
    endif ()]=])
    string(FIND "${_gmp}" "${_old_gmp_cross}" _gmp_cross_pos)
    if(_gmp_cross_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP Autotools host-triplet block")
    endif()
    string(REPLACE "${_old_gmp_cross}" "${_new_gmp_cross}" _gmp "${_gmp}")

    set(_old_gmp_ld [=[LDFLAGS=${CMAKE_EXE_LINKER_FLAGS}]=])
    set(_new_gmp_ld [=[LDFLAGS=${_gmp_ldflags}]=])
    string(FIND "${_gmp}" "${_old_gmp_ld}" _gmp_ld_pos)
    if(_gmp_ld_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP linker flags")
    endif()
    string(REPLACE "${_old_gmp_ld}" "${_new_gmp_ld}" _gmp "${_gmp}")
    set(_gmp "# ORCA_IPAD_GMP_V2\n${_gmp}")
    file(WRITE "${_gmp_file}" "${_gmp}")
endif()

set(_mpfr_file "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
file(READ "${_mpfr_file}" _mpfr)
string(FIND "${_mpfr}" "ORCA_IPAD_MPFR_V1" _mpfr_marker)
if(_mpfr_marker EQUAL -1)
    set(_old_mpfr_cross [=[    if (CMAKE_CROSSCOMPILING)
        # TOOLCHAIN_PREFIX should be defined in the toolchain file
        set(_cross_compile_arg --host=${TOOLCHAIN_PREFIX})
    endif ()]=])
    set(_new_mpfr_cross [=[    if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
        set(_cross_compile_arg --host=aarch64-apple-ios)
    elseif (CMAKE_CROSSCOMPILING)
        set(_cross_compile_arg --host=${TOOLCHAIN_PREFIX})
    endif ()]=])
    string(FIND "${_mpfr}" "${_old_mpfr_cross}" _mpfr_cross_pos)
    if(_mpfr_cross_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate MPFR Autotools host-triplet block")
    endif()
    string(REPLACE "${_old_mpfr_cross}" "${_new_mpfr_cross}" _mpfr "${_mpfr}")
    set(_old_mpfr_ld [=[LDFLAGS=${CMAKE_EXE_LINKER_FLAGS}]=])
    set(_new_mpfr_ld [=[LDFLAGS=${_gmp_ldflags}]=])
    string(FIND "${_mpfr}" "${_old_mpfr_ld}" _mpfr_ld_pos)
    if(_mpfr_ld_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate MPFR linker flags")
    endif()
    string(REPLACE "${_old_mpfr_ld}" "${_new_mpfr_ld}" _mpfr "${_mpfr}")
    set(_mpfr "# ORCA_IPAD_MPFR_V1\n${_mpfr}")
    file(WRITE "${_mpfr_file}" "${_mpfr}")
endif()


# Autotools also needs a native compiler to build its build-time helper programs.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp)
string(FIND "${_gmp}" "ORCA_IPAD_GMP_V3" _gmp_v3_marker)
if(_gmp_v3_marker EQUAL -1)
    set(_old_gmp_build_cc [=[CONFIGURE_COMMAND  env "CC=${DEP_CC}" "CXX=${DEP_CXX}"]=])
    set(_new_gmp_build_cc [=[CONFIGURE_COMMAND  env "CC=${DEP_CC}" "CXX=${DEP_CXX}" "CC_FOR_BUILD=${DEP_CC}" "CXX_FOR_BUILD=${DEP_CXX}" "CFLAGS_FOR_BUILD=-O2 -DNDEBUG" "CXXFLAGS_FOR_BUILD=-O2 -DNDEBUG"]=])
    string(FIND "${_gmp}" "${_old_gmp_build_cc}" _gmp_build_cc_pos)
    if(_gmp_build_cc_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP build/target compiler environment")
    endif()
    string(REPLACE "${_old_gmp_build_cc}" "${_new_gmp_build_cc}" _gmp "${_gmp}")
    set(_gmp "# ORCA_IPAD_GMP_V3\n${_gmp}")
    file(WRITE "${_gmp_file}" "${_gmp}")
endif()

set(_mpfr_file "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
file(READ "${_mpfr_file}" _mpfr)
string(FIND "${_mpfr}" "ORCA_IPAD_MPFR_V2" _mpfr_v2_marker)
if(_mpfr_v2_marker EQUAL -1)
    set(_old_mpfr_build_cc [=[env "CC=${DEP_CC}" "CXX=${DEP_CXX}"]=])
    set(_new_mpfr_build_cc [=[env "CC=${DEP_CC}" "CXX=${DEP_CXX}" "CC_FOR_BUILD=${DEP_CC}" "CXX_FOR_BUILD=${DEP_CXX}" "CFLAGS_FOR_BUILD=-O2 -DNDEBUG" "CXXFLAGS_FOR_BUILD=-O2 -DNDEBUG"]=])
    string(FIND "${_mpfr}" "${_old_mpfr_build_cc}" _mpfr_build_cc_pos)
    if(_mpfr_build_cc_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate MPFR build/target compiler environment")
    endif()
    string(REPLACE "${_old_mpfr_build_cc}" "${_new_mpfr_build_cc}" _mpfr "${_mpfr}")
    set(_mpfr "# ORCA_IPAD_MPFR_V2\n${_mpfr}")
    file(WRITE "${_mpfr_file}" "${_mpfr}")
endif()


# GMP/MPFR need a native compiler for build-machine helper programs while
# their main CC/CXX variables target the iOS SDK.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
set(_mpfr_file "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
set(_old_build_compilers [=["CC=${DEP_CC}" "CXX=${DEP_CXX}"]=])
set(_new_build_compilers [=["CC=${DEP_CC}" "CXX=${DEP_CXX}" "CC_FOR_BUILD=/usr/bin/clang" "CXX_FOR_BUILD=/usr/bin/clang++" "CFLAGS_FOR_BUILD=-O2" "CXXFLAGS_FOR_BUILD=-O2"]=])
foreach(_autoconf_file IN ITEMS "${_gmp_file}" "${_mpfr_file}")
    file(READ "${_autoconf_file}" _autoconf)
    string(FIND "${_autoconf}" "ORCA_IPAD_BUILD_COMPILERS_V1" _build_compiler_marker)
    if(_build_compiler_marker EQUAL -1)
        string(FIND "${_autoconf}" "${_old_build_compilers}" _build_compiler_pos)
        if(_build_compiler_pos EQUAL -1)
            message(FATAL_ERROR "Could not locate Autoconf target compiler environment in ${_autoconf_file}")
        endif()
        string(REPLACE "${_old_build_compilers}" "${_new_build_compilers}" _autoconf "${_autoconf}")
        set(_autoconf "# ORCA_IPAD_BUILD_COMPILERS_V1\n${_autoconf}")
        file(WRITE "${_autoconf_file}" "${_autoconf}")
    endif()
endforeach()

message(STATUS "Configured native build compilers for GMP/MPFR and iOS target compilers for their libraries.")
# Xcode exports SDKROOT=the iOS SDK during the app build. Build-time Autotools helpers
# must explicitly select the macOS SDK so their test executables can run on the host.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp)
string(FIND "${_gmp}" "ORCA_IPAD_BUILD_COMPILER_V1" _gmp_build_compiler_marker)
if(_gmp_build_compiler_marker EQUAL -1)
    set(_old_build_compilers [=["CC_FOR_BUILD=${DEP_CC}" "CXX_FOR_BUILD=${DEP_CXX}"]=])
    set(_new_build_compilers [=["CC_FOR_BUILD=xcrun --sdk macosx clang" "CXX_FOR_BUILD=xcrun --sdk macosx clang++"]=])
    string(FIND "${_gmp}" "${_old_build_compilers}" _gmp_build_compilers_pos)
    if(_gmp_build_compilers_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP native build compiler settings")
    endif()
    string(REPLACE "${_old_build_compilers}" "${_new_build_compilers}" _gmp "${_gmp}")
    set(_gmp "# ORCA_IPAD_BUILD_COMPILER_V1\n${_gmp}")
    file(WRITE "${_gmp_file}" "${_gmp}")
endif()

set(_mpfr_file "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
file(READ "${_mpfr_file}" _mpfr)
string(FIND "${_mpfr}" "ORCA_IPAD_BUILD_COMPILER_V1" _mpfr_build_compiler_marker)
if(_mpfr_build_compiler_marker EQUAL -1)
    set(_old_build_compilers [=["CC_FOR_BUILD=${DEP_CC}" "CXX_FOR_BUILD=${DEP_CXX}"]=])
    set(_new_build_compilers [=["CC_FOR_BUILD=xcrun --sdk macosx clang" "CXX_FOR_BUILD=xcrun --sdk macosx clang++"]=])
    string(FIND "${_mpfr}" "${_old_build_compilers}" _mpfr_build_compilers_pos)
    if(_mpfr_build_compilers_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate MPFR native build compiler settings")
    endif()
    string(REPLACE "${_old_build_compilers}" "${_new_build_compilers}" _mpfr "${_mpfr}")
    set(_mpfr "# ORCA_IPAD_BUILD_COMPILER_V1\n${_mpfr}")
    file(WRITE "${_mpfr_file}" "${_mpfr}")
endif()



# Autoconf expects CC_FOR_BUILD to be a single executable path, not a shell command
# containing xcrun arguments. Also clear Xcode's iOS SDKROOT for build-host probes so
# /usr/bin/clang produces macOS helper binaries that can execute on the build machine.
foreach(_autoconf_file IN ITEMS
    "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake"
    "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
    file(READ "${_autoconf_file}" _autoconf)
    string(REPLACE
        "CC_FOR_BUILD=xcrun --sdk macosx clang"
        "CC_FOR_BUILD=/usr/bin/clang"
        _autoconf "${_autoconf}")
    string(REPLACE
        "CXX_FOR_BUILD=xcrun --sdk macosx clang++"
        "CXX_FOR_BUILD=/usr/bin/clang++"
        _autoconf "${_autoconf}")
    string(REPLACE
        "CONFIGURE_COMMAND  env \"CC=${DEP_CC}\""
        "CONFIGURE_COMMAND  env \"SDKROOT=\" \"CC=${DEP_CC}\""
        _autoconf "${_autoconf}")
    string(REPLACE
        "CONFIGURE_COMMAND env \"CC=${DEP_CC}\""
        "CONFIGURE_COMMAND env \"SDKROOT=\" \"CC=${DEP_CC}\""
        _autoconf "${_autoconf}")
    file(WRITE "${_autoconf_file}" "${_autoconf}")
endforeach()
message(STATUS "Autoconf build helpers now use host clang with SDKROOT cleared.")


# GMP 6.3.0's generated configure tests call exit() without including stdlib.h.
# Newer AppleClang treats the implicit declaration as an error, which is then
# misreported as a broken CC_FOR_BUILD. Add the standard header to configure's
# generated C test programs; this changes no GMP library implementation.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp_module)
string(FIND "${_gmp_module}" "ORCA_IPAD_GMP_CONFIGURE_STDLIB_V1" _gmp_configure_marker)
if(_gmp_configure_marker EQUAL -1)
    set(_old_gmp_patch_command [=[PATCH_COMMAND git apply ${GMP_DIRECTORY_FLAG} --verbose ${CMAKE_CURRENT_LIST_DIR}/0001-GMP_GCC15.patch]=])
    set(_new_gmp_patch_command [=[PATCH_COMMAND /bin/sh -c "git apply ${GMP_DIRECTORY_FLAG} --verbose ${CMAKE_CURRENT_LIST_DIR}/0001-GMP_GCC15.patch && ${CMAKE_COMMAND} -P ${CMAKE_CURRENT_LIST_DIR}/patch-ios-configure.cmake"]=])
    string(FIND "${_gmp_module}" "${_old_gmp_patch_command}" _gmp_patch_command_pos)
    if(_gmp_patch_command_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP ExternalProject patch command")
    endif()
    string(REPLACE "${_old_gmp_patch_command}" "${_new_gmp_patch_command}" _gmp_module "${_gmp_module}")
    set(_gmp_module "# ORCA_IPAD_GMP_CONFIGURE_STDLIB_V1\n${_gmp_module}")
    file(WRITE "${_gmp_file}" "${_gmp_module}")
endif()

file(WRITE "${ORCA_SOURCE_DIR}/deps/GMP/patch-ios-configure.cmake" [=[
if(NOT EXISTS "configure")
    message(FATAL_ERROR "GMP source configure script was not found in the ExternalProject source directory")
endif()
file(READ "configure" _gmp_configure)
set(_gmp_probe "cat >conftest.c <<EOF\n")
string(FIND "${_gmp_configure}" "${_gmp_probe}" _gmp_probe_pos)
if(_gmp_probe_pos EQUAL -1)
    message(FATAL_ERROR "Could not locate GMP generated C configure probes")
endif()
string(REPLACE "${_gmp_probe}" "${_gmp_probe}#include <stdlib.h>\n" _gmp_configure "${_gmp_configure}")
file(WRITE "configure" "${_gmp_configure}")
message(STATUS "Added stdlib.h to GMP generated configure test programs for modern AppleClang.")
]=])

message(STATUS "Configured the GMP 6.3.0 AppleClang configure-test compatibility patch.")


# Clearing SDKROOT alone leaves AppleClang without a deterministic macOS SDK.
# Keep the iOS SDK out of build-host probes, but pass the host macOS SDK explicitly.
set(_macos_sdk "$ENV{ORCA_IPAD_MACOS_SDKROOT}")
if(NOT IS_DIRECTORY "${_macos_sdk}")
    message(FATAL_ERROR "ORCA_IPAD_MACOS_SDKROOT must point to the installed macOS SDK")
endif()
foreach(_autoconf_file IN ITEMS
    "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake"
    "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
    file(READ "${_autoconf_file}" _autoconf)
    string(REPLACE
        "CC_FOR_BUILD=/usr/bin/clang"
        "CC_FOR_BUILD=/usr/bin/clang -isysroot ${_macos_sdk}"
        _autoconf "${_autoconf}")
    string(REPLACE
        "CXX_FOR_BUILD=/usr/bin/clang++"
        "CXX_FOR_BUILD=/usr/bin/clang++ -isysroot ${_macos_sdk}"
        _autoconf "${_autoconf}")
    file(WRITE "${_autoconf_file}" "${_autoconf}")
endforeach()
message(STATUS "GMP/MPFR host compiler probes explicitly target the macOS SDK.")


# Emit the exact host compiler command selected for Autoconf so the CI log makes
# build-host vs iOS-target compiler separation auditable.
message(STATUS "ORCA_IPAD_GMP_DIAGNOSTICS_V1: host compiler=/usr/bin/clang; host SDK=${_macos_sdk}")


# Xcode exports the app's iOS target into build-script environment variables.
# Explicitly compile Autotools helper programs for the Mac host, not the iPad target.
set(_host_arch "$ENV{ORCA_IPAD_HOST_ARCH}")
if(NOT _host_arch MATCHES "^(arm64|x86_64)$")
    message(FATAL_ERROR "Unsupported macOS build-host architecture: ${_host_arch}")
endif()
set(_host_triple "${_host_arch}-apple-macosx13.0")
foreach(_autoconf_file IN ITEMS
    "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake"
    "${ORCA_SOURCE_DIR}/deps/MPFR/MPFR.cmake")
    file(READ "${_autoconf_file}" _autoconf)
    string(REPLACE
        "CC_FOR_BUILD=/usr/bin/clang -isysroot ${_macos_sdk}"
        "CC_FOR_BUILD=/usr/bin/clang -target ${_host_triple} -isysroot ${_macos_sdk}"
        _autoconf "${_autoconf}")
    string(REPLACE
        "CXX_FOR_BUILD=/usr/bin/clang++ -isysroot ${_macos_sdk}"
        "CXX_FOR_BUILD=/usr/bin/clang++ -target ${_host_triple} -isysroot ${_macos_sdk}"
        _autoconf "${_autoconf}")
    string(REPLACE
        "\"SDKROOT=\""
        "\"SDKROOT=\" \"IPHONEOS_DEPLOYMENT_TARGET=\" \"PLATFORM_NAME=\" \"EFFECTIVE_PLATFORM_NAME=\""
        _autoconf "${_autoconf}")
    file(WRITE "${_autoconf_file}" "${_autoconf}")
endforeach()
message(STATUS "ORCA_IPAD_HOST_TARGET_V1: build-host compiler target=${_host_triple}")


# GMP's AArch64 assembly templates emit ELF GOT relocation syntax that Apple
# Clang's Mach-O assembler rejects for iOS. Use GMP's upstream portable C paths
# on iOS; this preserves the same arithmetic semantics without ELF-only assembly.
set(_gmp_file "${ORCA_SOURCE_DIR}/deps/GMP/GMP.cmake")
file(READ "${_gmp_file}" _gmp_module)
string(FIND "${_gmp_module}" "ORCA_IPAD_GMP_PORTABLE_C_V1" _gmp_portable_marker)
if(_gmp_portable_marker EQUAL -1)
    set(_old_gmp_configure [=[--enable-shared=no --enable-cxx=yes --enable-static=yes]=])
    set(_new_gmp_configure [=[--enable-shared=no --enable-cxx=yes --enable-static=yes --disable-assembly]=])
    string(FIND "${_gmp_module}" "${_old_gmp_configure}" _gmp_configure_pos)
    if(_gmp_configure_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate GMP configure options for portable iOS assembly fallback")
    endif()
    string(REPLACE "${_old_gmp_configure}" "${_new_gmp_configure}" _gmp_module "${_gmp_module}")
    set(_gmp_module "# ORCA_IPAD_GMP_PORTABLE_C_V1\n${_gmp_module}")
    file(WRITE "${_gmp_file}" "${_gmp_module}")
endif()
message(STATUS "GMP iOS build uses its portable C implementation instead of ELF-specific AArch64 assembly.")


# OpenCV 4.14 checks its IOS variable when selecting Apple image conversion
# sources. CMAKE_SYSTEM_NAME=iOS alone did not set that project-local switch,
# so it incorrectly compiled the macOS-only AppKit converter on iPadOS.
set(_opencv_file "${ORCA_SOURCE_DIR}/deps/OpenCV/OpenCV.cmake")
file(READ "${_opencv_file}" _opencv_module)
string(FIND "${_opencv_module}" "ORCA_IPAD_OPENCV_IOS_V1" _opencv_marker)
if(_opencv_marker EQUAL -1)
    set(_old_opencv_args [=[CMAKE_ARGS
    -DBUILD_SHARED_LIBS=0]=])
    set(_new_opencv_args [=[CMAKE_ARGS
    # ORCA_IPAD_OPENCV_IOS_V1: select UIKit/CoreGraphics converters and omit AppKit.
    -DIOS=ON
    -DBUILD_SHARED_LIBS=0]=])
    string(FIND "${_opencv_module}" "${_old_opencv_args}" _opencv_args_pos)
    if(_opencv_args_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate OpenCV CMake arguments for the iOS platform flag")
    endif()
    string(REPLACE "${_old_opencv_args}" "${_new_opencv_args}" _opencv_module "${_opencv_module}")
    set(_opencv_module "# ORCA_IPAD_OPENCV_IOS_V1\n${_opencv_module}")
    file(WRITE "${_opencv_file}" "${_opencv_module}")
endif()
message(STATUS "OpenCV iOS mode enabled; macOS AppKit image conversion is excluded.")
