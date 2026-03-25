// Copyright 2018 Stephan Tolksdorf

#import <STUTiledLayer/STUDefines.h>
#import <STUTiledLayer/STUImageUtils.h>
#import <STUTiledLayer/STUCancellationFlag.h>
#import <STUTiledLayer/STULayerWithNullDefaultActions.h>

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

typedef void (^ STUTileDrawingBlock)(CGContextRef context, CGRect rect,
                                          const STUCancellationFlag *cancellationFlag);

/// Displays synchronously, prerenders asynchronously and uses larger tile sizes than CATiledLayer.
STU_EXPORT
@interface STUTiledLayer : STULayerWithNullDefaultActions

@property (nonatomic, nullable) STUTileDrawingBlock drawingBlock;

@property (nonatomic) STUPredefinedCGImageFormat imageFormat;

/// Invalidates all tile caches and triggers a full redraw.
/// Unlike re-assigning drawingBlock, this preserves the current block.
- (void)setNeedsRedraw;

/// Invalidates only the tiles overlapping the given rect (in the layer's coordinate space)
/// and triggers a redraw of those tiles.
- (void)setNeedsRedrawInRect:(CGRect)rect;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
