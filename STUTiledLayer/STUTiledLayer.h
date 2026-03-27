// Copyright 2018 Stephan Tolksdorf

#import <STUTiledLayer/STUDefines.h>
#import <STUTiledLayer/STUImageUtils.h>
#import <STUTiledLayer/STUCancellationFlag.h>
#import <STUTiledLayer/STULayerWithNullDefaultActions.h>

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

typedef void (^ STUTileDrawingBlock)(CGContextRef context, CGRect rect,
                                          const STUCancellationFlag *cancellationFlag);

/// Controls how tile sizes are determined.
typedef NS_ENUM(uint8_t, STUTileSizeMode) {
  /// Automatically calculated based on screen size (default). Produces wide tiles optimized for
  /// vertical scrolling.
  STUTileSizeModeAutomatic = 0,
  /// Fixed square tiles of 128×128 points.
  STUTileSizeModeSmall,
  /// Fixed square tiles of 256×256 points.
  STUTileSizeModeMedium,
  /// Fixed square tiles of 512×512 points.
  STUTileSizeModeLarge,
  /// User-specified tile size via the @c customTileSize property.
  STUTileSizeModeCustom
} NS_SWIFT_NAME(STUTiledLayer.TileSizeMode);

/// Displays synchronously, prerenders asynchronously and uses larger tile sizes than CATiledLayer.
STU_EXPORT
@interface STUTiledLayer : STULayerWithNullDefaultActions

@property (nonatomic, nullable) STUTileDrawingBlock drawingBlock;

@property (nonatomic) STUPredefinedCGImageFormat imageFormat;

/// Controls how tile sizes are determined. Default is @c STUTileSizeModeAutomatic.
@property (nonatomic) STUTileSizeMode tileSizeMode;

/// The custom tile size in points. Only used when @c tileSizeMode is @c STUTileSizeModeCustom.
/// Each dimension is clamped to the range [32, 1024].
@property (nonatomic) CGSize customTileSize;

/// Invalidates all tile caches and triggers a full redraw.
/// Unlike re-assigning drawingBlock, this preserves the current block.
- (void)setNeedsRedraw;

/// Invalidates only the tiles overlapping the given rect (in the layer's coordinate space)
/// and triggers a redraw of those tiles.
- (void)setNeedsRedrawInRect:(CGRect)rect;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
