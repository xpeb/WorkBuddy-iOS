import UIKit

// MARK: - UIKit 呈现辅助

enum UIKitPod {

    @MainActor
    static var activeWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    @MainActor
    static var topViewController: UIViewController? {
        var controller = activeWindow?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        if let navigation = controller as? UINavigationController {
            controller = navigation.visibleViewController
        }
        if let tab = controller as? UITabBarController, let selected = tab.selectedViewController {
            controller = selected
        }
        return controller
    }

    @MainActor
    @discardableResult
    static func present(_ viewController: UIViewController) -> Bool {
        guard let host = topViewController, host.view.window != nil else { return false }
        if let popover = viewController.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX,
                                        y: host.view.bounds.maxY - 40,
                                        width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        host.present(viewController, animated: true)
        return true
    }

    @MainActor
    static func presentFullScreen(_ viewController: UIViewController) {
        guard let host = topViewController, host.view.window != nil else { return }
        viewController.modalPresentationStyle = .fullScreen
        host.present(viewController, animated: true)
    }

    @MainActor
    static func share(_ url: URL) {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        present(controller)
    }
}
