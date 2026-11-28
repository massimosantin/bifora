import AppKit

// Started by an agent as its MCP server: no window, a bridge between the
// agent and the Bifora the user sees.
if CommandLine.arguments.dropFirst().first == "--mcp" {
    MCPBridge.run()
    exit(0)
}

// Before anything shows a text.
Preferences.applyLanguageAtLaunch()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
