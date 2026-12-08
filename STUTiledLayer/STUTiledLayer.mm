// Copyright 2018 Stephan Tolksdorf
// Copyright 2025-2026 Mx-Iris

#import "STUTiledLayer.h"

#import "stu/CancellationFlag.hpp"
#import "stu/CoreAnimationUtils.hpp"
#import "stu/InputClamping.hpp"
#import "stu/LayerVisibleBoundsObserver.hpp"
#import "stu/Once.hpp"
#import "stu/PurgeableImage.hpp"
#import "stu/Rect.hpp"

#import "stu/Vector.hpp"
#import "stu/UniquePtr.hpp"

#include <atomic>
#include <cmath>

#include "stu/DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"
#import "STUScreen.h"
#if TARGET_OS_OSX
#import "stu/STUMemoryPressureMonitor.h"
#endif
@interface STUTileLayer : STULayerWithNullDefaultActions
@end
@implementation STUTileLayer
@end

@interface STUTiledLayer ()
/// Called on the main queue after a prerender task has finished.
- (void)stu_prerenderTaskDidFinish;
@end

namespace stu_label {

/// An owning STUTileLayer pointer.
class SpareTileLayer {
  UInt taggedPointer_;
public:
  explicit SpareTileLayer(STUTileLayer* layer, bool hasSuperlayer) {
    taggedPointer_ = reinterpret_cast<UInt>((__bridge_retained void*)layer);
    STU_DEBUG_ASSERT(!(taggedPointer_ & 1) && (taggedPointer_ || !hasSuperlayer));
    taggedPointer_ |= hasSuperlayer;
  }

  Unretained<STUTileLayer* __nullable> layer() const {
    return (__bridge STUTileLayer*)reinterpret_cast<void*>(taggedPointer_ & ~UInt{1});
  }

  bool hasSuperlayer() const { return taggedPointer_ & 1; }

  void removeFromSuperlayer() {
    [layer().unretained removeFromSuperlayer];
    taggedPointer_ = taggedPointer_ & ~UInt{1};
  }

private:
  void destroy() {
    if (void* const layer = (__bridge void*)this->layer().unretained) {
      discard((__bridge_transfer CALayer*)layer);
    }
  }

public:
  SpareTileLayer(SpareTileLayer&& other) noexcept
  : taggedPointer_{std::exchange(other.taggedPointer_, 0)}
  {}

  SpareTileLayer& operator=(SpareTileLayer&& other) noexcept {
    if (this != &other) {
      destroy();
      taggedPointer_ = std::exchange(other.taggedPointer_, 0);
    }
    return *this;
  }

  ~SpareTileLayer() {
    destroy();
  }
};

} // namespace stu_label

template <> struct stu::IsBitwiseMovable<stu_label::SpareTileLayer> : True {};

namespace stu_label {

#ifndef STU_TRACE_TILED_LAYER
  #define STU_TRACE_TILED_LAYER 0
#endif

#if STU_TRACE_TILED_LAYER
  #define STU_TRACE(string, ...) printf(string "\n", ##__VA_ARGS__)
  #define STU_TRACE_IF(condition, string, ...) (condition ? STU_TRACE(string, ##__VA_ARGS__) : 0)
#else
  #define STU_TRACE(string, ...)
  #define STU_TRACE_IF(condition, string, ...)
#endif

/// Must be zero-initialized.
class TiledLayer {
  using SInt = Int32;
  class Tile;
public:
  using DrawingBlock = void (^)(CGContext* __nonnull, CGRect, const STUCancellationFlag*);

  void init(STUTiledLayer* __unsafe_unretained thisSelf) {
    self = thisSelf;
    registerTiledLayer(*this);
    visibleBoundsObserver_.setLayer(self);
    visibleBoundsObserver_.setOnVisibleBoundsMayHaveChangedCallback(^() {
                             this->setNeedsLayout();
                           });
  }

  // The following public methods can be safely called before init

  DrawingBlock drawingBlock() const { return drawingBlock_; }

  void setDrawingBlock(DrawingBlock drawingBlock) {
    if (drawingBlock_ == drawingBlock) return;
    checkNotDisplaying();
    drawingBlock_ = drawingBlock;
    removeAllTiles();
    setNeedsLayout();
  }

  STUPredefinedCGImageFormat imageFormat() const { return imageFormat_; }

  void setImageFormat(STUPredefinedCGImageFormat imageFormat) {
    if (imageFormat_ == imageFormat) return;
    checkNotDisplaying();
    imageFormat_ = imageFormat;
    removeAllTiles();
    setNeedsLayout();
  }

  STUTileSizeMode tileSizeMode() const { return tileSizeMode_; }

  void setTileSizeMode(STUTileSizeMode mode) {
    if (tileSizeMode_ == mode) return;
    checkNotDisplaying();
    tileSizeMode_ = mode;
    resizeTiles(size_);
    setNeedsLayout();
  }

  CGSize customTileSize() const { return customTileSize_; }

  void setCustomTileSize(CGSize size) {
    if (CGSizeEqualToSize(customTileSize_, size)) return;
    checkNotDisplaying();
    customTileSize_ = size;
    if (tileSizeMode_ == STUTileSizeModeCustom) {
      resizeTiles(size_);
      setNeedsLayout();
    }
  }

  void setContentsScale(CGFloat contentsScale) {
    if (contentsScale_ == contentsScale) return;
    checkNotDisplaying();
    contentsScale_ = contentsScale;
    contentsScaleChanged_ = true;
    setNeedsLayout();
  }

  void setSize(CGSize size) {
    size = CGSize{max(0.f, size.width), max(0.f, size.height)};
    if (layerSize_ == size) return;
    layerSize_ = size;
    sizeChanged_ = true;
    setNeedsLayout();
  }

private:
  void setNeedsLayout() {
    if (needsLayout_) return;
    setNeedsDisplay_slowPath();
  }
  STU_NO_INLINE
  void setNeedsDisplay_slowPath() {
    needsLayout_ = true;
    [self setNeedsLayout];
  }

  void setNeedsDisplay() {
    if (needsDisplay_) return;
    needsDisplay_ = true;
    [self setNeedsDisplay];
  }

public:
  void layout(bool layoutEvenWithoutScreen = false) {
    checkNotDisplaying();
    needsLayout_ = false;

    if (STUScreen* const screen = visibleBoundsObserver_.screen()) {
      screenScale_ = screen.scale;
    } else if (layoutEvenWithoutScreen) {
      screenScale_ = stu_mainScreenScale();
    } else {
      // Let's wait until the layer has a window and actually needs to be displayed before we update
      // the tiles.
      screenScale_ = 0;
      setNeedsDisplay();
      return;
    }
    if (!(screenScale_ > 0)) {
      screenScale_ = 1;
    }

#if TARGET_OS_OSX
    // Flipping the layer geometry under an unflipped host view gives the layer an upper-left
    // origin. Core Animation applies the flag when converting into this layer, so the visible
    // bounds computed below are already in that coordinate system and need no extra flip.
    {
      const bool hostViewFlipped = visibleBoundsObserver_.isHostViewFlipped();
      if (isHostViewFlipped_ != hostViewFlipped) {
        isHostViewFlipped_ = hostViewFlipped;
        [self setGeometryFlipped:!hostViewFlipped];
        removeAllTiles();
      }
    }
#endif

    const auto oldSize = size_;
    if (updateSizeAndVisibleBounds()) {
      resizeTiles(oldSize);
    }
    if (!drawingBlock_ || tileSize_.width == 0 || tileSize_.height == 0) {
      removeSpareLayersFromSuperLayer();
      return;
    }
    const Rect<SInt> tileRect = visibleTilesRectMultiple(5, true);
    if (tileRect != tileRect_) {
      setTileRect(tileRect);
    }
    if (tileRect.isEmpty()) {
      removeSpareLayersFromSuperLayer();
      return;
    }

    const Rect<SInt> visibleTileRect = tileRectOverlappingNonNegativeBounds(
                                         visibleBounds_.clampedTo({{}, size_}), tileSize_);
    const Rect<SInt> prerenderTileRect = visibleTilesRectMultiple(2, false);
    const Rect<SInt> keepLayerTileRect = visibleTilesRectMultiple(3, false);

    if (keepLayerTileRect_ != keepLayerTileRect) {
      keepLayerTileRect_ = keepLayerTileRect;
      forEachTileIn(tileRect_, [&](Point<SInt> location, Tile*& tile) {
        if (keepLayerTileRect.contains(location) || !tile) return;
        removeTileLayer(*tile);
        if (abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt(*tile, false)) {
          tile = nullptr;
        }
      });
    }
    auto& displayTiles = tempTileVector_;
    displayTiles.removeAll();
    bool visibleTileIsBeingPrerendered = false;
    if (needsDisplay_ || visibleTileRect_ != visibleTileRect) {
      visibleTileRect_ = visibleTileRect;
      STU_TRACE("Visible rect: [%i, %i] [%i, %i]",
                visibleTileRect_.x.start, visibleTileRect_.x.end - 1,
                visibleTileRect_.y.start, visibleTileRect_.y.end - 1);
      forEachTileIn(visibleTileRect, [&](Point<SInt> location, Tile*& tile) {
        if (tile && tile->layerHasImage() && !tile->hasDirtyFrame()) return;
        if (!tile) {
          tile = getSpareTileOrCreateOne(location);
        }
        if (!tile->hasLayer()) {
          insertTileLayer(*tile);
        }
        if (tile->hasDirtyFrame()) {
          displayTiles.append(tile);
        } else if (isTileUsedByTask(*tile)) {
          visibleTileIsBeingPrerendered = true;
        } else if (!tile->trySetLayerImage()) {
          displayTiles.append(tile);
        }
      });
    }
    if (mayHaveDirtyTilesOutsideTheVisibleArea_) {
      mayHaveDirtyTilesOutsideTheVisibleArea_ = false;
      // visibleBounds_ may have been out of date when the tile was invalidated, for example after a
      // scroll that was not laid out yet. A tile that is not visible now keeps showing its layer,
      // so discard it instead of leaving stale pixels in place.
      forEachTileIn(keepLayerTileRect_.intersection(tileRect_), [&](Point<SInt> location, Tile*& tile) {
        if (!tile || !tile->hasDirtyFrame() || visibleTileRect.contains(location)) return;
        tile->invalidate();
      });
    }
    removeSpareLayersFromSuperLayer();
    if (prerenderTileRect_ != prerenderTileRect) {
      prerenderTileRect_ = prerenderTileRect;
      STU_TRACE("Prerender rect: [%i, %i] [%i, %i]",
                prerenderTileRect_.x.start, prerenderTileRect_.x.end - 1,
                prerenderTileRect_.y.start, prerenderTileRect_.y.end - 1);
      for (bool& value : sectorPrerendered_) {
        value = false;
      }
      if (!applicationDidEnterBackground) {
        forEachTileIn(prerenderTileRect, [&](Point<SInt> location __unused, Tile*& tile) {
          if (tile && !tile->hasLayer()) {
            tile->tryMakeNonPurgeableUntilNextCGImageIsCreated();
          }
        });
      }
    }
    if (visibleTileRect_.isEmpty()) {
      needsDisplay_ = false;
      return;
    }
    if (visibleTileIsBeingPrerendered || !displayTiles.isEmpty()) {
      setNeedsDisplay();
      return;
    }
    schedulePrerenderTasks();
  }

  void display() {
    checkNotDisplaying();
    if (!(screenScale_ > 0)) {
      layout(true);
    }
    isDisplaying_ = true;
    needsDisplay_ = false;

    auto& displayTiles = tempTileVector_;

    if (!displayTiles.isEmpty()) {
      if (displayTiles.count() == 1) {
         Tile& tile = *displayTiles[0];
         STU_TRACE("Render: (%i, %i)", tile.location().x, tile.location().y);
         renderDisplayTile(tile);
      } else {
        dispatch_apply(sign_cast(displayTiles.count()), maximumPriorityQueue(), ^(UInt index) {
          Tile& tile = *displayTiles[sign_cast(index)];
          STU_TRACE("Render in parallel: (%i, %i)", tile.location().x, tile.location().y);
          renderDisplayTile(tile);
        });
      }
      for (Tile* const tile : displayTiles) {
        if (tile->hasDirtyFrame()) {
          tile->clearDirtyFrames();
          tile->clearLayerImage();
        }
        tile->setLayerImage();
      }
      displayTiles.removeAll();
    }

    awaitVisiblePrerenderTasks();

    isDisplaying_ = false;
    // layout() does not start prerendering while visible tiles still need drawing, which is the
    // case in every frame that reveals new tiles; start it now that they are drawn.
    schedulePrerenderTasks();
  }

  // MARK: - Prerendering

  struct PrerenderSlot {
    Tile* tile;
    CFTimeInterval startTimestamp;
  };

  static constexpr Int maximumPrerenderTaskCount = 4;

  static Int activeProcessorCount() {
    STU_STATIC_CONST_ONCE(Int, count, (max(Int{1}, static_cast<Int>(
                                                     NSProcessInfo.processInfo.activeProcessorCount))));
    return count;
  }

  /// Half the processors, between 2 and maximumPrerenderTaskCount. Prerendering runs while the
  /// main thread may draw visible tiles, and text drawing does not scale with more threads.
  static Int prerenderTaskLimit() {
    return min(max(activeProcessorCount()/2, Int{2}), maximumPrerenderTaskCount);
  }

  /// Fills the idle prerender slots with tiles from the sector ahead of the last scroll direction:
  /// the vertical sector first, then the horizontal one.
  void schedulePrerenderTasks() {
    if (applicationDidEnterBackground || !drawingBlock_ || tiles_.isEmpty()
        || visibleTileRect_.isEmpty() || !tileRect_.contains(prerenderTileRect_)
        || !prerenderTileRect_.contains(visibleTileRect_))
    {
      return;
    }
    const Point<SInt> direction = prerenderDirection_;
    if (direction.x == 0 && direction.y == 0) return;
    dispatch_block_t completion = nil;
    const Int limit = prerenderTaskLimit();
    for (Int slotIndex = 0; slotIndex < limit; ++slotIndex) {
      PrerenderSlot& slot = prerenderSlots_[slotIndex];
      if (slot.tile && isTileUsedByTask(*slot.tile)) continue;
      slot = PrerenderSlot{};
      Tile* const tile = nextTileToPrerender(direction);
      if (!tile) return;
      if (!completion) {
        __weak STUTiledLayer* const weakLayer = self;
        completion = ^{
          dispatch_async(dispatch_get_main_queue(), ^{
            [weakLayer stu_prerenderTaskDidFinish];
          });
        };
      }
      slot = PrerenderSlot{tile, CACurrentMediaTime()};
      tile->startPrerenderTask(displayScale_, inverseDisplayScale_, imageFormat_, drawingBlock_,
                               completion);
    }
  }

  Tile* __nullable nextTileToPrerender(Point<SInt> direction) {
    if (direction.y != 0) {
      const auto sectorIndex = direction.y > 0 ? topSectorIndex : bottomSectorIndex;
      if (!sectorPrerendered_[sectorIndex]) {
        if (Tile* const tile = findTileToPrerender(visibleTileRect_.x, prerenderTileRect_.x,
                                                   direction.x, visibleTileRect_.y,
                                                   prerenderTileRect_.y, direction.y, false))
        {
          return tile;
        }
        sectorPrerendered_[sectorIndex] = true;
      }
    }
    if (direction.x != 0) {
      const auto sectorIndex = direction.x > 0 ? rightSectorIndex : leftSectorIndex;
      if (!sectorPrerendered_[sectorIndex]) {
        if (Tile* const tile = findTileToPrerender(visibleTileRect_.y, prerenderTileRect_.y,
                                                   direction.y, visibleTileRect_.x,
                                                   prerenderTileRect_.x, direction.x, true))
        {
          return tile;
        }
        sectorPrerendered_[sectorIndex] = true;
      }
    }
    return nullptr;
  }

  bool hasUnfinishedPrerenderSector() const {
    const Point<SInt> direction = prerenderDirection_;
    return (direction.y != 0
            && !sectorPrerendered_[direction.y > 0 ? topSectorIndex : bottomSectorIndex])
        || (direction.x != 0
            && !sectorPrerendered_[direction.x > 0 ? rightSectorIndex : leftSectorIndex]);
  }

  /// Waits for the prerender tasks of visible tiles, oldest first, and shows their images.
  void awaitVisiblePrerenderTasks() {
    PrerenderSlot visibleSlots[maximumPrerenderTaskCount];
    Int visibleSlotCount = 0;
    for (PrerenderSlot& slot : prerenderSlots_) {
      if (!slot.tile || !visibleTileRect_.contains(slot.tile->location())) continue;
      visibleSlots[visibleSlotCount++] = std::exchange(slot, PrerenderSlot{});
    }
    std::sort(visibleSlots, visibleSlots + visibleSlotCount,
              [](const PrerenderSlot& first, const PrerenderSlot& second) {
                return first.startTimestamp < second.startTimestamp;
              });
    for (Int slotIndex = 0; slotIndex < visibleSlotCount; ++slotIndex) {
      visibleSlots[slotIndex].tile->awaitTaskAndSetLayerImage();
    }
  }

public:
  /// Continues prerendering after a task has finished, even when the scrolling has stopped, until
  /// the sector ahead of the last scroll direction is complete.
  void prerenderTaskDidFinish() {
    if (applicationDidEnterBackground || !hasUnfinishedPrerenderSector()) return;
    setNeedsLayout();
  }


  /// Draws a tile collected by layout(): only the stale part of a partly stale tile, else the
  /// whole tile. Runs concurrently for different tiles.
  void renderDisplayTile(Tile& tile) {
    if (tile.hasDirtyFrame()
        && tile.renderDirtyFrame(displayScale_, inverseDisplayScale_, drawingBlock_))
    {
      return;
    }
    tile.render(displayScale_, inverseDisplayScale_, imageFormat_, drawingBlock_);
  }

  // MARK: - Invalidation

  void invalidateAllTiles() {
    checkNotDisplaying();
    if (tiles_.isEmpty()) return;
    forEachTileIn(tileRect_, [&](Point<SInt> location __unused, Tile*& tile) {
      if (!tile) return;
      clearPrerenderTilePointer(*tile);
      tile->invalidate();
    });
    resetRenderStateAfterInvalidation();
    setNeedsLayout();
  }

  void invalidateRect(CGRect rect) {
    checkNotDisplaying();
    if (tiles_.isEmpty() || tileSize_.width == 0 || tileSize_.height == 0) return;

    // Convert from point coordinates to pixel coordinates, rounding outward so that every pixel
    // the rect touches is redrawn.
    const auto pixelBounds = Rect<CGFloat>{rect} * displayScale_;
    // Clamp to layer pixel bounds.
    Rect<SInt> clampedPixelRect = {
      Range{max(SInt{0}, truncateFloatTo<SInt>(std::floor(pixelBounds.x.start))),
            min(size_.width, truncateFloatTo<SInt>(std::ceil(pixelBounds.x.end)))},
      Range{max(SInt{0}, truncateFloatTo<SInt>(std::floor(pixelBounds.y.start))),
            min(size_.height, truncateFloatTo<SInt>(std::ceil(pixelBounds.y.end)))}
    };
    if (clampedPixelRect.isEmpty()) return;

    Rect<SInt> affectedTileRect = tileRectOverlappingNonNegativeBounds(clampedPixelRect, tileSize_);
    affectedTileRect.intersect(tileRect_);
    if (affectedTileRect.isEmpty()) return;

    forEachTileIn(affectedTileRect, [&](Point<SInt> location __unused, Tile*& tile) {
      if (!tile) return;
      // A visible tile keeps its image and redraws only the stale part in the next display. Other
      // tiles are discarded, so that no layer outside the visible area keeps showing stale pixels
      // (snapshots and animated scrolling can show those layers). visibleBounds_, unlike
      // visibleTileRect_, is not reset by an invalidation earlier in the same frame.
      if (tile->canRedrawPartially() && tile->frame().overlaps(visibleBounds_)
          && tile->tryAddDirtyFrame(clampedPixelRect))
      {
        mayHaveDirtyTilesOutsideTheVisibleArea_ = true;
        return;
      }
      clearPrerenderTilePointer(*tile);
      tile->invalidate();
    });
    resetRenderStateAfterInvalidation();
    setNeedsLayout();
  }

  void moveContents(CGRect sourceRectangle, CGSize offset) {
    checkNotDisplaying();
    sourceRectangle = CGRectStandardize(sourceRectangle);
    const CGRect destinationRectangle = CGRectOffset(sourceRectangle, offset.width, offset.height);
    const CGFloat coordinates[] = {
      CGRectGetMinX(sourceRectangle), CGRectGetMaxX(sourceRectangle),
      CGRectGetMinY(sourceRectangle), CGRectGetMaxY(sourceRectangle),
      CGRectGetMinX(destinationRectangle), CGRectGetMaxX(destinationRectangle),
      CGRectGetMinY(destinationRectangle), CGRectGetMaxY(destinationRectangle),
      offset.width, offset.height
    };
    for (const CGFloat coordinate : coordinates) {
      if (!std::isfinite(coordinate)) {
        invalidateAllTiles();
        return;
      }
    }
    if (CGRectIsEmpty(sourceRectangle) || (offset.width == 0 && offset.height == 0)) return;
    if (tiles_.isEmpty()) {
      setNeedsLayout();
      return;
    }

    const Size previousSize = size_;
    const Size previousTileSize = tileSize_;
    const CGFloat previousDisplayScale = displayScale_;
    if (!(screenScale_ > 0)) {
      screenScale_ = max(CGFloat{1}, stu_mainScreenScale());
    }
    updateSizeAndVisibleBounds();
    if (previousDisplayScale != displayScale_ || tiles_.isEmpty()) {
      resizeTiles(previousSize);
      setNeedsLayout();
      return;
    }

    bool isPixelAligned = true;
    for (const CGFloat coordinate : coordinates) {
      const CGFloat pixelCoordinate = coordinate*displayScale_;
      isPixelAligned &= std::isfinite(pixelCoordinate)
                     && pixelCoordinate == std::nearbyint(pixelCoordinate);
    }
    if (!isPixelAligned) {
      resizeTiles(previousSize);
      // Expand before invalidation so fractional edges cannot round away an affected pixel.
      invalidateRect(CGRectInset(sourceRectangle, -inverseDisplayScale_, -inverseDisplayScale_));
      invalidateRect(CGRectInset(destinationRectangle, -inverseDisplayScale_, -inverseDisplayScale_));
      setNeedsLayout();
      return;
    }

    const Rect<CGFloat> sourcePixelRectangle = Rect<CGFloat>{sourceRectangle}*displayScale_;
    const Rect<CGFloat> destinationPixelRectangle = Rect<CGFloat>{destinationRectangle}*displayScale_;
    const Point<CGFloat> pixelOffset{offset.width*displayScale_, offset.height*displayScale_};
    const Rect<CGFloat> previousPixelBounds{Point<CGFloat>{}, Size<CGFloat>{previousSize}};

    // Pin completed images before replacing any tile. Overlapping moves must read the old pixels.
    // A task can have observed newer drawing data, so none of its results are reusable here.
    tempTileVector_.removeAll();
    for (Tile* const tile : tiles_) {
      if (!tile) continue;
      if (tile->task_) {
        clearPrerenderTilePointer(*tile);
        tile->invalidate();
      }
      // A partly stale image is not a valid source; its area is drawn again instead.
      tile->tempCGImage_ = tile->hasDirtyFrame() ? nullptr : tile->image_.createCGImage();
    }

    updateScreenSizeAndTileSize(visibleBoundsObserver_.screen());
    const Rect<SInt> translatedTileRectangle = visibleTilesRectMultiple(5, true);
    Vector<Tile*> translatedTiles;
    translatedTiles.ensureFreeCapacity(mul_positive_saturated(translatedTileRectangle.width(),
                                                              translatedTileRectangle.height()));
    for (const SInt tileRow : translatedTileRectangle.y.iter()) {
      for (const SInt tileColumn : translatedTileRectangle.x.iter()) {
        const Point<SInt> tileLocation{tileColumn, tileRow};
        Rect<SInt> destinationTileFrame{Point{tileColumn*tileSize_.width,
                                              tileRow*tileSize_.height}, tileSize_};
        destinationTileFrame.intersect(Rect<SInt>{Point<SInt>{}, size_});
        Rect<CGFloat> requiredSourceFrame{destinationTileFrame};
        if (destinationPixelRectangle.contains(requiredSourceFrame)) {
          requiredSourceFrame.x.start -= pixelOffset.x;
          requiredSourceFrame.x.end -= pixelOffset.x;
          requiredSourceFrame.y.start -= pixelOffset.y;
          requiredSourceFrame.y.end -= pixelOffset.y;
        } else if (sourcePixelRectangle.overlaps(requiredSourceFrame)
                   || destinationPixelRectangle.overlaps(requiredSourceFrame))
        {
          // Boundary tiles include newly exposed or independently changed content.
          translatedTiles.append(nullptr);
          continue;
        }
        if (!previousPixelBounds.contains(requiredSourceFrame)) {
          translatedTiles.append(nullptr);
          continue;
        }
        const Rect<SInt> sourceFrame{requiredSourceFrame};
        const Rect<SInt> requiredSourceTiles = tileRectOverlappingNonNegativeBounds(sourceFrame,
                                                                                  previousTileSize);
        if (!tileRect_.contains(requiredSourceTiles)
            || !forEachTileIn(requiredSourceTiles, [&](Point<SInt>, Tile* sourceTile) {
                 return sourceTile && sourceTile->tempCGImage_
                     && sourceTile->frame().contains(sourceFrame.intersection(
                          Rect<SInt>{Point{sourceTile->location().x*previousTileSize.width,
                                            sourceTile->location().y*previousTileSize.height},
                                     previousTileSize}));
               }))
        {
          translatedTiles.append(nullptr);
          continue;
        }

        Tile* const translatedTile = getSpareTileOrCreateOne(tileLocation);
        Tile* const firstSourceTile = tileAt(requiredSourceTiles.x.start, requiredSourceTiles.y.start);
        if (firstSourceTile->frame() == sourceFrame) {
          // Share the purgeable backing store without allocating or copying a bitmap.
          translatedTile->image_ = firstSourceTile->image_;
        } else {
          translatedTile->image_ = PurgeableImage{
            SizeInPixels{Size<UInt32>{destinationTileFrame.size()}}, -1, nil,
            imageFormat_, STUCGImageFormatOptionsNone, [&](CGContext* context) {
              CGContextSetBlendMode(context, kCGBlendModeCopy);
              CGContextSetInterpolationQuality(context, kCGInterpolationNone);
              forEachTileIn(requiredSourceTiles, [&](Point<SInt>, Tile* sourceTile) {
                const Rect<SInt> cachedFrame = sourceTile->frame();
                const CGPoint imageOrigin{
                  CGFloat(cachedFrame.x.start - sourceFrame.x.start),
                  CGFloat(sourceFrame.y.end - cachedFrame.y.end)
                };
                CGContextDrawImage(context, CGRect{imageOrigin, CGSize(cachedFrame.size())},
                                   sourceTile->tempCGImage_.get());
              });
            }};
        }
        translatedTiles.append(translatedTile);
      }
    }

    for (Tile* const tile : tiles_) {
      if (!tile) continue;
      removeTileLayer(*tile);
      tile->tempCGImage_ = nullptr;
      tile->image_ = PurgeableImage{};
      spareTiles_.append(tile);
    }
    tiles_ = std::move(translatedTiles);
    tileRect_ = translatedTileRectangle;
    tileColumnCount_ = translatedTileRectangle.width();
    resetRenderStateAfterInvalidation();
    keepLayerTileRect_ = visibleTileRect_;
    setNeedsLayout();
  }

private:
  /// Frees the prerender slot of the tile. Returns whether the tile occupied one.
  bool clearPrerenderTilePointer(Tile& tile) {
    for (PrerenderSlot& slot : prerenderSlots_) {
      if (slot.tile == &tile) {
        slot = PrerenderSlot{};
        return true;
      }
    }
    return false;
  }

  void resetRenderStateAfterInvalidation() {
    visibleTileRect_ = Rect<SInt>{tileRect_.origin(), Size<SInt>{}};
    prerenderTileRect_ = visibleTileRect_;
    // Prerendering resumes with the next scroll. Restarting it right away would redraw the
    // discarded sector, and a further invalidation would have to wait for those tasks.
    prerenderDirection_ = Point<SInt>{};
    for (bool& value : sectorPrerendered_) {
      value = false;
    }
  }

  static dispatch_queue_t maximumPriorityQueue() {
    STU_STATIC_CONST_ONCE(dispatch_queue_t, queue,
                          dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0));
    return queue;
  }

  void checkNotDisplaying() {
    if (STU_UNLIKELY(isDisplaying_)) {
      invalidMultiThreadedOrReentrantCall();
    }
  }
  STU_NO_INLINE
  void invalidMultiThreadedOrReentrantCall() {
    STU_CHECK_MSG(false, "Invalid multi-threaded or reentrant STUTiledLayer method call.");
  }

  // MARK: - Size calculations

  template <typename Int, EnableIf<isSignedInteger<Int>> = 0>
  static STU_INLINE Int sub_saturated(Int a, Int b) {
    Int result;
    if (STU_UNLIKELY(__builtin_sub_overflow(a, b, &result))) {
      result = b > 0 ? minValue<Int> : maxValue<Int>;
    }
    return result;
  }

  template <typename Int, EnableIf<isInteger<Int>> = 0>
  static STU_INLINE Int mul_positive_saturated(Int a, Int b) {
    STU_ASSUME(a >= 0);
    STU_ASSUME(b >= 0);
    Int result;
    if (STU_UNLIKELY(__builtin_mul_overflow(a, b, &result))) {
      result = maxValue<Int>;
    }
    return result;
  }

  /// Returns true if size_, displayScale_ or visibleBounds_.size changes.
  bool updateSizeAndVisibleBounds() {
    STU_ASSERT(screenScale_ > 0);
    bool displayScaleChanged = contentsScaleChanged_;
    /// We have to be careful not to consume too much memory if a transform with scale less than
    /// displayScale/screenScale_ zooms out the layer and hence makes more tiles visible than
    /// would normally fit on the screen.
    Rect<CGFloat> visibleBounds = visibleBoundsObserver_.calculateVisibleBounds();
    if (const CGFloat areaScale = visibleBoundsObserver_.areaScale();
        displayScaleChanged || areaScale_ != areaScale)
    {
      areaScale_ = areaScale;
      const CGFloat threshold = sqrt(areaScale)*screenScale_;
      if (threshold >= contentsScale_*zoomScale_) {
        if (zoomScale_ < 1 && threshold > contentsScale_*zoomScale_) {
          do zoomScale_ *= 2;
          while (threshold > contentsScale_*zoomScale_);
          zoomScale_ = min(zoomScale_, 1.f);
          displayScaleChanged = true;
        }
      } else if (2.5*threshold < contentsScale_*zoomScale_) {
        do zoomScale_ /= 2;
        while (2.5*threshold < contentsScale_*zoomScale_);
        displayScaleChanged = true;
      }
    }
    /// Note that adjusting the displayScale by the zoom scale here is purely a safety measure to
    /// limit memory consumption. If you want to support smooth zooming, you should switch between
    /// multiple tiled layers rendered at different resolutions.
    if (displayScaleChanged) {
      contentsScaleChanged_ = false;
      removeAllTiles();
      displayScale_ = contentsScale_*zoomScale_;
      if (!(displayScale_ > 0)) {
        displayScale_ = 1;
      }
      inverseDisplayScale_ = 1/displayScale_;
      STU_TRACE("Display scale: %f", displayScale_);
      STU_TRACE("Contents scale: %f", contentsScale_);
      STU_TRACE("Zoom scale: %f", zoomScale_);
    }
    bool sizeChanged = displayScaleChanged || sizeChanged_;
    if (sizeChanged) {
      sizeChanged_ = false;
      const auto size = (Size<CGFloat>{layerSize_}*displayScale_).roundedToNearbyInt();
      size_ = Size{truncatePositiveFloatTo<SInt>(size.width),
                   truncatePositiveFloatTo<SInt>(size.height)};
      STU_TRACE("Layer size in pixels: (%i, %i)", size_.width, size_.height);
    }
    visibleBounds *= displayScale_;
    visibleBounds.roundToNearbyInt();
    Rect<SInt> bounds = Rect{Range{truncateFloatTo<SInt>(visibleBounds.x.start),
                                   truncateFloatTo<SInt>(visibleBounds.x.end)},
                             Range{truncateFloatTo<SInt>(visibleBounds.y.start),
                                   truncateFloatTo<SInt>(visibleBounds.y.end)}};
    // Clamp width and height to SInt range using unsigned arithmetic.
    const SInt width = sign_cast(min(sign_cast(bounds.x.end) - sign_cast(bounds.x.start),
                                     sign_cast(maxValue<SInt>)));
    const SInt height = sign_cast(min(sign_cast(bounds.y.end) - sign_cast(bounds.y.start),
                                      sign_cast(maxValue<SInt>)));
    bounds.x.end = bounds.x.start + width;
    bounds.y.end = bounds.y.start + height;

    const Point<SInt> newCenter{bounds.x.start + width/2, bounds.y.start + height/2};
    const Point<SInt> oldCenter{visibleBounds_.x.start + visibleBounds_.width()/2,
                                 visibleBounds_.y.start + visibleBounds_.height()/2};

    sizeChanged |= bounds.size() != visibleBounds_.size();
    visibleBounds_ = bounds;
    lastVisibleBoundsCenterDelta_ = Point{sub_saturated(newCenter.x, oldCenter.x),
                                          sub_saturated(newCenter.y, oldCenter.y)};
    if (const Point<SInt> delta = lastVisibleBoundsCenterDelta_; delta.x != 0 || delta.y != 0) {
      prerenderDirection_ = Point<SInt>{(delta.x > 0) - (delta.x < 0), (delta.y > 0) - (delta.y < 0)};
    }
    return sizeChanged;
  }

  STU_NO_INLINE
  void updateScreenSizeAndTileSize(STUScreen* __unsafe_unretained screen) {
    if (!screen) {
      screen = STUScreen.mainScreen;
    }
    Size<CGFloat> screenSize = screen.bounds.size;
    CGFloat screenScale = screen.scale;
    if (!(screenSize.width > 0) || !(screenSize.height > 0)) {
      screenSize = CGSize{1920, 1080};
    }
    if (!(screenScale > 0)) {
      screenScale = 1;
    }
    screenSize *= screenScale;
    screenSize.roundToNearbyInt();
    screenSize_ = Size{truncatePositiveFloatTo<SInt>(screenSize.width),
                       truncatePositiveFloatTo<SInt>(screenSize.height)};

    if (tileSizeMode_ == STUTileSizeModeAutomatic) {
      CGFloat w = min(screenSize.width*1.25f, layerSize_.width*displayScale_);
      const CGFloat a1 = w*screenSize.height;
      const CGFloat a2 = min(screenSize.height*1.25f, layerSize_.width*displayScale_)
                         *screenSize.width;
      const bool isLarge = max(screenSize.width, screenSize.height) > 1900;
      const CGFloat a = max(a1, a2)*(isLarge ? 0.25f : CGFloat{1}/3);
      w = nearbyint(w);
      tileSize_ = Size{truncatePositiveFloatTo<SInt>(w),
                       truncatePositiveFloatTo<SInt>((a/w) + 1)};
    } else {
      CGFloat tileSideInPoints;
      switch (tileSizeMode_) {
        case STUTileSizeModeSmall:  tileSideInPoints = 128; break;
        case STUTileSizeModeMedium: tileSideInPoints = 256; break;
        case STUTileSizeModeLarge:  tileSideInPoints = 512; break;
        case STUTileSizeModeCustom: {
          // Clamp each dimension to [32, 1024] points.
          const CGFloat clampedWidth = max(CGFloat{32}, min(customTileSize_.width, CGFloat{1024}));
          const CGFloat clampedHeight = max(CGFloat{32}, min(customTileSize_.height, CGFloat{1024}));
          tileSize_ = Size{truncatePositiveFloatTo<SInt>(nearbyint(clampedWidth * displayScale_)),
                           truncatePositiveFloatTo<SInt>(nearbyint(clampedHeight * displayScale_))};
          return;
        }
        default: tileSideInPoints = 256; break;
      }
      const SInt tileSideInPixels = truncatePositiveFloatTo<SInt>(
                                      nearbyint(tileSideInPoints * displayScale_));
      tileSize_ = Size{tileSideInPixels, tileSideInPixels};
    }
  }

  // MARK: - Tile rects

  static Rect<SInt> tileRectOverlappingNonNegativeBounds(Rect<SInt> bounds, Size<SInt> tileSize) {
    STU_DEBUG_ASSERT(bounds.x.start >= 0 && bounds.y.start >= 0);
    bounds.x.end = max(bounds.x.start, bounds.x.end);
    bounds.y.end = max(bounds.y.start, bounds.y.end);
    const SInt tw = tileSize.width;
    const SInt th = tileSize.height;
    bounds.x.start /= tw;
    bounds.y.start /= th;
    // Use unsigned arithmetic to avoid a possible overflow.
    bounds.x.end = sign_cast((sign_cast(bounds.x.end) + sign_cast(tw - 1))/sign_cast(tw));
    bounds.y.end = sign_cast((sign_cast(bounds.y.end) + sign_cast(th - 1))/sign_cast(th));
    return bounds;
  }

  Rect<SInt> visibleTilesRectMultiple(SInt multiplier, bool relativeToScreenSize) const {
    SInt w = visibleBounds_.width();
    SInt h = visibleBounds_.height();
    STU_ASSUME(w >= 0);
    STU_ASSUME(h >= 0);
    const Point<SInt> center = {visibleBounds_.x.start + w/2, visibleBounds_.y.start + h/2};
    if (relativeToScreenSize) {
      w = max(w, screenSize_.width);
      h = max(h, screenSize_.height);
    }
    w = mul_positive_saturated(w, multiplier);
    h = mul_positive_saturated(h, multiplier);
    // Shift and clamp rect to layer bounds.
    Range<SInt> x;
    Range<SInt> y;
    x.start = max(0, min(center.x - w/2, size_.width  - w));
    y.start = max(0, min(center.y - h/2, size_.height - h));
    x.end = x.start + min(w, size_.width);
    y.end = y.start + min(h, size_.height);
    return tileRectOverlappingNonNegativeBounds({x, y}, tileSize_);
  }

  // MARK: - Tile iteration

  Tile*& tileAt(SInt x, SInt y) {
    Tile*& tile = tiles_[(y - tileRect_.y.start)*tileColumnCount_ + (x - tileRect_.x.start)];
  #if STU_DEBUG
    STU_ASSERT(!tile || tile->location() == Point(x, y));
  #endif
    return tile;
  }

  template <typename F,
            bool isTilePredicate = isCallable<F, bool(Point<SInt>, Tile*&)>,
            EnableIf<isTilePredicate || isCallable<F, void(Point<SInt>, Tile*&)>> = 0>
  STU_INLINE
  auto forEachTileIn(Rect<SInt> rect, F&& f) -> Conditional<isTilePredicate, bool, void> {
    STU_DEBUG_ASSERT(tileRect_.contains(rect));
    SInt offset = (rect.y.start - tileRect_.y.start)*tileColumnCount_ - tileRect_.x.start;
    for (const SInt y : rect.y.iter()) {
      for (const SInt x : rect.x.iter()) {
        if constexpr (isTilePredicate) {
          if (!f(Point{x, y}, tiles_[offset + x])) return false;
        } else {
          f(Point{x, y}, tiles_[offset + x]);
        }
      }
      offset += tileColumnCount_;
    }
    if constexpr (isTilePredicate) {
      return true;
    } else {
      return;
    }
  }

  Tile* __nullable getTileToPrerenderAt(SInt x, SInt y, bool swapXAndY) {
    if (swapXAndY) {
      std::swap(x, y);
    }
    Tile*& tile = tileAt(x, y);
    if (!tile) {
      tile = getSpareTileOrCreateOne(Point{x, y});
    } else if (tile->hasLayer() || tile->tryMakeNonPurgeableUntilNextCGImageIsCreated()) {
      return nullptr;
    }
    return tile;
  }

  /// The sign of dx and dy indicate the respective scroll direction.
  STU_NO_INLINE
  Tile* findTileToPrerender(Range<SInt> visibleX, Range<SInt> prerenderX, SInt dx,
                            Range<SInt> visibleY, Range<SInt> prerenderY, SInt dy,
                            bool swapXAndY)
  {
    // This implementation is slightly obfuscated, because we want to reduce code size by having
    // only a single nested loop and only calling the loop body in one place.
    STU_DEBUG_ASSERT(!visibleX.isEmpty());
    STU_DEBUG_ASSERT(!visibleY.isEmpty());
    STU_DEBUG_ASSERT(prerenderX.contains(visibleX));
    STU_DEBUG_ASSERT(prerenderY.contains(visibleY));
    STU_DEBUG_ASSERT(dy != 0);
    SInt y0, y1, yd;
    // The outer loop iterates over y:
    //   y0, y0 + yd, y0 + 2*yd, ..., y1 - yd
    if (dy > 0) {
      yd = 1;
      y0 = visibleY.end;
      y1 = prerenderY.end;
    } else { // dy < 0
      yd = -1;
      y0 = visibleY.start - 1;
      y1 = prerenderY.start - 1;
    }
    // The inner loop iterates over x in two parts:
    //   x0, x0 + xd, x0 + 2*xd, ..., x1 - xd
    //   And if x1 != x2:
    //     x0 - xd, x0 - 2*xd, ..., x2 + xd
    SInt x0, x1, x2, xd;
    if (dx >= 0) {
      xd = -1;
      x0 = visibleX.end - 1;
      x1 = visibleX.start - 1;
      x2 = dx == 0 ? x1 : prerenderX.end;
    } else { // dx < 0
      xd = 1;
      x0 = visibleX.start;
      x1 = visibleX.end;
      x2 = prerenderX.start - 1;
    }
    for (SInt y = y0; y != y1; y += yd) {
      for (SInt x = x0, d = xd, xEnd = x1;;) {
        if (Tile* const tile = getTileToPrerenderAt(x, y, swapXAndY)) {
          return tile;
        }
        x += d;
        if (x == xEnd) {
          if (xEnd == x2) break;
          d = -d;
          x = x0 + d;
          xEnd = x2;
          if (x == xEnd) break;
        }
      }
    }
    return nullptr;
  }

  // MARK: - Tile helpers

  Tile* getSpareTileOrCreateOne(Point<SInt> location) {
    Tile* const tile = spareTiles_.isEmpty() ? mallocNew<Tile>().toRawPointer()
                     : spareTiles_.popLast();
    tile->location_ = location;
    tile->clearDirtyFrames();
    auto frame = Rect{{location.x*tileSize_.width, location.y*tileSize_.height}, tileSize_};
    frame.x.end = min(frame.x.end, size_.width);
    frame.y.end = min(frame.y.end, size_.height);
    STU_DEBUG_ASSERT(!frame.isEmpty());
    tile->frame_ = frame;
    return tile;
  }

  void removeTileLayer(Tile& tile) {
    if (!tile.layer_) return;
    tile.clearLayerImage();
    spareLayers_.append(SpareTileLayer{tile.layer_, true});
    tile.layer_ = nil;
    if (tile.hasDirtyFrame()) {
      // Only a tile with a layer can be redrawn partially; drop the partly stale image.
      tile.clearDirtyFrames();
      tile.image_ = PurgeableImage();
    }
  }

  void removeSpareLayersFromSuperLayer() {
    for (SpareTileLayer& spareLayer : spareLayers_.reversed()) {
      if (!spareLayer.hasSuperlayer()) return;
      spareLayer.removeFromSuperlayer();
    }
  }

  void removeSpareTiles() {
    for (Tile* tile : spareTiles_.reversed()) {
      destroyAndFree(tile);
    }
    spareTiles_.removeAll();
  }

  void insertTileLayer(Tile& tile) {
    bool needToInsert;
    if (!spareLayers_.isEmpty()) {
      const SpareTileLayer spareLayer = spareLayers_.popLast();
      needToInsert = !spareLayer.hasSuperlayer();
      tile.layer_ = spareLayer.layer().unretained;
    } else {
      tile.layer_ = [[STUTileLayer alloc] init];
      needToInsert = true;
    }
    tile.layer_.frame = CGRect(tile.frame())*inverseDisplayScale_;
    if (needToInsert) {
      [self insertSublayer:tile.layer_ atIndex:0];
    }
  }

  /// Returns true if the tile was abandoned.
  [[nodiscard]]
  bool abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt(Tile& tile, bool deleteImage) {
    if (tile.task_) {
      const bool didOccupySlot = clearPrerenderTilePointer(tile);
      STU_ASSERT(didOccupySlot);
      if (tile.isUsedByTask()) {
        removeTileLayer(tile);
      }
    }
    return tile.abandonIfTaskIsRenderingElseMakeItPurgeableOrDeleteIt(deleteImage);
  }

  bool isTileUsedByTask(Tile& tile) {
    if (!tile.task_) return false;
    if (tile.isUsedByTask()) return true;
    const bool didOccupySlot = clearPrerenderTilePointer(tile);
    STU_ASSERT(didOccupySlot);
    return false;
  }

  // MARK: - Changing the current tile rect

  void removeAllTiles() {
    if (!tiles_.isEmpty()) return
    setTileRect({tileRect_.origin(), Size<SInt>{}});
  }

  void setTileRect(Rect<SInt> newRect) {
    if (newRect == tileRect_) return;
    newRect.x.end = max(newRect.x.start, newRect.x.end);
    newRect.y.end = max(newRect.y.start, newRect.y.end);

    Vector<Tile*> newTiles = std::move(tempTileVector_);
    newTiles.removeAll();
    const SInt newColumnCount = newRect.width();
    newTiles.ensureFreeCapacity(mul_positive_saturated(newColumnCount, newRect.height()));

    forEachTileIn(tileRect_, [&](Point<SInt> location, Tile*& tile) {
      if (!tile) return;
      if (newRect.contains(location)) return;
      removeTileLayer(*tile);
      if (!abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt(*tile, true)) {
        STU_DEBUG_ASSERT(!tile->layerHasImage());
        spareTiles_.append(tile);
      }
      tile = nullptr;
    });

    const auto oldRect = tileRect_;
    const SInt oldColumnCount = tileColumnCount_;
    for (const SInt y : newRect.y.iter()) {
      const bool oldRectContainsY = oldRect.y.contains(y);
      const SInt tilesIndexOffset = (y - oldRect.y.start)*oldColumnCount - oldRect.x.start;
      for (const SInt x : newRect.x.iter()) {
        if (oldRectContainsY && oldRect.x.contains(x)) {
          newTiles.append(tiles_[tilesIndexOffset + x]);
        #if STU_DEBUG
          tiles_[tilesIndexOffset + x] = nullptr;
        #endif
        } else {
          newTiles.append(nullptr);
        }
      }
    }
  #if STU_DEBUG
    for (Tile*& tile : tiles_) {
      STU_ASSERT(!tile);
    }
  #endif
    tiles_.removeAll();
    tempTileVector_ = std::move(tiles_);
    tiles_ = std::move(newTiles);
    tileRect_ = newRect;
    tileColumnCount_ = newColumnCount;
    keepLayerTileRect_.intersect(newRect);
    prerenderTileRect_.intersect(newRect);
    visibleTileRect_.intersect(newRect);
  }

  // This function expects the rest of layout() to run after it returns.
  STU_NO_INLINE
  void resizeTiles(Size<SInt> oldTiledLayerSize) {
    const Size oldTileSize = tileSize_;
    updateScreenSizeAndTileSize(visibleBoundsObserver_.screen());
    const Size newTileSize = tileSize_;
    if (oldTileSize == newTileSize && oldTiledLayerSize == size_) return;
    STU_TRACE_IF(oldTileSize != newTileSize,
                 "Tile size changed: (%i, %i) ==> (%i, %i)",
                 oldTileSize.width, oldTileSize.height, tileSize_.width, tileSize_.height);
    if (tiles_.isEmpty()) return;
    STU_ASSERT(tiles_.count() == tileRect_.area());
    // Prerendering resumes with the next scroll. Otherwise every resize of a live window resize
    // would start tasks that the next resize has to wait for.
    prerenderDirection_ = Point<SInt>{};
    // The rect of new tiles completely contained in the old rect.
    const Rect newTileRect = [&](){
      Rect bounds = tileRect_;
      bounds.x *= oldTileSize.width;
      bounds.y *= oldTileSize.height;
      bounds.x.end = min(bounds.x.end, oldTiledLayerSize.width);
      bounds.y.end = min(bounds.y.end, oldTiledLayerSize.height);
      Rect tileRect = {
        Range{bounds.x.start + (newTileSize.width - 1), bounds.x.end}/newTileSize.width,
        Range{bounds.y.start + (newTileSize.height - 1), bounds.y.end}/newTileSize.height
      };
      const Rect maxRect = tileRectOverlappingNonNegativeBounds(Rect{{}, size_}, newTileSize);
      tileRect.x.end = min(tileRect.x.end, maxRect.x.end);
      tileRect.y.end = min(tileRect.y.end, maxRect.y.end);
      return tileRect;
    }();
    if (newTileRect.isEmpty() || newTileSize == oldTileSize) {
      setTileRect(newTileRect);
      return;
    }
    const auto newTileColumnCount = newTileRect.width();
    const auto newTileCount = newTileColumnCount*newTileRect.height();
    // Find new tiles that we can patch together from existing images.
    Vector<UInt, 5> newTilesWithImagesBitArray;
    const int uintBits = IntegerTraits<UInt>::bits;
    const auto bitArrayWordAndMask = [&](Int index) STU_INLINE_LAMBDA -> Pair<UInt&, UInt> {
      const Int i = sign_cast(sign_cast(index)/uintBits);
      const Int j = sign_cast(sign_cast(index)%uintBits);
      return {newTilesWithImagesBitArray[i], UInt{1} << j};
    };
    newTilesWithImagesBitArray.append(repeat(0u, (newTileCount + (uintBits - 1))/uintBits));
    {
      Int newTileIndex = -1;
      for (const auto y : newTileRect.y.iter()) {
        for (const auto x : newTileRect.x.iter()) {
          ++newTileIndex;
          const Rect newTileFrame{Point{x*newTileSize.width, y*newTileSize.height}, newTileSize};
          const Rect tileRect = tileRectOverlappingNonNegativeBounds(newTileFrame, oldTileSize);
          if (forEachTileIn(tileRect,
                            [&](Point<SInt> location __unused, Tile* tile) {
                              return tile && !tile->hasDirtyFrame()
                                  && tile->tryMakeNonPurgeableUntilNextCGImageIsCreated();
                            }))
          {
            const auto & [word, mask] = bitArrayWordAndMask(newTileIndex);
            word |= mask;
            forEachTileIn(tileRect, [&](Point<SInt> location __unused, Tile* tile) {
              const auto area = tile->frame().intersection(newTileFrame).area();
              STU_ASSERT(area > 0);
              const auto newNeededArea = tile->neededArea_.load(std::memory_order_relaxed) + area;
              tile->neededArea_.store(newNeededArea, std::memory_order_relaxed);
            });
          }
        }
      }
    }
    // Remove old tiles that we no longer need and create temporary CGImages.
    for (Tile*& tile : tiles_) {
      if (!tile) continue;
      removeTileLayer(*tile);
      if (tile->neededArea_.load(std::memory_order_relaxed) != 0) {
        tile->awaitTask();
        tile->tempCGImage_ = tile->image_.createCGImage();
        continue;
      }
      if (!tile->abandonIfTaskIsRenderingElseMakeItPurgeableOrDeleteIt(true)) {
        spareTiles_.append(tile);
      }
      tile = nullptr;
    }
    for (PrerenderSlot& slot : prerenderSlots_) {
      slot = PrerenderSlot{};
    }
    // Create new new Tiles.
    tempTileVector_.removeAll();
    tempTileVector_.ensureFreeCapacity(newTileCount);
    for (SInt i = 0; i < newTileCount; ++i) {
      if (const auto [word, mask] = bitArrayWordAndMask(i); !(word & mask)) continue;
      const Point<SInt> location = Point{i%newTileColumnCount, i/newTileColumnCount}
                                 + newTileRect.origin();
      tempTileVector_.append(getSpareTileOrCreateOne(location));
    }
    STU_TRACE("%li new tile images can be patched together from old tile images",
              tempTileVector_.count());
    // Draw the new tile images in parallel.
    dispatch_apply(sign_cast(tempTileVector_.count()), maximumPriorityQueue(), ^(UInt index) {
      Tile& newTile = *tempTileVector_[sign_cast(index)];
      // We're using an LLO coordinate system here.
      newTile.image_ = PurgeableImage{SizeInPixels{Size<UInt32>{newTile.frame().size()}}, -1, nil,
                                      imageFormat_, STUCGImageFormatOptions{},
        [&](CGContext* context)
      {
        forEachTileIn(tileRectOverlappingNonNegativeBounds(newTile.frame(), oldTileSize),
          [&](Point<SInt> location __unused, Tile* pOldTile)
        {
          Tile& oldTile = *pOldTile;
          const auto origin = Point{oldTile.frame().x.start - newTile.frame().x.start,
                                    newTile.frame().y.end - oldTile.frame().y.end};
          CGContextDrawImage(context, {CGPoint(origin), CGSize(oldTile.frame().size())},
                             oldTile.tempCGImage_.get());
          const auto area = oldTile.frame().intersection(newTile.frame()).area();
          const auto rest = oldTile.neededArea_.fetch_sub(area, std::memory_order_release) - area;
          STU_ASSERT(rest >= 0);
          if (rest == 0) {
            oldTile.neededArea_.load(std::memory_order_acquire);
            // Release the old images as early as possible.
            oldTile.tempCGImage_ = nullptr;
            oldTile.image_ = PurgeableImage();
          }
        });
      }};
    });
    // Remove the remaining old tiles.
    for (Tile*& tile : tiles_) {
      if (!tile) continue;
      STU_ASSERT(!tile->image_);
      STU_DEBUG_ASSERT(!tile->layer_);
      spareTiles_.append(tile);
    }
    tiles_.removeAll();
    // Insert the new tiles into tiles_.
    for (SInt i = 0, k = 0; i < newTileCount; ++i) {
      if (const auto [word, mask] = bitArrayWordAndMask(i); !(word & mask)) {
        tiles_.append(nullptr);
      } else{
        tiles_.append(tempTileVector_[k]);
        ++k;
      }
    }
    tempTileVector_.removeAll();
    tileRect_ = newTileRect;
    tileColumnCount_ = newTileColumnCount;
    visibleTileRect_ = Rect<SInt>{tileRect_.origin(), Size<SInt>{}};
    prerenderTileRect_ = visibleTileRect_;
    keepLayerTileRect_ = visibleTileRect_;
  }

  // MARK: - Tile

  class Tile {
    enum class Status: UInt8 {
      notUsedByTask,
      usedByTask,
      usedByTaskAndAbandoned
    };

    Point<SInt> location_;
    Rect<SInt> frame_;
    STUTileLayer* layer_; // arc
    dispatch_block_t task_; // arc
    /// Must only be accessed from the TiledLayer if task is null.
    PurgeableImage image_;
    bool layerHasImage_;
    static constexpr Int maximumDirtyFrameCount = 4;
    /// Disjoint parts of the frame, in layer pixels, whose cached pixels are stale. Only a tile
    /// whose layer displays its image can have them.
    Rect<SInt> dirtyFrames_[maximumDirtyFrameCount];
    UInt8 dirtyFrameCount_;
    CancellationFlag isCancelled_;
    std::atomic<Status> status_{Status::notUsedByTask};
    std::atomic<SInt> neededArea_{};
    RC<CGImage> tempCGImage_;

    friend Tile* TiledLayer::getSpareTileOrCreateOne(Point<SInt>);
    friend void TiledLayer::removeTileLayer(Tile&);
    friend void TiledLayer::insertTileLayer(Tile&);
    friend bool TiledLayer::isTileUsedByTask(Tile&);
    friend void TiledLayer::display();
    friend void TiledLayer::awaitVisiblePrerenderTasks();
    friend void TiledLayer::resizeTiles(Size<SInt>);
    friend void TiledLayer::moveContents(CGRect, CGSize);

  public:
    /// frame.origin()/maxTileSize
    STU_INLINE_T Point<SInt> location() const { return location_; }

    STU_INLINE_T Rect<SInt> frame() const { return frame_; }

    void render(CGFloat scale, CGFloat inverseScale, STUPredefinedCGImageFormat format,
                DrawingBlock drawingBlock)
    {
      image_ = PurgeableImage{SizeInPixels{Size<UInt32>{frame_.size()}}, -1, nil,
                              format, STUCGImageFormatOptionsNone,
                              [&](CGContext* const context) {
                                const auto frame = Rect<CGFloat>{frame_};
                                CGContextConcatCTM(context,
                                                   CGAffineTransform{.a = scale, .d = -scale,
                                                                     .tx = -frame.x.start,
                                                                     .ty =  frame.y.end});
                                drawingBlock(context, frame*inverseScale, &isCancelled_);
                              }};
    }

    bool hasDirtyFrame() const {
      return dirtyFrameCount_ != 0;
    }

    void clearDirtyFrames() {
      dirtyFrameCount_ = 0;
    }

    /// Whether the stale part of the image can be redrawn on its own: the layer shows a complete
    /// image and no task writes to it.
    bool canRedrawPartially() const {
      return layer_ && layerHasImage_ && !task_;
    }

    /// Marks the part of `pixelRectangle` inside the frame as stale. Stale parts that overlap or
    /// touch are combined; separate parts stay separate, so that distant edits do not redraw what
    /// lies between them, up to maximumDirtyFrameCount parts. Returns false, without changing
    /// anything, if the stale parts would cover at least half of the tile; redrawing the whole tile
    /// is cheaper then.
    [[nodiscard]]
    bool tryAddDirtyFrame(Rect<SInt> pixelRectangle) {
      STU_DEBUG_ASSERT(canRedrawPartially());
      Rect<SInt> addedFrame = pixelRectangle.intersection(frame_);
      if (addedFrame.isEmpty()) return true;
      Rect<SInt> frames[maximumDirtyFrameCount + 1];
      Int frameCount = 0;
      for (Int frameIndex = 0; frameIndex < dirtyFrameCount_; ++frameIndex) {
        frames[frameCount++] = dirtyFrames_[frameIndex];
      }
      // A combined frame can reach further frames, so repeat until nothing is combined.
      for (bool didCombine = true; didCombine;) {
        didCombine = false;
        for (Int frameIndex = 0; frameIndex < frameCount; ++frameIndex) {
          if (!overlapsOrTouches(frames[frameIndex], addedFrame)) continue;
          addedFrame = addedFrame.convexHull(frames[frameIndex]);
          frames[frameIndex] = frames[--frameCount];
          didCombine = true;
          break;
        }
      }
      frames[frameCount++] = addedFrame;
      if (frameCount > maximumDirtyFrameCount) {
        // Too many separate parts: draw the smallest rectangle containing all of them.
        for (Int frameIndex = 1; frameIndex < frameCount; ++frameIndex) {
          frames[0] = frames[0].convexHull(frames[frameIndex]);
        }
        frameCount = 1;
      }
      Int64 dirtyArea = 0;
      for (Int frameIndex = 0; frameIndex < frameCount; ++frameIndex) {
        dirtyArea += Int64{frames[frameIndex].width()}*frames[frameIndex].height();
      }
      const Int64 frameArea = Int64{frame_.width()}*frame_.height();
      if (2*dirtyArea >= frameArea) return false;
      for (Int frameIndex = 0; frameIndex < frameCount; ++frameIndex) {
        dirtyFrames_[frameIndex] = frames[frameIndex];
      }
      dirtyFrameCount_ = narrow_cast<UInt8>(frameCount);
      return true;
    }

    static bool overlapsOrTouches(Rect<SInt> first, Rect<SInt> second) {
      return first.x.start <= second.x.end && second.x.start <= first.x.end
          && first.y.start <= second.y.end && second.y.start <= first.y.end;
    }

    /// Replaces the image with a copy whose dirty frames are drawn again, one drawing call per
    /// frame. Returns false if the cached pixels are unavailable; the caller must then render the
    /// whole tile.
    [[nodiscard]]
    bool renderDirtyFrame(CGFloat scale, CGFloat inverseScale, DrawingBlock drawingBlock) {
      STU_DEBUG_ASSERT(hasDirtyFrame());
      const auto frame = Rect<CGFloat>{frame_};
      PurgeableImage image = PurgeableImage::copyingPixels(image_, [&](CGContext* const context) {
        CGContextConcatCTM(context, CGAffineTransform{.a = scale, .d = -scale,
                                                      .tx = -frame.x.start, .ty = frame.y.end});
        for (Int frameIndex = 0; frameIndex < dirtyFrameCount_; ++frameIndex) {
          const CGRect dirtyRectangle = Rect<CGFloat>{dirtyFrames_[frameIndex]}*inverseScale;
          CGContextSaveGState(context);
          CGContextClipToRect(context, dirtyRectangle);
          CGContextClearRect(context, dirtyRectangle);
          drawingBlock(context, dirtyRectangle, &isCancelled_);
          CGContextRestoreGState(context);
        }
      });
      if (!image) return false;
      image_ = std::move(image);
      return true;
    }

    /// Renders the tile on a background queue. `completion` runs on that queue afterwards, also
    /// when the tile was abandoned in the meantime.
    void startPrerenderTask(CGFloat scale, CGFloat inverseScale, STUPredefinedCGImageFormat format,
                            DrawingBlock drawingBlock, dispatch_block_t completion)
    {
      STU_TRACE("Prerender (%i, %i)", location_.x, location_.y);
      STU_DEBUG_ASSERT(drawingBlock != nullptr);
      STU_DEBUG_ASSERT(!task_);
      STU_DEBUG_ASSERT(!isCancelled_);
      STU_DEBUG_ASSERT(status_.load(std::memory_order_relaxed) == Status::notUsedByTask);
      status_.store(Status::usedByTask, std::memory_order_relaxed);
      task_ = dispatch_block_create(DISPATCH_BLOCK_INHERIT_QOS_CLASS, ^{
        if (!isCancelled_) {
          render(scale, inverseScale, format, drawingBlock);
        }
        Status expected = Status::usedByTask;
        if (!status_.compare_exchange_strong(expected, Status::notUsedByTask,
                                             std::memory_order_release, std::memory_order_acquire))
        {
          STU_ASSERT(expected == Status::usedByTaskAndAbandoned);
          destroyAndFree(this);
        }
        completion();
      });
      STU_STATIC_CONST_ONCE(dispatch_queue_t, queue,
                            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
      STU_ANALYZER_ASSUME(queue != nullptr);
      dispatch_async(queue, task_);
    }

    bool tryMakeNonPurgeableUntilNextCGImageIsCreated() {
      if (task_) return true;
    #if STU_TRACE_TILED_LAYER
      const bool wasPurgeable = image_ && !image_.isNonPurgeableUntilNextCGImageIsCreated();
    #endif
      const bool result = image_.tryMakeNonPurgeableUntilNextCGImageIsCreated();
    #if STU_TRACE_TILED_LAYER
      if (wasPurgeable) {
        if (result) {
          STU_TRACE("Made image non-purgeable (%i, %i)", location_.x, location_.y);
        } else {
          STU_TRACE("Image was purged (%i, %i)", location_.x, location_.y);
        }
      }
    #endif
      return result;
    }

    bool hasLayer() const {
      return layer_ != nil;
    }

    bool layerHasImage() const {
      return layerHasImage_;
    }

    bool trySetLayerImage() {
      STU_DEBUG_ASSERT(hasLayer() && !layerHasImage_);
      if (task_) return false;
      if (const RC<CGImage> cgImage = image_.createCGImage()) {
        layerHasImage_ = true;
        layer_.contents = (__bridge id)cgImage.get();
        return true;
      }
      return false;
    }

    void clearLayerImage() {
      if (!layerHasImage_) return;
      layerHasImage_ = false;
      layer_.contents = nil;
    }

    /// Cancels any in-flight pre-render task, clears the cached image and layer contents.
    /// The tile object and its layer are preserved for reuse.
    void invalidate() {
      if (task_) {
        isCancelled_.setCancelled();
      }
      awaitTask();
      isCancelled_.clear();
      clearLayerImage();
      image_ = PurgeableImage();
      dirtyFrameCount_ = 0;
    }

  private:
    bool isUsedByTask() {
      if (task_ == nil) return false;
      const Status status = status_.load(std::memory_order_relaxed);
      if (status != Status::notUsedByTask) {
        STU_DEBUG_ASSERT(status == Status::usedByTask);
        return true;
      }
      status_.load(std::memory_order_acquire);
      task_ = nil;
      return false;
    }

    void setLayerImage() {
      const bool success = trySetLayerImage();
    #if DEBUG
      STU_ASSERT(success);
    #else
      discard(success);
    #endif
    }

    void awaitTask() {
      if (isUsedByTask()) {
        dispatch_block_wait(task_, DISPATCH_TIME_FOREVER);
        task_ = nil;
      }
    }

    void awaitTaskAndSetLayerImage() {
      STU_ASSERT(task_);
      awaitTask();
      setLayerImage();
    }

    friend bool TiledLayer::abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt(Tile&, bool);

    /// @pre !task_ || !layer_
    [[nodiscard]]
    bool abandonIfTaskIsRenderingElseMakeItPurgeableOrDeleteIt(bool deleteImage) {
      if (isUsedByTask()) {
        STU_ASSERT(!layer_);
        isCancelled_.setCancelled();
        Status expected = Status::usedByTask;
        if (status_.compare_exchange_strong(expected, Status::usedByTaskAndAbandoned,
                                            std::memory_order_release, std::memory_order_acquire))
        {
          STU_TRACE("Abandoned task (%i, %i)", location_.x, location_.y);
          return true;
        }
        isCancelled_.clear();
        task_ = nil;
        deleteImage = true;
      }
      if (image_) {
        clearLayerImage();
        if (deleteImage) {
          STU_TRACE("Deleted image (%i, %i)", location_.x, location_.y);
          image_ = PurgeableImage();
        } else {
          STU_TRACE_IF(image_.isNonPurgeableUntilNextCGImageIsCreated(),
                       "Made image purgeable (%i, %i)", location_.x, location_.y);
          image_.makePurgeableOnceAllCGImagesAreDestroyed();
        }
      }
      return false;
    }
  };

  // MARK: - Releasing memory after memory warnings or when the application enters the background

  static TiledLayer* lastTiledLayer;

  template <typename F, EnableIf<isCallable<F&&, void(TiledLayer&)>> = 0>
  static void forAllTiledLayers(F&& f) {
    STU_ASSERT(is_main_thread());
    TiledLayer* layer = lastTiledLayer;
    while (layer) {
      TiledLayer* const previous = layer->previousTiledLayer_;
      f(*layer);
      layer = previous;
    }
  }

  STU_NO_INLINE
  static void releaseMemoryOfAllTiledLayers() {
    forAllTiledLayers([](TiledLayer& layer){
      layer.releaseMemory();
    });
  }

  void releaseMemory() {
    // Stop continuing prerendering, which would pin and redraw the released tiles right away.
    prerenderDirection_ = Point<SInt>{};
    if (!visibleBoundsObserver_.screen()) {
      removeAllTiles();
      setNeedsLayout();
    } else {
      forEachTileIn(tileRect_, [&](Point<SInt> location, Tile*& tile) {
        if (visibleTileRect_.contains(location) || !tile) return;
        removeTileLayer(*tile);
        if (abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt(*tile, false)) {
          tile = nullptr;
        }
      });
    }
    removeSpareLayersFromSuperLayer();
    spareLayers_.removeAll();
    spareLayers_.trimFreeCapacity();
    removeSpareTiles();
    spareTiles_.trimFreeCapacity();
    tempTileVector_.trimFreeCapacity();
    tiles_.trimFreeCapacity();
  }

  static bool applicationDidEnterBackground;

  static void registerTiledLayer(TiledLayer& layer) {
    STU_ASSERT(is_main_thread());

    STU_ASSERT(!layer.nextTiledLayer_ && !layer.previousTiledLayer_);
    layer.previousTiledLayer_ = lastTiledLayer;
    if (layer.previousTiledLayer_) {
      layer.previousTiledLayer_->nextTiledLayer_ = &layer;
    }
    layer.lastTiledLayer = &layer;

    static bool didRegisterForNotifications = false;
    if (STU_UNLIKELY(!didRegisterForNotifications)) {
      didRegisterForNotifications = true;
#if TARGET_OS_IPHONE
        NSNotificationCenter* const notificationCenter = NSNotificationCenter.defaultCenter;
        NSOperationQueue* const mainQueue = NSOperationQueue.mainQueue;
        [notificationCenter addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          applicationDidEnterBackground = true;
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:UIApplicationWillEnterForegroundNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          applicationDidEnterBackground = false;
        }];
#endif
        
#if TARGET_OS_OSX
        [STUMemoryPressureMonitor startIfNeeded];
        NSNotificationCenter* const notificationCenter = NSNotificationCenter.defaultCenter;
        NSOperationQueue* const mainQueue = NSOperationQueue.mainQueue;
        [notificationCenter addObserverForName:STUDidReceiveMemoryPressureNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:NSApplicationDidHideNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          forAllTiledLayers([](TiledLayer& tiledLayer) {
            tiledLayer.setNeedsLayout();
          });
        }];
#endif
    }
  }

  static void deregisterTiledLayer(TiledLayer& layer) {
    STU_ASSERT(is_main_thread());
    if (layer.previousTiledLayer_) {
      layer.previousTiledLayer_->nextTiledLayer_ = layer.nextTiledLayer_;
    }
    if (layer.nextTiledLayer_) {
      layer.nextTiledLayer_->previousTiledLayer_ = layer.previousTiledLayer_;
    } else {
      STU_ASSERT(lastTiledLayer == &layer);
      lastTiledLayer = layer.previousTiledLayer_;
    }
    layer.previousTiledLayer_ = nullptr;
    layer.nextTiledLayer_ = nullptr;
  }

  // MARK: - Destructor and fields
public:
  ~TiledLayer() {
    deregisterTiledLayer(*this);
    removeAllTiles();
    STU_DEBUG_ASSERT(tiles_.isEmpty());
    removeSpareTiles();
  }

private:
  // Fields without initializer are zero-initialized.

  STUTiledLayer* __unsafe_unretained self;
  TiledLayer* previousTiledLayer_;
  TiledLayer* nextTiledLayer_;

  bool needsLayout_;
  bool isDisplaying_;
  /// Set when invalidateRect leaves a tile partly stale; layout() then checks that such tiles are
  /// still visible.
  bool mayHaveDirtyTilesOutsideTheVisibleArea_;
  bool needsDisplay_ : 1;
  bool sizeChanged_ : 1;
  bool contentsScaleChanged_ : 1;
#if TARGET_OS_OSX
  bool isHostViewFlipped_{true};
#endif
  STUPredefinedCGImageFormat imageFormat_{STUPredefinedCGImageFormatRGB};
  STUTileSizeMode tileSizeMode_{STUTileSizeModeAutomatic};
  CGSize customTileSize_{}; ///< In points. Only used when tileSizeMode_ == STUTileSizeModeCustom.

  enum PrerenderSectorIndex {
    bottomSectorIndex = 0, topSectorIndex, rightSectorIndex, leftSectorIndex
  };
  bool sectorPrerendered_[4];

  CGFloat contentsScale_{1};
  CGFloat screenScale_; ///< Updated by layout().
  CGFloat areaScale_{1};
  CGFloat zoomScale_{1}; ///< Is <= 1. Prevents excessive memory use during zoom out operations.
  CGFloat displayScale_{1}; ///< contentsScale_*zoomScale_
  CGFloat inverseDisplayScale_{1}; ///< 1/displayScale_
  CGSize layerSize_; ///< The tiled layer size in points.

  Size<SInt> size_; ///< The tiled layer size in pixels.
  Size<SInt> screenSize_; ///< The screen size in pixels.
  Size<SInt> tileSize_; ///< The maximum tile size in pixels.
  Rect<SInt> visibleBounds_; ///< The visible bounds in pixels. NOT clamped to Rect{{}, size_}.
  Point<SInt> lastVisibleBoundsCenterDelta_;

  Rect<SInt> tileRect_;
  SInt tileColumnCount_;
  Rect<SInt> keepLayerTileRect_;
  Rect<SInt> prerenderTileRect_;
  Rect<SInt> visibleTileRect_;

  PrerenderSlot prerenderSlots_[maximumPrerenderTaskCount];
  /// The sign of the last nonzero movement of the visible bounds center, per axis.
  Point<SInt> prerenderDirection_;

  LayerVisibleBoundsObserver visibleBoundsObserver_;

  Vector<Tile*> tiles_;
  Vector<Tile*> tempTileVector_;
  Vector<Tile*> spareTiles_;
  Vector<SpareTileLayer> spareLayers_;

  DrawingBlock drawingBlock_;
};

bool TiledLayer::applicationDidEnterBackground;
TiledLayer* TiledLayer::lastTiledLayer;

} // namespace stu_label;

using namespace stu_label;

@implementation STUTiledLayer {
  TiledLayer impl;
}

- (instancetype)init {
  if ((self = [super init])) {
    impl.init(self);
    const CGFloat scale = stu_mainScreenScale();
    [super setContentsScale:scale];
    impl.setContentsScale(scale);
#if TARGET_OS_OSX
    self.geometryFlipped = NO;
#endif
  }
  return self;
}

- (instancetype)initWithCoder:(NSCoder *)decoder {
  if ((self = [super initWithCoder:decoder])) {
    impl.init(self);
  }
  return self;
}

- (instancetype)initWithLayer:(id)layer {
  if ((self = [super initWithLayer:layer])) {
    STU_CHECK([layer isKindOfClass:STUTiledLayer.class]);
    impl.init(self);
    STUTiledLayer* const other = static_cast<STUTiledLayer*>(layer);
    impl.setDrawingBlock(other.drawingBlock);
    impl.setImageFormat(other.imageFormat);
    impl.setCustomTileSize(other.customTileSize);
    impl.setTileSizeMode(other.tileSizeMode);
    // The other parameters have already been set by the base class initializer.
  }
  return self;
}

- (STUTileDrawingBlock)drawingBlock {
  return impl.drawingBlock();
}
- (void)setDrawingBlock:(STUTileDrawingBlock)drawingBlock {
  impl.setDrawingBlock(drawingBlock);
}

- (STUPredefinedCGImageFormat)imageFormat {
  return impl.imageFormat();
}
- (void)setImageFormat:(STUPredefinedCGImageFormat)imageFormat {
  impl.setImageFormat(imageFormat);
}

- (STUTileSizeMode)tileSizeMode {
  return impl.tileSizeMode();
}
- (void)setTileSizeMode:(STUTileSizeMode)tileSizeMode {
  impl.setTileSizeMode(tileSizeMode);
}

- (CGSize)customTileSize {
  return impl.customTileSize();
}
- (void)setCustomTileSize:(CGSize)customTileSize {
  impl.setCustomTileSize(customTileSize);
}

- (void)setContentsFormat:(NSString* __unsafe_unretained)contentsFormat {
  [super setContentsFormat:contentsFormat];
  impl.setImageFormat(contentsImageFormat(contentsFormat, STUPredefinedCGImageFormatRGB));
}

- (void)setContentsScale:(CGFloat)contentsScale {
  contentsScale = clampDisplayScaleInput(contentsScale);
  [super setContentsScale:contentsScale];
  impl.setContentsScale(contentsScale);
}

- (void)setBounds:(CGRect)bounds {
  bounds = clampRectInput(bounds);
  [super setBounds:bounds];
  impl.setSize(CGSize{max(0.f, min(0.f, bounds.origin.x) + bounds.size.width),
                      max(0.f, min(0.f, bounds.origin.y) + bounds.size.height)});
}

- (void)setNeedsRedraw {
  impl.invalidateAllTiles();
}

- (void)setNeedsRedrawInRect:(CGRect)rect {
  impl.invalidateRect(rect);
}

- (void)moveContentsInRect:(CGRect)sourceRectangle byOffset:(CGSize)offset {
  impl.moveContents(sourceRectangle, offset);
}

- (void)layoutSublayers {
  [super layoutSublayers];
  impl.layout();
}

- (void)display {
  impl.display();
}

- (void)stu_prerenderTaskDidFinish {
  impl.prerenderTaskDidFinish();
}

@end
