//
//  STUMultiplePlatformAdapter.m
//  STULabel
//
//  Created by JH on 2024/12/16.
//  Copyright © 2024 STULabel. All rights reserved.
//

#import "STUMultiplePlatformAdapter.h"

#if TARGET_OS_OSX
@implementation NSView (STUMultiplePlatformAdapter_AppKit)
+ (CGFloat)inheritedAnimationDuration {
    return 0;
}
@end
#endif
