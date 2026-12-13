import SwiftUI
import UIKit
import Combine
import Photos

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
    @State private var autoShotDraft = true
    /// 相册读取权限状态：没授权时界面上给一个授权按钮
    @State private var photoAuth: PHAuthorizationStatus = .notDetermined
    /// 已用到哪一刻的截图：比这个时间更早的都不再自动收
    private static let shotFloorKey = "wingman.shotFloor"
    /// 正在从相册取图，防止连点/多次通知同时取同一张
    @State private var pickingShot = false
    /// 点开的大图预览，非空时候选区整块显示它
    @State private var previewImage: UIImage?
    @State private var appeared = true
    @State private var breathing = false
    @State private var freeLeft: Int?
    @State private var entitled = false
    /// 连续收集的多条消息
    @State private var draft: [DraftLine] = []
    /// 刚复制过的话术，用来把图标变成对勾
    @State private var copiedText = ""
    /// 存图中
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
            photoAuth = PhotoScreenshot.status
            autoPickScreenshot()
        }
        // 键盘每次弹出都看一眼剪贴板
        .onReceive(NotificationCenter.default.publisher(for: .wingmanDidAppear)) { _ in
            autoPickScreenshot()
        }
        // 键盘已经开着的时候截的图（轻点背面 / 快捷指令），剪贴板一变就接住
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
            autoPickScreenshot()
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

            // 没授权相册时，这里常驻一个入口：报错面板会盖住空态，
            // 只在空态里放按钮的话用户永远看不到。
            if fullAccess, !PhotoScreenshot.canRead {
                Button {
                    requestPhotoAccess()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 9, weight: .semibold))
                        Text(photoAuth == .denied ? "去开相册" : "允许相册")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7)
                    .frame(height: 16)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(KeyPressStyle())
            }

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
            if let previewImage {
                previewPanel(previewImage)
            } else if !probeText.isEmpty {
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

    /// 点截图行后的大图：等比铺满候选区，点任意处收起
    private func previewPanel(_ image: UIImage) -> some View {
        Button {
            previewImage = nil
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Color(uiColor: .secondarySystemGroupedBackground)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                Text("点这里收起")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPressStyle())
        .padding(.horizontal, Metric.side)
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
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 21, weight: .light))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))

                    if !fullAccess {
                        Text("先打开「允许完全访问」")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                        Text("设置 > 通用 > 键盘 > 键盘 > 军师")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    } else if PhotoScreenshot.canRead {
                        Text("截图后切过来就自动出话术")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                        Text("也可以长按截图缩略图「拷贝」")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    } else {
                        Text("授权后，截完图切过来就能直接生成")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                        Button {
                            requestPhotoAccess()
                        } label: {
                            Text(photoAuth == .denied ? "去「军师」App 里允许相册"
                                 : "允许读取相册（只需一次）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 26)
                                .background(Color.accentColor, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(KeyPressStyle())
                    }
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
                    Text(isCollecting ? "读取图片…"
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
            if line.image {
                // 图片行没有「谁说的」，点一下看大图（确认是哪张截图）
                Button {
                    openPreview(line)
                } label: {
                    HStack(spacing: 6) {
                        photoBadge
                        rowText(line)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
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
                rowText(line)
            }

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

    private var photoBadge: some View {
        Image(systemName: "photo.fill")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: 26, height: 18)
            .background(Color.accentColor.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func rowText(_ line: DraftLine) -> some View {
        Text(line.text)
            .font(.system(size: 12))
            .foregroundStyle(Color(uiColor: .label))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openPreview(_ line: DraftLine) {
        guard let file = line.imageFile,
              let data = ImageStore.data(named: file),
              let image = UIImage(data: data) else { return }
        previewImage = image
        UISelectionFeedbackGenerator().selectionChanged()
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

                // 切到键盘就自动读新截图：省掉「打开面板 → 收集 → 生成」三步
                Button {
                    autoShotDraft.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text("自动读截图")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(uiColor: .label))
                        Text(autoShotDraft ? "开 · 切过来直接出话术" : "关 · 手动收集")
                            .font(.system(size: 11))
                            .foregroundStyle(autoShotDraft
                                             ? Color.accentColor
                                             : Color(uiColor: .secondaryLabel))
                        Spacer(minLength: 0)
                        Image(systemName: autoShotDraft ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundStyle(autoShotDraft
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
        autoShotDraft = current.autoShotOn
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
        previewImage = nil
        let current = Settings.load()
        keyDraft = current.apiKey
        baseDraft = current.baseURL
        modelDraft = current.model
        serverDraft = current.serverURL ?? ""
        deepThinkDraft = current.deepThinking ?? false
        autoShotDraft = current.autoShotOn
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
        config.autoShot = autoShotDraft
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
        previewImage = nil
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

        // 优先级：收集好的文字 > 手动粘贴 > 剪贴板单条；截图单独作为附件发
        let clip: String
        if !textLines.isEmpty {
            clip = textLines.map { ($0.mine ? "我：" : "TA：") + $0.text }.joined(separator: "\n")
        } else if !manual.isEmpty {
            clip = manual
        } else if images.isEmpty {
            clip = (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // 只有截图：正文交给图片，这里只放一句说明
            clip = "（这段聊天以截图形式附在下面，请直接看图里的对话）"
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

        // 纯截图时不要把占位说明塞进对话正文，否则模型会以为对方说了这句话
        let onlyImages = !images.isEmpty && textLines.isEmpty && manual.isEmpty
        let conversation = onlyImages ? clip : ChatParser.normalize(clip)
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
        previewImage = nil
        showSettings = false
        showManual = false
        showIntents = false
        probeText = ""
        errorText = ""
        options = []
        draft = DraftStore.load()
        fullAccess = hasFullAccess()
    }

    /// 把剪贴板当前内容追加进草稿。文字直接收，图片存原图。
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

        errorText = PhotoScreenshot.canRead
            ? "剪贴板是空的：截图会自动读入，也可以长按缩略图「拷贝」"
            : "剪贴板是空的：先点上面「允许读取相册」，之后截图自动出现"
    }

    /// 申请相册权限。扩展里可能弹不出系统框，那就把用户引到 App 里去开。
    private func requestPhotoAccess() {
        guard photoAuth != .denied else {
            errorText = "相册权限已被拒绝：到「军师」App 首页 → 允许读取相册，或设置 > 隐私与安全性 > 照片 里打开"
            return
        }
        Task {
            let status = await PhotoScreenshot.request()
            await MainActor.run {
                photoAuth = status
                if status == .authorized || status == .limited {
                    errorText = ""
                    autoPickScreenshot()
                } else {
                    errorText = "系统没弹授权框：打开「军师」App → 设置 → 允许读取相册，再回来"
                }
            }
        }
    }

    /// 切到键盘时找一张「刚截的图」：先看剪贴板，再看相册最新截图。
    /// 相册通了以后用户只需要「截屏 → 切键盘 → 点一条话术」。
    private func autoPickScreenshot() {
        photoAuth = PhotoScreenshot.status
        guard Settings.load().autoShotOn, hasFullAccess(),
              !isCollecting, !isLoading, !pickingShot else { return }

        // 1) 剪贴板里已经有新图（长按缩略图拷贝 / 从分享菜单拷贝）
        if let image = freshClipboardImage() {
            // 记下「这个时间点之前的截图别再用了」，否则相册那条路会
            // 把同一张图再收一遍，变成截图 1 + 截图 2
            Settings.store.set(Date().timeIntervalSince1970, forKey: KeyboardRootView.shotFloorKey)
            consume(image)
            return
        }

        // 2) 相册里刚截的那张
        guard PhotoScreenshot.canRead else { return }

        let floorTS = Settings.store.double(forKey: KeyboardRootView.shotFloorKey)
        let floor = floorTS > 0 ? Date(timeIntervalSince1970: floorTS) : nil
        pickingShot = true
        DispatchQueue.global(qos: .userInitiated).async {
            let hit = PhotoScreenshot.latest(after: floor)
            DispatchQueue.main.async {
                pickingShot = false
                guard let hit else { return }
                Settings.store.set(hit.date.timeIntervalSince1970, forKey: KeyboardRootView.shotFloorKey)
                consume(hit.image)
            }
        }
    }

    /// 剪贴板里的新图。同一个 changeCount 只认一次，切走再切回不会重复收。
    private func freshClipboardImage() -> UIImage? {
        let pasteboard = UIPasteboard.general
        let change = pasteboard.changeCount
        let key = "wingman.lastShotChange"
        let store = Settings.store
        guard store.integer(forKey: key) != change else { return nil }
        store.set(change, forKey: key)

        // 只自动接图片：文字可能是用户复制去别处用的，不能抢
        guard pasteboard.hasImages, let image = pasteboard.image else { return nil }

        // 只认「竖长条」的截图：照片（4:3 / 3:4）多半是用户要发给别人的，
        // 自动接管会白白烧掉一次额度。比例不对就退回手动收集。
        let size = image.size
        guard size.width > 300, size.height / max(size.width, 1) > 1.5 else { return nil }
        return image
    }

    /// 拿到一张截图后怎么处理草稿
    private func consume(_ image: UIImage) {
        if draft.contains(where: { $0.imageFile == nil }) {
            // 用户自己攒过文字：追加一条，不打断他的上下文，也不擅自生成
            collectImage(image, thenGenerate: false)
        } else {
            // 草稿里只有旧截图：这张新截图就是新上下文，换掉旧的并直接生成
            if !draft.isEmpty {
                DraftStore.clear()
                draft = []
            }
            collectImage(image, thenGenerate: true)
        }
    }

    /// 图片 → 原图落盘，草稿里只留一条「截图 N」。
    /// 不做端上 OCR：认错一两个字（时间、表情、断句）就会把整段意思带偏，
    /// 而模型本身能直接看图，看得比 OCR 准。所以原图直接给它。
    private func collectImage(_ image: UIImage, thenGenerate: Bool = false) {
        isCollecting = true
        errorText = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let fileName = ImageStore.save(image)
            DispatchQueue.main.async {
                isCollecting = false
                guard let fileName else {
                    errorText = "这张图没存下来，换一张试试"
                    return
                }
                guard draft.count < DraftStore.maxCount else {
                    errorText = "最多 \(DraftStore.maxCount) 条，先清空或删几条"
                    return
                }
                let index = draft.filter { $0.imageFile != nil }.count + 1
                draft.append(DraftLine(text: "截图 \(index)", mine: false, image: true, imageFile: fileName))
                DraftStore.save(draft)
                options = []
                errorText = ""
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if thenGenerate { generate() }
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


// MARK: - 相册里最新的截图

/// 截图不会进剪贴板，所以光监听剪贴板永远接不到「刚截的那张图」。
/// 拿到相册读取权限后，键盘可以直接取最近一张截图——用户连「拷贝」都不用点。
enum PhotoScreenshot {
    static var status: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static var canRead: Bool {
        let value = status
        return value == .authorized || value == .limited
    }

    /// 申请权限。扩展里有可能弹不出系统框，返回非授权状态时由界面引导去 App 里开。
    static func request() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// 最近一张截图。只认「5 分钟内、而且比上次用过的更晚」的那张。
    /// 用时间下限而不是 asset id：同一张图从剪贴板和相册进来时是两份数据，id 对不上。
    /// 取图是同步的，必须放在后台线程调用。
    static func latest(after floor: Date?) -> (image: UIImage, date: Date)? {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 40
        let assets = PHAsset.fetchAssets(with: .image, options: options)

        var picked: PHAsset?
        var pickedDate: Date?
        assets.enumerateObjects { asset, _, stop in
            guard asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            guard let created = asset.creationDate else { return }
            // 已经用过的那张（或更早的）直接停，避免切走再切回又生成一次
            if let floor, created <= floor {
                stop.pointee = true
                return
            }
            guard Date().timeIntervalSince(created) < 300 else {
                stop.pointee = true
                return
            }
            picked = asset
            pickedDate = created
            stop.pointee = true
        }
        guard let asset = picked, let created = pickedDate else { return nil }

        let request = PHImageRequestOptions()
        request.isSynchronous = true
        request.deliveryMode = .highQualityFormat
        request.resizeMode = .fast
        var result: UIImage?
        PHImageManager.default().requestImage(for: asset,
                                              targetSize: CGSize(width: 1400, height: 1400),
                                              contentMode: .aspectFit,
                                              options: request) { image, _ in
            result = image
        }
        guard let result else { return nil }
        return (result, created)
    }
}

// MARK: - 键帽按下反馈（瞬时，无动画）

private struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
