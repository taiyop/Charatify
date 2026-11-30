import AppKit
import Combine
import UniformTypeIdentifiers
import CharacterIconKit
import CharacterMediaKit
import AppConfiguration
import NotificationCore

enum CharacterImportError: LocalizedError {
    case busy, occupied

    var errorDescription: String? {
        switch self {
        case .busy: String(localized: "別の素材を処理中です。完了後にもう一度お試しください。")
        case .occupied: String(localized: "この表情は登録済みです。置き換えを許可してからお試しください。")
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    static let notificationScaleRange = 0.75...1.5

    @Published var enabled: Bool { didSet { save() } }
    @Published var notificationAppFilter: NotificationAppFilter { didSet {
        defaults.set(try? JSONEncoder().encode(notificationAppFilter), forKey: "notificationAppFilter")
    } }
    @Published var displayID: String { didSet { save() } }
    @Published var x: Double { didSet { save() } }
    @Published var y: Double { didSet { save() } }
    @Published var duration: Double { didSet { save() } }
    @Published var characterSize: Double { didSet { save() } }
    @Published var notificationScale: Double { didSet { save() } }
    @Published var showInDock: Bool { didSet { save() } }
    @Published var useCharacterMenuBarIcon: Bool { didSet { save() } }
    @Published var useCharacterDockIcon: Bool { didSet { save() } }
    @Published var showAppIcon: Bool { didSet { save() } }
    @Published var expressionsEnabled: Bool { didSet { save() } }
    @Published var openOnClick: Bool { didSet { save() } }
    /// Optional per-expression media. `.normal` is never stored here: it is `media`.
    @Published private(set) var expressionMedia: [CharacterExpression: StoredCharacterMedia] = [:]
    @Published private(set) var expressionImages: [CharacterExpression: NSImage] = [:]
    @Published var iconConfiguration: CharacterIconConfiguration? { didSet {
        defaults.set(try? JSONEncoder().encode(iconConfiguration), forKey: "iconConfiguration")
    } }
    @Published var appearance: CharacterAppearance { didSet { save() } }
    @Published private(set) var media: StoredCharacterMedia?
    @Published private(set) var isImporting = false
    @Published var image: NSImage?
    @Published var imageError: String?
    @Published var screens: [NSScreen] = NSScreen.screens
    private let defaults: UserDefaults
    private lazy var mediaStore = CharacterMediaStore(root: Self.mediaRoot)

    init() {
        // The app's own bundle ID is invalid as a suite name. Standard defaults
        // already use that ID, keeping release and Dev settings separate.
        let d = UserDefaults.standard
        defaults = d
        enabled = d.object(forKey: "enabled") as? Bool ?? true
        notificationAppFilter = d.data(forKey: "notificationAppFilter")
            .flatMap { try? JSONDecoder().decode(NotificationAppFilter.self, from: $0) } ?? NotificationAppFilter()
        displayID = d.string(forKey: "displayID") ?? "main"
        x = d.object(forKey: "x") as? Double ?? 0.5
        y = d.object(forKey: "y") as? Double ?? 0.0
        duration = min(30, max(3, d.object(forKey: "duration") as? Double ?? 8))
        characterSize = min(200, max(80, d.object(forKey: "characterSize") as? Double ?? 140))
        let scale = d.object(forKey: "notificationScale") as? Double ?? 1
        let scaleRange = Self.notificationScaleRange
        notificationScale = min(scaleRange.upperBound, max(scaleRange.lowerBound, scale))
        showInDock = d.bool(forKey: "showInDock")
        useCharacterMenuBarIcon = d.bool(forKey: "useCharacterMenuBarIcon")
        useCharacterDockIcon = d.object(forKey: "useCharacterDockIcon") as? Bool ?? true
        showAppIcon = d.object(forKey: "showAppIcon") as? Bool ?? true
        expressionsEnabled = d.object(forKey: "expressionsEnabled") as? Bool ?? true
        openOnClick = d.object(forKey: "openOnClick") as? Bool ?? true
        iconConfiguration = d.data(forKey: "iconConfiguration").flatMap { try? JSONDecoder().decode(CharacterIconConfiguration.self, from: $0) }
        appearance = (d.data(forKey: "characterAppearance").flatMap { try? JSONDecoder().decode(CharacterAppearance.self, from: $0) } ?? CharacterAppearance()).clamped
        media = try? CharacterMediaStore.load(in: Self.mediaRoot)
        image = NSImage(contentsOf: media?.posterURL(in: Self.mediaRoot) ?? Self.imageURL)
        if FileManager.default.fileExists(atPath: Self.mediaRoot.appendingPathComponent("media.json").path), media == nil {
            imageError = CharacterMediaError.invalidSavedMedia.localizedDescription
        }
        for expression in CharacterExpression.variants {
            let root = Self.expressionRoot(expression)
            guard let stored = try? CharacterMediaStore.load(in: root) else { continue }
            expressionMedia[expression] = stored
            expressionImages[expression] = NSImage(contentsOf: stored.posterURL(in: root))
        }
    }

    /// Each expression is its own media store, so imports stay atomic and never touch the main character.
    static func expressionRoot(_ expression: CharacterExpression) -> URL {
        mediaRoot.appendingPathComponent("expressions", isDirectory: true)
            .appendingPathComponent(expression.rawValue, isDirectory: true)
    }

    /// The first expression in `preferences` that has media, falling back to the main character.
    func resolvedMedia(for preferences: [CharacterExpression]) -> (image: NSImage?, videoURL: URL?) {
        if expressionsEnabled {
            for expression in preferences {
                if expression == .normal { break }
                if let stored = expressionMedia[expression], let image = expressionImages[expression] {
                    return (image, stored.videoURL(in: Self.expressionRoot(expression)))
                }
            }
        }
        return (image, videoURL)
    }

    func chooseExpressionImage(_ expression: CharacterExpression) { chooseMedia(.image, expression: expression) }
    func chooseExpressionVideo(_ expression: CharacterExpression) { chooseMedia(.video, expression: expression) }

    func resetExpression(_ expression: CharacterExpression) {
        guard !isImporting, expression != .normal else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                try await CharacterMediaStore(root: Self.expressionRoot(expression)).reset()
                expressionMedia[expression] = nil
                expressionImages[expression] = nil
                imageError = nil
            } catch { imageError = error.localizedDescription }
        }
    }

    static var imageURL: URL {
        mediaRoot.appendingPathComponent("character.png")
    }

    static var mediaRoot: URL {
        AppIdentity.current.mediaRoot(in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }
    var currentImageURL: URL { media?.posterURL(in: Self.mediaRoot) ?? Self.imageURL }
    var videoURL: URL? { media?.videoURL(in: Self.mediaRoot) }

    static func id(for screen: NSScreen) -> String {
        // UUID survives display reordering/reconnects; an index does not.
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return "unknown" }
        if let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        return number.stringValue
    }

    var selectedScreen: NSScreen? {
        // NSScreen.screens.first is the designated primary display, unlike NSScreen.main
        // which follows the key window (often on the side display).
        screens.first(where: { Self.id(for: $0) == displayID }) ?? screens.first
    }

    var missingDisplay: Bool {
        displayID != "main" && !screens.contains(where: { Self.id(for: $0) == displayID })
    }

    func refreshScreens() { screens = NSScreen.screens }

    func chooseImage() { chooseMedia(.image) }
    func chooseVideo() { chooseMedia(.video) }

    private func chooseMedia(_ kind: CharacterMediaKind, expression: CharacterExpression = .normal) {
        guard !isImporting else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = kind == .video ? [.mpeg4Movie, .quickTimeMovie, UTType(filenameExtension: "m4v") ?? .movie] : [.png, .jpeg, .tiff, .heic]
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.message = kind == .video ? String(localized: "キャラクター動画を選択してください。200MB以下のMP4・MOV・M4Vに対応します。") : String(localized: "キャラクター画像を選択してください。透過PNGがおすすめです。")
        guard picker.runModal() == .OK, let url = picker.url else { return }
        Task {
            do {
                try await importMedia(url, kind: kind, expression: expression, replace: true)
            } catch { imageError = error.localizedDescription }
        }
    }

    func importMedia(_ url: URL, kind: CharacterMediaKind, expression: CharacterExpression, replace: Bool) async throws {
        guard !isImporting else { throw CharacterImportError.busy }
        guard replace || expressionMedia[expression] == nil else { throw CharacterImportError.occupied }
        isImporting = true
        imageError = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            isImporting = false
        }
        if expression == .normal {
            let imported = try await mediaStore.importFile(url, kind: kind)
            media = imported
            image = NSImage(contentsOf: imported.posterURL(in: Self.mediaRoot))
        } else {
            let root = Self.expressionRoot(expression)
            let imported = try await CharacterMediaStore(root: root).importFile(url, kind: kind)
            expressionMedia[expression] = imported
            expressionImages[expression] = NSImage(contentsOf: imported.posterURL(in: root))
        }
    }

    func resetImage() {
        guard !isImporting else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                try await mediaStore.reset()
                media = nil
                image = nil
                iconConfiguration = nil
                imageError = nil
            } catch { imageError = error.localizedDescription }
        }
    }

    private func save() {
        defaults.set(enabled, forKey: "enabled")
        defaults.set(displayID, forKey: "displayID")
        defaults.set(x, forKey: "x"); defaults.set(y, forKey: "y")
        defaults.set(duration, forKey: "duration")
        defaults.set(characterSize, forKey: "characterSize")
        defaults.set(notificationScale, forKey: "notificationScale")
        defaults.set(showInDock, forKey: "showInDock")
        defaults.set(useCharacterMenuBarIcon, forKey: "useCharacterMenuBarIcon")
        defaults.set(useCharacterDockIcon, forKey: "useCharacterDockIcon")
        defaults.set(showAppIcon, forKey: "showAppIcon")
        defaults.set(expressionsEnabled, forKey: "expressionsEnabled")
        defaults.set(openOnClick, forKey: "openOnClick")
        defaults.set(try? JSONEncoder().encode(appearance.clamped), forKey: "characterAppearance")
    }
}

