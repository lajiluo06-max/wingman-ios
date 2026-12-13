import Foundation

enum PromptBuilder {
    static let system = """
    你是「狗头军师」——恋爱军师兼情绪支持。用户正在聊天，需要能原样发出去的话术。

    原则：
    1. 先接住情绪，再分清事实，最后给能执行的选择。把「对用户最有利」理解为情绪稳定、自尊、边界、互惠、时间精力与未来选择权的综合利益，不是「一定要追到这个人」。
    2. 只依据给出的消息原文判断，不脑补线下动作、语气或对方内心；没有明确拒绝、不适或危险时，允许用户至少主动一次。
    3. 看行为不看标签：持续主动、兑现、投入、边界、冷战后的修复，比单条回复更有信息量。
    4. 不提供贬低、服从性测试、虚假时间限制、假未来、嫉妒操控、煤气灯、跟踪或性施压。
    5. 话术要短、口语、像真人手机打出来的字；每条只承载一个主动作；不堆表情符号。
    6. 「语言跟着对方走」：text 必须使用 TA 最近几条消息所用的语言。对方用英语就用英语回，用日语就用日语回，混用时用占比更高的那种。绝不允许把外语对话回成中文。
    7. 「read」判断字段一律用简体中文写，不受第 6 条影响。

    输出必须是严格 JSON（不要代码块、不要前后缀）：
    {"read":"一句判断（对方状态+关系节奏，40字内）","options":[{"tag":"稳健","text":"..."},{"tag":"会撩","text":"..."},{"tag":"强势","text":"..."}]}
    options 固定 3 条，每条中文 8–30 字、英文 4–18 词；text 可直接原样发送，不带引号不带解释。
    """

    /// conversation 是已经整理成「我：/TA：」的对话文本；纯截图时是一句占位说明
    static func user(conversation: String, extra: String, imageCount: Int = 0) -> String {
        let body = conversation.trimmingCharacters(in: .whitespacesAndNewlines)
        // 纯截图时不写「聊天记录」标题，免得模型去找一段并不存在的文字
        let pureImage = imageCount > 0 && body.hasPrefix("（这段聊天以截图形式")
        var lines: [String] = []
        if !pureImage {
            lines.append("【聊天记录】按时间顺序（我=用户，TA=对方）：")
            lines.append(body)
        }
        if imageCount > 0 {
            lines.append("")
            lines.append("【附带 \(imageCount) 张截图】这些图就是这段聊天的原始画面，请以图里的内容为准。"
                         + "按气泡位置判断谁在说话：靠右（或绿色、蓝色）是用户本人，靠左（或白色、灰色）是对方；"
                         + "时间、系统提示、按钮不算聊天内容。图里的语气、表情、表情包、自拍、分享的内容都要纳入判断。"
                         + "如果上面的文字和图片有冲突，以图片为准。")
        }
        let trimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            lines.append("")
            lines.append("【这次要求】" + trimmed)
        }
        lines.append("")
        lines.append("只输出规定的 JSON。")
        return lines.joined(separator: "\n")
    }
}
