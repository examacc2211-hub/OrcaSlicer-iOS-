import Foundation

// What the Process page rules decide for the current settings.
struct ProcessOptionRules {
    var disabled: Set<String> = []                 // greyed out (toggle_field)
    var hidden: Set<String> = []                   // not shown (toggle_line)
    var enumValues: [String: [String]] = [:]       // restricted choices
    var labels: [String: String] = [:]             // replaced labels
    var adjustments: [String: String] = [:]        // values the rules set themselves (set_key_value)
}

// Port of ConfigManipulation::toggle_print_fff_options (ConfigManipulation.cpp) and the choice
// restrictions in TabPrint::toggle_options (Tab.cpp), for the Process options.
// The explanatory "reason" texts are not ported. Per-extruder values are handled by the extruder switch.
enum OptionDependencies {
    static func rules(settings: ProcessSettings, store: PresetStore) -> ProcessOptionRules {
        let proc = store.process
        let printer = store.printer
        return evaluate(
            cfg: { key in settings.values[key] ?? proc.flatMap { store.value($0, key)?.scalar } },
            printer: { key in printer.flatMap { store.value($0, key)?.scalar } },
            isBBL: printer?.vendor == "BBL",
            printerType: printer.map { store.printerTypeID($0) } ?? "")
    }

    private static let multilinePatterns: Set<String> = [
        "gyroid", "grid", "rectilinear", "tpmsd", "tpmsfk", "crosshatch", "honeycomb", "lateral-lattice",
        "lateral-honeycomb", "concentric", "cubic", "tri-hexagon", "alignedrectilinear", "lightning",
        "3dhoneycomb", "adaptivecubic", "supportcubic", "triangles", "quartercubic", "archimedeanchords",
        "hilbertcurve", "octagramspiral"]
    private static let adaptivePatterns: Set<String> = ["gyroid", "tpmsd", "tpmsfk"]
    private static let strategyPatterns: Set<String> = [
        "grid", "triangles", "tri-hexagon", "cubic", "quartercubic", "adaptivecubic", "supportcubic"]
    private static let separablePatterns: Set<String> = [
        "monotonic", "monotonicline", "rectilinear", "alignedrectilinear", "zigzag", "crosszag", "lockedzag",
        "line", "grid", "triangles", "tri-hexagon", "cubic", "quartercubic", "honeycomb", "3dhoneycomb",
        "lateral-honeycomb", "lateral-lattice", "crosshatch", "tpmsd", "tpmsfk", "gyroid", "hilbertcurve",
        "archimedeanchords", "octagramspiral"]
    private static let globalFillPatterns: Set<String> = [
        "monotonicline", "rectilinear", "alignedrectilinear", "contourconcentric", "archimedeanchords",
        "octagramspiral"]
    private static let centeredFillPatterns: Set<String> = [
        "concentric", "contourconcentric", "spiralinset", "archimedeanchords", "octagramspiral"]
    private static let alwaysSmoothable: Set<String> = [
        "hilbertcurve", "octagramspiral", "lightning", "honeycomb", "3dhoneycomb", "concentric", "crosshatch"]
    private static let crossingSensitive: Set<String> = ["grid", "triangles", "tri-hexagon", "cubic", "quartercubic"]
    private static let jerkKeys = ["outer_wall_jerk", "inner_wall_jerk", "initial_layer_jerk",
                                   "initial_layer_travel_jerk", "top_surface_jerk", "travel_jerk", "infill_jerk"]

    static func evaluate(cfg: @escaping (String) -> String?,
                         printer: @escaping (String) -> String?,
                         isBBL: Bool,
                         printerType: String = "",
                         isGlobal: Bool = true) -> ProcessOptionRules {
        var fieldOn: [String: Bool] = [:]
        var lineOn: [String: Bool] = [:]
        var rules = ProcessOptionRules()

        func field(_ k: String, _ on: Bool) { fieldOn[k] = on }
        func fields(_ ks: [String], _ on: Bool) { for k in ks { fieldOn[k] = on } }
        func line(_ k: String, _ on: Bool) { lineOn[k] = on }
        func lines(_ ks: [String], _ on: Bool) { for k in ks { lineOn[k] = on } }
        func s(_ k: String) -> String { cfg(k) ?? "" }
        func has(_ k: String) -> Bool { cfg(k) != nil }
        func num(_ k: String) -> Double {
            Double(s(k).replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
        }
        func int(_ k: String) -> Int { Int(num(k)) }
        func flag(_ k: String) -> Bool { let v = s(k); return v == "true" || v == "1" }
        func pflag(_ k: String) -> Bool { let v = printer(k) ?? ""; return v == "true" || v == "1" }

        // printer facts
        let flavor = printer("gcode_flavor") ?? ""
        let isKlipper = flavor == "klipper"
        let isMarlin2 = flavor == "marlin2"
        let isBelt = pflag("belt_printer")
        var isBeltTilted = false
        if isBelt {
            let axis = printer("belt_slice_rotation") ?? "none"
            let angle = abs(Double(printer("belt_slice_rotation_angle") ?? "0") ?? 0)
            isBeltTilted = (axis == "x" || axis == "y") && angle >= 1.0 && angle <= 85.0
        }

        // extrusion rate smoothing
        let haveSlope = num("max_volumetric_extrusion_rate_slope") > 0
        field("enable_arc_fitting", !haveSlope && !isBelt)
        line("max_volumetric_extrusion_rate_slope_segment_length", haveSlope)
        line("extrusion_rate_smoothing_external_perimeter_only", haveSlope)
        if haveSlope { rules.adjustments["enable_arc_fitting"] = "disabled" }
        if has("max_volumetric_extrusion_rate_slope_segment_length") && num("max_volumetric_extrusion_rate_slope_segment_length") < 0.5 {
            rules.adjustments["max_volumetric_extrusion_rate_slope_segment_length"] = "1"
        }

        // walls
        let havePerimeters = int("wall_loops") > 0
        fields(["extra_perimeters_on_overhangs", "ensure_vertical_shell_thickness", "detect_thin_wall",
                "detect_overhang_wall", "seam_position", "staggered_inner_seams", "wall_sequence",
                "outer_wall_line_width"], havePerimeters)
        fields(["inner_wall_speed", "outer_wall_speed", "small_perimeter_speed", "small_perimeter_threshold",
                "inner_wall_volumetric_flow", "outer_wall_volumetric_flow"], havePerimeters)

        // sparse infill
        let infillDensity = num("sparse_infill_density")
        let haveInfill = infillDensity > 0
        lines(["sparse_infill_pattern", "infill_combination", "fill_multiline", "infill_direction",
               "infill_complete_top", "minimum_sparse_infill_area", "sparse_infill_filament_id",
               "infill_shift_step", "sparse_infill_rotate_template", "symmetric_infill_y_axis"], haveInfill)
        let pattern = s("sparse_infill_pattern")
        let haveInfillAnchor = haveInfill && pattern != "concentric" && pattern != "spiralinset"
        lines(["infill_anchor", "infill_anchor_max"], haveInfillAnchor)
        line("infill_combination_max_layer_height", flag("infill_combination") && haveInfill)
        let multiline = multilinePatterns.contains(pattern)
        let haveAdaptivePattern = haveInfill && infillDensity < 100 && adaptivePatterns.contains(pattern)
        line("adaptive_infill_mode", haveAdaptivePattern)
        let haveAdaptive = haveAdaptivePattern && s("adaptive_infill_mode") != "disabled"
        line("adaptive_infill_interior_density", haveAdaptive)
        line("adaptive_infill_gradient", haveAdaptive)
        line("gyroid_optimized", haveInfill && pattern == "gyroid" && !haveAdaptive)
        line("sparse_infill_strategy", haveInfill && strategyPatterns.contains(pattern))
        if haveInfill {
            field("fill_multiline", multiline)
            if !multiline && has("fill_multiline") { rules.adjustments["fill_multiline"] = "1" }
            let anchorsAllowed = pattern != "line"
            field("infill_anchor_max", anchorsAllowed)
            field("infill_anchor", anchorsAllowed && num("infill_anchor_max") > 0)
        }
        let isCrossZag = pattern == "crosszag"
        let isLockedZag = pattern == "lockedzag"
        line("infill_shift_step", isCrossZag || isLockedZag)
        lines(["skeleton_infill_density", "skin_infill_density", "infill_lock_depth", "skin_infill_depth",
               "skin_infill_line_width", "skeleton_infill_line_width"], isLockedZag)
        line("symmetric_infill_y_axis", pattern == "zigzag" || isCrossZag || isLockedZag)
        line("infill_complete_top", haveInfill && pattern == "3dhoneycomb")

        // spiral vase
        let hasSpiral = flag("spiral_mode")
        let hasRangeSpiral = flag("range_spiral_mode")
        if has("range_spiral_mode_smooth") { line("range_spiral_mode_smooth", hasRangeSpiral) }
        if has("range_spiral_max_xy_smoothing") { line("range_spiral_max_xy_smoothing", hasRangeSpiral && flag("range_spiral_mode_smooth")) }
        if has("range_spiral_starting_flow_ratio") { line("range_spiral_starting_flow_ratio", hasRangeSpiral) }
        if has("range_spiral_finishing_flow_ratio") { line("range_spiral_finishing_flow_ratio", hasRangeSpiral) }
        line("spiral_mode_smooth", hasSpiral)
        line("spiral_mode_max_xy_smoothing", hasSpiral && flag("spiral_mode_smooth"))
        line("spiral_starting_flow_ratio", hasSpiral)
        line("spiral_finishing_flow_ratio", hasSpiral)

        // shells and surfaces
        let hasTopShellLayers = int("top_shell_layers") > 0 || (hasSpiral && int("bottom_shell_layers") > 1)
        let hasTopShell = hasTopShellLayers && num("top_surface_density") > 0
        let hasBottomShell = int("bottom_shell_layers") > 0
        let hasSolidInfill = hasTopShellLayers || hasBottomShell
        let smoothable: Bool = {
            if alwaysSmoothable.contains(pattern) { return true }
            if crossingSensitive.contains(pattern) {
                let strategy = s("sparse_infill_strategy")
                return strategy == "default" || strategy == "" ? int("fill_multiline") > 1 : strategy == "non_crossing"
            }
            return false
        }()
        line("sparse_infill_smooth_factor", haveInfill && smoothable)
        field("top_surface_pattern", hasTopShell)
        field("bottom_surface_pattern", hasBottomShell)
        field("top_surface_density", hasTopShellLayers)
        field("bottom_surface_density", hasBottomShell)
        field("top_layer_direction", hasTopShell)
        field("bottom_layer_direction", hasBottomShell)
        line("top_surface_expansion", hasTopShell)
        line("top_surface_expansion_margin", hasTopShell)
        let hasTopExpansion = num("top_surface_expansion") > 0
        field("top_surface_expansion_margin", hasTopExpansion)
        line("top_surface_expansion_direction", hasTopShell)
        field("top_surface_expansion_direction", hasTopExpansion)
        line("bottom_surface_expansion", hasBottomShell)
        line("bottom_surface_expansion_margin", hasBottomShell)
        let hasBottomExpansion = num("bottom_surface_expansion") > 0
        field("bottom_surface_expansion_margin", hasBottomExpansion)
        line("bottom_surface_expansion_direction", hasBottomShell)
        field("bottom_surface_expansion_direction", hasBottomExpansion)
        let topPattern = s("top_surface_pattern")
        let bottomPattern = s("bottom_surface_pattern")
        func centered(_ p: String) -> Bool { p == "archimedeanchords" || p == "octagramspiral" }
        line("center_of_surface_pattern", (hasTopShell && centered(topPattern)) || (hasBottomShell && centered(bottomPattern)))
        line("separated_infills", separablePatterns.contains(pattern))
        line("top_surface_fill_order", hasTopShell && centeredFillPatterns.contains(topPattern))
        line("bottom_surface_fill_order", hasBottomShell && centeredFillPatterns.contains(bottomPattern))
        func canFillGlobally(_ p: String, _ orderKey: String) -> Bool {
            globalFillPatterns.contains(p) && (!centeredFillPatterns.contains(p) || s(orderKey) == "default")
        }
        line("top_surface_global_fill", hasTopShell && canFillGlobally(topPattern, "top_surface_fill_order"))
        line("bottom_surface_global_fill", hasBottomShell && canFillGlobally(bottomPattern, "bottom_surface_fill_order"))
        fields(["infill_direction", "sparse_infill_line_width", "gap_fill_target", "filter_out_gap_fill",
                "infill_wall_overlap", "bridge_angle", "internal_bridge_angle", "relative_bridge_angle",
                "solid_infill_direction", "solid_infill_rotate_template", "internal_solid_infill_pattern",
                "internal_solid_filament_id", "top_surface_filament_id", "bottom_surface_filament_id"],
               haveInfill || hasSolidInfill)
        fields(["sparse_infill_speed", "bridge_speed", "internal_bridge_speed", "sparse_infill_volumetric_flow",
                "bridge_volumetric_flow", "internal_bridge_volumetric_flow"], haveInfill || hasSolidInfill)
        field("top_shell_thickness", !hasSpiral && hasTopShellLayers)
        field("bottom_shell_thickness", hasBottomShell)
        field("gap_infill_speed", havePerimeters)
        field("gap_infill_volumetric_flow", havePerimeters)
        field("top_surface_line_width", hasTopShell)
        field("top_surface_speed", hasTopShell)
        field("top_surface_volumetric_flow", hasTopShell)

        // speeds: linear or volumetric
        let useVolumetric = flag("enable_volumetric_speeds")
        for f in ["initial_layer", "initial_layer_infill", "outer_wall", "inner_wall", "sparse_infill",
                  "internal_solid_infill", "top_surface", "gap_infill", "support", "support_interface", "bridge"] {
            line(f + "_speed", !useVolumetric)
            line(f + "_volumetric_flow", useVolumetric)
        }

        // acceleration and jerk
        fields(["outer_wall_acceleration", "inner_wall_acceleration", "initial_layer_acceleration",
                "initial_layer_travel_acceleration", "top_surface_acceleration", "travel_acceleration",
                "bridge_acceleration", "sparse_infill_acceleration", "internal_solid_infill_acceleration"],
               num("default_acceleration") > 0)
        line("default_junction_deviation", isMarlin2)
        var machineJunction = false
        if isMarlin2 { machineJunction = (Double(printer("machine_max_junction_deviation") ?? "0") ?? 0) > 0 }
        if machineJunction {
            field("default_junction_deviation", true)
            field("default_jerk", false)
            lines(jerkKeys, false)
        } else {
            field("default_junction_deviation", false)
            field("default_jerk", true)
            let haveDefaultJerk = has("default_jerk") && num("default_jerk") > 0
            for k in jerkKeys { line(k, true); field(k, haveDefaultJerk) }
        }

        // skirt and brim
        let haveSkirt = int("skirt_loops") > 0 && !isBelt
        field("skirt_height", haveSkirt && s("draft_shield") != "enabled")
        line("single_loop_draft_shield", haveSkirt)
        fields(["skirt_type", "min_skirt_length", "skirt_distance", "skirt_start_angle", "skirt_speed", "draft_shield"], haveSkirt)
        if isBelt { field("skirt_loops", false); field("skirt_height", false) }
        let brimType = s("brim_type")
        let haveBrim = brimType != "no_brim"
        field("brim_object_gap", haveBrim)
        field("brim_use_efc_outline", haveBrim && !isBeltTilted)
        field("combine_brims", haveBrim && !isBeltTilted)
        let haveBrimWidth = haveBrim && brimType != "auto_brim" && brimType != "painted"
        field("brim_width", haveBrimWidth || (haveBrim && isBeltTilted))
        field("brim_flow_ratio", haveBrim)
        field("brim_filament_id", haveBrim)
        for k in ["leading_brim_length", "extra_brim_width"] {
            line(k, isBeltTilted)
            field(k, isBeltTilted && haveBrim)
        }
        fields(["outer_wall_filament_id", "inner_wall_filament_id"], havePerimeters || haveBrim)
        let haveAutoBrimEar = brimType == "brim_ears" && !isBeltTilted
        let havePaintedBrimEar = brimType == "painted" && !isBeltTilted
        rules.labels["brim_width"] = haveAutoBrimEar ? "Brim ear radius" : "Brim width"
        let brimWidth = num("brim_width")
        field("brim_ears_max_angle", brimWidth > 0)
        field("brim_ears_detection_length", brimWidth > 0)
        field("brim_ears_outer_only", havePaintedBrimEar || brimWidth > 0)
        line("brim_ears_max_angle", haveAutoBrimEar)
        line("brim_ears_detection_length", haveAutoBrimEar)
        line("brim_ears_outer_only", haveAutoBrimEar || havePaintedBrimEar)
        line("elefant_foot_compensation_layers",
             num("elefant_foot_compensation") > 0 || num("elefant_foot_layers_density") / 100.0 < 1.0)

        // raft and support
        let haveRaft = int("raft_layers") > 0 && !isBelt
        if isBelt { field("raft_layers", false) }
        let haveSupportMaterial = flag("enable_support") || haveRaft
        let supportType = s("support_type")
        let isTree = supportType == "tree(auto)" || supportType == "tree(manual)"
        let isAuto = supportType == "normal(auto)" || supportType == "tree(auto)"
        let haveSupportInterface = int("support_interface_top_layers") > 0 || int("support_interface_bottom_layers") > 0
        let haveSupportSoluble = haveSupportMaterial && num("support_top_z_distance") == 0
        let supportStyle = s("support_style")
        fields(["support_style", "support_base_pattern", "support_base_pattern_spacing", "support_expansion",
                "support_angle", "support_interface_pattern", "support_interface_top_layers",
                "support_interface_bottom_layers", "bridge_no_support", "max_bridge_length",
                "support_top_z_distance", "support_bottom_z_distance", "support_type",
                "support_on_build_plate_only", "support_critical_regions_only", "support_interface_not_for_body",
                "support_object_xy_distance", "support_object_first_layer_gap", "independent_support_layer_height"],
               haveSupportMaterial)
        field("support_threshold_angle", haveSupportMaterial && isAuto)
        field("support_threshold_overlap", int("support_threshold_angle") == 0 && haveSupportMaterial && isAuto)
        let supportIsTree = flag("enable_support") && isTree
        let supportIsOrganic = supportIsTree && (supportStyle == "organic" || supportStyle == "default")
        let supportIsNormalTree = supportIsTree && !supportIsOrganic
        line("support_threshold_overlap", !supportIsTree)
        lines(["tree_support_branch_angle", "tree_support_branch_distance", "tree_support_branch_diameter",
               "tree_support_auto_brim", "tree_support_brim_width"], supportIsNormalTree)
        lines(["tree_support_branch_angle_organic", "tree_support_branch_distance_organic",
               "tree_support_branch_diameter_organic", "tree_support_angle_slow", "tree_support_tip_diameter",
               "tree_support_top_rate", "tree_support_branch_diameter_angle"], supportIsOrganic)
        line("independent_support_layer_height", haveSupportMaterial && !supportIsOrganic)
        field("tree_support_brim_width", supportIsTree && !flag("tree_support_auto_brim"))
        line("max_bridge_length", supportIsTree)
        line("bridge_no_support", !supportIsTree)
        line("support_critical_regions_only", isAuto && supportIsTree)
        fields(["support_interface_filament", "support_interface_loop_pattern", "support_bottom_interface_spacing"],
               haveSupportMaterial && haveSupportInterface)
        let canIroningSupport = haveRaft || (haveSupportMaterial && int("support_interface_top_layers") > 0)
        field("support_ironing", canIroningSupport)
        let hasSupportIroning = canIroningSupport && flag("support_ironing")
        lines(["support_ironing_pattern", "support_ironing_flow", "support_ironing_spacing"], hasSupportIroning)
        field("support_interface_spacing", haveSupportMaterial && haveSupportInterface && !hasSupportIroning)
        fields(["small_support_perimeter_speed", "small_support_perimeter_threshold"], flag("enable_support"))
        field("inner_wall_line_width", havePerimeters || haveSkirt || haveBrim)
        field("support_filament", haveSupportMaterial || haveSkirt)
        line("raft_contact_distance", haveRaft && !haveSupportSoluble)
        line("raft_expansion", haveRaft)
        field("raft_expansion", !(isTree && (supportStyle == "tree_slim" || supportStyle == "tree_strong" || supportStyle == "tree_hybrid")))
        field("raft_first_layer_density", haveSupportMaterial)
        field("raft_first_layer_expansion",
              haveSupportMaterial && ((!supportIsNormalTree || supportStyle == "tree_hybrid") || haveRaft))

        // ironing and anti-aliasing
        let hasIroning = s("ironing_type") != "no ironing"
        lines(["ironing_pattern", "ironing_flow", "ironing_spacing", "ironing_angle", "ironing_inset", "ironing_angle_fixed"], hasIroning)
        fields(["ironing_angle", "ironing_angle_fixed"], hasIroning && s("ironing_pattern") == "rectilinear")
        line("ironing_speed", hasIroning || hasSupportIroning)
        lines(["zaa_minimize_perimeter_height", "zaa_min_z", "zaa_dont_alternate_fill_direction", "ironing_expansion"],
              flag("zaa_enabled"))

        // sequence, multi-material, prime tower
        field("print_order", s("print_sequence") != "by object")
        field("single_extruder_multi_material", !isBBL)
        let semm = pflag("single_extruder_multi_material")
        let supportsWipeTower2 = !isBBL && (printer("wipe_tower_type") ?? "") == "type2"
        field("ooze_prevention", !semm)
        let haveOoze = flag("ooze_prevention")
        line("standby_temperature_delta", haveOoze)
        line("preheat_time", haveOoze)
        line("preheat_steps", haveOoze && int("preheat_steps") > 0)
        let havePrimeTower = flag("enable_prime_tower")
        let haveBeltPurgeTower = isBelt && printer("enable_belt_purge_tower") != nil && pflag("enable_belt_purge_tower")
        line("belt_purge_tower_width", haveBeltPurgeTower)
        lines(["prime_tower_width", "prime_tower_brim_width", "prime_tower_skip_points", "wipe_tower_wall_type",
               "prime_tower_infill_gap", "prime_tower_enable_framework", "enable_tower_interface_features"],
              havePrimeTower && !isBelt)
        line("enable_tower_interface_cooldown_during_tower",
             havePrimeTower && !isBelt && flag("enable_tower_interface_features"))
        let purgeInPrimeTower = pflag("purge_in_prime_tower")
        lines(["wipe_tower_rotation_angle", "wipe_tower_cone_angle", "wipe_tower_extra_spacing",
               "wipe_tower_max_purge_speed", "wipe_tower_bridging", "wipe_tower_extra_flow"],
              havePrimeTower && supportsWipeTower2 && !isBelt)
        line("wipe_tower_no_sparse_layers", havePrimeTower && !isBelt)
        line("wipe_tower_sparse_layers_combination", havePrimeTower && !isBelt && !flag("wipe_tower_no_sparse_layers"))
        let wallType = s("wipe_tower_wall_type")
        let haveRibWall = wallType == "rib" && havePrimeTower && !isBelt
        line("wipe_tower_cone_angle", havePrimeTower && supportsWipeTower2 && !isBelt && wallType == "cone")
        lines(["wipe_tower_extra_rib_length", "wipe_tower_rib_width", "wipe_tower_fillet_wall"], haveRibWall)
        field("prime_tower_width", havePrimeTower && !haveRibWall && !isBelt)
        line("single_extruder_multi_material_priming", !semm && havePrimeTower && supportsWipeTower2 && !isBelt)
        let cyclic = s("toolchange_ordering") == "cyclic"
        lines(["toolchange_cyclic_order", "toolchange_cyclic_first_layer"], cyclic)
        line("prime_volume", havePrimeTower && (!purgeInPrimeTower || !semm))
        field("prime_volume", supportsWipeTower2)
        fields(["flush_into_infill", "flush_into_support", "flush_into_objects"], havePrimeTower)

        // travel, flow, overhang speed
        line("max_travel_detour_distance", flag("reduce_crossing_wall"))
        lines(["first_layer_flow_ratio", "outer_wall_flow_ratio", "inner_wall_flow_ratio", "overhang_flow_ratio",
               "sparse_infill_flow_ratio", "internal_solid_infill_flow_ratio", "gap_fill_flow_ratio",
               "support_flow_ratio", "support_interface_flow_ratio"], flag("set_other_flow_ratios"))
        let hasOverhangSpeed = flag("enable_overhang_speed")
        lines(["overhang_0_4_speed", "overhang_1_4_speed", "overhang_2_4_speed", "overhang_3_4_speed",
               "overhang_4_4_speed", "slowdown_for_curled_perimeters", "allow_overhang_speedup"], hasOverhangSpeed)
        line("flush_into_objects", !isGlobal)
        line("support_interface_not_for_body", int("support_interface_filament") != 0 && int("support_filament") == 0)

        // fuzzy skin
        let hasFuzzy = s("fuzzy_skin") != "disabled_fuzzy"
        lines(["fuzzy_skin_mode", "fuzzy_skin_noise_type", "fuzzy_skin_point_distance", "fuzzy_skin_thickness",
               "fuzzy_skin_first_layer"], hasFuzzy)
        let noise = s("fuzzy_skin_noise_type")
        let isRipple = noise == "ripple"
        line("fuzzy_skin_scale", noise != "classic" && hasFuzzy && !isRipple)
        line("fuzzy_skin_octaves", noise != "classic" && noise != "voronoi" && hasFuzzy && !isRipple)
        line("fuzzy_skin_persistence", (noise == "perlin" || noise == "billow") && hasFuzzy && !isRipple)
        lines(["fuzzy_skin_ripples_per_layer", "fuzzy_skin_ripple_offset", "fuzzy_skin_layers_between_ripple_offset"],
              isRipple && hasFuzzy)

        // wall generator, wipe, klipper
        let haveArachne = s("wall_generator") == "arachne"
        lines(["wall_transition_length", "wall_transition_filter_deviation", "wall_transition_angle",
               "min_feature_size", "min_length_factor", "min_bead_width", "wall_distribution_count",
               "initial_layer_min_bead_width", "wall_maximum_resolution", "wall_maximum_deviation"], haveArachne)
        field("detect_thin_wall", !haveArachne)
        field("wipe_speed", !flag("role_based_wipe_speed"))
        line("wipe_inward_distance", flag("wipe_inward"))
        lines(["accel_to_decel_enable", "accel_to_decel_factor"], isKlipper)
        if isKlipper { field("accel_to_decel_factor", flag("accel_to_decel_enable")) }
        line("exclude_object_tolerance", isKlipper && flag("exclude_object"))
        lines(["make_overhang_printable_angle", "make_overhang_printable_hole_size"], flag("make_overhang_printable"))
        line("only_one_wall_first_layer", hasBottomShell)
        line("only_one_wall_bottom", hasBottomShell)
        line("only_one_wall_top", hasTopShellLayers)
        line("min_width_top_surface",
             (hasTopShellLayers && flag("only_one_wall_top")) || (hasBottomShell && flag("only_one_wall_bottom"))
                || (num("min_length_factor") > 0.5 && haveArachne))
        lines(["hole_to_polyhole_threshold", "hole_to_polyhole_twisted", "hole_to_polyhole_max_edges"], flag("hole_to_polyhole"))

        // overhang reversal
        let hasDetectOverhang = flag("detect_overhang_wall")
        let hasOverhangReverse = flag("overhang_reverse")
        let allowOverhangReverse = !hasSpiral
        line("unsupported_wall_last", hasDetectOverhang)
        line("overhang_reverse", allowOverhangReverse)
        line("overhang_reverse_internal_only", allowOverhangReverse && hasOverhangReverse)
        let reverseInternalOnly = flag("overhang_reverse_internal_only")
        if reverseInternalOnly && has("overhang_reverse_threshold") { rules.adjustments["overhang_reverse_threshold"] = "0%" }
        line("overhang_reverse_threshold",
             hasDetectOverhang && allowOverhangReverse && hasOverhangReverse && !reverseInternalOnly)
        line("timelapse_type", isBBL)
        line("small_area_infill_flow_compensation_model", flag("small_area_infill_flow_compensation"))

        // seam slope (scarf)
        field("seam_slope_type", !hasSpiral && !isBelt)
        let hasSeamSlope = !hasSpiral && !isBelt && s("seam_slope_type") != "none"
        lines(["seam_slope_conditional", "seam_slope_start_height", "seam_slope_entire_loop", "seam_slope_min_length",
               "seam_slope_steps", "seam_slope_inner_walls", "scarf_joint_speed", "scarf_joint_flow_ratio"], hasSeamSlope)
        field("seam_slope_min_length", !flag("seam_slope_entire_loop"))
        lines(["scarf_angle_threshold", "scarf_overhang_threshold"], hasSeamSlope && flag("seam_slope_conditional"))

        // interlocking, lattice, lightning
        let beam = flag("interlocking_beam")
        lines(["mmu_segmented_region_max_width", "mmu_segmented_region_interlocking_depth"], !beam)
        lines(["interlocking_beam_width", "interlocking_orientation", "interlocking_beam_layer_count",
               "interlocking_depth", "interlocking_boundary_avoidance"], beam)
        lines(["lateral_lattice_angle_1", "lateral_lattice_angle_2"], pattern == "lateral-lattice")
        lines(["lightning_overhang_angle", "lightning_prune_angle", "lightning_straightening_angle"],
              pattern == "lightning" && haveInfill)
        let fillAdaptive = pattern == "adaptivecubic" || pattern == "supportcubic"
        field("sparse_infill_rotate_template", !fillAdaptive)
        field("infill_direction", s("sparse_infill_rotate_template") == "" && !fillAdaptive)
        field("solid_infill_direction", s("solid_infill_rotate_template") == "")
        line("infill_overhang_angle", pattern == "lateral-honeycomb")

        // wrapping detection: only printer types whose resources/printers/<type>.json sets
        // support_wrapping_detection (N7, O1C, O1C2, O1D, O1E at this commit)
        let supportsWrapping = ["N7", "O1C", "O1C2", "O1D", "O1E"].contains(printerType)
        line("enable_wrapping_detection", supportsWrapping)
        if !supportsWrapping && flag("enable_wrapping_detection") { rules.adjustments["enable_wrapping_detection"] = "false" }

        // choice restrictions (TabPrint::toggle_options)
        rules.enumValues["support_style"] = isTree
            ? ["default", "tree_slim", "tree_strong", "tree_hybrid", "organic"]
            : ["default", "grid", "snug"]
        rules.enumValues["wipe_tower_wall_type"] = isBBL ? ["rectangle", "rib"] : ["rectangle", "cone", "rib"]
        if !(isBelt || brimType == "leading_edge_only") {
            rules.enumValues["brim_type"] = (OptionDefs.all["brim_type"]?.values ?? []).filter { $0 != "leading_edge_only" }
        }

        rules.disabled = Set(fieldOn.filter { !$0.value }.map { $0.key })
        rules.hidden = Set(lineOn.filter { !$0.value }.map { $0.key })
        return rules
    }
}
