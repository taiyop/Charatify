import CoreFoundation
import Foundation
import NotificationCore

enum ExpressionMCPServer {
    static let launchArgument = "--mcp"

    private static let listTool = "list_expressions"
    private static let registerTool = "set_expression_asset"
    private static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let currentVersion = "2026-07-28"
    private static let capabilities: [String: Any] = ["tools": [String: Any]()]
    private static var serverInfo: [String: String] {
        ["name": "charatify", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"]
    }

    static func configuration(for executable: URL) -> String {
        let config = ["mcpServers": ["charatify": ["command": executable.path, "args": [launchArgument] as Any]]]
        let data = try? JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func run(at socketPath: String? = nil) {
        while let line = readLine() {
            guard let reply = reply(to: line, socketPath: socketPath),
                  var bytes = try? JSONSerialization.data(withJSONObject: reply) else { continue }
            bytes.append(0x0a)
            do {
                try FileHandle.standardOutput.write(contentsOf: bytes)
            } catch {
                return
            }
        }
    }

    private static func reply(to line: String, socketPath: String?) -> [String: Any]? {
        let payload: Any
        do {
            payload = try JSONSerialization.jsonObject(with: Data(line.utf8), options: .fragmentsAllowed)
        } catch {
            return rpcError(-32700, "Invalid JSON.")
        }
        guard let message = payload as? [String: Any], message["jsonrpc"] as? String == "2.0",
              let method = message["method"] as? String else { return rpcError(-32600, "Invalid request.") }
        guard let id = message["id"] else { return nil }
        guard id is String || (id as? Int != nil && !isBoolean(id)) else {
            return rpcError(-32600, "Invalid request ID.")
        }
        let params = message["params"] as? [String: Any] ?? [:]
        let meta = params["_meta"] as? [String: Any]
        let requestedVersion = meta?["io.modelcontextprotocol/protocolVersion"] as? String
        let modern = requestedVersion == currentVersion
        if let requestedVersion, !modern, !legacyVersions.contains(requestedVersion) {
            return rpcError(-32022, "Unsupported protocol version", id: id,
                            data: ["requested": requestedVersion, "supported": [currentVersion] + legacyVersions])
        }

        var result: [String: Any]
        switch method {
        case "initialize":
            guard let requested = params["protocolVersion"] as? String else {
                return rpcError(-32602, "A protocolVersion is required.", id: id)
            }
            result = ["protocolVersion": legacyVersions.contains(requested) ? requested : legacyVersions[0],
                      "capabilities": capabilities, "serverInfo": serverInfo]
        case "server/discover":
            result = ["supportedVersions": [currentVersion] + legacyVersions, "capabilities": capabilities,
                      "_meta": ["io.modelcontextprotocol/serverInfo": serverInfo]]
        case "ping": result = [:]
        case "tools/list": result = ["tools": tools]
        case "tools/call":
            guard let name = params["name"] as? String, [listTool, registerTool].contains(name) else {
                return rpcError(-32602, "Unknown Charatify tool.", id: id)
            }
            result = call(name, arguments: params["arguments"], socketPath: socketPath)
        default:
            return rpcError(-32601, "Method not found.", id: id)
        }
        if modern || method == "server/discover" { result["resultType"] = "complete" }
        return ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private static var tools: [[String: Any]] {
        [
            ["name": listTool,
             "description": "List Charatify's expression slots, their usage and registration status, and the local reference image path when a custom character is set.",
             "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false],
             "annotations": ["readOnlyHint": true, "openWorldHint": false]],
            ["name": registerTool,
             "description": "Register a local image or video as a Charatify expression. Pass replace=true only if the user approved replacing that slot.",
             "inputSchema": [
                "type": "object",
                "properties": [
                    "expression": ["type": "string", "enum": CharacterExpression.variants.map(\.rawValue)],
                    "path": ["type": "string", "description": "Absolute path to an image or video on the Mac running Charatify."],
                    "replace": ["type": "boolean", "default": false]
                ],
                "required": ["expression", "path"],
                "additionalProperties": false
             ],
             "annotations": ["destructiveHint": true, "openWorldHint": false]]
        ]
    }

    private static func call(_ name: String, arguments: Any?, socketPath: String?) -> [String: Any] {
        let args = arguments as? [String: Any] ?? [:]
        guard arguments == nil || arguments is [String: Any] else { return toolError("Arguments must be an object.") }
        let request: ExpressionAgentRequest
        if name == listTool {
            guard args.isEmpty else { return toolError("list_expressions takes no arguments.") }
            request = ExpressionAgentRequest(operation: .list)
        } else {
            guard Set(args.keys).isSubset(of: ["expression", "path", "replace"]),
                  let id = args["expression"] as? String, let expression = CharacterExpression(rawValue: id),
                  expression != .normal, let path = args["path"] as? String, path.hasPrefix("/"), !path.utf8.contains(0) else {
                return toolError("Choose an expression ID from list_expressions and an absolute local file path.")
            }
            if let replace = args["replace"], !isBoolean(replace) {
                return toolError("replace must be true or false.")
            }
            request = ExpressionAgentRequest(operation: .register, expression: expression, path: path,
                                             replace: args["replace"] as? Bool ?? false)
        }
        do {
            let bytes = try ExpressionAgentConnection.request(request, at: socketPath)
            let response = try JSONDecoder().decode(ExpressionAgentReply.self, from: bytes)
            if let error = response.error { return toolError(error) }
            let result = try JSONSerialization.jsonObject(with: bytes)
            return ["structuredContent": result, "content": [["type": "text", "text": String(decoding: bytes, as: UTF8.self)]]]
        } catch {
            return toolError(error.localizedDescription)
        }
    }

    private static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func toolError(_ message: String) -> [String: Any] {
        ["isError": true, "content": [["type": "text", "text": message]]]
    }

    private static func rpcError(_ code: Int, _ message: String, id: Any = NSNull(), data: Any? = nil) -> [String: Any] {
        var error: [String: Any] = ["code": code, "message": message]
        if let data { error["data"] = data }
        return ["jsonrpc": "2.0", "id": id, "error": error]
    }
}
