import Foundation

/// Who a Claude home is logged in as: one row of `ccc accounts`.
///
/// Read from the harness's own config file — `<home>/.claude.json`, which
/// for the default home is `~/.claude.json`, beside the directory rather
/// than in it (measured 2026-12-15, 2.1.321: the second home carries its
/// file inside, the first does not). Its `oauthAccount` object is
/// undocumented, so it is read the way the roster is: leniently, each
/// field on its own, and a field that moves costs itself. The file is
/// only ever read **by a ccc standing in that home** — another home's row
/// comes back over the hop (`ClaudeCLI.account`), never from its file.
///
/// No token is read and no endpoint is called: this is what the harness
/// wrote down at login. What the account has *left* is a different
/// question, and not this type's.
public struct Account: Codable, Sendable, Equatable {
    /// ccc's name for the host the home is on.
    public var host: String
    /// The home, with the user's own directory written `~`.
    public var home: String
    public var email: String?
    public var organization: String?
    /// The harness's word for the plan: `claude_max`, `claude_team`.
    public var plan: String?
    /// The rate-limit tier the login carries, as the harness spells it.
    public var tier: String?
    /// Why there is nothing to say, when there is nothing.
    public var error: String?

    public init(host: String, home: String, email: String? = nil, organization: String? = nil,
                plan: String? = nil, tier: String? = nil, error: String? = nil) {
        self.host = host
        self.home = home
        self.email = email
        self.organization = organization
        self.plan = plan
        self.tier = tier
        self.error = error
    }

    /// The config file of `home`: inside it, or beside the default one.
    public static func configFile(of home: ClaudeHome,
                                  user: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let inside = home.directory.appending(path: ".claude.json")
        if FileManager.default.fileExists(atPath: inside.path) { return inside }
        guard home.isDefault else { return nil }
        let beside = user.appending(path: ".claude.json")
        return FileManager.default.fileExists(atPath: beside.path) ? beside : nil
    }

    /// The login `data` records, or the reason it records none.
    public static func reading(_ data: Data, host: String, home: String) -> Account {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Account(host: host, home: home, error: "the config file is not a JSON object")
        }
        guard let login = object["oauthAccount"] as? [String: Any] else {
            return Account(host: host, home: home, error: "not logged in (`claude` there, then /login)")
        }
        func word(_ key: String) -> String? {
            (login[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        return Account(host: host, home: home, email: word("emailAddress"), organization: word("organizationName"),
                       plan: word("organizationType"), tier: word("userRateLimitTier") ?? word("organizationRateLimitTier"))
    }

    /// The account of the home this process stands in.
    public static func standing(host: String = Host.localName, home: ClaudeHome = .current) -> Account {
        guard let file = configFile(of: home), let data = FileManager.default.contents(atPath: file.path) else {
            return Account(host: host, home: home.tilde, error: "no config file; nothing has logged in to \(home.tilde)")
        }
        return reading(data, host: host, home: home.tilde)
    }

    /// One line of `ccc accounts`.
    public var description: String {
        if let error { return "\(host)  \(home)  \(error)" }
        return [host, home, email ?? "-", organization ?? "-", plan ?? "-"].joined(separator: "  ")
    }
}

extension ClaudeCLI {
    /// The home this host's rows must say they came from, in the spelling
    /// a ccc standing there gives it (`ClaudeHome.label`): `nil` for a host
    /// with no configured home, and for one that names `~/.claude` itself.
    public var expectedAccount: String? {
        guard let dir = host.configDir else { return nil }
        if host.isThisMac { return ClaudeHome(path: dir).label }
        if dir == "~/.claude" { return nil }
        if let home = host.home, dir.hasPrefix(home + "/") { return "~" + dir.dropFirst(home.count) }
        return dir
    }

    /// Why these rows, answered by this host's ccc, are not this host's:
    /// the first one that names another home, as the sentence to show.
    /// `nil` for a host with no configured home, and when every row agrees.
    public func strayAccount(in rows: [SessionRow]) -> String? {
        guard host.configDir != nil, let stray = rows.first(where: { $0.account != expectedAccount }) else { return nil }
        return "its ccc answered for \(stray.account ?? "~/.claude"), not \(expectedAccount ?? "~/.claude") — "
            + "it predates homes; update it, or `ccc hosts add \(host.name) --no-ccc` reads the harness instead"
    }

    /// Who this host's home is logged in as. `local` reads its own file; a
    /// hop asks the ccc over there, which reads its own.
    public func account() async -> Account {
        if host.isLocal { return Account.standing(host: host.name) }
        let home = host.configDir ?? "~/.claude"
        guard let ccc = host.ccc, let hop = hop(tty: false) else {
            return Account(host: host.name, home: home, error: "needs ccc on \(host.name) to read its login (`ccc hosts add \(host.name)` finds one)")
        }
        do {
            try prepareControlDirectory()
            let out = try await run(hop + [ccc, "accounts", "--host", Host.localName, "--json"], program: "ccc")
            guard var answer = try JSONDecoder().decode([Account].self, from: out).first else {
                return Account(host: host.name, home: home, error: "ccc on \(host.name) listed no account")
            }
            answer.host = host.name
            return answer
        } catch let error as RunError where error.status == 2 {
            return Account(host: host.name, home: home, error: "ccc on \(host.name) predates `ccc accounts`; update it")
        } catch {
            return Account(host: host.name, home: home, error: "\(error)")
        }
    }
}
