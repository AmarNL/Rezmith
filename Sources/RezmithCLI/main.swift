import Foundation
import RezmithCore

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty {
    print(Help.main)
    exit(0)
}
exit(RHCommandLine.run(args))
