#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class CompareDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Compare"
    }
}
