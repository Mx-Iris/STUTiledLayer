#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class RedrawDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Redraw"
    }
}
