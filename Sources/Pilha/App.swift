import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.write(to: URL(filePath: CommandLine.arguments[i + 1]))
        } else if let i = CommandLine.arguments.firstIndex(of: "--test-finance"), i + 1 < CommandLine.arguments.count {
            FinanceCheck.run(CommandLine.arguments[i + 1])
        } else {
            PilhaApp.main()
        }
    }
}

struct PilhaApp: App {
    @State private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            Panel(store: store)
        } label: {
            let _ = store.staleTick
            Image(nsImage: BarIcon(phone: store.phone, watch: store.watch).image)
        }
        .menuBarExtraStyle(.window)
    }
}

/// `Pilha --test-finance http://localhost:porta` faz login e consulta num servidor falso, com o acesso guardado em pasta temporária.
@MainActor
enum FinanceCheck {
    static func run(_ base: String) {
        let file = URL.temporaryDirectory.appending(path: "pilha-teste-\(UUID().uuidString)")
        func make() -> Finance {
            Finance(mcp: URL(string: base + "/")!, meta: URL(string: base + "/meta")!, file: file) { u in
                Task { _ = try? await URLSession.shared.data(from: u) } // faz o papel do navegador
            }
        }
        Task {
            do {
                let f = make()
                try await f.connect()
                print("modo", try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as! Int == 0o600)
                for _ in 0..<3 { let m = try await f.fetch(); print(m.format(m.paid), m.format(m.planned), m.format(m.balance), m.nextText(.now).map { $0.name + " " + $0.due } ?? "-", m.overdueText ?? "-") }
                print("reaberto", try await make().fetch().paid)
                await f.disconnect()
                print("saiu", !f.connected, !FileManager.default.fileExists(atPath: file.path))
                exit(0)
            } catch { print("ERRO", error.localizedDescription); try? FileManager.default.removeItem(at: file); exit(1) }
        }
        RunLoop.main.run()
    }
}

/// `Pilha --snapshot pasta` desenha as telas em PNG, para conferir o visual sem abrir o app.
@MainActor
enum Snapshot {
    static func write(to dir: URL) {
        _ = NSApplication.shared
        let now = Date.now
        func reading(_ n: String, _ p: Int, _ ch: Bool, _ ago: Double) -> Reading {
            Reading(name: n, percent: p, charging: ch, at: now.addingTimeInterval(-ago))
        }
        // Sono que terminou "hoje" a qualquer hora em que isto rode.
        let end = Calendar.current.startOfDay(for: now).timeIntervalSince1970 + 60
        let health = Health(sleep: .init(start: end - 27000, end: end, min: 432, deep: 74, rem: 98, light: 260, awake: 18, hr: 54),
                            sleepAvg: 407, steps: [6120, 9840, 4300, 11200, 7650, 8214, 3240], at: now)
        var full = health
        full.days = [:]
        for (ago, v) in [(3, [5200, 58, 310]), (2, [6900, 95, 420]), (1, [7400, 102, 455]), (0, [3240, 42, 215])] {
            let d = Calendar.current.date(byAdding: .day, value: -ago, to: now)!
            full.days?[Health.key(d)] = .init(steps: [v[0], 6000], minutes: [v[1], 90], kcal: [v[2], 500])
        }
        let normal = Life(phone: reading("Celular", 92, true, 200), watch: reading("Relógio", 49, false, 200), health: full)
        // Primeiro dia: só passos, sem meta nem sono; celular baixo e relógio com leitura antiga.
        let early = Life(phone: reading("Celular", 18, false, 0), watch: reading("Relógio", 100, false, 4900),
                         health: Health(steps: [0, 0, 0, 0, 0, 0, 3240], at: now))
        var rich = normal
        rich.money = Money(paid: 2340, planned: 4000, balance: 85.5, next: .init(name: "Internet", value: 120, day: Money.day(now.addingTimeInterval(5 * 86400))),
                           overdue: 2, overdueValue: 180, at: now)
        var hidden = rich
        hidden.money?.hidden = true
        var tight = rich
        tight.money = Money(paid: 12340, planned: 14000, balance: -15120, next: .init(name: "Manutenção do condomínio", value: 1312, day: Money.day(now.addingTimeInterval(12 * 86400))), at: now)
        let a = Health.Activity(steps: [3240, 6000], minutes: [42, 90], kcal: [215, 500])
        let joined = health.merged(with: Health(activity: a))
        precondition(joined.sleep == health.sleep && joined.stepsToday() == 3240 && joined.day()?.kcal == [215, 500])
        precondition(joined.merged(with: Health(steps: [1, 2])).day() == a)
        let zero = Health.Activity(steps: [0, 6000], minutes: [0, 90], kcal: [0, 500])
        precondition(joined.merged(with: Health(activity: zero)).day() == a)
        let first = Health(steps: [0, 3240], at: now).merged(with: Health(activity: zero))
        precondition(first.stepsToday() == 3240 && first.activity(on: now) == .init(steps: [3240, 6000]))
        print(health.morning() ?? ("sem resumo", ""))
        for (scheme, bg) in [(ColorScheme.light, Color(white: 0.96)), (.dark, Color(white: 0.15))] {
            let suffix = scheme == .dark ? "escuro" : "claro"
            for (n, life) in [("normal", normal), ("financas", rich), ("carregando", early), ("parear", Life())] {
                draw(VStack(spacing: 0) {
                    Image(nsImage: BarIcon(phone: life.phone, watch: life.watch).image).renderingMode(.template)
                        .frame(maxWidth: .infinity).padding(4).background(.gray.opacity(0.25))
                    Panel(store: Store(preview: life))
                }.frame(width: 344).background(bg), scheme, dir.appending(path: "\(n)-\(suffix).png"))
            }
            for (n, life) in [("normal", normal), ("inicio", early), ("financas", rich), ("oculto", hidden), ("apertado", tight)] {
                draw(VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 16) { card(life, .small, 164, 164, scheme); card(life, .medium, 344, 164, scheme) }
                        card(life, .large, 344, 344, scheme)
                    }
                    card(life, .extraLarge, 704, 344, scheme)
                }.padding(16).background(Color(red: 0.05, green: 0.25, blue: 0.27)), scheme, dir.appending(path: "widget-\(n)-\(suffix).png"))
            }
        }
    }

    private static func card(_ l: Life, _ s: LifeCard.Size, _ w: CGFloat, _ h: CGFloat, _ scheme: ColorScheme) -> some View {
        LifeCard(life: l, size: s, now: .now).frame(width: w, height: h)
            .background(Palette(scheme).background, in: .rect(cornerRadius: 22))
    }

    private static func draw(_ v: some View, _ scheme: ColorScheme, _ to: URL) {
        let host = NSHostingView(rootView: v.environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame.size = host.fittingSize
        let win = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.appearance = host.appearance
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.2)
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: to)
    }
}
