import SwiftUI
import UIKit

struct AccountEditView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let account: Account?
    @State private var name: String
    @State private var remark: String

    init(account: Account?) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _remark = State(initialValue: account?.remark ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("账号名称", text: $name)
                    TextField("备注（可选）", text: $remark)
                } footer: {
                    Text("账号只是分组，比如妙妙屋的某个用户、某个面板。")
                }
            }
            .navigationTitle(account == nil ? "添加账号" : "编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        if let account {
                            store.updateAccount(id: account.id, name: trimmed, remark: remark)
                        } else {
                            store.addAccount(name: trimmed, remark: remark)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct SubscriptionEditView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID
    let subscription: Subscription?
    @State private var name: String
    @State private var urlString: String

    init(accountID: UUID, subscription: Subscription?) {
        _accountID = State(initialValue: accountID)
        self.subscription = subscription
        _name = State(initialValue: subscription?.name ?? "")
        _urlString = State(initialValue: subscription?.urlString ?? "")
    }

    private var isValid: Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { return false }
        return url.scheme == "http" || url.scheme == "https"
    }

    var body: some View {
        NavigationStack {
            Form {
                if subscription == nil && store.accounts.count > 1 {
                    Section("账号") {
                        Picker("账号", selection: $accountID) {
                            ForEach(store.accounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                    }
                }
                Section {
                    TextField("名称", text: $name)
                    TextField("订阅链接", text: $urlString, axis: .vertical)
                        .lineLimit(3...6)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let clipboard = UIPasteboard.general.string {
                            urlString = clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                } footer: {
                    Text("链接只存在本机钥匙串里，不会上传。")
                }
            }
            .navigationTitle(subscription == nil ? "添加订阅" : "编辑订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
                        if var existing = subscription {
                            existing.name = name.trimmingCharacters(in: .whitespaces)
                            existing.urlString = trimmedURL
                            store.updateSubscription(accountID: accountID, subscription: existing)
                        } else {
                            store.addSubscription(accountID: accountID,
                                                  name: name.trimmingCharacters(in: .whitespaces),
                                                  urlString: trimmedURL)
                        }
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}

struct BatchImportView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID
    @State private var text = ""
    @State private var resultMessage: String?

    init(accountID: UUID) {
        _accountID = State(initialValue: accountID)
    }

    private var parsedCount: Int {
        Store.parseBatch(text).count
    }

    var body: some View {
        NavigationStack {
            Form {
                if store.accounts.count > 1 {
                    Section("导入到账号") {
                        Picker("账号", selection: $accountID) {
                            ForEach(store.accounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                    }
                }
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 180)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let clipboard = UIPasteboard.general.string {
                            text = clipboard
                        }
                    } label: {
                        Label("从剪贴板导入", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("每行一条")
                } footer: {
                    Text("支持「名字 链接」或只有链接，重复链接会自动跳过。识别到 \(parsedCount) 条。")
                }
                if let resultMessage {
                    Section {
                        Text(resultMessage)
                    }
                }
            }
            .navigationTitle("批量导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        let added = store.importBatch(accountID: accountID, text: text)
                        resultMessage = "已导入 \(added) 条"
                        if added > 0 {
                            Task {
                                try? await Task.sleep(nanoseconds: 700_000_000)
                                dismiss()
                            }
                        }
                    }
                    .disabled(parsedCount == 0)
                }
            }
        }
    }
}

struct AccountManagerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.accounts) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                        Text("\(account.subscriptions.count) 条订阅")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onMove { source, destination in
                    store.moveAccounts(from: source, to: destination)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("账号排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("怎么用") {
                    Text("账号是分组：一个妙妙屋用户或一个面板建一个账号，订阅链接加到账号下面，点账号分区的菜单可以添加、批量导入、编辑。")
                    Text("刷新：下拉或右上角按钮刷新全部（只读流量和到期）；单条左滑或进详情刷新，会同时数节点。不会自动刷新，避免触发订阅的设备/IP 限制。")
                }
                Section("圈X 导入") {
                    Text("妙妙屋 t=auto 返回的是整份配置，放进圈X「引用资源-节点」会解析失败。复制「圈X解析器 (t=v2ray)」那条，并在圈X 里打开该资源的资源解析器。")
                    Text("t=qx 是整份圈X 配置，只适合当配置文件导入，会覆盖现有配置，慎用。")
                }
                Section("数据") {
                    Text("所有链接只存在本机钥匙串。导出的备份文件包含完整订阅链接，相当于凭证，不要发给别人。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("使用说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
