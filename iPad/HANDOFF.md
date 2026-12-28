# OrcaSlicer iPad — Developer Handoff

## Purpose and source of truth
This is the existing iPadOS application project inside the public OrcaSlicer fork. The parent repository contains the official OrcaSlicer source tree. Keep development in this project; do not create a detached replacement app, simplified slicer engine, or remote rendering service.

- Official upstream: https://github.com/OrcaSlicer/OrcaSlicer
- Pinned upstream revision used by the native build: `b493101022c59e4da5475ebd839f932ca2e2c90f`
- Xcode project: `orcagit.xcodeproj`
- XcodeGen source of truth: `project.yml`
- App source: `orcafresh/`
- Shared official source: parent-repository `src/libvgcode/`
- Shared official profiles: parent-repository `resources/profiles/`
- Native build support: `OrcaCoreBuild/`

## Repository layout and single-source policy
- The root OrcaSlicer tree is the sole source of official slicer code, `libvgcode`, and printer/profile JSON/SVG assets.
- The iPad project references the root `src/libvgcode/` source directly and bundles the root `resources/profiles/` tree at build time.
- The iPad project does **not** keep a second copy of official `libvgcode` sources or vendor `.pack` profile archives.
- `ProfilePack.swift` (retained as the existing Xcode file reference; it now contains only catalog/index helpers) reads each official vendor index (`<vendor>.json`) and its referenced preset/model JSON files directly from the bundled profile tree. It does not require or reconstruct `.pack` files.
- User-created and imported presets are stored separately in the app's Application Support directory; they are not copies of the bundled system profiles.
- Keep new files scoped to iPad-specific UI, platform adapters, build support, or data not already supplied by the root OrcaSlicer tree. Before adding any upstream asset, check whether the parent tree already supplies it.

## Current implementation notes
- App target: iPadOS 16.0, iPad device family.
- Preview bridge: Objective-C++ and upstream `libvgcode::Viewer` / Orca core interfaces.
- Current viewport adapter uses OpenGL ES with Apple's GLKit/EAGL compatibility APIs. It is not a Metal port. Rendering-platform review remains future work.
- The build script fetches the pinned upstream OrcaSlicer revision and builds the native core for the selected Apple platform.
- XcodeGen's `project.yml` copies official profile JSON/SVG assets from the parent repository's `resources/profiles/` into the app bundle. No duplicate profile archive is added.
- The native-core build fallback deployment target is 16.0; an Xcode-provided `IPHONEOS_DEPLOYMENT_TARGET` takes precedence.

## Engineering constraints
1. Preserve official OrcaSlicer algorithms, G-code processing, rendering semantics, controls, and workflows.
2. Replace desktop windowing, input, and graphics-context plumbing only where iPadOS requires it, preserving upstream behaviour.
3. Do not substitute a Swift parser or custom renderer for the official C++ processing/rendering path.
4. Keep Preview work isolated from Prepare unless a required shared interface is involved.
5. Do not claim feature parity until the corresponding upstream behaviour is integrated and tested.
6. Make focused changes, comment non-obvious compatibility decisions, and record validation evidence.
7. Never commit credentials, tokens, private keys, personal contact details, machine-specific paths, user-specific Xcode state, or local build products.
8. Do not add CI workflows or trigger hosted build actions as part of routine development. Validate locally unless the repository maintainer explicitly chooses otherwise.

## Privacy and repository hygiene
- Keep `xcuserdata/`, `.DS_Store`, `*.xcuserstate`, local build folders, signing assets, and temporary archives out of version control.
- Use portable relative paths and the neutral bundle identifier `com.orcaslicer.ipad`.
- Review source, project settings, scripts, asset metadata, and documentation for personal identifiers and secrets before publishing.
- Public deletion commits do not erase earlier Git history. If sensitive material was ever published, rotate exposed credentials and request GitHub's assistance with cached or unreachable objects.

## Validation status
**Repository-source cleanup is committed; Xcode/runtime validation is still pending.** The remote repository review confirms the source references and the profile-loader migration, but it cannot run Xcode on the user's Mac/iPad.

Required local validation:
1. Open the existing `iPad/orcagit.xcodeproj` from the public repository's `main` branch.
2. Build the iPad Simulator target without code signing.
3. Confirm the app launches and the setup wizard loads vendor/printer models and presets from the official profile tree.
4. Test printer, filament, and process selection, then import a G-code file and exercise Preview.
5. Record the exact build result and any runtime failures here before calling the migration fully validated.

Do not infer successful compilation or runtime behaviour from source inspection alone.

## Current Preview limitations
The C++ processor and upstream `libvgcode::Viewer` remain the implementation path. The desktop wxWidgets GUI is not built. Remaining Preview work includes the full system-bed model/texture and axes, shadows and other `GLCanvas3D` passes, complete Preview overlay/legend and layer/move sliders, original printer/profile-derived tool and color-print palettes, metadata/statistics, and exact desktop camera input behaviour. The current bed pass is the official default printable-area surface only.
