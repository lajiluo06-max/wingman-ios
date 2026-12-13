import SwiftUI
import UIKit

@main
struct WingmanApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var input: String = ""
    @State private var extra: String = ""
    @State private var options: [ReplyOption] = []
    @State private var read: String = ""
    @State private var isLoading = false
    @State private var errorText = ""
    @State private var showSettings = false
    @State private var settings = Settings.load()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
            .onChange(of: showSettings) { _, newValue in
                if !newValue { settings = Settings.load() }
            }
        }
    }

    // MARK: - 输入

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

            Text("一行一条。「我：」开头算你，「TA：」或任意名字开头算对方；没标记就按上一行推断。")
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

    // MARK: - 逻辑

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

        Task {
            do {
                let result = try await LLMClient(settings: Settings.load())
                    .suggest(conversation: conversation, extra: extra)
                await MainActor.run {
                    read = result.read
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
}

struct SettingsView: View {
    @Binding var settings: Settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("模型接口") {
                    TextField("API Key", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Base URL", text: $settings.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型", text: $settings.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Button {
                        UIPasteboard.general.string = settings.apiKey
                    } label: {
                        Label("复制 Key 到剪贴板（给键盘用）", systemImage: "doc.on.doc")
                    }
                    .disabled(settings.apiKey.isEmpty)
                    Text("DeepSeek：https://api.deepseek.com/v1　模型 deepseek-chat")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } footer: {
                    Text("免费签名下没有 App Group，App 与键盘各自存 Key。填好后点上面「复制 Key」，再去聊天里切到「军师」键盘 → 点 ⚙ → 「📋 从剪贴板读入」。Key 只存本机，不上传到我们服务器。")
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
