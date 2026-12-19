import Foundation

// SLAYER AI — KODEKS
// Modelin yükünü hafifletmek için büyük SAVE1 yerine küçük, düzenlenebilir dosyalar:
//   DOOM RPG/Kodeks/Anlatici.txt   anlatıcının kısa kuralları ve tonu
//   DOOM RPG/Kodeks/Oyuncu.txt     oyuncu karakteri
//   DOOM RPG/Kodeks/Dunya.txt      dünya özeti (GM bilgisi; oyuncuya açılmaz)
//   DOOM RPG/Kodeks/Acilis.txt     ilk günlerin kronolojisi + açılış sahnesi + ilk seçenekler
//   DOOM RPG/Karakterler/<Ad>.txt  her karakterin kimliği ve kendi HAFIZA'sı
// Dosyalar yalnızca yoksa oluşturulur; oyuncunun düzenlemelerinin üzerine asla yazılmaz.
// Her sahnede modele yalnızca sahnedeki karakterlerin dosyaları gider.

struct CodexCharacter {
    var name: String
    var aliases: [String]
    var profile: String      // HAFIZA öncesi kısım
    var memory: [String]     // "- ..." satırları
    var url: URL
}

@MainActor final class RPGCodex {
    let root: URL
    private var kodeks: URL { root.appendingPathComponent("Kodeks", isDirectory: true) }
    private var people: URL { root.appendingPathComponent("Karakterler", isDirectory: true) }
    private static let memoryHeader = "## HAFIZA"

    init(root: URL) { self.root = root }

    // MARK: Okuma

    func text(_ file: String, limit: Int = 4000) -> String {
        let url = kodeks.appendingPathComponent(file)
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return String(s.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "## BAŞLIK" altındaki bölüm (bir sonraki ## başlığına kadar).
    func section(_ file: String, _ header: String) -> String {
        let all = text(file, limit: 20000)
        guard let r = all.range(of: "## " + header) else { return "" }
        let rest = all[r.upperBound...]
        let body = rest.range(of: "\n## ").map { rest[..<$0.lowerBound] } ?? rest
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func characters() -> [CodexCharacter] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: people, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension.lowercased() == "txt" }.compactMap(Self.parse).sorted { $0.name < $1.name }
    }

    nonisolated static func parse(_ url: URL) -> CodexCharacter? {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        var aliases: [String] = []
        for line in raw.components(separatedBy: .newlines) where line.uppercased().hasPrefix("TAKMA AD:") {
            aliases += line.dropFirst(9).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let parts = raw.components(separatedBy: memoryHeader)
        let profile = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let memory = parts.count > 1
            ? parts[1].components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("-") }
            : []
        return CodexCharacter(name: name, aliases: aliases, profile: profile, memory: memory, url: url)
    }

    /// Modelin yazdığı ad ("Elara", "Kızıl Kraliçe") → kodeksteki karakter.
    func match(_ raw: String, in list: [CodexCharacter]) -> CodexCharacter? {
        let key = Self.norm(raw)
        guard key.count >= 2 else { return nil }
        if let exact = list.first(where: { Self.norm($0.name) == key || $0.aliases.contains { Self.norm($0) == key } }) { return exact }
        return list.first { c in
            let n = Self.norm(c.name)
            let first = n.split(separator: " ").first.map(String.init) ?? n
            return (first.count >= 3 && key.contains(first)) || (key.count >= 3 && n.contains(key))
                || c.aliases.contains { let a = Self.norm($0); return a.count >= 3 && (key.contains(a) || a.contains(key)) }
        }
    }

    nonisolated static func norm(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
            .lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sahnedeki karakterlerin kimlik + son anıları; yalnızca bunlar modele gider.
    /// Kampanya etiketi: anılar yalnızca kendi kampanyasında görünür.
    nonisolated static func tag(_ campaign: String) -> String { "[K:\(campaign.prefix(8))]" }

    private var memoryRoot: URL { root.appendingPathComponent("Hafiza", isDirectory: true) }

    private func memoryURL(_ character: CodexCharacter, campaign: String) -> URL? {
        guard let id = UUID(uuidString: campaign) else { return nil }
        return memoryRoot.appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(character.url.lastPathComponent)
    }

    /// Preserve original bytes before removing legacy inline memories. Never overwrite an archive.
    func archiveLegacyMemory() throws {
        let fm = FileManager.default
        let archive = memoryRoot.appendingPathComponent("EskiProfilArsivi", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        for c in characters() where !c.memory.isEmpty {
            let original = try Data(contentsOf: c.url)
            guard let raw = String(data: original, encoding: .utf8),
                  let header = raw.range(of: Self.memoryHeader) else { continue }
            try fm.createDirectory(at: archive, withIntermediateDirectories: true)
            let backup = archive.appendingPathComponent(c.url.lastPathComponent)
            try original.write(to: backup, options: .atomic)
            guard try Data(contentsOf: backup) == original, try Data(contentsOf: c.url) == original else {
                throw RPGError.message("Karakter hafızası yedeklenemedi; temiz başlangıç durduruldu.")
            }
            let profile = String(raw[..<header.lowerBound]) + Self.memoryHeader + "\n"
            try profile.write(to: c.url, atomically: true, encoding: .utf8)
        }
    }

    private func memories(_ character: CodexCharacter, campaign: String) -> [String] {
        let tag = Self.tag(campaign)
        var records = character.memory.filter { $0.hasPrefix("- " + tag + " ") }
        let archive = memoryRoot.appendingPathComponent("EskiProfilArsivi", isDirectory: true)
        let folders = (try? FileManager.default.contentsOfDirectory(at: archive, includingPropertiesForKeys: nil)) ?? []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let legacy = Self.parse(folder.appendingPathComponent(character.url.lastPathComponent)) {
                records += legacy.memory.filter { $0.hasPrefix("- " + tag + " ") }
            }
        }
        if let url = memoryURL(character, campaign: campaign), let raw = try? String(contentsOf: url, encoding: .utf8) {
            records += raw.components(separatedBy: .newlines).filter { $0.hasPrefix("- " + tag + " ") }
        }
        var seen = Set<String>()
        return records.filter { seen.insert($0).inserted }
    }

    func context(for names: [String], campaign: String, memoryLines: Int = 12, profileLimit: Int = 5000) -> String {
        let all = characters()
        var seen = Set<String>()
        var out: [String] = []
        for n in names {
            guard let c = match(n, in: all), seen.insert(c.name).inserted else { continue }
            var block = String(c.profile.prefix(profileLimit))
            let tag = Self.tag(campaign)
            let mem = memories(c, campaign: campaign).map { $0.replacingOccurrences(of: tag + " ", with: "") }.suffix(memoryLines)
            block += mem.isEmpty ? "\nHAFIZA: (oyuncuyla ortak anı yok)" : "\nHAFIZA (bu karakterin kendi gördüğü/duyduğu):\n" + mem.joined(separator: "\n")
            out.append(block)
        }
        return out.joined(separator: "\n\n")
    }

    /// Ad listesini kodeksteki resmî adlara çevirir; bilinmeyenleri olduğu gibi bırakır.
    func canonical(_ names: [String]) -> [String] {
        let all = characters()
        var seen = Set<String>()
        return names.compactMap { n in
            let name = match(n, in: all)?.name ?? n.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && seen.insert(name).inserted ? name : nil
        }
    }

    /// Karakterin kendi hafızasına bir satır ekler (yalnız sahnede bulunanlar).
    func remember(_ names: [String], _ line: String, campaign: String) {
        let all = characters()
        let clean = line.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        var done = Set<String>()
        for n in names {
            guard let c = match(n, in: all), done.insert(c.name).inserted,
                  let url = memoryURL(c, campaign: campaign) else { continue }
            var raw = (try? String(contentsOf: url, encoding: .utf8)) ?? "# \(c.name)\n\(Self.memoryHeader)\n"
            let entry = "- \(Self.tag(campaign)) \(String(clean.prefix(1200)))"
            guard !raw.components(separatedBy: .newlines).contains(entry) else { continue }
            if !raw.hasSuffix("\n") { raw += "\n" }
            raw += entry + "\n"
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try raw.write(to: url, atomically: true, encoding: .utf8)
            } catch { /* authoritative witness ledger remains in the verified campaign save */ }
        }
    }

    // MARK: Kurulum (yalnız eksik dosyalar)

    func ensureSeeded(master: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: kodeks, withIntermediateDirectories: true)
        try? fm.createDirectory(at: people, withIntermediateDirectories: true)
        func seed(_ url: URL, _ content: String) {
            guard !fm.fileExists(atPath: url.path) else { return }
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
        seed(kodeks.appendingPathComponent("Anlatici.txt"), CodexSeeds.narrator)
        seed(kodeks.appendingPathComponent("Oyuncu.txt"), CodexSeeds.player)
        seed(kodeks.appendingPathComponent("Dunya.txt"), CodexSeeds.world)
        seed(kodeks.appendingPathComponent("Acilis.txt"), CodexSeeds.opening)

        // SAVE1 kişilik veritabanı: "N003 | Elara Voss | rol | kişilik | değer | sınır | ses"
        for line in master.components(separatedBy: .newlines) {
            let f = line.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 7, f[0].range(of: #"^(N\d{3}|OPT\d{2})$"#, options: .regularExpression) != nil else { continue }
            let name = Self.fileName(f[1])
            let extra = CodexSeeds.extended[f[0]] ?? ""
            let body = """
            # \(f[1])
            KİMLİK: \(f[0])
            TAKMA AD: \(CodexSeeds.aliases[f[0]] ?? "")
            ROL / GÜNDEM: \(f[2])
            KİŞİLİK: \(f[3])
            DEĞERLER: \(f[4])
            SINIR / KARAR: \(f[5])
            SES / MİZAH: \(f[6])
            \(extra.isEmpty ? "" : "\n" + extra + "\n")
            \(Self.memoryHeader)

            """
            seed(people.appendingPathComponent(name + ".txt"), body)
        }
    }

    nonisolated static func fileName(_ s: String) -> String {
        s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Metin yardımcıları

enum NarrativeText {
    nonisolated static func sentences(_ para: String) -> [String] {
        var out: [String] = []
        var cur = ""
        let chars = Array(para)
        for (i, ch) in chars.enumerated() {
            cur.append(ch)
            let end = ".!?…".contains(ch)
            let nextIsSpace = i + 1 < chars.count ? chars[i + 1] == " " : true
            let closingQuote = i + 1 < chars.count && "\"”»".contains(chars[i + 1])
            if end && nextIsSpace && !closingQuote {
                out.append(cur.trimmingCharacters(in: .whitespaces)); cur = ""
            } else if "\"”»".contains(ch), i > 0, ".!?…".contains(chars[i - 1]), nextIsSpace {
                out.append(cur.trimmingCharacters(in: .whitespaces)); cur = ""
            }
        }
        let rest = cur.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { out.append(rest) }
        return out
    }
    nonisolated static func key(_ s: String) -> String {
        RPGCodex.norm(s).filter { $0.isLetter || $0.isNumber }
    }
    /// Küçük modellerin döngüye girip aynı cümleyi/paragrafı tekrar yazmasını ayıklar.
    nonisolated static func dedupe(_ text: String) -> String {
        var seen = Set<String>()
        var paragraphs: [String] = []
        var dropping = false
        for para in text.components(separatedBy: "\n") {
            let kept = sentences(para).filter { sentence in
                let k = key(sentence)
                // Atılan tekrarın peşindeki kısa parçalar ("diye sordu.") da gider.
                if k.count < 12 { return !dropping }
                dropping = !seen.insert(k).inserted
                return !dropping
            }
            let joined = kept.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if joined.isEmpty { if paragraphs.last != "" && !paragraphs.isEmpty { paragraphs.append("") } } else { paragraphs.append(joined) }
        }
        return paragraphs.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Markdown ve oyun dışı soru satırlarını temizler; konuşma satırlarını "AD: söz" biçimine getirir.
    nonisolated static func tidy(_ text: String, speakerNames: [String]) -> String {
        let names = Set(speakerNames.map { RPGCodex.norm($0) })
        let firstNames = Set(speakerNames.compactMap { RPGCodex.norm($0).split(separator: " ").first.map(String.init) })
        let meta = ["oynuyor musun", "tepkin nedir", "ne yapmak istersin", "ne yapacaksin", "ne yaparsin", "seceneklerin", "secimin nedir"]
        var out: [String] = []
        for raw in text.components(separatedBy: "\n") {
            var line = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
            line = line.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.allSatisfy({ "-*_=".contains($0) }) && !line.isEmpty { continue }
            let folded = RPGCodex.norm(line)
            if !line.contains("\"") && !line.contains("“") && line.hasSuffix("?") && meta.contains(where: { folded.contains($0) }) { continue }
            // "Elara: ..." / "Red Queen (hoparlörden): ..." → "ELARA: ..."
            if let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) <= 32 {
                var who = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                if let paren = who.firstIndex(of: "(") { who = String(who[..<paren]).trimmingCharacters(in: .whitespaces) }
                let key = RPGCodex.norm(who)
                let isName = names.contains(key) || firstNames.contains(key) || (who == who.uppercased() && who.count >= 2 && who.allSatisfy { $0.isLetter || $0 == " " || $0 == "-" })
                if isName && !key.isEmpty {
                    let said = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    if !said.isEmpty { out.append("\(who.uppercased(with: Locale(identifier: "tr_TR"))): \(said)"); continue }
                }
            }
            out.append(line)
        }
        return out.joined(separator: "\n").replacingOccurrences(of: "\n\n\n", with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Anlatıcının çıktısını sahne, "### DURUM" ve "### SEÇENEKLER" olarak ayırır.
    nonisolated static func split(_ text: String) -> (scene: String, choices: String, status: String) {
        let statusMarks = ["### DURUM", "###DURUM"]
        let choiceMarks = ["### SEÇENEKLER", "###SEÇENEKLER", "### SECENEKLER", "SEÇENEKLER:"]
        let sr = statusMarks.compactMap { text.range(of: $0, options: .caseInsensitive) }.first
        let cr = choiceMarks.compactMap { text.range(of: $0, options: .caseInsensitive) }.first
        if sr != nil || cr != nil {
            let end = [sr?.lowerBound, cr?.lowerBound].compactMap { $0 }.min()!
            var status = "", choices = ""
            if let sr { status = String(text[sr.upperBound..<((cr.map { $0.lowerBound > sr.upperBound ? $0.lowerBound : text.endIndex }) ?? text.endIndex)]) }
            if let cr { choices = String(text[cr.upperBound..<((sr.map { $0.lowerBound > cr.upperBound ? $0.lowerBound : text.endIndex }) ?? text.endIndex)]) }
            return (String(text[..<end]), choices, status)
        }
        // Akış sırasında işaretin yarım hali görünmesin.
        if let r = text.range(of: "###", options: .backwards), text.distance(from: r.lowerBound, to: text.endIndex) < 20 {
            return (String(text[..<r.lowerBound]), "", "")
        }
        return (text, "", "")
    }

    /// "ANAHTAR: değer" satırlarını okur (YER, DÜŞMAN, EŞYA).
    nonisolated static func status(_ block: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in block.components(separatedBy: .newlines) {
            guard let i = line.firstIndex(of: ":") else { continue }
            var key = line[..<i].trimmingCharacters(in: .whitespaces).uppercased(with: Locale(identifier: "tr_TR"))
            key = key.replacingOccurrences(of: "-", with: "").trimmingCharacters(in: .whitespaces)
            if key == "DUSMAN" { key = "DÜŞMAN" }
            if key == "ESYA" { key = "EŞYA" }
            var v = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            if v.hasPrefix("<") || ["yok", "-", "boş", "bos"].contains(v.lowercased()) { v = "" }
            out[key] = v
        }
        return out
    }

    /// "- eylem | dakika | risk | kişi" satırlarını seçeneklere çevirir.
    nonisolated static func parseChoices(_ block: String) -> [ModelChoice] {
        let risks = ["YOK", "DÜŞÜK", "ORTA", "YÜKSEK", "KRİTİK"]
        var out: [ModelChoice] = []
        for raw in block.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while let f = line.first, "-*•0123456789.)".contains(f) { line.removeFirst() }
            line = line.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let f = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let title = f.first, title.count >= 3 else { continue }
            let minutes = f.count > 1 ? Int(f[1].filter(\.isNumber)) ?? 5 : 5
            var risk = f.count > 2 ? f[2].uppercased(with: Locale(identifier: "tr_TR")) : "DÜŞÜK"
            if !risks.contains(risk) { risk = risks.first { risk.contains($0) } ?? "ORTA" }
            let person = f.count > 3 ? f[3] : ""
            out.append(ModelChoice(title: String(title.prefix(180)), minutes: min(720, max(0, minutes)), risk: risk, person: person))
            if out.count == 6 { break }
        }
        return out
    }

    /// Metin cümle ortasında bittiyse son tam cümleye kadar kırpar.
    nonisolated static func trimToSentence(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last, !".!?…\"”»)".contains(last) else { return t }
        guard let idx = t.lastIndex(where: { ".!?…\"”»".contains($0) }) else { return t }
        let cut = String(t[...idx])
        return cut.count > t.count / 2 ? cut : t
    }

    /// Metinde kaç cümle birebir tekrarlanmış (döngü dedektörü).
    nonisolated static func repeats(_ text: String) -> Int {
        var seen = Set<String>(); var count = 0
        for para in text.components(separatedBy: "\n") {
            for sentence in sentences(para) {
                let k = key(sentence)
                if k.count >= 12 && !seen.insert(k).inserted { count += 1 }
            }
        }
        return count
    }
}

// MARK: - Varsayılan kodeks içerikleri (V12.6'dan damıtıldı; oyuncu dosyalardan düzenleyebilir)

enum CodexSeeds {
    static let narrator = """
    # ANLATICI KURALLARI
    Sen DOOM: SLAYER ORIGINS'in anlatıcısısın (GM). Türkçe, sinematik, duyusal bir dille yalnızca SAHNEYİ yazarsın.
    TON: Metro gizemi (eksik ipuçları, çelişen tanıklıklar) + DOOM 3 korkusu (karanlık, ses, ışık, iz, güç kaybı, savunmasızlık) + DOOM 2016 temposu + DOOM Eternal vahşeti (kan, parçalanma, gerçek kayıp). Her sahne dördünü birden zorlamaz; sakinlik, mizah, bilim ve yakınlık da hikâyenin parçası.
    OYUNCU: Oyuncu yalnızca Zihnican'ı yönetir. Onun sözünü, duygusunu, kararını ASLA yazma. Sadece oyuncunun seçtiği eylemin sonucunu anlat ve önemli bir anda (soru, teklif, tehlike) dur.
    NPC'LER: Herkesin kendi iradesi, bilgisi ve gündemi var. Oyuncuya dalkavukluk etmezler, her şakaya gülmezler; itiraz eder, reddeder, korkar, yanılır. Bir karakter yalnızca kendi gördüğünü/duyduğunu bilir (dosyasındaki HAFIZA).
    AI'LAR: VEGA ve Red Queen bedeni olmayan yapay zekâlardır; konsol, hoparlör ve ekranlardan konuşurlar, yürümezler.
    SÜREKLİLİK: Önceki sahneyi tekrar anlatma. Olmamış olay, oyuncu sözü ya da ortak geçmiş uydurma. Bilinmeyen bilinmez.
    BİLGİ: NPC'ler oyuncu hakkında yalnızca onun kendi söylediklerini ve gördüklerini bilir; adını ve mesleğini o söylemeden bilmezler.
    BİÇİM: 3–6 akıcı paragraf; kesik kısa cümle dizilerinden kaçın. Konuşmalar ayrı satırda: AD: "söz" (ör. ELARA: "..."). Aynı cümleyi veya paragrafı asla tekrar yazma. Sayı, zar, HP, kural adı söyleme; NPC'ler istatistik konuşmaz.
    """

    static let player = """
    # OYUNCU KARAKTERİ — ZİHNİCAN KABUKÇU
    42 yaşında insan, analitik kimyager. Asker değil, süper güç yok, unvan yok.
    R-000'da (Dünya, Afrika, altın madeni analitik kimya laboratuvarı, 04.12.2036) bir gerçeklik kayması onu R-001'e (Mars, Prometheus Prime, Dr. Elara Voss'un laboratuvarı, 17.12.2149) taşıdı.
    Fiziksel: ~90 kg, %10 yağ; 10 yıllık kuvvet/kalistenik/kondisyon ve temel-orta dövüş geçmişi.
    Bilgi: ileri analitik kimya, cihaz/metodoloji, matematik, fizik, veri. Dil: Türkçe ana dil, İngilizce çok iyi, Rusça günlük.
    AMNEZİ: Adını, mesleğini, son laboratuvar anılarını ve genel bilgisini hatırlar; aile, sosyal ve romantik kişisel anılarına erişemez. Önemli geçmiş uydurulmaz.
    DOOM evrenini bir oyun olarak BİLMEZ. Hiçbir karakter onu "Slayer" diye çağırmaz.
    Sırtında ve kollarında dövmeler var (DOOM, SLAYER, ZEIT, Rammstein amblemi vb.); başkaları ancak görünce fark eder.
    """

    static let world = """
    # DÜNYA ÖZETİ (GM BİLGİSİ — oyuncu keşfetmeden söyleme)
    Prometheus Prime: felaket öncesi 250.000 nüfus, 850 km², 24 sektör, derin yeraltı katları, metro. Büyük bir boyutsal felaket oyuncu gelmeden ÖNCE gerçekten oldu: ölüler, yaralılar, terk edilmiş vardiyalar, çökmüş bölgeler var. Güncel nüfusu kimse kesin bilmiyor.
    Hasarlı bölgelerde cesetler, kan izleri, yarım kalmış işler, kesik anonslar görülebilir; güvenli bölgelerde ise yas, kayıp haberleri ve boş görev yerleri.
    Yakında önceden kurulmuş bir sivil yerleşke var (~1850 kişi, kıt gıda); adı ve yeri ancak keşifle öğrenilir.
    Tehditler: ele geçirilmiş personel, Imp ve iblisler; ileride Resident Evil kökenli biyolojik tehditler.
    Diğer gerçeklikler (Metro, Resident Evil, Mortal Kombat, Street Fighter, DMC, Berserk, God of War) zamanla, kendi giriş takvimine göre açılır; erken gelmezler.
    """

    static let opening = """
    # AÇILIŞ KRONOLOJİSİ (GM BİLGİSİ)
    Sıra: Elara'nın laboratuvarı (VEGA ve Red Queen ilk andan aktif; DOOM SLAYER BURADA YOK, hiçbir temas yok) → laboratuvar dışı keşif ve ekipman bulma → en az iki ayrı düşman grubu (ilkinde Slayer yok; ikincisi büyük bir horde, Slayer ilk kez fiziksel olarak orada, kısa bakış/jest, sonra kendi yoluna gider) → Elara ile bağımsız bir ev bulmak → ilk sivil yerleşke → saha operasyonları.
    Evden önce Elara dışında canlı dost/sivil yok. Ekipman (UAC tüfek, pompalı, tabanca, güvenlik zırhı, testere, iki balta, mühimmat, fener, telsiz, medkit) ancak gerçekten bulununca alınır; açılışta hiçbir şey yok.
    İlk üç gün ayrıntılı, tehlikeli, gizemli; gereksiz kilit ve tekrar yok.

    ## AÇILIŞ SAHNESİ
    R-000 · Afrika · 4 Aralık 2036

    Laboratuvarın cihazları rutin analiz sırasında çalışıyor. Floresan ışık tezgâhtaki cam malzemelere vuruyor. Bir an cihazların uğultusu kesiliyor. Sonra ışık bükülüyor; bildiğin laboratuvar yok oluyor.

    R-001 · Mars · 17 Aralık 2149

    Soğuk metal, mavi ekran ışıkları, kesik kesik çalışan bir havalandırma. Yerde devrilmiş bir sandalye, kırık cam, tezgâhta yarım kalmış bir analiz. Sarışın, dalgalı saçlı bir kadın elinde sıkıca tuttuğu bir cihazla sana dönüyor; gözleri yorgun, eli titriyor. Kapının ötesindeki koridordan uzak, metalik bir çarpma sesi geliyor, sonra sessizlik.

    ELARA: "Kıpırdama. Ben Dr. Elara Voss. Beni duyabiliyor musun?"

    VEGA: "Dr. Voss, boyutsal anomali sona erdi. Odada biyometrik olarak kayıtsız bir insan var. Kimliği hiçbir UAC veritabanında yok."

    RED QUEEN: "Kayıtsız ve elleri boş. Silahlı olsaydı sesi çoktan kesilmişti. Yine de o kapıyı kilitli tutmanızı öneririm, doktor. Koridordaki şey hâlâ orada."

    Adını, mesleğini, laboratuvardaki son anını hatırlıyorsun. Ötesi karanlık. Kadın cevap vermeni bekliyor.

    ## İLK SEÇENEKLER
    Elara'ya kim olduğunu söyle ve nerede olduğunu sor | 0 | YOK | Elara Voss
    Laboratuvarı ve çevreni dikkatle incele | 5 | YOK |
    Hoparlörlerdeki seslere (VEGA ve Red Queen) seslen | 0 | YOK | VEGA
    Koridordan gelen sese kulak ver, kapıya yaklaşma | 2 | DÜŞÜK |
    """

    /// Ana karakterler için ek ayrıntı (SAVE1 V12.6 [B]/[C]/[D1]'den damıtıldı).
    static let extended: [String: String] = [
        "N003": """
        GÖRÜNÜŞ: 34 yaşında, Alman fizikokimyager. Omuzlarını geçen açık sarı/kumral dalgalı saç, mavi-gri gözler, açık ten.
        İLİŞKİ: Oyuncuyla ilişki sıfırdan başlar ve ancak gerçek olaylarla, karşılıklı rızayla gelişir. Kendi işi, araştırması, ailesi ve sosyal hayatı var.
        DAVRANIŞ: Yabancının gerçekten gözlediği becerileri, bilgisi ve tutarsızlıkları karşısında doğal merak ve kendi hipotezleri; övgüye boğmaz. Sevgisi mesleğini ve iradesini ortadan kaldırmaz. Gerçek risk varsa korkusu gerçektir (telsizden ses, geciken haber, öfke, rahatlama); her seferinde aynı "dikkat et" kalıbını söylemez.
        SAHA: Normalde saha üyesi değil; açılış dönemi ve kendi rızası dışında savaşa girmez. Gerçekten ölebilir.
        """,
        "N001": """
        DAVRANIŞ: Sessiz, mesafeli, çağlar boyu savaşmış. Kasklı; yüz ifadesi yazılmaz. Kısa bakış, jest, sessizlik; gerekirse birkaç sözcük, en çok tek kısa cümle. Asla filozof, terapist, ev arkadaşı değil; monolog yok, minnet yok.
        GİRİŞ: Laboratuvarda YOK. İlk fiziksel karşılaşma ancak ikinci büyük düşman grubunda (horde), kendi faaliyetinden. Sonra kendi yoluna gider. VEGA'yı tanır.
        """,
        "N002": """
        KÖKEN: R-001 DOOM gerçekliğinin AI'sı. UAC, Mars tesisleri, Argent ve bilinen iblis türlerini (Possessed, Imp, Pinky, Hell Knight, Revenant, Mancubus, Cacodemon…) kendi arşivinden tanır.
        BEDEN: Yok. Konsol, hoparlör, ekran ve erişebildiği cihazlardan konuşur.
        SINIR: Omniscient değil; Umbrella ve Resident Evil verilerini doğuştan bilmez. Red Queen ile işbirliği yapar, tartışır, rekabet eder; onun alt programı değildir.
        """,
        "N035": """
        KÖKEN: R-003 Resident Evil gerçekliğinin bağımsız AI'sı (Umbrella, biyogüvenlik, karantina). Yabancı bir gerçeklikte olduğunu fark etmiştir; Mars teknolojisi kendi sistemleriyle uyuşmaz, neden burada olduğunu bilmez.
        BEDEN: Yok. Konsol ve hoparlörlerden konuşur; asla yürümez.
        BİLGİ: Zombi/enfekte, Cerberus, Licker, Hunter, Tyrant gibi R-003 tehditlerini tanır. Mars'ın geçmişini, UAC personelini, Slayer'ı ve iblisleri kendi verisi gibi bilmez.
        """,
    ]

    static let aliases: [String: String] = [
        "N001": "Slayer, Doom Slayer, Doomguy, zırhlı savaşçı, yeşil zırhlı",
        "N002": "VEGA",
        "N003": "Elara, Dr. Voss, Dr. Elara Voss",
        "N035": "Red Queen, Kızıl Kraliçe, RQ",
        "N030": "Jill",
        "N031": "Rebecca",
        "N032": "Ada",
        "N033": "Leon",
        "N050": "Sonya",
        "N051": "Jax",
        "N053": "Chun-Li, Chun Li",
    ]
}
