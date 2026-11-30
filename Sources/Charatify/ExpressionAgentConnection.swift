import Darwin
import Foundation
import Network
import os
import AppConfiguration
import CharacterMediaKit
import NotificationCore

struct ExpressionAgentRequest: Codable, Sendable {
    enum Operation: String, Codable, Sendable { case list, register }

    let operation: Operation
    var expression: CharacterExpression? = nil
    var path: String? = nil
    var replace = false

    @MainActor
    func perform(in settings: SettingsStore) async -> ExpressionAgentReply {
        switch operation {
        case .list:
            return ExpressionAgentReply(
                expressions: CharacterExpression.variants.map { expression in
                    .init(id: expression, label: expression.label, use: expression.hint,
                          registered: settings.expressionMedia[expression] != nil,
                          kind: settings.expressionMedia[expression]?.kind)
                },
                referenceImagePath: settings.image.map { _ in settings.currentImageURL.path },
                expressionsEnabled: settings.expressionsEnabled
            )
        case .register:
            guard let expression, expression != .normal,
                  let path, path.hasPrefix("/"), !path.utf8.contains(0) else {
                return ExpressionAgentReply(error: "Choose a variant expression and an absolute local file path.")
            }
            let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let kind: CharacterMediaKind
            switch file.pathExtension.lowercased() {
            case "png", "jpg", "jpeg", "tif", "tiff", "heic": kind = .image
            case "mp4", "mov", "m4v": kind = .video
            default:
                return ExpressionAgentReply(error: "Use PNG, JPEG, TIFF, HEIC, MP4, MOV, or M4V.")
            }
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                return ExpressionAgentReply(error: "The file must exist and be readable on the Mac running Charatify.")
            }
            do {
                try await settings.importMedia(file, kind: kind, expression: expression, replace: replace)
                return ExpressionAgentReply(expression: expression, registered: true, kind: kind)
            } catch {
                return ExpressionAgentReply(error: error.localizedDescription)
            }
        }
    }
}

struct ExpressionAgentReply: Codable, Sendable {
    struct Slot: Codable, Sendable {
        let id: CharacterExpression
        let label: String
        let use: String
        let registered: Bool
        let kind: CharacterMediaKind?
    }

    var expressions: [Slot]? = nil
    var referenceImagePath: String? = nil
    var expressionsEnabled: Bool? = nil
    var expression: CharacterExpression? = nil
    var registered: Bool? = nil
    var kind: CharacterMediaKind? = nil
    var error: String? = nil
}

enum ExpressionAgentConnection {
    enum ConnectionError: LocalizedError {
        case unavailable, invalidMessage, timedOut

        var errorDescription: String? {
            switch self {
            case .unavailable: "Open the matching Charatify app on this Mac and try again."
            case .invalidMessage: "Charatify sent an invalid response. Restart the app and reconnect the MCP server."
            case .timedOut: "Charatify did not respond in time. Check the expression's current registration before retrying."
            }
        }
    }

    private static let maximumMessageSize = 32 * 1024
    static let timeout = DispatchTimeInterval.seconds(55)

    static func socketPath() throws -> String {
        // This system-managed directory is private to the current macOS user.
        // confstr gives both app and agent the same location even if TMPDIR differs.
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard length > 1 else { throw ConnectionError.unavailable }
        var directory = [CChar](repeating: 0, count: length)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &directory, length) == length else {
            throw ConnectionError.unavailable
        }
        let filename = AppIdentity.current.isDevelopment ? "charatify-dev.sock" : "charatify.sock"
        return URL(fileURLWithPath: String(cString: directory)).appendingPathComponent(filename).path
    }

    static func receive(on connection: NWConnection, completion: @escaping @Sendable (Data?) -> Void) {
        // Each side sends one bounded JSON document and then closes its write half.
        connection.receive(minimumIncompleteLength: maximumMessageSize, maximumLength: maximumMessageSize) {
            data, _, ended, error in
            completion(ended && error == nil ? data : nil)
        }
    }

    static func request(_ request: ExpressionAgentRequest, at path: String? = nil) throws -> Data {
        let address = try path ?? socketPath()
        let message = try JSONEncoder().encode(request)
        guard message.count < maximumMessageSize else { throw ConnectionError.invalidMessage }
        let connection = NWConnection(to: .unix(path: address), using: .tcp)
        let completed = DispatchSemaphore(value: 0)
        let result = OSAllocatedUnfairLock(initialState: nil as Result<Data, ConnectionError>?)
        let finish: @Sendable (Result<Data, ConnectionError>) -> Void = { reply in
            result.withLock { previous in
                guard previous == nil else { return }
                previous = reply
                completed.signal()
            }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .failed, .waiting: finish(.failure(.unavailable))
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "Charatify.ExpressionAgentClient"))
        defer { connection.cancel() }
        connection.send(content: message, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { error in
            if error != nil { finish(.failure(.unavailable)) }
        })
        receive(on: connection) { data in
            finish(data.map { .success($0) } ?? .failure(.invalidMessage))
        }
        guard completed.wait(timeout: .now() + timeout) == .success,
              let reply = result.withLock({ $0 }) else { throw ConnectionError.timedOut }
        return try reply.get()
    }
}

final class ExpressionAgentListener {
    private let listener: NWListener

    init(path: String? = nil, perform: @escaping @MainActor @Sendable (ExpressionAgentRequest) async -> ExpressionAgentReply) throws {
        let address = try path ?? ExpressionAgentConnection.socketPath()
        // A previous app exit may have left a filesystem entry behind.
        if unlink(address) != 0, errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: address)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let queue = DispatchQueue(label: "Charatify.ExpressionAgentListener")
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("Expression agent connection failed: %@", error.localizedDescription)
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + ExpressionAgentConnection.timeout) { [weak connection] in
                connection?.cancel()
            }
            ExpressionAgentConnection.receive(on: connection) { data in
                guard let data, let request = try? JSONDecoder().decode(ExpressionAgentRequest.self, from: data) else {
                    connection.cancel()
                    return
                }
                Task { @MainActor in
                    let reply = await perform(request)
                    guard let bytes = try? JSONEncoder().encode(reply) else {
                        connection.cancel()
                        return
                    }
                    connection.send(content: bytes, contentContext: .finalMessage, isComplete: true,
                                    completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
        listener.start(queue: queue)
    }

    deinit { listener.cancel() }
}
