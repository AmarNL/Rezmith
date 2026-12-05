import AppKit
import RHCore

// When launched with Resource Hacker command-line switches, behave as the command-line tool.
let cliArgs = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") && !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
if RHCommandLine.isCommandLineInvocation(cliArgs) {
    exit(RHCommandLine.run(cliArgs))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
