//
//  STUMultiplePlatformAdapter.h
//  STUTiledLayer
//
//  Created by JH on 2024/12/16.
//  Copyright © 2024 STUTiledLayer. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "STUMultiplePlatformDefines.h"

#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#endif


#if TARGET_OS_OSX
@interface NSView (STUMultiplePlatformAdapter_AppKit)
@property (nonatomic, readonly, class) CGFloat inheritedAnimationDuration;
@end
#endif
