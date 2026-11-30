import AppKit
import SwiftUI

struct ExpressionAgentInstructions: View {
    private enum CopyTarget { case configuration, prompt }
    @State private var lastCopied: CopyTarget?

    private var prompt: String {
        [
            String(localized: "Charatifyの表情差分を作成し、Charatify MCPで登録してください。次の手順を実行してください。"),
            String(localized: "1. list_expressions を呼び出して、表情のID、用途、登録状況を確認してください。対象の指定がなければ未登録の表情を対象にしてください。添付された参照画像、または referenceImagePath の画像を使い、どちらも使えない場合は参照画像を依頼してください。"),
            String(localized: "2. 利用できる画像生成・編集ツールで、元のキャラクターの顔立ち、色、服装、構図を保ったまま、各表情の用途に合う差分を1枚ずつ作成してください。文字を入れず、透過PNG（各辺8192px以下、25MB以下）で保存してください。"),
            String(localized: "3. 作成したファイルをCharatifyと同じMac上に保存し、各表情について set_expression_asset に expression（表情ID）と path（ファイルの絶対パス）を渡してください。登録済みの表情は、ユーザーがその表情の置き換えを了承した場合だけ replace: true で登録してください。"),
            String(localized: "4. 最後に list_expressions で結果を確認し、登録できた表情と、登録できなかった表情があればその理由を伝えてください。画像作成やMCP接続ができない場合は、必要な対応を伝えてください。")
        ].joined(separator: "\n\n")
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                if let executable = Bundle.main.executableURL {
                    Text("Charatifyを起動したまま、同じMacで使うエージェントに接続設定を追加してください。設定形式が異なる場合は、command と args の値を使ってください。")
                        .foregroundStyle(.secondary)
                    copyBlock("MCP接続設定", text: ExpressionMCPServer.configuration(for: executable), target: .configuration)
                }
                Divider()
                copyBlock("エージェントへの指示文", text: prompt, target: .prompt)
            }
            .padding(.top, 8)
        } label: {
            Text("AIエージェントで表情差分を作る")
                .fontWeight(.medium)
        }
        .font(.caption)
    }

    private func copyBlock(_ title: LocalizedStringKey, text: String, target: CopyTarget) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Button(lastCopied == target ? String(localized: "コピーしました") : String(localized: "コピー")) {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    if pasteboard.setString(text, forType: .string) { lastCopied = target }
                }
                .accessibilityLabel(target == .configuration ? Text("MCP接続設定をコピー") : Text("エージェントへの指示文をコピー"))
            }
            Text(verbatim: text)
                .font(target == .configuration ? .caption.monospaced() : .caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
