import SwiftUI
import UIKit

// What the Mac version (Mac Catalyst) needs on top of the iPhone and iPad app: a plain window with
// no title bar strip, keys from the keyboard, and columns that grow with the window.

enum TGMac {
    /// True in the Mac app. The iPhone and iPad app never takes these paths.
    static var isMac: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    /// How wide Sudoku's and Trail's one column is. The web's 480 on iPhone and iPad; on the Mac it
    /// grows with the window's height, so the board fills a big window instead of sitting small in
    /// the middle. `chrome` is the height of everything in the column that isn't the square board.
    static func column(in size: CGSize, chrome: CGFloat) -> CGFloat {
        guard isMac else { return 480 }
        return max(480, min(size.width - 32, size.height - chrome, 900))
    }
}

// MARK: - iPad

/// What the iPad needs: it is always on its side, so a game's board takes the height and its
/// controls go beside it, and the reading is a little bigger than on a phone.
enum TGPad {
    static var isPad: Bool { !TGMac.isMac && UIDevice.current.userInterfaceIdiom == .pad }

    /// True when there is room for a board with a column beside it: an iPad on its side.
    static func isWide(_ size: CGSize) -> Bool { isPad && size.width >= 900 && size.width > size.height * 1.15 }

    /// How wide a column of reading (leaders, awards, stats) and a tab bar may be: the web's 480
    /// on a phone, wider on an iPad.
    static var reading: CGFloat { isPad ? 680 : 480 }
}

extension View {
    /// On an iPad, text two sizes bigger than the reader's setting, since the screen is held
    /// farther away. Does nothing on iPhone and the Mac.
    @ViewBuilder
    func tgPadText() -> some View {
        if TGPad.isPad { modifier(TGPadText()) } else { self }
    }
}

private struct TGPadText: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        let all = DynamicTypeSize.allCases
        let at = all.firstIndex(of: size) ?? 3
        content.environment(\.dynamicTypeSize, all[min(at + 2, all.count - 1)])
    }
}

#if targetEnvironment(macCatalyst)
/// The Mac window: no title and no toolbar (Bee Kingdom's tabs would sit in it, over a game that's
/// meant to fill the window), and never smaller than the games can lay out in.
final class TGSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        scene.titlebar?.titleVisibility = .hidden
        scene.titlebar?.toolbar = nil
        scene.sizeRestrictions?.minimumSize = CGSize(width: 1100, height: 800)
    }
}
#endif

// MARK: - Keys

/// One key going down or coming up.
struct TGKey {
    enum Named { case up, down, left, right, delete, space, escape, enter }
    /// An arrow, Delete, Space, Escape or Return; nil for a key that types something else.
    let named: Named?
    /// What the key types, with Shift applied ("!" for Shift+1).
    let characters: String
    let shift: Bool

    init(named: Named?, characters: String, shift: Bool) {
        self.named = named
        self.characters = characters
        self.shift = shift
    }

    fileprivate init(_ key: UIKey) {
        named = switch key.keyCode {
        case .keyboardUpArrow: .up
        case .keyboardDownArrow: .down
        case .keyboardLeftArrow: .left
        case .keyboardRightArrow: .right
        case .keyboardDeleteOrBackspace, .keyboardDeleteForward: .delete
        case .keyboardSpacebar: .space
        case .keyboardEscape: .escape
        case .keyboardReturnOrEnter, .keypadEnter: .enter
        default: nil
        }
        characters = key.characters
        shift = key.modifierFlags.contains(.shift)
    }
}

extension View {
    /// On the Mac, sends the keyboard's keys to this screen: `down` returns whether it used the key,
    /// `up` hears every key let go. Keys held with Command go on to the menus. Does nothing on
    /// iPhone and iPad.
    @ViewBuilder
    func tgKeys(down: @escaping (TGKey) -> Bool, up: @escaping (TGKey) -> Void = { _ in }) -> some View {
        if TGMac.isMac {
            background(TGKeyCatcher(down: down, up: up).frame(width: 0, height: 0).accessibilityHidden(true))
        } else {
            self
        }
    }
}

extension View {
    /// On the Mac, reports where the pointer is over this view as it moves, button up or down, in
    /// this view's own coordinates. Does nothing on iPhone and iPad.
    @ViewBuilder
    func tgPointer(_ moved: @escaping (CGPoint) -> Void) -> some View {
        if TGMac.isMac {
            background(TGPointerWatcher(moved: moved).accessibilityHidden(true))
        } else {
            self
        }
    }
}

/// Watches the pointer from the window, so nothing drawn on top of the view gets in the way, and
/// takes no clicks itself.
private struct TGPointerWatcher: UIViewRepresentable {
    var moved: (CGPoint) -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.moved = moved }

    final class Watcher: UIView {
        var moved: (CGPoint) -> Void = { _ in }
        private var hover: UIHoverGestureRecognizer?
        private weak var watched: UIWindow?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not from a nib") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let hover { watched?.removeGestureRecognizer(hover) }
            hover = nil
            watched = window
            guard let window else { return }
            let h = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
            h.cancelsTouchesInView = false
            window.addGestureRecognizer(h)
            hover = h
        }

        @objc private func hovered(_ h: UIHoverGestureRecognizer) {
            guard h.state == .began || h.state == .changed else { return }
            let at = h.location(in: self)
            if bounds.contains(at) { moved(at) }
        }
    }
}

private struct TGKeyCatcher: UIViewRepresentable {
    var down: (TGKey) -> Bool
    var up: (TGKey) -> Void

    func makeUIView(context: Context) -> Catcher { Catcher() }

    func updateUIView(_ view: Catcher, context: Context) {
        view.down = down
        view.up = up
        view.takeKeys()
    }

    /// An empty view that holds the keyboard while its screen is up.
    final class Catcher: UIView {
        var down: (TGKey) -> Bool = { _ in false }
        var up: (TGKey) -> Void = { _ in }

        override var canBecomeFirstResponder: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.takeKeys() }
        }

        /// Takes the keyboard, unless someone is typing in a text field.
        func takeKeys() {
            guard window != nil, !isFirstResponder else { return }
            TGFirstResponder.current = nil
            UIApplication.shared.sendAction(#selector(UIResponder.tgReportFirstResponder), to: nil, from: nil, for: nil)
            if TGFirstResponder.current is UITextInput { return }
            becomeFirstResponder()
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var rest = Set<UIPress>()
            for press in presses {
                if let key = press.key, !key.modifierFlags.contains(.command), down(TGKey(key)) { continue }
                rest.insert(press)
            }
            if !rest.isEmpty { super.pressesBegan(rest, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses { if let key = press.key { up(TGKey(key)) } }
            super.pressesEnded(presses, with: event)
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses { if let key = press.key { up(TGKey(key)) } }
            super.pressesCancelled(presses, with: event)
        }
    }
}

@MainActor
private enum TGFirstResponder {
    static weak var current: UIResponder?
}

private extension UIResponder {
    @objc func tgReportFirstResponder() { TGFirstResponder.current = self }
}
