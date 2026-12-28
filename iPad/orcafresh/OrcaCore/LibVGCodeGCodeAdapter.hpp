///|/ Copyright (c) Prusa Research 2020 - 2023 Enrico Turri @enricoturri1966
///|/ iPad port adapter declaration; original conversion algorithm remains upstream.
///|/ Released under the terms of the AGPLv3 or higher.
#pragma once
#include <string>
#include <vector>
#include "libslic3r/GCode/GCodeProcessor.hpp"
#include "libvgcode/include/GCodeInputData.hpp"
#include "libvgcode/include/Viewer.hpp"
namespace libvgcode {
GCodeInputData convert(const Slic3r::GCodeProcessorResult& result,
                       const std::vector<std::string>& str_tool_colors,
                       const std::vector<std::string>& str_color_print_colors,
                       const Viewer& viewer,
                       const Slic3r::Transform3d* belt_xform = nullptr);
}