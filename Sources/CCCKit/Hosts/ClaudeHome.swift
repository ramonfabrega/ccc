import Foundation

/// **An account is a Claude home**: the directory the harness keeps a login,
/// a daemon, its jobs and its transcripts under. `~/.claude` unless
/// `CLAUDE_CONFIG_DIR` names another, and the harness runs one daemon per
/// home — measured 2026-12-15 on 2.1.321 with two homes logged in at once:
/// `claude agents --json --all` answered 27 rows under `~/.claude` and 10
/// under `~/.claude-faro`, two daemon pids, the same row shape, and the
/// environment variable was the only difference between the two commands
/// (docs/EVIDENCE.md "two homes").
///
/// ccc's rule has two halves, and neither opens another home's files:
///
/// - **Where you stand is `local`.** A ccc process reads its own
///   environment once: the home it names is the one `local` means — the
///   roster it polls, the job files and transcripts it joins, the sessions
///   it spawns and attaches. A ccc typed inside a session of the second
///   home is therefore a client of the second home and of nothing else,
///   which is what `claude` typed there already is.
/// - **Another home is a host** (`Host.configDir`), and a host is a prefix
///   (CLAUDE.md, "one prefix per host"): the same words behind an exported
///   `CLAUDE_CONFIG_DIR`, run by a shell on this Mac or behind `ssh` on
///   another. Its rows, marks, worktrees and merges are answered by a ccc
///   standing in that home — the far side's own ccc, exactly as for a
///   remote Mac — so this process never reads a byte under it.
///
/// ccc's own files follow the same line: the default home keeps
/// `~/Library/Application Support/ccc`, every other home gets a directory
/// of its own beneath it (`supportDirectory`). Two daemons mint ids
/// independently, so a shared mark file would let each home's poll prune
/// the other's marks; a shared control socket would answer one home's
/// `ccc list` with the other's roster; and a shared spawn ledger would put
/// one account's work in a file another account's tools index.
public struct ClaudeHome: Sendable, Equatable {
    /// The variable the harness reads, and the only `CLAUDE*` variable a
    /// child of ccc keeps (`childEnvironment`).
    public static let variable = "CLAUDE_CONFIG_DIR"

    public var directory: URL
    /// `~/.claude`, however it was spelled.
    public var isDefault: Bool

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")
    }

    public static let `default` = ClaudeHome(directory: defaultDirectory, isDefault: true)

    public init(directory: URL, isDefault: Bool) {
        self.directory = directory
        self.isDefault = isDefault
    }

    /// The home at `path`, with a leading `~` read as this user's home.
    /// Naming `~/.claude` outright is the default home and not a second
    /// one: its files are where they always were.
    public init(path: String) {
        let user = FileManager.default.homeDirectoryForCurrentUser.path
        var expanded = path
        if expanded == "~" {
            expanded = user
        } else if expanded.hasPrefix("~/") {
            expanded = user + expanded.dropFirst(1)
        }
        let url = URL(filePath: expanded).standardizedFileURL
        self.directory = url
        self.isDefault = Self.spelling(url) == Self.spelling(Self.defaultDirectory.standardizedFileURL)
    }

    private static func spelling(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// The home `environment` stands in.
    public static func standing(environment: [String: String]) -> ClaudeHome {
        guard let named = environment[variable], !named.isEmpty else { return .default }
        return ClaudeHome(path: named)
    }

    /// The home this process stands in.
    public static var current: ClaudeHome { standing(environment: ProcessInfo.processInfo.environment) }

    public var path: String { Self.spelling(directory) }

    /// The daemon's job files: `<home>/jobs/<id>/state.json`.
    public var jobsDirectory: URL { directory.appending(path: "jobs") }

    /// The path with this user's home written `~`, the way a person types
    /// it and the way a line in a file should carry it.
    public var tilde: String {
        let user = FileManager.default.homeDirectoryForCurrentUser.path
        if path == user { return "~" }
        if path.hasPrefix(user + "/") { return "~" + path.dropFirst(user.count) }
        return path
    }

    /// What a record says about which account it belongs to: nothing for
    /// the default home, the home's path otherwise. A reader that keeps to
    /// one account skips every line where this is set.
    public var label: String? { isDefault ? nil : tilde }

    /// A directory name no other home shares: the path with every
    /// character outside `[A-Za-z0-9]` turned to `-`, the harness's own
    /// spelling of a cwd as a well.
    public var slug: String {
        String(path.unicodeScalars.map { scalar -> Character in
            let keep = scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar))
            return keep ? Character(scalar) : "-"
        })
    }

    /// Where ccc keeps its own files for this home.
    public var supportDirectory: URL {
        let root = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "ccc")
        return isDefault ? root : root.appending(path: "homes").appending(path: slug)
    }

    /// The path of one of ccc's files for the home this process stands in.
    public static func support(_ file: String) -> String {
        current.supportDirectory.appending(path: file).path
    }

    /// Why this process cannot answer for the home it stands in: the
    /// directory is not there. `nil` for the default home (the harness
    /// makes that one) and for a home that exists.
    ///
    /// A home that does not exist is not an empty roster. The harness
    /// answers `[]`, exit 0, for any path at all — measured 2026-12-15,
    /// when air's shell expanded `--config-dir ~/.claude-faro` to air's own
    /// `/Users/rf-air/.claude-faro`, studio was asked for a home under a
    /// user it does not have, and `ccc hosts check` printed `ok … 0
    /// sessions` (docs/EVIDENCE.md "the home that was air's").
    public var missing: String? {
        guard !isDefault else { return nil }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue { return nil }
        return "no Claude home at \(path) (\(Self.variable) names it): nothing has logged in there on this Mac"
    }

    /// `dir` as a host on another Mac should carry it. A shell expands an
    /// unquoted `~` before ccc is handed the word, so `--config-dir
    /// ~/.claude-work` arrives as *this* Mac's `/Users/me/.claude-work` —
    /// a path the far side has only when the two usernames match. Put
    /// back to `~/…`, it is the far shell's to expand, like every other
    /// remote path here. `nil` when the path was not under this home.
    public static func farSpelling(_ dir: String,
                                   user: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String? {
        guard !user.isEmpty, user != "/", dir.hasPrefix(user + "/") else { return nil }
        return "~" + dir.dropFirst(user.count)
    }

    /// The environment a `claude` child runs in: every `CLAUDE*` marker
    /// gone — a child that inherits `CLAUDE_CODE_CHILD_SESSION` keeps no
    /// transcript (docs/HARNESS.md experiment 1) — **except the home**.
    /// Until 2026-12-15 the home went with the rest, so a `ccc spawn`
    /// typed inside a second-home session started its child in
    /// `~/.claude`, on the other account.
    public static func childEnvironment(_ environment: [String: String]) -> [String: String] {
        environment.filter { !$0.key.hasPrefix("CLAUDE") || $0.key == variable }
    }

    /// The markers a PTY child must not see, as the blanks
    /// `PTY(extraEnvironment:)` overlays on this process's environment.
    public static func scrubbedMarkers(_ environment: [String: String]) -> [String: String] {
        var blanks: [String: String] = [:]
        for key in environment.keys where key.hasPrefix("CLAUDE") && key != variable { blanks[key] = "" }
        return blanks
    }

    /// The environment for a child that is handed its home in its own
    /// words (`ClaudeCLI.hop`): nothing of this process's home or markers
    /// may ride along — **and none of ccc's own overrides**. `CCC_*`
    /// names *this* home's files, and the child is a ccc standing in
    /// another: handed `CCC_CONTROL_SOCKET` it asks this process for its
    /// roster and gets this home's rows back under the other's name.
    /// Found 2026-12-15 by the guard that exists for exactly that answer
    /// (docs/EVIDENCE.md "two homes"). Over ssh nothing rides either, so
    /// the two hops now start from the same nothing.
    public static func foreignEnvironment(_ environment: [String: String]) -> [String: String] {
        environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("CCC_") }
    }
}
