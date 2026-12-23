import CryptoKit
import Foundation
import Network

/// Fica parado esperando o celular. Sem timers: só acorda quando chega uma conexão.
@MainActor
final class Server {
    static let port: NWEndpoint.Port = 47621
    var key: SymmetricKey
    /// Recebe a leitura já autenticada; devolve falso para recusar (repetida).
    var onReport: (Report) -> Bool = { _ in false }
    /// Aceita ou recusa o contador de um pedido de APK.
    var onApkRequest: (Int64) -> Bool = { _ in false }
    var onState: (String?) -> Void = { _ in }

    private var listener: NWListener?
    private var open = 0
    /// Sem símbolos de uso privado (como o da Apple), que o Android não sabe desenhar.
    private let macName: String = {
        let raw = Host.current().localizedName ?? ""
        let clean = String(String.UnicodeScalarView(raw.unicodeScalars.filter { $0.properties.generalCategory != .privateUse }))
            .trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "Mac" : clean
    }()

    /// Marca a conexão que está enviando um APK, que pode passar do limite de 5 s.
    @MainActor private final class Transfer { var active = false }

    init(key: SymmetricKey) { self.key = key }

    func start(on port: NWEndpoint.Port = Server.port) {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        let params = NWParameters(tls: nil, tcp: tcp)
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params, on: port) else {
            onState("Não consegui abrir a porta de rede.")
            return
        }
        l.service = .init(name: macName, type: "_pilha._tcp")
        l.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.onState(nil)
                case .waiting(let e): self?.onState("Rede indisponível: \(e.localizedDescription)")
                case .failed(let e):
                    self?.listener?.cancel()
                    if case .posix(.EADDRINUSE) = e, port != .any {
                        self?.start(on: .any) // o celular acha a porta nova pelo Bonjour
                    } else {
                        self?.onState("Rede falhou: \(e.localizedDescription)")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                            MainActor.assumeIsolated { self?.start() }
                        }
                    }
                default: break
                }
            }
        }
        l.newConnectionHandler = { [weak self] c in
            MainActor.assumeIsolated { self?.accept(c) }
        }
        listener = l
        l.start(queue: .main)
    }

    private func accept(_ c: NWConnection) {
        guard open < 8 else { return c.cancel() }
        open += 1
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed: c.cancel()
                case .cancelled:
                    self?.open -= 1
                    c.stateUpdateHandler = nil
                default: break
                }
            }
        }
        c.start(queue: .main)
        let transfer = Transfer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            MainActor.assumeIsolated { if !transfer.active { c.cancel() } }
        }

        c.receive(minimumIncompleteLength: 2, maximumLength: 2) { [weak self] head, _, _, _ in
            guard let head, head.count == 2 else { return c.cancel() }
            let n = Int(head[head.startIndex]) << 8 | Int(head[head.startIndex + 1])
            guard n > 28, n <= Wire.maxFrame else { return c.cancel() }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { body, _, _, _ in
                MainActor.assumeIsolated {
                    guard let self, let body, body.count == n else { return c.cancel() }
                    if let seq = Wire.openApkRequest(body, key: self.key) {
                        guard self.onApkRequest(seq), Update.current() != nil,
                              let apk = try? Data(contentsOf: Update.apk, options: .mappedIfSafe)
                        else { return c.cancel() }
                        transfer.active = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { c.cancel() }
                        c.send(content: apk, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
                        return
                    }
                    guard let report = Wire.open(body, key: self.key), self.onReport(report),
                          let ack = Wire.ack(report, name: self.macName, update: Update.current(), key: self.key)
                    else { return c.cancel() }
                    c.send(content: ack, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
                }
            }
        }
    }

    /// Primeiro IPv4 de rede local, colocado no QR para o primeiro contato não depender do Bonjour.
    static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for p in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let i = p?.pointee, let addr = i.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: i.ifa_name).hasPrefix("en"), i.ifa_flags & UInt32(IFF_RUNNING) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let s = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !s.hasPrefix("169.254") { return s }
        }
        return nil
    }
}
