import Foundation
import Testing

@testable import CCCKit

/// An account is a Claude home, and another home is a host (`ClaudeHome`).
/// These pin the two halves of that — where a process stands, and what
/// stands in front of a command for a home that is not its own — and the
/// one refusal that keeps one account's roster from being drawn as
/// another's.
@Suite struct ClaudeHomeTests {
    private let user = FileManager.default.homeDirectoryForCurrentUser.path

    // MARK: where you stand

    @Test func noVariableIsTheDefaultHomeAndSoIsNamingIt() {
        #expect(ClaudeHome.standing(environment: [:]).isDefault)
        #expect(ClaudeHome.standing(environment: ["CLAUDE_CONFIG_DIR": ""]).isDefault)
        #expect(ClaudeHome.standing(environment: ["CLAUDE_CONFIG_DIR": "\(user)/.claude"]).isDefault)
        #expect(ClaudeHome.standing(environment: ["CLAUDE_CONFIG_DIR": "\(user)/.claude/"]).isDefault)
        #expect(ClaudeHome(path: "~/.claude").isDefault)
        #expect(ClaudeHome.default.label == nil, "the default home is the absence of a label, on every line written before homes")
    }

    @Test func anotherHomeHasItsOwnJobsItsOwnLabelAndItsOwnFiles() {
        let home = ClaudeHome.standing(environment: ["CLAUDE_CONFIG_DIR": "\(user)/.claude-work"])
        #expect(!home.isDefault)
        #expect(home.jobsDirectory.path == "\(user)/.claude-work/jobs")
        #expect(home.label == "~/.claude-work")
        #expect(ClaudeHome(path: "~/.claude-work") == home, "`~` is this user's home however the path was spelled")
        // ccc's own files: the default home keeps the directory it always
        // had, and no other home shares one with it or with each other.
        let support = home.supportDirectory.path
        #expect(support.hasPrefix(ClaudeHome.default.supportDirectory.path + "/homes/"))
        #expect(support != ClaudeHome(path: "~/.claude-other").supportDirectory.path)
        #expect(!home.slug.contains("/"))
    }

    /// The scrub that cost a boundary: every marker goes, the home stays.
    @Test func aChildLosesEveryMarkerAndKeepsItsHome() {
        let environment = ["CLAUDE_CODE_CHILD_SESSION": "1", "CLAUDECODE": "1", "CLAUDE_JOB_DIR": "/x/jobs/b87b7169",
                           "CLAUDE_CONFIG_DIR": "/x/.claude-work", "PATH": "/usr/bin", "CCC_CONTROL_SOCKET": "/x/control.sock"]
        #expect(ClaudeHome.childEnvironment(environment)
                == ["CLAUDE_CONFIG_DIR": "/x/.claude-work", "PATH": "/usr/bin", "CCC_CONTROL_SOCKET": "/x/control.sock"])
        #expect(ClaudeHome.scrubbedMarkers(environment) == ["CLAUDE_CODE_CHILD_SESSION": "", "CLAUDECODE": "", "CLAUDE_JOB_DIR": ""])
        // A hop is told its home in its own words; nothing of ours rides —
        // least of all this home's socket, which would answer the far
        // ccc's roster read with this home's rows.
        #expect(ClaudeHome.foreignEnvironment(environment) == ["PATH": "/usr/bin"])
    }

    // MARK: another home is a host

    private func work(_ dir: String = "~/.claude-work", ssh: String? = nil) -> CCCKit.Host {
        CCCKit.Host(name: "work", ssh: ssh, claude: "~/.local/bin/claude", ccc: "/opt/homebrew/bin/ccc", home: "/Users/x",
             configDir: dir)
    }

    @Test func aSecondHomeHereIsNotLocalAndIsThisMac() {
        let host = work()
        #expect(!host.isLocal, "this process does not answer for another home's sessions")
        #expect(host.isThisMac, "its folders are this Mac's all the same")
        #expect(host.validate() == nil)
        #expect(CCCKit.Host.local.isLocal && CCCKit.Host.local.isThisMac)
        #expect(!work(ssh: "studio").isThisMac)
    }

    @Test func aHomeIsAPathHasNoShellInItAndIsNeverLocalsOwn() {
        #expect(work("claude-work").validate()?.contains("is not a path") == true)
        #expect(work("~/.claude work").validate()?.contains("shell characters") == true)
        #expect(work("~/.claude-work; rm -rf ~").validate() != nil)
        #expect(CCCKit.Host(name: CCCKit.Host.localName, configDir: "~/.claude-work").validate()?.contains("a name of its own") == true)
        #expect(CCCKit.Host(name: "work", configDir: "~/.claude-work").validate()?.contains("no claude path") == true,
                "a shell that is not a login shell has no claude on PATH either")
    }

    @Test func aHostFileFromBeforeHomesReadsAsItAlwaysDid() throws {
        let old = #"{"hosts":[{"name":"local"},{"name":"studio","ssh":"studio","claude":"~/.local/bin/claude"}]}"#
        let hosts = try JSONDecoder().decode(HostConfig.self, from: Data(old.utf8)).hosts
        #expect(hosts.allSatisfy { $0.configDir == nil })
        #expect(hosts[0].isLocal && !hosts[1].isLocal)
    }

    @Test func theHopIsNothingSshOrAShellAndTheHomeIsExportedInItsOwnStatement() throws {
        #expect(ClaudeCLI(executable: "/c", host: .local).hop(tty: false) == nil)

        let far = try #require(ClaudeCLI.of(work(ssh: "studio"))?.hop(tty: true))
        #expect(far.first == "/usr/bin/ssh" && far.contains("-t"))
        #expect(far.suffix(6) == ["studio", "CLAUDE_CONFIG_DIR=~/.claude-work", ";", "export", "CLAUDE_CONFIG_DIR", ";"])

        let here = try #require(ClaudeCLI.of(work())?.hop(tty: true))
        #expect(here == ["/bin/sh", "-c", "CLAUDE_CONFIG_DIR=~/.claude-work; export CLAUDE_CONFIG_DIR; eval \"$*\"", "ccc"])
    }

    @Test func everyCommandForASecondHomeIsTheSameWordsBehindTheHop() throws {
        let cli = try #require(ClaudeCLI.of(work()))
        let hop = try #require(cli.hop(tty: false))
        #expect(cli.attachArgv(id: "a1b2") == hop + ["~/.local/bin/claude", "attach", "a1b2"])
        #expect(cli.rosterSource == .ccc)
        #expect(cli.rosterArgv() == hop + ["/opt/homebrew/bin/ccc", "list", "--json", "--host", "local"])
        #expect(cli.markArgv(.archive, id: "a1b2") == hop + ["/opt/homebrew/bin/ccc", "archive", "a1b2"])
        #expect(cli.shellArgv(cwd: "/Users/x/code") == hop + ["cd /Users/x/code && exec $SHELL -l"])
        let spawn = cli.spawnArgv(SpawnRequest(cwd: "/Users/x/code", prompt: "fix it"))
        #expect(Array(spawn.prefix(hop.count)) == hop)
        #expect(spawn.dropFirst(hop.count).prefix(3) == ["cd", "/Users/x/code", "&&"])
        #expect(cli.spawnCwd(SpawnRequest(cwd: "/Users/x/code")) == nil, "the cd is in the words")
    }

    /// The hop for real: through `/bin/sh`, the child sees the home with
    /// its `~` expanded, sees it past a `cd … &&` (which an assignment
    /// prefix would not survive), and sees none of this process's markers
    /// — this suite runs inside a session often enough to carry a dozen.
    @Test func throughTheShellTheChildStandsInTheHomeAndCarriesNoMarkers() async throws {
        let host = CCCKit.Host(name: "work", claude: "/usr/bin/env", configDir: "~/.claude-ccc-no-such-home")
        let cli = try #require(ClaudeCLI.of(host))
        let hop = try #require(cli.hop(tty: false))
        for argv in [cli.argv([], tty: false), hop + ["cd", "/", "&&", "/usr/bin/env"]] {
            let out = String(decoding: try await cli.run(argv), as: UTF8.self)
            let claude = out.split(separator: "\n").filter { $0.hasPrefix("CLAUDE") }
            #expect(claude == ["CLAUDE_CONFIG_DIR=\(user)/.claude-ccc-no-such-home"])
        }
        // And quoting means what it means over ssh: one shell reads the words.
        let said = String(decoding: try await cli.run(hop + ["echo", ClaudeCLI.shellQuoted("it's two words")]), as: UTF8.self)
        #expect(said == "it's two words\n")
    }

    /// Air's `ccc hosts add studio-faro --ssh studio --config-dir
    /// ~/.claude-faro`: the shell expanded the `~`, studio was asked for a
    /// home under `/Users/rf-air`, and the harness answered `[]`, exit 0.
    @Test func aHomeThisShellExpandedGoesBackToTheFarSidesTilde() {
        #expect(ClaudeHome.farSpelling("/Users/rf-air/.claude-faro", user: "/Users/rf-air") == "~/.claude-faro")
        #expect(ClaudeHome.farSpelling("~/.claude-faro", user: "/Users/rf-air") == nil, "already the far side's to expand")
        #expect(ClaudeHome.farSpelling("/opt/homes/work", user: "/Users/rf-air") == nil, "an absolute path elsewhere is meant")
        #expect(ClaudeHome.farSpelling("/Users/rf-airborne/.claude", user: "/Users/rf-air") == nil)
    }

    @Test func addingAFarHomeSavesTheTildeAndSaysSo() async throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "ccc-hosts-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // Unreachable on purpose: the spelling is decided before any hop.
        let result = await HostSetup.add(name: "far-work", ssh: "ccc-test-invalid.invalid", claude: "~/.local/bin/claude",
                                         configDir: "\(user)/.claude-work", into: path)
        guard case .success(let added) = result else {
            Issue.record("expected a save, got \(result)")
            return
        }
        #expect(added.host.configDir == "~/.claude-work")
        #expect(added.host.ssh == "ccc-test-invalid.invalid")
        #expect(added.notes.contains { $0.contains("this shell expanded `~`") })
    }

    /// The harness answers `[]` for a home that is not there; ccc does not.
    @Test func aHomeThatIsNotThereIsAReasonAndNotAnEmptyRoster() throws {
        #expect(ClaudeHome.default.missing == nil, "the default home is the harness's to make")
        #expect(ClaudeHome(path: "/Users/nobody-ccc/.claude-work").missing?.contains("no Claude home at /Users/nobody-ccc/.claude-work") == true)
        let real = FileManager.default.temporaryDirectory.appending(path: "ccc-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: real) }
        #expect(ClaudeHome(directory: real, isDefault: false).missing == nil)
    }

    // MARK: rows say which home they came from

    private func row(_ id: String, account: String?) -> SessionRow {
        var row = SessionRow(session: Session(id: id, cwd: "/Users/x/code", kind: .background, startedAt: Date(timeIntervalSince1970: 0), state: .done), model: nil, attached: false)
        row.account = account
        return row
    }

    @Test func rowsFromAnotherHomeAreNotThisHostsRoster() throws {
        let cli = try #require(ClaudeCLI.of(work()))
        #expect(cli.expectedAccount == "~/.claude-work")
        #expect(cli.strayAccount(in: [row("a", account: "~/.claude-work")]) == nil)
        #expect(cli.strayAccount(in: []) == nil)
        // A ccc from before homes answers with the default home's rows.
        let stray = try #require(cli.strayAccount(in: [row("a", account: "~/.claude-work"), row("b", account: nil)]))
        #expect(stray.contains("answered for ~/.claude, not ~/.claude-work"))
        #expect(stray.contains("ccc hosts add work --no-ccc"))
        // A host with no home of its own is taken at its word, as before.
        let studio = try #require(ClaudeCLI.of(CCCKit.Host(name: "studio", ssh: "studio", claude: "~/.local/bin/claude")))
        #expect(studio.strayAccount(in: [row("a", account: nil), row("b", account: "~/.claude-work")]) == nil)
        // Over ssh the far side spells its own `~`.
        var far = work("/Users/x/.claude-work", ssh: "studio")
        #expect(ClaudeCLI.of(far)?.expectedAccount == "~/.claude-work")
        far.configDir = "~/.claude"
        #expect(ClaudeCLI.of(far)?.expectedAccount == nil)
    }

    @Test func aRowCarriesItsAccountAcrossTheHopAndADefaultRowCarriesNoKey() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let plain = String(decoding: try encoder.encode(row("a", account: nil)), as: UTF8.self)
        #expect(!plain.contains("account"), "a default-home row is byte for byte what an older ccc reads")
        let back = try JSONDecoder.roster.decode(SessionRow.self, from: try encoder.encode(row("a", account: "~/.claude-work")))
        #expect(back.account == "~/.claude-work")
    }

    // MARK: who a home is logged in as

    @Test func theLoginIsReadFieldByFieldAndAMissingOneCostsItself() {
        let file = #"{"oauthAccount":{"emailAddress":"a@b.c","organizationName":"Org","organizationType":"claude_team","userRateLimitTier":7},"numStartups":3}"#
        let account = Account.reading(Data(file.utf8), host: "work", home: "~/.claude-work")
        #expect(account == Account(host: "work", home: "~/.claude-work", email: "a@b.c", organization: "Org", plan: "claude_team"))
        #expect(Account.reading(Data("{}".utf8), host: "work", home: "~").error?.contains("not logged in") == true)
        #expect(Account.reading(Data("[]".utf8), host: "work", home: "~").error != nil)
    }

    @Test func theDefaultHomesFileIsBesideItAndASecondHomesIsInside() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ccc-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appending(path: ".claude"), second = root.appending(path: ".claude-work")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: root.appending(path: ".claude.json"))
        try Data("{}".utf8).write(to: second.appending(path: ".claude.json"))
        #expect(Account.configFile(of: ClaudeHome(directory: first, isDefault: true), user: root)?.path
                == root.appending(path: ".claude.json").path)
        #expect(Account.configFile(of: ClaudeHome(directory: second, isDefault: false), user: root)?.path
                == second.appending(path: ".claude.json").path)
        #expect(Account.configFile(of: ClaudeHome(directory: root.appending(path: ".none"), isDefault: false), user: root) == nil,
                "a second home never falls back to the first one's login")
    }

    // MARK: the ledger

    @Test func aLedgerLineNamesItsAccountAndTheDefaultHomeIsNull() throws {
        let asked = SpawnRequest(cwd: "/Users/x/code/app")
        let result = SpawnResult(ref: SessionRef(host: "work", id: "6b7e3fe6"), draft: false,
                                 cwd: "/Users/x/code/app", said: "backgrounded · 6b7e3fe6")
        let plain = String(decoding: try SpawnLedger.line(.of(asked: asked, result: result, via: .cli, caller: nil)), as: UTF8.self)
        #expect(plain.contains("\"account\":null"), "the key is on every line, like `parent`: the null is the answer")
        let data = try SpawnLedger.line(.of(asked: asked, result: result, via: .cli, caller: nil, account: "~/.claude-work"))
        #expect(String(decoding: data, as: UTF8.self).contains("\"account\":\"~/.claude-work\""))
        #expect(try JSONDecoder().decode(SpawnLedger.Entry.self, from: data).account == "~/.claude-work")
        // A line from before 2026-12-15 has no such key and reads as the default home.
        let old = #"{"child":"6b7e3fe6","host":"local","ts":"2026-11-13T00:00:00Z"}"#
        #expect(try JSONDecoder().decode(SpawnLedger.Entry.self, from: Data(old.utf8)).account == nil)
        #expect(SpawnLedger.version == 1, "a field was added; none changed meaning")
    }

    // MARK: the words a caller reads

    @Test func theHelpSaysWhatAnAccountIsAndWhereLocalStands() throws {
        let hosts = try #require(CommandManifest.verb(named: "hosts"))
        #expect(hosts.synopsis.contains { $0.contains("--config-dir <home>") })
        #expect(hosts.about.joined(separator: " ").contains("CLAUDE_CONFIG_DIR"))
        let accounts = try #require(CommandManifest.verb(named: "accounts"))
        let about = accounts.about.joined(separator: " ")
        #expect(about.contains("no token is read"))
        #expect(about.contains("`local` is the home this ccc was started in"))
    }
}
