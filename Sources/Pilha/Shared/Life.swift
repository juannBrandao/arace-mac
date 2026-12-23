import Foundation

/// Tudo que o painel e o widget mostram. O app grava em life.json; o widget só lê.
struct Life: Codable, Equatable {
    var phone: Reading?
    var watch: Reading?
    var health: Health?
    var money: Money?

    /// Caminho real da casa: dentro do sandbox do widget, as APIs comuns apontam para o contêiner dele.
    static let url: URL = {
        let home = getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(filePath: home).appending(path: "Library/Application Support/Pilha/life.json")
    }()

    static func load() -> Life {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Life.self, from: $0) } ?? Life()
    }

    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: Self.url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url.path)
    }
}

/// O mês no Minhas Finanças: o que já foi pago do total de despesas previstas.
struct Money: Codable, Equatable {
    struct Bill: Codable, Equatable {
        var name: String
        var value: Double
        /// "2026-12-28"
        var day: String
    }
    var paid: Double
    var planned: Double
    var balance: Double
    var next: Bill?
    var overdue = 0
    var overdueValue = 0.0
    var at: Date
    var hidden = false

    var fraction: Double { planned > 0 ? paid / planned : 0 }
    func isStale(_ now: Date) -> Bool { now.timeIntervalSince(at) > 12 * 3600 }

    func format(_ v: Double) -> String {
        if hidden { return "R$ ••••" }
        // Valor pequeno mostra centavos: "R$ 9" no lugar de "R$ 8,50" enganaria.
        let small = abs(v) < 100 && v != v.rounded()
        return (v < 0 ? "-" : "") + "R$ " + abs(v).formatted(.number.precision(.fractionLength(small ? 2 : 0)).locale(Locale(identifier: "pt_BR")))
    }
    /// ("Internet", "R$ 120 em 5 dias"): separados para só o nome encurtar quando faltar espaço.
    func nextText(_ now: Date) -> (name: String, due: String)? {
        guard let n = next, let d = Self.date(n.day) else { return nil }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: d).day ?? 0
        guard days >= 0 else { return nil }
        return (n.name, "\(format(n.value)) " + (days == 0 ? "hoje" : days == 1 ? "amanhã" : "em \(days) dias"))
    }
    var overdueText: String? {
        overdue > 0 ? "\(overdue) \(overdue == 1 ? "vencida" : "vencidas"), \(format(overdueValue))" : nil
    }

    static func day(_ d: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(_ s: String) -> Date? {
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }

    init(paid: Double, planned: Double, balance: Double, next: Bill? = nil, overdue: Int = 0, overdueValue: Double = 0, at: Date) {
        (self.paid, self.planned, self.balance, self.next, self.overdue, self.overdueValue, self.at)
            = (paid, planned, balance, next, overdue, overdueValue, at)
    }
    /// A partir de `get_financial_summary` e `get_upcoming_payments`.
    init?(summary: [String: Any], upcoming: [String: Any], at: Date) {
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        guard let e = summary["despesas"] as? [String: Any], let paid = n(e["efetivado"]), let planned = n(e["previsto"]),
              let balance = n(summary["saldoAtual"]) else { return nil }
        let bills = (upcoming["expenses"] as? [[String: Any]] ?? []).compactMap { b -> Bill? in
            guard let name = b["description"] as? String, let v = n(b["value"]), let d = b["date"] as? String else { return nil }
            return Bill(name: name.split(whereSeparator: \.isWhitespace).joined(separator: " "), value: v, day: String(d.prefix(10)))
        }
        self.init(paid: paid, planned: planned, balance: balance, next: bills.min { $0.day < $1.day },
                  overdue: Int(n(e["countVencidas"]) ?? 0), overdueValue: n(e["vencido"]) ?? 0, at: at)
    }
}

struct Reading: Codable, Equatable {
    var name: String
    var percent: Int
    var charging: Bool
    var at: Date
    var warned = false

    static let staleAfter: TimeInterval = 60 * 60
    func isStale(_ now: Date = .now) -> Bool { now.timeIntervalSince(at) > Self.staleAfter }
}

/// Sono e passos vindos do Health Connect. Os nomes são os do JSON que o celular manda.
struct Health: Codable, Equatable {
    struct Sleep: Codable, Equatable {
        var start: Double
        var end: Double
        /// Minutos dormindo, já sem os acordados.
        var min: Int
        var deep: Int?
        var rem: Int?
        var light: Int?
        var awake: Int?
        var hr: Int?
        var endDate: Date { Date(timeIntervalSince1970: end) }
    }
    /// Atividade de um dia: cada item é [valor, meta].
    struct Activity: Codable, Equatable {
        var steps: [Int]?
        var minutes: [Int]?
        var kcal: [Int]?
        var isEmpty: Bool { [steps, minutes, kcal].allSatisfy { ($0?.first ?? 0) == 0 } }
    }
    var sleep: Sleep?
    /// Só na mensagem do celular: a atividade de hoje. O Mac guarda em `days`.
    var activity: Activity?
    /// Formato do widget (sem números), quando o celular não conseguiu ler.
    var activityDiag: String?
    /// Últimos dias por data ("2026-12-23"). O widget só mostra hoje, então o Mac vai montando a semana.
    var days: [String: Activity]?
    /// Média das noites anteriores; só vem com 3 ou mais.
    var sleepAvg: Int?
    /// Passos por dia, do mais antigo até o dia da leitura.
    var steps: [Int]?
    /// Contagens e erros do celular, quando algo não veio.
    var diag: String?
    var at: Date?

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// Atividade de um dia. Sem leitura do widget, usa os passos do Health Connect com a meta mais recente.
    func activity(on d: Date) -> Activity? {
        let known = day(d)
        guard let n = connectSteps(on: d), n > known?.steps?.first ?? 0,
              let goal = known?.steps?.last ?? days?.max(by: { $0.key < $1.key })?.value.steps?.last else { return known }
        var a = known ?? Activity()
        a.steps = [n, goal]
        // Andou, mas o resto está zerado: ainda não veio, melhor mostrar vazio que mentir.
        if known?.isEmpty == true { a.minutes = nil; a.kcal = nil }
        return a
    }
    /// Passos de um dia segundo o Health Connect.
    private func connectSteps(on d: Date) -> Int? {
        guard let at, let s = steps else { return nil }
        let cal = Calendar.current
        let ago = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: at)).day ?? -1
        let i = s.count - 1 - ago
        return ago >= 0 && s.indices.contains(i) && s[i] > 0 ? s[i] : nil
    }
    func day(_ d: Date = .now) -> Activity? { days?[Self.key(d)] }

    /// Junta o que chegou agora ao que já havia: o celular manda só as partes que leu.
    func merged(with new: Health, now: Date = .now) -> Health {
        var h = self
        if new.sleep != nil { h.sleep = new.sleep; h.sleepAvg = new.sleepAvg }
        if new.steps != nil { h.steps = new.steps; h.at = now }
        if let a = new.activity {
            let oldest = Self.key(now.addingTimeInterval(-14 * 86400))
            h.days = (h.days ?? [:]).filter { $0.key >= oldest }
            // Zerado depois de já ter valor hoje é widget sem dados, não um dia que recomeçou.
            if let old = h.day(now), !old.isEmpty, a.isEmpty {} else { h.days?[Self.key(now)] = a }
        }
        return h
    }

    func stepsToday(_ now: Date = .now) -> Int? {
        activity(on: now)?.steps?.first ?? at.flatMap { Calendar.current.isDate($0, inSameDayAs: now) ? steps?.last : nil }
    }
    /// Nulo quando não há registro: zero quase sempre quer dizer "sem dado", não "não andou".
    func stepsYesterday(_ now: Date = .now) -> Int? {
        if let y = Calendar.current.date(byAdding: .day, value: -1, to: now), let n = day(y)?.steps?.first { return n }
        guard let at, Calendar.current.isDate(at, inSameDayAs: now), let s = steps, s.count > 1, s[s.count - 2] > 0 else { return nil }
        return s[s.count - 2]
    }
    /// Sono que terminou hoje.
    func tonight(_ now: Date = .now) -> Sleep? {
        sleep.flatMap { Calendar.current.isDate($0.endDate, inSameDayAs: now) ? $0 : nil }
    }
    /// "25 min a mais que a média"
    var versusAverage: String? {
        guard let s = sleep, let avg = sleepAvg else { return nil }
        let d = s.min - avg
        if abs(d) < 10 { return "na sua média" }
        return "\(Health.duration(abs(d))) a \(d > 0 ? "mais" : "menos") que a média"
    }

    static func duration(_ m: Int) -> String {
        m < 60 ? "\(m) min" : "\(m / 60)h" + (m % 60 == 0 ? "" : String(format: "%02d", m % 60))
    }
    static func count(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "pt_BR"))) }

    /// Texto do resumo da manhã, ou nulo se ainda não há sono de hoje.
    func morning(_ now: Date = .now) -> (title: String, body: String)? {
        guard let s = tonight(now) else { return nil }
        var body: [String] = []
        if let v = versusAverage { body.append(v.prefix(1).uppercased() + v.dropFirst() + ".") }
        if let hr = s.hr { body.append("Batimentos no sono: \(hr) bpm.") }
        if let y = stepsYesterday(now) { body.append("Ontem você deu \(Health.count(y)) passos.") }
        return ("Você dormiu \(Health.duration(s.min))", body.joined(separator: " "))
    }
}
