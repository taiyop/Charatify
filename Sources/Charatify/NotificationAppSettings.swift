import AppKit
import NotificationCore
import SwiftUI

struct NotificationAppSettings: View {
    @Binding var filter: NotificationAppFilter
    let onBack: () -> Void
    @State private var apps: [String: AppCandidate]?
    @State private var search = ""

    private struct AppRow: Identifiable {
        let id: String
        let app: AppCandidate?
        var name: String { app?.names.first ?? id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                if filter.selectedBundleIDs.isEmpty {
                    Text("アプリを選ぶと、そのアプリの通知が表示されます。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                TextField("アプリを検索", text: $search)

                if let apps {
                    appList(apps)
                } else {
                    ProgressView("アプリを読み込み中")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Spacer()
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

    private func appList(_ apps: [String: AppCandidate]) -> some View {
        let rows = Set(apps.keys).union(filter.selectedBundleIDs).map { AppRow(id: $0, app: apps[$0]) }
        let byName = Dictionary(grouping: rows, by: { AppMatcher.normalize($0.name) })
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = rows.filter { row in
            query.isEmpty || ([row.id, row.name] + (row.app?.names ?? [])).contains {
                $0.localizedStandardContains(query)
            }
        }.sorted { first, second in
            let order = first.name.localizedStandardCompare(second.name)
            return order == .orderedSame ? first.id < second.id : order == .orderedAscending
        }

        return Group {
            if visible.isEmpty {
                Text("アプリが見つかりません").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { row in
                    Toggle(isOn: selection(for: row.id)) {
                        HStack(spacing: 8) {
                            if let path = row.app?.path {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                    .resizable().frame(width: 22, height: 22).accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name)
                                if (byName[AppMatcher.normalize(row.name)]?.count ?? 0) > 1 {
                                    Text(row.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                .listStyle(.inset)
            }
        }
    }

    private func selection(for bundleID: String) -> Binding<Bool> {
        Binding(
            get: { filter.selectedBundleIDs.contains(bundleID) },
            set: { isSelected in
                if isSelected {
                    filter.selectedBundleIDs.insert(bundleID)
                } else {
                    filter.selectedBundleIDs.remove(bundleID)
                }
            }
        )
    }
}
