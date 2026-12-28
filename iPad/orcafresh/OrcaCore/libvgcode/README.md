# Orca libvgcode — upstream source import

This directory contains the 44 source files from the official OrcaSlicer repository:

- Upstream: https://github.com/OrcaSlicer/OrcaSlicer
- Pinned commit: `b493101022c59e4da5475ebd839f932ca2e2c90f`
- Upstream path: `src/libvgcode/`
- License: AGPLv3 or later, as stated by the upstream source headers. The generated GLAD loader retains its own SPDX notice.

The original Viewer, ViewerImpl, path/colour logic and shader sources are retained. The only source adaptation in this import is in `src/OpenGLUtils.cpp`: on iPadOS, GLAD resolves OpenGL ES symbols from the linked Apple OpenGLES framework rather than trying to load the desktop/EGL `libGLESv2.dylib` path. This is a platform-loader adaptation, not a renderer replacement.

The upstream `CMakeLists.txt` is retained as the authoritative source manifest. The Xcode app target currently compiles the synchronized source folder with OpenGL ES enabled. This import alone does not connect the Viewer to the app; the iPad context/view bridge and original `GCodeProcessor` data path are subsequent integration steps.