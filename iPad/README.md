# OrcaSlicer for iPad

This folder contains the iPadOS app project and its platform-specific build support. The parent repository is the source of truth for official OrcaSlicer code and profile assets.

## Start here
Read [HANDOFF.md](HANDOFF.md) before changing the project. It describes the architecture, single-source rules, privacy requirements, and validation status.

## Project map
- `orcagit.xcodeproj/` — existing Xcode project and shared scheme.
- `project.yml` — XcodeGen project configuration.
- `orcafresh/` — iPad app code, UI, and platform bridge.
- `OrcaCoreBuild/` — scripts and CMake toolchain support for the official C++ core.

## Avoiding duplicate upstream files
The parent repository already contains the official `src/libvgcode/` implementation and `resources/profiles/` tree. The iPad target compiles/reuses those root sources and bundles the root profile JSON/SVG tree. Do not add another copy of upstream source files, vendor profile JSON, or generated `.pack` archives under this folder.

The profile loader reads each official vendor index and the JSON files it references directly from the bundled root profile tree. User-created/imported presets are stored separately in the app's Application Support directory.

## Validation
This project is an in-progress iPad port, not a completed or fully validated release. A clean Xcode build and runtime checks are still required after pulling the latest `main` branch.
