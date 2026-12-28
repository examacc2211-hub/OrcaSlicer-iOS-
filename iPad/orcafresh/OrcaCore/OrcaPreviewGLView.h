// iPad presentation bridge for OrcaSlicer's original libvgcode renderer.
// Rendering and G-code interpretation remain in the upstream C++ implementation.
#import <GLKit/GLKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^OrcaPreviewLoadCompletion)(BOOL success, NSUInteger layerCount, NSString * _Nullable errorMessage);

@interface OrcaPreviewGLView : GLKView <GLKViewDelegate>

@property (nonatomic, readonly) NSUInteger layerCount;
@property (nonatomic, readonly) NSInteger recommendedViewTypeIndex;
@property (nonatomic, readonly) NSTimeInterval estimatedTimeSeconds;
@property (nonatomic, readonly) NSTimeInterval currentElapsedSeconds;
@property (nonatomic, readonly) NSUInteger moveCount;
@property (nonatomic, readonly) NSUInteger visibleMoveMinimum;
@property (nonatomic, readonly) NSUInteger visibleMoveMaximum;
@property (nonatomic, readonly) NSInteger timeModeIndex;
@property (nonatomic, copy, readonly, nullable) NSString *loadError;

- (void)loadGCodeAtPath:(NSString *)path
            isBambuMachine:(BOOL)isBambuMachine
                completion:(nullable OrcaPreviewLoadCompletion)completion
    NS_SWIFT_NAME(loadGCode(atPath:isBambuMachine:completion:));
- (void)setViewTypeIndex:(NSInteger)index;
- (NSArray<NSNumber *> *)availableTimeModeIndices;
- (void)setTimeModeIndex:(NSInteger)index;
- (void)setLayerRangeMinimum:(NSUInteger)minimum maximum:(NSUInteger)maximum;
- (NSDictionary<NSString *, NSNumber *> *)layerDetailsForIndex:(NSUInteger)index NS_SWIFT_NAME(layerDetails(for:));
- (void)setMoveRangeMinimum:(NSUInteger)minimum maximum:(NSUInteger)maximum;
- (void)setExtrusionRoleVisible:(BOOL)visible roleIndex:(NSUInteger)roleIndex;
- (void)setOptionVisible:(BOOL)visible optionIndex:(NSUInteger)optionIndex;
- (NSArray<NSDictionary<NSString *, id> *> *)legendItems;
- (void)resetCamera;
- (void)setCameraViewIndex:(NSInteger)index;
- (void)fitCamera;
- (void)setBedShapeCoordinates:(NSArray<NSNumber *> *)coordinates;
- (void)setDarkAppearance:(BOOL)isDark;
@property (nonatomic, readonly, getter=isTopLayerOnly) BOOL topLayerOnly;
- (void)setTopLayerOnly:(BOOL)enabled;
@property (nonatomic, readonly, getter=isDimPreviousLayers) BOOL dimPreviousLayers;
- (void)setDimPreviousLayers:(BOOL)enabled;
@property (nonatomic, readonly) float dimPreviousLayersBrightness;
- (void)setDimPreviousLayersBrightness:(float)brightness;
@property (nonatomic, readonly, getter=isTranslucentFilaments) BOOL translucentFilaments;
- (void)setTranslucentFilaments:(BOOL)enabled;
- (void)setRealisticView:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END