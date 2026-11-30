import AppKit
import NotificationCore
import SwiftUI

struct NotificationAppSettings: View {
    @Binding var filter: NotificationAppFilter
    let onBack: () -> Void
    @State private var apps: [String: AppCandidate]?
    @State private var isAddingApp = false
    @State private var search = ""

    private struct AppRow: Identifiable {
        let id: String
        let app: AppCandidate?
        var name: String { app?.names.first ?? id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if filter.restrictsApps && isAddingApp {
                appPicker
            } else {
                settingsPage
            }
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .task(id: filter.restrictsApps) {
            guard filter.restrictsApps, apps == nil else { return }
            let candidates = await AppIconResolver.shared.notificationCandidates(refreshInstalled: true)
            guard !Task.isCancelled else { return }
            apps = Dictionary(
                candidates.filter { !$0.bundleID.isEmpty }.map { ($0.bundleID.lowercased(), $0) },
                uniquingKeysWith: { first, _ in first }
            )
        }
    }

    @ViewBuilder private var settingsPage: some View {
        Button("設定に戻る", systemImage: "chevron.left", action: onBack)
            .buttonStyle(.plain)
        Text("通知を表示するアプリ").font(.system(size: 24, weight: .bold))

        Picker("通知を表示するアプリ", selection: $filter.restrictsApps) {
            Text("すべてのアプリ").tag(false)
            Text("選んだアプリのみ").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        if filter.restrictsApps {
            Text("バナーのアプリ名で判定します。通知元を特定できない通知は表示されません。")
                .font(.caption).foregroundStyle(.secondary)
            Button("アプリを追加", systemImage: "plus") {
                search = ""
                isAddingApp = true
            }

            if filter.selectedBundleIDs.isEmpty {
                Text("アプリが選ばれていません。").font(.caption).foregroundStyle(.secondary)
                Spacer()
            } else if let apps {
                appList(apps, adding: false)
            } else {
                loadingApps
            }
        } else {
            Spacer()
        }
    }

    @ViewBuilder private var appPicker: some View {
        Button("選んだアプリに戻る", systemImage: "chevron.left") { isAddingApp = false }
            .buttonStyle(.plain)
        Text("アプリを追加").font(.system(size: 24, weight: .bold))
        TextField("アプリを検索", text: $search)

        if let apps {
            appList(apps, adding: true)
        } else {
            loadingApps
        }
    }

    private var loadingApps: some View {
        ProgressView("アプリを読み込み中")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func appList(_ apps: [String: AppCandidate], adding: Bool) -> some View {
        let rows = Set(apps.keys).union(filter.selectedBundleIDs).map { AppRow(id: $0, app: apps[$0]) }
        let byName = Dictionary(grouping: rows, by: { AppMatcher.normalize($0.name) })
        let visibleIDs = adding ? Set(apps.keys).subtracting(filter.selectedBundleIDs) : filter.selectedBundleIDs
        let query = adding ? search.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let visible = rows.filter { row in
            guard visibleIDs.contains(row.id) else { return false }
            return query.isEmpty || ([row.id, row.name] + (row.app?.names ?? [])).contains {
                $0.localizedStandardContains(query)
            }
        }.sorted { first, second in
            let order = first.name.localizedStandardCompare(second.name)
            return order == .orderedSame ? first.id < second.id : order == .orderedAscending
        }

        return Group {
            if visible.isEmpty {
                let message: LocalizedStringKey = query.isEmpty ? "追加できるアプリがありません" : "アプリが見つかりません"
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { row in
                    let showID = (byName[AppMatcher.normalize(row.name)]?.count ?? 0) > 1
                    if adding {
                        Button {
                            filter.selectedBundleIDs.insert(row.id)
                            isAddingApp = false
                        } label: {
                            HStack {
                                appLabel(row, showID: showID)
                                Spacer()
                                Image(systemName: "plus").foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack {
                            appLabel(row, showID: showID)
                            Spacer()
                            Button {
                                filter.selectedBundleIDs.remove(row.id)
                            } label: {
                                Image(systemName: "minus.circle").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("選択から外す")
                            .accessibilityLabel(Text("「\(row.name)」を選択から外す"))
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func appLabel(_ row: AppRow, showID: Bool) -> some View {
        HStack(spacing: 8) {
            if let path = row.app?.path {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable().frame(width: 22, height: 22).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                if showID {
                    Text(row.id).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
