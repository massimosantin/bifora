import Foundation

/// How a program is started on this Mac to reach a server or a container:
/// `ssh` or `docker exec`, with what they need.
public struct RemoteLaunch: Sendable {
    public let executable: URL
    public let arguments: [String]
    /// Added to the environment of the program.
    public let environment: [String: String]

    public init(executable: URL, arguments: [String], environment: [String: String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }
}
