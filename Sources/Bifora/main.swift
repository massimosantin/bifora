import AppKit

// Before anything shows a text.
Preferences.applyLanguageAtLaunch()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
