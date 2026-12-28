///|/ iPad adapter around Orca's original GCodeProcessor and libvgcode conversion.
#include "GCodeProcessorSession.hpp"
#include "LibVGCodeGCodeAdapter.hpp"
#include "libslic3r/Config.hpp"
#include "libslic3r/Machine.hpp"
#include "libslic3r/GCode/GCodeProcessor.hpp"
#include <string>
#include <stdexcept>
#include <vector>
namespace OrcaPreview {
GCodePreviewOutput GCodeProcessorSession::process_file(const std::string& path,
                                                               const libvgcode::Viewer& viewer,
                                                               bool is_bambu_machine)
{
    Slic3r::GCodeProcessor processor;
    // Match Plater::load_gcode_file: initialize import-only filament/nozzle maps and machine family first.
    processor.init_filament_maps_and_nozzle_type_when_import_only_gcode();
    processor.set_machine(Slic3r::Machine::from_bambu_flag(is_bambu_machine));
    processor.process_file(path);

    // The original processor result retains the printable polygon from the G-code's machine settings.
    const auto& result = processor.get_result();
    GCodePreviewOutput output;
    output.printable_height = result.printable_height;
    if (result.printable_area.size() >= 3) {
        output.printable_area_coordinates.reserve(result.printable_area.size() * 2);
        for (const auto& point : result.printable_area) {
            output.printable_area_coordinates.push_back(point.x());
            output.printable_area_coordinates.push_back(point.y());
        }
    }

    // Reuse Orca's parsed render configuration; no independent G-code parser is involved.
    // Match Plater::get_colors_for_color_print at the pinned upstream commit.
    // The processor result's extruder palette is the source of truth for G-code imports.
    std::vector<std::string> tool_colors = result.extruder_colors;
    if (tool_colors.empty()) {
        const Slic3r::DynamicConfig render_config = processor.export_config_for_render();
        if (const auto* option = render_config.opt<Slic3r::ConfigOptionStrings>("filament_colour"))
            tool_colors = option->values;
    }
    std::vector<std::string> color_print_colors = tool_colors;
    for (const auto& custom_code : result.custom_gcode_per_print_z) {
        if (custom_code.type == Slic3r::CustomGCode::ColorChange)
            color_print_colors.emplace_back(custom_code.color);
    }
    output.input = libvgcode::convert(result, tool_colors, color_print_colors, viewer, nullptr);
    if (output.input.vertices.empty())
        throw std::runtime_error("The G-code file contains no renderable toolpath moves.");
    return output;
}
} // namespace OrcaPreview