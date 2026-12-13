import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController {

    private var host: UIHostingController<KeyboardRootView>?

    override func viewDidLoad() {
        super.viewDidLoad()

        let root = KeyboardRootView(
            onInsert: { [weak self] text in
                self?.textDocumentProxy.insertText(text)
            },
            onDelete: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
            },
            onNewline: { [weak self] in
                self?.textDocumentProxy.insertText("\n")
            },
            onSpace: { [weak self] in
                self?.textDocumentProxy.insertText(" ")
            },
            onNextKeyboard: { [weak self] in
                self?.advanceToNextInputMode()
            },
            readClipboard: {
                UIPasteboard.general.string
            },
            hasFullAccess: { [weak self] in
                self?.hasFullAccess ?? false
            }
        )

        let controller = UIHostingController(rootView: root)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        controller.view.backgroundColor = .clear
        addChild(controller)
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        controller.didMove(toParent: self)
        host = controller

        let height = view.heightAnchor.constraint(equalToConstant: 330)
        height.priority = UILayoutPriority(999)
        height.isActive = true
    }
}
