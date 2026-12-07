// Copyright 2025-2026 Mx-Iris

#import "STUMemoryPressureMonitor.h"

#if TARGET_OS_OSX

#import <dispatch/dispatch.h>

NSNotificationName const STUDidReceiveMemoryPressureNotification =
    @"STUDidReceiveMemoryPressureNotification";

/// GCD cancels a source once its last external reference is released, so the source must stay
/// strongly referenced for as long as memory pressure events should be delivered.
static dispatch_source_t memoryPressureSource;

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
        // The source lives for the rest of the process and is never cancelled.
        memoryPressureSource = source;
    });
}

+ (BOOL)isMonitoring {
    return memoryPressureSource != nil && dispatch_source_testcancel(memoryPressureSource) == 0;
}

@end

#endif
