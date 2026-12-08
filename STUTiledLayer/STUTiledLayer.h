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

/// Draws the content of @c rect into @c context.
///
/// @c rect is in points, in the layer's coordinate space with the origin at the top left. The
/// context is set up for that coordinate space and limited to @c rect: only the area inside it
/// needs to be drawn, and drawing outside it has no effect. @c rect may cover a whole tile or
/// only part of one, for example after @c setNeedsRedrawInRect:.
///
/// The block is called on several threads, possibly at the same time for different rects, so it
/// must be thread-safe. During long drawing, check @c cancellationFlag to abandon stale work.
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

/// Redraws the content inside the given rect (in points, in the drawing block's coordinate space
/// with the origin at the top left).
///
/// The rect is rounded out to whole pixels; include every area whose appearance changed, such as
/// strokes and antialiased edges. Tiles in the visible area keep their cached pixels outside the
/// rect, and the drawing block is called only for the part of the rect inside each tile. Separate
/// rects invalidated in one tile before the next display are drawn separately; overlapping or
/// touching rects, and more than four separate ones, are combined into the smallest rect
/// containing them. A tile is drawn again as a whole when its stale area covers at least half of
/// it. Other cached tiles overlapping the rect are discarded and drawn again when they are needed.
- (void)setNeedsRedrawInRect:(CGRect)rect;

/// Moves cached content from sourceRectangle by offset, redrawing uncovered or uncached tiles.
/// Coordinates are in points in the drawing block's coordinate space (origin at the top left).
/// Update the drawing data and any bounds size change before calling, without displaying in between.
/// Content outside the source and destination must be unchanged; invalidate other edits separately.
/// Pixel-aligned moves reuse bitmaps. Fractional-pixel moves redraw the affected tiles instead.
/// Like other layer mutations, call on the main thread, never from the drawing block.
- (void)moveContentsInRect:(CGRect)sourceRectangle byOffset:(CGSize)offset
    NS_SWIFT_NAME(moveContents(in:by:));

@end

STU_ASSUME_NONNULL_AND_STRONG_END
