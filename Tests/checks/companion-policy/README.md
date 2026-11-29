# `companion-policy`

**Checks:** input-only companion mode's pure rules (`iOSClient/CompanionPolicy.swift`, `SPEC-companion.md`): outgoing kind whitelist across all 256 raw message kinds (only hello 23, input 8, gesture 28, ping 10 and clientStats 12 allowed; selectSource 6, launchApp 7, viewport 9, windowCommand 15, changeSettings 17, pairingWanted 21, pressMenuItem 25, fetchMenu 27, clipboard 32, keyframeRequest 44 and nextDisplay 47 all rejected); incoming drop list (video parameterSets 0, frame 1, audio 43, thumbnails/icons/cursor/clipboard/menus dropped; windowList 2 and macPointer 26 kept); active-source header label for locked, other-user, Desktop, window and none; software keyboard overlap and compression threshold; and trackpad verticalSpan sizing.

**Compiles:** `iOSClient/CompanionPolicy.swift` and `Sources/StreamProtocol/*.swift` (via `module.txt` and `../module.py`)
