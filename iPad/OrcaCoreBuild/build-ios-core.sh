#!/bin/bash
set -euo pipefail

# Xcode scheme pre-action: build the pinned official OrcaSlicer libslic3r G-code processor for the selected iPad SDK.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLATFORM="${PLATFORM_NAME:-}"
if [[ "$PLATFORM" != "iphoneos" && "$PLATFORM" != "iphonesimulator" ]]; then
    echo "[OrcaCore] Skipping non-iOS platform: ${PLATFORM:-unknown}"
    exit 0
fi

SDK="${SDKROOT:-}"
if [[ -z "$SDK" || ! -d "$SDK" ]]; then
    if command -v xcrun >/dev/null 2>&1; then
        SDK="$(xcrun --sdk "$PLATFORM" --show-sdk-path)"
    fi
fi
if [[ -z "$SDK" || ! -d "$SDK" ]]; then
    echo "[OrcaCore] Could not resolve the selected iOS SDK. Build this scheme from Xcode." >&2
    exit 1
fi

ARCH="${CURRENT_ARCH:-}"
if [[ -z "$ARCH" || "$ARCH" == "undefined_arch" ]]; then
    ARCH="${NATIVE_ARCH_ACTUAL:-}"
fi
if [[ -z "$ARCH" || "$ARCH" == "undefined_arch" ]]; then
    ARCH="${ARCHS%% *}"
fi
if [[ -z "$ARCH" || "$ARCH" == "undefined_arch" ]]; then
    ARCH="arm64"
fi
ARCH="${ARCH%% *}"
if [[ "$ARCH" != "arm64" ]]; then
    echo "[OrcaCore] This iPad port currently builds arm64 only; Xcode selected ${ARCH}." >&2
    exit 1
fi

# Keep the native core minimum aligned with the Xcode app target (iOS 16.0).
DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"
BUILD_BASE="${PROJECT_TEMP_DIR:-${DERIVED_FILE_DIR:-$ROOT_DIR/.build}}/OrcaCore/${PLATFORM}"
SOURCE_DIR="$BUILD_BASE/source"
DEPS_BUILD="$BUILD_BASE/deps-build"
ORCA_BUILD="$BUILD_BASE/orca-build"
DEPS_DEST="$DEPS_BUILD/OrcaSlicer_dep"
PREFIX="$DEPS_DEST/usr/local"
OUTPUT_DIR="$BUILD_BASE/output"
TOOLCHAIN="$SCRIPT_DIR/ios.toolchain.cmake"
PATCH_SCRIPT="$SCRIPT_DIR/apply-ios-patches.cmake"
MACUTILS_PATCH="$SCRIPT_DIR/patch-ios-macutils.cmake"
PINNED_COMMIT="b493101022c59e4da5475ebd839f932ca2e2c90f"
JOBS="${CMAKE_BUILD_PARALLEL_LEVEL:-6}"

if command -v cmake >/dev/null 2>&1; then
    CMAKE_BIN="$(command -v cmake)"
elif [[ -x "/Applications/CMake.app/Contents/bin/cmake" ]]; then
    CMAKE_BIN="/Applications/CMake.app/Contents/bin/cmake"
else
    echo "[OrcaCore] CMake is required. Install the official CMake app from https://cmake.org/download/ and reopen Xcode." >&2
    exit 1
fi

if ! command -v git >/dev/null 2>&1; then
    echo "[OrcaCore] Git is required; install Xcode Command Line Tools." >&2
    exit 1
fi

MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
if [[ ! -d "$MACOS_SDK" ]]; then
    echo "[OrcaCore] Could not resolve the host macOS SDK for Autotools build helpers." >&2
    exit 1
fi
export ORCA_IPAD_MACOS_SDKROOT="$MACOS_SDK"
HOST_ARCH="$(uname -m)"
export ORCA_IPAD_HOST_ARCH="$HOST_ARCH"
export ORCA_IPAD_SDKROOT="$SDK"
export ORCA_IPAD_ARCH="$ARCH"
export ORCA_IPAD_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
export CMAKE_BUILD_PARALLEL_LEVEL="$JOBS"
mkdir -p "$BUILD_BASE" "$OUTPUT_DIR"

# Verify the native compiler/SDK pair used only for Autotools build-host probes.
printf 'int main(void) { return 0; }\n' > "$BUILD_BASE/host-compiler-check.c"
if ! env -u SDKROOT -u IPHONEOS_DEPLOYMENT_TARGET -u PLATFORM_NAME -u EFFECTIVE_PLATFORM_NAME \
       /usr/bin/clang -target "$HOST_ARCH-apple-macosx13.0" -isysroot "$MACOS_SDK" \
       "$BUILD_BASE/host-compiler-check.c" -o "$BUILD_BASE/host-compiler-check" ||
   ! "$BUILD_BASE/host-compiler-check"; then
    echo "[OrcaCore] The native macOS compiler/SDK cannot produce a runnable build-host helper." >&2
    exit 1
fi

if [[ ! -d "$SOURCE_DIR/.git" ]]; then
    echo "[OrcaCore] Fetching official OrcaSlicer source at ${PINNED_COMMIT}..."
    git clone --filter=blob:none --no-checkout https://github.com/OrcaSlicer/OrcaSlicer.git "$SOURCE_DIR"
fi
git -C "$SOURCE_DIR" fetch --depth=1 origin "$PINNED_COMMIT"
git -C "$SOURCE_DIR" checkout --detach "$PINNED_COMMIT"
git -C "$SOURCE_DIR" submodule update --init --recursive
PATCH_VERSION="ios-preview-v13"
PATCH_STAMP="$BUILD_BASE/.patch-version"
if [[ ! -f "$PATCH_STAMP" ]] || [[ "$(cat "$PATCH_STAMP")" != "$PATCH_VERSION" ]]; then
    echo "[OrcaCore] Clearing stale CMake build directories for ${PATCH_VERSION}..."
    rm -rf "$DEPS_BUILD" "$ORCA_BUILD" "$OUTPUT_DIR"
    mkdir -p "$OUTPUT_DIR"
fi

echo "[OrcaCore] Applying iOS build-system-only adaptations..."
"$CMAKE_BIN" -DORCA_SOURCE_DIR="$SOURCE_DIR" -P "$PATCH_SCRIPT"
"$CMAKE_BIN" -DORCA_SOURCE_DIR="$SOURCE_DIR" -P "$MACUTILS_PATCH"
printf '%s\n' "$PATCH_VERSION" > "$PATCH_STAMP"

COMMON_CMAKE_ARGS=(
    "-DCMAKE_TOOLCHAIN_FILE=$TOOLCHAIN"
    "-DCMAKE_OSX_SYSROOT=$SDK"
    "-DCMAKE_OSX_ARCHITECTURES=$ARCH"
    "-DCMAKE_OSX_DEPLOYMENT_TARGET=$DEPLOYMENT_TARGET"
    "-DCMAKE_BUILD_TYPE=Release"
    "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
    "-DCMAKE_POLICY_VERSION_MINIMUM=3.10"
    "-DCMAKE_IGNORE_PREFIX_PATH=/opt/local;/usr/local;/opt/homebrew"
    "-DSLIC3R_GUI=OFF"
    "-DSLIC3R_CAD=OFF"
    "-DSLIC3R_OPENVDB=OFF"
    "-DSLIC3R_STATIC=ON"
    "-DSLIC3R_PCH=OFF"
    "-DBUILD_TESTS=OFF"
    "-DORCA_TOOLS=OFF"
)

echo "[OrcaCore] Configuring and building Orca's original dependency bundle for ${PLATFORM} (${ARCH})..."
"$CMAKE_BIN" -S "$SOURCE_DIR/deps" -B "$DEPS_BUILD" -G "Unix Makefiles" \
    "${COMMON_CMAKE_ARGS[@]}" \
    "-DDESTDIR=$DEPS_DEST" \
    "-DDEP_DOWNLOAD_DIR=$BUILD_BASE/download-cache" \
    "-DCMAKE_PREFIX_PATH=$PREFIX"
if ! "$CMAKE_BIN" --build "$DEPS_BUILD" --target deps --config Release --parallel "$JOBS"; then
    echo "[OrcaCore] Dependency build failed. Relevant GMP/MPFR configure logs follow:"
    find "$DEPS_BUILD" -type f -name config.log -print | while IFS= read -r log; do
        case "$log" in
            *dep_GMP*|*dep_MPFR*)
                echo "[OrcaCore] --- $log ---"
                tail -n 160 "$log"
                ;;
        esac
    done
    exit 1
fi

echo "[OrcaCore] Configuring the official libslic3r target for iPadOS..."
# The Xcode generator's compiler try-compile launched a nested xcodebuild that crashed
# in CI before any Orca source was compiled. Use Makefiles for this standalone static
# library build; the outer iPad app remains a normal Xcode project.
if [[ -f "$ORCA_BUILD/CMakeCache.txt" ]] && ! grep -q '^CMAKE_GENERATOR:INTERNAL=Unix Makefiles$' "$ORCA_BUILD/CMakeCache.txt"; then
    echo "[OrcaCore] Recreating the libslic3r build directory for the Unix Makefiles generator..."
    rm -rf "$ORCA_BUILD"
fi
"$CMAKE_BIN" -S "$SOURCE_DIR" -B "$ORCA_BUILD" -G "Unix Makefiles" \
    "${COMMON_CMAKE_ARGS[@]}" \
    "-DCMAKE_PREFIX_PATH=$PREFIX" \
    "-DCMAKE_INSTALL_PREFIX=$PREFIX"
"$CMAKE_BIN" --build "$ORCA_BUILD" --target libslic3r --config Release --parallel "$JOBS"

echo "[OrcaCore] Combining the built official static libraries for the existing Xcode app target..."
ARCHIVES=()
while IFS= read -r -d '' ARCHIVE; do
    ARCHIVES+=("$ARCHIVE")
done < <(find "$PREFIX" "$ORCA_BUILD" -type f -name '*.a' -print0)
if [[ ${#ARCHIVES[@]} -eq 0 ]]; then
    echo "[OrcaCore] No static archives were produced; libslic3r build did not complete." >&2
    exit 1
fi
rm -f "$OUTPUT_DIR/libOrcaSlicerCore.a"
/usr/bin/libtool -static -o "$OUTPUT_DIR/libOrcaSlicerCore.a" "${ARCHIVES[@]}"
/usr/bin/ranlib "$OUTPUT_DIR/libOrcaSlicerCore.a"
cat > "$OUTPUT_DIR/build-info.txt" <<EOF
Official OrcaSlicer commit: $PINNED_COMMIT
Platform: $PLATFORM
Architecture: $ARCH
SDK: $SDK
iOS deployment target: $DEPLOYMENT_TARGET
Build configuration: Release
EOF
echo "[OrcaCore] Official GCodeProcessor dependency archive ready: $OUTPUT_DIR/libOrcaSlicerCore.a"
