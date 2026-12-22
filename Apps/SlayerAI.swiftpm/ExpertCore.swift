import Foundation

/// Pure rules for bounded, isolated specialist consultations.
enum ExpertCore {
    enum Role: String, Codable, CaseIterable, Identifiable {
        case science, software, research, health, data, documents, reviewer
        var id: String { rawValue }
        var title: String {
            switch self {
            case .science: return "Bilim"
            case .software: return "Yazılım"
            case .research: return "Araştırma"
            case .health: return "Sağlık"
            case .data: return "Veri analizi"
            case .documents: return "Belge ve dosya"
            case .reviewer: return "Bağımsız denetim"
            }
        }
        var instructions: String {
            switch self {
            case .science: return "Bilimsel hipotezleri, birimleri, yöntemleri ve deneysel kanıtı değerlendir; kurgu ile gerçekliği ayır."
            case .software: return "Mimari, kod, hata, güvenlik, test ve regresyon risklerini değerlendir. Çalıştırmadığın testi başarılı sayma."
            case .research: return "Kaynak niteliğini ve iddiaları karşılaştır; erişmediğin kaynağı okuduğunu veya doğruladığını söyleme."
            case .health: return "Sağlık verisini ihtiyatla yorumla; tanı, ilaç değişikliği veya kesin klinik sonuç iddia etme. Güvenilir kaynak ve uzman değerlendirmesi gerektiren noktaları ayır."
            case .data: return "Veri kalitesi, yöntem, birim, eksik veri ve hesaplama varsayımlarını denetle; araç olmadan kesin hesap iddiasında bulunma."
            case .documents: return "Belge veya tablo yapısı, içerik tutarlılığı ve çıktı gereksinimlerini değerlendir. Dosya oluşturduğunu veya değiştirdiğini iddia etme."
            case .reviewer: return "Bağımsız eleştirel inceleme yap; iddiaya karşı en güçlü kanıtı, çelişkileri, açık varsayımları ve doğrulanması gereken noktaları belirt. Yapay muhalefet üretme."
            }
        }
    }

    struct Request {
        let role: Role
        let task: String
        let evidence: String
        init?(role: String, task: String, evidence: String) {
            guard let role = Role(rawValue: role) else { return nil }
            let clean = task.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.utf8.count <= 4_000, evidence.utf8.count <= 20_000 else { return nil }
            self.role = role; self.task = clean; self.evidence = evidence
        }
        var duplicateKey: String { role.rawValue + "\n" + task.lowercased() + "\n" + evidence }
    }

    struct Budget {
        let limit: Int
        private(set) var used = 0
        private var seen: Set<String> = []
        init(deep: Bool) { limit = deep ? 6 : 3 }
        mutating func reservePair(_ first: Request, _ second: Request) -> Bool {
            var proposed = self
            guard first.role != second.role, proposed.reserve(first), proposed.reserve(second) else { return false }
            self = proposed
            return true
        }
        mutating func reserve(_ request: Request) -> Bool {
            guard used < limit, seen.insert(request.duplicateKey).inserted else { return false }
            used += 1
            return true
        }
    }

    enum State: String, Codable { case started, returned, failed, cancelled }
    struct Record: Codable, Identifiable {
        var id = UUID()
        let messageID: UUID?
        let role: Role
        let model: String
        let provider: String
        var started = Date()
        var finished: Date? = nil
        var state: State = .started
        var resultCharacters: Int = 0
    }
}
