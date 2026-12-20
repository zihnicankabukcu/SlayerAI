import SwiftUI
import HealthKit
import UIKit

/// HealthKit values remain in memory on this device. No chat, iCloud, analytics,
/// GitHub or model-provider payload includes these records.
@MainActor final class HealthDashboard: ObservableObject {
    static let shared = HealthDashboard()
    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []
    private var refreshGeneration = 0
    private var refreshing = false
    private let deliveryKey = "slayer.health.background.enabled"
    @Published private(set) var backgroundEnabled = UserDefaults.standard.bool(forKey: "slayer.health.background.enabled")
    @Published private(set) var rows: [String] = []
    @Published private(set) var status = "Henüz ölçüm okunmadı."

    private struct Metric {
        let id: HKQuantityTypeIdentifier
        let name: String
        let unit: HKUnit
        let sum: Bool
    }
    private let metrics: [Metric] = [
        .init(id: .stepCount, name: "Bugünkü adım", unit: .count(), sum: true),
        .init(id: .activeEnergyBurned, name: "Bugünkü aktif enerji (kcal)", unit: .kilocalorie(), sum: true),
        .init(id: .heartRate, name: "Son nabız (atım/dk)", unit: HKUnit.count().unitDivided(by: .minute()), sum: false),
        .init(id: .restingHeartRate, name: "Son dinlenik nabız (atım/dk)", unit: HKUnit.count().unitDivided(by: .minute()), sum: false),
        .init(id: .heartRateVariabilitySDNN, name: "Son HRV (ms)", unit: .secondUnit(with: .milli), sum: false),
        .init(id: .bodyMass, name: "Son kilo (kg)", unit: .gramUnit(with: .kilo), sum: false),
        .init(id: .dietaryWater, name: "Bugünkü su (mL)", unit: .literUnit(with: .milli), sum: true)
    ]
    private var writeTypes: Set<HKSampleType> {
        Set([HKQuantityTypeIdentifier.bodyMass, .dietaryWater].compactMap { HKObjectType.quantityType(forIdentifier: $0) })
    }
    private var readTypes: Set<HKObjectType> {
        var result = Set<HKObjectType>(metrics.compactMap { HKObjectType.quantityType(forIdentifier: $0.id) })
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { result.insert(sleep) }
        return result
    }
    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    func authorize() async {
        guard available else { status = "Bu cihazda HealthKit yok."; return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") != nil,
              Bundle.main.object(forInfoDictionaryKey: "NSHealthUpdateUsageDescription") != nil else {
            status = "Sağlık izin açıklamaları imzalı uygulamada yok."; return
        }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            await refresh()
        } catch { status = "Sağlık yetkilendirmesi: \(error.localizedDescription)" }
    }

    func restoreObservers() {
        guard available, backgroundEnabled, observers.isEmpty else { return }
        for type in readTypes.compactMap({ $0 as? HKSampleType }) {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                Task { @MainActor in
                    defer { completion() }
                    guard let self, error == nil, self.backgroundEnabled else { return }
                    // Do not attempt an encrypted read on a locked device.
                    guard UIApplication.shared.isProtectedDataAvailable else { return }
                    await self.refresh()
                }
            }
            observers.append(query)
            store.execute(query)
        }
    }

    func setBackground(_ enabled: Bool) async {
        guard available else { status = "HealthKit kullanılamıyor."; return }
        if !enabled {
            backgroundEnabled = false
            UserDefaults.standard.set(false, forKey: deliveryKey)
            observers.forEach { store.stop($0) }
            observers.removeAll()
            do { try await store.disableAllBackgroundDelivery(); status = "Arka plan sağlık izlemesi kapalı." }
            catch { status = error.localizedDescription }
            return
        }
        backgroundEnabled = true
        UserDefaults.standard.set(true, forKey: deliveryKey)
        restoreObservers()
        var enabledCount = 0
        for type in readTypes.compactMap({ $0 as? HKSampleType }) {
            do { try await store.enableBackgroundDelivery(for: type, frequency: .hourly); enabledCount += 1 }
            catch { /* Individual permissions and device limits can vary. */ }
        }
        if enabledCount == 0 {
            await setBackground(false)
            status = "Arka plan teslimi açılamadı. İzin ve imzalama yetkilerini kontrol et."
        } else {
            status = "\(enabledCount) veri türü için arka plan bildirimleri istendi. Zamanlamayı iOS belirler."
        }
    }

    func refresh() async {
        guard available, UIApplication.shared.isProtectedDataAvailable else { status = "Cihaz kilitli veya Sağlık erişimi yok."; return }
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        refreshGeneration += 1
        let generation = refreshGeneration
        let now = Date(), today = Calendar.current.startOfDay(for: now)
        let lastWeek = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? today
        var result: [String] = []
        for m in metrics {
            guard let type = HKObjectType.quantityType(forIdentifier: m.id) else { continue }
            let value: String = await withCheckedContinuation { cont in
                if m.sum {
                    let predicate = HKQuery.predicateForSamples(withStart: today, end: now, options: .strictStartDate)
                    let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, error in
                        if let error { cont.resume(returning: "Okunamadı: " + error.localizedDescription) }
                        else if let q = stats?.sumQuantity() { cont.resume(returning: String(format: "%.1f", q.doubleValue(for: m.unit))) }
                        else { cont.resume(returning: "Veri yok veya izin verilmedi") }
                    }
                    store.execute(query)
                } else {
                    let predicate = HKQuery.predicateForSamples(withStart: lastWeek, end: now)
                    let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                        if let error { cont.resume(returning: "Okunamadı: " + error.localizedDescription) }
                        else if let s = samples?.first as? HKQuantitySample {
                            cont.resume(returning: String(format: "%.2f", s.quantity.doubleValue(for: m.unit)) + " · " + s.endDate.formatted(date: .abbreviated, time: .shortened))
                        } else { cont.resume(returning: "Veri yok veya izin verilmedi") }
                    }
                    store.execute(query)
                }
            }
            result.append(m.name + ": " + value)
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            let text: String = await withCheckedContinuation { cont in
                let query = HKSampleQuery(sampleType: sleep, predicate: HKQuery.predicateForSamples(withStart: lastWeek, end: now), limit: 10, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                    if let error { cont.resume(returning: "Okunamadı: " + error.localizedDescription); return }
                    let lines = (samples as? [HKCategorySample] ?? []).map { s in
                        let names = [0: "Yatakta", 1: "Uyku (evre belirtilmemiş)", 2: "Uyanık", 3: "Çekirdek", 4: "Derin", 5: "REM"]
                        return (names[s.value] ?? "Bilinmeyen evre") + " · " + s.startDate.formatted(date: .abbreviated, time: .shortened) + " — " + s.endDate.formatted(date: .abbreviated, time: .shortened)
                    }
                    cont.resume(returning: lines.isEmpty ? "Veri yok veya izin verilmedi" : lines.joined(separator: "\n"))
                }
                store.execute(query)
            }
            result.append("Son uyku örnekleri (örtüşebilir; toplam değildir):\n" + text)
        }
        guard generation == refreshGeneration else { return }
        rows = result
        status = "Son yerel okuma: " + Date().formatted(date: .abbreviated, time: .shortened)
    }

    func save(kind: String, value: Double, date: Date) async {
        guard available, value.isFinite, value > 0, date <= Date() else { status = "Geçersiz kayıt."; return }
        let identifier: HKQuantityTypeIdentifier = kind == "kg" ? .bodyMass : .dietaryWater
        guard (kind == "kg" && value <= 500) || (kind == "mL" && value <= 5000),
              let type = HKObjectType.quantityType(forIdentifier: identifier),
              store.authorizationStatus(for: type) == .sharingAuthorized else {
            status = "Yazma izni veya değer geçersiz."; return
        }
        let unit: HKUnit = kind == "kg" ? .gramUnit(with: .kilo) : .literUnit(with: .milli)
        let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: date, end: date,
                                      metadata: [HKMetadataKeyWasUserEntered: true])
        let lease = UIApplication.shared.beginBackgroundTask(withName: "Health record", expirationHandler: nil)
        defer { if lease != .invalid { UIApplication.shared.endBackgroundTask(lease) } }
        do { try await store.save(sample); await refresh(); status = "Onayladığın kayıt Apple Sağlık'a yazıldı." }
        catch { status = "Yazılamadı: " + error.localizedDescription }
    }
}

struct HealthDashboardView: View {
    @ObservedObject private var health = HealthDashboard.shared
    @State private var input = ""
    @State private var kind = "kg"
    @State private var date = Date()
    @State private var confirm = false
    @State private var pending: Double?
    @State private var busy = false

    var body: some View {
        Form {
            Section("Erişim") {
                Button("Apple Sağlık izinlerini seç") { Task { await health.authorize() } }
                    .disabled(!health.available)
                Button("Ölçümleri yenile") { Task { await health.refresh() } }
                    .disabled(!health.available)
                Toggle("Arka planda yeni verileri izle", isOn: Binding(get: { health.backgroundEnabled }, set: { value in Task { await health.setBackground(value) } }))
                    .disabled(!health.available)
                Text(health.status).font(.footnote)
            }
            Section("Cihazda analiz") {
                ForEach(Array(health.rows.enumerated()), id: \.offset) { entry in
                    Text(entry.element).font(.callout)
                }
                if health.rows.isEmpty { Text("Henüz veri okunmadı.").foregroundStyle(.secondary) }
            }
            Section("Doğrulanmış kayıt ekle") {
                Picker("Ölçüm", selection: $kind) { Text("Kilo (kg)").tag("kg"); Text("Su (mL)").tag("mL") }
                TextField("Ölçülen miktar", text: $input).keyboardType(.decimalPad)
                DatePicker("Ölçüm zamanı", selection: $date, in: ...Date())
                Button("Kaydı incele ve onayla") {
                    pending = Double(input.replacingOccurrences(of: ",", with: "."))
                    confirm = pending != nil
                }.disabled(busy || !health.available || input.isEmpty)
                .confirmationDialog("Apple Sağlık'a kaydet", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Kaydet") {
                        guard let pending, !busy else { return }
                        let k = kind, d = date
                        busy = true
                        Task { await health.save(kind: k, value: pending, date: d); busy = false }
                    }
                    Button("İptal", role: .cancel) {}
                } message: { Text("\(input) \(kind) · \(date.formatted())") }
            }
            Section("Gizlilik") {
                Text("Ölçümler yalnız cihazda okunur ve gösterilir. Sağlık verileri sohbetlere, iCloud hafızasına veya harici model sağlayıcılarına aktarılmaz. İzinler Apple Sağlık'tan geri alınabilir. iOS kilitliyken okuma gecikebilir; arka plan teslimi garanti değildir. Yapay zekâ ölçüm uydurmaz veya kendiliğinden kayıt eklemez.")
            }
        }
        .navigationTitle("Apple Sağlık")
    }
}
