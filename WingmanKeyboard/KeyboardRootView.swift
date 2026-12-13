import SwiftUI
import UIKit

struct KeyboardRootView: View {
    let onInsert: (String) -> Void
    let onDelete: () -> Void
    let onSend: () -> Void
    let onDismiss: () -> Void
    let onSpace: () -> Void
    let onNextKeyboard: () -> Void
    let readClipboard: () -> String?
    let hasFullAccess: () -> Bool

    @State private var options: [ReplyOption] = []
    @State private var isLoading = false
    @State private var errorText = ""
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

    var body: some View {
        VStack(spacing: 6) {
            content
            if showSettings {
                settingsKeyRow
            } else {
                keyRow
            }
        }
        .onAppear { fullAccess = hasFullAccess() }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemGray6))
    }

    // MARK: - 主区域

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 6) {
            if !fullAccess && !showSettings {
                Text("未开启「允许完全访问」→ 读不到剪贴板、也连不上网")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(Color.orange)
                    .cornerRadius(6)
            }
            if showIntents {
                intentsPanel
            } else if showManual {
                manualArea
            } else {
                mainArea
            }
        }
    }

    private let intentOptions = [
        "推进邀约", "试探态度", "拉长聊天", "收尾结束",
        "更撩一点", "更稳一点", "安慰对方", "幽默一点",
        "不提感情", "给台阶"
    ]

    @ViewBuilder
    private var intentsPanel: some View {
        VStack(spacing: 6) {
            HStack {
                Text("这次想往哪走？（可多选，影响 3 条话术方向）")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
                if !intents.isEmpty {
                    Button("清空") { intents.removeAll() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.teal)
                }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6)],
                          spacing: 6) {
                    ForEach(intentOptions, id: \.self) { item in
                        let on = intents.contains(item)
                        Button {
                            if on { intents.remove(item) } else { intents.insert(item) }
                        } label: {
                            Text(item)
                                .font(.system(size: 12, weight: on ? .semibold : .regular))
                                .foregroundColor(on ? .white : Color(uiColor: .label))
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(on ? Color.teal : Color(uiColor: .secondarySystemBackground))
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
            .frame(maxHeight: 132)

            Button {
                showIntents = false
                showManual = true
                if showManual { fullAccess = hasFullAccess() }
            } label: {
                Label("不想复制？手动粘贴聊天记录", systemImage: "doc.on.clipboard")
                    .font(.system(size: 11.5))
                    .foregroundColor(.teal)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var manualArea: some View {
        VStack(spacing: 4) {
            HStack {
                Text("把聊天内容粘/打在这里，再点「军师」")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Button("收起") { showManual = false }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.teal)
            }
            TextEditor(text: $manualText)
                .font(.system(size: 12))
                .frame(height: 74)
                .padding(4)
                .background(Color(uiColor: .secondarySystemBackground))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(uiColor: .systemGray4), lineWidth: 0.5)
                )
        }
    }

    @ViewBuilder
    private var mainArea: some View {
        if !probeText.isEmpty {
            VStack(spacing: 4) {
                ScrollView {
                    Text(probeText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Color(uiColor: .label))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                Button("关闭诊断") { probeText = "" }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.teal)
            }
            .frame(maxHeight: 190)
        } else if showSettings {
            ScrollView { settingsPanel }
                .frame(maxHeight: 206)
        } else if isLoading {
            HStack(spacing: 8) {
                ProgressView()
                Text("军师在想…")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
        } else if !errorText.isEmpty {
            VStack(spacing: 8) {
                Text(errorText)
                    .font(.system(size: 13))
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Button("重试") { generate() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.teal)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
        } else if options.isEmpty {
            VStack(spacing: 6) {
                Text("复制对方的消息")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
                Text("然后点「军师」；想改方向点右侧 ▾")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                let cfg = Settings.load()
                if cfg.useBackend {
                    Text("免费 5 次，用完去「军师」App 里订阅")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } else if cfg.apiKey.isEmpty {
                    Text("首次使用：点 ⚙ → 「📋 从剪贴板读入」")
                        .font(.system(size: 12))
                        .foregroundColor(.orange)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(options) { option in
                        Button { use(option.text) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Text(option.tag)
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.15))
                                    .foregroundColor(.teal)
                                    .cornerRadius(5)
                                Text(option.text)
                                    .font(.system(size: 15))
                                    .foregroundColor(Color(uiColor: .label))
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(uiColor: .secondarySystemBackground))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: optionAreaHeight)
        }
    }

    /// 选项区高度跟随条数，不留空白。
    private var optionAreaHeight: CGFloat {
        min(CGFloat(options.count) * 52 + 4, 170)
    }

    // MARK: - 键盘内设置（没有 App Group 时的唯一入口）

    private var settingsPanel: some View {
        VStack(spacing: 6) {
            textField("API Key", text: $keyDraft)
            textField("Base URL", text: $baseDraft)
            textField("模型", text: $modelDraft)

            Button { importFromClipboard() } label: {
                Text("📋 从剪贴板读入（Key 或 URL，自动保存）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Color.orange)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)

            Text("键盘里打不了字 → 先在军师 App 点「复制 Key」，再点上面按钮")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !errorText.isEmpty {
                Text(errorText)
                    .font(.system(size: 10.5))
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    /// 设置态下把底部按键行换成「取消 / 测试 / 保存」，避免被键盘高度裁掉。
    private var settingsKeyRow: some View {
        HStack(spacing: 8) {
            Button { showSettings = false } label: {
                Text("取消")
                    .font(.system(size: 15))
                    .foregroundColor(Color(uiColor: .label))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .cornerRadius(9)
            }
            .buttonStyle(.plain)

            Button { runProbe() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.horizontal.circle")
                        .font(.system(size: 14, weight: .semibold))
                    Text("测试")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Color.blue)
                .cornerRadius(9)
            }
            .buttonStyle(.plain)

            Button { saveSettings() } label: {
                Text("保存")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Color.teal)
                    .cornerRadius(9)
            }
            .buttonStyle(.plain)
        }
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

    /// 键盘扩展内 TextField 常常调不起输入法，用剪贴板当传输通道最可靠。
    private func importFromClipboard() {
        fullAccess = hasFullAccess()
        let text = (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorText = "剪贴板是空的。先到「军师」App → 设置 → 填 Key → 复制 Key 到剪贴板"
            showSettings = false
            return
        }
        var config = Settings.load()
        if text.lowercased().hasPrefix("http") {
            config.baseURL = text
        } else if text.contains("/") || text.contains(" ") {
            errorText = "剪贴板内容不像 Key：\(text.prefix(24))"
            showSettings = false
            return
        } else {
            config.apiKey = text
        }
        config.save()
        keyDraft = config.apiKey
        baseDraft = config.baseURL
        modelDraft = config.model
        errorText = ""
        options = []
        showSettings = false
    }

    private func textField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 14))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color(uiColor: .secondarySystemBackground))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(uiColor: .systemGray4), lineWidth: 0.5)
            )
    }

    private func openSettings() {
        let current = Settings.load()
        keyDraft = current.apiKey
        baseDraft = current.baseURL
        modelDraft = current.model
        errorText = ""
        options = []
        showManual = false
        showIntents = false
        showSettings = true
    }

    private func saveSettings() {
        var config = Settings.load()
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = baseDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        config.apiKey = key
        config.baseURL = base.isEmpty ? "https://api.deepseek.com/v1" : base
        config.model = model.isEmpty ? "deepseek-chat" : model
        config.save()
        showSettings = false
    }

    // MARK: - 按键行

    private var keyRow: some View {
        HStack(spacing: 5) {
            symbolButton("gearshape.fill", width: 30) { openSettings() }
            symbolButton("globe", width: 30) { onNextKeyboard() }

            // 军师（主按钮）+ 右侧小三角（选方向），合成一个胶囊，省一个位置
            HStack(spacing: 0) {
                Button { generate() } label: {
                    HStack(spacing: 5) {
                        if isLoading {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.65)
                        }
                        Text(isLoading ? "想问…" : "军师")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 1, height: 18)

                Button {
                    showIntents.toggle()
                    showManual = false
                    if showIntents { fullAccess = hasFullAccess() }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                        if !intents.isEmpty {
                            Text("\(intents.count)")
                                .font(.system(size: 11, weight: .bold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(width: intents.isEmpty ? 26 : 34, height: 40)
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.teal.opacity(isLoading ? 0.6 : 1))
            )

            textButton("空格", width: 46) { onSpace() }
            symbolButton("delete.left", width: 36) { onDelete() }

            Button { options = []; onSend() } label: {
                HStack(spacing: 3) {
                    Text("发送")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.teal)
                .frame(width: 58, height: 40)
                .background(Color(uiColor: .secondarySystemBackground))
                .cornerRadius(9)
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Color.teal.opacity(0.5), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            symbolButton("keyboard.chevron.compact.down", width: 30) { onDismiss() }
        }
    }

    private func symbolButton(_ name: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(Color(uiColor: .label))
                .frame(width: width, height: 40)
                .background(Color(uiColor: .secondarySystemBackground))
                .cornerRadius(9)
        }
        .buttonStyle(.plain)
    }

    private func textButton(_ title: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(Color(uiColor: .label))
                .frame(width: width, height: 40)
                .background(Color(uiColor: .secondarySystemBackground))
                .cornerRadius(9)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 业务

    private func generate() {
        guard !isLoading else { return }
        fullAccess = hasFullAccess()
        showSettings = false
        probeText = ""

        let manual = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
        let clip = manual.isEmpty
            ? (readClipboard() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            : manual

        guard !clip.isEmpty else {
            options = []
            errorText = fullAccess
                ? "没读到内容：先在聊天里长按对方消息 → 复制；或点 ✎ 直接粘贴"
                : "剪贴板读不到（未开完全访问也行）：点 📋 手动粘贴，或去 设置>通用>键盘>键盘>军师 打开「允许完全访问」"
            return
        }
        guard fullAccess else {
            options = []
            errorText = "连接大模型需要「允许完全访问」。设置>通用>键盘>键盘>军师 → 打开完全访问"
            return
        }

        let conversation = ChatParser.normalize(clip)
        isLoading = true
        errorText = ""
        options = []
        showManual = false
        showIntents = false
        Task {
            do {
                let want = intents.isEmpty ? "" : "用户这次希望的方向：" + intents.sorted().joined(separator: "、")
                let result = try await LLMClient(settings: Settings.load())
                    .suggest(conversation: conversation, extra: want)
                await MainActor.run {
                    options = result.options
                    isLoading = false
                }
            } catch {
                await MainActor.run {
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
