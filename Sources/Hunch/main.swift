import AppKit

let arguments = CommandLine.arguments.dropFirst()
let delegate = AppDelegate()
switch arguments.first {
case "--selftest":
    Task { exit(await Checks.selfTest() ? 0 : 1) }
    dispatchMain()
case "--snapshot":
    NSApplication.shared.setActivationPolicy(.prohibited)
    let folder = URL(filePath: arguments.last ?? ".")
    Task { await Checks.snapshot(to: folder); exit(0) }
    NSApp.run()
case "--icon":
    NSApplication.shared.setActivationPolicy(.prohibited)
    let file = URL(filePath: arguments.last ?? "icon.png")
    Task { try? await Checks.icon.write(to: file); exit(0) }
    NSApp.run()
default:
    NSApplication.shared.delegate = delegate
    NSApp.setActivationPolicy(.accessory)
    NSApp.run()
}
