# iPad Orca Preview core integration

Official upstream: https://github.com/OrcaSlicer/OrcaSlicer
Pinned source revision: `b493101022c59e4da5475ebd839f932ca2e2c90f`.

## Connected implementation

- The iOS build harness fetches the pinned official Orca source, builds its dependency bundle and the original `libslic3r` target for arm64 iOS device or Apple-Silicon Simulator, then creates `libOrcaSlicerCore.a` for the existing Xcode app target.
- G-code import is routed through the original `Slic3r::GCodeProcessor` and the source-derived adapter that converts its result into the original `libvgcode::GCodeInputData`.
- The Xcode target compiles the original `libvgcode` renderer from the parent repository's `src/libvgcode/` tree. Official printer profiles are read directly from the parent repository's `resources/profiles/` tree; no duplicate `.pack` profile archives are stored in the iPad project. The Objective-C++ view is a platform host for that viewer; SwiftUI does not parse G-code or draw toolpaths.
- The former Swift G-code parser and SceneKit toolpath geometry have been removed from the Preview path. SceneKit remains in Prepare.
- The iPad camera uses the original Orca `Camera` math and view/projection calculations, with only wxWidgets settings, GUI debug panels and GLVolume collection hooks removed.
- The active printer's raw `printable_area` polygon is passed to the Preview renderer and triangulated with Orca's original `Polygon::new_scale` and `triangulate_expolygon_2f`; the flat bed surface uses the original `Bed3D::render_default` ground height and color tone.

## Build setup

- `project.yml` is the XcodeGen source of truth for the existing `orcagit.xcodeproj`; its pre-build script runs `OrcaCoreBuild/build-ios-core.sh`. The checked-in `project.pbxproj` and shared scheme are part of the same public `main` branch.
- CMake is required. The script detects a `cmake` executable or `/Applications/CMake.app/Contents/bin/cmake` and stops with an installation message if neither exists.
- The first dependency build can be lengthy and downloads/builds the pinned upstream dependencies. Subsequent builds are incremental.
- Build outputs and downloads are stored under Xcode `PROJECT_TEMP_DIR`. Configure Xcode DerivedData on the external SSD to keep these artifacts off the internal drive.
- Only arm64 device and Apple-Silicon Simulator builds are currently configured. The Xcode target explicitly uses `ARCHS=arm64` so the pre-build script never receives a multi-architecture `undefined_arch` selection.
- The XcodeGen project and native-core build fallback target iOS 16.0. Xcode-provided `IPHONEOS_DEPLOYMENT_TARGET` remains authoritative; validate the selected SDK and deployment compatibility with a clean Xcode build.

## Platform boundary and remaining work

The C++ processor and `libvgcode::Viewer` remain Orca's implementation. The iPad view hosts the upstream OpenGL ES renderer using Apple's still-present but deprecated GLKit/EAGL compatibility APIs. This is a platform-boundary choice, not a replacement renderer; actual SDK compile/runtime validation is required.

The desktop wxWidgets GUI is not built. Remaining Preview work includes the full system-bed model/texture and axes, shadows and other GLCanvas3D passes, complete Preview overlay/legend and layer/move sliders, original printer/profile-derived tool and color-print palettes, metadata/statistics and exact desktop camera input behavior. The current bed pass is the official default printable-area surface only.

## Validation status

Source review only. The CMake configure, dependency build, static archive merge, Xcode compile/link, Simulator run and device run have **not** been performed. Do not treat the current source integration as a successful build or a completed 100% Preview port.