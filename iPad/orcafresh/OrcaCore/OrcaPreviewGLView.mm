// iPad view/context adapter around OrcaSlicer's original libvgcode::Viewer.
// This file owns only UIKit/OpenGL ES context setup, camera input and lifecycle.
#import "OrcaPreviewGLView.h"

#import <OpenGLES/ES3/gl.h>
#import <OpenGLES/ES3/glext.h>
#import <QuartzCore/CAEAGLLayer.h>
#import <dispatch/dispatch.h>

#include <algorithm>
#include <cmath>
#include <memory>
#include <exception>
#include <string>
#include <iomanip>
#include <sstream>
#include <utility>
#include <vector>
#include <limits>

#include "GCodeProcessorSession.hpp"
#include "OrcaPreviewCamera.hpp"
#include "libslic3r/Polygon.hpp"
#include "libslic3r/ExPolygon.hpp"
#include "libslic3r/ClipperUtils.hpp"
#include "libslic3r/Polyline.hpp"
#include "libslic3r/BoundingBox.hpp"
#include "libslic3r/Point.hpp"
#include "libslic3r/Tesselate.hpp"
#include "libvgcode/include/Types.hpp"
#include "libvgcode/include/Viewer.hpp"

namespace {

static NSString *RoleName(libvgcode::EGCodeExtrusionRole role)
{
    using libvgcode::EGCodeExtrusionRole;
    switch (role) {
    case EGCodeExtrusionRole::Perimeter: return @"Perimeter";
    case EGCodeExtrusionRole::ExternalPerimeter: return @"External perimeter";
    case EGCodeExtrusionRole::OverhangPerimeter: return @"Overhang perimeter";
    case EGCodeExtrusionRole::InternalInfill: return @"Internal infill";
    case EGCodeExtrusionRole::SolidInfill: return @"Solid infill";
    case EGCodeExtrusionRole::TopSolidInfill: return @"Top surface";
    case EGCodeExtrusionRole::Ironing: return @"Ironing";
    case EGCodeExtrusionRole::BridgeInfill: return @"Bridge";
    case EGCodeExtrusionRole::GapFill: return @"Gap fill";
    case EGCodeExtrusionRole::Skirt: return @"Skirt";
    case EGCodeExtrusionRole::SupportMaterial: return @"Support";
    case EGCodeExtrusionRole::SupportMaterialInterface: return @"Support interface";
    case EGCodeExtrusionRole::WipeTower: return @"Wipe tower";
    case EGCodeExtrusionRole::Custom: return @"Custom";
    case EGCodeExtrusionRole::BottomSurface: return @"Bottom surface";
    case EGCodeExtrusionRole::InternalBridgeInfill: return @"Internal bridge";
    case EGCodeExtrusionRole::Brim: return @"Brim";
    case EGCodeExtrusionRole::SupportTransition: return @"Support transition";
    case EGCodeExtrusionRole::Mixed: return @"Mixed";
    default: return @"Other";
    }
}

static const char *ViewTypeUnit(libvgcode::EViewType type)
{
    using libvgcode::EViewType;
    switch (type) {
    case EViewType::Height:
    case EViewType::Width: return " mm";
    case EViewType::Speed:
    case EViewType::ActualSpeed:
    case EViewType::Jerk: return " mm/s";
    case EViewType::VolumetricFlowRate:
    case EViewType::ActualVolumetricFlowRate: return " mm³/s";
    case EViewType::LayerTimeLinear:
    case EViewType::LayerTimeLogarithmic: return " s";
    case EViewType::FanSpeed: return "%";
    case EViewType::Temperature: return " °C";
    case EViewType::PressureAdvance: return " s";
    case EViewType::Acceleration: return " mm/s²";
    default: return "";
    }
}

static NSString *FormatSeconds(float seconds)
{
    const int total = std::max(0, static_cast<int>(std::lround(seconds)));
    const int hours = total / 3600;
    const int minutes = (total % 3600) / 60;
    if (hours > 0) return [NSString stringWithFormat:@"%dh %dm", hours, minutes];
    return [NSString stringWithFormat:@"%dm", minutes];
}

static NSString *OptionName(libvgcode::EOptionType option)
{
    using libvgcode::EOptionType;
    switch (option) {
    case EOptionType::Travels: return @"Travels";
    case EOptionType::Wipes: return @"Wipes";
    case EOptionType::Retractions: return @"Retractions";
    case EOptionType::Unretractions: return @"Unretractions";
    case EOptionType::Seams: return @"Seams";
    case EOptionType::ToolChanges: return @"Tool changes";
    case EOptionType::ColorChanges: return @"Color changes";
    case EOptionType::PausePrints: return @"Pause prints";
    case EOptionType::CustomGCodes: return @"Custom G-code";
    default: return @"Other";
    }
}

static libvgcode::Mat4x4 Matrix(const Slic3r::Transform3d& matrix)
{
    libvgcode::Mat4x4 result{};
    const double *source = matrix.matrix().data();
    for (std::size_t i = 0; i < result.size(); ++i)
        result[i] = static_cast<float>(source[i]);
    return result;
}

// Direct platform extraction of OrcaSlicer's Bed_2D::calculate_grid_step / generate_grid
// from src/slic3r/GUI/2DBed.cpp at b493101022c59e4da5475ebd839f932ca2e2c90f.
// The wxPanel wrapper is omitted; the polygon clipping and 10/20/50/100 mm grid rules are retained.
static int OrcaBedGridStep(const Slic3r::BoundingBox& bb, const double& scale)
{
    const int min_edge = static_cast<int>((bb.size() * (1.0 / scale)).minCoeff());
    return min_edge >= 6000 ? 100 : min_edge >= 1200 ? 50 : min_edge >= 600 ? 20 : 10;
}

static std::vector<Slic3r::Polylines> OrcaGenerateBedGrid(const Slic3r::ExPolygon& poly,
                                                          const Slic3r::BoundingBox& bb,
                                                          const Slic3r::Vec2d& origin,
                                                          const Slic3r::coord_t& step,
                                                          const double& scale)
{
    using namespace Slic3r;
    Polylines thin, bold;
    int count = 0;
    for (coord_t x = static_cast<coord_t>(origin.x()); x >= bb.min(0); x -= step) {
        (count % 5 ? thin : bold).push_back(Polyline(Point(x, bb.min(1)), Point(x, bb.max(1))));
        ++count;
    }
    count = 0;
    for (coord_t x = static_cast<coord_t>(origin.x()); x <= bb.max(0); x += step) {
        (count % 5 ? thin : bold).push_back(Polyline(Point(x, bb.min(1)), Point(x, bb.max(1))));
        ++count;
    }
    count = 0;
    for (coord_t y = static_cast<coord_t>(origin.y()); y >= bb.min(1); y -= step) {
        (count % 5 ? thin : bold).push_back(Polyline(Point(bb.min(0), y), Point(bb.max(0), y)));
        ++count;
    }
    count = 0;
    for (coord_t y = static_cast<coord_t>(origin.y()); y <= bb.max(1); y += step) {
        (count % 5 ? thin : bold).push_back(Polyline(Point(bb.min(0), y), Point(bb.max(0), y)));
        ++count;
    }
    // Match Orca's slight polygon expansion before clipping lines that coincide with bed edges.
    const auto expanded = offset(poly, scale);
    return { intersection_pl(thin, expanded), intersection_pl(bold, expanded) };
}

static void AppendBedPolyline(const Slic3r::Polyline& line, float z, std::vector<float>& vertices)
{
    for (std::size_t i = 1; i < line.points.size(); ++i) {
        const auto& a = line.points[i - 1];
        const auto& b = line.points[i];
        vertices.insert(vertices.end(), { Slic3r::unscale<float>(a.x()), Slic3r::unscale<float>(a.y()), z,
                                          Slic3r::unscale<float>(b.x()), Slic3r::unscale<float>(b.y()), z });
    }
}

static void AppendBedContour(const Slic3r::Polygon& polygon, float z, std::vector<float>& vertices)
{
    const auto& points = polygon.points;
    if (points.size() < 2) return;
    for (std::size_t i = 0; i < points.size(); ++i) {
        const auto& a = points[i];
        const auto& b = points[(i + 1) % points.size()];
        vertices.insert(vertices.end(), { Slic3r::unscale<float>(a.x()), Slic3r::unscale<float>(a.y()), z,
                                          Slic3r::unscale<float>(b.x()), Slic3r::unscale<float>(b.y()), z });
    }
}
} // namespace

@interface OrcaPreviewGLView () <UIGestureRecognizerDelegate>
@property (nonatomic, readwrite) NSUInteger layerCount;
@property (nonatomic, readwrite) NSInteger recommendedViewTypeIndex;
@property (nonatomic, readwrite) NSTimeInterval estimatedTimeSeconds;
@property (nonatomic, copy, readwrite, nullable) NSString *loadError;
@end

@implementation OrcaPreviewGLView {
    std::shared_ptr<libvgcode::Viewer> _viewer;
    BOOL _viewerInitialized;
    BOOL _hasGCode;
    std::unique_ptr<Slic3r::GUI::Camera> _camera;
    Slic3r::BoundingBoxf3 _cameraBounds;
    NSUInteger _loadGeneration;
    std::vector<Slic3r::Vec2d> _bedPoints;
    GLuint _bedProgram;
    GLuint _bedVao;
    GLuint _bedVbo;
    GLsizei _bedVertexCount;
    GLuint _gridVao;
    GLuint _gridVbo;
    GLsizei _gridVertexCount;
    GLuint _boldGridVao;
    GLuint _boldGridVbo;
    GLsizei _boldGridVertexCount;
    BOOL _bedDirty;
    BOOL _isDarkAppearance;
    BOOL _realisticViewEnabled;
    BOOL _shadowMapValid;
    GLuint _shadowMapTexture;
    GLuint _shadowMapFramebuffer;
    GLsizei _shadowMapSize;
    Slic3r::Transform3d _shadowLightViewProjection{ Slic3r::Transform3d::Identity() };
}

- (instancetype)initWithFrame:(CGRect)frame
{
    EAGLContext *context = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES3];
    if (context == nil) return nil;
    self = [super initWithFrame:frame context:context];
    if (self) [self commonInit];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    EAGLContext *context = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES3];
    if (context == nil) return nil;
    self = [super initWithCoder:coder];
    if (self) {
        self.context = context;
        [self commonInit];
    }
    return self;
}

- (void)setBedShapeCoordinates:(NSArray<NSNumber *> *)coordinates
{
    std::vector<Slic3r::Vec2d> points;
    points.reserve(coordinates.count / 2);
    for (NSUInteger i = 0; i + 1 < coordinates.count; i += 2)
        points.emplace_back(coordinates[i].doubleValue, coordinates[i + 1].doubleValue);
    if (points.size() < 3) return;
    bool changed = points.size() != _bedPoints.size();
    if (!changed) {
        for (size_t i = 0; i < points.size(); ++i) {
            if (std::abs(points[i].x() - _bedPoints[i].x()) > 0.0001 || std::abs(points[i].y() - _bedPoints[i].y()) > 0.0001) {
                changed = true;
                break;
            }
        }
    }
    if (!changed) return;
    _bedPoints = std::move(points);
    _bedDirty = YES;
    if (_hasGCode) [self resetCamera];
    else [self display];
}

- (void)setDarkAppearance:(BOOL)isDark
{
    if (_isDarkAppearance == isDark) return;
    _isDarkAppearance = isDark;
    self.backgroundColor = isDark
        ? [UIColor colorWithRed:62.0 / 255.0 green:62.0 / 255.0 blue:69.0 / 255.0 alpha:1.0]
        : [UIColor colorWithRed:232.0 / 255.0 green:232.0 / 255.0 blue:232.0 / 255.0 alpha:1.0];
    [self display];
}

- (BOOL)ensureBedProgram
{
    if (_bedProgram != 0) return YES;
    static const char *vertexSource =
        "#version 300 es\n"
        "precision highp float;\n"
        "layout(location = 0) in vec3 v_position;\n"
        "uniform mat4 view_model_matrix;\n"
        "uniform mat4 projection_matrix;\n"
        "void main() { gl_Position = projection_matrix * view_model_matrix * vec4(v_position, 1.0); }\n";
    static const char *fragmentSource =
        "#version 300 es\n"
        "precision mediump float;\n"
        "uniform vec4 uniform_color;\n"
        "out vec4 out_color;\n"
        "void main() { out_color = uniform_color; }\n";
    auto compile = [](GLenum type, const char *source) -> GLuint {
        GLuint shader = glCreateShader(type);
        glShaderSource(shader, 1, &source, nullptr);
        glCompileShader(shader);
        GLint status = GL_FALSE;
        glGetShaderiv(shader, GL_COMPILE_STATUS, &status);
        if (status == GL_FALSE) {
            glDeleteShader(shader);
            return 0;
        }
        return shader;
    };
    const GLuint vertex = compile(GL_VERTEX_SHADER, vertexSource);
    const GLuint fragment = compile(GL_FRAGMENT_SHADER, fragmentSource);
    if (vertex == 0 || fragment == 0) {
        if (vertex != 0) glDeleteShader(vertex);
        if (fragment != 0) glDeleteShader(fragment);
        self.loadError = @"Orca bed shader could not be compiled for OpenGL ES.";
        return NO;
    }
    _bedProgram = glCreateProgram();
    glAttachShader(_bedProgram, vertex);
    glAttachShader(_bedProgram, fragment);
    glLinkProgram(_bedProgram);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint linked = GL_FALSE;
    glGetProgramiv(_bedProgram, GL_LINK_STATUS, &linked);
    if (linked == GL_FALSE) {
        glDeleteProgram(_bedProgram);
        _bedProgram = 0;
        self.loadError = @"Orca bed shader could not be linked for OpenGL ES.";
        return NO;
    }
    return YES;
}

- (void)ensureBedGeometry
{
    if (!_bedDirty) return;
    _bedDirty = NO;
    if (_bedVao != 0) { glDeleteVertexArrays(1, &_bedVao); _bedVao = 0; }
    if (_bedVbo != 0) { glDeleteBuffers(1, &_bedVbo); _bedVbo = 0; }
    if (_gridVao != 0) { glDeleteVertexArrays(1, &_gridVao); _gridVao = 0; }
    if (_gridVbo != 0) { glDeleteBuffers(1, &_gridVbo); _gridVbo = 0; }
    if (_boldGridVao != 0) { glDeleteVertexArrays(1, &_boldGridVao); _boldGridVao = 0; }
    if (_boldGridVbo != 0) { glDeleteBuffers(1, &_boldGridVbo); _boldGridVbo = 0; }
    _bedVertexCount = _gridVertexCount = _boldGridVertexCount = 0;
    if (_bedPoints.size() < 3) return;
    Slic3r::ExPolygon polygon{ Slic3r::Polygon::new_scale(_bedPoints) };
    const std::vector<Slic3r::Vec2f> triangles = Slic3r::triangulate_expolygon_2f(polygon, Slic3r::NORMALS_UP);
    if (triangles.empty() || triangles.size() % 3 != 0) return;
    std::vector<float> vertices;
    vertices.reserve(triangles.size() * 3);
    for (const auto& point : triangles) {
        vertices.push_back(point.x());
        vertices.push_back(point.y());
        vertices.push_back(-0.04f); // Match Bed3D::render_default's ground plane.
    }
    glGenVertexArrays(1, &_bedVao);
    glGenBuffers(1, &_bedVbo);
    glBindVertexArray(_bedVao);
    glBindBuffer(GL_ARRAY_BUFFER, _bedVbo);
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(vertices.size() * sizeof(float)), vertices.data(), GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
    glBindVertexArray(0);
    _bedVertexCount = (GLsizei)triangles.size();

    // Reuse the same Bed_2D grid clipping used by desktop PartPlate::calc_gridlines.
    const Slic3r::BoundingBox bedBounds = polygon.contour.bounding_box();
    const int stepMM = OrcaBedGridStep(bedBounds, Slic3r::scale_(1.0));
    const Slic3r::Vec2d machineOrigin(Slic3r::scale_(0.0), Slic3r::scale_(0.0));
    const auto grid = OrcaGenerateBedGrid(polygon, bedBounds, machineOrigin, Slic3r::scale_(stepMM), Slic3r::SCALED_EPSILON);
    std::vector<float> thinLines, boldLines;
    for (const auto& line : grid[0]) AppendBedPolyline(line, -0.26f, thinLines);
    for (const auto& line : grid[1]) AppendBedPolyline(line, -0.26f, boldLines);
    AppendBedContour(polygon.contour, -0.26f, thinLines);
    for (const auto& hole : polygon.holes) AppendBedContour(hole, -0.26f, thinLines);
    auto uploadLines = [](const std::vector<float>& data, GLuint& vao, GLuint& vbo, GLsizei& count) {
        if (data.empty()) return;
        glGenVertexArrays(1, &vao);
        glGenBuffers(1, &vbo);
        glBindVertexArray(vao);
        glBindBuffer(GL_ARRAY_BUFFER, vbo);
        glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(data.size() * sizeof(float)), data.data(), GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
        glBindVertexArray(0);
        count = (GLsizei)(data.size() / 3);
    };
    uploadLines(thinLines, _gridVao, _gridVbo, _gridVertexCount);
    uploadLines(boldLines, _boldGridVao, _boldGridVbo, _boldGridVertexCount);
}

- (void)renderBedWithView:(const libvgcode::Mat4x4&)view projection:(const libvgcode::Mat4x4&)projection
{
    [self ensureBedGeometry];
    if (_bedVertexCount == 0 || ![self ensureBedProgram]) return;
    glDepthMask(GL_FALSE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(_bedProgram);
    const GLint viewLocation = glGetUniformLocation(_bedProgram, "view_model_matrix");
    const GLint projectionLocation = glGetUniformLocation(_bedProgram, "projection_matrix");
    const GLint colorLocation = glGetUniformLocation(_bedProgram, "uniform_color");
    glUniformMatrix4fv(viewLocation, 1, GL_FALSE, view.data());
    glUniformMatrix4fv(projectionLocation, 1, GL_FALSE, projection.data());
    // Same default/dark bed colors and 0.8 tone adjustment as Orca Bed3D::render_default.
    const float red = (_isDarkAppearance ? 0.255f : 0.3255f) * 0.8f;
    const float green = (_isDarkAppearance ? 0.255f : 0.337f) * 0.8f;
    const float blue = (_isDarkAppearance ? 0.283f : 0.337f) * 0.8f;
    glUniform4f(colorLocation, red, green, blue, 1.0f);
    glBindVertexArray(_bedVao);
    glDrawArrays(GL_TRIANGLES, 0, _bedVertexCount);
    glBindVertexArray(0);
    // Desktop PartPlate::render_grid uses LINE_TOP(_DARK)_COLOR for the thin and bold grid passes.
    glDepthMask(GL_TRUE);
    const float gridRed = _isDarkAppearance ? 0.431f : 0.89f;
    const float gridGreen = _isDarkAppearance ? 0.431f : 0.89f;
    const float gridBlue = _isDarkAppearance ? 0.463f : 0.89f;
    glUniform4f(colorLocation, gridRed, gridGreen, gridBlue, 1.0f);
    glLineWidth(1.0f);
    if (_gridVertexCount > 0) {
        glBindVertexArray(_gridVao);
        glDrawArrays(GL_LINES, 0, _gridVertexCount);
    }
    if (_boldGridVertexCount > 0) {
        glBindVertexArray(_boldGridVao);
        glDrawArrays(GL_LINES, 0, _boldGridVertexCount);
    }
    glBindVertexArray(0);
    glUseProgram(0);
    glDisable(GL_BLEND);
    glDepthMask(GL_TRUE);
}

- (void)commonInit
{
    self.delegate = self;
    self.drawableColorFormat = GLKViewDrawableColorFormatRGBA8888;
    self.drawableDepthFormat = GLKViewDrawableDepthFormat24;
    self.drawableStencilFormat = GLKViewDrawableStencilFormat8;
    self.drawableMultisample = GLKViewDrawableMultisample4X;
    self.enableSetNeedsDisplay = YES;
    self.paused = YES;
    self.opaque = YES;
    self.backgroundColor = [UIColor colorWithRed:0.91 green:0.91 blue:0.91 alpha:1.0];
    _viewer = std::make_shared<libvgcode::Viewer>();
    _camera = std::make_unique<Slic3r::GUI::Camera>();

    UIPanGestureRecognizer *orbit = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleOrbit:)];
    orbit.minimumNumberOfTouches = 1;
    orbit.maximumNumberOfTouches = 1;
    orbit.delegate = self;
    [self addGestureRecognizer:orbit];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.minimumNumberOfTouches = 2;
    pan.maximumNumberOfTouches = 2;
    pan.delegate = self;
    [self addGestureRecognizer:pan];

    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handlePinch:)];
    pinch.delegate = self;
    [self addGestureRecognizer:pinch];
}

- (BOOL)makeViewerCurrent
{
    if (![EAGLContext setCurrentContext:self.context]) {
        self.loadError = @"Could not activate the iPad OpenGL ES context.";
        return NO;
    }
    [self bindDrawable];
    if (!_viewerInitialized) {
        const GLubyte *version = glGetString(GL_VERSION);
        if (version == nullptr) {
            self.loadError = @"The iPad OpenGL ES context did not return a version string.";
            return NO;
        }
        try {
            _viewer->init(reinterpret_cast<const char *>(version));
            _viewerInitialized = YES;
        } catch (const std::exception& error) {
            self.loadError = [NSString stringWithUTF8String:error.what()];
            return NO;
        }
    }
    return YES;
}

- (void)loadGCodeAtPath:(NSString *)path
            isBambuMachine:(BOOL)isBambuMachine
                completion:(OrcaPreviewLoadCompletion)completion
{
    if (![self makeViewerCurrent]) {
        if (completion) completion(NO, 0, self.loadError);
        return;
    }
    const NSUInteger generation = ++_loadGeneration;
    const std::string nativePath(path.fileSystemRepresentation ?: "");
    const std::shared_ptr<libvgcode::Viewer> viewer = _viewer;
    self.loadError = nil;

    // GCodeProcessor can take time on large files; keep file analysis off the UI thread.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        try {
            auto output = std::make_shared<OrcaPreview::GCodePreviewOutput>(
                OrcaPreview::GCodeProcessorSession::process_file(nativePath, *viewer, isBambuMachine));
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != self->_loadGeneration) return;
                if (![self makeViewerCurrent]) {
                    if (completion) completion(NO, 0, self.loadError);
                    return;
                }
                try {
                    if (output->printable_area_coordinates.size() >= 6) {
                        NSMutableArray<NSNumber *> *coordinates = [NSMutableArray arrayWithCapacity:output->printable_area_coordinates.size()];
                        for (double value : output->printable_area_coordinates) [coordinates addObject:@(value)];
                        [self setBedShapeCoordinates:coordinates];
                    }
                    self->_viewer->load(std::move(output->input));
                    self->_hasGCode = YES;
                    self.layerCount = self->_viewer->get_layers_count();
                    bool hasColorChanges = false;
                    for (uint8_t extruder : self->_viewer->get_used_extruders_ids()) {
                        if (self->_viewer->get_color_prints_count(extruder) > 0) { hasColorChanges = true; break; }
                    }
                    self.recommendedViewTypeIndex = (hasColorChanges || self->_viewer->get_used_extruders_count() > 1) ? 2 : 1;
                    self.estimatedTimeSeconds = self->_viewer->get_estimated_time();
                    [self resetCamera];
                    [self display];
                    if (completion) completion(YES, self.layerCount, nil);
                } catch (const std::exception& error) {
                    self.loadError = [NSString stringWithUTF8String:error.what()];
                    if (completion) completion(NO, 0, self.loadError);
                }
            });
        } catch (const std::exception& error) {
            NSString *message = [NSString stringWithUTF8String:error.what()];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != self->_loadGeneration) return;
                self.loadError = message;
                if (completion) completion(NO, 0, message);
            });
        }
    });
}

- (NSInteger)timeModeIndex
{
    return _viewerInitialized ? static_cast<NSInteger>(_viewer->get_time_mode()) : 0;
}

- (NSArray<NSNumber *> *)availableTimeModeIndices
{
    if (!_viewerInitialized || !_hasGCode) return @[];
    NSMutableArray<NSNumber *> *modes = [NSMutableArray array];
    for (const auto mode : _viewer->get_time_modes())
        [modes addObject:@(static_cast<NSInteger>(mode))];
    return modes;
}

- (void)setTimeModeIndex:(NSInteger)index
{
    if (!_viewerInitialized || !_hasGCode || index < 0 || index >= static_cast<NSInteger>(libvgcode::ETimeMode::COUNT)) return;
    const auto modes = _viewer->get_time_modes();
    const auto mode = static_cast<libvgcode::ETimeMode>(index);
    if (std::find(modes.begin(), modes.end(), mode) == modes.end()) return;
    if (![self makeViewerCurrent]) return;
    _viewer->set_time_mode(mode);
    self.estimatedTimeSeconds = _viewer->get_estimated_time();
    [self display];
}

- (void)setViewTypeIndex:(NSInteger)index
{
    if (!_viewerInitialized || index < 0 || index >= static_cast<NSInteger>(libvgcode::EViewType::COUNT)) return;
    if (![self makeViewerCurrent]) return;
    _viewer->set_view_type(static_cast<libvgcode::EViewType>(index));
    [self display];
}

- (void)setLayerRangeMinimum:(NSUInteger)minimum maximum:(NSUInteger)maximum
{
    if (!_viewerInitialized || !_hasGCode || self.layerCount == 0) return;
    if (![self makeViewerCurrent]) return;
    minimum = std::min(minimum, self.layerCount - 1);
    maximum = std::min(std::max(maximum, minimum), self.layerCount - 1);
    _viewer->set_layers_view_range(minimum, maximum);
    [self display];
}

- (NSUInteger)moveCount
{
    return (_viewerInitialized && _hasGCode) ? (NSUInteger)_viewer->get_vertices_count() : 0;
}

- (NSUInteger)visibleMoveMinimum
{
    if (!_viewerInitialized || !_hasGCode) return 0;
    return (NSUInteger)_viewer->get_view_visible_range()[0];
}

- (NSUInteger)visibleMoveMaximum
{
    if (!_viewerInitialized || !_hasGCode) return 0;
    return (NSUInteger)_viewer->get_view_visible_range()[1];
}

- (NSTimeInterval)currentElapsedSeconds
{
    if (!_viewerInitialized || !_hasGCode || _viewer->get_vertices_count() == 0) return 0.0;
    return _viewer->get_estimated_time_at(_viewer->get_current_vertex_id());
}

- (void)setMoveRangeMinimum:(NSUInteger)minimum maximum:(NSUInteger)maximum
{
    if (!_viewerInitialized || !_hasGCode || _viewer->get_vertices_count() == 0) return;
    if (![self makeViewerCurrent]) return;
    const auto enabled = _viewer->get_view_enabled_range();
    if (enabled[1] < enabled[0]) return;
    minimum = std::clamp((size_t)minimum, enabled[0], enabled[1]);
    maximum = std::clamp((size_t)maximum, minimum, enabled[1]);
    _viewer->set_view_visible_range(minimum, maximum);
    [self display];
}

- (NSDictionary<NSString *, NSNumber *> *)layerDetailsForIndex:(NSUInteger)index
{
    if (!_viewerInitialized || !_hasGCode || index >= _viewer->get_layers_count()) return @{};
    const auto layerTimes = _viewer->get_layers_estimated_times();
    const float layerTime = index < layerTimes.size() ? layerTimes[index] : 0.0f;
    return @{ @"z": @(_viewer->get_layer_z(index)), @"time": @(layerTime) };
}

- (void)setExtrusionRoleVisible:(BOOL)visible roleIndex:(NSUInteger)roleIndex
{
    if (!_viewerInitialized) return;
    const auto roles = _viewer->get_extrusion_roles();
    if (roleIndex >= roles.size()) return;
    if (![self makeViewerCurrent]) return;
    const auto role = roles[roleIndex];
    if (_viewer->is_extrusion_role_visible(role) != visible) _viewer->toggle_extrusion_role_visibility(role);
    [self display];
}

- (void)setOptionVisible:(BOOL)visible optionIndex:(NSUInteger)optionIndex
{
    if (!_viewerInitialized) return;
    const auto options = _viewer->get_options();
    if (optionIndex >= options.size()) return;
    if (![self makeViewerCurrent]) return;
    const auto option = options[optionIndex];
    if (_viewer->is_option_visible(option) != visible) _viewer->toggle_option_visibility(option);
    [self display];
}

- (BOOL)isTopLayerOnly
{
    return _viewerInitialized && _viewer->is_top_layer_only_view_range();
}

- (void)setTopLayerOnly:(BOOL)enabled
{
    if (!_viewerInitialized || ![self makeViewerCurrent]) return;
    if (_viewer->is_top_layer_only_view_range() != enabled) _viewer->toggle_top_layer_only_view_range();
    [self display];
}

- (BOOL)isDimPreviousLayers
{
    return _viewerInitialized && _viewer->is_dim_previous_layers();
}

- (void)setDimPreviousLayers:(BOOL)enabled
{
    if (!_viewerInitialized || ![self makeViewerCurrent]) return;
    _viewer->set_dim_previous_layers(enabled);
    [self display];
}

- (float)dimPreviousLayersBrightness
{
    return _viewerInitialized ? _viewer->get_dim_previous_layers_brightness() : 0.4f;
}

- (void)setDimPreviousLayersBrightness:(float)brightness
{
    if (!_viewerInitialized || ![self makeViewerCurrent]) return;
    const float clamped = std::clamp(brightness, 0.0f, 0.99f);
    if (std::abs(_viewer->get_dim_previous_layers_brightness() - clamped) < 0.0001f) return;
    _viewer->set_dim_previous_layers_brightness(clamped);
    [self display];
}

- (BOOL)isTranslucentFilaments
{
    return _viewerInitialized && _viewer->is_translucent_filaments();
}

- (void)setTranslucentFilaments:(BOOL)enabled
{
    if (!_viewerInitialized || ![self makeViewerCurrent]) return;
    _viewer->set_translucent_filaments(enabled);
    [self display];
}

- (void)setRealisticView:(BOOL)enabled
{
    if (_realisticViewEnabled == enabled) return;
    _realisticViewEnabled = enabled;
    [self display];
}

- (BOOL)renderOrcaShadowMap
{
    if (!_realisticViewEnabled || !_viewerInitialized || !_hasGCode || _bedPoints.size() < 3) {
        _shadowMapValid = NO;
        return NO;
    }

    // Port of GLCanvas3D::_render_shadows for the G-code caster path.
    const auto bounds = _viewer->get_bounding_box();
    Slic3r::BoundingBoxf3 objectBounds;
    objectBounds.merge(Slic3r::Vec3f(bounds[0][0], bounds[0][1], bounds[0][2]));
    objectBounds.merge(Slic3r::Vec3f(bounds[1][0], bounds[1][1], bounds[1][2]));

    double plateMinX = std::numeric_limits<double>::max();
    double plateMinY = std::numeric_limits<double>::max();
    double plateMaxX = -std::numeric_limits<double>::max();
    double plateMaxY = -std::numeric_limits<double>::max();
    for (const auto& point : _bedPoints) {
        plateMinX = std::min(plateMinX, point.x());
        plateMinY = std::min(plateMinY, point.y());
        plateMaxX = std::max(plateMaxX, point.x());
        plateMaxY = std::max(plateMaxY, point.y());
    }

    const Slic3r::Vec3d lightDirEye = Slic3r::Vec3d(-0.4574957, 0.4574957, 0.7624929).normalized();
    const Slic3r::Matrix3d viewRotation = _camera->get_view_matrix().matrix().block<3, 3>(0, 0);
    const Slic3r::Vec3d dirToLight = (viewRotation.transpose() * lightDirEye).normalized();
    const Slic3r::Vec3d up = std::abs(dirToLight.z()) > 0.99 ? Slic3r::Vec3d::UnitY() : Slic3r::Vec3d::UnitZ();
    const Slic3r::Vec3d zAxis = dirToLight;
    const Slic3r::Vec3d xAxis = up.cross(zAxis).normalized();
    const Slic3r::Vec3d yAxis = zAxis.cross(xAxis).normalized();

    Slic3r::Vec3d lightMin = Slic3r::Vec3d::Constant(std::numeric_limits<double>::max());
    Slic3r::Vec3d lightMax = Slic3r::Vec3d::Constant(-std::numeric_limits<double>::max());
    auto enclose = [&](const Slic3r::Vec3d& point) {
        const Slic3r::Vec3d lightPoint(xAxis.dot(point), yAxis.dot(point), zAxis.dot(point));
        lightMin = lightMin.cwiseMin(lightPoint);
        lightMax = lightMax.cwiseMax(lightPoint);
    };
    const Slic3r::Vec3d rayDirection = -dirToLight;
    for (int i = 0; i < 8; ++i) {
        const Slic3r::Vec3d corner(
            (i & 1) ? objectBounds.max.x() : objectBounds.min.x(),
            (i & 2) ? objectBounds.max.y() : objectBounds.min.y(),
            (i & 4) ? objectBounds.max.z() : objectBounds.min.z());
        enclose(corner);
        if (rayDirection.z() < -1e-6) {
            const double t = -corner.z() / rayDirection.z();
            Slic3r::Vec3d shadow = corner + t * rayDirection;
            shadow.x() = std::min(std::max(shadow.x(), plateMinX), plateMaxX);
            shadow.y() = std::min(std::max(shadow.y(), plateMinY), plateMaxY);
            shadow.z() = 0.0;
            enclose(shadow);
        }
    }

    const double range = lightMax.z() - lightMin.z();
    const double margin = std::max(1.0, 0.05 * range);
    const double centerX = 0.5 * (lightMin.x() + lightMax.x());
    const double centerY = 0.5 * (lightMin.y() + lightMax.y());
    const Slic3r::Vec3d eye = xAxis * centerX + yAxis * centerY + zAxis * (lightMax.z() + margin);

    Eigen::Matrix4d lightViewMatrix = Eigen::Matrix4d::Identity();
    lightViewMatrix.block<1, 3>(0, 0) = xAxis.transpose();
    lightViewMatrix.block<1, 3>(1, 0) = yAxis.transpose();
    lightViewMatrix.block<1, 3>(2, 0) = zAxis.transpose();
    lightViewMatrix(0, 3) = -xAxis.dot(eye);
    lightViewMatrix(1, 3) = -yAxis.dot(eye);
    lightViewMatrix(2, 3) = -zAxis.dot(eye);

    const double halfX = std::max(0.5 * (lightMax.x() - lightMin.x()), 1.0) * 1.02;
    const double halfY = std::max(0.5 * (lightMax.y() - lightMin.y()), 1.0) * 1.02;
    const double nearZ = margin * 0.5;
    const double farZ = range + margin * 1.5;
    Eigen::Matrix4d lightProjectionMatrix = Eigen::Matrix4d::Identity();
    lightProjectionMatrix(0, 0) = 1.0 / halfX;
    lightProjectionMatrix(1, 1) = 1.0 / halfY;
    lightProjectionMatrix(2, 2) = -2.0 / (farZ - nearZ);
    lightProjectionMatrix(2, 3) = -(farZ + nearZ) / (farZ - nearZ);

    const Slic3r::Transform3d lightView(lightViewMatrix);
    const Slic3r::Transform3d lightProjection(lightProjectionMatrix);
    _shadowLightViewProjection = Slic3r::Transform3d(lightProjectionMatrix * lightViewMatrix);

    const GLsizei size = 2048;
    if (_shadowMapTexture == 0) {
        glGenTextures(1, &_shadowMapTexture);
        glBindTexture(GL_TEXTURE_2D, _shadowMapTexture);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        // OpenGL ES has no CLAMP_TO_BORDER; use its supported edge mode.
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        _shadowMapSize = 0;
    }
    if (_shadowMapSize != size) {
        glBindTexture(GL_TEXTURE_2D, _shadowMapTexture);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, size, size, 0, GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, nullptr);
        _shadowMapSize = size;
    }
    if (_shadowMapFramebuffer == 0) glGenFramebuffers(1, &_shadowMapFramebuffer);

    GLint previousViewport[4] = {0, 0, 0, 0};
    GLint previousFramebuffer = 0;
    GLboolean previousColorMask[4] = {GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE};
    GLboolean previousDepthMask = GL_TRUE;
    const GLboolean previousCull = glIsEnabled(GL_CULL_FACE);
    const GLboolean previousPolygonOffset = glIsEnabled(GL_POLYGON_OFFSET_FILL);
    GLint previousDepthFunction = GL_LESS;
    glGetIntegerv(GL_VIEWPORT, previousViewport);
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &previousFramebuffer);
    glGetBooleanv(GL_COLOR_WRITEMASK, previousColorMask);
    glGetBooleanv(GL_DEPTH_WRITEMASK, &previousDepthMask);
    glGetIntegerv(GL_DEPTH_FUNC, &previousDepthFunction);

    glBindFramebuffer(GL_FRAMEBUFFER, _shadowMapFramebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, _shadowMapTexture, 0);
    const GLenum noColorBuffer = GL_NONE;
    glDrawBuffers(1, &noColorBuffer);
    glReadBuffer(GL_NONE);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(previousFramebuffer));
        glViewport(previousViewport[0], previousViewport[1], previousViewport[2], previousViewport[3]);
        _shadowMapValid = NO;
        return NO;
    }

    glViewport(0, 0, size, size);
    glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
    glEnable(GL_DEPTH_TEST);
    glDepthMask(GL_TRUE);
    glDepthFunc(GL_LESS);
    glEnable(GL_POLYGON_OFFSET_FILL);
    glPolygonOffset(4.0f, 4.0f);
    glDisable(GL_CULL_FACE);
    glClear(GL_DEPTH_BUFFER_BIT);

    const libvgcode::Vec3 lightPosition{
        static_cast<float>(eye.x()), static_cast<float>(eye.y()), static_cast<float>(eye.z())
    };
    _viewer->render_shadow_casters(Matrix(lightView), Matrix(lightProjection), lightPosition);

    glDisable(GL_POLYGON_OFFSET_FILL);
    if (previousPolygonOffset) glEnable(GL_POLYGON_OFFSET_FILL);
    glColorMask(previousColorMask[0], previousColorMask[1], previousColorMask[2], previousColorMask[3]);
    if (previousCull) glEnable(GL_CULL_FACE); else glDisable(GL_CULL_FACE);
    glDepthFunc(previousDepthFunction);
    glDepthMask(previousDepthMask);
    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(previousFramebuffer));
    glViewport(previousViewport[0], previousViewport[1], previousViewport[2], previousViewport[3]);
    _shadowMapValid = YES;
    return YES;
}

- (NSArray<NSDictionary<NSString *, id> *> *)legendItems
{
    if (!_viewerInitialized || !_hasGCode) return @[];
    NSMutableArray *items = [NSMutableArray array];
    const auto viewType = _viewer->get_view_type();

    if (viewType == libvgcode::EViewType::Summary) {
        const auto bounds = _viewer->get_bounding_box();
        const float width = bounds[1][0] - bounds[0][0];
        const float depth = bounds[1][1] - bounds[0][1];
        const float height = bounds[1][2] - bounds[0][2];
        [items addObject:@{ @"title": [NSString stringWithFormat:@"Estimated time · %@", FormatSeconds(_viewer->get_estimated_time())], @"kind": @"info" }];
        [items addObject:@{ @"title": [NSString stringWithFormat:@"Layers · %zu", _viewer->get_layers_count()], @"kind": @"info" }];
        [items addObject:@{ @"title": [NSString stringWithFormat:@"Size · %.1f × %.1f × %.1f mm", width, depth, height], @"kind": @"info" }];
        [items addObject:@{ @"title": [NSString stringWithFormat:@"Extruders · %zu", _viewer->get_used_extruders_count()], @"kind": @"info" }];
        return items;
    }

    if (viewType == libvgcode::EViewType::FeatureType) {
        const auto roles = _viewer->get_extrusion_roles();
        for (NSUInteger i = 0; i < roles.size(); ++i) {
            const auto role = roles[i];
            const auto color = _viewer->get_extrusion_role_color(role);
            [items addObject:@{
                @"title": RoleName(role), @"index": @(i),
                @"visible": @(_viewer->is_extrusion_role_visible(role)),
                @"red": @(color[0] / 255.0), @"green": @(color[1] / 255.0), @"blue": @(color[2] / 255.0),
                @"kind": @"role"
            }];
        }
    } else if (viewType == libvgcode::EViewType::Tool || viewType == libvgcode::EViewType::ColorPrint) {
        const auto& palette = (viewType == libvgcode::EViewType::Tool) ? _viewer->get_tool_colors() : _viewer->get_color_print_colors();
        for (NSUInteger i = 0; i < palette.size(); ++i) {
            const auto& color = palette[i];
            [items addObject:@{
                @"title": [NSString stringWithFormat:@"%@ %lu", viewType == libvgcode::EViewType::Tool ? @"Tool" : @"Color", (unsigned long)(i + 1)],
                @"red": @(color[0] / 255.0), @"green": @(color[1] / 255.0), @"blue": @(color[2] / 255.0),
                @"kind": @"palette"
            }];
        }
    } else {
        const auto& colorRange = _viewer->get_color_range(viewType);
        const auto values = colorRange.get_values();
        const auto range = colorRange.get_range();
        std::vector<float> legendValues = values;
        if (legendValues.empty() && std::isfinite(range[0]) && std::isfinite(range[1])) {
            legendValues.push_back(range[0]);
            if (range[1] != range[0]) legendValues.push_back(range[1]);
        }
        const char *unit = ViewTypeUnit(viewType);
        for (float value : legendValues) {
            const auto color = colorRange.get_color_at(value);
            std::ostringstream label;
            label << std::fixed << std::setprecision(2) << value << unit;
            [items addObject:@{
                @"title": [NSString stringWithUTF8String:label.str().c_str()],
                @"red": @(color[0] / 255.0), @"green": @(color[1] / 255.0), @"blue": @(color[2] / 255.0),
                @"kind": @"range"
            }];
        }
    }

    const auto options = _viewer->get_options();
    for (NSUInteger i = 0; i < options.size(); ++i) {
        const auto option = options[i];
        const auto color = _viewer->get_option_color(option);
        [items addObject:@{
            @"title": OptionName(option), @"index": @(i),
            @"visible": @(_viewer->is_option_visible(option)),
            @"red": @(color[0] / 255.0), @"green": @(color[1] / 255.0), @"blue": @(color[2] / 255.0),
            @"kind": @"option"
        }];
    }
    return items;
}

- (void)setCameraViewIndex:(NSInteger)index
{
    if (!_viewerInitialized || !_hasGCode || index < 0 || index > static_cast<NSInteger>(Slic3r::GUI::Camera::ViewAngleType::Top_Plate)) return;
    _camera->select_view(static_cast<Slic3r::GUI::Camera::ViewAngleType>(index));
    _camera->zoom_to_box(_cameraBounds);
    [self display];
}

- (void)fitCamera
{
    if (!_viewerInitialized || !_hasGCode) return;
    _camera->zoom_to_box(_cameraBounds);
    [self display];
}

- (void)resetCamera
{
    if (!_viewerInitialized || !_hasGCode) return;
    const auto bounds = _viewer->get_bounding_box();
    _cameraBounds.reset();
    _cameraBounds.merge(Slic3r::Vec3f(bounds[0][0], bounds[0][1], bounds[0][2]));
    _cameraBounds.merge(Slic3r::Vec3f(bounds[1][0], bounds[1][1], bounds[1][2]));
    // Orca frames the active build volume with the toolpath, not the toolpath in isolation.
    for (const auto& point : _bedPoints)
        _cameraBounds.merge(Slic3r::Vec3f(static_cast<float>(point.x()), static_cast<float>(point.y()), -0.03f));
    _camera->set_scene_box(_cameraBounds);
    _camera->set_viewport(0, 0, (unsigned int)self.drawableWidth, (unsigned int)self.drawableHeight);
    _camera->select_view(Slic3r::GUI::Camera::ViewAngleType::Iso);
    _camera->zoom_to_box(_cameraBounds);
    [self display];
}

- (void)glkView:(GLKView *)view drawInRect:(CGRect)rect
{
    if (![self makeViewerCurrent]) return;
    glViewport(0, 0, (GLsizei)self.drawableWidth, (GLsizei)self.drawableHeight);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    if (_isDarkAppearance) glClearColor(62.0f / 255.0f, 62.0f / 255.0f, 69.0f / 255.0f, 1.0f);
    else glClearColor(232.0f / 255.0f, 232.0f / 255.0f, 232.0f / 255.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
    if (!_hasGCode || self.drawableHeight == 0) return;

    _camera->set_viewport(0, 0, (unsigned int)self.drawableWidth, (unsigned int)self.drawableHeight);
    _camera->apply_viewport();
    _camera->apply_projection(_cameraBounds);
    const auto view = Matrix(_camera->get_view_matrix());
    const auto projection = Matrix(_camera->get_projection_matrix());
    [self renderBedWithView:view projection:projection];
    const BOOL shadowReady = [self renderOrcaShadowMap];
    if (shadowReady) {
        glActiveTexture(GL_TEXTURE4);
        glBindTexture(GL_TEXTURE_2D, _shadowMapTexture);
        glActiveTexture(GL_TEXTURE0);
        _viewer->set_shadow_map(4, Matrix(_shadowLightViewProjection), 0.35f, 1.0f / static_cast<float>(_shadowMapSize));
    } else {
        _viewer->set_shadow_map(4, Matrix(Slic3r::Transform3d::Identity()), 0.0f, 0.0f);
    }
    _viewer->set_tone(shadowReady ? 1.1f : 1.0f, 1.15f);
    _viewer->set_light_top_dir(libvgcode::Vec3{-0.4574957f, 0.4574957f, 0.7624929f});
    _viewer->set_gloss(_realisticViewEnabled);
    _viewer->render(view, projection);
    if (_viewer->has_translucent_toolpaths()) _viewer->render_translucent(view, projection);
    if (shadowReady) {
        glActiveTexture(GL_TEXTURE4);
        glBindTexture(GL_TEXTURE_2D, 0);
        glActiveTexture(GL_TEXTURE0);
    }
}

- (void)handleOrbit:(UIPanGestureRecognizer *)gesture
{
    if (gesture.state == UIGestureRecognizerStateChanged) {
        const CGPoint delta = [gesture translationInView:self];
        _camera->rotate_on_sphere(-static_cast<double>(delta.x) * 0.008,
                                  static_cast<double>(delta.y) * 0.008, true);
        [gesture setTranslation:CGPointZero inView:self];
        [self display];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture
{
    if (gesture.state == UIGestureRecognizerStateChanged && self.bounds.size.height > 0) {
        const CGPoint delta = [gesture translationInView:self];
        const double scale = _camera->get_distance() / (double)self.bounds.size.height;
        const Slic3r::Vec3d displacement =
            -static_cast<double>(delta.x) * scale * _camera->get_dir_right() +
             static_cast<double>(delta.y) * scale * _camera->get_dir_up();
        _camera->translate(displacement);
        [gesture setTranslation:CGPointZero inView:self];
        [self display];
    }
}

- (void)handlePinch:(UIPinchGestureRecognizer *)gesture
{
    if (gesture.state == UIGestureRecognizerStateChanged) {
        _camera->set_zoom(_camera->get_zoom() * static_cast<double>(gesture.scale));
        gesture.scale = 1.0;
        [self display];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
    return YES;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [self display];
}

- (void)dealloc
{
    if (_viewerInitialized && [EAGLContext setCurrentContext:self.context]) {
        _viewer->shutdown();
        if (_bedProgram != 0) glDeleteProgram(_bedProgram);
        if (_bedVao != 0) glDeleteVertexArrays(1, &_bedVao);
        if (_bedVbo != 0) glDeleteBuffers(1, &_bedVbo);
        if (_gridVao != 0) glDeleteVertexArrays(1, &_gridVao);
        if (_gridVbo != 0) glDeleteBuffers(1, &_gridVbo);
        if (_boldGridVao != 0) glDeleteVertexArrays(1, &_boldGridVao);
        if (_boldGridVbo != 0) glDeleteBuffers(1, &_boldGridVbo);
        if (_shadowMapTexture != 0) glDeleteTextures(1, &_shadowMapTexture);
        if (_shadowMapFramebuffer != 0) glDeleteFramebuffers(1, &_shadowMapFramebuffer);
    }
    if ([EAGLContext currentContext] == self.context) [EAGLContext setCurrentContext:nil];
}

@end