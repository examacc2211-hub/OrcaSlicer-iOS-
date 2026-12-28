# OrcaSlicer iPad — Developer Handoff

## Project purpose
Port the official OrcaSlicer application experience to iPadOS while retaining the upstream slicing and G-code processing implementation wherever the platform permits. This directory contains the iPad application project; the parent repository retains the official OrcaSlicer source tree.

## Source of truth
- Official upstream: https://github.com/OrcaSlicer/OrcaSlicer
- Reference revision: `b493101022c59e4da5475ebd839f932ca2e2c90f`
- Xcode project: `orcagit.xcodeproj`
- XcodeGen specification: `project.yml`
- Application sources and resources: `orcafresh/`
- Shared official sources: parent-repository `src/libvgcode/` and `resources/profiles/`; do not create local duplicate copies under `iPad/`.
- Native core build support: `OrcaCoreBuild/`

Use the existing project and application. Do not create a second app, detached prototype, replacement slicer engine, or remote rendering service.

## Current implementation notes
- The application target is configured for iPadOS 16.0 and iPad device family.
- The Preview bridge currently uses Objective-C++ and the upstream `libvgcode::Viewer` / Orca core interfaces.
- The current viewport adapter uses OpenGL ES. Treat this as an implementation detail that still requires platform/rendering review; do not describe it as a Metal port.
- The build script fetches the pinned upstream OrcaSlicer revision and builds the native core for the selected Apple platform.
- The app bundles the official profile JSON/SVG assets from the parent repository at build time. The iPad folder retains 73 app-ready vendor `.pack` bundles; two large bundles are stored as numbered chunks and reconstructed during the post-build phase. The reconstruction is checked against the original Git blob SHA before the build can continue.
- The build has not been independently verified by this handoff. Run a fresh Xcode build and device/simulator validation before claiming success.
- The native-core build script fallback deployment target is 16.0, matching the Xcode app target; Xcode's `IPHONEOS_DEPLOYMENT_TARGET` remains authoritative when supplied.

## Non-negotiable engineering constraints
1. Preserve the official OrcaSlicer algorithms, G-code processing, rendering semantics, controls, and workflows.
2. Platform adapters may replace desktop windowing, input, and graphics-context plumbing only where iPadOS requires it. They must preserve upstream behaviour.
3. Do not substitute a Swift parser or custom renderer for the official C++ processing/rendering path.
4. Keep Preview work isolated from Prepare unless a required shared interface is involved.
5. Do not claim feature parity until the corresponding upstream behaviour has been integrated and tested.
6. Make focused changes, explain non-obvious compatibility decisions in code comments, and record validation evidence.
7. Never commit credentials, access tokens, private keys, personal contact details, machine-specific paths, user-specific Xcode state, or local build products.
8. Do not add CI workflows or trigger hosted build actions as part of routine development. Validate locally unless the repository maintainer explicitly chooses otherwise.
9. Never include private handoff notes, archives, screenshots, logs, or exports unless they have been reviewed and explicitly approved for publication.

## Privacy and repository hygiene
- Keep `xcuserdata/`, `.DS_Store`, *.xcuserstate, local build folders, signing assets, and temporary archives out of version control.
- Use neutral, project-scoped bundle identifiers and portable relative paths.
- Review source, project settings, scripts, assets metadata, and documentation for personal identifiers and secrets before publishing.
- Public repository contents are visible to anyone. Removing a file in a later commit does not erase it from prior public Git history; sensitive material requires history remediation and credential rotation where applicable.

## Validation checklist
- Confirm the Xcode project opens without regenerating or losing references.
- Build the iPad Simulator target without code signing.
- Build for a connected iPad when the required signing setup is available.
- Exercise G-code loading, camera controls, layer range, view modes, legend visibility, and display settings.
- Compare Preview output and behaviour against the pinned desktop OrcaSlicer revision.
- Record exact build/test results and remaining failures here. Do not infer success from source-level inspection alone.

## Work log
### Public migration baseline
- Replaced private-personal handoff history with this public technical handoff.
- Excluded personal Xcode state, Finder metadata, and temporary ZIP archives from the public migration.
- Replaced the project bundle identifier with `com.orcaslicer.ipad`.
- Exact-content comparison against the pinned upstream tree removed all duplicate profile and libvgcode copies from the iPad folder. The Xcode project now references the official root sources and bundles profiles from the root at build time.
- The vendor pack inventory was compared with the private source branch: all 73 packs are represented, with the two largest reconstructed and SHA-1 checked by the post-build phase.
- Validation is limited to repository-tree and source/configuration inspection. A clean Xcode build has not yet been run.

## Migration deduplication and profile packaging — 2026-12-28
- The iPad project now references the parent repository's official `src/libvgcode/` and `resources/profiles/` directories instead of keeping duplicate copies under `iPad/`.
- The iPad subtree was compared against the pinned upstream Git tree by blob SHA. There are no exact-content duplicates remaining under `iPad/`.
- The app build copies the official profile JSON/SVG tree into the app bundle after the normal resource-copy phase.
- All 73 vendor profile packs from the selected private iPad project are represented: 71 are stored as original `.pack` files; the two largest (`BBL.pack` and `Creality.pack`) are stored as numbered chunks under `OrcaCoreBuild/profile-pack-chunks/`. The post-build phase concatenates each set and checks the reconstructed Git blob SHA before continuing.
- Every one of the 73 pack names has a matching official vendor index JSON in the parent repository's `resources/profiles/` tree.
- Repository-tree, blob-SHA, source-reference, and targeted privacy-pattern checks passed. A clean Xcode build and on-device test have not yet been run; do not claim build/runtime validation until those are completed.


## Final migration audit — 2026-12-28
- Rechecked the public repository default branch and current commit. The repository currently exposes only the `main` branch; no separate `stage7` branch is present in this public repository.
- Rechecked the iPad project configuration and native-core build script. Corrected the script's fallback iOS deployment target from 27.0 to 16.0 so it matches the app target. Xcode-provided deployment settings continue to take precedence.
- Rechecked the published Xcode project settings, bridging header, profile-pack chunk directory, and privacy-oriented ignore rules. No machine-specific absolute paths or signing credentials were identified in the inspected project configuration and build script.
- The profile-pack chunk inventory is present in the public tree. The build phase contains Git-blob SHA-1 checks for the reconstructed BBL and Creality packs; actual reconstruction has not been executed in this environment.
- GitHub's repository API does not provide a supported operation to purge unreachable historical Git objects or guarantee immediate removal from cached/forked copies. If sensitive material was ever pushed, the repository owner must request cached-view and unreachable-object cleanup from GitHub Support and rotate any exposed credentials. This audit cannot certify that historical objects are gone.
- A clean Xcode build, simulator launch, physical-iPad run, and end-to-end profile-pack reconstruction have not been run in this environment. Do not mark the migration fully validated until those checks pass.

## Independent repository-tree audit — 2026-12-28

**Migration certification: NOT PASSED.** This audit found a remaining conflict with the no-duplicate-files requirement.

- The public `main` tree contains 23,969 files in total: 23,822 outside `iPad/` and 147 inside `iPad/`.
- No iPad file has a byte-identical Git blob to a file outside `iPad/`. This proves only that there are no exact blob duplicates; it does not prove that the same data is not stored in a different format.
- The iPad folder contains 71 vendor `.pack` files and 11 chunks representing two additional packs. The Xcode post-build script also copies the official `resources/profiles/` JSON/SVG tree from the repository root into the app bundle. The packs are read by `ProfilePack.swift`; therefore the current app bundle includes both the source profile tree and a second packed representation of vendor profile data. This is a logical/data duplication, even though the files are not byte-identical. It does not meet a strict no-duplicate-profile-data requirement.
- Do not delete the packs until the app's profile loading path is migrated and tested against the root JSON/SVG assets. Removing them now would break the current `ProfilePack` loading path.
- A targeted GitHub code search of the default branch found no matches for common user-specific identifiers, local home/volume paths, email addresses, or common private-key/token markers. This is not an exhaustive audit of binary contents, every historical Git object, or unindexed content.
- The repository has no iPad-specific workflow; the Actions run listing returned no runs. The project still has no clean Xcode build, simulator launch, or physical-device validation recorded.
- The project generator specifies iOS 16.0. The core build script fallback is now also 16.0. The older `OrcaCoreBuild/README.md` statement claiming iOS 18.0 was inconsistent and must be corrected.

**Closeout rule:** do not mark the migration certified until the packed-profile duplication is removed or explicitly approved as a required generated runtime format, the docs agree, and a clean Xcode Simulator build plus runtime smoke test pass. Historical-object cleanup and local-device validation remain outside this remote repository-tree audit.
