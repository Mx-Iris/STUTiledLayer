// Copyright 2026 STUTiledLayer

#import "STUMemoryPressureMonitor.h"

#if TARGET_OS_OSX

#import <dispatch/dispatch.h>

NSNotificationName const STUDidReceiveMemoryPressureNotification =
    @"STUDidReceiveMemoryPressureNotification";

@implementation STUMemoryPressureMonitor

+ (void)startIfNeeded {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_source_t source = dispatch_source_create(
            DISPATCH_SOURCE_TYPE_MEMORYPRESSURE, 0,
            DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL,
            dispatch_get_main_queue());
        if (!source) return;
        dispatch_source_set_event_handler(source, ^{
            [NSNotificationCenter.defaultCenter
                postNotificationName:STUDidReceiveMemoryPressureNotification
                              object:nil];
        });
        dispatch_activate(source);
        // Source lives forever — intentionally no cancel/release.
    });
}

@end

#endif
