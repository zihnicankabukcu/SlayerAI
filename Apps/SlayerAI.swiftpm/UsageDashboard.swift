import SwiftUI
import SlayerKit

struct UsageDashboard: View {
    @ObservedObject private var ai = AssistantAI.engine
    @EnvironmentObject private var library: Library
    @AppStorage("slayer.monthly.enabled") private var enabled = false
    @AppStorage("slayer.monthly.limit") private var limit = 1000
    @State private var scope = "month"
    private var rows: [AIUsageEvent] {
        scope == "month" ? ai.usageEvents.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) } : ai.usageEvents
    }
    var body: some View {
        List {
            Section("Kayıtlı kullanım") {
                Picker("Dönem", selection: $scope) {
                    Text("Bu ay").tag("month")
                    Text("Tüm kayıtlar").tag("all")
                }.pickerStyle(.segmented)
                Text(AIUsageEvent.report(rows)).font(.callout).textSelection(.enabled)
                Text("Son 10.000 tamamlanan API adımı, bu cihaz ve bu uygulama. Eksik kullanım verisi sıfır tüketim demek değildir. Önceki derlemelerin geçmişi geri getirilemez. Sağlayıcı faturası değildir.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Cihazdaki aylık istek sınırı") {
                Toggle("Sınıra ulaşınca dur", isOn:$enabled)
                if enabled {
                    Stepper("Ayda \(limit) istek", value:$limit, in:50...100000, step:50)
                    ProgressView(value:Double(min(ai.monthlyAttempts,limit)), total:Double(limit))
                    Text("Kalan · \(max(0,limit-ai.monthlyAttempts))")
                }
                Text("Bu ay \(ai.monthlyAttempts) model adımı. Yardımcı model, araç döngüleri ve yeni başarısız denemeler de sayılır. Görsel, video ve harici hizmetler hariç. Parasal harcama sınırı sağlamaz.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Sağlayıcı ve model") {
                let groups = Dictionary(grouping: rows) { $0.provider.title + " · " + $0.model }
                ForEach(groups.keys.sorted(), id: \.self) { name in
                    VStack(alignment: .leading) {
                        Text(name).font(.headline)
                        Text(AIUsageEvent.report(groups[name] ?? [])).font(.caption)
                    }
                }
            }
            Section("Sohbetler") {
                let groups = Dictionary(grouping: rows) { $0.chatID?.uuidString ?? "other" }
                ForEach(groups.keys.sorted(), id: \.self) { key in
                    VStack(alignment: .leading) {
                        Text(UUID(uuidString: key).flatMap { library.conversation($0)?.title } ?? "Diğer / silinmiş sohbet").font(.headline)
                        Text(AIUsageEvent.report(groups[key] ?? [])).font(.caption)
                    }
                }
            }
            Section("Son çağrılar") {
                ForEach(Array(rows.suffix(40).reversed())) { row in
                    VStack(alignment: .leading) {
                        Text(row.model + (row.utility ? " · yardımcı" : ""))
                        Text(row.date, style: .date).font(.caption)
                        Text(row.date, style: .time).font(.caption)
                        Text(AIUsageEvent.report([row])).font(.caption2)
                    }
                }
            }
        }.navigationTitle("API kullanım analizi")
    }
}
