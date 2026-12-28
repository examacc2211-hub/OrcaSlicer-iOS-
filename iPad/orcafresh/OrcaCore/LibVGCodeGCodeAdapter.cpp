///|/ Copyright (c) Prusa Research 2020 - 2023 Enrico Turri @enricoturri1966
///|/ Conversion logic retained from OrcaSlicer src/slic3r/GUI/LibVGCode/LibVGCodeWrapper.cpp.
///|/ Only the wx/OpenGL GUI dependency is removed; the GCodeProcessorResult mapping is unchanged.
///|/ Released under the terms of the AGPLv3 or higher.
#include <Eigen/Geometry>
#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <iterator>
#include <limits>
#include <map>
#include <string>
#include <utility>
#include <vector>
#include "libslic3r/Color.hpp"
#include "libslic3r/GCode/GCodeProcessor.hpp"
#include "libslic3r/Point.hpp"
#include "libslic3r/libslic3r.h"
#include "libvgcode/include/ColorRange.hpp"
#include "libvgcode/include/GCodeInputData.hpp"
#include "libvgcode/include/PathVertex.hpp"
#include "libvgcode/include/Types.hpp"
#include "libvgcode/include/Viewer.hpp"
#include "LibVGCodeGCodeAdapter.hpp"
using Slic3r::decode_color;

namespace {
static constexpr float FullyTransparentMaterialThreshold = 0.1f;
static constexpr float FULL_BLACK_THRESHOLD = 0.2f;
// Exact colour-lift helper from Orca's 3DScene.cpp, separated from wx/GL scene code.
Slic3r::ColorRGBA adjust_color_for_rendering(const Slic3r::ColorRGBA& colors)
{
    const float alpha = std::max(colors.a(), FullyTransparentMaterialThreshold);
    if (colors.r() < FULL_BLACK_THRESHOLD && colors.g() < FULL_BLACK_THRESHOLD && colors.b() < FULL_BLACK_THRESHOLD) {
        const float grey = FULL_BLACK_THRESHOLD + 0.3f * (1.0f - alpha);
        return { grey, grey, grey, alpha };
    }
    return { colors.r(), colors.g(), colors.b(), alpha };
}
} // namespace

namespace libvgcode {
class Viewer;
class LayersClosedByInfill
{
public:
    void add(uint32_t layer_id, int object_id, EGCodeExtrusionRole role, EMoveType type);
    std::vector<uint8_t> finish(size_t layers_count) const;
private:
    std::vector<std::map<int, uint8_t>> m_layers;
    std::map<int, std::pair<uint32_t, uint32_t>> m_sparse_span;
    bool m_labelled{ false };
};
Vec3 convert(const Slic3r::Vec3f& v)
{
    return { v.x(), v.y(), v.z() };
}

Slic3r::Vec3f convert(const Vec3& v)
{
    return { v[0], v[1], v[2] };
}

Mat4x4 convert(const Slic3r::Matrix4f& m)
{
    Mat4x4 ret;
    std::memcpy(ret.data(), m.data(), 16 * sizeof(float));
    return ret;
}

Slic3r::ColorRGBA convert(const Color& c)
{
    static const float inv_255 = 1.0f / 255.0f;
    return { c[0] * inv_255, c[1] * inv_255, c[2] * inv_255, 1.0f };
}

Color convert(const Slic3r::ColorRGBA& c)
{
    // ORCA: Fix dark color rendering. Ensure minimal brightness.
    auto safe_val = [](float v) -> uint8_t {
        return std::max((uint8_t)(v * 255.0f), (uint8_t)48);
    };
    return { safe_val(c.r()), safe_val(c.g()), safe_val(c.b()) };
}

Slic3r::ColorRGBA convert(const ColorWithAlpha& c)
{
    static const float inv_255 = 1.0f / 255.0f;
    return { c[0] * inv_255, c[1] * inv_255, c[2] * inv_255, c[3] * inv_255 };
}

PaletteWithAlpha convert_filament_colors(const std::vector<std::string>& colors_str)
{
    PaletteWithAlpha ret;
    ret.reserve(colors_str.size());
    for (const std::string& color_str : colors_str) {
        Slic3r::ColorRGBA color_rgba;
        if (!decode_color(color_str, color_rgba)) {
            ret.push_back({ DUMMY_COLOR[0], DUMMY_COLOR[1], DUMMY_COLOR[2], 255 });
            continue;
        }
        // as the 3D view draws it: a clear color kept at the least opacity, black lifted
        color_rgba = adjust_color_for_rendering(color_rgba);
        const Color color = convert(color_rgba);
        ret.push_back({ color[0], color[1], color[2], static_cast<uint8_t>(std::lround(255.0f * color_rgba.a())) });
    }
    return ret;
}

Slic3r::ExtrusionRole convert(EGCodeExtrusionRole role)
{
    switch (role)
    {
    case EGCodeExtrusionRole::None:                     { return Slic3r::ExtrusionRole::erNone; }
    case EGCodeExtrusionRole::Perimeter:                { return Slic3r::ExtrusionRole::erPerimeter; }
    case EGCodeExtrusionRole::ExternalPerimeter:        { return Slic3r::ExtrusionRole::erExternalPerimeter; }
    case EGCodeExtrusionRole::OverhangPerimeter:        { return Slic3r::ExtrusionRole::erOverhangPerimeter; }
    case EGCodeExtrusionRole::InternalInfill:           { return Slic3r::ExtrusionRole::erInternalInfill; }
    case EGCodeExtrusionRole::SolidInfill:              { return Slic3r::ExtrusionRole::erSolidInfill; }
    case EGCodeExtrusionRole::TopSolidInfill:           { return Slic3r::ExtrusionRole::erTopSolidInfill; }
    case EGCodeExtrusionRole::Ironing:                  { return Slic3r::ExtrusionRole::erIroning; }
    case EGCodeExtrusionRole::BridgeInfill:             { return Slic3r::ExtrusionRole::erBridgeInfill; }
    case EGCodeExtrusionRole::GapFill:                  { return Slic3r::ExtrusionRole::erGapFill; }
    case EGCodeExtrusionRole::Skirt:                    { return Slic3r::ExtrusionRole::erSkirt; }
    case EGCodeExtrusionRole::SupportMaterial:          { return Slic3r::ExtrusionRole::erSupportMaterial; }
    case EGCodeExtrusionRole::SupportMaterialInterface: { return Slic3r::ExtrusionRole::erSupportMaterialInterface; }
    case EGCodeExtrusionRole::WipeTower:                { return Slic3r::ExtrusionRole::erWipeTower; }
    case EGCodeExtrusionRole::Custom:                   { return Slic3r::ExtrusionRole::erCustom; }
    // ORCA
    case EGCodeExtrusionRole::BottomSurface:            { return Slic3r::ExtrusionRole::erBottomSurface; }
    case EGCodeExtrusionRole::InternalBridgeInfill:     { return Slic3r::ExtrusionRole::erInternalBridgeInfill; }
    case EGCodeExtrusionRole::Brim:                     { return Slic3r::ExtrusionRole::erBrim; }
    case EGCodeExtrusionRole::SupportTransition:        { return Slic3r::ExtrusionRole::erSupportTransition; }
    case EGCodeExtrusionRole::Mixed:                    { return Slic3r::ExtrusionRole::erMixed; }
    default:                                            { return Slic3r::ExtrusionRole::erNone; }
    }
}

EGCodeExtrusionRole convert(Slic3r::ExtrusionRole role)
{
    switch (role)
    {
    case Slic3r::ExtrusionRole::erNone:                        { return EGCodeExtrusionRole::None; }
    case Slic3r::ExtrusionRole::erPerimeter:                   { return EGCodeExtrusionRole::Perimeter; }
    case Slic3r::ExtrusionRole::erExternalPerimeter:           { return EGCodeExtrusionRole::ExternalPerimeter; }
    case Slic3r::ExtrusionRole::erOverhangPerimeter:           { return EGCodeExtrusionRole::OverhangPerimeter; }
    case Slic3r::ExtrusionRole::erInternalInfill:              { return EGCodeExtrusionRole::InternalInfill; }
    case Slic3r::ExtrusionRole::erSolidInfill:                 { return EGCodeExtrusionRole::SolidInfill; }
    case Slic3r::ExtrusionRole::erTopSolidInfill:              { return EGCodeExtrusionRole::TopSolidInfill; }
    case Slic3r::ExtrusionRole::erIroning:                     { return EGCodeExtrusionRole::Ironing; }
    case Slic3r::ExtrusionRole::erBridgeInfill:                { return EGCodeExtrusionRole::BridgeInfill; }
    case Slic3r::ExtrusionRole::erGapFill:                     { return EGCodeExtrusionRole::GapFill; }
    case Slic3r::ExtrusionRole::erSkirt:                       { return EGCodeExtrusionRole::Skirt; }
    case Slic3r::ExtrusionRole::erSupportMaterial:             { return EGCodeExtrusionRole::SupportMaterial; }
    case Slic3r::ExtrusionRole::erSupportMaterialInterface:    { return EGCodeExtrusionRole::SupportMaterialInterface; }
    case Slic3r::ExtrusionRole::erWipeTower:                   { return EGCodeExtrusionRole::WipeTower; }
    case Slic3r::ExtrusionRole::erCustom:                      { return EGCodeExtrusionRole::Custom; }
    // ORCA
    case Slic3r::ExtrusionRole::erBottomSurface:               { return EGCodeExtrusionRole::BottomSurface; }
    case Slic3r::ExtrusionRole::erInternalBridgeInfill:        { return EGCodeExtrusionRole::InternalBridgeInfill; }
    case Slic3r::ExtrusionRole::erBrim:                        { return EGCodeExtrusionRole::Brim; }
    case Slic3r::ExtrusionRole::erSupportTransition:           { return EGCodeExtrusionRole::SupportTransition; }
    case Slic3r::ExtrusionRole::erMixed:                       { return EGCodeExtrusionRole::Mixed; }
    default:                                                   { return EGCodeExtrusionRole::None; }
    }
}

EMoveType convert(Slic3r::EMoveType type)
{
    switch (type)
    {
    case Slic3r::EMoveType::Noop:         { return EMoveType::Noop; }
    case Slic3r::EMoveType::Retract:      { return EMoveType::Retract; }
    case Slic3r::EMoveType::Unretract:    { return EMoveType::Unretract; }
    case Slic3r::EMoveType::Seam:         { return EMoveType::Seam; }
    case Slic3r::EMoveType::Tool_change:  { return EMoveType::ToolChange; }
    case Slic3r::EMoveType::Color_change: { return EMoveType::ColorChange; }
    case Slic3r::EMoveType::Pause_Print:  { return EMoveType::PausePrint; }
    case Slic3r::EMoveType::Custom_GCode: { return EMoveType::CustomGCode; }
    case Slic3r::EMoveType::Travel:       { return EMoveType::Travel; }
    case Slic3r::EMoveType::Wipe:         { return EMoveType::Wipe; }
    case Slic3r::EMoveType::Extrude:      { return EMoveType::Extrude; }
    default:                              { return EMoveType::COUNT; }
    }
}

// EOptionType convert(const Slic3r::GUI::Preview::OptionType& type)
// {
//     switch (type)
//     {
//     case Slic3r::GUI::Preview::OptionType::Travel:          { return EOptionType::Travels; }
//     case Slic3r::GUI::Preview::OptionType::Wipe:            { return EOptionType::Wipes; }
//     case Slic3r::GUI::Preview::OptionType::Retractions:     { return EOptionType::Retractions; }
//     case Slic3r::GUI::Preview::OptionType::Unretractions:   { return EOptionType::Unretractions; }
//     case Slic3r::GUI::Preview::OptionType::Seams:           { return EOptionType::Seams; }
//     case Slic3r::GUI::Preview::OptionType::ToolChanges:     { return EOptionType::ToolChanges; }
//     case Slic3r::GUI::Preview::OptionType::ColorChanges:    { return EOptionType::ColorChanges; }
//     case Slic3r::GUI::Preview::OptionType::PausePrints:     { return EOptionType::PausePrints; }
//     case Slic3r::GUI::Preview::OptionType::CustomGCodes:    { return EOptionType::CustomGCodes; }
// #if VGCODE_ENABLE_COG_AND_TOOL_MARKERS
//     case Slic3r::GUI::Preview::OptionType::CenterOfGravity: { return EOptionType::CenterOfGravity; }
//     case Slic3r::GUI::Preview::OptionType::ToolMarker:      { return EOptionType::ToolMarker; }
// #else
//     // case Slic3r::GUI::Preview::OptionType::CenterOfGravity: { return EOptionType::COUNT; }
//     case Slic3r::GUI::Preview::OptionType::ToolMarker:      { return EOptionType::COUNT; }
// #endif // VGCODE_ENABLE_COG_AND_TOOL_MARKERS
//     default:                                                { return EOptionType::COUNT; }
//     }
// }

ETimeMode convert(const Slic3r::PrintEstimatedStatistics::ETimeMode& mode)
{
    switch (mode)
    {
    case Slic3r::PrintEstimatedStatistics::ETimeMode::Normal:  { return ETimeMode::Normal; }
    case Slic3r::PrintEstimatedStatistics::ETimeMode::Stealth: { return ETimeMode::Stealth; }
    default:                                                   { return ETimeMode::COUNT; }
    }
}

Slic3r::PrintEstimatedStatistics::ETimeMode convert(const ETimeMode& mode)
{
    switch (mode)
    {
    case ETimeMode::Normal:  { return Slic3r::PrintEstimatedStatistics::ETimeMode::Normal; }
    case ETimeMode::Stealth: { return Slic3r::PrintEstimatedStatistics::ETimeMode::Stealth; }
    default:                 { return Slic3r::PrintEstimatedStatistics::ETimeMode::Count; }
    }
}

// libvgcode finds where a path starts from a phantom vertex placed at the previous move's
// position. Every move that is not an option marker (extrusions, travels, wipes, and Noop or
// unmapped moves) starts a path when it is the first move, or when it differs from the previous
// move in type, role or a value the preview colors by. convert() sizes its vertex array by
// counting these, so the count and the fill must both use this test.
static bool starts_path(const Slic3r::GCodeProcessorResult::MoveVertex& prev,
                        const Slic3r::GCodeProcessorResult::MoveVertex& curr, bool first_move)
{
    const EOptionType option_type = move_type_to_option(convert(curr.type));
    if (option_type != EOptionType::COUNT && option_type != EOptionType::Travels && option_type != EOptionType::Wipes)
        return false;
    return first_move || prev.type != curr.type || prev.extrusion_role != curr.extrusion_role
        // ORCA: Split the path when a preview value changes.
        || prev.mm3_per_mm != curr.mm3_per_mm || prev.acceleration != curr.acceleration || prev.jerk != curr.jerk;
}

void LayersClosedByInfill::add(uint32_t layer_id, int object_id, EGCodeExtrusionRole role, EMoveType type)
{
    if (type != EMoveType::Extrude)
        return;
    uint8_t bit = 0;
    switch (role) {
    case EGCodeExtrusionRole::Perimeter:
    case EGCodeExtrusionRole::ExternalPerimeter:
    case EGCodeExtrusionRole::OverhangPerimeter:
        bit = 1; break;
    case EGCodeExtrusionRole::InternalInfill: {
        bit = 2;
        auto [it, inserted] = m_sparse_span.emplace(object_id, std::make_pair(layer_id, layer_id));
        if (!inserted) {
            it->second.first = std::min(it->second.first, layer_id);
            it->second.second = std::max(it->second.second, layer_id);
        }
        break;
    }
    case EGCodeExtrusionRole::SolidInfill:
    case EGCodeExtrusionRole::TopSolidInfill:
    case EGCodeExtrusionRole::Ironing:
    case EGCodeExtrusionRole::BridgeInfill:
    case EGCodeExtrusionRole::BottomSurface:
    case EGCodeExtrusionRole::InternalBridgeInfill:
        bit = 4; break;
    default:
        return;
    }
    if (layer_id >= m_layers.size())
        m_layers.resize(static_cast<size_t>(layer_id) + 1);
    m_layers[layer_id][object_id] |= bit;
    m_labelled |= object_id >= 0;
}

std::vector<uint8_t> LayersClosedByInfill::finish(size_t layers_count) const
{
    if (!m_labelled)
        return {};
    std::vector<uint8_t> ret(layers_count, 0);
    for (size_t i = 0; i < std::min(layers_count, m_layers.size()); ++i) {
        // closed when something is printed and every object printed is closed
        bool from_above = !m_layers[i].empty();
        bool from_below = from_above;
        for (const auto& [object_id, bits] : m_layers[i]) {
            if ((bits & 2) != 0)
                continue;
            const bool solid = (bits & 4) != 0;
            const auto span = m_sparse_span.find(object_id);
            const bool sparse_above = span != m_sparse_span.end() && span->second.second > i;
            const bool sparse_below = span != m_sparse_span.end() && span->second.first < i;
            from_above &= solid && !sparse_above;
            from_below &= solid && !sparse_below;
        }
        ret[i] = static_cast<uint8_t>((from_above ? 1 : 0) | (from_below ? 2 : 0));
    }
    return ret;
}

GCodeInputData convert(const Slic3r::GCodeProcessorResult& result, const std::vector<std::string>& str_tool_colors,
    const std::vector<std::string>& str_color_print_colors, const Viewer& viewer,
    const Slic3r::Transform3d* belt_xform)
{
    GCodeInputData ret;

    // Belt printers: optionally map each vertex DISPLAY position from machine
    // (G-code) space back to model/Cartesian space using the general belt
    // back-transform (handles any mesh rotation + shear + axis remap, not just
    // 45 deg). Only the rendered position is transformed; layer_id, times and
    // the volumetric/flow math below keep the original machine-space values.
    auto xform_pos = [belt_xform](const Slic3r::Vec3f& v) -> Vec3 {
        if (belt_xform != nullptr)
            return convert(Slic3r::Vec3f((*belt_xform * v.cast<double>()).cast<float>()));
        return convert(v);
    };

    ret.tools_colors = convert_filament_colors(str_tool_colors);
    ret.color_print_colors = convert_filament_colors(str_color_print_colors.empty() ? str_tool_colors : str_color_print_colors);

    const std::vector<Slic3r::GCodeProcessorResult::MoveVertex>& moves = result.moves;
    // One vertex per move after the first, plus a phantom in front of every path start. Reserving
    // the exact count leaves nothing to shrink afterwards, and shrinking would copy the whole array
    // while both copies are alive.
    size_t vertices_count = moves.empty() ? 0 : moves.size() - 1;
    for (size_t i = 1; i < moves.size(); ++i)
        if (starts_path(moves[i - 1], moves[i], i == 1))
            ++vertices_count;
    ret.vertices.reserve(vertices_count);
    // libvgcode numbers its layers from the vertices it is given and expects them to
    // arrive one layer after the other with consecutive ids: a layer without any move
    // (a belt file can carry layer changes that print nothing) would leave a gap, and
    // every later vertex would then be folded into the last layer created.  Renumber
    // the ids consecutively over the moves that exist.
    uint32_t src_layer_id = std::numeric_limits<uint32_t>::max();
    uint32_t layer_id     = 0;
    LayersClosedByInfill closed_layers;
    for (size_t i = 1; i < moves.size(); ++i) {
        const Slic3r::GCodeProcessorResult::MoveVertex& curr = moves[i];
        const Slic3r::GCodeProcessorResult::MoveVertex& prev = moves[i - 1];
        const EMoveType curr_type = convert(curr.type);
        const EGCodeExtrusionRole curr_role = convert(curr.extrusion_role);
        if (curr.layer_id != src_layer_id) {
            if (src_layer_id != std::numeric_limits<uint32_t>::max())
                ++ layer_id;
            src_layer_id = curr.layer_id;
        }
        closed_layers.add(layer_id, curr.object_label_id, curr_role, curr_type);
        if (starts_path(prev, curr, i == 1)) {
            // to allow libvgcode to properly detect the start/end of a path we need to add a 'phantom' vertex
            // equal to the current one with the exception of the position, which should match the previous move position,
            // and the times, which are set to zero
#if VGCODE_ENABLE_COG_AND_TOOL_MARKERS
            const libvgcode::PathVertex vertex = { xform_pos(prev.position), curr.height, curr.width, curr.feedrate, prev.actual_feedrate,
                curr.mm3_per_mm, curr.fan_speed, curr.temperature, 0.0f, curr_role, curr_type,
                static_cast<uint32_t>(curr.gcode_id), layer_id,
                static_cast<uint8_t>(curr.extruder_id), static_cast<uint8_t>(curr.cp_color_id), { 0.0f, 0.0f },
                /* ORCA: Add Pressure Advance visualization support */ 0.0f, curr.pressure_advance,
                /* ORCA: Add Acceleration visualization support */ curr.acceleration,
                /* ORCA: Add Jerk visualization support */ curr.jerk };
#else
            const libvgcode::PathVertex vertex = { xform_pos(prev.position), curr.height, curr.width, curr.feedrate, prev.actual_feedrate,
                curr.mm3_per_mm, curr.fan_speed, curr.temperature, curr_role, curr_type,
                static_cast<uint32_t>(curr.gcode_id), layer_id,
                static_cast<uint8_t>(curr.extruder_id), static_cast<uint8_t>(curr.cp_color_id), { 0.0f, 0.0f },
                /* ORCA: Add Pressure Advance visualization support */ 0.0f, curr.pressure_advance,
                /* ORCA: Add Acceleration visualization support */ curr.acceleration,
                /* ORCA: Add Jerk visualization support */ curr.jerk };
#endif // VGCODE_ENABLE_COG_AND_TOOL_MARKERS
            ret.vertices.emplace_back(vertex);
        }

#if VGCODE_ENABLE_COG_AND_TOOL_MARKERS
        const libvgcode::PathVertex vertex = { xform_pos(curr.position), curr.height, curr.width, curr.feedrate, curr.actual_feedrate,
            curr.mm3_per_mm, curr.fan_speed, curr.temperature,
            result.filament_densities[curr.extruder_id] * curr.mm3_per_mm * (curr.position - prev.position).norm(),
            curr_role, curr_type, static_cast<uint32_t>(curr.gcode_id), layer_id,
            static_cast<uint8_t>(curr.extruder_id), static_cast<uint8_t>(curr.cp_color_id), curr.time,
            /* ORCA: Add Pressure Advance visualization support */ 0.0f, curr.pressure_advance,
            /* ORCA: Add Acceleration visualization support */ curr.acceleration,
            /* ORCA: Add Jerk visualization support */ curr.jerk };
#else
        const libvgcode::PathVertex vertex = { xform_pos(curr.position), curr.height, curr.width, curr.feedrate, curr.actual_feedrate,
            curr.mm3_per_mm, curr.fan_speed, curr.temperature, curr_role, curr_type,
            static_cast<uint32_t>(curr.gcode_id), layer_id,
            static_cast<uint8_t>(curr.extruder_id), static_cast<uint8_t>(curr.cp_color_id), curr.time,
            /* ORCA: Add Pressure Advance visualization support */ 0.0f, curr.pressure_advance,
            /* ORCA: Add Acceleration visualization support */ curr.acceleration,
            /* ORCA: Add Jerk visualization support */ curr.jerk };
#endif // VGCODE_ENABLE_COG_AND_TOOL_MARKERS
        ret.vertices.emplace_back(vertex);
    }
    assert(ret.vertices.size() == vertices_count);
    // A no-op when the count above is exact; restores the exact fit if the count ever drifts.
    ret.vertices.shrink_to_fit();

    // Note: the belt designed-view anchoring (recovering the per-object placement/
    // lift translation the linear back-transform cannot) is folded into belt_xform
    // by the caller (GCodeViewer::load_as_gcode), which anchors onto the upright
    // model bounding box. Nothing extra to do here.

    ret.spiral_vase_mode = result.spiral_vase_mode;
    ret.layers_closed = closed_layers.finish(moves.size() > 1 ? static_cast<size_t>(layer_id) + 1 : 0);

    return ret;
}
} // namespace libvgcode