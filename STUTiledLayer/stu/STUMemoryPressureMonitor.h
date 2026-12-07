// Copyright 2025-2026 Mx-Iris

#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if TARGET_OS_OSX

FOUNDATION_EXTERN NSNotificationName const STUDidReceiveMemoryPressureNotification;

/// Bridges macOS GCD memory pressure events to NSNotification.
/// Call +startIfNeeded once; the monitor lives for the process lifetime.
@interface STUMemoryPressureMonitor : NSObject
+ (void)startIfNeeded;
/// Whether the memory pressure source is still registered with GCD.
+ (BOOL)isMonitoring;
@end

#endif
