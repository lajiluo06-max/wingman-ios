# 军师 · iOS（键盘扩展版）

形态同 Lovekey / 灵焰：**复制对话 → 键盘上点「军师」→ 3 条话术 → 点一条直接插进输入框**。
没有「选人设」这一步，装上就能用。

## 当前状态（2026-12-11）

- 仓库：https://github.com/lajiluo06-max/wingman-ios （**公开**，私有仓库的 macOS 任务会被立即取消）
- 云端编译已通过，产物：`Wingman-unsigned.ipa`（约 289 KB，含 `Wingman.app` + `PlugIns/Wingman Keyboard.appex`）
- 已知修正：`runs-on` 必须是 `macos-latest`（`macos-14` 会被秒取消）

> ⚠️ 本工程在 Windows 上生成，**没有经过 Xcode 编译验证**。首次打开若报错，见文末「兜底方案」。

---

## 一、装到 iPhone：三条路

先说明：**编译和签名这两步必须在 macOS 上完成**，Windows 做不了。三种走法按条件选：

### 路径 A｜有 Mac（最快，约 15 分钟）

1. Xcode 打开 `Wingman.xcodeproj`
2. 两个 target 的 `Signing & Capabilities` → Team 选你的 Apple ID（免费账号也行）
3. Bundle Identifier 改成不冲突的：
   - `Wingman` → `com.你的名字.wingman`
   - `Wingman Keyboard` → `com.你的名字.wingman.keyboard`（必须是主 App 的 ID + `.keyboard`）
4. iPhone 用线连 Mac → 选中 `Wingman` scheme → Run
5. iPhone 设置 → 通用 → VPN与设备管理 → 信任你的开发者证书
6. iPhone 设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 军师 → **允许完全访问**
7. 任意聊天 App 长按对方消息 → 复制 → 打开输入框 → 🌐 切到军师 → 点「军师」→ 点一条话术

免费账号签的 App **每 7 天要重新 Run 一次**；付费账号（$99/年）一年有效，还能走 TestFlight。

### 路径 B｜没有 Mac（GitHub 云端编译 + Windows 签名，约 40 分钟）

本地已经 `git init` 并提交好了，你只需要一个 GitHub 仓库。

**B1. 建仓库并推送**

1. github.com → New repository → 名字随意（如 `wingman-ios`）→ **不要**勾 README / .gitignore → Create
2. 在 Windows 终端执行（把地址换成你的）：

```bash
cd "D:\work Buddy\2026-12-08-15-28-07\Wingman-iOS"
git remote add origin https://github.com/<你的用户名>/wingman-ios.git
git branch -M main
git push -u origin main
```

> 首次 push 会弹浏览器登录 GitHub，授权一次即可。
> 不要用网页「Upload files」——隐藏目录 `.github` 会被漏掉，流水线就不会出现。

**B2. 云端编译**

3. 仓库页 → `Actions` → 左侧 `Build unsigned IPA` → `Run workflow` → 绿色按钮
4. 约 3–5 分钟跑完（绿勾）→ 点进这次运行 → 页面底部 `Artifacts` → 下载 `Wingman-unsigned-ipa`
5. 解压得到 `Wingman-unsigned.ipa`

**B3. 签名安装**

6. Windows 装 [Sideloadly](https://sideloadly.io/)，另需 iTunes 或 Microsoft Store 的「Apple Devices」提供驱动
7. iPhone 连线 → Sideloadly 顶部选到你的设备 → 把 ipa 拖进窗口 → `Apple ID` 填你的账号 → `Start`
8. 输入 Apple ID 密码（开了双重认证的话，去 appleid.apple.com 生成一个「App 专用密码」填进去）
9. iPhone：设置 → 通用 → VPN与设备管理 → 信任该开发者
10. 若提示需要开发者模式：设置 → 隐私与安全性 → 开发者模式 → 打开 → 重启手机
11. 启用键盘：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 军师 → 点开 → 允许完全访问
12. 聊天里长按对方消息复制 → 输入框 🌐 切到军师 → 点「军师」→ 点一条话术

> 免费 Apple ID 签名 **7 天过期**。过期后重复第 7 步（不用重新编译）。
> 若 Sideloadly 报错说扩展签名失败，说明免费证书对 App Extension 不友好 —— 这时只能换 $99 账号或借一台 Mac。

### 路径 C｜$99 开发者账号

走 TestFlight：Archive → 上传 App Store Connect → 内部测试员安装，一年有效，最省心。也只有在有付费账号时，**App Groups** 才能启用（见下节）。

---

## 二、免费签名 vs 付费账号（重要）

`App Groups`（App 与键盘共享配置）是**付费账号专属能力**。免费签名时它会失效，所以代码做了兜底：

- 检测不到 App Group 容器 → 自动退回各自沙盒存储
- 此时 **键盘自带设置入口**：点左下角 `⚙` → 填 API Key / Base URL / 模型 → 保存
- 付费账号 + 开启 App Groups 后，主 App 里填一次，键盘自动读到

默认组名 `group.com.yourname.wingman`，在 `Wingman/SharedSettings.swift` 里改。

---

## 三、结构

```
Wingman/                   主 App（粘贴生成 + 设置 + 使用引导）
  WingmanApp.swift         ContentView / SettingsView
  SharedSettings.swift     配置存储（App Group 可用则共享，否则各存各的）
  ChatParser.swift         把草稿文本整理成「我：/TA：」
  PromptBuilder.swift      军师提示词（技能内核）
  LLMClient.swift          调 OpenAI 兼容接口 + JSON 解析兜底
  Models.swift             数据模型
WingmanKeyboard/           键盘扩展
  KeyboardViewController.swift   UIInputViewController + 高度约束
  KeyboardRootView.swift         SwiftUI 键盘（候选区 + 设置 + 按键行）
  Info.plist                     NSExtension / RequestsOpenAccess = YES
.github/workflows/ios-build.yml  云端编译出未签名 IPA
tools/                     生成脚本（图标、工程文件，可删）
```

键位：`⚙ 设置` `🌐 切换输入法` `军师` `空格` `⌫` `换行`。

## 四、上架前必看

| 项 | 要求 |
|---|---|
| 完全访问 | `RequestsOpenAccess = YES`。审核会检查「不开完全访问也能正常输入」——空格/退格/换行不依赖网络，符合要求 |
| 隐私政策 | 必须有可访问 URL，写明「对话内容会发送给第三方模型服务商」「Key 存本机」 |
| 审核备注 | 说明键盘用途、为何需要完全访问（联网调用用户自备的模型接口） |
| 年龄分级 | 建议 17+ |
| 截图 | 需要展示键盘在聊天界面里的样子 |

风险点：**4.2 最低功能**（别只有表单）、**1.2 用户生成内容**（需可举报/可关闭）。当前用「主 App 也能独立生成」兜住前者。

## 五、兜底方案（工程打不开时）

1. Xcode → New Project → iOS App（SwiftUI，名字 `Wingman`）
2. 把 `Wingman/` 下 7 个 `.swift` 拖进工程（勾 Copy items + 主 target）
3. File → New → Target → **Custom Keyboard Extension**，命名 `Wingman Keyboard`
4. 把 `WingmanKeyboard/` 下 2 个 `.swift` 拖进扩展 target；把 `Models/SharedSettings/ChatParser/PromptBuilder/LLMClient` 的 Target Membership 也勾上扩展
5. 扩展的 Info.plist 用仓库里那份覆盖，确认 `RequestsOpenAccess` 为 `YES`
6. 需要共享配置就两个 target 都加 App Group，组名一致

## 六、还没做

- 记忆 / 关系档案（跨会话状态）
- 截图 OCR 识别整段对话（现在是复制文本）
- 反馈回填（发了之后对方怎么回）
- 人设选择（按你要求已去掉）
