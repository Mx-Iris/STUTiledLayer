// Copyright 2018 Stephan Tolksdorf
// Copyright 2024–2026 Mx-Iris

#import "CoreAnimationUtils.hpp"

#import "Once.hpp"

namespace stu_label {

STUWindow* window(CALayer* __unsafe_unretained layer) {
  STU_STATIC_CONST_ONCE(Class, uiViewClass, STUView.class);
  do {
    if (const __unsafe_unretained id delegate = layer.delegate;
        [delegate isKindOfClass:uiViewClass])
    {
        STUView* __unsafe_unretained const view = static_cast<STUView*>(delegate);
      if (view.layer == layer) {
        return view.window;
      }
    }
  } while ((layer = layer.superlayer));
  return nil;
}

STUPredefinedCGImageFormat contentsImageFormat(NSString* __unsafe_unretained contentsFormat,
                                               STUPredefinedCGImageFormat fallbackFormat)
{
  if (contentsFormat == kCAContentsFormatGray8Uint) {
    return STUPredefinedCGImageFormatGrayscale;
  } else if (contentsFormat == kCAContentsFormatRGBA16Float) {
    return STUPredefinedCGImageFormatExtendedRGB;
  } else if (contentsFormat == kCAContentsFormatRGBA8Uint) {
    return STUPredefinedCGImageFormatRGB;
  }
  if ([contentsFormat isEqualToString:kCAContentsFormatGray8Uint]) {
    return STUPredefinedCGImageFormatGrayscale;
  } else if ([contentsFormat isEqualToString:kCAContentsFormatRGBA16Float]) {
    return STUPredefinedCGImageFormatExtendedRGB;
  } else if ([contentsFormat isEqualToString:kCAContentsFormatRGBA8Uint]) {
    return STUPredefinedCGImageFormatRGB;
  }
  return fallbackFormat;
}

void setContentsImageFormat(CALayer* __unsafe_unretained layer, STUPredefinedCGImageFormat format) {
  NSString* __unsafe_unretained formatString = nil;
  switch (format) {
  case STUPredefinedCGImageFormatRGB:
    formatString = kCAContentsFormatRGBA8Uint;
    break;
  case STUPredefinedCGImageFormatExtendedRGB:
    formatString = kCAContentsFormatRGBA16Float;
    break;
  case STUPredefinedCGImageFormatGrayscale:
    formatString = kCAContentsFormatGray8Uint;
    break;
  default:
    STU_DEBUG_ASSERT(false && "invalid STUPredefinedCGImageFormat");
    formatString = kCAContentsFormatRGBA8Uint;
  }
  layer.contentsFormat = formatString;
}

} // namespace stu_label

#if TARGET_OS_OSX
// Keep the category with referenced functions so static linking includes it.
@implementation NSView (STUMultiplePlatformAdapter_AppKit)
+ (CGFloat)inheritedAnimationDuration {
  return 0;
}
@end
#endif
