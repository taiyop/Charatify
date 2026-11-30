import Foundation
import NotificationCore

extension CharacterExpression {
    var label: String {
        switch self {
        case .normal: String(localized: "通常")
        case .done: String(localized: "にっこり")
        case .called: String(localized: "呼ばれた")
        case .waiting: String(localized: "ねえねえ")
        case .notice: String(localized: "お知らせ")
        case .trouble: String(localized: "焦り顔")
        case .hurried: String(localized: "慌て顔")
        case .sleepy: String(localized: "眠そう")
        }
    }

    var hint: String {
        switch self {
        case .normal: String(localized: "どれにも当てはまらない通知・差分が未登録のとき")
        case .done: String(localized: "AIエージェント・開発ツールの完了報告")
        case .called: String(localized: "チャット・メールなど人からの連絡")
        case .waiting: String(localized: "入力待ち・許可待ち（本文のキーワード）")
        case .notice: String(localized: "リマインダー・カレンダー・システム")
        case .trouble: String(localized: "エラー・失敗（本文のキーワード）")
        case .hurried: String(localized: "10秒以内に3件以上届いたとき")
        case .sleepy: String(localized: "深夜0時から5時前までの通知")
        }
    }
}
