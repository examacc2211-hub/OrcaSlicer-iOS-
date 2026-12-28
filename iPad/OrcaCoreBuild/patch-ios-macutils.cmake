if(NOT DEFINED ORCA_SOURCE_DIR)
    message(FATAL_ERROR "ORCA_SOURCE_DIR must point to the pinned OrcaSlicer checkout")
endif()
set(_file "${ORCA_SOURCE_DIR}/src/libslic3r/MacUtils.mm")
file(READ "${_file}" _current)
string(FIND "${_current}" "ORCA_IPAD_PREVIEW_BUILD" _marker)
if(_marker EQUAL -1)
    set(_ios_source [=[
// ORCA_IPAD_PREVIEW_BUILD: preserve macOS checks and report false on iPadOS.
#import <TargetConditionals.h>
#import <Foundation/Foundation.h>
#import "MacUtils.hpp"

namespace Slic3r {

bool is_macos_support_boost_add_file_log()
{
#if TARGET_OS_IOS
    return false;
#else
    if (@available(macOS 12.0, *)) {
        return true;
    } else {
        return false;
    }
#endif
}

int is_mac_version_15()
{
#if TARGET_OS_IOS
    return false;
#else
    if (@available(macOS 15.0, *)) {
        return true;
    } else {
        return false;
    }
#endif
}

}; // namespace Slic3r
]=])
    file(WRITE "${_file}" "${_ios_source}")
endif()