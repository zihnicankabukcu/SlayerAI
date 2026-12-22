import Foundation

// Native, declarative, non-executable interface format. Model output is untrusted data.
struct DynamicInterface: Codable, Equatable {
    let version: Int
    let id: String
    let title: String
    let subtitle: String?
    let submitLabel: String?
    let actions: [InterfaceAction]?
    let blocks: [InterfaceBlock]

    /// Keep authored order, but render contiguous metric runs as a compact grid.
    var displayGroups: [[InterfaceBlock]] {
        var groups: [[InterfaceBlock]] = []
        for block in blocks {
            if block.kind == .metric, groups.last?.last?.kind == .metric {
                groups[groups.count - 1].append(block)
            } else {
                groups.append([block])
            }
        }
        return groups
    }

    static func decode(_ raw: String) -> DynamicInterface? {
        guard raw.utf8.count <= 80_000, let data = raw.data(using: .utf8),
              let form = try? JSONDecoder().decode(Self.self, from: data), form.valid else { return nil }
        return form
    }

    var valid: Bool {
        guard version == 1, Self.validID(id), Self.short(title, 180),
              Self.optional(subtitle, 1200), Self.optional(submitLabel, 80),
              (1...48).contains(blocks.count),
              Set(blocks.map(\.id)).count == blocks.count,
              blocks.allSatisfy(\.valid),
              (actions?.count ?? 0) <= 6, actions?.allSatisfy(\.valid) != false,
              Set((actions ?? []).map(\.id)).count == (actions?.count ?? 0) else { return false }
        let numericIDs = Set(blocks.filter { $0.kind == .slider || $0.kind == .number }.map(\.id))
        for b in blocks where b.kind == .formula {
            guard let refs = Self.references(b.expression ?? ""), refs.isSubset(of: numericIDs) else { return false }
        }
        return true
    }

    static func validID(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,47}$", options: .regularExpression) != nil
    }
    static func short(_ s: String, _ max: Int) -> Bool {
        !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.count <= max
    }
    static func optional(_ s: String?, _ max: Int) -> Bool { (s?.count ?? 0) <= max }
    static func finite(_ n: Double?) -> Bool {
        guard let n else { return false }
        return n.isFinite && abs(n) <= 1e12
    }
    private static func references(_ expression: String) -> Set<String>? {
        guard !expression.isEmpty, expression.utf8.count <= 320,
              let regex = try? NSRegularExpression(pattern: "\\{([A-Za-z][A-Za-z0-9_-]{0,47})\\}") else { return nil }
        let ns = expression as NSString
        let range = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: expression, range: range)
        let remainder = regex.stringByReplacingMatches(in: expression, range: range, withTemplate: "1")
        guard !remainder.contains("{"), !remainder.contains("}"),
              remainder.unicodeScalars.allSatisfy({ $0.value <= 127 }) else { return nil }
        // Reject malformed/unsupported operations; domain errors at specific values are allowed.
        return Set(matches.map { ns.substring(with: $0.range(at: 1)) })
    }

    var hasInputs: Bool { blocks.contains { $0.kind.input } }
    var hasSubmission: Bool { hasInputs || !(actions ?? []).isEmpty }
    var availableActions: [InterfaceAction] {
        if let actions, !actions.isEmpty { return actions }
        return hasInputs ? [InterfaceAction(id: "submit", label: submitLabel ?? "Gönder", requiresValid: true, includeInputs: true)] : []
    }

    func normalized(_ raw: InterfaceDraft) -> InterfaceDraft {
        var out = InterfaceDraft()
        for b in blocks {
            switch b.kind {
            case .choices:
                var seen = Set<String>()
                let available = Set((b.options ?? []).filter { $0.disabledReason == nil }.map(\.id))
                var selected = (raw.selections[b.id] ?? []).filter { available.contains($0) && seen.insert($0).inserted }
                if b.multiple != true { selected = Array(selected.prefix(1)) }
                out.selections[b.id] = selected
                for o in b.options ?? [] where o.messagePrompt != nil && o.disabledReason == nil {
                    if let msg = raw.messages[b.id]?[o.id] {
                        out.messages[b.id, default: [:]][o.id] = String(msg.prefix(3000))
                    }
                }
            case .text:
                out.text[b.id] = String((raw.text[b.id] ?? "").prefix(8000))
            case .number:
                out.text[b.id] = String((raw.text[b.id] ?? b.value.map { Self.numberLabel($0) } ?? "").prefix(64))
            case .slider:
                let lo = b.min ?? 0, hi = b.max ?? 1, step = b.step ?? 1
                let v = raw.numbers[b.id] ?? b.value ?? lo
                let clamped = v.isFinite ? Swift.min(hi, Swift.max(lo, v)) : lo
                out.numbers[b.id] = Swift.min(hi, Swift.max(lo, lo + ((clamped - lo) / step).rounded() * step))
            case .toggle:
                out.flags[b.id] = raw.flags[b.id] ?? false
            default: break
            }
        }
        return out
    }

    func numericValue(_ b: InterfaceBlock, _ draft: InterfaceDraft) -> Double? {
        if b.kind == .slider { return draft.numbers[b.id] }
        guard b.kind == .number, let s = draft.text[b.id],
              let n = Double(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
              Self.finite(n), n >= (b.min ?? -1e12), n <= (b.max ?? 1e12) else { return nil }
        return n
    }

    func result(_ block: InterfaceBlock, draft: InterfaceDraft) -> Double? {
        guard var expression = block.expression, let refs = Self.references(expression) else { return nil }
        for id in refs.sorted() {
            guard let b = blocks.first(where: { $0.id == id }), let n = numericValue(b, draft) else { return nil }
            expression = expression.replacingOccurrences(of: "{\(id)}", with: "(\(n))")
        }
        return try? ScientificExpression.evaluate(expression)
    }

    func validationError(_ raw: InterfaceDraft) -> String? {
        let draft = normalized(raw)
        for b in blocks {
            switch b.kind {
            case .choices where b.required == true && (draft.selections[b.id] ?? []).isEmpty:
                return "\(b.label): seçim yap."
            case .text where b.required == true && (draft.text[b.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                return "\(b.label): alanı doldur."
            case .number:
                let entered = !(draft.text[b.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if (entered || b.required == true) && numericValue(b, draft) == nil { return "\(b.label): aralığa uygun sayı gir." }
            case .toggle where b.required == true && draft.flags[b.id] != true:
                return "\(b.label): onay gerekli."
            default: break
            }
        }
        return nil
    }

    /// Data from this explicit user action only. No hidden commands or automatic tool calls.
    func submission(_ raw: InterfaceDraft, source: UUID, actionID: String = "submit") -> String? {
        guard let action = availableActions.first(where: { $0.id == actionID }),
              action.requiresValid == false || validationError(raw) == nil else { return nil }
        let draft = normalized(raw)
        var inputs: [[String: Any]] = []
        for b in blocks where b.kind.input && action.includeInputs != false {
            var field: [String: Any] = ["id": b.id, "label": b.label, "kind": b.kind.rawValue]
            switch b.kind {
            case .choices:
                let selected = (draft.selections[b.id] ?? []).compactMap { id -> [String: Any]? in
                    guard let o = b.options?.first(where: { $0.id == id }) else { return nil }
                    var item: [String: Any] = ["id": id, "label": o.label]
                    if let msg = draft.messages[b.id]?[id], !msg.isEmpty { item["message"] = msg }
                    if let window = InterfaceClock.windows(b, selection: draft.selections[b.id] ?? [])[id] {
                        item["estimated_window"] = window.label
                    }
                    return item
                }
                field["selected"] = selected
            case .text: field["value"] = draft.text[b.id] ?? ""
            case .number, .slider: field["value"] = numericValue(b, draft).map { $0 as Any } ?? NSNull()
            case .toggle: field["value"] = draft.flags[b.id] ?? false
            default: break
            }
            inputs.append(field)
        }
        let payload: [String: Any] = ["version": version, "interface": id, "title": title,
                                       "source_message": source.uuidString, "action_id": action.id, "action_label": action.label, "inputs": inputs]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted]),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return "ARAYÜZ GÖNDERİMİ · \(title)\n" + json
    }

    static func numberLabel(_ value: Double) -> String {
        String(format: "%.10g", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

/// Read-only representation of the user's submitted UI fields. The raw message is
/// retained for API context, export and copying. No event is re-executed.
struct InterfaceSubmissionSummary {
    let action: String
    let lines: [String]
    static func parse(_ text: String) -> Self? {
        guard text.hasPrefix("ARAYÜZ GÖNDERİMİ · "), text.utf8.count < 300_000,
              let newline = text.firstIndex(of: "\n"),
              let obj = try? JSONSerialization.jsonObject(with: Data(text[text.index(after: newline)...].utf8)) as? [String: Any],
              obj["version"] as? Int == 1,
              let action = obj["action_label"] as? String,
              let source = obj["source_message"] as? String, UUID(uuidString: source) != nil,
              let inputs = obj["inputs"] as? [[String: Any]] else { return nil }
        var lines: [String] = []
        for field in inputs {
            guard let label = field["label"] as? String, let kind = field["kind"] as? String else { continue }
            if kind == "choices", let selected = field["selected"] as? [[String: Any]] {
                for (index, option) in selected.enumerated() {
                    guard let name = option["label"] as? String else { continue }
                    var line = "\(index + 1). \(name)"
                    if let window = option["estimated_window"] as? String { line += " · " + window }
                    if let message = option["message"] as? String, !message.isEmpty { line += "\n" + message }
                    lines.append(line)
                }
            } else if let value = field["value"] as? String, !value.isEmpty {
                lines.append(label + ": " + value)
            } else if let value = field["value"] as? NSNumber {
                lines.append(label + ": " + (kind == "toggle" ? (value.boolValue ? "Evet" : "Hayır") : value.stringValue))
            }
        }
        return Self(action: action, lines: lines)
    }
}

struct InterfaceAction: Codable, Equatable, Identifiable {
    let id: String
    let label: String
    let requiresValid: Bool?
    let includeInputs: Bool?
    var valid: Bool { DynamicInterface.validID(id) && DynamicInterface.short(label, 80) }
}

enum InterfaceKind: String, Codable {
    case textDisplay = "text_display", metric, choices, text, number, slider, toggle, chart, table, formula
    var input: Bool {
        switch self {
        case .choices, .text, .number, .slider, .toggle: return true
        default: return false
        }
    }
}

struct InterfaceBlock: Codable, Equatable, Identifiable {
    let id: String
    let kind: InterfaceKind
    let label: String
    let detail: String?
    let tone: String?
    let value: Double?
    let min: Double?
    let max: Double?
    let step: Double?
    let unit: String?
    let required: Bool?
    let placeholder: String?
    let multiple: Bool?
    let ordered: Bool?
    let scheduleStart: String?
    let options: [InterfaceOption]?
    let chart: String?
    let series: [InterfaceSeries]?
    let headers: [String]?
    let rows: [[String]]?
    let expression: String?

    var valid: Bool {
        guard DynamicInterface.validID(id), DynamicInterface.short(label, 180),
              DynamicInterface.optional(detail, 5000), DynamicInterface.optional(unit, 80),
              DynamicInterface.optional(placeholder, 180),
              tone == nil || ["cyan", "green", "amber", "red", "purple", "blue", "gray", "pink"].contains(tone ?? "") else { return false }
        for n in [value, min, max, step].compactMap({ $0 }) where !DynamicInterface.finite(n) { return false }
        switch kind {
        case .textDisplay, .text, .toggle: return true
        case .metric:
            guard let value, let max else { return false }
            return max >= (min ?? 0) && value >= (min ?? 0) && value <= max
        case .number:
            let lo = min ?? -1e12, hi = max ?? 1e12
            return hi >= lo && (value == nil || (value! >= lo && value! <= hi))
        case .slider:
            guard let min, let max, let value, let step else { return false }
            return min < max && step > 0 && step >= 1e-9 && (max-min)/step <= 100_000 && value >= min && value <= max
        case .choices:
            guard let options, (1...40).contains(options.count),
                  Set(options.map(\.id)).count == options.count, options.allSatisfy(\.valid),
                  ordered != true || multiple == true else { return false }
            if let scheduleStart {
                return InterfaceClock.seconds(scheduleStart) != nil && ordered == true &&
                    options.allSatisfy { $0.durationMin != nil }
            }
            return true
        case .chart:
            guard let chart, ["line", "bar"].contains(chart), let series, (1...4).contains(series.count),
                  Set(series.map(\.label)).count == series.count, series.allSatisfy(\.valid) else { return false }
            // One common ordered x axis, no visually misleading misalignment.
            return series.dropFirst().allSatisfy { $0.points.map(\.label) == series[0].points.map(\.label) }
        case .table:
            guard let headers, (1...10).contains(headers.count), headers.allSatisfy({ DynamicInterface.short($0, 100) }),
                  let rows, rows.count <= 100 else { return false }
            return rows.allSatisfy { $0.count == headers.count && $0.allSatisfy { $0.count <= 500 } }
        case .formula: return expression != nil
        }
    }
}

struct InterfaceOption: Codable, Equatable, Identifiable {
    let id: String
    let label: String
    let detail: String?
    let note: String?
    let messagePrompt: String?
    let durationMin: Int?
    let durationMax: Int?
    let risk: String?
    let disabledReason: String?

    var valid: Bool {
        guard DynamicInterface.validID(id), DynamicInterface.short(label, 180),
              DynamicInterface.optional(detail, 2400), DynamicInterface.optional(note, 300),
              DynamicInterface.optional(messagePrompt, 160), DynamicInterface.optional(risk, 80),
              DynamicInterface.optional(disabledReason, 300) else { return false }
        if let min = durationMin {
            let max = durationMax ?? min
            return min >= 0 && max >= min && max <= 10080
        }
        return durationMax == nil
    }
}

struct InterfaceSeries: Codable, Equatable {
    let label: String
    let points: [InterfacePoint]
    var valid: Bool {
        DynamicInterface.short(label, 100) && (1...72).contains(points.count) &&
        Set(points.map(\.label)).count == points.count &&
        points.allSatisfy { DynamicInterface.short($0.label, 72) && DynamicInterface.finite($0.value) }
    }
}
struct InterfacePoint: Codable, Equatable {
    let label: String
    let value: Double
}

struct InterfaceDraft: Codable, Equatable {
    var selections: [String: [String]] = [:]
    var messages: [String: [String: String]] = [:]
    var text: [String: String] = [:]
    var numbers: [String: Double] = [:]
    var flags: [String: Bool] = [:]
}

enum InterfaceClock {
    static func seconds(_ clock: String) -> Int? {
        let chunks = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard chunks.count == 3, chunks.allSatisfy({ $0.count == 2 }),
              let h = Int(chunks[0]), let m = Int(chunks[1]), let s = Int(chunks[2]),
              (0...23).contains(h), (0...59).contains(m), (0...59).contains(s) else { return nil }
        return h*3600 + m*60 + s
    }
    static func display(_ seconds: Int) -> String {
        let day = seconds / 86400, t = seconds % 86400
        return (day > 0 ? "+\(day)g " : "") + String(format: "%02d:%02d:%02d", t/3600, t/60%60, t%60)
    }
    struct Window: Equatable {
        let earliestStart: Int
        let latestStart: Int
        let earliestEnd: Int
        let latestEnd: Int
        var label: String {
            let start = earliestStart == latestStart ? InterfaceClock.display(earliestStart) : "\(InterfaceClock.display(earliestStart))–\(InterfaceClock.display(latestStart))"
            let end = earliestEnd == latestEnd ? InterfaceClock.display(earliestEnd) : "\(InterfaceClock.display(earliestEnd))–\(InterfaceClock.display(latestEnd))"
            return "\(start) → \(end)"
        }
    }
    static func windows(_ b: InterfaceBlock, selection: [String]) -> [String: Window] {
        guard let start = b.scheduleStart.flatMap(seconds), let options = b.options else { return [:] }
        var result: [String: Window] = [:]
        // Unselected options are independent estimates using the anchor.
        for o in options {
            let lo = (o.durationMin ?? 0)*60, hi = (o.durationMax ?? o.durationMin ?? 0)*60
            result[o.id] = Window(earliestStart: start, latestStart: start, earliestEnd: start+lo, latestEnd: start+hi)
        }
        var lo = start, hi = start
        for id in selection {
            guard let o = options.first(where: { $0.id == id }) else { continue }
            let endLo = lo+(o.durationMin ?? 0)*60, endHi = hi+(o.durationMax ?? o.durationMin ?? 0)*60
            result[id] = Window(earliestStart: lo, latestStart: hi, earliestEnd: endLo, latestEnd: endHi)
            lo = endLo; hi = endHi
        }
        return result
    }
}

// Keep Markdown, normal code and invalid/truncated UI source readable. Never activate a partial block.
enum InterfaceSegment {
    case prose(String)
    case panel(DynamicInterface)
    case pending
}
enum InterfaceMessageParser {
    static func parse(_ message: String, streaming: Bool = false) -> [InterfaceSegment] {
        guard message.contains("```slayer-ui") else { return [.prose(message)] }
        let lines = message.components(separatedBy: "\n")
        var result: [InterfaceSegment] = [], prose: [String] = [], seen = Set<String>()
        var ordinaryFence: Character?, ordinaryLength = 0, i = 0
        func flush() {
            if !prose.isEmpty { result.append(.prose(prose.joined(separator: "\n"))); prose = [] }
        }
        while i < lines.count {
            let line = lines[i], trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let fence = ordinaryFence {
                prose.append(line)
                if trimmed.count >= ordinaryLength && trimmed.allSatisfy({ $0 == fence }) { ordinaryFence = nil }
                i += 1; continue
            }
            if trimmed == "```slayer-ui" {
                let start = i
                i += 1
                while i < lines.count && lines[i].trimmingCharacters(in: .whitespacesAndNewlines) != "```" { i += 1 }
                if i == lines.count {
                    if streaming { flush(); result.append(.pending) }
                    else { prose.append(contentsOf: lines[start..<i]) }
                    break
                }
                let raw = lines[(start+1)..<i].joined(separator: "\n")
                if seen.count < 4, let board = DynamicInterface.decode(raw), seen.insert(board.id).inserted {
                    flush(); result.append(.panel(board))
                } else { prose.append(contentsOf: lines[start...i]) }
                i += 1; continue
            }
            if let c = trimmed.first, c == "`" || c == "~" {
                let length = trimmed.prefix(while: { $0 == c }).count
                if length >= 3 { ordinaryFence = c; ordinaryLength = length }
            }
            prose.append(line); i += 1
        }
        flush()
        return result
    }
}

enum DynamicInterfaceProtocol {
    static let instructions = """
    ETKİLEŞİMLİ EKRAN: SLAYER AI, normal Markdown yanında yerel etkileşimli arayüz çizer. Seçim, eylem kuyruğu, diyalog, formlar, anket/quiz, sayısal hesaplayıcı, veri tabloları, grafik veya HUD yararlıysa gerçek arayüz kullan. Kullanıcı salt metin isterse normal Markdown. Görsel hiyerarşi: RPG'de önemli kurgusal sahneyi, karakter diyaloğunu ve sonucu normal anlatı olarak ver; ardından karakter HUD'ını ayrı salt okunur panelde metric bloklarıyla (HP yeşil, AP mavi, SP cyan, EN amber, XP mor, bilinen sayı/max), metrikleri art arda grupla. Yer/zaman, bilinen envanter, müttefikler/araştırma/görev bilgileri text_display veya table; bilinmeyen değeri UNKNOWN olarak metinde belirt. Sayıları düz paragrafta gereksiz tekrar etme. Eylem/diyalog paneli ayrı, seçimler, süreler, tek serbest eylem ve GM notu eksiksiz; hiçbir alanı süs uğruna çıkarma. Her sahne için anlamlı yeni bilgiye uygun renk, başlık ve gruplama; normal konuşmada gereksiz kart yok. Bilimsel/veri sohbetlerinde gerçek ölçüm varsa karşılaştırma tablosu/grafik, hesap varsa formula; görsel uydurma değer değil. Önce gerekli anlatıyı yaz, ardından ayrı satırlarda tam açılış/kapanış çitli ```slayer-ui JSON bloğu gönder. En çok 4 panel, panel başına 48 bileşen; alan ID'leri benzersiz ASCII harf ile başlayıp harf/rakam/_/- içersin. Geçerli JSON (yorum yok); sayı string değil. Aşağıdaki örnek sözleşmedir, yaşanmış olay değildir:
    ```slayer-ui
    {"version":1,"id":"decision","title":"Karar ekranı","subtitle":"Seç ve gönder","submitLabel":"Gönder","blocks":[
      {"id":"hp","kind":"metric","label":"HP","value":82,"max":100,"tone":"green"},
      {"id":"ops","kind":"choices","label":"İşlemler","multiple":true,"ordered":true,"scheduleStart":"13:19:40","options":[{"id":"A01","label":"Saha keşfi","detail":"Görev açıklaması","risk":"ORTA","durationMin":120,"durationMax":180,"messagePrompt":"Karaktere mesaj"},{"id":"A02","label":"Brifing","durationMin":5,"risk":"YOK"}]},
      {"id":"action","kind":"text","label":"Serbest eylem","placeholder":"Kendi sözlerinle yaz"},
      {"id":"a","kind":"slider","label":"Miktar","min":1,"max":100,"step":1,"value":10,"unit":"g"},
      {"id":"b","kind":"number","label":"Çarpan","value":2,"required":true},
      {"id":"calc","kind":"formula","label":"Sonuç","expression":"{a}*{b}","unit":"g"},
      {"id":"agree","kind":"toggle","label":"Seçenek"},
      {"id":"plot","kind":"chart","label":"Ölçümler","chart":"line","unit":"kg","series":[{"label":"Seri","points":[{"label":"Pzt","value":80},{"label":"Sal","value":82}]}]},
      {"id":"table","kind":"table","label":"Karşılaştırma","headers":["Ad","Değer"],"rows":[["A","10"],["B","20"]]},
      {"id":"info","kind":"text_display","label":"Bilgi","detail":"Gerekli not"}
    ]}
    ```
    Türler: text_display (label/detail), metric (value,max,min varsayılan 0; 0/0 mümkün), choices (multiple varsayılan false; ordered yalnız multiple=true, yukarı/aşağı sıralanabilir, required isteğe bağlı; her option id/label/detail/note/risk/durationMin/durationMax/messagePrompt/disabledReason; hiçbiri varsa bile önceden seçilmez. scheduleStart HH:MM:SS yalnız sıralı grup, her seçeneğe süre gir; uygulama bağımsız ve seçili tahmini saatleri hesaplar. Paralel işler ayrı grup, takvim/gerçek saat asistanın otoritesi), text (required/placeholder), number (min,max,value opsiyonel; boş başlangıç mümkün), slider (min,max,step,value zorunlu), toggle (başlangıç false), chart (line veya bar; 1–4 seri, aynı sıradaki benzersiz x etiketleri, en çok 72 nokta), table (en çok 10 sütun/100 satır), formula (yalnız number/slider ID'leri {id} biçiminde; + - * / ^, parantez, sqrt, abs, ln, log, exp, sin/cos/tan radyan, pi/e; yerel sayısal hesap, klinik veya dış sistem sonucu değil). tone: cyan,green,amber,red,purple,blue,gray,pink.
    İsteğe bağlı actions dizisi (en çok 6) panelde ayrı gerçek gönderim tuşları oluşturur: "actions":[{"id":"continue","label":"CONTINUE"},{"id":"end","label":"END DIALOGUE","requiresValid":false},{"id":"cancel","label":"İptal","requiresValid":false,"includeInputs":false}]. Varsayılan her action doğrulama yapar ve alanları gönderir; yalnız iptal/çıkış gibi doğru bağlamda doğrulamayı veya alan gönderimini kapat. action_id/action_label gönderim JSON'unda gelir. Bir panelde alternatif bağımsız düğmeler için actions kullan; ayrı form gerekmedikçe birden çok panel üretme. Tam UI verisini doğru kaynaktan oluştur; bilinmeyen ölçüm için sayı uydurma; normal metinle belirt. Bir iş akışında tüm gerekli girişleri tek panelde birleştir. Her gönderim uygulama tarafından kaynak mesaj UUID, panel ID, alan ID/etiketleri, açık seçili ID'ler (seçim sırası), yalnız seçili seçeneğin kullanıcı mesajı ve girilen değerlerden JSON kullanıcı mesajı olarak gelir. ARAYÜZ GÖNDERİMİ bir kullanıcı mesajıdır; boş/deseçili seçim eylem değildir. Sadece gerçek seçimi işle, aynı işlemi yeniden varsayma; ayrı izin gerektiren araçların onayından muaf tutmaz. UI çizimi, seçim, sürgü ve hesap tek başına araç çağırmaz, zaman/oyun/dış durum değiştirmez. Uygun olduğunda sıradaki paneli yeni cevapta üret. Kaydedilmiş/seçilmiş geçmiş ekranı yeni emir sayma. Ham HTML/JS veya çalışmayan düğme yazma. Arayüz kullanılamadığında açıklayıcı normal metin seçenekleri ver.
    """
}
