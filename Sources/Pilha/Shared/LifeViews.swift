import SwiftUI

/// Layout "Coração do dia". A coluna do coração é fixa; o resto são blocos que se encaixam (sono, bateria, finanças).
/// Usado no widget, no painel da barra de menus e nas imagens de teste.
struct LifeCard: View {
    enum Size { case small, medium, large, extraLarge }
    let life: Life
    let size: Size
    let now: Date
    @Environment(\.colorScheme) private var scheme
    private var p: Palette { Palette(scheme) }
    private var today: Health.Activity? { life.health?.activity(on: now) }

    var body: some View {
        Group {
            if life.phone == nil && life.watch == nil {
                Text("Abra o Aracê e conecte o celular.").soft(p).multilineTextAlignment(.center)
            } else {
                switch size {
                case .small: small
                case .medium: medium
                case .large: large
                case .extraLarge: extraLarge
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(p.text)
        .fontDesign(.rounded)
        .monospacedDigit()
    }

    // MARK: tamanhos

    private var small: some View {
        VStack(spacing: 0) {
            Heart(day: today, width: 108)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(steps).number(18)
                Text("passos").soft(p)
            }
            .fixedSize()
        }
    }

    private var medium: some View {
        HStack(spacing: 20) {
            Heart(day: today, width: 136)
            VStack(alignment: .leading, spacing: 0) {
                Text(steps).number(28)
                Text(goal(today?.steps, "passos")).soft(p)
                Spacer(minLength: 4)
                if let m = life.money {
                    HStack(alignment: .firstTextBaseline) {
                        Text(m.format(m.paid)).number(13)
                        Spacer(minLength: 4)
                        Text(m.hidden ? "pagos no mês" : "de \(m.format(m.planned))").soft(p)
                    }
                    Bar(value: m.hidden ? 0 : m.fraction, color: p.money, track: p.track).padding(.top, 4)
                } else {
                    HStack(spacing: 14) {
                        chip("clock", p.minutes, value(today?.minutes) + " min")
                        chip("flame.fill", p.kcal, value(today?.kcal) + " kcal")
                    }
                }
                Spacer(minLength: 4)
                Rectangle().fill(p.line).frame(height: 1)
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    chip("moon.fill", p.sleep, sleepText ?? "–")
                    if let r = life.phone { Spacer(minLength: 4); battery(r, "smartphone") }
                    if let r = life.watch { Spacer(minLength: 4); battery(r, "watch.analog") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        }
    }

    private var large: some View {
        let compact = life.money != nil
        return VStack(spacing: 0) {
            HStack(spacing: compact ? 24 : 22) {
                Heart(day: today, width: compact ? 112 : 140)
                VStack(alignment: .leading, spacing: 0) {
                    metric("shoe.fill", p.steps, steps, goal(today?.steps, "passos"), inline: compact)
                    Spacer(minLength: 2)
                    metric("clock", p.minutes, value(today?.minutes), goal(today?.minutes, "minutos"), inline: compact)
                    Spacer(minLength: 2)
                    metric("flame.fill", p.kcal, value(today?.kcal), goal(today?.kcal, "kcal"), inline: compact)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, compact ? 6 : 0)
            }
            .frame(height: compact ? 104 : 130)
            Spacer(minLength: 6)
            week(compact ? 28 : 32)
            Spacer(minLength: 6)
            Rectangle().fill(p.line).frame(height: 1)
            Spacer(minLength: 6)
            HStack(alignment: .top, spacing: 16) {
                sleepBlock(compact: compact, stages: false).frame(maxWidth: .infinity)
                batteryBlock(title: !compact).frame(maxWidth: .infinity)
            }
            .frame(height: compact ? 66 : 90)
            if let m = life.money {
                Spacer(minLength: 6)
                Rectangle().fill(p.line).frame(height: 1)
                Spacer(minLength: 6)
                moneyWide(m)
            }
        }
    }

    private var extraLarge: some View {
        HStack(spacing: 24) {
            VStack(spacing: 0) {
                Heart(day: today, width: 206)
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    metric("shoe.fill", p.steps, steps, goal(today?.steps, ""), inline: false)
                    Spacer(minLength: 4)
                    metric("clock", p.minutes, value(today?.minutes), goal(today?.minutes, "min"), inline: false)
                    Spacer(minLength: 4)
                    metric("flame.fill", p.kcal, value(today?.kcal), goal(today?.kcal, "kcal"), inline: false)
                }
                Spacer(minLength: 8)
                week(34)
            }
            .frame(maxWidth: .infinity)
            Rectangle().fill(p.line).frame(width: 1)
            VStack(spacing: 14) {
                if let m = life.money {
                    HStack(alignment: .top, spacing: 16) {
                        sleepBlock(compact: false, stages: true).frame(maxWidth: .infinity)
                        batteryBlock(title: true).frame(maxWidth: .infinity)
                    }
                    Rectangle().fill(p.line).frame(height: 1)
                    moneyTall(m)
                } else {
                    sleepBlock(compact: false, stages: true)
                    Rectangle().fill(p.line).frame(height: 1)
                    batteryBlock(title: true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: blocos

    private func week(_ w: CGFloat) -> some View {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: now) - 1
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                if i > 0 { Spacer(minLength: 0) }
                VStack(spacing: 5) {
                    Text(["D", "S", "T", "Q", "Q", "S", "S"][i])
                        .font(.system(size: 11, weight: i == weekday ? .bold : .medium))
                        .foregroundStyle(i == weekday ? p.text : p.soft)
                    let d = cal.date(byAdding: .day, value: i - weekday, to: now) ?? now
                    Heart(day: i <= weekday ? life.health?.activity(on: d) : nil, width: w, small: true)
                }
            }
        }
    }

    private func sleepBlock(compact: Bool, stages: Bool) -> some View {
        let s = life.health?.tonight(now)
        let avg = life.health?.sleepAvg.map { "média \(Health.duration($0))" }
        let parts: [(String, Int, Double)] = s.map {
            [("Profundo", $0.deep ?? 0, 1), ("REM", $0.rem ?? 0, 0.62), ("Leve", $0.light ?? 0, 0.34)].filter { $0.1 > 0 }
        } ?? []
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                title("moon.fill", p.sleep, "Sono")
                Spacer(minLength: 4)
                if stages, life.money == nil, let hr = s?.hr { Text("\(hr) bpm dormindo").soft(p) }
            }
            Spacer(minLength: 2)
            HStack(alignment: .firstTextBaseline) {
                if let s { Text(Health.duration(s.min)).number(24) } else {
                    Text("Ainda não chegou").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.soft)
                }
                if compact || stages, s != nil, let avg {
                    if compact { Spacer(minLength: 4) }
                    Text(avg).soft(p)
                }
            }
            Spacer(minLength: 2)
            GeometryReader { g in
                let total = CGFloat(max(1, parts.map(\.1).reduce(0, +)))
                HStack(spacing: 2) {
                    if parts.isEmpty { Capsule().fill(p.sleep.opacity(s == nil ? p.track : 1)) }
                    ForEach(parts, id: \.0) { q in
                        Capsule().fill(p.sleep.opacity(q.2))
                            .frame(width: max(3, (g.size.width - 2 * CGFloat(parts.count - 1)) * CGFloat(q.1) / total))
                    }
                }
            }
            .frame(height: 6)
            if stages, !parts.isEmpty {
                Spacer(minLength: 4)
                VStack(spacing: 3) {
                    ForEach(parts, id: \.0) { q in
                        HStack(spacing: 6) {
                            Circle().fill(p.sleep.opacity(q.2)).frame(width: 7, height: 7)
                            Text(q.0).soft(p)
                            Spacer(minLength: 4)
                            Text(Health.duration(q.1)).font(.system(size: 11, weight: .semibold))
                        }
                    }
                }
            } else if !compact {
                Spacer(minLength: 2)
                Text(s == nil ? "Aparece depois de dormir" : avg ?? "sem média ainda").soft(p)
            }
        }
    }

    private func batteryBlock(title show: Bool) -> some View {
        let all = [life.phone, life.watch].compactMap { $0 }
        // Se só um está atrasado, a idade vai na linha dele.
        let stale = all.allSatisfy { $0.isStale(now) } ? all.map(\.at).max() : nil
        return VStack(alignment: .leading, spacing: 0) {
            if show {
                if let stale { title("clock", p.warn, "Lida há \(Self.age(stale, now))") }
                else { title("battery.75percent", p.steps, "Bateria") }
                Spacer(minLength: 2)
            }
            if let r = life.phone { batteryRow(r, "smartphone", "Celular", showAge: !show || stale == nil) }
            Spacer(minLength: 2)
            if let r = life.watch { batteryRow(r, "watch.analog", "Relógio", showAge: !show || stale == nil) }
        }
    }

    private func batteryRow(_ r: Reading, _ symbol: String, _ name: String, showAge: Bool) -> some View {
        let old = r.isStale(now), low = r.percent <= 20 && !r.charging && !old
        return VStack(spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(p.soft).frame(width: 14)
                Text(old && showAge ? "há \(Self.age(r.at, now))" : name).soft(p)
                Spacer(minLength: 2)
                if low { Image(systemName: "exclamationmark.triangle").font(.system(size: 10, weight: .semibold)).foregroundStyle(p.bad) }
                if r.charging, !old { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(p.steps) }
                Text("\(r.percent)%").number(15).foregroundStyle(old ? p.soft : p.text)
            }
            Bar(value: Double(r.percent) / 100, color: old ? p.soft.opacity(0.6) : tint(r), track: p.track)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(r.percent)%\(r.charging ? ", carregando" : "")")
    }

    private func moneyWide(_ m: Money) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "banknote").font(.system(size: 12)).foregroundStyle(p.money)
                Text(m.format(m.paid)).number(18)
                Spacer(minLength: 4)
                Text(m.hidden ? "pagos no mês" : "pagos de \(m.format(m.planned)) no mês").soft(p)
            }
            Bar(value: m.hidden ? 0 : m.fraction, color: p.money, track: p.track)
            HStack(spacing: 8) {
                if m.isStale(now) { Text("Lido há \(Self.age(m.at, now))").soft(p) }
                else if m.overdue > 0 { overdue(m) }
                else if let n = m.nextText(now) { bill(n) }
                Spacer(minLength: 0)
                Text("Saldo \(m.format(m.balance))").soft(p).fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func moneyTall(_ m: Money) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                title("banknote", p.money, "Contas do mês")
                Spacer(minLength: 4)
                if m.isStale(now) { Text("Lido há \(Self.age(m.at, now))").soft(p) }
            }
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(m.format(m.paid)).number(24)
                Text(m.hidden ? "pagos" : "pagos de \(m.format(m.planned))").soft(p)
            }
            Spacer(minLength: 4)
            Bar(value: m.hidden ? 0 : m.fraction, color: p.money, track: p.track)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Text("Saldo \(m.format(m.balance))").soft(p).fixedSize()
                Spacer(minLength: 0)
                if m.overdue > 0 { overdue(m) }
            }
            if let n = m.nextText(now) { bill(n).padding(.top, 3) }
        }
    }

    private func bill(_ n: (name: String, due: String)) -> some View {
        HStack(spacing: 4) { Text(n.name).soft(p); Text(n.due).soft(p).fixedSize() }
    }

    private func overdue(_ m: Money) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 10, weight: .semibold))
            Text(m.overdueText ?? "").font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(p.warn)
    }

    // MARK: peças

    private var steps: String { life.health?.stepsToday(now).map(Health.count) ?? "–" }
    private var sleepText: String? { life.health?.tonight(now).map { Health.duration($0.min) } }
    private func value(_ v: [Int]?) -> String { v?.first.map(Health.count) ?? "–" }
    private func goal(_ v: [Int]?, _ unit: String) -> String {
        v?.last.map { "de \(Health.count($0)) \(unit)" }?.trimmingCharacters(in: .whitespaces) ?? (unit.isEmpty ? "passos" : unit)
    }
    private func tint(_ r: Reading) -> Color {
        r.charging || r.percent > 35 ? p.steps : r.percent > 20 ? p.warn : p.bad
    }
    private func title(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(color).frame(width: 14)
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.soft).lineLimit(1)
        }
    }
    private func chip(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .fixedSize()
    }
    private func battery(_ r: Reading, _ symbol: String) -> some View {
        let old = r.isStale(now), normal = r.percent > 35 || r.charging
        return chip(r.charging && !old ? "bolt.fill" : symbol, old || normal && !r.charging ? p.soft : tint(r), "\(r.percent)%")
            .opacity(old ? 0.55 : 1)
    }
    private func metric(_ symbol: String, _ color: Color, _ value: String, _ note: String, inline: Bool) -> some View {
        HStack(alignment: inline ? .firstTextBaseline : .center, spacing: 9) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(color).frame(width: 18)
            if inline {
                HStack(alignment: .firstTextBaseline, spacing: 5) { Text(value).number(18); Text(note).soft(p) }
            } else {
                VStack(alignment: .leading, spacing: -1) { Text(value).number(20); Text(note).soft(p) }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    static func age(_ d: Date, _ now: Date) -> String {
        let m = max(0, Int(now.timeIntervalSince(d) / 60))
        return m < 1440 ? Health.duration(m) : "\(m / 1440) d"
    }
}

struct Bar: View {
    let value: Double
    let color: Color
    let track: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(track))
                if value > 0 { Capsule().fill(color).frame(width: max(6, g.size.width * min(1, value))) }
            }
        }
        .frame(height: 6)
    }
}

private extension Text {
    func number(_ size: CGFloat) -> some View { font(.system(size: size, weight: .semibold)).lineLimit(1) }
    func soft(_ p: Palette) -> some View { font(.system(size: 11, weight: .medium)).foregroundStyle(p.soft).lineLimit(1) }
}
