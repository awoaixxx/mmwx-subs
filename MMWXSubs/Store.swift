import Foundation

@MainActor
final class Store: ObservableObject {
    @Published var accounts: [Account] = [] {
        didSet { save() }
    }
    @Published var refreshing: Set<UUID> = []
    @Published var isRefreshingAll = false

    private var isLoading = false

    init() {
        isLoading = true
        if let data = Keychain.loadAccounts(),
           let decoded = try? JSONDecoder().decode([Account].self, from: data) {
            accounts = decoded
        }
        isLoading = false
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(accounts) {
            Keychain.saveAccounts(data)
        }
    }

    // MARK: - Accounts

    func addAccount(name: String, remark: String) {
        accounts.append(Account(name: name, remark: remark))
    }

    func updateAccount(id: UUID, name: String, remark: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].name = name
        accounts[index].remark = remark
    }

    func deleteAccount(id: UUID) {
        accounts.removeAll { $0.id == id }
    }

    func moveAccounts(from source: IndexSet, to destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
    }

    // MARK: - Subscriptions

    func addSubscription(accountID: UUID, name: String, urlString: String) {
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else { return }
        accounts[index].subscriptions.append(
            Subscription(name: name, urlString: urlString.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    func updateSubscription(accountID: UUID, subscription: Subscription) {
        guard let accountIndex = accounts.firstIndex(where: { $0.id == accountID }),
              let subIndex = accounts[accountIndex].subscriptions.firstIndex(where: { $0.id == subscription.id })
        else { return }
        var updated = subscription
        // Keep cached traffic when only name/link were edited.
        let old = accounts[accountIndex].subscriptions[subIndex]
        if updated.urlString != old.urlString {
            updated.upload = nil; updated.download = nil; updated.total = nil
            updated.expire = nil; updated.nodeCount = nil; updated.lastError = nil
        }
        accounts[accountIndex].subscriptions[subIndex] = updated
    }

    func deleteSubscription(accountID: UUID, subscriptionID: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else { return }
        accounts[index].subscriptions.removeAll { $0.id == subscriptionID }
    }

    func moveSubscriptions(accountID: UUID, from source: IndexSet, to destination: Int) {
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else { return }
        accounts[index].subscriptions.move(fromOffsets: source, toOffset: destination)
    }

    func subscription(accountID: UUID, subscriptionID: UUID) -> Subscription? {
        accounts.first(where: { $0.id == accountID })?
            .subscriptions.first(where: { $0.id == subscriptionID })
    }

    // MARK: - Batch import / backup

    /// Parse pasted lines: "name link", "name,link" or a bare link per line.
    static func parseBatch(_ text: String) -> [(name: String, url: String)] {
        var results: [(String, String)] = []
        let pattern = #"https?://[^\s,，;；]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return results }
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  let urlRange = Range(match.range, in: line) else { continue }
            let url = String(line[urlRange])
            var name = String(line[..<urlRange.lowerBound])
            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                name = String(line[urlRange.upperBound...])
            }
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \t,，:：|｜-"))
            if name.isEmpty {
                name = URL(string: url)?.host ?? "订阅"
            }
            results.append((name, url))
        }
        return results
    }

    @discardableResult
    func importBatch(accountID: UUID, text: String) -> Int {
        let parsed = Self.parseBatch(text)
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else { return 0 }
        var added = 0
        for item in parsed {
            if accounts[index].subscriptions.contains(where: { $0.urlString == item.url }) { continue }
            accounts[index].subscriptions.append(Subscription(name: item.name, urlString: item.url))
            added += 1
        }
        return added
    }

    func exportData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(BackupFile(accounts: accounts))
    }

    /// Merge a backup file: new accounts are appended, subscriptions whose
    /// link already exists in the same account are skipped.
    @discardableResult
    func importBackup(_ data: Data) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(BackupFile.self, from: data) else { return false }
        for var account in backup.accounts {
            if let index = accounts.firstIndex(where: { $0.name == account.name }) {
                for subscription in account.subscriptions
                where !accounts[index].subscriptions.contains(where: { $0.urlString == subscription.urlString }) {
                    var copy = subscription
                    copy.id = UUID()
                    accounts[index].subscriptions.append(copy)
                }
            } else {
                account.id = UUID()
                account.subscriptions = account.subscriptions.map { var copy = $0; copy.id = UUID(); return copy }
                accounts.append(account)
            }
        }
        return true
    }

    // MARK: - Refresh

    func refresh(accountID: UUID, subscriptionID: UUID, includeNodeCount: Bool) async {
        guard let subscription = subscription(accountID: accountID, subscriptionID: subscriptionID),
              !refreshing.contains(subscriptionID) else { return }
        refreshing.insert(subscriptionID)
        defer { refreshing.remove(subscriptionID) }

        let result = await RefreshService.refresh(subscription, includeNodeCount: includeNodeCount)
        guard let accountIndex = accounts.firstIndex(where: { $0.id == accountID }),
              let subIndex = accounts[accountIndex].subscriptions.firstIndex(where: { $0.id == subscriptionID })
        else { return }
        var updated = accounts[accountIndex].subscriptions[subIndex]
        if let error = result.error {
            updated.lastError = error
        } else {
            updated.lastError = nil
            updated.upload = result.upload ?? updated.upload
            updated.download = result.download ?? updated.download
            updated.total = result.total ?? updated.total
            updated.expire = result.expire ?? updated.expire
            updated.profileTitle = result.profileTitle ?? updated.profileTitle
            if let nodeCount = result.nodeCount { updated.nodeCount = nodeCount }
            updated.lastRefreshed = Date()
        }
        accounts[accountIndex].subscriptions[subIndex] = updated
    }

    /// Refresh-all is HEAD-only on purpose: subscription endpoints often
    /// count devices/IPs, so node counting stays a per-subscription action.
    func refreshAll() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        let targets = accounts.flatMap { account in
            account.subscriptions.map { (account.id, $0.id) }
        }
        for (accountID, subscriptionID) in targets {
            await refresh(accountID: accountID, subscriptionID: subscriptionID, includeNodeCount: false)
        }
    }
}
