import SwiftUI
import UIKit
import StoreKit

@main
struct WingmanApp: App {
    @StateObject private var store = SubscriptionStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}

// MARK: - 订阅

@MainActor
final class SubscriptionStore: ObservableObject {
    @Published var products: [Product] = []
    @Published var entitled = false
    @Published var loading = false
    @Published var freeLeft: Int?
    @Published var message = ""

    private var backend: RemoteClient? {
        Settings.load().backendURL.map(RemoteClient.init)
    }

    /// 周订阅排在前面，年订阅作为第二个选项
    var weekly: Product? { products.first { $0.id == RemoteConfig.weeklyProductID } }
    var yearly: Product? { products.first { $0.id == RemoteConfig.yearlyProductID } }

    func bootstrap() async {
        loading = true
        defer { loading = false }
        do {
            products = try await Product.products(for: [
                RemoteConfig.weeklyProductID,
                RemoteConfig.yearlyProductID
            ])
        } catch {
            message = "商品加载失败：\(error.localizedDescription)"
        }
        await refreshEntitlements()
        await refreshQuota()
    }

    /// 以 Apple 的本地凭据为准，服务端只做记账
    func refreshEntitlements() async {
        var active = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let tx) = result else { continue }
            guard tx.revocationDate == nil else { continue }
            if let expiry = tx.expirationDate, expiry < Date() { continue }
            active = true
            await report(tx)
        }
        entitled = active
    }

    func refreshQuota() async {
        guard let backend else { return }
        if let snapshot = try? await backend.entitlement() {
            freeLeft = snapshot.freeLeft
            if snapshot.entitled { entitled = true }
        }
    }

    func purchase(_ product: Product) async {
        loading = true
        defer { loading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let tx) = verification else {
                    message = "购买凭据校验失败，请重试"
                    return
                }
                await report(tx)
                await tx.finish()
                await refreshEntitlements()
                message = "已开通，回到聊天里继续用"
            case .userCancelled:
                break
            case .pending:
                message = "购买待确认，确认后自动生效"
            @unknown default:
                break
            }
        } catch {
            message = "购买失败：\(error.localizedDescription)"
        }
    }

    func restore() async {
        loading = true
        defer { loading = false }
        try? await AppStore.sync()
        await refreshEntitlements()
        await refreshQuota()
        message = entitled ? "已恢复订阅" : "没有找到可恢复的订阅"
    }

    private func report(_ tx: StoreKit.Transaction) async {
        guard let backend else { return }
        try? await backend.verifyPurchase(
            transactionId: String(tx.id),
            productId: tx.productID,
            expiresAt: tx.expirationDate
        )
    }
}

// MARK: - 主界面

struct ContentView: View {
    @ObservedObject var store: SubscriptionStore
    @State private var input: String = ""
    @State private var extra: String = ""
    @State private var options: [ReplyOption] = []
    @State private var read: String = ""
    @State private var isLoading = false
    @State private var errorText = ""
    @State private var showSettings = false
    @State private var showPaywall = false
    @State private var settings = Settings.load()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusCard
                    editorCard
                    if !errorText.isEmpty { errorCard }
                    if !read.isEmpty { readCard }
                    if !options.isEmpty { optionsList }
                    guideCard
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("狗头军师")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("设置") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(settings: $settings)
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(store: store)
            }
            .onChange(of: showSettings) { _, newValue in
                if !newValue {
                    settings = Settings.load()
                    Task { await store.refreshQuota() }
                }
            }
            .task { await store.bootstrap() }
        }
    }

    // MARK: 订阅状态

    private var statusCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(store.entitled ? "已订阅" : "免费版")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(store.entitled ? .teal : .primary)
                Text(statusDetail)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Spacer()
            if !store.entitled {
                Button("订阅") { showPaywall = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.teal)
                    .cornerRadius(9)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private var statusDetail: String {
        if store.entitled { return "无限次 · 键盘里直接用" }
        if let left = store.freeLeft {
            return left > 0 ? "还剩 \(left) 次免费" : "免费次数已用完"
        }
        return "每人 \(RemoteConfig.freeUses) 次免费"
    }

    // MARK: 输入

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("粘贴聊天记录")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)

            TextEditor(text: $input)
                .frame(minHeight: 150)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(10)

            TextField("这次想往哪走（可选，例：推进邀约 / 更稳一点）", text: $extra)
                .font(.system(size: 13))
                .padding(10)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(10)

            Button {
                if let clip = UIPasteboard.general.string { input = clip }
            } label: {
                Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    .font(.system(size: 13))
            }
            .foregroundColor(.teal)

            Button(action: generate) {
                HStack(spacing: 8) {
                    Spacer()
                    if isLoading { ProgressView().tint(.white) }
                    Text(isLoading ? "生成中…" : "生成 3 条回复")
                        .font(.system(size: 16, weight: .semibold))
                    Spacer()
                }
                .padding(.vertical, 13)
                .background(Color.teal)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .disabled(isLoading)

            Text("一行一条。「我：」开头算你，「TA：」或任意名字开头算对方；没标记就按上一行推断。话术语言自动跟随对方。")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private var errorCard: some View {
        Text(errorText)
            .font(.system(size: 13))
            .foregroundColor(.red)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08))
            .cornerRadius(12)
    }

    private var readCard: some View {
        Text(read)
            .font(.system(size: 14))
            .foregroundColor(.teal)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.teal.opacity(0.1))
            .cornerRadius(12)
    }

    private var optionsList: some View {
        VStack(spacing: 10) {
            ForEach(options) { option in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(option.tag)
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.15))
                            .foregroundColor(.teal)
                            .cornerRadius(5)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = option.text
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                                .font(.system(size: 12))
                        }
                        .foregroundColor(.teal)
                    }
                    Text(option.text)
                        .font(.system(size: 16))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(14)
            }
        }
    }

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("在聊天 App 里怎么用")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)
            Text("1. 设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 选「军师」\n2. 点「军师」→ 打开「允许完全访问」（联网必需）\n3. 聊天时长按对方消息 → 复制\n4. 打开输入框 → 切到「军师」键盘 → 点「军师」\n5. 点一条话术，直接插进输入框")
                .font(.system(size: 13))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    // MARK: 逻辑

    private func generate() {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            errorText = "先粘贴聊天记录"
            return
        }
        isLoading = true
        errorText = ""
        read = ""
        options = []
        let conversation = ChatParser.normalize(raw)
        let want = extra

        Task {
            do {
                let result = try await LLMClient(settings: Settings.load())
                    .suggest(conversation: conversation, extra: want)
                await MainActor.run {
                    read = result.read
                    options = result.options
                    isLoading = false
                }
                await store.refreshQuota()
            } catch {
                await MainActor.run {
                    if case LLMError.subscriptionRequired(let msg) = error {
                        errorText = msg
                        showPaywall = true
                    } else {
                        errorText = error.localizedDescription
                    }
                    isLoading = false
                }
            }
        }
    }
}

// MARK: - 付费墙

struct PaywallView: View {
    @ObservedObject var store: SubscriptionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("开通无限次")
                            .font(.system(size: 22, weight: .bold))
                        Text("键盘里直接出话术，不再有次数限制。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }

                    if store.products.isEmpty {
                        Text("商品加载中…如果一直转圈，检查网络后重开这个页面。")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }

                    if let weekly = store.weekly {
                        productCard(weekly, title: "按周订阅", badge: "3 天免费试用", highlight: true)
                    }
                    if let yearly = store.yearly {
                        productCard(yearly, title: "按年订阅", badge: "最划算", highlight: false)
                    }

                    Button {
                        Task { await store.restore() }
                    } label: {
                        Text("恢复购买")
                            .font(.system(size: 14))
                            .foregroundColor(.teal)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }

                    if !store.message.isEmpty {
                        Text(store.message)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("订阅自动续期，可随时在「设置 → Apple 账户 → 订阅」里取消。购买前不会扣费；试用结束前 24 小时内取消不会产生费用。")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            .navigationTitle("订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func productCard(_ product: Product, title: String, badge: String, highlight: Bool) -> some View {
        Button {
            Task { await store.purchase(product) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(highlight ? Color.teal : Color.orange)
                            .cornerRadius(4)
                    }
                    Text(product.subscription?.introductoryOffer != nil ? "含免费试用，之后 \(product.displayPrice)" : product.displayPrice)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(product.displayPrice)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.teal)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(highlight ? Color.teal.opacity(0.6) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(store.loading)
    }
}

// MARK: - 设置

struct SettingsView: View {
    @Binding var settings: Settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("订阅、剩余次数都在「订阅」页里看。日常使用不需要填任何 Key。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } header: {
                    Text("账号")
                }

                Section {
                    TextField("服务器地址", text: Binding(
                        get: { settings.serverURL ?? RemoteConfig.baseURL },
                        set: { settings.serverURL = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                } header: {
                    Text("服务器")
                } footer: {
                    Text("默认走我们的后端，模型成本由我们承担。改成你自己的地址可切到自建服务。清空则退回「自带 Key」模式。")
                }

                Section {
                    TextField("API Key", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Base URL", text: $settings.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型", text: $settings.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("高级：自带 Key（自用 / 离线部署）")
                } footer: {
                    Text("填了 Key 且清空「服务器地址」时，请求直连模型服务，不经过我们。Key 只存本机。")
                }

                Section {
                    Text("聊天内容只在你手机 → 我们的服务器 → 模型服务之间传递，不落库、不用于训练。详见隐私政策。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } header: {
                    Text("隐私")
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        settings.save()
                        dismiss()
                    }
                }
            }
        }
    }
}
