import SwiftUI
import StreamProtocol

/// Input-only companion screen (SPEC-companion.md):
///
/// Turns an iPhone (primarily landscape) or iPad into a dedicated trackpad + keyboard controller
/// for a Mac that is already streaming to another device (e.g., iPad mini). Receives no video or
/// audio, sends no viewport/source/settings/menu/clipboard messages, and reuses `Trackpad` and
/// `InputOverlayView` (UITextInput Japanese IME + hardware keyboard) directly.
struct CompanionScreen: View {
    @ObservedObject var client: StreamClient
    @State private var keyboardShown = false
    @State private var latched: KeyModifiers = []
    @State private var overlay = InputOverlayProxy()
    @State private var heldCap = HeldCap()
    @ObservedObject private var keyboardFrame = KeyboardFrameMonitor.shared

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let overlap = CompanionPolicy.keyboardOverlap(
                screenHeight: geo.size.height,
                screenOriginY: origin.y,
                keyboardFrame: keyboardFrame.frame
            )
            let compressed = CompanionPolicy.isKeyboardCompressed(overlap: overlap)
            let availableHeight = max(0, geo.size.height - overlap)
            let landscape = geo.size.width > geo.size.height

            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    if landscape {
                        landscapeBody(width: geo.size.width, height: availableHeight, compressed: compressed)
                    } else {
                        portraitBody(width: geo.size.width, height: availableHeight, compressed: compressed)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            // Non-hit-testing UITextInput overlay for Japanese IME composition, software keyboard,
            // dictation, and hardware keyboard forwarding. Placed above the controls in the visible
            // area above the keyboard so `compositionLabel` renders visibly while all touches pass
            // straight through to Trackpad and buttons.
            .overlay(alignment: .top) {
                InputOverlay(
                    videoSize: .zero,
                    send: { client.sendInput($0) },
                    setOwnPointer: { client.setOwnPointer($0, from: $1) },
                    proxy: overlay,
                    isKeyboardShown: $keyboardShown,
                    latchedModifiers: latched,
                    onModifiersConsumed: { latched = [] },
                    sendGesture: { client.sendGesture($0, fingers: $1) },
                    macRepeatsKeys: { client.hostKeyRepeat != nil },
                    keyboardOnly: true
                )
                .frame(width: geo.size.width, height: availableHeight)
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            _ = KeyboardFrameMonitor.shared
            let proxy = overlay
            client.onCaretMayMove = { [weak proxy] in proxy?.caretMayHaveMoved() }
            overlay.update(takers: [])
        }
        .onDisappear {
            heldCap.releaseAll().forEach { client.sendFromKeyRow($0) }
            overlay.setKeyboard(shown: false)
        }
        .onChange(of: client.active) { _, _ in
            overlay.caretMayHaveMoved()
        }
        .onReceive(HardwareKeyboardMonitor.shared.$attached) { attached in
            overlay.update(attached: attached)
        }
        .onChange(of: keyboardShown) { _, _ in
            client.noteAction()
        }
    }

    // MARK: - Header

    private var macDisplayName: String {
        client.macName.isEmpty ? (client.hostName.isEmpty ? "Mac" : client.hostName) : client.macName
    }

    private var activeSourceText: String {
        CompanionPolicy.activeSourceLabel(active: client.active, windows: client.windows, lockWhy: client.lockWhy)
    }

    private var routeBadge: String {
        if let remote = client.remoteRoute { return remote.saved }
        if let route = client.route { return route.word }
        return "Companion"
    }

    private func header(compressed: Bool, showDisconnectLabel: Bool) -> some View {
        HStack(spacing: compressed ? 8 : 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(client.lockWhy == nil ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(macDisplayName)
                    .font(.system(size: compressed ? 12 : 13, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !compressed {
                    Text(routeBadge)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Palette.control))
                        .lineLimit(1)
                }
            }

            Text("·")
                .foregroundStyle(Palette.muted.opacity(0.6))

            Text(activeSourceText)
                .font(.system(size: compressed ? 12 : 13))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            PointerMiniPreview(point: client.companionPointer, compressed: compressed)

            Button(action: disconnect) {
                HStack(spacing: 4) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: compressed ? 14 : 15, weight: .medium))
                    if showDisconnectLabel && !compressed {
                        Text("Disconnect")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .foregroundStyle(Color(hex: 0xFF8A80))
                .padding(.horizontal, showDisconnectLabel && !compressed ? 10 : 8)
                .frame(height: compressed ? 24 : 28)
                .background(Capsule().fill(Palette.control))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Disconnect from \(macDisplayName)")
        }
        .padding(.horizontal, 12)
        .frame(height: compressed ? 28 : 38)
        .background(Palette.bar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
        }
    }

    // MARK: - Landscape (primary)

    private func landscapeBody(width: CGFloat, height: CGFloat, compressed: Bool) -> some View {
        let headerHeight: CGFloat = compressed ? 28 : 38
        let padH: CGFloat = compressed ? 8 : 12
        let padV: CGFloat = compressed ? 6 : 10
        let gap: CGFloat = compressed ? 8 : 12
        let innerWidth = max(0, width - padH * 2)
        let innerHeight = max(0, height - headerHeight - padV * 2)
        let trackpadWidth = max(0, (innerWidth - gap) * CompanionPolicy.landscapeTrackpadRatio)
        let rightWidth = max(0, innerWidth - gap - trackpadWidth)
        let padSize = CGSize(width: trackpadWidth, height: innerHeight)

        return VStack(spacing: 0) {
            header(compressed: compressed, showDisconnectLabel: true)

            HStack(spacing: gap) {
                trackpadView(size: padSize)
                    .frame(width: trackpadWidth, height: innerHeight)

                landscapeKeyPanel(width: rightWidth, height: innerHeight, compressed: compressed)
                    .frame(width: rightWidth, height: innerHeight)
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
        }
        .frame(width: width, height: height, alignment: .top)
    }

    private func landscapeKeyPanel(width: CGFloat, height: CGFloat, compressed: Bool) -> some View {
        let rowGap: CGFloat = compressed ? 6 : 10
        let keyGap: CGFloat = compressed ? 5 : 8

        return VStack(spacing: rowGap) {
            if compressed {
                let rowHeight = max(30, min(52, (height - rowGap) / 2))
                modifierAndControlRow(capHeight: rowHeight, gap: keyGap, compact: true)
                HStack(spacing: keyGap) {
                    arrowCaps(capHeight: rowHeight, gap: keyGap, compact: true)
                    keyboardCap(capHeight: rowHeight, compact: true, showLabel: false)
                }
                .frame(height: rowHeight)
            } else {
                let capHeight = max(44, min(60, (height - rowGap * 2) / 3))
                Spacer(minLength: 0)
                modifierAndControlRow(capHeight: capHeight, gap: keyGap, compact: false)
                arrowCaps(capHeight: capHeight, gap: keyGap, compact: false)
                    .frame(height: capHeight)
                HStack(spacing: keyGap) {
                    keyboardCap(capHeight: capHeight, compact: false, showLabel: true)
                    disconnectCap(capHeight: capHeight)
                }
                .frame(height: capHeight)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Portrait

    private func portraitBody(width: CGFloat, height: CGFloat, compressed: Bool) -> some View {
        let headerHeight: CGFloat = compressed ? 28 : 38
        let padH: CGFloat = compressed ? 10 : 14
        let padV: CGFloat = compressed ? 6 : 12
        let rowGap: CGFloat = compressed ? 6 : 10
        let keyGap: CGFloat = compressed ? 5 : 8
        let innerWidth = max(0, width - padH * 2)
        let innerHeight = max(0, height - headerHeight - padV * 2)

        let capHeight: CGFloat = compressed ? max(36, min(44, innerHeight * 0.16)) : 48
        let controlsHeight: CGFloat = compressed
            ? (capHeight * 2 + rowGap)
            : (capHeight * 3 + rowGap * 2)
        let trackpadHeight = max(60, innerHeight - controlsHeight - rowGap)
        let padSize = CGSize(width: innerWidth, height: trackpadHeight)

        return VStack(spacing: 0) {
            header(compressed: compressed, showDisconnectLabel: false)

            VStack(spacing: rowGap) {
                trackpadView(size: padSize)
                    .frame(width: innerWidth, height: trackpadHeight)

                modifierAndControlRow(capHeight: capHeight, gap: keyGap, compact: compressed)

                if compressed {
                    HStack(spacing: keyGap) {
                        arrowCaps(capHeight: capHeight, gap: keyGap, compact: true)
                        keyboardCap(capHeight: capHeight, compact: true, showLabel: false)
                    }
                    .frame(height: capHeight)
                } else {
                    arrowCaps(capHeight: capHeight, gap: keyGap, compact: false)
                        .frame(height: capHeight)
                    HStack(spacing: keyGap) {
                        keyboardCap(capHeight: capHeight, compact: false, showLabel: true)
                        disconnectCap(capHeight: capHeight)
                    }
                    .frame(height: capHeight)
                }
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
        }
        .frame(width: width, height: height, alignment: .top)
    }

    // MARK: - Trackpad

    private func trackpadView(size: CGSize) -> some View {
        Trackpad(
            send: { client.sendInput($0) },
            setPointer: { client.setOwnPointer($0, from: .trackpad) },
            feed: {
                let s = client.pointerFeedState
                return (s.anchor, s.reseeds)
            },
            onFingers: { client.trackpadFingers($0) },
            latched: latched,
            onModifiersConsumed: { latched = [] },
            verticalSpan: CompanionPolicy.verticalSpan(padSize: size),
            sendGesture: { client.sendGesture($0, fingers: $1) }
        )
    }

    // MARK: - Keys

    private func modifierAndControlRow(capHeight: CGFloat, gap: CGFloat, compact: Bool) -> some View {
        HStack(spacing: gap) {
            heldKeyCap(title: "esc", usage: HIDKey.escape, label: "Escape", compact: compact)
            heldKeyCap(title: "tab", usage: HIDKey.tab, label: "Tab", compact: compact)
            modifierCap(title: "ctrl", flag: .control, label: "Control", compact: compact)
            modifierCap(title: "opt", flag: .option, label: "Option", compact: compact)
            modifierCap(title: "cmd", flag: .command, label: "Command", compact: compact)
            modifierCap(title: "shift", flag: .shift, label: "Shift", compact: compact)
        }
        .frame(height: capHeight)
    }

    private func arrowCaps(capHeight: CGFloat, gap: CGFloat, compact: Bool) -> some View {
        HStack(spacing: gap) {
            arrowCap(symbol: "chevron.left", usage: HIDKey.leftArrow, label: "Left arrow", compact: compact)
            arrowCap(symbol: "chevron.down", usage: HIDKey.downArrow, label: "Down arrow", compact: compact)
            arrowCap(symbol: "chevron.up", usage: HIDKey.upArrow, label: "Up arrow", compact: compact)
            arrowCap(symbol: "chevron.right", usage: HIDKey.rightArrow, label: "Right arrow", compact: compact)
        }
    }

    private func heldKeyCap(title: String, usage: UInt16, label: String, compact: Bool) -> some View {
        keyCap(open: false, label: label, held: { touchKey(usage, down: $0) }, action: { activateKey(usage) }) {
            Text(title)
                .font(.system(size: compact ? 12 : 14, weight: .medium))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func arrowCap(symbol: String, usage: UInt16, label: String, compact: Bool) -> some View {
        keyCap(open: false, label: label, held: { touchKey(usage, down: $0) }, action: { activateKey(usage) }) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 15 : 17, weight: .semibold))
                .foregroundStyle(Palette.text)
        }
    }

    private func modifierCap(title: String, flag: KeyModifiers, label: String, compact: Bool) -> some View {
        let on = latched.contains(flag)
        return keyCap(
            open: on,
            label: on ? "\(label), held. Tap to release." : "\(label), hold for the next key",
            action: { latched.formSymmetricDifference(flag) }
        ) {
            Text(title)
                .font(.system(size: compact ? 12 : 14, weight: .medium))
                .foregroundStyle(on ? Palette.accent : Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func keyboardCap(capHeight: CGFloat, compact: Bool, showLabel: Bool) -> some View {
        keyCap(
            open: keyboardShown,
            label: keyboardShown ? "Hide the keyboard" : "Show the keyboard",
            action: { overlay.toggleKeyboard() }
        ) {
            HStack(spacing: 6) {
                Image(systemName: keyboardShown ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.system(size: compact ? 16 : 19, weight: .medium))
                if showLabel {
                    Text(keyboardShown ? "Hide Keyboard" : "Keyboard")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(keyboardShown ? Palette.accent : Palette.text)
        }
        .frame(height: capHeight)
    }

    private func disconnectCap(capHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return Button(action: disconnect) {
            HStack(spacing: 6) {
                Image(systemName: "power")
                    .font(.system(size: 16, weight: .semibold))
                Text("Disconnect")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color(hex: 0xFF8A80))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(Palette.control))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(height: capHeight)
        .accessibilityLabel("Disconnect from \(macDisplayName)")
    }

    @ViewBuilder
    private func keyCap<Content: View>(
        open: Bool,
        label: String,
        held: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let base = Button(action: action) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(shape.fill(open ? Palette.controlOpen : Palette.control))
                .contentShape(shape)
        }
        Group {
            if let held {
                base.buttonStyle(CompanionHeldCapStyle(pressed: held))
            } else {
                base.buttonStyle(.plain)
            }
        }
        .accessibilityLabel(label)
    }

    private func touchKey(_ usage: UInt16, down: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard down else {
            heldCap.touchUp(usage, at: now).forEach { client.sendFromKeyRow($0) }
            return
        }
        let events = heldCap.touchDown(usage, latched: latched, at: now)
        events.forEach { client.sendFromKeyRow($0) }
        if HeldCap.spendsLatch(events) { latched = [] }
    }

    private func activateKey(_ usage: UInt16) {
        let events = heldCap.activated(usage, latched: latched, at: ProcessInfo.processInfo.systemUptime)
        events.forEach { client.sendFromKeyRow($0) }
        if HeldCap.spendsLatch(events) { latched = [] }
    }

    private func disconnect() {
        heldCap.releaseAll().forEach { client.sendFromKeyRow($0) }
        overlay.setKeyboard(shown: false)
        client.disconnect()
    }
}

/// Held-key button style mirroring `PortraitStreamScreen`'s `HeldCapStyle`.
private struct CompanionHeldCapStyle: ButtonStyle {
    let pressed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in pressed(isPressed) }
    }
}

/// Miniature 16:10 indicator showing the current Mac/trackpad pointer position in normalized (0…1)
/// coordinates, fed by kind 26 `macPointer` and local trackpad movement.
private struct PointerMiniPreview: View {
    let point: CGPoint?
    let compressed: Bool

    var body: some View {
        let width: CGFloat = compressed ? 28 : 36
        let height: CGFloat = compressed ? 18 : 22
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        ZStack(alignment: .topLeading) {
            shape.fill(Palette.trackpad)
            if let p = point {
                let x = min(max(p.x, 0), 1) * (width - 4)
                let y = min(max(p.y, 0), 1) * (height - 4)
                Circle()
                    .fill(Palette.accent)
                    .frame(width: 4, height: 4)
                    .offset(x: x, y: y)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .accessibilityHidden(true)
    }
}
