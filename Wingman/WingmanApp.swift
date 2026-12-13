import SwiftUI
import Photos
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
    /// 上一次拉取额度的失败原因；成功时清空。有值就说明「次数未知」是真的未知。
    @Published var lastError: String?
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
        guard let backend else {
            // 自带 Key 模式没有服务端额度，不显示假数字，也不算错误
            freeLeft = nil
            lastError = nil
            return
        }
        do {
            let snapshot = try await backend.entitlement()
            freeLeft = snapshot.freeLeft
            entitled = snapshot.entitled
            lastError = nil
        } catch {
            // 保留上一次的 freeLeft（可能是有效的旧值），失败原因交给界面显示
            lastError = error.localizedDescription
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
    @Environment(\.scenePhase) private var scenePhase

    @State private var input: String = ""
    @State private var extra: String = ""
    @State private var options: [ReplyOption] = []
    @State private var read: String = ""
    @State private var isLoading = false
    @State private var errorText = ""
    @State private var showSettings = false
    @State private var showPaywall = false
    @State private var settings = Settings.load()
    @State private var directions: Set<String> = []
    @State private var copiedID: UUID?
    /// 相册权限：键盘靠它直接读刚截的图
    @State private var photoAuth = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    /// App 端自己的一份方向常量，与键盘里的那份互不影响。
    private static let directionOptions = [
        "推进邀约", "试探态度", "拉长聊天", "收尾结束", "更撩一点",
        "更稳一点", "安慰对方", "幽默一点", "不提感情", "给台阶"
    ]

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canGenerate: Bool { !trimmedInput.isEmpty && !isLoading }

    // MARK: 相册授权横幅

    /// 没授权时首页顶部常驻一条，点一下就能开；被拒过就跳系统设置
    @ViewBuilder
    private var photoBanner: some View {
        if photoAuth != .authorized && photoAuth != .limited {
            Button {
                Task { await requestPhoto() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "photo.badge.checkmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(photoAuth == .denied ? "相册权限被拒绝了" : "开一下相册，截图直接出话术")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .label))
                        Text(photoAuth == .denied
                             ? "点这里去系统设置里打开「照片」"
                             : "截完图切到军师键盘，不用手动拷贝")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func requestPhoto() async {
        if photoAuth == .denied || photoAuth == .restricted {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                await UIApplication.shared.open(url)
            }
            return
        }
        photoAuth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("把最近几条粘进来，军师给你三条能直接发出去的话。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 2)

                    photoBanner
                    inputCard
                    directionChips
                    extraField

                    if !errorText.isEmpty {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(Color(uiColor: .systemRed))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                    }

                    primaryButton

                    if !options.isEmpty { replyCard }

                    subscriptionRow

                    Text("话术语言自动跟着对方走：对方用英文，就用英文回。聊天内容不落库、不用于训练。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                }
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("军师")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .regular))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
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
            .task {
                await store.bootstrap()
                photoAuth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                // 第一次进来直接问一次，别让人去设置里翻
                if photoAuth == .notDetermined {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    photoAuth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                }
            }
            // 键盘里用掉一次后切回 App，前台一变就重新拉额度
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    photoAuth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                    Task { await store.refreshQuota() }
                }
            }
        }
        .tint(Color.accentColor)
    }

    // MARK: 输入卡

    @ViewBuilder
    private var inputCard: some View {
        if trimmedInput.isEmpty {
            emptyInputCard
        } else {
            filledInputCard
        }
    }

    private var emptyInputCard: some View {
        Button {
            pasteFromClipboard()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                Text("长按粘贴聊天记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .label))
                Text("先点一下贴进来，多条用「追加一条」")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: 118)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var filledInputCard: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                ForEach(bubbles.indices, id: \.self) { index in
                    let bubble = bubbles[index]
                    HStack(spacing: 0) {
                        if bubble.mine { Spacer(minLength: 0) }
                        Text(bubble.text)
                            .font(.system(size: 16))
                            .foregroundStyle(bubble.mine ? Color.white : Color(uiColor: .label))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            // 先限宽再补内边距，气泡才不会超过 80%
                            .frame(maxWidth: 256, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(bubble.mine ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        if !bubble.mine { Spacer(minLength: 0) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color(uiColor: .separator))
                .frame(height: 0.5)
                .padding(.leading, 16)

            HStack(spacing: 18) {
                Button("重新粘贴") { pasteFromClipboard() }
                    .font(.system(size: 15))
                    .foregroundStyle(Color.accentColor)
                Button("追加一条") { appendFromClipboard() }
                    .font(.system(size: 15))
                    .foregroundStyle(Color.accentColor)
                Button("清空") { clearInput() }
                    .font(.system(size: 15))
                    .foregroundStyle(Color.accentColor)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
    }

    /// 气泡只取最后 6 条，避免卡片无限变高。
    private var bubbles: [(mine: Bool, text: String)] {
        let lines = ChatParser.normalize(trimmedInput)
            .components(separatedBy: "\n")
            .filter { !$0.isEmpty }
        let mapped = lines.map { line -> (mine: Bool, text: String) in
            if line.hasPrefix("我：") { return (true, String(line.dropFirst(2))) }
            if line.hasPrefix("TA：") { return (false, String(line.dropFirst(3))) }
            return (false, line)
        }
        return Array(mapped.suffix(6))
    }

    // MARK: 方向 chips

    private var directionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.directionOptions, id: \.self) { item in
                    let on = directions.contains(item)
                    Button {
                        toggleDirection(item)
                    } label: {
                        Text(item)
                            .font(.system(size: 14, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.white : Color(uiColor: .label))
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(on ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }

    // MARK: 这次要求

    private var extraField: some View {
        TextField("这次想往哪走（可选）", text: $extra)
            .font(.system(size: 17))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 16)
    }

    // MARK: 主按钮

    private var primaryButton: some View {
        Button(action: generate) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.8)
                }
                Text(primaryTitle)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(canGenerate || isLoading ? Color.white : Color(uiColor: .systemGray2))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(canGenerate || isLoading ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!canGenerate)
        .padding(.horizontal, 16)
    }

    private var primaryTitle: String {
        if isLoading { return "正在生成" }
        if trimmedInput.isEmpty { return "先粘贴聊天记录" }
        return options.isEmpty ? "让军师想想" : "换一批"
    }

    // MARK: 结果卡

    private var replyCard: some View {
        VStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                Button {
                    copy(option)
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(badgeText(index: index, option: option))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                        Text(option.text)
                            .font(.system(size: 17))
                            .foregroundStyle(Color(uiColor: .label))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Spacer(minLength: 0)
                            Text(copiedID == option.id ? "已复制 ✓" : "复制")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if index < options.count - 1 {
                    Rectangle()
                        .fill(Color(uiColor: .separator))
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
    }

    /// 第一行固定打「最稳」，其余用模型给的标签。
    private func badgeText(index: Int, option: ReplyOption) -> String {
        if index == 0 { return "最稳" }
        let tag = option.tag.trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? "备选" : tag
    }

    // MARK: 订阅行

    private var subscriptionRow: some View {
        Button {
            showPaywall = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(subscriptionTitle)
                        .font(.system(size: 17))
                        .foregroundStyle(Color(uiColor: .label))
                    Text(subscriptionDetail)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var subscriptionTitle: String {
        if store.entitled { return "已订阅 · 不限次数" }
        if let left = store.freeLeft {
            return left > 0 ? "免费版 · 还剩 \(left) 次" : "免费版 · 次数已用完"
        }
        // 拿不到服务端额度就不要编一个乐观数字出来
        if settings.backendURL == nil { return "自带 Key · 不计次数" }
        return "免费版 · 次数未知"
    }

    private var subscriptionDetail: String {
        if store.entitled { return "键盘里直接用，不限次数" }
        if let error = store.lastError {
            // 设备标识取不到是另一类问题，直接把它原样说清楚
            if !Settings.deviceIdAvailable { return error }
            return store.freeLeft == nil
                ? "连不上服务器，检查设置里的服务器地址\n" + error
                : "同步失败：" + error
        }
        if store.freeLeft == nil, settings.backendURL != nil {
            return "连不上服务器，检查设置里的服务器地址"
        }
        return "订阅后不限次数，键盘里直接用"
    }

    // MARK: 交互

    private func pasteFromClipboard() {
        guard let clip = UIPasteboard.general.string,
              !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorText = "剪贴板是空的：先去聊天里长按一条消息 → 复制"
            return
        }
        input = clip
        errorText = ""
        options = []
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// 追加而不是覆盖：剪贴板一次只能装一条，多复制几次就能凑出完整上下文
    private func appendFromClipboard() {
        guard let clip = UIPasteboard.general.string,
              !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorText = "剪贴板是空的：先去聊天里长按一条消息 → 复制"
            return
        }
        let base = trimmedInput
        input = base.isEmpty ? clip : base + "\n" + clip
        errorText = ""
        options = []
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func clearInput() {
        input = ""
        options = []
        read = ""
        errorText = ""
        copiedID = nil
    }

    private func toggleDirection(_ item: String) {
        if directions.contains(item) {
            directions.remove(item)
        } else {
            directions.insert(item)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func copy(_ option: ReplyOption) {
        UIPasteboard.general.string = option.text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.12)) { copiedID = option.id }
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await MainActor.run {
                if copiedID == option.id {
                    withAnimation(.easeInOut(duration: 0.12)) { copiedID = nil }
                }
            }
        }
    }

    // MARK: 逻辑

    private func generate() {
        let raw = trimmedInput
        guard !raw.isEmpty else {
            errorText = "先粘贴聊天记录"
            return
        }
        isLoading = true
        errorText = ""
        read = ""
        options = []
        copiedID = nil

        let conversation = ChatParser.normalize(raw)
        // extra 原样透传；方向上再补一句，二者一起交给模型
        var want = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        if !directions.isEmpty {
            let head = want.isEmpty ? "" : want + "。"
            want = head + "用户这次希望的方向：" + directions.sorted().joined(separator: "、")
        }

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

/// 主按钮按下缩到 0.96，80ms 内回来。
private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

// MARK: - 付费墙

struct PaywallView: View {
    @ObservedObject var store: SubscriptionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("开通无限次")
                            .font(.system(size: 22, weight: .bold))
                        Text("键盘里直接出话术，不再有次数限制。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)

                    if store.products.isEmpty {
                        Text("商品加载中…如果一直转圈，检查网络后重开这个页面。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                    }

                    VStack(spacing: 0) {
                        if let weekly = store.weekly {
                            productRow(weekly, title: "按周订阅", badge: "3 天免费试用")
                            Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5).padding(.leading, 16)
                        }
                        if let yearly = store.yearly {
                            productRow(yearly, title: "按年订阅", badge: "最划算")
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 16)

                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            Task { await store.restore() }
                        } label: {
                            Text("恢复购买")
                                .font(.system(size: 17))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)

                        if !store.message.isEmpty {
                            Text(store.message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text("订阅自动续期，可随时在「设置 → Apple 账户 → 订阅」里取消。购买前不会扣费；试用结束前 24 小时内取消不会产生费用。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .tint(Color.accentColor)
    }

    private func productRow(_ product: Product, title: String, badge: String) -> some View {
        Button {
            Task { await store.purchase(product) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .label))
                        Text(badge)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    Text(product.subscription?.introductoryOffer != nil
                         ? "含免费试用，之后 \(product.displayPrice)"
                         : product.displayPrice)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text(product.displayPrice)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.loading)
    }
}

// MARK: - 设置

struct SettingsView: View {
    @Binding var settings: Settings
    @Environment(\.dismiss) private var dismiss
    @State private var copiedServer = false
    /// 相册权限：键盘靠它直接读刚截的图
    @State private var photoStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    private var photoStatusText: String {
        switch photoStatus {
        case .authorized: return "已允许"
        case .limited: return "已允许（部分照片）"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未设置"
        @unknown default: return "未设置"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("订阅、剩余次数都在「订阅」页里看。日常使用不需要填任何 Key。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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

                    Button {
                        // 键盘里打不了长地址，靠剪贴板传过去最省事
                        UIPasteboard.general.string = settings.serverURL ?? RemoteConfig.baseURL
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        copiedServer = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            await MainActor.run { copiedServer = false }
                        }
                    } label: {
                        HStack {
                            Text(copiedServer ? "已复制，去键盘 ⚙ 点「读入服务器地址」" : "复制服务器地址到剪贴板")
                            Spacer()
                            Image(systemName: copiedServer ? "checkmark" : "doc.on.doc")
                                .foregroundStyle(copiedServer ? Color(uiColor: .systemGreen) : Color.accentColor)
                        }
                        .font(.system(size: 15))
                    }

                    HStack {
                        Text("当前生效")
                        Spacer()
                        Text(Settings.hostLabel(settings.serverURL ?? RemoteConfig.baseURL))
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .font(.system(size: 15))
                } header: {
                    Text("服务器")
                } footer: {
                    Text("默认走我们的后端，模型成本由我们承担。键盘里必须填同一个地址，否则两边次数对不上。清空则退回「自带 Key」模式。")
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
                    Toggle("深度思考（更准但更慢）", isOn: Binding(
                        get: { settings.deepThinking ?? false },
                        set: { settings.deepThinking = $0 }
                    ))
                    .font(.system(size: 15))
                } header: {
                    Text("高级：自带 Key（自用 / 离线部署）")
                } footer: {
                    Text("默认模型 deepseek-flash（DeepSeek-V4.1-Flash），能看图。深度思考打开后会先推理再回答，质量更好但要多等几秒。")
                }

                Section {
                    Button {
                        Task {
                            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                            photoStatus = status
                        }
                    } label: {
                        HStack {
                            Text("允许读取相册")
                                .foregroundStyle(Color(uiColor: .label))
                            Spacer()
                            Text(photoStatusText)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("截图直读")
                } footer: {
                    Text("授权后，键盘会直接读你刚截的聊天截图：截完切到军师键盘就自动出话术，不用再手动拷贝。")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("设备标识：\(Settings.deviceIdShort)")
                            .font(.system(size: 15, design: .monospaced))
                            .foregroundStyle(Color(uiColor: .label))
                        Text(Settings.deviceIdAvailable
                             ? "应与键盘 ⚙ 面板里显示的完全相同"
                             : "未取到设备标识：先重开一次 App，再回来核对")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("设备")
                }

                Section {
                    Text("聊天内容只在你手机 → 我们的服务器 → 模型服务之间传递，不落库、不用于训练。详见隐私政策。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
        .tint(Color.accentColor)
    }
}
