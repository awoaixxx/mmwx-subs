import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: Store
    @State private var searchText = ""
    @State private var showingAddAccount = false
    @State private var editingAccount: Account?
    @State private var addingSubscriptionAccountID: AccountRef?
    @State private var batchImportAccountID: AccountRef?
    @State private var showingAccountManager = false
    @State private var showingHelp = false
    @State private var showingImporter = false
    @State private var exportFile: ExportFile?
    @State private var accountToDelete: Account?
    @State private var toast: String?

    private var filteredAccounts: [Account] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return store.accounts }
        return store.accounts.compactMap { account in
            if account.name.lowercased().contains(query)
                || account.remark.lowercased().contains(query) {
                return account
            }
            var copy = account
            copy.subscriptions = account.subscriptions.filter {
                $0.displayName.lowercased().contains(query)
                    || $0.host.lowercased().contains(query)
            }
            return copy.subscriptions.isEmpty ? nil : copy
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.accounts.isEmpty {
                    ContentUnavailableView {
                        Label("还没有账号", systemImage: "person.crop.circle.badge.plus")
                    } description: {
                        Text("先添加一个账号（比如妙妙屋的某个用户），再把订阅链接加进去。链接只存在本机钥匙串里。")
                    } actions: {
                        Button("添加账号") { showingAddAccount = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    list
                }
            }
            .navigationTitle("妙妙订阅")
            .searchable(text: $searchText, prompt: "搜索账号或订阅")
            .toolbar { toolbarContent }
            .overlay(alignment: .bottom) { toastView }
        }
        .sheet(isPresented: $showingAddAccount) {
            AccountEditView(account: nil)
        }
        .sheet(item: $editingAccount) { account in
            AccountEditView(account: account)
        }
        .sheet(item: $addingSubscriptionAccountID) { ref in
            SubscriptionEditView(accountID: ref.id, subscription: nil)
        }
        .sheet(item: $batchImportAccountID) { ref in
            BatchImportView(accountID: ref.id)
        }
        .sheet(isPresented: $showingAccountManager) {
            AccountManagerView()
        }
        .sheet(isPresented: $showingHelp) {
            HelpView()
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
        }
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), store.importBackup(data) {
                    showToast("导入完成")
                } else {
                    showToast("导入失败，文件格式不对")
                }
            }
        }
        .confirmationDialog("删除账号「\(accountToDelete?.name ?? "")」？",
                            isPresented: Binding(get: { accountToDelete != nil },
                                                 set: { if !$0 { accountToDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除账号和它的订阅", role: .destructive) {
                if let account = accountToDelete { store.deleteAccount(id: account.id) }
                accountToDelete = nil
            }
            Button("取消", role: .cancel) { accountToDelete = nil }
        } message: {
            Text("只删本机保存的记录，不影响妙妙屋那边的账号。")
        }
    }

    private var list: some View {
        List {
            ForEach(filteredAccounts) { account in
                Section {
                    if account.subscriptions.isEmpty {
                        Button {
                            addingSubscriptionAccountID = AccountRef(id: account.id)
                        } label: {
                            Label("添加订阅链接", systemImage: "plus.circle")
                        }
                    }
                    ForEach(account.subscriptions) { subscription in
                        NavigationLink {
                            SubscriptionDetailView(accountID: account.id,
                                                   subscriptionID: subscription.id)
                        } label: {
                            SubscriptionRow(subscription: subscription,
                                            isRefreshing: store.refreshing.contains(subscription.id))
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteSubscription(accountID: account.id,
                                                         subscriptionID: subscription.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                Task { await store.refresh(accountID: account.id,
                                                           subscriptionID: subscription.id,
                                                           includeNodeCount: true) }
                            } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                            .tint(.blue)
                        }
                        .contextMenu {
                            copyMenu(account: account, subscription: subscription)
                        }
                    }
                    .onMove { source, destination in
                        guard searchText.isEmpty else { return }
                        store.moveSubscriptions(accountID: account.id, from: source, to: destination)
                    }
                } header: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name)
                            if !account.remark.isEmpty {
                                Text(account.remark)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .textCase(nil)
                            }
                        }
                        Spacer()
                        Menu {
                            Button {
                                addingSubscriptionAccountID = AccountRef(id: account.id)
                            } label: { Label("添加订阅", systemImage: "plus") }
                            Button {
                                batchImportAccountID = AccountRef(id: account.id)
                            } label: { Label("批量导入", systemImage: "square.and.arrow.down") }
                            Button {
                                editingAccount = account
                            } label: { Label("编辑账号", systemImage: "pencil") }
                            Button(role: .destructive) {
                                accountToDelete = account
                            } label: { Label("删除账号", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await store.refreshAll()
        }
    }

    @ViewBuilder
    private func copyMenu(account: Account, subscription: Subscription) -> some View {
        Button {
            Task { await store.refresh(accountID: account.id,
                                       subscriptionID: subscription.id,
                                       includeNodeCount: true) }
        } label: { Label("刷新流量和节点数", systemImage: "arrow.clockwise") }
        Divider()
        ForEach(FormatVariant.all) { variant in
            Button {
                copy(variant.url(for: subscription), toast: "已复制\(variant.label)")
            } label: { Label("复制\(variant.label)", systemImage: "doc.on.doc") }
        }
        Button {
            copy("\(subscription.displayName) \(subscription.urlString)", toast: "已复制名字+链接")
        } label: { Label("复制名字+链接", systemImage: "textformat") }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            EditButton()
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                Task { await store.refreshAll() }
            } label: {
                if store.isRefreshingAll {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .disabled(store.accounts.isEmpty || store.isRefreshingAll)
            Menu {
                Button { showingAddAccount = true } label: {
                    Label("添加账号", systemImage: "person.crop.circle.badge.plus")
                }
                Button { showingAccountManager = true } label: {
                    Label("账号排序", systemImage: "arrow.up.arrow.down")
                }
                Divider()
                Button { exportBackup() } label: {
                    Label("导出备份", systemImage: "square.and.arrow.up")
                }
                Button { showingImporter = true } label: {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                }
                Divider()
                Button { showingHelp = true } label: {
                    Label("使用说明", systemImage: "questionmark.circle")
                }
            } label: {
                Image(systemName: "plus.circle")
            }
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }

    private func copy(_ text: String, toast message: String) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast(message)
    }

    private func showToast(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }

    private func exportBackup() {
        guard let data = store.exportData() else {
            showToast("导出失败")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("妙妙订阅备份.json")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            exportFile = ExportFile(url: url)
        } catch {
            showToast("导出失败")
        }
    }
}

struct ExportFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct AccountRef: Identifiable {
    let id: UUID
}

struct SubscriptionRow: View {
    let subscription: Subscription
    let isRefreshing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(subscription.displayName)
                    .font(.body)
                    .lineLimit(1)
                if let nodeCount = subscription.nodeCount {
                    Text("\(nodeCount) 节点")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            if subscription.hasTraffic {
                ProgressView(value: subscription.progress)
                    .tint(subscription.progress > 0.9 ? .red : .accentColor)
                HStack {
                    Text("\(Formatters.gb(subscription.used)) / \(Formatters.gb(subscription.total ?? 0))")
                    Spacer()
                    if let expireDate = subscription.expireDate {
                        Text(expiryText(expireDate))
                            .foregroundStyle(expiryColor)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if let expireDate = subscription.expireDate {
                Text(expiryText(expireDate))
                    .font(.caption)
                    .foregroundStyle(expiryColor)
            }
            if let error = subscription.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if !subscription.hasTraffic && subscription.lastRefreshed == nil {
                Text("左滑或长按刷新流量")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func expiryText(_ date: Date) -> String {
        guard let days = subscription.daysLeft else { return Formatters.date(date) }
        if days < 0 { return "\(Formatters.date(date)) 已过期" }
        if days == 0 { return "\(Formatters.date(date)) 今天到期" }
        return "\(Formatters.date(date)) · 剩 \(days) 天"
    }

    private var expiryColor: Color {
        guard let days = subscription.daysLeft else { return .secondary }
        if days < 0 { return .red }
        if days <= 7 { return .orange }
        return .secondary
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
