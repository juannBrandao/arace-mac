import AppKit
import CryptoKit
import Foundation
import Network

/// Lê o Minhas Finanças pelo MCP dele. Login OAuth no navegador (PKCE), só com `finances:read`: o Aracê não consegue alterar nada.
@MainActor
final class Finance {
    enum Problem: LocalizedError {
        case signIn, cancelled, server(String)
        var errorDescription: String? {
            switch self {
            case .signIn: "Entre de novo no Minhas Finanças."
            case .cancelled: "A conexão com o Minhas Finanças não foi concluída."
            case .server(let s): "Minhas Finanças: \(s)"
            }
        }
    }

    private struct Meta: Decodable {
        let issuer: String, authorization_endpoint: URL, token_endpoint: URL
        let registration_endpoint: URL, revocation_endpoint: URL?
    }
    private struct Token: Codable {
        var client: String, access: String, refresh: String?, expires: Date
    }
    private struct Grant: Decodable {
        let access_token: String, refresh_token: String?, expires_in: Double?, scope: String?
    }

    private struct Failure: Decodable { let error: String?, error_description: String? }

    private static let scope = "finances:read"
    private let mcp: URL, metaURL: URL, file: URL
    private let browse: (URL) -> Void
    private var token: Token?
    private var session: String?
    private let http = URLSession(configuration: {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        return c
    }())

    var connected: Bool { token != nil }

    init(mcp: URL = URL(string: "https://mcp.minhasfinancas.app.br/")!,
         meta: URL = URL(string: "https://minhasfinancas.app.br/.well-known/oauth-authorization-server/oauth")!,
         file: URL = URL.applicationSupportDirectory.appending(path: "Pilha/financas"),
         browse: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        (self.mcp, metaURL, self.file, self.browse) = (mcp, meta, file, browse)
        token = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Token.self, from: $0) }
    }

    // MARK: login

    func connect() async throws {
        let meta = try await loadMeta()
        let back = try await Callback.start()
        defer { back.stop() }
        let redirect = "http://127.0.0.1:\(back.port)/callback"

        struct Client: Decodable { let client_id: String }
        let client: Client = try await send(meta.registration_endpoint, json: [
            "client_name": "Aracê", "redirect_uris": [redirect], "token_endpoint_auth_method": "none",
            "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"], "scope": Self.scope,
        ])
        let verifier = Self.random(), state = Self.random()
        var u = URLComponents(url: meta.authorization_endpoint, resolvingAgainstBaseURL: false)!
        u.queryItems = [
            .init(name: "response_type", value: "code"), .init(name: "client_id", value: client.client_id),
            .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: Self.scope),
            .init(name: "state", value: state), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))),
            .init(name: "resource", value: mcp.absoluteString),
        ]
        browse(u.url!)

        let q = try await back.wait(state: state, seconds: 300)
        if let iss = q["iss"], iss != meta.issuer { throw Problem.cancelled }
        guard let code = q["code"] else { throw Problem.cancelled }
        let g: Grant = try await send(meta.token_endpoint, form: [
            "grant_type": "authorization_code", "code": code, "redirect_uri": redirect,
            "client_id": client.client_id, "code_verifier": verifier, "resource": mcp.absoluteString,
        ])
        if g.scope?.contains("write") == true {
            await revoke(g.refresh_token ?? g.access_token, client: client.client_id, meta)
            throw Problem.server("a permissão veio com escrita e foi recusada.")
        }
        try store(g, client: client.client_id, old: nil)
    }

    func disconnect() async {
        guard let t = token else { return }
        token = nil; session = nil
        try? FileManager.default.removeItem(at: file)
        if let meta = try? await loadMeta() { await revoke(t.refresh ?? t.access, client: t.client, meta) }
    }

    private func revoke(_ t: String, client: String, _ meta: Meta) async {
        guard let u = meta.revocation_endpoint, u.host == metaURL.host else { return }
        _ = try? await http.data(for: Self.form(u, ["token": t, "client_id": client]))
    }

    private func loadMeta() async throws -> Meta {
        let m: Meta = try await decode(URLRequest(url: metaURL))
        // O código e os tokens só vão para o próprio Minhas Finanças.
        guard [m.authorization_endpoint, m.token_endpoint].allSatisfy({ $0.host == metaURL.host && $0.scheme == metaURL.scheme }),
              m.registration_endpoint.scheme == metaURL.scheme else { throw Problem.server("endereço de login inesperado.") }
        return m
    }

    private func store(_ g: Grant, client: String, old: String?) throws {
        let t = Token(client: client, access: g.access_token, refresh: g.refresh_token ?? old,
                      expires: .now.addingTimeInterval(g.expires_in ?? 3600))
        token = t; session = nil
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        // Já nasce 0600: o token nunca fica legível para outros usuários.
        let tmp = file.appendingPathExtension("novo")
        try? fm.removeItem(at: tmp)
        guard fm.createFile(atPath: tmp.path, contents: try JSONEncoder().encode(t), attributes: [.posixPermissions: 0o600]),
              rename(tmp.path, file.path) == 0 else { throw Problem.server("não consegui guardar o acesso.") }
    }

    private func renew() async throws {
        guard let t = token else { throw Problem.signIn }
        guard let r = t.refresh else { expire(); throw Problem.signIn }
        let (data, resp) = try await http.data(for: Self.form(try await loadMeta().token_endpoint, [
            "grant_type": "refresh_token", "refresh_token": r, "client_id": t.client, "resource": mcp.absoluteString,
        ]))
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 { expire(); throw Problem.signIn }
        guard status == 200 else { throw Problem.server("erro \(status) ao renovar o acesso.") }
        guard token != nil else { throw Problem.signIn } // desconectou no meio
        try store(try JSONDecoder().decode(Grant.self, from: data), client: t.client, old: r)
    }

    private func expire() {
        token = nil; session = nil
        try? FileManager.default.removeItem(at: file)
    }

    // MARK: dados

    func fetch(now: Date = .now) async throws -> Money {
        let summary = try await call("get_financial_summary", [
            "month": Money.day(now).prefix(7), "includeLastTransactions": false, "requestUpdateOpenFinance": false,
        ])
        let soon = try await call("get_upcoming_payments", [
            "startDate": Money.day(now), "endDate": Money.day(now.addingTimeInterval(30 * 86400)),
            "includeIncomes": false, "limit": 5, "requestUpdateOpenFinance": false,
        ])
        guard let m = Money(summary: summary, upcoming: soon, at: now) else { throw Problem.server("resposta em formato inesperado.") }
        return m
    }

    private func call(_ tool: String, _ args: [String: Any]) async throws -> [String: Any] {
        if (token?.expires ?? .distantPast) < .now.addingTimeInterval(60) { try await renew() }
        for attempt in 0..<2 {
            do {
                if session == nil { try await handshake() }
                let r = try await rpc("tools/call", ["name": tool, "arguments": args], id: 2)
                guard r["isError"] as? Bool != true else { throw Problem.server("a consulta foi recusada.") }
                let text = (r["content"] as? [[String: Any]])?.first { $0["type"] as? String == "text" }?["text"] as? String
                let body = r["structuredContent"] as? [String: Any]
                    ?? text.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                guard let data = (body?["result"] as? [String: Any])?["data"] as? [String: Any] else {
                    throw Problem.server("resposta em formato inesperado.")
                }
                return data
            } catch Status.unauthorized where attempt == 0 {
                try await renew()
            } catch Status.noSession where attempt == 0 {
                session = nil
            }
        }
        throw Problem.signIn
    }

    private enum Status: Error { case unauthorized, noSession }

    private func handshake() async throws {
        session = ""
        do {
            _ = try await rpc("initialize", ["protocolVersion": "2025-06-18", "capabilities": [String: Any](),
                                             "clientInfo": ["name": "Aracê", "version": "1"]], id: 1)
            _ = try await rpc("notifications/initialized", [:], id: nil)
        } catch { session = nil; throw error }
    }

    private func rpc(_ method: String, _ params: [String: Any], id: Int?) async throws -> [String: Any] {
        guard let token else { throw Problem.signIn }
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        body["id"] = id
        var r = try Self.json(mcp, body)
        r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        r.setValue("Bearer \(token.access)", forHTTPHeaderField: "Authorization")
        r.setValue("2025-06-18", forHTTPHeaderField: "MCP-Protocol-Version")
        if let session, !session.isEmpty { r.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        let (data, resp) = try await http.data(for: r)
        let h = resp as? HTTPURLResponse
        switch h?.statusCode ?? 0 {
        case 200..<300: break
        case 401: throw Status.unauthorized
        case 404: throw Status.noSession
        case let c: throw Problem.server("erro \(c).")
        }
        if let s = h?.value(forHTTPHeaderField: "Mcp-Session-Id") { session = s }
        guard let id else { return [:] }
        for m in Self.messages(data) where m["id"] as? Int == id {
            if let e = m["error"] as? [String: Any] { throw Problem.server(e["message"] as? String ?? "erro na consulta.") }
            return m["result"] as? [String: Any] ?? [:]
        }
        throw Problem.server("resposta vazia.")
    }

    /// O servidor pode responder JSON direto ou como eventos (SSE).
    private static func messages(_ d: Data) -> [[String: Any]] {
        if let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return [o] }
        return String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline).filter { $0.hasPrefix("data:") }
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.dropFirst(5).utf8)) as? [String: Any] }
    }

    // MARK: http

    private func send<T: Decodable>(_ u: URL, json: [String: Any]) async throws -> T { try await decode(Self.json(u, json)) }
    private func send<T: Decodable>(_ u: URL, form: [String: String]) async throws -> T { try await decode(Self.form(u, form)) }
    private func decode<T: Decodable>(_ r: URLRequest) async throws -> T {
        let (d, resp) = try await http.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let f = try? JSONDecoder().decode(Failure.self, from: d)
            throw Problem.server("erro \(code) no login. \(f?.error_description ?? f?.error ?? "")")
        }
        return try JSONDecoder().decode(T.self, from: d)
    }
    private static func json(_ u: URL, _ o: [String: Any]) throws -> URLRequest {
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: o)
        return r
    }
    private static func form(_ u: URL, _ f: [String: String]) -> URLRequest {
        var ok = CharacterSet.alphanumerics
        ok.insert(charactersIn: "-._~")
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(f.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: ok) ?? "")" }.joined(separator: "&").utf8)
        return r
    }
    private static func random() -> String {
        var g = SystemRandomNumberGenerator()
        return base64url(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &g) }))
    }
    private static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Recebe a volta do navegador, só neste Mac (127.0.0.1) e só enquanto o login está aberto.
@MainActor
private final class Callback {
    private let listener: NWListener
    private var done: CheckedContinuation<[String: String], Error>?
    private var state = ""
    private(set) var port: UInt16 = 0

    static func start() async throws -> Callback {
        let c = try Callback()
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            var pending: CheckedContinuation<Void, Error>? = k
            c.listener.stateUpdateHandler = { s in
                MainActor.assumeIsolated {
                    switch s {
                    case .ready: c.port = c.listener.port?.rawValue ?? 0; pending?.resume(); pending = nil
                    case .failed(let e): pending?.resume(throwing: e); pending = nil
                    default: break
                    }
                }
            }
            c.listener.newConnectionHandler = { n in MainActor.assumeIsolated { c.accept(n) } }
            c.listener.start(queue: .main)
        }
        return c
    }

    private init() throws {
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: p)
    }

    func wait(state: String, seconds: Double) async throws -> [String: String] {
        self.state = state
        let limit = Task { try await Task.sleep(for: .seconds(seconds)); finish(.failure(Finance.Problem.cancelled)) }
        defer { limit.cancel() }
        return try await withCheckedThrowingContinuation { done = $0 }
    }

    func stop() { listener.cancel() }

    private func finish(_ r: Result<[String: String], Error>) { done?.resume(with: r); done = nil }

    private func accept(_ n: NWConnection) {
        n.start(queue: .main)
        n.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, _, _ in
            MainActor.assumeIsolated {
                guard let self else { return n.cancel() }
                let line = d.map { String(decoding: $0, as: UTF8.self) }?.split(separator: "\r\n").first?.split(separator: " ") ?? []
                let u = line.count > 1 ? URLComponents(string: String(line[1])) : nil
                let q = Dictionary((u?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
                let mine = u?.path == "/callback" && q["state"] == self.state && !self.state.isEmpty
                let text = !mine ? "Página não encontrada." : q["code"] != nil ? "Pronto! Pode fechar esta aba e voltar ao Aracê."
                    : "A conexão foi cancelada. Pode fechar esta aba."
                let html = "<!doctype html><meta charset=utf-8><meta name=color-scheme content='light dark'><title>Aracê</title>"
                    + "<body style='font:20px -apple-system;display:grid;place-items:center;height:90vh'>\(text)"
                let head = "HTTP/1.1 \(mine ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\n"
                    + "Content-Length: \(html.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
                n.send(content: Data((head + html).utf8), completion: .contentProcessed { _ in
                    n.cancel()
                    if mine { MainActor.assumeIsolated { self.finish(.success(q)) } }
                })
            }
        }
    }
}
