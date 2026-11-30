import SwiftUI
import NotificationCore
import CharacterMediaKit

/// Optional per-expression media. Unregistered slots fall back to the main character.
struct ExpressionSettings: View {
    @ObservedObject var settings: SettingsStore
    let overlay: OverlayController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("通知の種類で表情を切り替える", isOn: $settings.expressionsEnabled).font(.caption)
            Text("登録した表情だけを使い、未登録の種類は通常のキャラクターで表示します。判定はこのMac内で行い、本文は保存しません。")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            ExpressionAgentInstructions()
            VStack(alignment: .leading, spacing: 10) {
                ForEach(CharacterExpression.variants, id: \.self) { expression in
                    row(expression)
                }
            }.opacity(settings.expressionsEnabled ? 1 : 0.55)
            Text("表情はエラー、連続、深夜、種類別の順に優先します。深夜のDMで「眠そう」が未登録なら「呼ばれた」が使われます。")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .disabled(settings.isImporting)
    }

    private func row(_ expression: CharacterExpression) -> some View {
        HStack(spacing: 10) {
            Group {
                if let image = settings.expressionImages[expression] {
                    CharacterCropPreview(image: image, size: 40, appearance: $settings.appearance)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3]))
                        .overlay(Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(.secondary))
                        .frame(width: 40, height: 40)
                }
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(expression.label).font(.system(size: 12, weight: .semibold))
                    if settings.expressionMedia[expression]?.kind == .video {
                        Image(systemName: "video.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
                Text(expression.hint).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            let registered = settings.expressionMedia[expression] != nil
            Button("表示をテスト", systemImage: "play.fill") { overlay.preview(expression: expression) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("表示をテスト")
                .opacity(registered ? 1 : 0)
                .disabled(!registered)
                .accessibilityHidden(!registered)
            Menu(settings.expressionMedia[expression] == nil ? String(localized: "登録") : String(localized: "変更")) {
                Button("画像を選ぶ…") { settings.chooseExpressionImage(expression) }
                Button("動画を選ぶ…") { settings.chooseExpressionVideo(expression) }
                if settings.expressionMedia[expression] != nil {
                    Divider()
                    Button("削除", role: .destructive) { settings.resetExpression(expression) }
                }
            }
            .menuStyle(.borderlessButton).fixedSize().font(.caption)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(expression.label)の表情")
    }
}
