import AppKit
import BiforaCore

// Started by an agent as its MCP server: no window, a bridge between the
// agent and the Bifora the user sees.
if CommandLine.arguments.dropFirst().first == "--mcp" {
    MCPBridge.run()
    exit(0)
}

// Started as the `bifora` command: the request goes to the Bifora in
// front (or a new one), and this program ends at once.
if LaunchArguments.isCommandLine(CommandLine.arguments) {
    Preferences.applyLanguageAtLaunch()
    exit(LaunchCommandLine.run())
}

// Before anything shows a text.
Preferences.applyLanguageAtLaunch()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
