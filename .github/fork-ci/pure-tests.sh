#!/bin/bash
# Runs the unit tests that need nothing from macOS (state machines, ordering,
# log files) as a throwaway Swift package, so they can be checked on Linux or
# without Xcode: .github/fork-ci/pure-tests.sh
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
PACKAGE=$(mktemp -d)
mkdir -p "$PACKAGE/Sources/DockDoor" "$PACKAGE/Tests/DockDoorTests"

sources=(
    "DockDoor/Utilities/OrderedMainActorQueue.swift"
    "DockDoor/Utilities/DebugLogFile.swift"
    "DockDoor/Utilities/DiagnosticsFormat.swift"
    "DockDoor/Utilities/Window Management/SwitcherActiveWindow.swift"
    "DockDoor/Utilities/Window Management/UserPresence.swift"
    "DockDoor/Utilities/Window Management/DisplayChangeCoalescer.swift"
)
tests=(
    OrderedMainActorQueueTests
    DebugLogFileTests
    DiagnosticsFormatTests
    SwitcherActiveWindowTests
    UserPresenceTests
    DisplayChangeCoalescerTests
)
for file in "${sources[@]}"; do cp "$file" "$PACKAGE/Sources/DockDoor/"; done
for name in "${tests[@]}"; do cp "DockDoorTests/$name.swift" "$PACKAGE/Tests/DockDoorTests/"; done

cat >"$PACKAGE/Package.swift" <<'PACKAGE_SWIFT'
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "DockDoorPure",
    targets: [
        .target(name: "DockDoor", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "DockDoorTests", dependencies: ["DockDoor"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
PACKAGE_SWIFT

swift test --package-path "$PACKAGE"
