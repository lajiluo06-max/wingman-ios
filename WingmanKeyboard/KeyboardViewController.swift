import UIKit
import SwiftUI

extension Notification.Name {
    /// 键盘每次弹出时发一次
    static let wingmanDidAppear = Notification.Name("wingman.keyboard.didAppear")
}

final class KeyboardViewController: UIInputViewController {

    private var host: UIHostingController<KeyboardRootView>?

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 每次键盘弹出都通知一次：界面据此看剪贴板里有没有新截图，有就直接生成
        NotificationCenter.default.post(name: .wingmanDidAppear, object: nil)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let root = KeyboardRootView(
            onInsert: { [weak self] text in
                self?.textDocumentProxy.insertText(text)
            },
            onDelete: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
            },
            onSend: { [weak self] in
                self?.textDocumentProxy.insertText("\n")
            },
            onDismiss: { [weak self] in
                self?.dismissKeyboard()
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
            readClipboardImage: {
                UIPasteboard.general.image
            },
            hasFullAccess: { [weak self] in
                self?.hasFullAccess ?? false
            }
        )

        let controller = UIHostingController(rootView: root)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        controller.view.backgroundColor = .clear
        // 268pt 是硬约束，多出来的部分宁可裁掉也不要抖动
        controller.view.clipsToBounds = true
        view.clipsToBounds = true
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

        let height = view.heightAnchor.constraint(equalToConstant: 268)
        height.priority = UILayoutPriority(999)
        height.isActive = true
    }
}
