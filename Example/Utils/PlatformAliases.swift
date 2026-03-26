#if os(iOS)
import UIKit
typealias PlatformView = UIView
typealias PlatformViewController = UIViewController
typealias PlatformScrollView = UIScrollView
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
typealias PlatformApplication = UIApplication
#elseif os(macOS)
import AppKit
typealias PlatformView = NSView
typealias PlatformViewController = NSViewController
typealias PlatformScrollView = NSScrollView
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
typealias PlatformApplication = NSApplication
#endif
