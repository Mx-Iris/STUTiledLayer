#if os(iOS)
import UIKit

class MainTabController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        viewControllers = createDemoViewControllers()
    }

    private func createDemoViewControllers() -> [UIViewController] {
        let gridViewController = GridDemoViewController()
        gridViewController.tabBarItem = UITabBarItem(title: "Grid", image: UIImage(systemName: "square.grid.3x3"), tag: 0)

        let textViewController = TextDemoViewController()
        textViewController.tabBarItem = UITabBarItem(title: "Text", image: UIImage(systemName: "doc.text"), tag: 1)

        let fractalViewController = FractalDemoViewController()
        fractalViewController.tabBarItem = UITabBarItem(title: "Fractal", image: UIImage(systemName: "sparkles"), tag: 2)

        let redrawViewController = RedrawDemoViewController()
        redrawViewController.tabBarItem = UITabBarItem(title: "Redraw", image: UIImage(systemName: "arrow.clockwise"), tag: 3)

        let compareViewController = CompareDemoViewController()
        compareViewController.tabBarItem = UITabBarItem(title: "Compare", image: UIImage(systemName: "square.split.2x1"), tag: 4)

        let tileSizeViewController = TileSizeDemoViewController()
        tileSizeViewController.tabBarItem = UITabBarItem(title: "Tile Size", image: UIImage(systemName: "square.resize"), tag: 5)

        return [gridViewController, textViewController, fractalViewController, redrawViewController, compareViewController, tileSizeViewController]
    }
}

#elseif os(macOS)
import AppKit

class MainTabController: NSTabViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar

        let demoEntries: [(String, String, NSViewController)] = [
            ("Grid", "square.grid.3x3", GridDemoViewController()),
            ("Text", "doc.text", TextDemoViewController()),
            ("Fractal", "sparkles", FractalDemoViewController()),
            ("Redraw", "arrow.clockwise", RedrawDemoViewController()),
            ("Compare", "square.split.2x1", CompareDemoViewController()),
            ("Tile Size", "square.resize", TileSizeDemoViewController()),
        ]

        for (title, imageName, viewController) in demoEntries {
            let tabItem = NSTabViewItem(viewController: viewController)
            tabItem.label = title
            tabItem.image = NSImage(systemSymbolName: imageName, accessibilityDescription: title)
            addTabViewItem(tabItem)
        }
    }
}
#endif
