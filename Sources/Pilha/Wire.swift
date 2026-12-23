import CryptoKit
import Foundation

/// Protocolo celular → Mac. Um quadro por conexão, uma confirmação de volta.
///
/// Quadro: tamanho (u16 BE) + AES-128-GCM (nonce 12 | cifra | tag 16)
/// Aberto: versão u8 | seq i64 | cel % u8 | cel carregando u8 | relógio % u8 | relógio carregando u8
///         | nome do celular | nome do relógio   (cada nome: tamanho u8 + UTF-8)
/// Na versão 3 vem depois, até o fim, um JSON com sono e passos (ver Health); vazio = sem novidade.
/// Confirmação: seq i64 | nome do Mac. Na versão 2: seq i64 | versão do APK i32 | tamanho i32 | SHA-256 | nome do Mac
///
/// Pedido do APK: quadro com outra etiqueta, só com seq i64. A resposta é o arquivo puro; o celular confere o SHA-256
/// que veio na confirmação autenticada.
/// 255 em "relógio %" quer dizer que o relógio não respondeu.
struct Report: Equatable {
    struct Level: Equatable { var percent: Int; var charging: Bool }
    var version: UInt8
    var seq: Int64
    var phone: Level
    var watch: Level?
    var phoneName: String
    var watchName: String
    var health: Health?
}

enum Wire {
    static let maxFrame = 8192
    private static let up = Data("pilha/1 up".utf8)
    private static let apk = Data("pilha/1 apk".utf8)
    private static let down = Data("pilha/1 down".utf8)

    static func open(_ sealed: Data, key: SymmetricKey) -> Report? {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: up) else { return nil }
        var r = Reader(bytes: [UInt8](plain))
        guard let version = r.u8(), (1...3).contains(version), let seq = r.i64(),
              let pl = r.u8(), pl <= 100, let pc = r.u8(),
              let wl = r.u8(), wl <= 100 || wl == 255, let wc = r.u8(),
              let pn = r.string(), let wn = r.string() else { return nil }
        let health = version >= 3 ? r.rest().flatMap { try? JSONDecoder().decode(Health.self, from: $0) } : nil
        return Report(version: version, seq: seq,
                      phone: .init(percent: Int(pl), charging: pc == 1),
                      watch: wl == 255 ? nil : .init(percent: Int(wl), charging: wc == 1),
                      phoneName: pn, watchName: wn, health: health)
    }

    static func openApkRequest(_ sealed: Data, key: SymmetricKey) -> Int64? {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: apk) else { return nil }
        var r = Reader(bytes: [UInt8](plain))
        return r.i64()
    }

    static func ack(_ report: Report, name: String, update: Update?, key: SymmetricKey) -> Data? {
        var plain = Data(withUnsafeBytes(of: report.seq.bigEndian, Array.init))
        if report.version >= 2 {
            plain.append(Data(withUnsafeBytes(of: Int32(update?.version ?? 0).bigEndian, Array.init)))
            plain.append(Data(withUnsafeBytes(of: Int32(update?.size ?? 0).bigEndian, Array.init)))
            plain.append(update?.sha256 ?? Data(count: 32))
        }
        plain.append(Data(name.utf8))
        guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: down).combined else { return nil }
        return Data(withUnsafeBytes(of: UInt16(sealed.count).bigEndian, Array.init)) + sealed
    }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0
        mutating func u8() -> UInt8? {
            guard at < bytes.count else { return nil }
            defer { at += 1 }
            return bytes[at]
        }
        mutating func i64() -> Int64? {
            guard at + 8 <= bytes.count else { return nil }
            defer { at += 8 }
            return Int64(bitPattern: bytes[at..<at + 8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        }
        mutating func rest() -> Data? { at < bytes.count ? Data(bytes[at...]) : nil }
        mutating func string() -> String? {
            guard let n = u8(), at + Int(n) <= bytes.count else { return nil }
            defer { at += Int(n) }
            return String(decoding: bytes[at..<at + Int(n)], as: UTF8.self)
        }
    }
}

/// APK novo deixado por android/publicar.sh. O Mac só repassa; o Android exige a mesma assinatura do app instalado.
struct Update {
    var version: Int
    var size: Int
    var sha256: Data

    private static let dir = URL.applicationSupportDirectory.appending(path: "Pilha/update")
    static let apk = dir.appending(path: "celular.apk")

    static func current() -> Update? {
        struct Info: Decodable { var version: Int; var size: Int; var sha256: String }
        guard let d = try? Data(contentsOf: dir.appending(path: "info.json")),
              let i = try? JSONDecoder().decode(Info.self, from: d),
              (try? apk.resourceValues(forKeys: [.fileSizeKey]).fileSize) == i.size,
              let sha = Data(base64Encoded: i.sha256), sha.count == 32 else { return nil }
        return Update(version: i.version, size: i.size, sha256: sha)
    }
}
