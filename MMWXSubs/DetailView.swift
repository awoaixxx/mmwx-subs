import SwiftUI
import UIKit

struct SubscriptionDetailView: View {
    @EnvironmentObject private var store: Store
    let accountID: UUID
    let subscriptionID: UUID
    @State private var showingEdit = false
    @State private var copiedLabel: String?

    private var subscription: Subscription? {
        store.subscription(accountID: accountID, subscriptionID: subscriptionID)
    }

    var body: some View {
        Group {
            if let subscription {
                detail(subscription)
            } else {
                ContentUnavailableView("订阅已删除", systemImage: "trash")
            }
        }
        .navigationTitle(subscription?.displayName ?? "订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit) {
            if let subscription {
                SubscriptionEditView(accountID: accountID, subscription: subscription)
            }
        }
    }

    private func detail(_ subscription: Subscription) -> some View {
        List {
            Section("流量") {
                if subscription.hasTraffic {
                    ProgressView(value: subscription.progress)
                        .tint(subscription.progress > 0.9 ? .red : .accentColor)
                    LabeledContent("已用", value: Formatters.gb(subscription.used))
                    LabeledContent("总量", value: Formatters.gb(subscription.total ?? 0))
                    LabeledContent("剩余", value: Formatters.gb(max(0, (subscription.total ?? 0) - subscription.used)))
                    if let upload = subscription.upload {
                        LabeledContent("上传", value: Formatters.gb(upload))
                    }
                    if let download = subscription.download {
                        LabeledContent("下载", value: Formatters.gb(download))
                    }
                } else {
                    Text("还没刷新到流量信息")
                        .foregroundStyle(.secondary)
                }
                if let expireDate = subscription.expireDate {
                    LabeledContent("到期", value: expiryText(subscription, expireDate))
                }
                if let nodeCount = subscription.nodeCount {
                    LabeledContent("节点数", value: "\(nodeCount)")
                }
                if let profileTitle = subscription.profileTitle, !profileTitle.isEmpty {
                    LabeledContent("面板名称", value: profileTitle)
                }
                if let lastRefreshed = subscription.lastRefreshed {
                    LabeledContent("上次刷新", value: Formatters.dateTime(lastRefreshed))
                }
                if let error = subscription.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
                Button {
                    Task { await store.refresh(accountID: accountID,
                                               subscriptionID: subscriptionID,
                                               includeNodeCount: true) }
                } label: {
                    HStack {
                        Label("刷新流量和节点数", systemImage: "arrow.clockwise")
                        Spacer()
                        if store.refreshing.contains(subscriptionID) {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(store.refreshing.contains(subscriptionID))
            }

            Section {
                ForEach(FormatVariant.all) { variant in
                    Button {
                        copy(variant.url(for: subscription), label: variant.label)
                    } label: {
                        HStack {
                            Text("复制\(variant.label)")
                            Spacer()
                            Image(systemName: copiedLabel == variant.label ? "checkmark" : "doc.on.doc")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button {
                    copy("\(subscription.displayName) \(subscription.urlString)", label: "名字+链接")
                } label: {
                    HStack {
                        Text("复制名字+链接")
                        Spacer()
                        Image(systemName: copiedLabel == "名字+链接" ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("复制链接")
            } footer: {
                Text("t=auto 返回的是整份配置，圈X「引用资源-节点」里要用 t=v2ray 并打开资源解析器。")
            }

            Section("链接") {
                LabeledContent("域名", value: subscription.host.isEmpty ? "-" : subscription.host)
                Text(subscription.urlString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await store.refresh(accountID: accountID,
                                subscriptionID: subscriptionID,
                                includeNodeCount: true)
        }
    }

    private func expiryText(_ subscription: Subscription, _ date: Date) -> String {
        guard let days = subscription.daysLeft else { return Formatters.date(date) }
        if days < 0 { return "\(Formatters.date(date))（已过期）" }
        if days == 0 { return "\(Formatters.date(date))（今天到期）" }
        return "\(Formatters.date(date))（剩 \(days) 天）"
    }

    private func copy(_ text: String, label: String) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { copiedLabel = label }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { copiedLabel = nil }
        }
    }
}
