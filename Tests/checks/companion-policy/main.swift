import Foundation
import CoreGraphics

var fails = 0, passes = 0
func check(_ name: String, _ ok: Bool) {
    if ok {
        passes += 1
        print("ok   \(name)")
    } else {
        fails += 1
        print("FAIL \(name)")
    }
}

// MARK: - Defaults

check("companion mode defaults to OFF", CompanionPolicy.defaultOn == false)
check("companion mode key is Sill.companionMode", CompanionPolicy.modeKey == "Sill.companionMode")

// MARK: - Outgoing whitelist (SPEC-companion.md §2)

let allowedKinds: Set<UInt8> = [
    StreamMessageKind.hello.rawValue,       // 23
    StreamMessageKind.input.rawValue,       // 8
    StreamMessageKind.gesture.rawValue,     // 28
    StreamMessageKind.ping.rawValue,        // 10
    StreamMessageKind.clientStats.rawValue, // 12
]

let forbiddenKinds: [(String, StreamMessageKind)] = [
    ("kind 6 selectSource", .selectSource),
    ("kind 7 launchApp", .launchApp),
    ("kind 9 viewport", .viewport),
    ("kind 15 windowCommand", .windowCommand),
    ("kind 17 changeSettings", .changeSettings),
    ("kind 19 pairRequest (pairing conn only)", .pairRequest),
    ("kind 21 pairingWanted", .pairingWanted),
    ("kind 25 pressMenuItem", .pressMenuItem),
    ("kind 27 fetchMenu", .fetchMenu),
    ("kind 32 clipboard", .clipboard),
    ("kind 44 keyframeRequest", .keyframeRequest),
    ("kind 47 nextDisplay", .nextDisplay),
    ("kind 255 unknown", .unknown),
]

for (label, kind) in forbiddenKinds {
    check("outgoing rejects \(label)", !CompanionPolicy.allowsOutgoing(kind))
}

var exhaustiveOK = true
for raw in UInt8.min...UInt8.max {
    if let kind = StreamMessageKind(rawValue: raw) {
        let expected = allowedKinds.contains(raw)
        if CompanionPolicy.allowsOutgoing(kind) != expected {
            exhaustiveOK = false
        }
    }
}
check("exhaustive check over all StreamMessageKind values matches exact 5-kind whitelist", exhaustiveOK)

// MARK: - Incoming drop rules (SPEC-companion.md §3)

let droppedIncoming: [StreamMessageKind] = [
    .parameterSets, .frame, .audio, .thumbnail, .appIcon, .cursorShape, .clipboard, .macMenu
]
let keptIncoming: [StreamMessageKind] = [
    .windowList, .macPointer, .pong, .tick, .hostSettings, .macInfo, .goodbye
]
check("drops video, audio, thumbnails, icons, cursor, clipboard and menus",
      droppedIncoming.allSatisfy { CompanionPolicy.dropsIncoming($0) })
check("keeps windowList (2), macPointer (26) and session control kinds",
      keptIncoming.allSatisfy { !CompanionPolicy.dropsIncoming($0) })

// MARK: - Active source label

let windows: [WindowInfo] = [
    WindowInfo(id: 10, title: "Apple", appName: "Safari", bundleID: "com.apple.Safari", width: 1200, height: 800),
    WindowInfo(id: 11, title: "Terminal", appName: "Terminal", bundleID: "com.apple.Terminal", width: 800, height: 600),
    WindowInfo(id: 12, title: "   ", appName: "Notes", bundleID: "com.apple.Notes", width: 800, height: 600),
]

check("active label: Desktop",
      CompanionPolicy.activeSourceLabel(active: .desktop, windows: windows, lockWhy: nil) == "Desktop")
check("active label: window with distinct app and title",
      CompanionPolicy.activeSourceLabel(active: .window(10), windows: windows, lockWhy: nil) == "Safari — Apple")
check("active label: window where title equals appName",
      CompanionPolicy.activeSourceLabel(active: .window(11), windows: windows, lockWhy: nil) == "Terminal")
check("active label: window with blank title falls back to appName",
      CompanionPolicy.activeSourceLabel(active: .window(12), windows: windows, lockWhy: nil) == "Notes")
check("active label: unknown window id falls back to Window",
      CompanionPolicy.activeSourceLabel(active: .window(999), windows: windows, lockWhy: nil) == "Window")
check("active label: none",
      CompanionPolicy.activeSourceLabel(active: .none, windows: windows, lockWhy: nil) == "No active source")
check("active label: screen locked overrides active source",
      CompanionPolicy.activeSourceLabel(active: .desktop, windows: windows, lockWhy: .screenLocked) == "Mac Locked")
check("active label: other user overrides active source",
      CompanionPolicy.activeSourceLabel(active: .window(10), windows: windows, lockWhy: .otherUser) == "Another User Active")

// MARK: - Keyboard overlap & compression

check("no keyboard -> 0 overlap, not compressed",
      CompanionPolicy.keyboardOverlap(screenHeight: 393, screenOriginY: 0, keyboardFrame: nil) == 0
      && !CompanionPolicy.isKeyboardCompressed(overlap: 0))
check("landscape software keyboard 198 pt tall at bottom of 393 pt screen",
      CompanionPolicy.keyboardOverlap(screenHeight: 393, screenOriginY: 0,
                                      keyboardFrame: CGRect(x: 0, y: 195, width: 852, height: 198)) == 198
      && CompanionPolicy.isKeyboardCompressed(overlap: 198))
check("small hardware keyboard shortcut bar (48 pt) does not trigger compression",
      CompanionPolicy.keyboardOverlap(screenHeight: 393, screenOriginY: 0,
                                      keyboardFrame: CGRect(x: 0, y: 345, width: 852, height: 48)) == 48
      && !CompanionPolicy.isKeyboardCompressed(overlap: 48))
check("offset screenOriginY adjusts keyboard overlap accurately",
      CompanionPolicy.keyboardOverlap(screenHeight: 740, screenOriginY: 59,
                                      keyboardFrame: CGRect(x: 0, y: 500, width: 393, height: 352)) == 299)
check("off-screen keyboard yields 0 overlap",
      CompanionPolicy.keyboardOverlap(screenHeight: 393, screenOriginY: 0,
                                      keyboardFrame: CGRect(x: 0, y: 420, width: 852, height: 198)) == 0)

// MARK: - Trackpad verticalSpan

check("tall trackpad uses width / 1.6 (existing PhonePortraitLayout convention)",
      CompanionPolicy.verticalSpan(padSize: CGSize(width: 320, height: 260)) == 200)
check("compressed trackpad shorter than width / 1.6 falls back to nil (its own height)",
      CompanionPolicy.verticalSpan(padSize: CGSize(width: 320, height: 120)) == nil)
check("zero trackpad size yields nil",
      CompanionPolicy.verticalSpan(padSize: .zero) == nil)

print("\(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
