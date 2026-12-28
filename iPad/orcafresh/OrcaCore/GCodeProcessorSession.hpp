///|/ iPad adapter around Orca's original GCodeProcessor and libvgcode conversion.
#pragma once
#include <string>
#include <vector>
#include "libvgcode/include/GCodeInputData.hpp"
#include "libvgcode/include/Viewer.hpp"
namespace OrcaPreview {
struct GCodePreviewOutput {
    libvgcode::GCodeInputData input;
    // Raw machine-coordinate printable polygon from GCodeProcessorResult.
    std::vector<double> printable_area_coordinates;
    float printable_height = 0.0f;
};
class GCodeProcessorSession final {
public:
    static GCodePreviewOutput process_file(const std::string& path,
                                                  const libvgcode::Viewer& viewer,
                                                  bool is_bambu_machine);
};
}