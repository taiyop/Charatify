import SwiftUI
import ServiceManagement
import CharacterMediaKit
import AppConfiguration

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var monitor: NotificationMonitor
    @ObservedObject var overlay: OverlayController
    @ObservedObject var notificationTest: NotificationTest
    @ObservedObject var characterIcon: CharacterIconController
    @ObservedObject var updater: AppUpdater
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var isEditingNotificationApps = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right.fill").foregroundStyle(.teal)
                    Text("CHARACTER\nNOTIFICATION").font(.system(size: 10, weight: .bold, design: .rounded)).tracking(2)
                }
                if AppIdentity.current.isDevelopment {
                    Label("Charatify Dev · 開発版", systemImage: "hammer.fill")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                Spacer()
                CharacterCropPreview(image: settings.image, size: 150, videoURL: settings.videoURL,
                                     appearance: $settings.appearance, showsHint: true)
                    .frame(maxWidth: .infinity)
                Text("いつもの通知を、\n好きなキャラクターから。")
                    .font(.system(size: 23, weight: .semibold)).lineSpacing(6)
                Text("通知があるときだけ登場。\nいつも目に入る場所に置けます。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(5)
                Button("表示をテスト", systemImage: "play.fill") { overlay.preview() }
                    .buttonStyle(.borderedProminent).tint(.teal).controlSize(.large)
                Spacer()
                Label("画像も通知も、このMacの中だけに。", systemImage: "lock.shield")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(28).frame(width: 265)
            .background(Color.teal.opacity(0.07))
            detailsPane.frame(width: 495)
        }
        .frame(height: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: settings.enabled) { _, enabled in if !enabled { overlay.clear() }; monitor.scan() }
        .onChange(of: settings.displayID) { _, _ in overlay.reposition() }
        .onChange(of: settings.characterSize) { _, _ in overlay.reposition() }
    }

    @ViewBuilder private var detailsPane: some View {
        if isEditingNotificationApps {
            NotificationAppSettings(filter: $settings.notificationAppFilter) {
                isEditingNotificationApps = false
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("通知のある場所").font(.system(size: 24, weight: .bold))
                            Text("キャラクターと、登場する場所を選びましょう。")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("通知を表示", isOn: $settings.enabled).toggleStyle(.switch).labelsHidden().help("通知の表示を一時停止")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label(monitor.status, systemImage: monitor.trusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(monitor.trusted ? Color.teal : .orange)
                        if !monitor.trusted {
                            Text("macOS全体の通知を読み取るには、アクセシビリティでこのアプリを許可してください。")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("アクセシビリティ設定を開く") { monitor.requestPermission() }
                        } else {
                            Button("macOS通知で確認") { notificationTest.send() }.font(.caption)
                        }
                        if let message = notificationTest.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.teal.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))

                    HStack {
                        Text("通知を表示するアプリ").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button {
                            isEditingNotificationApps = true
                        } label: {
                            HStack(spacing: 6) {
                                if settings.notificationAppFilter.restrictsApps {
                                    Text("\(settings.notificationAppFilter.selectedBundleIDs.count)件のアプリ")
                                } else {
                                    Text("すべてのアプリ")
                                }
                                Image(systemName: "chevron.right").font(.caption2)
                            }
                        }
                        .accessibilityHint("通知を表示するアプリの設定を開きます")
                    }

                    section("01", "キャラクター") {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(settings.image == nil ? String(localized: "標準のねこ") : (settings.videoURL == nil ? String(localized: "カスタム画像") : String(localized: "カスタム動画"))).font(.system(size: 13, weight: .medium))
                                Text("画像25MB以下 · 動画200MB以下").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 6) {
                                Button("画像を選ぶ…") { settings.chooseImage() }
                                Button("動画を選ぶ…") { settings.chooseVideo() }
                            }.disabled(settings.isImporting)
                        }
                        if settings.isImporting {
                            HStack { ProgressView().controlSize(.small); Text("読み込み中…").font(.caption) }
                        }
                        if settings.videoURL != nil {
                            Text("MP4 / MOV / M4V · 無音でループ再生。アイコンには最初のフレームを使います。")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        if settings.image != nil {
                            Button("標準に戻す") { settings.resetImage() }.font(.caption).disabled(settings.isImporting)
                        }
                        if settings.image != nil || !settings.expressionImages.isEmpty {
                            CharacterAppearanceSettings(settings: settings)
                        }
                        if settings.image != nil { IconAdjustmentView(settings: settings, controller: characterIcon) }
                        if let error = settings.imageError { Text(error).font(.caption).foregroundStyle(.red) }
                        HStack {
                            Text("大きさ").font(.caption).frame(minWidth: 48, alignment: .leading)
                            Slider(value: $settings.characterSize, in: 80...200, step: 10)
                            Text("\(Int(settings.characterSize)) pt").font(.caption.monospacedDigit()).frame(width: 44)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("表情差分").font(.caption.weight(.medium))
                            ExpressionSettings(settings: settings, overlay: overlay)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    }

                    section("02", "表示する場所") {
                        Picker("ディスプレイ", selection: $settings.displayID) {
                            Text("メインディスプレイ").tag("main")
                            ForEach(settings.screens, id: \.self) { screen in
                                Text(screen.localizedName).tag(SettingsStore.id(for: screen))
                            }
                            if settings.missingDisplay { Text("未接続のディスプレイ").tag(settings.displayID) }
                        }.font(.caption)
                        if settings.missingDisplay {
                            Text("指定した画面が未接続のため、メイン画面に表示します。")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        HStack(spacing: 16) {
                            VStack(spacing: 5) {
                                ForEach([1.0, 0.5, 0.0], id: \.self) { y in
                                    HStack(spacing: 5) {
                                        ForEach([0.0, 0.5, 1.0], id: \.self) { x in
                                            Button {
                                                settings.x = x; settings.y = y
                                                overlay.preview()
                                            } label: {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(abs(settings.x - x) < 0.01 && abs(settings.y - y) < 0.01 ? Color.teal : Color.secondary.opacity(0.15))
                                                    .frame(width: 32, height: 18)
                                            }.buttonStyle(.plain).accessibilityLabel(positionName(x: x, y: y))
                                        }
                                    }
                                }
                            }.padding(9).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 8) {
                                Text("下のボタンで配置用プレビューを表示。\n「ここをつかんで移動」をドラッグし、\n「ここに保存」で確定します。")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button("ドラッグで位置を調整") { overlay.preview(positioning: true) }.font(.caption)
                            }
                        }
                    }

                    section("03", "表示と起動") {
                        Toggle("Dockに表示", isOn: $settings.showInDock).font(.caption)
                        Toggle("メニューバーアイコンをキャラクターに変更", isOn: $settings.useCharacterMenuBarIcon).font(.caption)
                        Toggle("Dockアイコンをキャラクターに変更", isOn: $settings.useCharacterDockIcon).font(.caption)
                        Text("それぞれオフにするとアプリ既定のアイコンを使います。キャラクター未設定時はどちらも既定のアイコンになります。")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        HStack {
                            let percentage = Text(settings.notificationScale, format: .percent.precision(.fractionLength(0)))
                            Text("通知の表示サイズ").font(.caption).accessibilityHidden(true)
                            Slider(value: $settings.notificationScale, in: SettingsStore.notificationScaleRange, step: 0.05) {
                                Text("通知の表示サイズ")
                            }
                            .labelsHidden()
                            .accessibilityValue(percentage)
                            percentage
                                .font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
                                .accessibilityHidden(true)
                        }
                        HStack {
                            Text("表示時間").font(.caption)
                            Slider(value: $settings.duration, in: 3...30, step: 1)
                            Text("\(Int(settings.duration))秒").font(.caption.monospacedDigit()).frame(width: 35)
                        }
                        Text("カーソルを重ねている間は消えません。連続した通知は順番に表示します。")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Toggle("通知元アプリのアイコンを表示", isOn: $settings.showAppIcon).font(.caption)
                        Text("バナーのアプリ名からインストール済みアプリを探します。名前が一致しない場合やWebサイトの通知では表示されません。")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Toggle("クリックで通知元を開く", isOn: $settings.openOnClick).font(.caption)
                        Text("標準バナーが画面に残っていればそれをクリックした扱いになり、通知元アプリの該当画面が開きます。バナーが消えた後はアプリを前面に出します。オフにすると本文を選択してコピーできます。")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Toggle("ログイン時に起動", isOn: $loginEnabled).font(.caption)
                            .onChange(of: loginEnabled) { _, enabled in updateLogin(enabled) }
                        if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
                    }
                    section("04", "アップデート") {
                        Text("バージョン \(updater.versionLabel)")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("アップデートを自動で確認", isOn: Binding(
                            get: { updater.automaticallyChecksForUpdates },
                            set: { updater.setAutomaticallyChecksForUpdates($0) }
                        )).font(.caption).disabled(updater.unavailableReason != nil)
                        Toggle("Nightly版も更新対象に含める", isOn: Binding(
                            get: { updater.includesNightlyUpdates },
                            set: { updater.setIncludesNightlyUpdates($0) }
                        )).font(.caption).disabled(updater.unavailableReason != nil)
                        Button("アップデートを確認…") { updater.checkForUpdates() }
                            .font(.caption).disabled(!updater.canCheckForUpdates)
                        if let activity = updater.activity {
                            Text(activity).font(.caption).foregroundStyle(.secondary)
                        }
                        if let reason = updater.unavailableReason {
                            Text(reason).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Nightly版は開発中のビルドです。オフにすると、次に利用可能な新しい安定版が案内されます。")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                            Text("1日ごとに新しいバージョンを確認します。インストール前に確認画面を表示します。")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    Text("画面に出た通知バナーを読み取ります。標準バナーも表示されます。集中モードで抑制された通知や、非表示の本文は取得できません。OSの変更により読み取れない場合があります。")
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineSpacing(3)
                }.padding(28)
            }
        }
    }

    private func positionName(x: Double, y: Double) -> String {
        let vertical = y == 1 ? String(localized: "上") : y == 0 ? String(localized: "下") : String(localized: "中央")
        let horizontal = x == 0 ? String(localized: "左") : x == 1 ? String(localized: "右") : String(localized: "中央")
        return String(localized: "\(vertical)・\(horizontal)に表示")
    }

    private func section<Content: View>(_ number: String, _ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Text(number).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(.teal)
                Text(title).font(.system(size: 13, weight: .semibold))
                Rectangle().fill(.quaternary).frame(height: 1)
            }
            content()
        }
    }

    private func updateLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = SMAppService.mainApp.status == .requiresApproval ? String(localized: "システム設定の「ログイン項目」で起動を許可してください。") : nil
        } catch {
            loginError = String(localized: "起動設定を変更できません: \(error.localizedDescription)")
            loginEnabled = SMAppService.mainApp.status == .enabled
        }
    }
}
