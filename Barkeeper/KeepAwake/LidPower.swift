import Foundation

enum LidError: Error { case cancelled, failed(String) }

/// The system setting that keeps a Mac running with its lid closed. Calls block: use them off the main thread.
protocol LidPowering: Sendable {
    /// Whether Barkeeper's own rule is installed.
    var isAuthorized: Bool { get }
    func authorize() throws
    func revoke() throws
    func isSleepDisabled() -> Bool
    func setSleepDisabled(_ on: Bool) throws
}

/// `pmset disablesleep` needs root. An administrator installs, once, a sudo rule for just that command.
struct LidPower: LidPowering {
    private static let rulePath = "/etc/sudoers.d/barkeeper-lid"

    static func rule(uid: uid_t) -> String {
        "#\(uid) ALL=(root) NOPASSWD: /usr/bin/pmset disablesleep 1, /usr/bin/pmset disablesleep 0\n"
    }

    static func parseSleepDisabled(_ output: String) -> Bool {
        output.split(separator: "\n").contains { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            return words.count == 2 && words[0] == "SleepDisabled" && words[1] == "1"
        }
    }

    /// Looks for the file: asking sudo would also count a rule another app installed.
    var isAuthorized: Bool { FileManager.default.fileExists(atPath: Self.rulePath) }

    func authorize() throws {
        // sudo ignores files with a dot in their name, so the rule only counts once checked and renamed.
        let rule = Self.rule(uid: getuid()).trimmingCharacters(in: .newlines)
        try runAsAdministrator("""
        set -e; mkdir -p /etc/sudoers.d; t=$(mktemp /etc/sudoers.d/.barkeeper-lid.XXXXXX); trap 'rm -f $t' EXIT; \
        echo '\(rule)' > $t; chown root:wheel $t; chmod 0440 $t; /usr/sbin/visudo -cf $t; mv -f $t \(Self.rulePath)
        """, prompt: L("Barkeeper wants to keep your Mac running with the lid closed."))
    }

    func revoke() throws {
        try runAsAdministrator("rm -f \(Self.rulePath)", prompt: L("Barkeeper wants to remove its lid permission."))
    }

    func isSleepDisabled() -> Bool {
        (try? run("/usr/bin/pmset", ["-g"])).map(Self.parseSleepDisabled) ?? false
    }

    func setSleepDisabled(_ on: Bool) throws {
        _ = try run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "disablesleep", on ? "1" : "0"])
    }

    /// `script` must not contain double quotes or backslashes.
    private func runAsAdministrator(_ script: String, prompt: String) throws {
        do {
            _ = try run("/usr/bin/osascript", [
                "-e", "on run argv", "-e", "do shell script \"\(script)\" with prompt (item 1 of argv) with administrator privileges",
                "-e", "end run", prompt,
            ])
        } catch LidError.failed(let text) where text.contains("-128") {
            throw LidError.cancelled
        }
    }

    private func run(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LidError.failed(text) }
        return text
    }
}
