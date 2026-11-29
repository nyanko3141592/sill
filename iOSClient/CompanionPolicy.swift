import Foundation
import CoreGraphics
import StreamProtocol

/// Pure rules for Sill's input-only companion mode (SPEC-companion.md):
///
/// A companion device connects to an unmodified Mac host alongside a normal display client
/// (e.g., iPad mini for video + iPhone in landscape as a trackpad & keyboard). To avoid
/// fighting over the shared stream's viewport, active source, audio, menus or clipboard, a
/// companion session strictly restricts what goes on the wire and drops incoming video/audio
/// without decoding.
///
/// Pure: Foundation, CoreGraphics and StreamProtocol only, checked in `Tests/checks/companion-policy`.
enum CompanionPolicy {
    /// UserDefaults key for the persisted companion mode toggle (default off).
    static let modeKey = "Sill.companionMode"
    static let defaultOn = false

    /// Landscape trackpad share of the horizontal workspace width (~46%).
    static let landscapeTrackpadRatio: CGFloat = 0.46
    /// Keyboard overlap height (points) above which the companion UI enters its compressed
    /// above-keyboard layout. Ignores tiny hardware-keyboard shortcut bars.
    static let keyboardCompressionThreshold: CGFloat = 60
    /// Standard 16:10 reference aspect ratio matching `PhonePortraitLayout.aspect`.
    static let trackpadAspect: CGFloat = 1.6

    /// Whitelist of message kinds a companion session may send over a session connection:
    /// - kind 23 `hello` (with `audio == nil` so the Mac sends no audio)
    /// - kind 8 `input` (pointer, scroll, text, key)
    /// - kind 28 `gesture` (three-/four-finger trackpad gestures, without switching source)
    /// - kind 10 `ping` (RTT & liveness)
    /// - kind 12 `clientStats` (periodic stats)
    ///
    /// Everything else — including `selectSource` (6), `launchApp` (7), `viewport` (9),
    /// `windowCommand` (15), `changeSettings` (17), `pairingWanted` (21), `pressMenuItem` (25),
    /// `fetchMenu` (27), `clipboard` (32), `keyframeRequest` (44), `nextDisplay` (47) — is
    /// strictly forbidden on a companion session.
    static func allowsOutgoing(_ kind: StreamMessageKind) -> Bool {
        switch kind {
        case .hello, .input, .gesture, .ping, .clientStats:
            return true
        default:
            return false
        }
    }

    /// Incoming message kinds dropped immediately without decoding in companion mode.
    /// Keeps `.windowList` (2) for the active-source header and `.macPointer` (26) for the
    /// trackpad anchor & pointer preview, plus session control messages (`.pong`, `.tick`,
    /// `.hostSettings`, `.macInfo`, `.goodbye`).
    static func dropsIncoming(_ kind: StreamMessageKind) -> Bool {
        switch kind {
        case .parameterSets, .frame, .audio, .thumbnail, .appIcon, .cursorShape, .clipboard, .macMenu:
            return true
        default:
            return false
        }
    }

    /// Human-readable active source label for the companion header from kind 2 `windowList`.
    static func activeSourceLabel(active: StreamSource, windows: [WindowInfo], lockWhy: LockedMac.Why?) -> String {
        switch lockWhy {
        case .screenLocked:
            return "Mac Locked"
        case .otherUser:
            return "Another User Active"
        case nil:
            break
        }
        switch active {
        case .none:
            return "No active source"
        case .desktop:
            return "Desktop"
        case .window(let id):
            guard let w = windows.first(where: { $0.id == id }) else { return "Window" }
            let app = w.appName.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = w.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, !app.isEmpty, title != app { return "\(app) — \(title)" }
            if !title.isEmpty { return title }
            if !app.isEmpty { return app }
            return "Window"
        }
    }

    /// Vertical points occupied at the bottom of the companion view by the software keyboard.
    /// `keyboardFrame` is in screen coordinates (from UIKit keyboard notifications) and
    /// `screenOriginY` is the companion container's top edge in global/screen coordinates.
    static func keyboardOverlap(screenHeight: CGFloat, screenOriginY: CGFloat, keyboardFrame: CGRect?) -> CGFloat {
        guard screenHeight > 0, let kb = keyboardFrame, !kb.isNull, kb.height > 0 else { return 0 }
        let kbTopInView = kb.minY - screenOriginY
        return min(screenHeight, max(0, screenHeight - kbTopInView))
    }

    /// Whether the software keyboard occupies enough of the screen bottom to trigger the
    /// compressed above-keyboard layout.
    static func isKeyboardCompressed(overlap: CGFloat) -> Bool {
        overlap > keyboardCompressionThreshold
    }

    /// Vertical motion span for `TrackpadSurface`: matches `PhonePortraitLayout` (`width / 1.6`)
    /// when the pad is at least that tall, and falls back to the pad's own height (`nil`) when
    /// compressed above the keyboard so a single vertical stroke still covers the Mac display.
    static func verticalSpan(padSize: CGSize) -> CGFloat? {
        guard padSize.width > 0, padSize.height > 0 else { return nil }
        let span = padSize.width / trackpadAspect
        return padSize.height >= span ? span : nil
    }

    enum Copy {
        static let toggleTitle = "Input-only companion mode"
        static let connectSubtitle = "Trackpad & keyboard only (no video or audio)"
        static func settingsFootnote(device: String) -> String {
            "Connects this \(device) as an input-only trackpad and keyboard without requesting video, audio, viewport changes, or switching sources. Takes effect on your next connection."
        }
    }
}
