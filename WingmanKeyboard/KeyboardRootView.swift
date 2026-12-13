import SwiftUI
import UIKit

/// 键盘面板：390 × 268。高度算式 8 + 22 + 6 + 168 + 6 + 42 + 16 = 268。
struct KeyboardRootView: View {
    let onInsert: (String) -> Void
    let onDelete: () -> Void
    let onSend: () -> Void
    let onDismiss: () -> Void
    let onSpace: () -> Void
    let onNextKeyboard: () -> Void
    let readClipboard: () -> String?
    let hasFullAccess: () -> Bool

    @Environment(\.colorScheme) private var colorScheme

    @State private var options: [ReplyOption] = []
    @State private var isLoading = false
    @State private var errorText = ""
    @State private var needsSubscription = false
    @State private var showSettings = false
    @State private var showManual = false
    @State private var showIntents = false
    @State private var intents: Set<String> = []
    @State private var manualText = ""
    @State private var fullAccess = false
    @State private var probeText = ""
    @State private var keyDraft = ""
    @State private var baseDraft = ""
    @State private var modelDraft = ""
    @State private var serverDraft = ""
    @State private var appeared = true
    @State private var breathing = false
    @State private var freeLeft: Int?
    @State private var entitled = false

    init(onInsert: @escaping (String) -> Void,
         onDelete: @escaping () -> Void,
         onSend: @escaping () -> Void,
         onDismiss: @escaping () -> Void,
         onSpace: @escaping () -> Void,
         onNextKeyboard: @escaping () -> Void,
         readClipboard: @escaping () -> String?,
         hasFullAccess: @escaping () -> Bool) {
        self.onInsert = onInsert
        self.onDelete = onDelete
        self.onSend = onSend
        self.onDismiss = onDismiss
        self.onSpace = onSpace
        self.onNextKeyboard = onNextKeyboard
        self.readClipboard = readClipboard
        self.hasFullAccess = hasFullAccess
    }

    // MARK: - 固定高度分区

    private enum Metric {
        static let topPad: CGFloat = 8
        static let bar: CGFloat = 22
        static let gap: CGFloat = 6
        static let candidates: CGFloat = 168
        static let candidateRow: CGFloat = 56
        static let keyRow: CGFloat = 42
        static let bottomPad: CGFloat = 16
        static let keyGap: CGFloat = 6
        static let keyRadius: CGFloat = 5
        static let side: CGFloat = 12
    }

    // MARK: - 系统键帽配色（全部取自系统灰阶：深色下键亮过底）

    /// 键底：浅色 systemGray4（≈#D1D1D6），深色 tertiarySystemBackground（#2C2C2E）
    private var keyboardBackground: Color {
        colorScheme == .dark ? Color(uiColor: .tertiarySystemBackground) : Color(uiColor: .systemGray4)
    }

    /// 字母键 / 发送键：浅色白面，深色 systemGray2（键必须亮过底）
    private var keyFill: Color {
        colorScheme == .dark ? Color(uiColor: .systemGray2) : Color(uiColor: .secondarySystemGroupedBackground)
    }

    /// 功能键：浅色 systemGray2，深色 systemGray3（比字母键暗一档）
    private var functionKeyFill: Color {
        colorScheme == .dark ? Color(uiColor: .systemGray3) : Color(uiColor: .systemGray2)
    }

    private var keyLabel: Color { Color(uiColor: .label) }

    var body: some View {
        VStack(spacing: Metric.gap) {
            statusBar
            candidateArea
            keyRow
        }
        .padding(.top, Metric.topPad)
        .padding(.bottom, Metric.bottomPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(keyboardBackground)
        .onAppear {
            fullAccess = hasFullAccess()
            loadDrafts()
            refreshQuota()
        }
    }

    // MARK: - 顶部信息条 22

    private var statusBar: some View {
        HStack(spacing: 8) {
            Text("军师")
                .font(.system(size: 11))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            Spacer(minLength: 0)
            Text(statusText)
                .font(.system(size: 11))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
        }
        .padding(.horizontal, Metric.side)
        .frame(height: Metric.bar)
        .background(.ultraThinMaterial)
    }

    private var statusText: String {
        if entitled { return "已订阅" }
        if !fullAccess { return "未开完全访问" }
        if let left = freeLeft { return left > 0 ? "免费 \(left) 次" : "次数用完" }
        // 拉不到额度就说未知，不编一个「还剩 5 次」
        return Settings.load().useBackend ? "次数未知" : "未连服务器"
    }

    // MARK: - 候选区 168

    private var candidateArea: some View {
        Group {
            if !probeText.isEmpty {
                probePanel
            } else if showSettings {
                settingsPanel
            } else if showManual {
                manualPanel
            } else if showIntents {
                intentsPanel
            } else if isLoading {
                skeletonPanel
            } else if !errorText.isEmpty {
                errorPanel
            } else if options.isEmpty {
                emptyPanel
            } else {
                optionPanel
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Metric.candidates)
    }

    private var emptyPanel: some View {
        VStack(spacing: 5) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
            Text("复制对方的消息")
                .font(.system(size: 13))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            Text(fullAccess ? "然后点下面军师" : "先打开「允许完全访问」")
                .font(.system(size: 13))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var optionPanel: some View {
        VStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                Button {
                    use(option.text)
                } label: {
                    // 56 高只够一行徽标 + 两行正文，所以徽标与正文并排
                    HStack(alignment: .top, spacing: 8) {
                        Text(option.tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "备选" : option.tag)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text(option.text)
                            .font(.system(size: 15))
                            .foregroundStyle(Color(uiColor: .label))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Metric.side)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Metric.candidateRow, alignment: .center)
                    .contentShape(Rectangle())
                }
                .buttonStyle(KeyPressStyle())
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 4)
                .animation(.easeOut(duration: 0.12).delay(Double(index) * 0.02), value: appeared)
                .overlay(alignment: .bottom) {
                    if index < options.count - 1 {
                        Rectangle()
                            .fill(Color(uiColor: .separator))
                            .frame(height: 0.5)
                            .padding(.leading, Metric.side)
                    }
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(uiColor: .separator).opacity(0.7), lineWidth: 0.5)
        )
        .padding(.horizontal, Metric.side)
    }

    private var skeletonPanel: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .frame(height: Metric.candidateRow)
            }
        }
        .opacity(breathing ? 1 : 0.45)
        .padding(.horizontal, Metric.side)
        .frame(maxHeight: .infinity, alignment: .center)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
        .onDisappear { breathing = false }
    }

    private var errorPanel: some View {
        VStack(spacing: 6) {
            if needsSubscription {
                Text("免费次数用完了")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .label))
                Text("在「军师」App 里订阅后继续用")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
            } else {
                Text(errorText)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(uiColor: .systemRed))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            Button {
                generate()
            } label: {
                Text("重试")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metric.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 方向面板

    private let intentOptions = [
        "推进邀约", "试探态度", "拉长聊天", "收尾结束",
        "更撩一点", "更稳一点", "安慰对方", "幽默一点",
        "不提感情", "给台阶"
    ]

    private var intentsPanel: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text("这次想往哪走？可多选")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                Spacer(minLength: 0)
                if !intents.isEmpty {
                    Button {
                        intents.removeAll()
                    } label: {
                        Text("清空")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5),
                                    GridItem(.flexible(), spacing: 5),
                                    GridItem(.flexible(), spacing: 5)],
                          spacing: 5) {
                    ForEach(intentOptions, id: \.self) { item in
                        let on = intents.contains(item)
                        Button {
                            if on { intents.remove(item) } else { intents.insert(item) }
                        } label: {
                            Text(item)
                                .font(.system(size: 12, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Color.white : Color(uiColor: .label))
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(on ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }

            Button {
                showIntents = false
                showManual = true
            } label: {
                Text("不想复制？手动粘贴聊天记录")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metric.side)
        .padding(.vertical, 4)
    }

    // MARK: 手动粘贴面板

    private var manualPanel: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text("把聊天内容粘/打在这里，再点军师")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                Spacer(minLength: 0)
                Button {
                    showManual = false
                } label: {
                    Text("收起")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }

            TextEditor(text: $manualText)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
                )
                .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Metric.side)
        .padding(.vertical, 4)
    }

    // MARK: 设置面板（Key / Base URL / 模型 / 读入 / 测试 / 保存 / 收起键盘）

    private var settingsPanel: some View {
        ScrollView {
            VStack(spacing: 6) {
                // 服务器地址必须是键盘自己能改的，否则永远请求占位域名，次数也就对不上 App
                field("服务器地址（留空=自带 Key）", text: $serverDraft)
                field("API Key（自带 Key 模式才用）", text: $keyDraft)
                field("Base URL", text: $baseDraft)
                field("模型", text: $modelDraft)

                Button {
                    importKeyFromClipboard()
                } label: {
                    Text("📋 从剪贴板读入 Key（自动保存）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(Color(uiColor: .tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Button {
                        importServerFromClipboard()
                    } label: {
                        Text("读入服务器地址")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .background(Color(uiColor: .tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        // 剪贴板没东西时，一键回填内置默认地址
                        serverDraft = RemoteConfig.baseURL
                    } label: {
                        Text("用默认")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 62, height: 24)
                            .background(Color(uiColor: .tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onDismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 12, weight: .medium))
                        Text("收起键盘")
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                }
                .buttonStyle(.plain)

                Text("键盘里打不了字时：先在军师 App 点「复制 Key」，再点上面按钮")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(Settings.deviceIdAvailable
                     ? "设备标识：\(Settings.deviceIdShort)"
                     : "设备标识：未取到")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .textSelection(.enabled)

                // 与 App 设置页的「当前生效」对照，一致才说明两边连的是同一台服务器
                Text("服务器：\(Settings.hostLabel(serverDraft))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(serverDraft.isEmpty
                                     ? Color(uiColor: .systemOrange)
                                     : Color(uiColor: .tertiaryLabel))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .textSelection(.enabled)

                if !errorText.isEmpty {
                    Text(errorText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(uiColor: .systemRed))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, 6)
    }

    private var probePanel: some View {
        VStack(spacing: 4) {
            ScrollView {
                Text(probeText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(uiColor: .label))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                probeText = ""
            } label: {
                Text("关闭诊断")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metric.side)
        .padding(.vertical, 4)
        .textSelection(.enabled)
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 12))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
            )
    }

    // MARK: - 按键行 42

    private var keyRow: some View {
        GeometryReader { geo in
            let gap = Metric.keyGap
            let usable = geo.size.width - gap * 5
            let unit = usable / 7.2

            HStack(spacing: gap) {
                if showSettings {
                    textKey("取消", width: (usable - gap * 2) / 3, fill: functionKeyFill) { showSettings = false }
                    textKey("测试", width: (usable - gap * 2) / 3, fill: functionKeyFill) { runProbe() }
                    textKey("保存", width: (usable - gap * 2) / 3, fill: Color.accentColor, labelColor: .white) { saveSettings() }
                } else {
                    symbolKey("gearshape", width: unit) { openSettings() }
                    symbolKey("globe", width: unit) { onNextKeyboard() }
                    wingKey(width: unit * 2.2)
                    textKey("空格", width: unit, fill: functionKeyFill) { onSpace() }
                    symbolKey("delete.left", width: unit) { onDelete() }
                    sendKey(width: unit)
                }
            }
            .frame(width: geo.size.width, height: Metric.keyRow, alignment: .center)
        }
        .frame(height: Metric.keyRow)
        .padding(.horizontal, 6)
    }

    private func keyCapShape(_ fill: Color, shadowOpacity: Double = 0.28) -> some View {
        RoundedRectangle(cornerRadius: Metric.keyRadius)
            .fill(fill)
            .shadow(color: Color.black.opacity(shadowOpacity), radius: 0, x: 0, y: 1)
    }

    private func symbolKey(_ name: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(keyLabel)
                .frame(width: width, height: Metric.keyRow)
                .background(keyCapShape(functionKeyFill))
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyPressStyle())
    }

    private func textKey(_ title: String, width: CGFloat, fill: Color,
                         labelColor: Color = Color(uiColor: .label),
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(labelColor)
                .frame(width: width, height: Metric.keyRow)
                .background(keyCapShape(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyPressStyle())
    }

    /// 军师主键 = 生成 + 右侧小三角（方向面板），合成一个 tint 键。
    private func wingKey(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button {
                generate()
            } label: {
                HStack(spacing: 4) {
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.55)
                    }
                    Text(isLoading ? "想问…" : "军师")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: Metric.keyRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyPressStyle())

            Rectangle()
                .fill(Color.white.opacity(0.3))
                .frame(width: 0.5, height: 18)

            Button {
                showIntents.toggle()
                if showIntents {
                    showManual = false
                    showSettings = false
                    fullAccess = hasFullAccess()
                }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                    if !intents.isEmpty {
                        Text("\(intents.count)")
                            .font(.system(size: 10, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: intents.isEmpty ? 24 : 32, height: Metric.keyRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyPressStyle())
        }
        .frame(width: width, height: Metric.keyRow)
        .background(keyCapShape(Color.accentColor, shadowOpacity: 0.18))
    }

    private func sendKey(width: CGFloat) -> some View {
        Button {
            options = []
            onSend()
        } label: {
            HStack(spacing: 3) {
                Text("发送")
                    .font(.system(size: 14, weight: .semibold))
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(Color.accentColor)
            .frame(width: width, height: Metric.keyRow)
            .background(keyCapShape(keyFill))
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPressStyle())
    }

    // MARK: - 业务

    private func loadDrafts() {
        let current = Settings.load()
        keyDraft = current.apiKey
        baseDraft = current.baseURL
        modelDraft = current.model
        serverDraft = current.serverURL ?? ""
    }

    private func refreshQuota() {
        guard let url = Settings.load().backendURL else {
            // 自带 Key 模式没有服务端额度，别留一个旧数字误导人
            freeLeft = nil
            entitled = false
            return
        }
        Task {
            if let snapshot = try? await RemoteClient(baseURL: url).entitlement() {
                await MainActor.run {
                    entitled = snapshot.entitled
                    freeLeft = snapshot.freeLeft
                }
            } else {
                await MainActor.run { freeLeft = nil }
            }
        }
    }

    private func openSettings() {
        let current = Settings.load()
        keyDraft = current.apiKey
        baseDraft = current.baseURL
        modelDraft = current.model
        serverDraft = current.serverURL ?? ""
        errorText = ""
        probeText = ""
        showManual = false
        showIntents = false
        showSettings = true
    }

    private func saveSettings() {
        var config = Settings.load()
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = baseDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = serverDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        config.apiKey = key
        config.baseURL = base.isEmpty ? "https://api.deepseek.com/v1" : base
        config.model = model.isEmpty ? "deepseek-chat" : model
        // 清空 = 退回自带 Key 直连模式，这是有意为之
        config.serverURL = server.isEmpty ? nil : server
        config.save()
        showSettings = false
        refreshQuota()
    }

    /// 键盘扩展内 TextField 常常调不起输入法，用剪贴板当传输通道最可靠。
    /// 入口一：只收 API Key（http 是地址，不是 Key）。
    private func importKeyFromClipboard() {
        fullAccess = hasFullAccess()
        let text = (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorText = "剪贴板是空的。先到「军师」App → 设置 → 填 Key → 复制 Key 到剪贴板"
            return
        }
        guard !text.lowercased().hasPrefix("http") else {
            errorText = "剪贴板是地址不是 Key：点下面「读入服务器地址」"
            return
        }
        guard !text.contains("/"), !text.contains(" ") else {
            errorText = "剪贴板内容不像 Key：\(text.prefix(24))"
            return
        }
        var config = Settings.load()
        config.apiKey = text
        config.save()
        keyDraft = text
        errorText = ""
        options = []
        showSettings = false
    }

    /// 入口二：只收服务器地址（写 serverDraft 与 serverURL，清空则退回自带 Key）。
    private func importServerFromClipboard() {
        fullAccess = hasFullAccess()
        let text = (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.lowercased().hasPrefix("http"), URL(string: text) != nil else {
            errorText = "剪贴板里没有 http 开头的服务器地址"
            return
        }
        serverDraft = text
        var config = Settings.load()
        config.serverURL = text
        config.save()
        errorText = ""
        options = []
        showSettings = false
        refreshQuota()
    }

    private func runProbe() {
        fullAccess = hasFullAccess()
        saveSettings()
        probeText = "完全访问：\(fullAccess ? "开" : "关")\n测试中…"
        showSettings = false
        Task {
            let result = await LLMClient.probe(settings: Settings.load())
            await MainActor.run {
                probeText = "完全访问：\(fullAccess ? "开" : "关")\n" + result
            }
        }
    }

    private func generate() {
        guard !isLoading else { return }
        fullAccess = hasFullAccess()
        showSettings = false
        showManual = false
        showIntents = false
        probeText = ""
        needsSubscription = false

        let manual = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
        let clip = manual.isEmpty
            ? (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            : manual

        guard !clip.isEmpty else {
            options = []
            errorText = fullAccess
                ? "没读到内容：先在聊天里长按对方消息 → 复制"
                : "剪贴板读不到：点「军师 ▾」→ 手动粘贴聊天记录"
            return
        }
        guard fullAccess else {
            options = []
            errorText = "连接大模型需要「允许完全访问」。设置>通用>键盘>键盘>军师 → 打开完全访问"
            return
        }

        let conversation = ChatParser.normalize(clip)
        let want = intents.isEmpty
            ? ""
            : "用户这次希望的方向：" + intents.sorted().joined(separator: "、")

        isLoading = true
        errorText = ""
        options = []
        appeared = false

        Task {
            do {
                let result = try await LLMClient(settings: Settings.load())
                    .suggest(conversation: conversation, extra: want)
                await MainActor.run {
                    options = result.options
                    isLoading = false
                    withAnimation(.easeOut(duration: 0.12)) { appeared = true }
                }
                refreshQuota()
            } catch {
                await MainActor.run {
                    if let llm = error as? LLMError, case .subscriptionRequired = llm {
                        needsSubscription = true
                    }
                    errorText = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }

    private func use(_ text: String) {
        onInsert(text)
        options = []
    }
}

// MARK: - 键帽按下反馈（瞬时，无动画）

private struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
