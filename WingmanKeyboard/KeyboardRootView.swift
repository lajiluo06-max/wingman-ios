import SwiftUI
import UIKit
import Vision
import ImageIO

/// 键盘面板：390 × 268。高度算式 8 + 22 + 6 + 168 + 6 + 42 + 16 = 268。
struct KeyboardRootView: View {
    let onInsert: (String) -> Void
    let onDelete: () -> Void
    let onSend: () -> Void
    let onDismiss: () -> Void
    let onSpace: () -> Void
    let onNextKeyboard: () -> Void
    let readClipboard: () -> String?
    let readClipboardImage: () -> UIImage?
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
    @State private var deepThinkDraft = false
    @State private var appeared = true
    @State private var breathing = false
    @State private var freeLeft: Int?
    @State private var entitled = false
    /// 连续收集的多条消息
    @State private var draft: [DraftLine] = []
    /// 刚复制过的话术，用来把图标变成对勾
    @State private var copiedText = ""
    /// 图片识别中
    @State private var isCollecting = false

    init(onInsert: @escaping (String) -> Void,
         onDelete: @escaping () -> Void,
         onSend: @escaping () -> Void,
         onDismiss: @escaping () -> Void,
         onSpace: @escaping () -> Void,
         onNextKeyboard: @escaping () -> Void,
         readClipboard: @escaping () -> String?,
         readClipboardImage: @escaping () -> UIImage?,
         hasFullAccess: @escaping () -> Bool) {
        self.onInsert = onInsert
        self.onDelete = onDelete
        self.onSend = onSend
        self.onDismiss = onDismiss
        self.onSpace = onSpace
        self.onNextKeyboard = onNextKeyboard
        self.readClipboard = readClipboard
        self.readClipboardImage = readClipboardImage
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
            draft = DraftStore.load()
            loadDrafts()
            refreshQuota()
        }
    }

    // MARK: - 顶部信息条 22

    private var statusBar: some View {
        HStack(spacing: 8) {
            // 有草稿时这里显示条数，点一下回到上下文面板（生成完也能继续加）
            Button {
                showCollect()
            } label: {
                HStack(spacing: 3) {
                    Text(draft.isEmpty ? "军师" : "军师 · 已收 \(draft.count) 条")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                    if !draft.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    }
                }
                .frame(height: Metric.bar)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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
        return Settings.load().useBackend ? "次数未知" : "自带 Key"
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
                collectPanel
            } else {
                optionPanel
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Metric.candidates)
    }

    /// 上下文面板：空的时候教怎么收，有草稿就列出来。
    /// 高度预算 168 = 4 + 18(头) + 6 + 96(列表/说明) + 6 + 34(按钮) + 4
    private var collectPanel: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(draft.isEmpty ? "上下文" : "已收 \(draft.count) 条 · 点 TA/我可改说话人")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if !draft.isEmpty {
                    Button {
                        draft = []
                        DraftStore.clear()
                        options = []
                        errorText = ""
                    } label: {
                        Text("清空")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 18)

            if draft.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    Text(fullAccess ? "复制消息或截屏，点下面收集" : "先打开「允许完全访问」")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                    Text("可连续收，图片会自动认出文字")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(draft) { line in
                            draftRow(line)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: .infinity)
            }

            Button {
                collectFromClipboard()
            } label: {
                HStack(spacing: 5) {
                    if isCollecting {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.6)
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(isCollecting ? "识别图片…"
                         : (draft.isEmpty ? "收集剪贴板内容" : "再收一条"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Color.accentColor.opacity(isCollecting ? 0.6 : 1),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyPressStyle())
            .disabled(isCollecting)
        }
        .padding(.horizontal, Metric.side)
        .padding(.vertical, 4)
    }

    private func draftRow(_ line: DraftLine) -> some View {
        HStack(spacing: 6) {
            Button {
                toggleSpeaker(line.id)
            } label: {
                Text(line.mine ? "我" : "TA")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(line.mine ? Color.white : Color.accentColor)
                    .frame(width: 26, height: 18)
                    .background(line.mine ? Color.accentColor : Color.accentColor.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(.plain)

            if line.image {
                Image(systemName: "photo")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }

            Text(line.text)
                .font(.system(size: 12))
                .foregroundStyle(Color(uiColor: .label))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                removeDraft(line.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 4)
        .padding(.trailing, 2)
        .frame(height: 28)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var optionPanel: some View {
        VStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                // 整行点 = 插入；右侧图标 = 只复制到剪贴板（两个都是独立按钮，不能嵌套）
                HStack(spacing: 0) {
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
                        .padding(.leading, Metric.side)
                        .padding(.trailing, 4)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: Metric.candidateRow, alignment: .center)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(KeyPressStyle())

                    Button {
                        copyText(option.text)
                    } label: {
                        Image(systemName: copiedText == option.text ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(copiedText == option.text
                                             ? Color(uiColor: .systemGreen)
                                             : Color.accentColor)
                            .frame(width: 38, height: Metric.candidateRow)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KeyPressStyle())
                }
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

            HStack(spacing: 10) {
                Button {
                    showIntents = false
                    collectFromClipboard()
                } label: {
                    Text("＋ 收一条上下文")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showIntents = false
                    showManual = true
                } label: {
                    Text("手动粘贴")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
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

                // 思考模式默认关：键盘里等 10 秒以上没法用
                Button {
                    deepThinkDraft.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text("深度思考")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(uiColor: .label))
                        Text(deepThinkDraft ? "开 · 更准但慢" : "关 · 快")
                            .font(.system(size: 11))
                            .foregroundStyle(deepThinkDraft
                                             ? Color.accentColor
                                             : Color(uiColor: .secondaryLabel))
                        Spacer(minLength: 0)
                        Image(systemName: deepThinkDraft ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundStyle(deepThinkDraft
                                             ? Color.accentColor
                                             : Color(uiColor: .tertiaryLabel))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Color(uiColor: .tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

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
        deepThinkDraft = current.deepThinking ?? false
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
        deepThinkDraft = current.deepThinking ?? false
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
        config.model = model.isEmpty ? "deepseek-flash" : model
        config.deepThinking = deepThinkDraft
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
        // 附带的原图：草稿里带 imageFile 的那几条，读成二进制一起发
        let images = draft.compactMap { $0.imageFile }.compactMap { ImageStore.data(named: $0) }
        let textLines = draft.filter { $0.imageFile == nil }

        // 优先级：收集好的多条 > 手动粘贴 > 剪贴板单条
        let clip: String
        if !textLines.isEmpty {
            clip = textLines.map { ($0.mine ? "我：" : "TA：") + $0.text }.joined(separator: "\n")
        } else if !manual.isEmpty {
            clip = manual
        } else if images.isEmpty {
            clip = (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // 只收了图没有文字：给模型一句占位，正文靠图片本身
            clip = "（这段聊天只发了图片，没有文字）"
        }

        guard !clip.isEmpty else {
            options = []
            errorText = fullAccess
                ? "没读到内容：先在聊天里长按对方消息 → 复制，再点「收集剪贴板内容」"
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
                    .suggest(conversation: conversation, extra: want, images: images)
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

    /// 只复制不插入：有些输入框（比如 Soul 的引用卡片）插入会打架，复制更稳
    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        copiedText = text
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await MainActor.run {
                if copiedText == text { copiedText = "" }
            }
        }
    }

    // MARK: 上下文草稿

    private func showCollect() {
        showSettings = false
        showManual = false
        showIntents = false
        probeText = ""
        errorText = ""
        options = []
        draft = DraftStore.load()
        fullAccess = hasFullAccess()
    }

    /// 把剪贴板当前内容追加进草稿。文字直接收，图片先认出文字再收。
    /// 同一条重复复制不会重复加入。
    private func collectFromClipboard() {
        fullAccess = hasFullAccess()
        guard fullAccess else {
            errorText = "读剪贴板需要「允许完全访问」：设置>通用>键盘>键盘>军师"
            return
        }

        let raw = readClipboard() ?? ""
        let text = DraftStore.sanitize(raw)

        // 文字优先：复制一条消息给的是纯文本
        if !text.isEmpty {
            guard !draft.contains(where: { $0.text == text }) else {
                errorText = "这条已经在里面了，复制下一条再收"
                return
            }
            guard draft.count < DraftStore.maxCount else {
                errorText = "最多 \(DraftStore.maxCount) 条，先清空或删几条"
                return
            }
            draft.append(DraftLine(text: text))
            DraftStore.save(draft)
            errorText = ""
            options = []
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }

        // 剪贴板里是图片（截屏 → 分享 → 拷贝）
        if let image = readClipboardImage() {
            collectImage(image)
            return
        }

        errorText = "剪贴板是空的：复制一条消息，或截屏后点「拷贝」再收"
    }

    /// 图片 → 原图落盘（模型可直接看）+ 端上 OCR 出文字（补充说话人结构）。
    private func collectImage(_ image: UIImage) {
        isCollecting = true
        errorText = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let fileName = ImageStore.save(image)
            let lines = ChatOCR.extract(from: image)
            DispatchQueue.main.async {
                isCollecting = false
                guard draft.count < DraftStore.maxCount else {
                    errorText = "最多 \(DraftStore.maxCount) 条，先清空或删几条"
                    return
                }
                if let fileName {
                    draft.append(DraftLine(text: "截图原图", mine: false, image: true, imageFile: fileName))
                }
                var added = 0
                for line in lines {
                    guard draft.count < DraftStore.maxCount else { break }
                    guard !draft.contains(where: { $0.text == line.text }) else { continue }
                    draft.append(DraftLine(text: line.text, mine: line.mine, image: true))
                    added += 1
                }
                guard fileName != nil || added > 0 else {
                    errorText = "这张图没存下来也没认出文字，换一张试试"
                    return
                }
                DraftStore.save(draft)
                options = []
                if added == 0 {
                    errorText = "已附原图（图里没有文字，模型会直接看图）"
                } else if added < lines.count {
                    errorText = "认出 \(lines.count) 条，收了 \(added) 条（超出上限或重复）"
                } else {
                    errorText = ""
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    private func toggleSpeaker(_ id: UUID) {
        guard let index = draft.firstIndex(where: { $0.id == id }) else { return }
        draft[index].mine.toggle()
        DraftStore.save(draft)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func removeDraft(_ id: UUID) {
        if let line = draft.first(where: { $0.id == id }), let file = line.imageFile {
            ImageStore.delete(named: file)
        }
        draft.removeAll { $0.id == id }
        DraftStore.save(draft)
    }
}

// MARK: - 键帽按下反馈（瞬时，无动画）

private struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - 截图 OCR

/// 从聊天截图里把文字按从上到下抠出来，并按左右位置猜说话人。
/// 全部在端上跑（系统 Vision），不花模型 token，也不需要视觉模型。
enum ChatOCR {
    struct Line {
        var text: String
        var mine: Bool
    }

    static func extract(from image: UIImage) -> [Line] {
        let prepared = downscale(image)
        guard let cgImage = prepared.cgImage else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage,
                                            orientation: cgOrientation(prepared.imageOrientation),
                                            options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard let observations = request.results, !observations.isEmpty else { return [] }

        // 归一化坐标原点在左下角：y 越大越靠上
        var items: [(text: String, minX: CGFloat, maxX: CGFloat, y: CGFloat)] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            // 置信度太低的多半是头像、贴纸上的花字、背景噪声
            guard candidate.confidence >= 0.25 else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let box = observation.boundingBox
            guard !isChrome(text, box: box) else { continue }
            items.append((text, box.minX, box.maxX, box.midY))
        }
        guard !items.isEmpty else { return [] }
        items.sort { $0.y > $1.y }

        // 第一步：只按几何位置把「同一段文字折行」拼起来——行距近，且左边缘或右边缘对齐。
        // 这一步故意不看说话人：说话人要等整段拼完再判，否则一条长消息的中间行
        // （左边也顶到屏幕边）会被误判成对方的，整段就被切碎了。
        var blocks: [[(text: String, minX: CGFloat, maxX: CGFloat, y: CGFloat)]] = []
        for item in items {
            if var last = blocks.last,
               let tail = last.last,
               tail.y - item.y < 0.030,
               abs(tail.minX - item.minX) < 0.05 || abs(tail.maxX - item.maxX) < 0.05 {
                last.append(item)
                blocks[blocks.count - 1] = last
            } else {
                blocks.append([item])
            }
        }

        // 第二步：整段判说话人。右气泡一定顶到屏幕右边，左气泡一定贴左边，
        // 中间地带（系统提示、居中内容）沿用上一条。
        var lines: [Line] = []
        var lastSide = false
        for block in blocks {
            let minX = block.map { $0.minX }.min() ?? 0
            let maxX = block.map { $0.maxX }.max() ?? 0
            let mine: Bool
            if maxX > 0.86 {
                mine = true
            } else if minX < 0.20 {
                mine = false
            } else {
                mine = lastSide
            }
            lastSide = mine
            var text = ""
            for piece in block {
                text = text.isEmpty ? piece.text : text + join(text, piece.text)
            }
            lines.append(Line(text: text, mine: mine))
        }

        // 第三步：相邻重复（同一句被识别两遍）只留一条
        var deduped: [Line] = []
        for line in lines where deduped.last?.text != line.text {
            deduped.append(line)
        }
        return deduped
    }

    /// 键盘扩展内存有限，先把长边压到 1600 再识别，速度和准确率都够
    private static func downscale(_ image: UIImage, maxDimension: CGFloat = 1600) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let ratio = maxDimension / longest
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func join(_ left: String, _ right: String) -> String {
        guard let tail = left.last, let head = right.first else { return right }
        // 英文之间补空格，中文直接连
        if tail.isASCII, head.isASCII, tail.isLetter || tail.isNumber, head.isLetter || head.isNumber {
            return " " + right
        }
        return right
    }

    private static func cgOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// 界面文字（时间、按钮、状态栏）不是聊天内容，混进上下文会干扰判断
    private static let chromeWords: Set<String> = [
        "发送", "说点什么", "在线", "对方正在输入", "按住 说话", "按住说话",
        "取消", "军师", "空格", "清空", "再收一条", "收集剪贴板内容",
        "返回", "更多", "搜索", "语音", "表情", "图片", "相册", "拍照", "红包",
        // 长按菜单：截图里如果带着弹出的菜单，这些也会被认出来
        "回复", "删除", "反馈", "添加表情", "转发", "收藏", "复制", "编辑", "多选",
        "举报", "拉黑", "撤回", "已读", "未读", "送达", "语音通话", "视频通话"
    ]

    /// 只要出现就一定不是聊天内容的长句（输入框占位符之类）
    private static let placeholderFragments: [String] = [
        "说点什么", "按住 说话", "按住说话", "对方正在输入", "正在输入", "发送消息", "发消息"
    ]

    /// 系统状态 / 网络标识
    private static let systemTokens: Set<String> = [
        "5G", "4G", "LTE", "WiFi", "WIFI", "WLAN", "无线局域网", "蜂窝网络", "飞行模式"
    ]

    /// 界面文字过滤：既看文字长什么样，也看它在图里的位置。
    /// 位置是最可靠的信号——顶部 5% 一定是系统状态栏，底部 9% 一定是输入栏，
    /// 这两个区域里的字无论写什么都不是聊天内容。
    private static func isChrome(_ text: String, box: CGRect) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }

        // 1) 位置：状态栏 / 输入栏
        if box.midY > 0.945 { return true }
        if box.midY < 0.085 { return true }

        // 2) 固定界面词
        if chromeWords.contains(trimmed) { return true }
        for fragment in placeholderFragments where trimmed.contains(fragment) {
            if trimmed.count <= 14 { return true }
        }

        // 3) 时间 / 日期分隔：12:34、昨天 21:30、2026年12月8日、星期一
        if trimmed.range(of: #"^(\d{1,2}[:：]\d{2}([:：]\d{2})?|\d{4}[年/.-]\d{1,2}[月/.-]\d{1,2}日?|\d{1,2}月\d{1,2}日|昨天.*|今天.*|前天.*|刚刚.*|星期[一二三四五六日天].*)$"#,
                         options: .regularExpression) != nil {
            return true
        }

        // 4) App 名和时间粘在一起：「Soul 16:411」「微信 09:2」
        if trimmed.range(of: #"^[A-Za-z][A-Za-z\s·.]{0,12}\d{1,2}[:：]\d{2}\d*$"#,
                         options: .regularExpression) != nil {
            return true
        }

        // 5) 系统指标：98 分 / 100% / 12 km
        if trimmed.range(of: #"^\d{1,3}\s*(分|%|％)$"#, options: .regularExpression) != nil { return true }
        if trimmed.range(of: #"^\d{1,3}\s*(km|m|GB|MB|KB)$"#,
                         options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if systemTokens.contains(trimmed) { return true }

        // 6) 纯数字 / 纯标点
        if trimmed.allSatisfy({ !$0.isLetter && !$0.isNumber }) { return true }
        if trimmed.allSatisfy({ $0.isNumber || $0.isWhitespace }) { return true }

        // 7) 标题栏：顶部 12% 里的纯英文短词（App 名、返回、More）
        if box.midY > 0.88, trimmed.count <= 12,
           trimmed.range(of: #"^[A-Za-z][A-Za-z\s·.]*$"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }
}
