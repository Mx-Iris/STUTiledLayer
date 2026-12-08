// Copyright 2016–2018 Stephan Tolksdorf
// Copyright 2024–2026 Mx-Iris

#import "STUMainScreenProperties.h"

#import "stu/Assert.h"

#import <pthread.h>

#import <stdatomic.h>

#import "STUScreen.h"

#if TARGET_OS_IOS
  #define STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT 1
#else
  #define STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT 0
#endif

#if STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT
  #define STU_ATOMIC_IF_NOT_CONSTANT(Type) Type
#else
  #define STU_ATOMIC_IF_NOT_CONSTANT(Type) _Atomic(Type)
#endif

static STU_ATOMIC_IF_NOT_CONSTANT(CGFloat) mainScreenPortraitSizeWidth;
static STU_ATOMIC_IF_NOT_CONSTANT(CGFloat) mainScreenPortraitSizeHeight;
static STU_ATOMIC_IF_NOT_CONSTANT(CGFloat) mainScreenScale;
static STU_ATOMIC_IF_NOT_CONSTANT(STUDisplayGamut) mainScreenDisplayGamut;

static void updateMainScreenProperties(void) {
  STU_DEBUG_ASSERT(pthread_main_np() || [NSProcessInfo.processInfo.environment[@"XCODE_RUNNING_FOR_PREVIEWS"] isEqualToString:@"1"]);
  CGSize portraitSize;
  CGFloat scale;
  STUDisplayGamut displayGamut;
  STUScreen * const mainScreen = STUScreen.mainScreen;
  STU_ASSERT(mainScreen || !STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT);
  if (mainScreen) {
#if TARGET_OS_IPHONE
      portraitSize = mainScreen.fixedCoordinateSpace.bounds.size;
      scale = mainScreen.scale;
      if (@available(iOS 10, tvOS 10, *)) {
          displayGamut = (STUDisplayGamut)mainScreen.traitCollection.displayGamut;
      } else { // We don't try to support wide colors on an old iPad Pro running iOS 9.
          displayGamut = STUDisplayGamutSRGB;
      }
#endif
#if TARGET_OS_OSX
      portraitSize = mainScreen.frame.size;
      scale = mainScreen.backingScaleFactor;
      if ([mainScreen canRepresentDisplayGamut:NSDisplayGamutP3]) {
          displayGamut = STUDisplayGamutP3;
      } else {
          displayGamut = STUDisplayGamutSRGB;
      }
      
#endif
  } else {
      portraitSize = CGSizeZero;
      scale = 1;
      displayGamut = STUDisplayGamutSRGB;
  }

#if STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT
  #define store(var, value) var = value
#else
  #define store(var, value) atomic_store_explicit(&var, value, memory_order_relaxed)
#endif
  store(mainScreenPortraitSizeWidth, portraitSize.width);
  store(mainScreenPortraitSizeHeight, portraitSize.height);
  store(mainScreenScale, scale);
  store(mainScreenDisplayGamut, displayGamut);
#undef store
}

//#if TARGET_OS_IPHONE
@interface STUScreen (STUMainScreenProperties)
+ (void)load;
@end
@implementation STUScreen (STUMainScreenProperties)
+ (void)load {
  // We can't do this initialization lazily, because UIScreen must only be accessed on the
  // main thread. (Using `dispatch_sync(dispatch_get_main_queue(), ...)` would lead to a
  // deadlock when the main thread is waiting for the thread in which stu_mainScreen... is called
  // for the first time.)
  updateMainScreenProperties();
#if !STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT && !TARGET_OS_VISION
  NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
  NSOperationQueue * const mainQueue = NSOperationQueue.mainQueue;
  const __auto_type updateMainScreenPropertiesBlock = ^(NSNotification *note __unused) {
                                                         updateMainScreenProperties();
                                                       };
    
#if TARGET_OS_IPHONE
    [notificationCenter addObserverForName:UIScreenDidConnectNotification
                                    object:nil queue:mainQueue
                                usingBlock:updateMainScreenPropertiesBlock];
    [notificationCenter addObserverForName:UIScreenDidDisconnectNotification
                                    object:nil queue:mainQueue
                                usingBlock:updateMainScreenPropertiesBlock];
#endif
#if TARGET_OS_OSX
    [notificationCenter addObserverForName:NSScreenColorSpaceDidChangeNotification
                                    object:nil queue:mainQueue
                                usingBlock:updateMainScreenPropertiesBlock];
#endif
#endif
}
@end
//#endif

#if TARGET_OS_OSX
#endif

#if STU_MAIN_SCREEN_PROPERTIES_ARE_CONSTANT
  #define load(var) var
#else
  #define load(var) atomic_load_explicit(&var, memory_order_relaxed)
#endif

STU_EXPORT
CGSize stu_mainScreenPortraitSize(void) {
  return (CGSize){load(mainScreenPortraitSizeWidth), load(mainScreenPortraitSizeHeight)};
}

STU_EXPORT
CGFloat stu_mainScreenScale(void) {
  return load(mainScreenScale);
}

STU_EXPORT
STUDisplayGamut stu_mainScreenDisplayGamut(void) {
  return load(mainScreenDisplayGamut);
}

#undef load

// Keep the screen categories with referenced functions so static linking includes them.
#if TARGET_OS_IPHONE
#if TARGET_OS_VISION
@interface STUScreen ()
@property(nonatomic, weak, nullable) UIWindowScene *windowScene;
@end

@implementation STUScreen

- (instancetype)initWithWindowScene:(UIWindowScene *)windowScene {
    if (self = [super init]) {
        self.windowScene = windowScene;
    }
    return self;
}

+ (instancetype)mainScreen {
    UIWindowScene *windowScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            windowScene = (UIWindowScene *)scene;
        }
    }

    if (windowScene) {
        return [[STUScreen alloc] initWithWindowScene:windowScene];
    } else {
        return nil;
    }
}

- (id<UICoordinateSpace>)fixedCoordinateSpace {
    return self.windowScene.coordinateSpace;
}

- (CGRect)bounds {
    return self.windowScene.coordinateSpace.bounds;
}

- (CGFloat)scale {
    return 2.0;
}

- (UITraitCollection *)traitCollection {
    return self.windowScene.traitCollection;
}

@end
#endif

@implementation UIWindow (STUScreen)
- (STUScreen *)stu_screen {
#if TARGET_OS_VISION
    if (self.windowScene) {
        return [[STUScreen alloc] initWithWindowScene:self.windowScene];
    } else {
        return nil;
    }
#else
    return self.screen;
#endif
}
@end
#endif

#if TARGET_OS_OSX
@implementation NSScreen (STUScreen)

- (CGRect)bounds {
    return self.frame;
}

- (CGFloat)scale {
    return self.backingScaleFactor;
}

- (NSDisplayGamut)displayGamut {
    if ([self canRepresentDisplayGamut:NSDisplayGamutP3]) {
        return NSDisplayGamutP3;
    } else if ([self canRepresentDisplayGamut:NSDisplayGamutSRGB]) {
        return NSDisplayGamutSRGB;
    } else {
        return 0;
    }
}

@end

@implementation NSWindow (STUScreen)
- (STUScreen *)stu_screen {
    return self.screen;
}
@end
#endif
