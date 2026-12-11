import Foundation

struct ReplyOption: Identifiable, Equatable {
    let id = UUID()
    var tag: String
    var text: String
}

struct ReplyResult: Equatable {
    var read: String
    var options: [ReplyOption]
}
