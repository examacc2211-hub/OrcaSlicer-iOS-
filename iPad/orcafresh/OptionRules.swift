import Foundation

// Option dependencies, ported from the OrcaSlicer desktop sources (commit b493101):
//   Process : ConfigManipulation::toggle_print_fff_options   (GUI/ConfigManipulation.cpp)
//   Filament: TabFilament::toggle_options / update_filament_overrides_page   (GUI/Tab.cpp)
//   Printer : TabPrinter::toggle_options                      (GUI/Tab.cpp)
// toggle_line(...)  -> the row is hidden            (RuleResult.visible)
// toggle_field(...) / toggle_option(...) -> the row is disabled, with the reason text as tooltip (RuleResult.enabled)
//
// NOT ported: the parts of these functions (and of TabPrint::update / check_* in ConfigManipulation) that
// *rewrite values* and ask the user with a dialog (spiral vase, firmware retraction, arc fitting, ...).
// Here the dependent rows are only shown/hidden/disabled, as the desktop does before those dialogs.

struct RuleResult {
    var visible = true
    var enabled = true
    var reason: String? = nil
}

struct RuleContext {
    var cfg: [String: [String]]          // values of the preset being edited
    var printer: [String: [String]]      // values of the selected printer
    var isBBL = false                    // printer vendor is BBL (PresetBundle::is_bbl_vendor)
    var mode = 0                         // 0 simple, 1 advanced, 2 expert, 3 develop
    var isGlobalConfig = true

    func s(_ k: String) -> String { cfg[k]?.first ?? "" }
    func b(_ k: String) -> Bool { let v = s(k); return v == "1" || v == "true" }
    func f(_ k: String) -> Double { RuleContext.num(s(k)) }
    func i(_ k: String) -> Int { Int(RuleContext.num(s(k)).rounded()) }
    func has(_ k: String) -> Bool { cfg[k] != nil }
    func ps(_ k: String) -> String { printer[k]?.first ?? "" }
    func pb(_ k: String) -> Bool { let v = ps(k); return v == "1" || v == "true" }
    func pf(_ k: String) -> Double { RuleContext.num(ps(k)) }
    func isNil(_ k: String) -> Bool { s(k) == "nil" }

    static func num(_ s: String) -> Double {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%") { t.removeLast() }
        return Double(t) ?? 0
    }
}

struct RuleSet {
    private(set) var results: [String: RuleResult] = [:]

    // toggle_line: hide the whole row when `on` is false
    mutating func line(_ key: String, _ on: Bool, _ reason: String? = nil) {
        var r = results[key] ?? RuleResult()
        r.visible = on
        if !on, let x = reason { r.reason = x }
        results[key] = r
    }
    mutating func line(_ keys: [String], _ on: Bool, _ reason: String? = nil) { for k in keys { line(k, on, reason) } }

    // toggle_field / toggle_option: disable the control when `on` is false
    mutating func field(_ key: String, _ on: Bool, _ reason: String? = nil) {
        var r = results[key] ?? RuleResult()
        r.enabled = on
        if !on, let x = reason { r.reason = x }
        results[key] = r
    }
    mutating func field(_ keys: [String], _ on: Bool, _ reason: String? = nil) { for k in keys { field(k, on, reason) } }
}

enum OptionRules {
    static func rules(for kind: PresetKind, _ c: RuleContext) -> [String: RuleResult] {
        switch kind {
        case .process: return process(c)
        case .filament: return filament(c)
        case .machine: return printer(c)
        }
    }

    // MARK: infill pattern helpers (PrintConfig.hpp)
    static let multilinePatterns: Set<String> = [
        "gyroid", "grid", "rectilinear", "tpmsd", "tpmsfk", "crosshatch", "honeycomb", "lateral-lattice",
        "lateral-honeycomb", "concentric", "cubic", "tri-hexagon", "alignedrectilinear", "lightning", "3dhoneycomb",
        "adaptivecubic", "supportcubic", "triangles", "quartercubic", "archimedeanchords", "hilbertcurve", "octagramspiral"]
    static let adaptivePatterns: Set<String> = ["gyroid", "tpmsd", "tpmsfk"]
    static let strategyPatterns: Set<String> = ["grid", "triangles", "tri-hexagon", "cubic", "quartercubic", "adaptivecubic", "supportcubic"]
    static let separablePatterns: Set<String> = [
        "monotonic", "monotonicline", "rectilinear", "alignedrectilinear", "zigzag", "crosszag", "lockedzag", "line", "grid",
        "triangles", "tri-hexagon", "cubic", "quartercubic", "honeycomb", "3dhoneycomb", "lateral-honeycomb", "lateral-lattice",
        "crosshatch", "tpmsd", "tpmsfk", "gyroid", "hilbertcurve", "archimedeanchords", "octagramspiral"]
    static let globalFillPatterns: Set<String> = ["monotonicline", "rectilinear", "alignedrectilinear", "contourconcentric", "archimedeanchords", "octagramspiral"]
    static let centeredFillPatterns: Set<String> = ["concentric", "contourconcentric", "spiralinset", "archimedeanchords", "octagramspiral"]

    static func smoothable(_ p: String, multiline: Int, strategy: String) -> Bool {
        switch p {
        case "hilbertcurve", "octagramspiral", "lightning", "honeycomb", "3dhoneycomb", "concentric", "crosshatch": return true
        case "grid", "triangles", "tri-hexagon", "cubic", "quartercubic":
            return strategy == "default" ? multiline > 1 : strategy == "non_crossing"
        default: return false
        }
    }

    // MARK: Process
    static func process(_ c: RuleContext) -> [String: RuleResult] {
        var r = RuleSet()
        let flavor = c.ps("gcode_flavor")
        let marlinFw = flavor == "marlin2", klipper = flavor == "klipper"
        let isBelt = c.pb("belt_printer")
        var beltTilted = false
        if isBelt {
            let axis = c.ps("belt_slice_rotation")
            let tilt = abs(c.pf("belt_slice_rotation_angle"))
            // BELT_BRIM_MIN_TILT_DEG = 1, BELT_BRIM_MAX_TILT_DEG = 85 (libslic3r/BeltBrim.hpp)
            beltTilted = (axis == "x" || axis == "y") && tilt >= 1 && tilt <= 85
        }

        let slope = c.f("max_volumetric_extrusion_rate_slope") > 0
        let slopeReason = "Set the maximum volumetric extrusion rate slope above zero to use extrusion rate smoothing."
        r.field("enable_arc_fitting", !slope && !isBelt, "Arc fitting is unavailable for belt printers and when extrusion rate smoothing is enabled.")
        r.line("max_volumetric_extrusion_rate_slope_segment_length", slope, slopeReason)
        r.line("extrusion_rate_smoothing_external_perimeter_only", slope, slopeReason)

        let havePerimeters = c.i("wall_loops") > 0
        let wallReason = "Set wall loops above zero to use this setting."
        r.field(["extra_perimeters_on_overhangs", "ensure_vertical_shell_thickness", "detect_thin_wall", "detect_overhang_wall",
                 "seam_position", "staggered_inner_seams", "wall_sequence", "outer_wall_line_width"], havePerimeters, wallReason)
        r.field(["inner_wall_speed", "outer_wall_speed", "small_perimeter_speed", "small_perimeter_threshold",
                 "inner_wall_volumetric_flow", "outer_wall_volumetric_flow"], havePerimeters, wallReason)

        let density = c.f("sparse_infill_density")
        let haveInfill = density > 0
        r.line(["sparse_infill_pattern", "infill_combination", "fill_multiline", "infill_direction", "infill_complete_top",
                "minimum_sparse_infill_area", "sparse_infill_filament_id", "infill_shift_step", "sparse_infill_rotate_template",
                "symmetric_infill_y_axis"], haveInfill, "This setting is hidden because sparse infill density is zero.")
        let pattern = c.s("sparse_infill_pattern")
        let haveAnchor = haveInfill && pattern != "concentric" && pattern != "spiralinset"
        let anchorReason = "Infill anchors require nonzero sparse infill density and a pattern other than Concentric or Spiral Inset."
        r.line("infill_anchor", haveAnchor, anchorReason)
        r.line("infill_anchor_max", haveAnchor, anchorReason)
        let combined = c.b("infill_combination") && haveInfill
        r.line("infill_combination_max_layer_height", combined, "Enable infill combination and use nonzero sparse infill density to show this setting.")
        let multiline = multilinePatterns.contains(pattern)
        let adaptivePattern = haveInfill && density < 100 && adaptivePatterns.contains(pattern)
        r.line("adaptive_infill_mode", adaptivePattern, "Select Gyroid, TPMS-D or TPMS-FK infill with sparse infill density greater than zero and less than 100%.")
        let adaptive = adaptivePattern && c.s("adaptive_infill_mode") != "disabled"
        let adaptiveReason = "Enable adaptive density for Gyroid, TPMS-D or TPMS-FK infill with sparse infill density greater than zero and less than 100%."
        r.line("adaptive_infill_interior_density", adaptive, adaptiveReason)
        r.line("adaptive_infill_gradient", adaptive, adaptiveReason)
        r.line("gyroid_optimized", haveInfill && pattern == "gyroid" && !adaptive,
               "Select Gyroid infill with nonzero sparse infill density and disable adaptive density to use this setting.")
        r.line("sparse_infill_strategy", haveInfill && strategyPatterns.contains(pattern),
               "Select the Grid, Triangles, Tri-hexagon, Cubic, Quarter Cubic, Adaptive Cubic or Support Cubic sparse infill pattern with nonzero sparse infill density to use this setting.")
        if haveInfill {
            r.field("fill_multiline", multiline, "The selected sparse infill pattern does not support multiline infill.")
            let anchorOK = pattern != "line"
            r.field("infill_anchor_max", anchorOK, "The Line infill pattern does not support infill anchors.")
            let hasAnchors = anchorOK && c.f("infill_anchor_max") > 0
            r.field("infill_anchor", hasAnchors, "Select an infill pattern other than Line and set the maximum infill anchor length above zero.")
        }
        let crossZag = pattern == "crosszag", lockedZag = pattern == "lockedzag", zigZag = pattern == "zigzag"
        r.line("infill_shift_step", crossZag || lockedZag, "Select the Cross Zag or Locked Zag sparse infill pattern to use this setting.")
        r.line(["skeleton_infill_density", "skin_infill_density", "infill_lock_depth", "skin_infill_depth",
                "skin_infill_line_width", "skeleton_infill_line_width"], lockedZag, "Select the Locked Zag sparse infill pattern to use this setting.")
        r.line("symmetric_infill_y_axis", zigZag || crossZag || lockedZag, "Select the Zig Zag, Cross Zag or Locked Zag sparse infill pattern to use this setting.")
        r.line("infill_complete_top", haveInfill && pattern == "3dhoneycomb", "Select 3D Honeycomb infill with nonzero sparse infill density to use this setting.")

        let spiral = c.has("spiral_mode") && c.b("spiral_mode")
        let rangeSpiral = c.has("range_spiral_mode") && c.b("range_spiral_mode")
        if c.has("range_spiral_mode_smooth") { r.line("range_spiral_mode_smooth", rangeSpiral) }
        if c.has("range_spiral_max_xy_smoothing") { r.line("range_spiral_max_xy_smoothing", rangeSpiral && c.b("range_spiral_mode_smooth")) }
        if c.has("range_spiral_starting_flow_ratio") { r.line("range_spiral_starting_flow_ratio", rangeSpiral) }
        if c.has("range_spiral_finishing_flow_ratio") { r.line("range_spiral_finishing_flow_ratio", rangeSpiral) }
        let spiralReason = "Enable spiral vase mode to use this setting."
        r.line("spiral_mode_smooth", spiral, spiralReason)
        r.line("spiral_mode_max_xy_smoothing", spiral && c.b("spiral_mode_smooth"), "Enable spiral vase mode and spiral smoothing to use this setting.")
        r.line("spiral_starting_flow_ratio", spiral, spiralReason)
        r.line("spiral_finishing_flow_ratio", spiral, spiralReason)

        let hasTopLayers = c.i("top_shell_layers") > 0 || (spiral && c.i("bottom_shell_layers") > 1)
        let topLayersReason = "This setting requires top shell layers, or more than one bottom shell layer in spiral vase mode."
        let hasTopShell = hasTopLayers && c.f("top_surface_density") > 0
        let topShellReason = "This setting requires a top shell with nonzero top surface density."
        let hasBottom = c.i("bottom_shell_layers") > 0
        let bottomReason = "Set bottom shell layers above zero to use this setting."
        let hasSolid = hasTopLayers || hasBottom
        r.line("sparse_infill_smooth_factor", haveInfill && smoothable(pattern, multiline: c.i("fill_multiline"), strategy: c.s("sparse_infill_strategy")),
               "Use nonzero sparse infill density and an infill pattern that supports smoothing to use this setting.")
        r.field("top_surface_pattern", hasTopShell, topShellReason)
        r.field("bottom_surface_pattern", hasBottom, bottomReason)
        r.field("top_surface_density", hasTopLayers, topLayersReason)
        r.field("bottom_surface_density", hasBottom, bottomReason)
        r.field("top_layer_direction", hasTopShell, topShellReason)
        r.field("bottom_layer_direction", hasBottom, bottomReason)
        r.line(["top_surface_expansion", "top_surface_expansion_margin", "top_surface_expansion_direction"], hasTopShell, topShellReason)
        let topExp = c.f("top_surface_expansion") > 0
        r.field(["top_surface_expansion_margin", "top_surface_expansion_direction"], topExp, "Set top surface expansion above zero to use this setting.")
        r.line(["bottom_surface_expansion", "bottom_surface_expansion_margin", "bottom_surface_expansion_direction"], hasBottom, bottomReason)
        let botExp = c.f("bottom_surface_expansion") > 0
        r.field(["bottom_surface_expansion_margin", "bottom_surface_expansion_direction"], botExp, "Set bottom surface expansion above zero to use this setting.")

        let topCentered = ["archimedeanchords", "octagramspiral"].contains(c.s("top_surface_pattern"))
        let botCentered = ["archimedeanchords", "octagramspiral"].contains(c.s("bottom_surface_pattern"))
        r.line("center_of_surface_pattern", (hasTopShell && topCentered) || (hasBottom && botCentered),
               "Use a top or bottom shell with the Archimedean Chords or Octagram Spiral surface pattern.")
        r.line("separated_infills", separablePatterns.contains(pattern), "The selected sparse infill pattern does not support separated infills.")
        r.line("top_surface_fill_order", hasTopShell && centeredFillPatterns.contains(c.s("top_surface_pattern")),
               "Use a top shell with nonzero surface density and a centered surface pattern to use this setting.")
        r.line("bottom_surface_fill_order", hasBottom && centeredFillPatterns.contains(c.s("bottom_surface_pattern")),
               "Use bottom shell layers and a centered surface pattern to use this setting.")
        func canFillGlobally(_ pk: String, _ ok: String) -> Bool {
            let p = c.s(pk)
            return globalFillPatterns.contains(p) && (!centeredFillPatterns.contains(p) || c.s(ok) == "default")
        }
        r.line("top_surface_global_fill", hasTopShell && canFillGlobally("top_surface_pattern", "top_surface_fill_order"),
               "Use a top shell with nonzero surface density, and a global surface pattern, to use this setting.")
        r.line("bottom_surface_global_fill", hasBottom && canFillGlobally("bottom_surface_pattern", "bottom_surface_fill_order"),
               "Use bottom shell layers and a global surface pattern to use this setting.")

        let infillOrShell = "Use nonzero sparse infill density or top or bottom shell layers to edit this setting."
        r.field(["infill_direction", "sparse_infill_line_width", "gap_fill_target", "filter_out_gap_fill", "infill_wall_overlap",
                 "bridge_angle", "internal_bridge_angle", "relative_bridge_angle", "solid_infill_direction",
                 "solid_infill_rotate_template", "internal_solid_infill_pattern", "internal_solid_filament_id",
                 "top_surface_filament_id", "bottom_surface_filament_id"], haveInfill || hasSolid, infillOrShell)
        r.field(["sparse_infill_speed", "bridge_speed", "internal_bridge_speed", "sparse_infill_volumetric_flow",
                 "bridge_volumetric_flow", "internal_bridge_volumetric_flow"], haveInfill || hasSolid, infillOrShell)
        r.field("top_shell_thickness", !spiral && hasTopLayers, "Disable spiral vase mode and set top shell layers above zero to edit top shell thickness.")
        r.field("bottom_shell_thickness", hasBottom, bottomReason)
        r.field(["gap_infill_speed", "gap_infill_volumetric_flow"], havePerimeters, wallReason)
        r.field("top_surface_line_width", hasTopShell, topShellReason)
        r.field(["top_surface_speed", "top_surface_volumetric_flow"], hasTopShell, topShellReason)

        let volumetric = c.b("enable_volumetric_speeds")
        for f in ["initial_layer", "initial_layer_infill", "outer_wall", "inner_wall", "sparse_infill", "internal_solid_infill",
                  "top_surface", "gap_infill", "support", "support_interface", "bridge"] {
            r.line(f + "_speed", !volumetric, "Disable volumetric speeds to use this setting.")
            r.line(f + "_volumetric_flow", volumetric, "Enable volumetric speeds to use this setting.")
        }

        let defAccel = c.f("default_acceleration") > 0
        r.field(["outer_wall_acceleration", "inner_wall_acceleration", "initial_layer_acceleration", "initial_layer_travel_acceleration",
                 "top_surface_acceleration", "travel_acceleration", "bridge_acceleration", "sparse_infill_acceleration",
                 "internal_solid_infill_acceleration"], defAccel, "Set default acceleration above zero to edit acceleration for individual extrusion roles.")
        var machineJD = false
        if marlinFw { machineJD = (c.printer["machine_max_junction_deviation"]?.first.map { RuleContext.num($0) > 0 }) ?? false }
        r.line("default_junction_deviation", marlinFw, "This setting requires the Marlin firmware G-code flavor.")
        let jerkKeys = ["outer_wall_jerk", "inner_wall_jerk", "initial_layer_jerk", "initial_layer_travel_jerk", "top_surface_jerk", "travel_jerk", "infill_jerk"]
        if machineJD {
            r.field("default_junction_deviation", true)
            r.field("default_jerk", false, "Jerk settings are unavailable while the printer uses junction deviation.")
            r.line(jerkKeys, false, "Jerk settings are unavailable while the printer uses junction deviation.")
        } else {
            r.field("default_junction_deviation", false, "Set the printer junction deviation limit above zero with the Marlin firmware G-code flavor to edit this setting.")
            r.field("default_jerk", true)
            let haveJerk = c.has("default_jerk") && c.f("default_jerk") > 0
            r.line(jerkKeys, true)
            r.field(jerkKeys, haveJerk, "Set default jerk above zero to edit jerk for individual extrusion roles.")
        }

        // skirt
        let haveSkirt = c.i("skirt_loops") > 0 && !isBelt
        let skirtReason = "Use a non-belt printer with skirt loops above zero to use this setting."
        r.field("skirt_height", haveSkirt && c.s("draft_shield") != "enabled",
                "Use a non-belt printer with skirt loops above zero and disable the full-height draft shield to edit skirt height.")
        r.line("single_loop_draft_shield", haveSkirt, skirtReason)
        r.field(["skirt_type", "min_skirt_length", "skirt_distance", "skirt_start_angle", "skirt_speed", "draft_shield"], haveSkirt, skirtReason)
        if isBelt {
            r.field("skirt_loops", false, "Skirts are unavailable for belt printers.")
            r.field("skirt_height", false, "Skirts are unavailable for belt printers.")
        }

        // brim
        let brimType = c.s("brim_type")
        let haveBrim = brimType != "no_brim"
        let brimReason = "Select a brim type other than No brim to use this setting."
        r.field("brim_object_gap", haveBrim, brimReason)
        let flatBrim = "Enable a brim on a printer without a tilted belt to use this setting."
        r.field("brim_use_efc_outline", haveBrim && !beltTilted, flatBrim)
        r.field("combine_brims", haveBrim && !beltTilted, flatBrim)
        let haveBrimWidth = haveBrim && brimType != "auto_brim" && brimType != "painted"
        r.field("brim_width", haveBrimWidth || (haveBrim && beltTilted), "Select a brim type with an editable width, or enable a brim on a tilted belt printer.")
        r.field("brim_flow_ratio", haveBrim, brimReason)
        r.field("brim_filament_id", haveBrim, brimReason)
        for k in ["leading_brim_length", "extra_brim_width"] {
            r.line(k, beltTilted, "This setting requires a belt printer with a tilted slicing plane.")
            r.field(k, beltTilted && haveBrim, "Enable a brim on a belt printer with a tilted slicing plane to use this setting.")
        }
        r.field(["outer_wall_filament_id", "inner_wall_filament_id"], havePerimeters || haveBrim, "Enable walls or a brim to select the wall filament.")
        let earBrim = brimType == "brim_ears" && !beltTilted
        let paintedBrim = brimType == "painted" && !beltTilted
        let brimWidth = c.f("brim_width")
        r.field(["brim_ears_max_angle", "brim_ears_detection_length"], brimWidth > 0, "Set brim width above zero to edit brim ear detection.")
        r.field("brim_ears_outer_only", paintedBrim || brimWidth > 0, "Use painted brim ears or set brim width above zero to edit this setting.")
        r.line(["brim_ears_max_angle", "brim_ears_detection_length"], earBrim, "Select automatic brim ears on a printer without a tilted belt to use this setting.")
        r.line("brim_ears_outer_only", earBrim || paintedBrim, "Select automatic or painted brim ears on a printer without a tilted belt to use this setting.")
        r.line("elefant_foot_compensation_layers", c.f("elefant_foot_compensation") > 0 || RuleContext.num(c.s("elefant_foot_layers_density")) < 100,
               "Enable elephant foot compensation or set elephant foot layer density below 100% to use this setting.")

        // raft / support
        let haveRaft = c.i("raft_layers") > 0 && !isBelt
        if isBelt { r.field("raft_layers", false, "Rafts are unavailable for belt printers.") }
        let haveSupport = c.b("enable_support") || haveRaft
        let enableSupportReason = "Enable support to edit this setting."
        let supportReason = isBelt ? enableSupportReason : "Enable support or add raft layers to edit this setting."
        let supportType = c.s("support_type")
        let isAuto = supportType.hasSuffix("(auto)"), isTree = supportType.hasPrefix("tree")
        let haveInterface = c.i("support_interface_top_layers") > 0 || c.i("support_interface_bottom_layers") > 0
        let supportSoluble = haveSupport && c.f("support_top_z_distance") == 0
        let style = c.s("support_style")
        r.field(["support_style", "support_base_pattern", "support_base_pattern_spacing", "support_expansion", "support_angle",
                 "support_interface_pattern", "support_interface_top_layers", "support_interface_bottom_layers",
                 "bridge_no_support", "max_bridge_length", "support_top_z_distance", "support_bottom_z_distance",
                 "support_type", "support_on_build_plate_only", "support_critical_regions_only", "support_interface_not_for_body",
                 "support_object_xy_distance", "support_object_first_layer_gap", "independent_support_layer_height"], haveSupport, supportReason)
        r.field("support_threshold_angle", haveSupport && isAuto, !haveSupport ? supportReason : "Select an automatic support type to edit the threshold angle.")
        r.field("support_threshold_overlap", c.i("support_threshold_angle") == 0 && haveSupport && isAuto,
                !haveSupport ? supportReason : "Select an automatic support type and set the threshold angle to zero to edit threshold overlap.")
        let supportIsTree = c.b("enable_support") && isTree
        let supportIsOrganic = supportIsTree && (style == "organic" || style == "default")
        let supportIsNormalTree = supportIsTree && !supportIsOrganic
        r.line("support_threshold_overlap", !supportIsTree, "Threshold overlap is unavailable for tree supports.")
        r.line(["tree_support_branch_angle", "tree_support_branch_distance", "tree_support_branch_diameter", "tree_support_auto_brim",
                "tree_support_brim_width"], supportIsNormalTree, "Enable tree supports and select a style other than Organic or Default to show this setting.")
        r.line(["tree_support_branch_angle_organic", "tree_support_branch_distance_organic", "tree_support_branch_diameter_organic",
                "tree_support_angle_slow", "tree_support_tip_diameter", "tree_support_top_rate", "tree_support_branch_diameter_angle"],
               supportIsOrganic, "Enable tree supports with the Organic or Default style to show this setting.")
        r.line("independent_support_layer_height", haveSupport && !supportIsOrganic,
               !haveSupport ? supportReason : "Independent support layer height is unavailable for organic tree supports.")
        r.field("tree_support_brim_width", supportIsTree && !c.b("tree_support_auto_brim"),
                "Enable tree supports and turn off automatic brim width to edit the tree support brim width.")
        r.line("max_bridge_length", supportIsTree, "Enable tree supports to show the maximum bridge length.")
        r.line("bridge_no_support", !supportIsTree, "Tree supports use maximum bridge length instead of the bridge support setting.")
        r.line("support_critical_regions_only", isAuto && supportIsTree, "Enable automatic tree supports to show this setting.")
        r.field(["support_interface_filament", "support_interface_loop_pattern", "support_bottom_interface_spacing"], haveSupport && haveInterface,
                !haveSupport ? supportReason : "Set top or bottom support interface layers above zero to edit this setting.")
        let canIronSupport = haveRaft || (haveSupport && c.i("support_interface_top_layers") > 0)
        r.field("support_ironing", canIronSupport, "Enable a raft, or enable supports with top interface layers, to use support ironing.")
        let hasSupportIroning = canIronSupport && c.b("support_ironing")
        r.line(["support_ironing_pattern", "support_ironing_flow", "support_ironing_spacing"], hasSupportIroning,
               "Enable support ironing with a raft or top support interface layers to show this setting.")
        r.field("support_interface_spacing", haveSupport && haveInterface && !hasSupportIroning,
                !haveSupport ? supportReason : (!haveInterface ? "Set top or bottom support interface layers above zero to edit interface spacing."
                                                                : "Support ironing requires a solid interface, so interface spacing cannot be edited."))
        r.field(["small_support_perimeter_speed", "small_support_perimeter_threshold"], c.b("enable_support"), enableSupportReason)
        r.field("inner_wall_line_width", havePerimeters || haveSkirt || haveBrim, "Enable walls, a skirt or a brim to edit inner wall line width.")
        r.field("support_filament", haveSupport || haveSkirt, "Enable support, a raft, or a skirt to select the support filament.")
        r.line("raft_contact_distance", haveRaft && !supportSoluble,
               !haveRaft ? "Add raft layers to show raft contact distance." : "Raft contact distance is unavailable when the top support Z distance is zero.")
        r.line("raft_expansion", haveRaft, "Add raft layers to show raft expansion.")
        r.field("raft_expansion", !(isTree && (style == "tree_slim" || style == "tree_strong" || style == "tree_hybrid")),
                "Slim, Strong and Hybrid tree supports use first layer expansion instead of raft expansion.")
        r.field("raft_first_layer_density", haveSupport, supportReason)
        r.field("raft_first_layer_expansion", haveSupport && ((!supportIsNormalTree || style == "tree_hybrid") || haveRaft),
                !haveSupport ? supportReason : "Add a raft or choose a tree support style other than Slim or Strong to edit first layer expansion.")

        // ironing / Z contouring
        let hasIroning = c.s("ironing_type") != "no ironing"
        r.line(["ironing_pattern", "ironing_flow", "ironing_spacing", "ironing_angle", "ironing_inset", "ironing_angle_fixed"], hasIroning, "Enable ironing to use this setting.")
        r.field(["ironing_angle", "ironing_angle_fixed"], hasIroning && c.s("ironing_pattern") == "rectilinear", "Enable ironing with the Rectilinear pattern to edit ironing angles.")
        r.line("ironing_speed", hasIroning || hasSupportIroning, "Enable ironing or support ironing to edit ironing speed.")
        let zaa = c.b("zaa_enabled")
        r.line(["zaa_minimize_perimeter_height", "zaa_min_z", "zaa_dont_alternate_fill_direction", "ironing_expansion"], zaa, "Enable Z contouring to use this setting.")

        // sequence / multimaterial / prime tower
        r.field("print_order", c.s("print_sequence") != "by object", "Print order cannot be edited when the print sequence is By object.")
        r.field("single_extruder_multi_material", !c.isBBL, "This setting is unavailable for Bambu Lab printers.")
        let semm = c.pb("single_extruder_multi_material")
        let tower2 = !c.isBBL && c.ps("wipe_tower_type") == "type2"
        r.field("ooze_prevention", !semm, "This setting is unavailable in single extruder multimaterial mode.")
        let ooze = c.b("ooze_prevention")
        let oozeReason = "Enable ooze prevention to use this setting."
        r.line("standby_temperature_delta", ooze, oozeReason)
        r.line("preheat_time", ooze, oozeReason)
        r.line("preheat_steps", ooze && c.i("preheat_steps") > 0, "Enable ooze prevention and use a positive number of preheat steps to show this setting.")
        let tower = c.b("enable_prime_tower")
        let beltPurge = isBelt && c.pb("enable_belt_purge_tower")
        r.line("belt_purge_tower_width", beltPurge, "Enable the belt purge tower in the belt printer settings to use this setting.")
        let towerReason = "Enable the prime tower on a non-belt printer to use this setting."
        r.line(["prime_tower_width", "prime_tower_brim_width", "prime_tower_skip_points", "wipe_tower_wall_type", "prime_tower_infill_gap",
                "prime_tower_enable_framework", "enable_tower_interface_features"], tower && !isBelt, towerReason)
        r.line("enable_tower_interface_cooldown_during_tower", tower && !isBelt && c.b("enable_tower_interface_features"),
               "Enable the prime tower and tower interface features on a non-belt printer to use this setting.")
        let purgeInTower = c.pb("purge_in_prime_tower")
        let wallType = c.s("wipe_tower_wall_type")
        r.line(["wipe_tower_rotation_angle", "wipe_tower_cone_angle", "wipe_tower_extra_spacing", "wipe_tower_max_purge_speed",
                "wipe_tower_bridging", "wipe_tower_extra_flow"], tower && tower2 && !isBelt,
               "Enable the prime tower and select wipe tower Type 2 on a non-Bambu, non-belt printer.")
        r.line("wipe_tower_no_sparse_layers", tower && !isBelt, towerReason)
        r.line("wipe_tower_sparse_layers_combination", tower && !isBelt && !c.b("wipe_tower_no_sparse_layers"),
               "Enable the prime tower on a non-belt printer and turn off skipping sparse tower layers to use this setting.")
        let ribWall = wallType == "rib" && tower && !isBelt
        let ribReason = "Enable the prime tower with Rib walls on a non-belt printer to use this setting."
        r.line("wipe_tower_cone_angle", tower && tower2 && !isBelt && wallType == "cone",
               "Enable a Type 2 prime tower with Cone walls on a non-Bambu, non-belt printer to use this setting.")
        r.line(["wipe_tower_extra_rib_length", "wipe_tower_rib_width", "wipe_tower_fillet_wall"], ribWall, ribReason)
        r.field("prime_tower_width", tower && !ribWall && !isBelt, "Enable the prime tower on a non-belt printer and choose a wall type other than Rib to edit tower width.")
        r.line("single_extruder_multi_material_priming", !semm && tower && tower2 && !isBelt,
               "Enable a Type 2 prime tower on a non-Bambu, non-belt printer and disable single extruder multimaterial mode to use this setting.")
        let cyclic = c.s("toolchange_ordering") == "cyclic"
        r.line(["toolchange_cyclic_order", "toolchange_cyclic_first_layer"], cyclic, "Select Cyclic tool change ordering to use this setting.")
        r.line("prime_volume", tower && (!purgeInTower || !semm),
               "Enable the prime tower and either disable purging in the prime tower or disable single extruder multimaterial mode.")
        r.field("prime_volume", tower2, "The Type 1 prime tower takes the prime volume from each filament, on its Multimaterial page.")
        r.field(["flush_into_infill", "flush_into_support", "flush_into_objects"], tower, "Enable the prime tower to use this setting.")

        r.line("max_travel_detour_distance", c.b("reduce_crossing_wall"), "Enable avoiding crossing walls to edit the maximum travel detour distance.")
        r.line(["first_layer_flow_ratio", "outer_wall_flow_ratio", "inner_wall_flow_ratio", "overhang_flow_ratio", "sparse_infill_flow_ratio",
                "internal_solid_infill_flow_ratio", "gap_fill_flow_ratio", "support_flow_ratio", "support_interface_flow_ratio"],
               c.b("set_other_flow_ratios"), "Enable setting other flow ratios to use this setting.")
        let overhangSpeed = c.b("enable_overhang_speed")
        let overhangReason = "Enable slowing down for overhangs to use this setting."
        r.line(["overhang_0_4_speed", "overhang_1_4_speed", "overhang_2_4_speed", "overhang_3_4_speed", "overhang_4_4_speed",
                "slowdown_for_curled_perimeters", "allow_overhang_speedup"], overhangSpeed, overhangReason)
        r.line("flush_into_objects", !c.isGlobalConfig, "This setting is available in object settings rather than global print settings.")
        r.line("support_interface_not_for_body", c.i("support_interface_filament") != 0 && c.i("support_filament") == 0,
               "Select a specific support interface filament and use the default support filament to show this setting.")

        // fuzzy skin
        let fuzzy = c.s("fuzzy_skin") != "disabled_fuzzy"
        r.line(["fuzzy_skin_mode", "fuzzy_skin_noise_type", "fuzzy_skin_point_distance", "fuzzy_skin_thickness", "fuzzy_skin_first_layer"],
               fuzzy, "Enable fuzzy skin to use this setting.")
        let noise = c.s("fuzzy_skin_noise_type")
        let ripple = noise == "ripple"
        let rippleReason = "Enable fuzzy skin with Ripple noise to use this setting."
        r.line("fuzzy_skin_scale", noise != "classic" && fuzzy && !ripple, "Enable fuzzy skin and select a noise type other than Classic or Ripple to edit noise scale.")
        r.line("fuzzy_skin_octaves", noise != "classic" && noise != "voronoi" && fuzzy && !ripple,
               "Enable fuzzy skin and select a noise type other than Classic, Voronoi or Ripple to edit noise octaves.")
        r.line("fuzzy_skin_persistence", (noise == "perlin" || noise == "billow") && fuzzy && !ripple, "Enable fuzzy skin with Perlin or Billow noise to edit persistence.")
        r.line(["fuzzy_skin_ripples_per_layer", "fuzzy_skin_ripple_offset", "fuzzy_skin_layers_between_ripple_offset"], ripple && fuzzy, rippleReason)

        let arachne = c.s("wall_generator") == "arachne"
        r.line(["wall_transition_length", "wall_transition_filter_deviation", "wall_transition_angle", "min_feature_size", "min_length_factor",
                "min_bead_width", "wall_distribution_count", "initial_layer_min_bead_width", "wall_maximum_resolution", "wall_maximum_deviation"],
               arachne, "Select the Arachne wall generator to use this setting.")
        r.field("detect_thin_wall", !arachne, "Thin wall detection is unavailable with the Arachne wall generator.")
        r.field("wipe_speed", !c.b("role_based_wipe_speed"), "Disable role-based wipe speed to edit wipe speed manually.")
        r.line("wipe_inward_distance", c.b("wipe_inward"), "Enable inward wiping to edit inward wipe distance.")
        r.line(["accel_to_decel_enable", "accel_to_decel_factor"], klipper, "This setting requires the Klipper G-code flavor.")
        if klipper { r.field("accel_to_decel_factor", c.b("accel_to_decel_enable"), "Enable acceleration to deceleration to edit its factor.") }
        r.line("exclude_object_tolerance", klipper && c.b("exclude_object"), "Enable excluding objects with the Klipper G-code flavor to edit the outline tolerance.")
        return r.results
    }

    // MARK: Filament (TabFilament::toggle_options + update_filament_overrides_page)
    static func filament(_ c: RuleContext) -> [String: RuleResult] {
        var r = RuleSet()
        let bbl = c.isBBL

        // Cooling page
        let overhangFan = c.b("enable_overhang_bridge_fan")
        r.field(["overhang_fan_speed", "overhang_fan_threshold", "internal_bridge_fan_speed"], overhangFan,
                "Enable cooling for overhangs and bridges to edit this setting.")
        r.field("dont_slow_down_outer_wall", c.b("slow_down_for_layer_cooling"), "Enable slowing down for layer cooling to use this setting.")
        r.line("initial_layer_fan_speed", c.i("close_fan_the_first_x_layers") <= 0,
               "Set the number of initial layers without cooling to zero to override the first layer fan speed.")
        r.line("additional_cooling_fan_speed", c.pb("auxiliary_fan"), "Enable the auxiliary fan in the printer profile to use this setting.")
        let airFilter = c.pb("support_air_filtration")
        r.line(["activate_air_filtration", "during_print_exhaust_fan_speed", "complete_print_exhaust_fan_speed"], airFilter,
               "The selected printer does not support air filtration.")
        if airFilter {
            let active = c.b("activate_air_filtration")
            let reason = "Activate air filtration to edit this setting."
            r.field("activate_air_filtration_during_print", active, reason)
            r.field("during_print_exhaust_fan_speed", active && c.b("activate_air_filtration_during_print"),
                    "Activate air filtration and enable it during printing to edit the exhaust fan speed.")
            r.field("activate_air_filtration_on_completion", active, reason)
            r.field("complete_print_exhaust_fan_speed", active && c.b("activate_air_filtration_on_completion"),
                    "Activate air filtration and enable it on completion to edit the exhaust fan speed.")
        }

        // Filament page
        let pa = c.b("enable_pressure_advance")
        let paReason = "Enable pressure advance to use this setting."
        r.field("pressure_advance", pa, paReason)
        let bedKeys = ["supertack_plate_temp_initial_layer", "cool_plate_temp_initial_layer", "textured_cool_plate_temp_initial_layer",
                       "eng_plate_temp_initial_layer", "textured_plate_temp_initial_layer", "hot_plate_temp_initial_layer"]
        // The desktop also keeps the temperature of the *current* bed type (project_config curr_bed_type) visible.
        // There is no project config on iPad yet, so all six bed types are shown for printers with multi-bed support
        // and none is hidden otherwise (UNVERIFIED simplification).
        r.line(bedKeys, true, "Select this bed type or enable support for multiple bed types in the printer profile to show its temperature settings.")
        r.field(["adaptive_pressure_advance", "adaptive_pressure_advance_overhangs"], pa, paReason)
        let adaptivePA = c.b("adaptive_pressure_advance")
        let adaptiveReason = "Enable pressure advance and adaptive pressure advance to use this setting."
        r.line(["adaptive_pressure_advance_overhangs", "adaptive_pressure_advance_model", "adaptive_pressure_advance_bridges"],
               adaptivePA && pa, adaptiveReason)
        let pellet = c.pb("pellet_modded_printer")
        r.line("pellet_flow_coefficient", pellet, "Enable the pellet printer option in the printer profile to use this setting.")
        r.line("filament_diameter", !pellet, "Filament diameter is unavailable for pellet printers.")
        r.line("activate_chamber_temp_control", c.pb("support_chamber_temp_control"), "The selected printer does not support chamber temperature control.")
        r.field("filament_adaptive_volumetric_speed", c.s("volumetric_speed_coefficients") != "0 0 0 0 0 0",
                "Set nonzero volumetric speed coefficients before enabling adaptive volumetric speed.")

        // Multimaterial page
        let bambuReason = "This setting is unavailable for Bambu Lab printers."
        r.field("filament_minimal_purge_on_wipe_tower", !bbl, bambuReason)
        let type1 = bbl || c.ps("wipe_tower_type") == "type1"
        let multiNozzle = (c.printer["extruder_max_nozzle_count"] ?? []).contains { (Int($0) ?? 0) > 1 }
        r.line("filament_prime_volume", type1, "Select wipe tower Type 1 in the printer settings to use this setting.")
        r.line("filament_prime_volume_nc", type1 && multiNozzle,
               "Select wipe tower Type 1 on a printer whose extruder holds more than one nozzle to use this setting.")
        r.field(["filament_loading_speed_start", "filament_loading_speed", "filament_unloading_speed_start", "filament_unloading_speed",
                 "filament_toolchange_delay", "filament_cooling_moves", "filament_cooling_initial_speed", "filament_cooling_final_speed"],
                !bbl, bambuReason)
        let ramming = c.b("filament_multitool_ramming")
        r.field(["filament_multitool_ramming_volume", "filament_multitool_ramming_flow"], ramming, "Enable multitool ramming to edit this setting.")
        let bblMulti = bbl && (c.printer["nozzle_diameter"]?.count ?? 1) > 1
        r.line("long_retractions_when_ec", bblMulti, "This setting requires a Bambu Lab printer with multiple extruders.")
        r.line("retraction_distances_when_ec", bblMulti && c.b("long_retractions_when_ec"),
               "Use a Bambu Lab printer with multiple extruders and enable long retraction when the extruder changes.")

        // Setting Overrides page. The checkbox of each override is "value != nil".
        let haveRetract = c.isNil("filament_retraction_length") || c.f("filament_retraction_length") > 0
        let retractReason = "Set the filament retraction length above zero, or use the printer's value, to edit this setting."
        for k in ["filament_retraction_length", "filament_z_hop", "filament_z_hop_types", "filament_retract_lift_above", "filament_retract_lift_below",
                  "filament_retract_lift_enforce", "filament_retraction_speed", "filament_deretraction_speed", "filament_retract_restart_extra",
                  "filament_retract_length_toolchange", "filament_retract_restart_extra_toolchange", "filament_retraction_minimum_travel",
                  "filament_retract_when_changing_layer", "filament_wipe", "filament_wipe_distance", "filament_retract_before_wipe",
                  "filament_retract_after_wipe", "filament_long_retractions_when_cut", "filament_retraction_distances_when_cut"] {
            let dep = haveRetract || k == "filament_retraction_length" || k == "filament_retract_length_toolchange"
                || k == "filament_retract_restart_extra_toolchange"
            r.field(k, dep, retractReason)
        }
        let machineLevel = c.pf("enable_long_retraction_when_cut")
        let machineAllows = Int(machineLevel.rounded()) == 2            // LongRectrationLevel::EnableFilament
        r.line("filament_long_retractions_when_cut", machineAllows, "The printer profile must allow filament overrides for long retraction when cutting.")
        r.line("filament_retraction_distances_when_cut", machineAllows && c.b("filament_long_retractions_when_cut"),
               "The printer profile must allow filament overrides for long retraction when cutting.")
        return r.results
    }

    // MARK: Printer (TabPrinter::toggle_options, FFF part)
    static func printer(_ c: RuleContext) -> [String: RuleResult] {
        var r = RuleSet()
        let bbl = c.isBBL
        r.line(["scan_first_layer", "bbl_calib_mark_logo", "bbl_use_printhost"], bbl, "This setting requires a Bambu Lab printer.")
        r.line(["use_firmware_retraction", "use_relative_e_distances", "support_multi_bed_types", "pellet_modded_printer", "bed_mesh_max",
                "bed_mesh_min", "bed_mesh_probe_distance"], !bbl, "This setting is unavailable for Bambu Lab printers.")
        let flavor = c.s("gcode_flavor")
        let marlinLegacy = flavor == "marlin", marlinFw = flavor == "marlin2", klipper = flavor == "klipper", reprapFw = flavor == "reprapfirmware"
        r.line("enable_power_loss_recovery", bbl || marlinFw, "Power loss recovery requires a Bambu Lab printer or the Marlin firmware G-code flavor.")
        let belt = c.b("belt_printer")
        let tilt = "Build plate tilt is derived from the belt tilt on belt printers."
        r.field(["build_plate_tilt_x", "build_plate_tilt_y"], !belt, tilt)
        let expert = c.mode >= 2
        let beltReason = "Enable belt printer mode to use this setting."
        r.line(["belt_printer_infinite_y", "belt_slice_rotation_angle", "belt_slice_rotation", "gcode_remap_x", "gcode_remap_y", "gcode_remap_z",
                "belt_support_floor_offset"], belt, beltReason)
        r.field("belt_slice_rotation_angle", belt && c.s("belt_slice_rotation") != "none", "Enable belt printer mode and select a belt rotation axis to edit its angle.")
        r.line("belt_frame_tilt_decouple", belt && expert, "Enable belt printer mode and select Expert or Developer settings visibility to use this setting.")
        r.line("belt_frame_tilt_angle", belt && expert && c.b("belt_frame_tilt_decouple"),
               "Enable belt printer mode, select Expert or Developer settings visibility, and decouple the machine frame tilt to edit its angle.")
        r.line("parallel_printheads_count", c.b("support_parallel_printheads"), "Enable support for parallel printheads to edit their count.")
        let extruders = c.cfg["nozzle_diameter"]?.count ?? 1
        r.line("bed_exclude_volume_mode", extruders > 1, "Collision volume mode selection requires multiple extruders.")
        r.line("bed_exclude_volumes", extruders <= 1 || c.s("bed_exclude_volume_mode") != "per_extruder",
               "Select a shared collision volume mode or use a single-extruder printer to edit this setting.")
        r.line("fan_direction", c.b("auxiliary_fan"), "Enable the auxiliary fan to edit its direction.")
        r.line("support_air_filtration", !c.b("support_cooling_filter"),
               "Air filtration and the cooling filter are alternative accessories; disable cooling filter support to use air filtration.")
        r.line("cooling_filter_enabled", c.b("support_cooling_filter"), "Enable cooling filter support in the printer profile to use this setting.")

        // Machine G-code page
        r.line("enable_belt_purge_tower", belt, "Enable belt printer mode to use the belt purge tower.")
        let tower2 = !bbl && c.s("wipe_tower_type") == "type2"
        r.line("wipe_tower_type", !bbl && !belt, "Wipe tower type selection is unavailable for Bambu Lab printers and belt printers.")
        r.field(["enable_filament_ramming", "cooling_tube_retraction", "cooling_tube_length", "parking_pos_retraction", "extra_loading_move",
                 "high_current_on_filament_swap"], tower2, "Select wipe tower Type 2 on a non-Bambu printer to use this setting.")
        let semm = c.b("single_extruder_multi_material")
        r.field("purge_in_prime_tower", semm && tower2, "Select wipe tower Type 2 and single extruder multimaterial mode to use this setting.")
        let imex = c.b("is_imex")
        r.field(["imex_gantry_count", "imex_tools_per_gantry", "imex_nozzle_clearance_x", "imex_nozzle_clearance_y", "imex_carriage_margin",
                 "imex_tool_layout", "imex_viz_theme", "imex_firmware_managed_zones"], imex, "Enable IDEX/IQEX printer mode to use this setting.")
        let toolChangeReason = "Use a printer with multiple extruders and wipe tower Type 2 (not single extruder multimaterial) to use this setting."
        r.field(["tool_change_on_wipe_tower", "wait_for_temp_on_wipe_tower"], !semm && tower2 && extruders > 1, toolChangeReason)

        // Extruder page
        let firmwareRetraction = c.b("use_firmware_retraction")
        let haveRetract = c.f("retraction_length") > 0
        let retractReason = "Set retraction length above zero or enable firmware retraction to use this setting."
        let geometry = "The extruder printable area and height are fixed by the printer profile."
        r.field("extruder_printable_area", false, geometry)
        r.line("extruder_printable_area", extruders == 2, "This setting is shown for printers with exactly two extruders.")
        r.line("extruder_bed_exclude_volumes", extruders > 1 && c.s("bed_exclude_volume_mode") == "per_extruder",
               "Select per-extruder collision volumes on a printer with multiple extruders to edit this setting.")
        r.field("extruder_printable_height", false, geometry)
        r.line("extruder_printable_height", extruders == 2, "This setting is shown for printers with exactly two extruders.")
        // The desktop calls toggle_option("retract_length", ...) with a key that does not exist (the real key is
        // "retraction_length"), so that call has no effect there and is intentionally not ported.
        r.field("retraction_minimum_travel", haveRetract || firmwareRetraction, retractReason)
        let retraction = haveRetract || firmwareRetraction
        r.field(["z_hop", "retract_when_changing_layer"], retraction, retractReason)
        r.field(["retract_lift_above", "retract_lift_below", "retract_lift_enforce"], retraction && c.f("z_hop") > 0,
                "Enable retraction and set Z hop above zero to use this setting.")
        r.field(["retraction_speed", "deretraction_speed", "retract_before_wipe", "retract_after_wipe",
                 "retract_restart_extra", "wipe_distance"], retraction && !firmwareRetraction,
                "Set retraction length above zero and disable firmware retraction to edit this setting.")
        let wipe = retraction && c.b("wipe")
        let before = c.f("retract_before_wipe"), after = c.f("retract_after_wipe")
        r.field("retract_before_wipe", wipe && abs(after - 100) > 1e-6,
                "Enable retraction and wiping, and set retract after wipe below 100% to edit retract before wipe.")
        r.field("retract_after_wipe", wipe && abs(before - 100) > 1e-6,
                "Enable retraction and wiping, and set retract before wipe below 100% to edit retract after wipe.")
        r.field("wipe_distance", wipe, "Enable retraction and wiping to edit wipe distance.")
        let multi = extruders > 1
        r.field("retract_length_toolchange", multi, "This setting requires multiple extruders.")
        r.field("retract_restart_extra_toolchange", multi && c.f("retract_length_toolchange") > 0,
                "Use multiple extruders and set tool change retraction length above zero to edit this setting.")
        r.field("long_retractions_when_cut", !firmwareRetraction && c.i("enable_long_retraction_when_cut") != 0,
                "Disable firmware retraction and allow long retraction when cutting to use this setting.")
        r.line("retraction_distances_when_cut", c.b("long_retractions_when_cut"), "Enable long retraction when cutting to edit the retraction distance.")
        r.field("travel_slope", c.s("z_hop_types") != "Normal Lift", "Select a Z hop type other than Normal to edit travel slope.")

        // Motion ability page
        r.field("machine_max_acceleration_travel", !marlinLegacy && !klipper, "Travel acceleration limits are unavailable for the Marlin legacy and Klipper G-code flavors.")
        r.field("machine_max_junction_deviation", marlinFw, "This setting requires the Marlin firmware G-code flavor.")
        var enableJerk = !marlinFw
        if marlinFw, let jd = c.cfg["machine_max_junction_deviation"] { enableJerk = jd.allSatisfy { RuleContext.num($0) == 0 } }
        else if marlinFw { enableJerk = true }
        r.field(["machine_max_jerk_x", "machine_max_jerk_y", "machine_max_jerk_z", "machine_max_jerk_e"], enableJerk,
                "Jerk limits are unavailable while Marlin uses nonzero junction deviation.")
        r.field("emit_machine_limits_to_gcode", marlinLegacy || marlinFw || reprapFw,
                "Emitting machine limits requires the Marlin legacy, Marlin or RepRapFirmware G-code flavor.")
        let resonance = c.b("resonance_avoidance")
        r.field(["min_resonance_avoidance_speed", "max_resonance_avoidance_speed"], resonance, "Enable resonance avoidance to edit its speed range.")
        let shaping = marlinFw || reprapFw
        r.line(["input_shaping_emit", "input_shaping_type", "input_shaping_freq_x", "input_shaping_freq_y", "input_shaping_damp_x", "input_shaping_damp_y"],
               shaping, "This input shaping setting requires the Marlin or RepRapFirmware G-code flavor.")
        if shaping {
            let emit = c.b("emit_machine_limits_to_gcode")
            r.field("input_shaping_emit", emit, "Enable emitting machine limits to G-code to emit input shaping settings.")
            let on = emit && c.b("input_shaping_emit")
            let reason = "Enable emitting machine limits and input shaping to G-code to edit this setting."
            r.field(["input_shaping_type", "input_shaping_freq_x", "input_shaping_damp_x"], on, reason)
            r.field(["input_shaping_freq_y", "input_shaping_damp_y"], on && !reprapFw,
                    "Enable emitting machine limits and input shaping to G-code with the Marlin firmware G-code flavor to edit separate Y-axis values.")
        }
        return r.results
    }
}
