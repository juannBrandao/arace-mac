import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let life: Life
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, life: Life()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, life: .load()))
    }
    /// O app avisa quando algo muda. Aqui só ficam previstos o momento em que a leitura envelhece e a virada do dia.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let life = Life.load(), now = Date.now
        let stale = [life.phone, life.watch].compactMap { $0?.at.addingTimeInterval(Reading.staleAfter + 1) }
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
        let dates = [now] + (stale + [midnight]).filter { $0 > now }.sorted()
        completion(Timeline(entries: dates.map { Entry(date: $0, life: life) }, policy: .after(now.addingTimeInterval(3600))))
    }
}

struct WidgetBody: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: Entry
    private var size: LifeCard.Size {
        switch family {
        case .systemExtraLarge: .extraLarge
        case .systemLarge: .large
        case .systemMedium: .medium
        default: .small
        }
    }
    var body: some View {
        LifeCard(life: entry.life, size: size, now: entry.date)
            .containerBackground(for: .widget) { Palette(scheme).background }
    }
}

@main
struct LifeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.pilha.life", provider: Provider()) { WidgetBody(entry: $0) }
            .configurationDisplayName("Meu dia")
            .description("Atividade, sono, baterias e finanças.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
            .contentMarginsDisabled()
    }
}
