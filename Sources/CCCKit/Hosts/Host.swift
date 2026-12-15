import Foundation

/// A machine ccc can reach. `local` is this Mac and is always present; every
/// other host is the same commands behind one `ssh` prefix (CLAUDE.md: "PTY
/// is always local; remote is the same command behind `ssh -t`"). No daemon
/// of ours runs on the far side — `claude` there is the harness, unmodified.
public struct Host: Codable, Sendable, Equatable, Identifiable {
    /// The address half of a `SessionRef`: what the user types in
    /// `ccc attach studio:a1b2`. Unique, and never contains `:`.
    public var name: String
    /// The ssh destination (`studio`, `ramon@air.tailnet.ts.net`, an
    /// `~/.ssh/config` alias). `nil` means this host is us.
    public var ssh: String?
    /// Absolute path of `claude` on the far side. Required for a remote host
    /// and measured, not assumed: experiment 3 (docs/HARNESS.md) found that a
    /// non-interactive ssh has no `claude` on PATH, so the bare name fails
    /// with `command not found` and the roster looks like an outage. Left
    /// unexpanded — `~/.local/bin/claude` is expanded by the *remote* login
    /// shell, which is why `validate` rejects anything that would need quotes.
    public var claude: String?
    /// Path of `ccc` on the far side, when it is installed there.
    ///
    /// This is what makes the model column work remotely. The model is a
    /// join against the session's transcript *file*, so it can only be read
    /// where that filesystem is; doing it from here would be one ssh round
    /// trip per row (~250 ms × 17 rows against a 2 s tick). Asking the far
    /// side's own `ccc list --json` instead does the join there and returns
    /// it inside the one round trip we already pay — no remote helper to
    /// deploy, no inline shell, and it is the same twin a human would type.
    ///
    /// `nil` falls back to `claude agents --json --all`, which is exactly
    /// v2 slice 1's behaviour: a correct roster with a blank model column.
    public var ccc: String?
    /// The far side's home directory, learned by `ccc hosts add` / `check`
    /// (`ClaudeCLI.home()`), so a cwd can be shortened with *that* Mac's
    /// `~` rather than this one's — the two differ as soon as the usernames
    /// do. `nil` until learned; a cwd is then shown in full, which is
    /// honest, rather than guessed.
    public var home: String?
    /// No banners for this host's sessions (v3, slice 2). The roster row,
    /// the status item's count and `ccc watch --all` still show them — a
    /// mute is about the interruption, not the information. `nil` and
    /// `false` are the same so an older file (which has no such key)
    /// reads as it always did; `ccc hosts mute|unmute` are the twins of
    /// the View menu's item, and this key is the hand-edit.
    public var mute: Bool?
    /// **The account**: the Claude home this host's sessions live under
    /// (`CLAUDE_CONFIG_DIR`), when it is not the one the far side's shell
    /// would pick by itself. Left unexpanded like `claude` — `~/.claude-faro`
    /// is the far shell's `~` to expand. With no `ssh` it is a second home
    /// on this Mac: a host whose hop is a local shell (`ClaudeHome`,
    /// `ClaudeCLI.hop`). `nil` is every host before 2026-12-15.
    public var configDir: String?

    public var id: String { name }
    /// This process answers for the host's sessions itself: it reads their
    /// job files and transcripts and runs `claude` directly. False for
    /// another Mac **and for another home on this one** — either way the
    /// rows come back from a ccc standing over there.
    public var isLocal: Bool { ssh == nil && configDir == nil }
    /// The host's filesystem is this Mac's — `local`, or a second home
    /// here. What a path means, as opposed to who reads the roster.
    public var isThisMac: Bool { ssh == nil }
    public var isMuted: Bool { mute == true }

    public init(name: String, ssh: String? = nil, claude: String? = nil, ccc: String? = nil, home: String? = nil,
                mute: Bool? = nil, configDir: String? = nil) {
        self.name = name
        self.ssh = ssh
        self.claude = claude
        self.ccc = ccc
        self.home = home
        self.mute = mute
        self.configDir = configDir
    }

    /// `cwd` with this host's home shortened to `~`. Local uses this
    /// process's home; a remote host needs `home` learned first.
    public func shortCwd(_ cwd: String) -> String {
        let home = isThisMac ? FileManager.default.homeDirectoryForCurrentUser.path : self.home
        guard let home, !home.isEmpty, home != "/" else { return cwd }
        if cwd == home { return "~" }
        if cwd.hasPrefix(home + "/") { return "~" + cwd.dropFirst(home.count) }
        return cwd
    }

    public static let localName = "local"
    public static let local = Host(name: localName)

    /// Why a host cannot be used, as the sentence to show. Checked when a
    /// host is added and again when the config is loaded, so a hand-edited
    /// file fails with the same words as `ccc hosts add`.
    public func validate() -> String? {
        if name.isEmpty { return "a host needs a name" }
        if name.contains(":") { return "host name '\(name)' contains ':', which separates host from id in `host:id`" }
        if name.contains(where: \.isWhitespace) { return "host name '\(name)' contains whitespace" }
        if let configDir {
            guard configDir.hasPrefix("/") || configDir.hasPrefix("~/") else {
                return "config dir '\(configDir)' of host '\(name)' is not a path; write it from `/` or `~/`"
            }
            if let problem = Self.shellSafe(configDir, what: "config dir") { return problem }
            if name == Self.localName {
                return "`local` is the home ccc was started in; give the second home a name of its own (`ccc hosts add <name> --config-dir \(configDir)`)"
            }
        }
        if isLocal { return nil }
        guard let claude, !claude.isEmpty else {
            return "host '\(name)' has no claude path; a non-interactive \(ssh == nil ? "shell" : "ssh") has no claude on PATH (experiment 3)"
        }
        // The remote command words are handed to ssh unquoted so the remote
        // shell expands a leading `~`. That only holds while they cannot be
        // reinterpreted as shell syntax.
        if let problem = Self.shellSafe(claude, what: "claude") { return problem }
        if let ccc, let problem = Self.shellSafe(ccc, what: "ccc") { return problem }
        return nil
    }

    private static func shellSafe(_ path: String, what: String) -> String? {
        guard path.contains(where: { $0.isWhitespace || "\"'$`;&|<>()".contains($0) }) else { return nil }
        return "\(what) path '\(path)' has whitespace or shell characters; ccc passes it to the remote shell unquoted so `~` expands"
    }
}

/// The host list: `~/Library/Application Support/ccc/hosts.json`, or
/// `CCC_HOSTS`. Hand-editable on purpose — the JSON file is the twin of the
/// picker, and one line adds a Mac.
public struct HostConfig: Codable, Sendable, Equatable {
    public var hosts: [Host]

    public init(hosts: [Host] = []) {
        self.hosts = hosts
    }

    public static var defaultPath: String {
        if let override = ProcessInfo.processInfo.environment["CCC_HOSTS"], !override.isEmpty { return override }
        return ClaudeHome.support("hosts.json")
    }

    /// What a load produced: the usable hosts, and every reason a host was
    /// dropped. A broken config degrades to "local only" with the reason
    /// shown — never an empty host list and never a crash (the roster's
    /// lenient-decode rule, applied to our own file).
    public struct Loaded: Sendable, Equatable {
        public var config: HostConfig
        public var issues: [String]
        public init(config: HostConfig, issues: [String] = []) {
            self.config = config
            self.issues = issues
        }
    }

    public static func load(path: String = defaultPath) -> Loaded {
        guard let data = FileManager.default.contents(atPath: path) else {
            return Loaded(config: HostConfig(hosts: [.local]))
        }
        let decoded: [Host]
        do {
            decoded = try JSONDecoder().decode(HostConfig.self, from: data).hosts
        } catch {
            return Loaded(config: HostConfig(hosts: [.local]),
                          issues: ["\(path): \(error.localizedDescription); using local only"])
        }
        var issues: [String] = []
        var seen = Set<String>()
        var kept: [Host] = []
        for host in decoded {
            if let problem = host.validate() { issues.append(problem); continue }
            guard seen.insert(host.name).inserted else {
                issues.append("duplicate host '\(host.name)'; keeping the first")
                continue
            }
            kept.append(host)
        }
        // `local` is not optional: it is this Mac, and dropping it would hide
        // every session the app can actually attach to.
        if !seen.contains(Host.localName) { kept.insert(.local, at: 0) }
        return Loaded(config: HostConfig(hosts: kept), issues: issues)
    }

    public func save(path: String = defaultPath) throws {
        let url = URL(filePath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public func host(named name: String) -> Host? {
        hosts.first { $0.name == name }
    }

    /// One definition for both faces (the window's row and `ccc list`): a
    /// row's cwd shortened with the home of the host that answered it. A
    /// host not in the list — a row from before it was removed — is shown
    /// in full.
    public func shortCwd(_ cwd: String, host name: String) -> String {
        (host(named: name) ?? (name == Host.localName ? .local : nil))?.shortCwd(cwd) ?? cwd
    }

    // MARK: mute (v3, slice 2)

    /// The hosts whose events say nothing on this Mac. One definition for
    /// the notifier, `ccc watch`, `ccc stats` and the menu's checkmarks.
    public var mutedHosts: [String] { hosts.filter(\.isMuted).map(\.name) }

    public func isMuted(_ name: String) -> Bool {
        host(named: name)?.isMuted ?? false
    }

    /// Set the mark. `local` is always a host (`load` inserts it), so it
    /// can be muted like any other and the file then carries it. Unknown
    /// hosts are left alone: the caller reports that, with the known names.
    @discardableResult
    public mutating func setMuted(_ name: String, _ muted: Bool) -> Bool {
        guard let i = hosts.firstIndex(where: { $0.name == name }) else { return false }
        hosts[i].mute = muted ? true : nil
        return true
    }

    /// The events a listener on this Mac should hear: every event from a
    /// host that is not muted. The detector itself never consults the
    /// mute — what happened is one thing, what to say is another.
    public func unmuted(_ events: [SessionEvent]) -> [SessionEvent] {
        let muted = Set(mutedHosts)
        return muted.isEmpty ? events : events.filter { !muted.contains($0.ref.host) }
    }

    public static func modificationDate(path: String = defaultPath) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
