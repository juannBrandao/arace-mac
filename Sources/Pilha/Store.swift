import CryptoKit
import Foundation
import Observation
import ServiceManagement
import UserNotifications
import WidgetKit

@MainActor @Observable
final class Store {
    private(set) var phone: Reading?
    private(set) var watch: Reading?
    private(set) var health: Health?
    private(set) var money: Money?
    private(set) var moneyConnected = false
    private(set) var moneyBusy = false
    private(set) var moneyProblem: String?
    var moneyHidden: Bool {
        didSet { defaults.set(moneyHidden, forKey: "moneyHidden"); money?.hidden = moneyHidden; publish() }
    }
    var life: Life { Life(phone: phone, watch: watch, health: health, money: money) }
    private(set) var problem: String?
    /// Muda quando uma leitura envelhece, só para redesenhar o ícone.
    private(set) var staleTick = 0
    private(set) var pairCode = ""
    /// Uma notificação por dia, quando o sono da noite chega.
    var morning: Bool {
        didSet {
            defaults.set(morning, forKey: "morning")
            if morning { askNotifications() }
        }
    }
    var alerts: Bool {
        didSet {
            defaults.set(alerts, forKey: "alerts")
            if alerts { askNotifications() }
        }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var server: Server?
    @ObservationIgnored private var finance: Finance?
    @ObservationIgnored private var moneyTimer: Timer?
    @ObservationIgnored private var moneyTriedAt = Date.distantPast
    @ObservationIgnored private var lastSeq: Int64
    @ObservationIgnored private var shown: Life?
    @ObservationIgnored private var shownAt = Date.distantPast
    @ObservationIgnored private var staleTimer: Timer?
    private static let lowLevel = 20

    var paired: Bool { phone != nil }

    init(preview: Life? = nil) {
        morning = defaults.object(forKey: "morning") as? Bool ?? true
        alerts = defaults.object(forKey: "alerts") as? Bool ?? true
        moneyHidden = defaults.bool(forKey: "moneyHidden")
        lastSeq = Int64(defaults.integer(forKey: "seq"))
        if let preview {
            (phone, watch, health, money) = (preview.phone, preview.watch, preview.health, preview.money)
            moneyConnected = money != nil
            pairCode = "PILHA1|AAAAAAAAAAAAAAAAAAAAAAAAAA|192.168.0.10|47621"
            return
        }
        let life = Life.load()
        phone = life.phone ?? load("phone")
        watch = life.watch ?? load("watch")
        health = life.health
        let f = Finance()
        finance = f
        moneyConnected = f.connected
        money = f.connected ? life.money : nil
        do {
            let s = Server(key: try KeyFile.load())
            s.onState = { [weak self] in self?.problem = $0 }
            s.onReport = { [weak self] in self?.receive($0) ?? false }
            s.onApkRequest = { [weak self] in self?.advance($0) ?? false }
            s.start()
            server = s
        } catch {
            problem = "Não consegui guardar a chave: \(error.localizedDescription)"
        }
        if phone != nil { publish() }
        armStaleTimer()
        refreshPairCode()
        let t = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMoney() }
        }
        t.tolerance = 5 * 60
        RunLoop.main.add(t, forMode: .common)
        moneyTimer = t
        refreshMoney()
    }

    func connectMoney() {
        guard let finance, !moneyBusy else { return }
        moneyBusy = true; moneyProblem = nil
        Task {
            do { try await finance.connect() } catch { moneyProblem = error.localizedDescription }
            moneyConnected = finance.connected
            moneyBusy = false
            moneyTriedAt = .distantPast
            refreshMoney()
        }
    }

    func disconnectMoney() {
        guard let finance else { return }
        money = nil; moneyConnected = false; moneyProblem = nil
        publish()
        Task { await finance.disconnect() }
    }

    /// A cada 30 min e ao abrir o painel; nunca mais de uma vez a cada 2 min.
    func refreshMoney() {
        guard let finance, finance.connected, !moneyBusy, Date.now.timeIntervalSince(moneyTriedAt) > 120 else { return }
        moneyBusy = true; moneyTriedAt = .now
        Task {
            defer { moneyBusy = false }
            do {
                var m = try await finance.fetch()
                guard finance.connected else { return }
                m.hidden = moneyHidden
                money = m; moneyProblem = nil
            } catch is URLError {
                return // sem internet: fica o último valor, com a idade dele
            } catch {
                guard moneyConnected else { return }
                moneyProblem = error.localizedDescription
                moneyConnected = finance.connected
                if !moneyConnected { money = nil }
            }
            publish()
        }
    }

    func refreshPairCode() {
        guard let server else { return }
        let key = server.key.withUnsafeBytes { Base32.encode(Array($0)) }
        pairCode = "PILHA1|\(key)|\(Server.localAddress() ?? "")|\(Server.port)"
    }

    /// Troca a chave: o celular antigo deixa de ser aceito.
    func forget() {
        do {
            server?.key = try KeyFile.create()
        } catch {
            problem = "Não consegui trocar a chave: \(error.localizedDescription)"
            return
        }
        phone = nil; watch = nil; health = nil; lastSeq = 0
        ["phone", "watch", "seq", "morningDay"].forEach(defaults.removeObject)
        publish()
        staleTimer?.invalidate()
        refreshPairCode()
    }

    /// Contador sempre crescente: barra mensagens repetidas.
    private func advance(_ seq: Int64) -> Bool {
        guard seq > lastSeq else { return false }
        lastSeq = seq
        defaults.set(Int(seq), forKey: "seq")
        return true
    }

    private func receive(_ r: Report) -> Bool {
        guard advance(r.seq) else { return false }
        if phone == nil, alerts { askNotifications() }
        phone = merge(phone, r.phone, name: r.phoneName)
        if let w = r.watch {
            watch = merge(watch, w, name: r.watchName)
        }
        if let new = r.health {
            if new.diag != nil || new.steps != nil || new.sleep != nil { defaults.set(new.diag, forKey: "healthDiag") }
            if new.activity != nil || new.activityDiag != nil { defaults.set(new.activityDiag, forKey: "activityDiag") }
            if new.sleep != nil || new.steps != nil || new.activity != nil {
                let h = (health ?? Health()).merged(with: new)
                health = h
                sendMorning(h)
            }
        }
        publish()
        armStaleTimer()
        return true
    }

    private func merge(_ old: Reading?, _ new: Report.Level, name: String) -> Reading {
        var r = Reading(name: name, percent: new.percent, charging: new.charging, at: .now)
        // Avisa uma vez por descarga; rearma ao carregar ou passar bem do limite.
        r.warned = (old?.warned ?? false) && !new.charging && new.percent <= Self.lowLevel + 5
        if alerts, !r.warned, !new.charging, new.percent <= Self.lowLevel {
            r.warned = true
            let c = UNMutableNotificationContent()
            c.title = "\(name) com \(new.percent)%"
            c.body = "Hora de colocar para carregar."
            c.sound = .default
            UNUserNotificationCenter.current().add(.init(identifier: name, content: c, trigger: nil))
        }
        return r
    }

    /// Grava para o widget e só pede para ele redesenhar quando algo visível mudou: o sistema limita os pedidos por dia.
    private func publish() {
        let life = life
        life.save()
        var seen = life
        seen.phone?.at = .distantPast; seen.watch?.at = .distantPast; seen.health?.at = nil; seen.money?.at = .distantPast
        let recent = Date.now.timeIntervalSince(shownAt) < 45 * 60
        if seen == shown, recent { return } // sem mudança; redesenha a cada 45 min só para não parecer velho
        shown = seen
        shownAt = .now
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func sendMorning(_ h: Health) {
        let today = Date.now.formatted(.iso8601.year().month().day())
        guard morning, defaults.string(forKey: "morningDay") != today,
              (4..<14).contains(Calendar.current.component(.hour, from: .now)), let m = h.morning() else { return }
        defaults.set(today, forKey: "morningDay")
        let c = UNMutableNotificationContent()
        c.title = m.title
        c.body = m.body
        UNUserNotificationCenter.current().add(.init(identifier: "morning", content: c, trigger: nil))
    }

    private func askNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    /// Um único disparo, no momento em que a próxima leitura fica velha.
    private func armStaleTimer() {
        staleTimer?.invalidate()
        let next = [phone, watch].compactMap { $0?.at.addingTimeInterval(Reading.staleAfter + 1) }
            .filter { $0 > .now }.min()
        guard let next else { return }
        let t = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.staleTick += 1
                self?.armStaleTimer()
            }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        staleTimer = t
    }

    private func load(_ k: String) -> Reading? {
        defaults.data(forKey: k).flatMap { try? JSONDecoder().decode(Reading.self, from: $0) }
    }
}

/// Chave em arquivo só do usuário (0600). O Keychain pediria senha a cada recompilação sem assinatura fixa.
enum KeyFile {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "Pilha/key")
    }
    static func load() throws -> SymmetricKey {
        if let d = try? Data(contentsOf: url), d.count == 16 { return SymmetricKey(data: d) }
        return try create()
    }
    static func create() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits128)
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try key.withUnsafeBytes { Data($0) }.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return key
    }
}

enum Base32 {
    static func encode(_ bytes: [UInt8]) -> String {
        let abc = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var out = "", acc = 0, bits = 0
        for b in bytes {
            acc = (acc << 8 | Int(b)) & 0xFFFF
            bits += 8
            while bits >= 5 { bits -= 5; out.append(abc[acc >> bits & 31]) }
        }
        if bits > 0 { out.append(abc[acc << (5 - bits) & 31]) }
        return out
    }
}

enum LoginItem {
    static var on: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { try? newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
    }
}
