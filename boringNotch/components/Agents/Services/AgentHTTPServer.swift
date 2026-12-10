//
//  AgentHTTPServer.swift
//  boringNotch
//
//  Lightweight localhost-only HTTP/1.1 server (127.0.0.1) for receiving agent status events.
//

import Foundation
import Network

final class AgentHTTPServer {
    static let shared = AgentHTTPServer()
    static let defaultPort: UInt16 = 47821

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.boringnotch.agents.http", qos: .utility)
    private(set) var port: UInt16 = AgentHTTPServer.defaultPort
    private(set) var isRunning: Bool = false

    private init() {}

    func start(port: UInt16 = AgentHTTPServer.defaultPort) {
        stop()
        self.port = port

        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.isRunning = true
                    NSLog("🐾 Agents HTTP server listening on http://127.0.0.1:\(port)")
                case .failed(let error):
                    self?.isRunning = false
                    NSLog("⚠️ Agents HTTP server failed: \(error)")
                case .cancelled:
                    self?.isRunning = false
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            NSLog("⚠️ Could not start Agents HTTP server on port \(port): \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }

            if let parsed = Self.tryParseHTTPRequest(accumulated) {
                Task { @MainActor in
                    let response = await self.route(parsed)
                    self.send(response, on: connection)
                }
                return
            }

            if isComplete || error != nil || accumulated.count > 262_144 {
                self.send(Self.jsonResponse(status: 400, body: ["error": "Malformed HTTP request"]), on: connection)
                return
            }

            self.receiveRequest(on: connection, buffer: accumulated)
        }
    }

    private struct HTTPRequest {
        let method: String
        let path: String
        let body: Data
    }

    private static func tryParseHTTPRequest(_ data: Data) -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else { return nil }

        let headerData = data[..<headerEnd.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var contentLength = 0
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                contentLength = Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }

        let bodyStart = headerEnd.upperBound
        let availableBody = data.count - bodyStart
        if availableBody < contentLength {
            return nil
        }

        let body = contentLength > 0
            ? data.subdata(in: bodyStart..<(bodyStart + contentLength))
            : Data()

        return HTTPRequest(method: method, path: path, body: body)
    }

    @MainActor
    private func route(_ req: HTTPRequest) async -> Data {
        let trimmed = req.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let segments = trimmed.isEmpty ? [] : trimmed.split(separator: "/").map(String.init)

        // GET /health
        if req.method == "GET", segments == ["health"] {
            return Self.jsonResponse(
                status: 200,
                body: [
                    "ok": true,
                    "agents": AgentStore.shared.agents.count,
                    "needs_attention": AgentStore.shared.needsAttentionCount,
                    "music_playing": MusicManager.shared.isPlaying,
                    "port": Int(port)
                ]
            )
        }

        // GET /agents
        if req.method == "GET", segments == ["agents"] {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let encoded = try? encoder.encode(AgentStore.shared.sortedAgents) {
                return Self.rawJSONResponse(status: 200, json: encoded)
            }
            return Self.jsonResponse(status: 500, body: ["error": "Encoding failed"])
        }

        // POST /agents or POST/PUT /agents/:id
        if (req.method == "POST" || req.method == "PUT"),
           segments.first == "agents",
           segments.count <= 2
        {
            let pathID = segments.count == 2
                ? segments[1].removingPercentEncoding ?? segments[1]
                : nil

            let payload: AgentEventPayload
            if req.body.isEmpty {
                payload = AgentEventPayload()
            } else {
                do {
                    payload = try JSONDecoder().decode(AgentEventPayload.self, from: req.body)
                } catch {
                    return Self.jsonResponse(status: 400, body: ["error": "Invalid JSON: \(error.localizedDescription)"])
                }
            }

            guard let session = AgentStore.shared.upsert(id: pathID, payload: payload) else {
                return Self.jsonResponse(status: 200, body: ["ignored": true, "reason": "subagent"])
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let encoded = try? encoder.encode(session) {
                return Self.rawJSONResponse(status: 200, json: encoded)
            }
            return Self.jsonResponse(status: 200, body: ["id": session.id])
        }

        // DELETE /agents/:id
        if req.method == "DELETE", segments.count == 2, segments[0] == "agents" {
            let id = segments[1].removingPercentEncoding ?? segments[1]
            AgentStore.shared.remove(id: id)
            return Self.jsonResponse(status: 200, body: ["deleted": id])
        }

        // DELETE /agents
        if req.method == "DELETE", segments == ["agents"] {
            AgentStore.shared.removeAll()
            return Self.jsonResponse(status: 200, body: ["cleared": true])
        }

        return Self.jsonResponse(status: 404, body: ["error": "Not found"])
    }

    private func send(_ data: Data, on connection: NWConnection) {
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func jsonResponse(status: Int, body: [String: Any]) -> Data {
        let json = (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        return rawJSONResponse(status: status, json: json)
    }

    private static func rawJSONResponse(status: Int, json: Data) -> Data {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        default: reason = "Internal Server Error"
        }
        let header = "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(json.count)\r\n"
            + "Connection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(json)
        return out
    }
}
