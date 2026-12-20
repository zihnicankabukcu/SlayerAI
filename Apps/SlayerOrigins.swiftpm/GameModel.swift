import SwiftUI
import UIKit
import Foundation
import UniformTypeIdentifiers
import CryptoKit
import SlayerKit
import Combine

// SLAYER ORIGINS — DOOM RPG motoru. Anlatıcı: bulut yapay zekâ (Claude / ChatGPT / Gemini), kurallar ve kayıt kodda.
// Replace ContentView.swift. Keep the existing MyApp.swift.

// MARK: - Portable campaign records
struct RPGChoice: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var minutes: Int
    var risk: String
    var person: String = ""
}
struct RPGNote: Codable, Identifiable {
    var id = UUID()
    var category: String
    var text: String
    var turn: Int
    var minute: Int
    // Exact input/output boundary for conversational replay; old saves decode without it.
    var sceneCommand: String? = nil
}
struct RPGDie: Codable, Identifiable {
    var id: Int
    var subject: String
    var threshold: Int? // nil = category roll, not success check
    var value: Int
    var minute: Int
    var targetActor: String? = nil
    var targetRoll: Int? = nil
    var result: String {
        guard let threshold else { return subject.hasPrefix("WORLD DAY") ? "WORLD CATEGORY" : "DISTRIBUTION" }
        if value <= 5 { return "CRITICAL FAILURE" }
        if value >= 96 { return "CRITICAL SUCCESS" }
        return value >= threshold ? "SUCCESS" : "FAILURE"
    }
}
struct RPGDraft: Codable, Equatable {
    var personal: [UUID] = []
    var parallel: [UUID] = []
    var dialogues: [String: String] = [:]
    var extraPerson = ""
    var extraMessage = ""
    var extraChannel = "AUTO"
    var extraDialogues: [String] = []
    var customOperation = ""
    var free = ""
    var gm = ""
    var freeMinutes = 1
    var finishBlock = false
    var check = false
    var threshold = 60
    var primary = "ATTACK"
    var target = ""
    var equipment = ""
    var intensity = "AUTO"
    var auxiliary: [String] = []
    var attackCount: Int? = nil
    var flowAction: String? = nil // optional for V1.0 save compatibility
    var contract: UUID? = nil     // yürütülecek sözleşme
    var counterContract: UUID? = nil
    var counterPercent: Int? = nil
    var counterMessage: String? = nil
}
struct RPGPending: Codable {
    var id = UUID()
    var command: String
    var minutes: Int
    var finishBlock: Bool
    var opening: Bool
    var gmOnly: Bool
    var dice: [RPGDie]
    var risk: String? = nil          // motorun kullandığı risk
    var skill: String? = nil         // kontrol edilen beceri
    var combatAction: String? = nil  // "ATTACK|hedef"
    var contractID: UUID? = nil
    var counterContractID: UUID? = nil
    var counterPercent: Int? = nil
    var dueRequests: [UUID]? = nil
    var attack: RPGAttackPlan? = nil
    var resources: RPGResources? = nil
    var jobs: [RPGIndependentJob]? = nil
    var initiatives: [RPGActorInitiative]? = nil
}
struct RPGReceipt: Codable {
    var id = UUID()
    var command: String
    var beforeMinute: Int
    var afterMinute: Int
    var beforeTurn: Int
    var afterTurn: Int
    var xpDelta: Int
    var hpDelta: Int
    var creditsDelta: Int
    var locationChanged: Bool
    var newNotes: Int
}
struct RPGState: Codable {
    var schema = 1
    var campaignID = UUID().uuidString
    var masterHash: String
    var revision = 0
    var turn = 1
    var completed = 0
    var minute = 420 // DAY 01, 07:00; calendar anchor 2149-12-17
    var round = 0
    var combat = false
    var opened = false
    // Player-facing discoveries are distinct from the simulation location/calendar.
    var revealedLocation: String? = nil
    var revealedDate: Bool? = nil
    var scenarioOpening: String? = nil
    var scenarioWorld: String? = nil
    var scenarioPlayer: String? = nil
    var rootGM: Bool? = nil // opt in at CLEAN START; legacy campaigns preserve their narrative route
    var location = "R-001 | Mars | Prometheus Prime | Elara'nın laboratuvarı"
    var xp = 0
    var hp = 100
    var credits = 0
    var personalKills = 0
    var teamKills = 0
    var skills = ["Kuvvet":65,"Dayanıklılık":65,"Çeviklik":55,"Vücut Kontrolü":65,"Kimya":80,"Fizik":55,"Matematik":60,"Biyoloji":30,"İrade":55,"Odaklanma":60,"Stres Kontrolü":45,"Ateşli Silahlar":5,"Yakın Muharebe":25,"Muharebe Yetkinliği":5,"Mühendislik":25,"Teknoloji":40,"Üretim":20,"İletişim":50,"Liderlik":25,"Diplomasi":20,"Argent":0,"Astral":0,"İlahi":0,"Şeytani":0]
    var skillXP: [String:Int] = [:]
    var inventory: [String:Int] = [:]
    var knownNPCs: [String] = []
    var hostiles: [String] = []
    var choices: [RPGChoice] = []
    var parallelChoices: [RPGChoice] = []
    var notes: [RPGNote] = [] // append-only social, operations, research, chronology etc.
    var dice: [RPGDie] = []
    var draft = RPGDraft()
    var pending: RPGPending?
    var scene = ""
    // Narrative-only pressures and current priorities; no mechanical outcomes.
    var scenePriorities: String? = nil
    var autonomousFlow: Bool? = nil // optional for V1.0 save compatibility
    var present: [String]? = nil // sahnedeki karakterler (kodeks dosyaları); eski kayıtlarla uyumlu
    var lastReceipt: RPGReceipt? = nil
    var contracts: [RPGContract]? = nil   // ekonomi: sözleşmeler (eski kayıtlarla uyumlu)
    var boardDay: Int? = nil
    var marketDay: Int? = nil
    var marketUsed: [String:Int]? = nil
    var contacts: [RPGContact]? = nil     // kime ulaşabildiği (yüz yüze / VEGA / telsiz)
    var requests: [RPGRequest]? = nil     // VEGA araştırmaları ve rezervasyonlar
    var checkpoint = ""
    // Optional fields preserve existing V1 saves.
    var enemyHealth: [String:Int]? = nil
    var statBank: RPGStatBank? = nil
    var criticalHealth: String? = nil
    var treatmentRounds: Int? = nil
    var treatmentActor: String? = nil
    var physiology: RPGPhysiology? = nil
    var jobs: [RPGIndependentJob]? = nil
    var worldEvents: [RPGWorldEvent]? = nil
    var sectors: [RPGSectorState]? = nil
    var actors: [RPGActorState]? = nil
    var witnessMemory: [RPGWitnessMemory]? = nil
    var protections: [String:RPGProtection]? = nil
    var loadout: RPGLoadout? = nil
    var energy: Int? = nil
    var halfRound: Bool? = nil
    var updated = Date()
    var level: Int {
        var l = 1
        while l < 1000 && xp >= Self.xpThreshold(l + 1) { l += 1 }
        return l
    }
    static func xpThreshold(_ level: Int) -> Int {
        let n = max(0, level - 1)
        return 100*n + 20*n*(n-1)
    }
    var maxHP: Int { Int(min(1_000_000_000, (100 * pow(1.04, Double(level-1))).rounded())) }
    var day: Int { minute / 1440 + 1 }
    var block: String {
        switch minute % 1440 {
        case 420..<720: return "MORNING"
        case 720..<1080: return "MIDDAY"
        case 1080..<1380: return "EVENING"
        default: return "NIGHT"
        }
    }
    static func time(_ minute: Int) -> String {
        String(format: "%02d:%02d", (minute % 1440)/60, minute % 60)
    }
    var date: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let anchor = cal.date(from: DateComponents(year:2149,month:12,day:17))!
        let date = cal.date(byAdding: .day, value:day-1, to:anchor)!
        let fmt = DateFormatter(); fmt.calendar = cal; fmt.timeZone = cal.timeZone
        fmt.locale = Locale(identifier:"tr_TR"); fmt.dateFormat = "dd.MM.yyyy"
        return fmt.string(from:date)
    }
    mutating func note(_ category:String,_ text:String) {
        notes.append(RPGNote(category:category,text:text,turn:turn,minute:minute))
    }
    func validate() throws {
        guard schema == 1, turn == completed+1, completed >= 0, revision >= 0,
              minute >= 420, minute <= 10_000_000, round >= 0, xp >= 0, xp <= 19_000_000, hp >= 0, hp <= maxHP,
              credits >= 0, personalKills >= 0, teamKills >= personalKills,
              inventory.values.allSatisfy({$0 > 0}),
              Set(dice.map(\.id)).count == dice.count,
              dice.enumerated().allSatisfy({$0.element.id == $0.offset+1 && (1...100).contains($0.element.value)})
        else { throw RPGError.message("Kayıt tutarsız. Üzerine yazılmadı.") }
    }
}
/// Mevcut kayıt, klasördeki (güncellenmiş) SAVE1 ile oluşturulmamış.
struct SaveMismatch: LocalizedError {
    var errorDescription: String? {"SAVE1 güncellenmiş: mevcut kayıt eski SAVE1 ile oluşturulmuş. Eski kaydı yedekleyip yeni SAVE1 ile başlayabilirsin; hiçbir şey silinmez."}
}
enum RPGError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let s): return s } }
}

// MARK: - Model-independent checks and clock
struct RPGEngine {
    static func isSlayer(_ name:String) -> Bool {
        let key=name.lowercased().filter { $0.isLetter || $0.isNumber }
        return key == "doomslayer" || key == "slayer" || key == "doomguy"
    }
    static func isOpeningSlayer(_ name:String, state:RPGState) -> Bool {
        state.turn == 1 && state.day == 1 && isSlayer(name)
    }
    static func visibleHostiles(_ state:RPGState) -> [String] {
        state.hostiles.filter { !isOpeningSlayer($0,state:state) }
    }
    static func category(_ x:Int) -> String {
        switch x {
        case 1...10: return "Büyük felaket"
        case 11...30: return "Büyük düşman saldırısı"
        case 31...55: return "Yerel çatışma / ciddi tehdit"
        case 56...65: return "Bağımsız operasyon / düşman hareketi"
        case 66...75: return "Keşif / bağlantı / uygun giriş"
        case 76...85: return "Müttefik kazanımı"
        case 86...95: return "Bilimsel veya teknolojik kazanım"
        default: return "Büyük stratejik başarı"
        }
    }
    static func prepare(state:RPGState, command:String, minutes:Int, finish:Bool, opening:Bool, gmOnly:Bool, check:Bool, threshold:Int) -> RPGPending {
        var rng = SystemRandomNumberGenerator()
        var rolls:[RPGDie] = []
        func roll(_ subject:String,_ threshold:Int?,_ minute:Int) {
            let value = Int.random(in:1...100,using:&rng)
            rolls.append(RPGDie(id:state.dice.count+rolls.count+1,subject:subject,threshold:threshold,value:value,minute:minute))
        }
        if check && !gmOnly && !opening { roll("Seçilen soyut RPG kontrolü",min(95,max(6,threshold)),state.minute) }
        let end = state.minute+minutes
        if !gmOnly {
            for day in (state.minute/1440)...(end/1440) {
                for hour in [7,12,18] {
                    let t = day*1440+hour*60
                    if (t > state.minute || (opening && t == state.minute)) && t <= end && !state.dice.contains(where: { $0.threshold == nil && $0.minute == t && $0.subject.hasPrefix("WORLD DAY") }) {
                        roll("WORLD DAY \(day+1) \(hour):00",nil,t)
                        let category=rolls.last?.value ?? 100
                        roll("WORLD SECTOR",nil,t)
                        if category<=55 {roll("WORLD LOSS",nil,t)}
                    }
                }
            }
        }
        return RPGPending(command:command,minutes:minutes,finishBlock:finish,opening:opening,gmOnly:gmOnly,dice:rolls)
    }
}

// MARK: - File integrity: immutable SAVE1 + one atomic rolling save
@MainActor final class RPGDisk {
    static let bookmarkKey = "slayer.doom.folder.v1"
    static let marker = Data("\n\n===== SLAYER AI CURRENT CAMPAIGN STATE JSON V1 =====\n".utf8)
    var folder: URL?
    var scopeURL: URL?
    var scoped = false
    var master = Data()
    var masterText = ""
    var version = ""
    var expected: Data?
    var saveURL: URL? { folder?.appendingPathComponent("DOOM RPG.txt",isDirectory:false) }
    static func hash(_ data:Data) -> String { SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined() }
    func close() {
        if scoped { scopeURL?.stopAccessingSecurityScopedResource() }
        folder=nil; scopeURL=nil; scoped=false; master=Data(); masterText=""; expected=nil
    }
    func restore() throws {
        guard let data=UserDefaults.standard.data(forKey:Self.bookmarkKey) else { return }
        var stale=false
        let url=try URL(resolvingBookmarkData:data,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        try select(url,remember:stale)
    }
    func select(_ url:URL, remember:Bool=true) throws {
        close()
        let accessing=url.startAccessingSecurityScopedResource()
        guard accessing else { throw RPGError.message("Klasör erişimi verilmedi. Dosyalar'dan yeniden seç.") }
        scopeURL=url; scoped=true
        do {
            if url.lastPathComponent.caseInsensitiveCompare("DOOM RPG") == .orderedSame {folder=url}
            else {
                let child=url.appendingPathComponent("DOOM RPG",isDirectory:true)
                try FileManager.default.createDirectory(at:child,withIntermediateDirectories:true)
                folder=child
            }
        } catch {close();throw error}
        if remember {
            do {
                let bookmark=try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
                UserDefaults.standard.set(bookmark,forKey:Self.bookmarkKey)
            } catch { UserDefaults.standard.removeObject(forKey:Self.bookmarkKey) }
        }
    }
    private func read(_ url:URL) throws -> Data {
        var coordinationError:NSError?
        var result:Result<Data,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(readingItemAt:url,options:[],error:&coordinationError) { u in
            result=Result { try Data(contentsOf:u) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw RPGError.message("Dosya okunamadı: \(url.lastPathComponent)") }
        return try result.get()
    }
    private func optionalRead(_ url:URL) throws -> Data? {
        do { return try read(url) }
        catch {
            let e=error as NSError
            if (e.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError,NSFileReadNoSuchFileError].contains(e.code)) || (e.domain == NSPOSIXErrorDomain && e.code == 2) { return nil }
            throw error
        }
    }
    func load() throws -> RPGState? {
        guard let folder, let saveURL else { throw RPGError.message("Önce DOOM RPG klasörünü seç.") }
        let source=folder.appendingPathComponent("SAVE1.txt",isDirectory:false)
        guard let data=try optionalRead(source), let text=String(data:data,encoding:.utf8), !text.isEmpty else {
            throw RPGError.message("Klasörde okunabilir UTF-8 SAVE1.txt yok.")
        }
        // Sürüm serbest: V11.0, V12.2 veya sonrası. Yalnızca dosyanın bu oyuna ait olduğu denetlenir.
        guard text.range(of:"SLAYER ORIGINS",options:.caseInsensitive) != nil else {
            throw RPGError.message("SAVE1.txt bir DOOM: SLAYER ORIGINS başlangıç dosyası gibi görünmüyor.")
        }
        master=data; masterText=text
        version=Self.version(in:text)
        guard let bytes=try optionalRead(saveURL) else { expected=nil; return nil }
        var prefix=data; prefix.append(Self.marker)
        guard bytes.starts(with:prefix) else { throw SaveMismatch() }
        var s=try JSONDecoder().decode(RPGState.self,from:Data(bytes.dropFirst(prefix.count)))
        s.statBank=RPGStatBank.parse(text)
        guard s.masterHash == Self.hash(data) else { throw SaveMismatch() }
        try s.validate()
        expected=bytes
        return s
    }
    static func version(in text:String)->String {
        let head=String(text.prefix(4000))
        guard let r=head.range(of:#"V\d+(\.\d+)*"#,options:.regularExpression) else {return ""}
        return String(head[r])
    }
    /// Eski kaydı silmeden yeniden adlandırır; yeni SAVE1 ile temiz başlangıç mümkün olur.
    func archiveSave() throws -> String {
        guard let folder, let saveURL else { throw RPGError.message("Klasör bağlı değil.") }
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="yyyyMMdd-HHmmss"
        let name="DOOM RPG yedek \(f.string(from:Date()))-\(UUID().uuidString.prefix(8)).txt"
        let target=folder.appendingPathComponent(name,isDirectory:false)
        var coordinationError:NSError?
        var result:Result<Void,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(writingItemAt:saveURL,options:.forMoving,writingItemAt:target,options:.forReplacing,error:&coordinationError) { from,to in
            result=Result { try FileManager.default.moveItem(at:from,to:to) }
        }
        if let coordinationError { throw coordinationError }
        try result?.get()
        expected=nil
        return name
    }
    func chainCheckpoint(_ s:RPGState) throws -> String {
        guard let folder, let saveURL else {throw RPGError.message("Klasör bağlı değil.")}
        guard s.pending==nil else {throw RPGError.message("Önce bekleyen kararı tamamla.")}
        let source=folder.appendingPathComponent("SAVE1.txt")
        guard try read(source)==master, try read(saveURL)==expected else {throw RPGError.message("Kayıt değişti; checkpoint oluşturulmadı.")}
        var previous=master
        var index=2
        let marker=Data("\n\n--- ORIGINS CHECKPOINT V1 ---\n".utf8)
        // Legacy root checkpoint files remain untouched. New campaigns use a separate chain.
        guard let id=UUID(uuidString:s.campaignID) else {throw RPGError.message("Kampanya kimliği geçersiz.")}
        let legacy=folder.appendingPathComponent("SAVE2.txt")
        let first=try optionalRead(legacy)
        let legacyMatches=first.flatMap{bytes in bytes.range(of:marker).flatMap{range in String(data:bytes[range.upperBound...],encoding:.utf8)?.components(separatedBy:"\n").first}}?.contains("campaign=\(s.campaignID)") == true
        let isolated=folder.appendingPathComponent("Kampanyalar",isDirectory:true).appendingPathComponent(id.uuidString,isDirectory:true)
        let checkpointFolder=legacyMatches ? folder : isolated
        try FileManager.default.createDirectory(at:checkpointFolder,withIntermediateDirectories:true)
        while let bytes=try optionalRead(checkpointFolder.appendingPathComponent("SAVE\(index).txt")) {
            guard let end=bytes.range(of:marker), let line=String(data:bytes[end.upperBound...],encoding:.utf8)?.components(separatedBy:"\n").first,
                  line.contains("campaign=\(s.campaignID)"), bytes.suffix(previous.count)==previous,
                  line.contains("previousSHA=\(Self.hash(previous))") else {
                throw RPGError.message("SAVE\(index) başka kampanya veya zincir biçimine ait. Üzerine yazılmadı.")
            }
            previous=bytes;index+=1
            guard index<10000 else {throw RPGError.message("Checkpoint sınırı.")}
        }
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let payload=try encoder.encode(s)
        var bytes=marker
        bytes.append(Data("campaign=\(s.campaignID) turn=\(s.completed) previousSHA=\(Self.hash(previous)) previousLength=\(previous.count) stateSHA=\(Self.hash(payload)) stateLength=\(payload.count)\n".utf8))
        bytes.append(payload)
        bytes.append(Data("\n--- PREVIOUS EXACT BYTES ---\n".utf8))
        bytes.append(previous)
        let url=checkpointFolder.appendingPathComponent("SAVE\(index).txt")
        try bytes.write(to:url,options:.withoutOverwriting)
        guard try read(url)==bytes else {throw RPGError.message("Checkpoint doğrulaması başarısız.")}
        return legacyMatches ? "SAVE\(index).txt" : "Kampanyalar/\(id.uuidString)/SAVE\(index).txt"
    }
    func write(_ s:RPGState) throws {
        guard let folder, let saveURL else { throw RPGError.message("Klasör bağlı değil.") }
        try s.validate()
        let source=folder.appendingPathComponent("SAVE1.txt",isDirectory:false)
        guard try read(source) == master, s.masterHash == Self.hash(master) else { throw RPGError.message("SAVE1 değişti. Yazma durduruldu.") }
        let enc=JSONEncoder(); enc.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        var bytes=master; bytes.append(Self.marker); bytes.append(try enc.encode(s))
        let prior=expected
        var coordinationError:NSError?
        var result:Result<Void,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(writingItemAt:saveURL,options:.forReplacing,error:&coordinationError) { u in
            result=Result {
                let current:Data?
                do { current=try Data(contentsOf:u) }
                catch {
                    let e=error as NSError
                    if (e.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError,NSFileReadNoSuchFileError].contains(e.code)) || (e.domain == NSPOSIXErrorDomain && e.code == 2) { current=nil }
                    else { throw error }
                }
                guard current == prior else { throw RPGError.message("Dosya başka yerde değiştirildi. Yeniden oku; üzerine yazılmadı.") }
                try bytes.write(to:u,options:.atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw RPGError.message("Kayıt koordinasyonu tamamlanamadı.") }
        try result.get()
        guard try read(saveURL) == bytes, try read(source) == master else { throw RPGError.message("Yazma sonrası doğrulama başarısız. Yeniden yükle.") }
        expected=bytes
    }
}

// MARK: - Model scene output (JSON proposals, not direct disk writes)
extension KeyedDecodingContainer {
    func lenientString(_ k:Key)->String {
        if let v=try? decode(String.self,forKey:k) {return v}
        if let v=try? decode(Int.self,forKey:k) {return String(v)}
        return ""
    }
    func lenientInt(_ k:Key)->Int {
        if let v=try? decode(Int.self,forKey:k) {return v}
        if let v=try? decode(Double.self,forKey:k) {return Int(v)}
        if let v=try? decode(String.self,forKey:k), let i=Int(v.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:"+",with:"")) {return i}
        return 0
    }
    func lenientBool(_ k:Key)->Bool {
        if let v=try? decode(Bool.self,forKey:k) {return v}
        if let v=try? decode(String.self,forKey:k) {return ["true","evet","yes","1"].contains(v.lowercased())}
        return false
    }
    func lenientArray<T:Decodable>(_ k:Key,_ type:T.Type)->[T] {(try? decode([T].self,forKey:k)) ?? []}
}
struct ModelChoice: Decodable {
    var title:String; var minutes:Int; var risk:String; var person:String
    init(title:String,minutes:Int,risk:String,person:String) {self.title=title;self.minutes=minutes;self.risk=risk;self.person=person}
    enum CodingKeys:String,CodingKey {case title,minutes,risk,person}
    init(from d:Decoder) throws {
        let c=try d.container(keyedBy:CodingKeys.self)
        title=c.lenientString(.title); minutes=c.lenientInt(.minutes); risk=c.lenientString(.risk); person=c.lenientString(.person)
    }
}
struct ModelNote: Decodable {
    var category:String; var text:String
    init(category:String,text:String) {self.category=category;self.text=text}
    enum CodingKeys:String,CodingKey {case category,text}
    init(from d:Decoder) throws {
        let c=try d.container(keyedBy:CodingKeys.self)
        category=c.lenientString(.category); text=c.lenientString(.text)
    }
}
struct ModelItem: Decodable {
    var name:String; var delta:Int
    init(name:String,delta:Int) {self.name=name;self.delta=delta}
    enum CodingKeys:String,CodingKey {case name,delta}
    init(from d:Decoder) throws {
        let c=try d.container(keyedBy:CodingKeys.self)
        name=c.lenientString(.name); delta=c.lenientInt(.delta)
    }
}
struct ModelScene: Decodable {
    var narrative:String
    var location:String
    var combatActive:Bool
    var hostiles:[String]
    var knownNPCs:[String]
    var choices:[ModelChoice]
    var parallel:[ModelChoice]
    var notes:[ModelNote]
    var items:[ModelItem]
    var xpGain:Int
    var hpDelta:Int
    var creditsDelta:Int
    var personalKills:Int
    var teamKills:Int
    var present:[String]
    var discoveredLocation: String? = nil
    var discoveredDate: Bool = false
    var memory:String
    var offers:[RPGContract]=[]
    var newContacts:[RPGContact]=[]
    var findings:[Int:String]=[:]
    var scenePriorities: String? = nil
    enum CodingKeys:String,CodingKey {case narrative,location,combatActive,hostiles,knownNPCs,choices,parallel,notes,items,xpGain,hpDelta,creditsDelta,personalKills,teamKills,present,memory}
    init(narrative:String) {
        self.narrative=narrative;location="";combatActive=false;hostiles=[];knownNPCs=[];choices=[];parallel=[];notes=[];items=[]
        xpGain=0;hpDelta=0;creditsDelta=0;personalKills=0;teamKills=0;present=[];memory=""
    }
    init(from d:Decoder) throws {
        let c=try d.container(keyedBy:CodingKeys.self)
        narrative=c.lenientString(.narrative); location=c.lenientString(.location); combatActive=c.lenientBool(.combatActive)
        hostiles=c.lenientArray(.hostiles,String.self); knownNPCs=c.lenientArray(.knownNPCs,String.self)
        choices=c.lenientArray(.choices,ModelChoice.self); parallel=c.lenientArray(.parallel,ModelChoice.self)
        notes=c.lenientArray(.notes,ModelNote.self); items=c.lenientArray(.items,ModelItem.self)
        xpGain=c.lenientInt(.xpGain); hpDelta=c.lenientInt(.hpDelta); creditsDelta=c.lenientInt(.creditsDelta)
        personalKills=c.lenientInt(.personalKills); teamKills=c.lenientInt(.teamKills)
        present=c.lenientArray(.present,String.self); memory=c.lenientString(.memory)
    }
    static let format = """
    Return ONLY one JSON object. No markdown, no text before or after. Keys and meaning:
    {"present": ["characters physically or audibly in the scene NOW"],
     "location": "current place",
     "combatActive": false,
     "hostiles": ["visible enemies, each once"],
     "choices": [{"title": "short concrete Turkish action the player could take next", "minutes": 5, "risk": "YOK|DÜŞÜK|ORTA|YÜKSEK|KRİTİK", "person": "character name or empty"}],
     "parallel": [],
     "notes": [{"category": "SOCIAL|OPERATION|RESEARCH|HOSTILE|WORLD|DECISION REQUIRED", "text": "short Turkish note"}],
     "memory": "one Turkish sentence: what happened in this scene",
     "items": [{"name": "item", "delta": 1}],
     "xpGain": 0, "hpDelta": 0, "creditsDelta": 0, "personalKills": 0, "teamKills": 0}
    Give 3-5 different choices that fit THIS situation. Numbers stay 0 unless the scene clearly shows it (e.g. the player was wounded, killed an enemy, picked up an item).
    """
    static func parse(_ raw:String) throws -> ModelScene {
        var t=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        t=t.replacingOccurrences(of:"```json",with:"").replacingOccurrences(of:"```",with:"")
        guard let a=t.firstIndex(of:"{"), let b=t.lastIndex(of:"}"), a<b else {throw RPGError.message("Model JSON sahne döndürmedi.")}
        let json=String(t[a...b])
        do {return try JSONDecoder().decode(ModelScene.self,from:Data(json.utf8))}
        catch {throw RPGError.message("Model sahne JSON'u çözülemedi.")}
    }
}

// MARK: - Persistent campaign controller
@MainActor final class RPGStore: ObservableObject {
    @Published var state:RPGState?
    @Published var status="DOOM RPG klasörünü bağla."
    @Published var busy=false
    @Published var linked=false
    @Published var canStart=false
    @Published var saveMismatch=false
    @Published var liveScene=""
    private var codex:RPGCodex?
    @Published var version=""
    private let disk=RPGDisk()
    let ai=GameAI.engine
    private let allowedCategories:Set<String>=["SOCIAL","NPC KNOWLEDGE","VOICE","RELATION","CUSTODY","RESEARCH","PRODUCTION","OPERATION","FACTION","SETTLEMENT","TRANSIT","HOSTILE","NEMESIS","MESSAGE","TRAINING","ARRIVAL","ECONOMY","SUPPORT","WORLD","RULE PROPOSAL","UNCERTAINTY","DECISION REQUIRED"]
    func restore() { do { try disk.restore(); if disk.folder != nil { linked=true; reload() } } catch { status=error.localizedDescription } }
    func connect(_ url:URL) { guard !busy else{return}; state=nil; do { try disk.select(url); linked=true; reload() } catch { linked=false;status=error.localizedDescription } }
    func reload() {
        guard !busy else{return}
        canStart=false;saveMismatch=false
        do { state=try disk.load(); canStart=state == nil; status=state == nil ? "SAVE1 \(disk.version) doğrulandı. Yeni kampanya başlatılabilir." : "DOOM RPG.txt okundu · kayıt \(state!.revision)" }
        catch { state=nil;saveMismatch=error is SaveMismatch;status=error.localizedDescription }
        version=disk.version
        if let folder=disk.folder, !disk.masterText.isEmpty {
            let c=RPGCodex(root:folder); c.ensureSeeded(master:disk.masterText); codex=c
        }
    }
    private func commit(_ candidate:RPGState) throws {
        var next=candidate; next.revision+=1; next.updated=Date()
        try disk.write(next); state=next; canStart=false
        status="DOOM RPG.txt doğrulandı · kayıt \(next.revision)"
    }
    func start() async {
        guard !busy else{return}
        do {
            guard try disk.load() == nil else { reload();return }
            var s=RPGState(masterHash:RPGDisk.hash(disk.master)); s.skillXP=Dictionary(uniqueKeysWithValues:s.skills.keys.map{($0,0)})
            s.statBank=RPGStatBank.parse(disk.masterText)
            codex?.ensureSeeded(master:disk.masterText)
            try codex?.archiveLegacyMemory()
            s.rootGM=Self.hasRootGM(disk.masterText)
            if s.rootGM != true {
                s.scenarioOpening=codex?.openingContext()
                s.scenarioWorld=codex?.text("Dunya.txt",limit:1800)
                s.scenarioPlayer=codex?.text("Oyuncu.txt",limit:1800)
            }
            s.autonomousFlow=true
            s.actors=RPGWorldLedger.seedActors(disk.masterText)
            s.sectors=RPGWorldLedger.seedSectors()
            s.note("WORLD","CLEAN START; R-000 geri dönüş yasak. DIVINITAS kilitli; ekipman henüz bulunmadı.")
            try commit(s)
            await execute(RPGDraft(),opening:true)
        } catch { status=error.localizedDescription }
    }
    func archiveAndRestart() {
        guard !busy, saveMismatch || state != nil else{return}
        do { let name=try disk.archiveSave(); reload(); if canStart {status="Eski kayıt \(name) olarak yedeklendi. SAVE1 \(version) ile yeni kampanya başlatılabilir."} }
        catch { status="Yedekleme başarısız; hiçbir dosya değişmedi. \(error.localizedDescription)" }
    }
    func criticalWait(requestAid:Bool=false) {
        guard !busy else {return}
        do {
            guard var s=try disk.load(),s.hp==0,s.criticalHealth=="DOWN",s.pending==nil,s.revision==state?.revision else {return}
            var patient=s.physiology ?? RPGPhysiology()
            if requestAid && s.treatmentActor==nil {
                let actor=(s.present ?? []).first{ name in
                    RPGLiving.contacts(s).contains{$0.name==name && $0.role=="MÜTTEFİK"}
                    && !["vega","red queen"].contains(RPGCodex.norm(name))
                }
                if let actor,let kit=RPGPhysiology.item(s.inventory,ids:["MED01","MED02"],aliases:["standart medkit","gelismis medkit"]) {
                    let decision=Int.random(in:1...100)
                    s.dice.append(RPGDie(id:s.dice.count+1,subject:"AID: "+actor,threshold:35,value:decision,minute:s.minute))
                    if decision>=35 {
                        RPGPhysiology.consume(kit,inventory:&s.inventory);s.treatmentActor=actor
                        s.note("WORLD","Müdahale başladı · "+actor+" · "+kit)
                    }
                }
            }
            let treatment=s.treatmentActor.map{(s.present ?? []).contains($0)} ?? false
            if !treatment {s.treatmentRounds=0;s.treatmentActor=nil}
            let roll=Int.random(in:1...100)
            let interval=s.combat ? (s.halfRound==true ? 1:0):30
            patient.advance(interval,combat:s.combat,damage:0);s.physiology=patient
            s.minute += s.combat ? (s.halfRound==true ? 1:0):30
            if s.combat {s.halfRound = !(s.halfRound ?? false);s.round+=1}
            s.dice.append(RPGDie(id:s.dice.count+1,subject:treatment ? "BLEED treated distribution (1...10 death)":"BLEED untreated distribution (1...35 death)",threshold:nil,value:roll,minute:s.minute))
            if roll<=(treatment ? 10:35) {s.criticalHealth="DEAD";s.combat=false;s.round=0;s.note("WORLD","PERMANENT DEATH · BLEED CHECK \(s.dice.count)");s.scene+="\n\nKan kaybı ölümcül oldu."}
            else {
                if treatment {s.treatmentRounds=(s.treatmentRounds ?? 0)+1}
                if (s.treatmentRounds ?? 0)>=2 {
                    s.criticalHealth="STABILIZED";s.note("WORLD","STABILIZED · HP0; ileri tıbbi yardım gerekiyor.")
                    s.scene+="\n\nKan kaybı kontrol altına alındı; hâlâ ayağa kalkamıyorsun."
                } else {s.note("WORLD","BLEED CHECK \(s.dice.count) · hayatta");s.scene+="\n\nKan kaybı sürüyor. Henüz hayattasın."}
            }
            try commit(s)
        } catch {status=error.localizedDescription}
    }
    func routine(_ action:String) {
        guard !busy else {return}
        do {
            guard var s=try disk.load(),s.opened,!s.combat,s.pending==nil,s.hp>0,s.revision==state?.revision else {throw RPGError.message("Rutin şu anda mümkün değil.")}
            let old=s
            let minutes=try RPGPhysiology.perform(action,state:&s)
            let pending=RPGEngine.prepare(state:old,command:"ROUTINE: "+action,minutes:minutes,finish:false,opening:false,gmOnly:false,check:false,threshold:0)
            s.minute+=minutes;s.dice+=pending.dice
            RPGWorldLedger.advance(&s,pending:pending)
            s.note("PHYSIOLOGY",action+" · "+String(minutes)+" dk")
            s.scene+="\n\n"+action+" tamamlandı."
            if s.block != old.block || s.day != old.day {s.completed+=1;s.turn=s.completed+1}
            RPGEconomy.refreshBoard(&s)
            try commit(s)
            if s.completed>old.completed && s.completed.isMultiple(of:10) {
                do {status="Rutin tamamlandı · "+(try disk.chainCheckpoint(s))+" doğrulandı."} catch {status="Rutin kayıtlı; checkpoint hatası: "+error.localizedDescription}
            }
        } catch {status=error.localizedDescription}
    }
    func manualCheckpoint() {
        guard !busy, let s=state else {return}
        do {let name=try disk.chainCheckpoint(s);status="\(name) yazıldı ve doğrulandı."}
        catch {status="Checkpoint oluşturulamadı: "+error.localizedDescription}
    }
    func saveDraft(_ draft:RPGDraft) {
        guard !busy else{return}
        do { guard var s=try disk.load(),s.pending == nil else {return}; guard s.campaignID == state?.campaignID, s.revision == state?.revision else {state=s;status="Diskte daha yeni kayıt var. Taslak uygulanmadı.";return}; s.draft=draft;try commit(s) }
        catch { status=error.localizedDescription }
    }
    func setFlow(_ enabled:Bool, draft:RPGDraft) {
        guard !busy else{return}
        do {
            guard var s=try disk.load(), s.pending == nil, !s.combat, s.hp>0 else {return}
            guard s.campaignID == state?.campaignID, s.revision == state?.revision else {state=s;status="Diskte daha yeni kayıt var. Tekrar seç.";return}
            var clean=draft
            clean.extraPerson=""; clean.extraChannel="AUTO"
            guard clean == RPGDraft() else {status="Önce mevcut taslağı yürüt veya CLEAR ile temizle. Gizli seçimler gönderilmedi.";return}
            s.autonomousFlow=enabled
            s.draft=RPGDraft()
            s.note("WORLD",enabled ? "GM AUTONOMOUS FLOW etkin (oyuncu iradesi korunur)." : "GM AUTONOMOUS FLOW kapalı.")
            try commit(s)
        } catch {status=error.localizedDescription}
    }
    func execute(_ draft:RPGDraft,opening:Bool=false) async {
        guard !busy else{return}
        do {
            guard var s=try disk.load() else {throw RPGError.message("Önce kampanya başlat.")}
            guard s.campaignID == state?.campaignID, s.revision == state?.revision else {state=s;status="Diskte değişen kayıt yeniden okundu. Eski karar uygulanmadı.";return}
            if s.pending != nil { await resolve(s);return }
            guard s.hp>0 else {throw RPGError.message(s.criticalHealth=="DOWN" ? "YERDE: kritik bekleme düğmesini kullan." : "PERMANENT DEATH — kampanya kapalı.")}
            guard ai.isReady else {throw RPGError.message(ai.readinessHint)}
            if s.actors == nil {s.actors=RPGWorldLedger.seedActors(disk.masterText); RPGWorldLedger.observeActors(&s)}
            let startScene=opening || !s.opened
            let flow=draft.flowAction ?? ""
            if !flow.isEmpty && (!draft.personal.isEmpty || !draft.parallel.isEmpty || !draft.free.isEmpty || !draft.customOperation.isEmpty || !draft.extraDialogues.isEmpty || draft.finishBlock) {throw RPGError.message("GM modu ile normal karar taslağı karıştı. CLEAR ile temizle; işlem yapılmadı.")}
            if !flow.isEmpty && !["SPEAK","CONTINUE","END"].contains(flow) {throw RPGError.message("Bilinmeyen diyalog komutu.")}
            let currentMessage=draft.extraMessage.trimmingCharacters(in:.whitespacesAndNewlines)
            if !currentMessage.isEmpty && draft.extraPerson.isEmpty && flow.isEmpty {throw RPGError.message("Mesajın alıcısını seç; metin korunuyor.")}
            let gmText=draft.gm.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            if !startScene && !s.combat && ["gm kontrol sende","gm yönet","gm kontrolü sende"].contains(gmText) && draft.personal.isEmpty && draft.parallel.isEmpty && draft.free.isEmpty && draft.extraDialogues.isEmpty && currentMessage.isEmpty && draft.customOperation.isEmpty && flow.isEmpty {
                var clean=draft;clean.gm="";setFlow(true,draft:clean);return
            }
            let p=s.choices.filter{draft.personal.contains($0.id)}
            let queued=draft.personal.compactMap { id in p.first{$0.id==id} }
            let ordered=Array(queued.prefix(1))
            let parallel=draft.parallel.compactMap{ id in s.parallelChoices.first{$0.id==id} }
            let gmOnly = !startScene && !draft.gm.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && ordered.isEmpty && parallel.isEmpty && draft.free.isEmpty && draft.extraDialogues.isEmpty && currentMessage.isEmpty && draft.customOperation.isEmpty && flow.isEmpty && !s.combat && draft.contract == nil && draft.counterContract == nil
            if s.combat && !startScene && !gmOnly && draft.primary == "ATTACK" && !RPGEngine.visibleHostiles(s).contains(draft.target) {throw RPGError.message("ATTACK için geçerli hedef seç.")}
            if s.combat && draft.primary == "SPECIAL ACTION" && draft.free.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {throw RPGError.message("SPECIAL ACTION açıklaması gerekli.")}
            if !startScene && !gmOnly && !s.combat && ordered.isEmpty && parallel.isEmpty && draft.free.isEmpty && draft.extraDialogues.isEmpty && currentMessage.isEmpty && draft.customOperation.isEmpty && flow.isEmpty && !draft.finishBlock && draft.contract == nil && draft.counterContract == nil {throw RPGError.message("Bir eylem, diyalog veya GM talimatı gir.")}
            var command=startScene ? "START GAME — kampanya açılış koşullarından özgün ilk sahneyi oluştur." : ""
            var duration=0
            for c in ordered { command += "\nPERSONAL: \(c.title) [\(c.minutes) dk] \(draft.dialogues[c.id.uuidString] ?? "")"; duration += c.minutes }
            var proposedJobs:[RPGIndependentJob]=[]
            for c in parallel {
                guard !c.person.isEmpty,RPGLiving.reachable(c.person,s) else {throw RPGError.message("Paralel iş için ulaşılabilir aktör gerekli.")}
                guard !(s.jobs ?? []).contains(where:{$0.actor==c.person && $0.status=="ACTIVE"}),!proposedJobs.contains(where:{$0.actor==c.person}) else {throw RPGError.message("Aktörün çakışan görevi var: "+c.person)}
                let disposition=Int.random(in:1...100)
                let result=Int.random(in:1...100)
                proposedJobs.append(RPGIndependentJob(actor:c.person,title:c.title,start:s.minute,due:s.minute+max(1,c.minutes),consent:disposition,result:result,status:disposition>=35 ? "ACTIVE":"DECLINED"))
            }
            for c in parallel { command += "\nPARALLEL REQUEST: \(c.title) / \(c.person) / \(c.minutes) dk / \(draft.dialogues[c.id.uuidString] ?? "")" }
            if !draft.customOperation.isEmpty {command += "\nCUSTOM PARALLEL: \(draft.customOperation)"}
            if !draft.free.isEmpty && ordered.isEmpty {
                let spoken = Self.isBriefSpeech(draft.free)
                command += spoken ? "\nDIALOGUE: SAHNE [sesli]: \(draft.free)" : "\nFREE ACTION: \(draft.free)"
                // Ordinary exchanges use the smallest available clock unit. Physical actions
                // and deliberate waits retain the player-selected duration.
                duration += spoken ? 1 : draft.freeMinutes
            }
            let contract=draft.contract.flatMap{id in s.contracts?.first{$0.id==id && $0.status=="ACCEPTED"}}
            if draft.contract != nil && contract == nil {throw RPGError.message("Sözleşme artık aktif değil.")}
            if let c=contract {command += "\nCONTRACT: \(c.employer) için \"\(c.title)\" görevini yürüt [\(c.code)]";duration += c.minutes}
            for d in draft.extraDialogues {command += "\nDIALOGUE: \(d.replacingOccurrences(of:"[AUTO]",with:""))"}
            if !currentMessage.isEmpty {
                let ch=draft.extraPerson.isEmpty ? "sesli" : (draft.extraChannel == "AUTO" ? RPGLiving.channel(for:draft.extraPerson,s) : draft.extraChannel)
                command += "\nDIALOGUE: \(draft.extraPerson.isEmpty ? "SAHNE" : draft.extraPerson) [\(ch)]: \(currentMessage)"
            }
            let counter=draft.counterContract.flatMap{id in s.contracts?.first{$0.id==id && $0.status=="OFFERED"}}
            if draft.counterContract != nil && counter == nil {throw RPGError.message("Teklif artık geçerli değil.")}
            if let c=counter {
                if c.negotiated {throw RPGError.message("Bu teklif için zaten karşı teklif verdin.")}
                let pct=min(25,max(5,draft.counterPercent ?? 10))
                let ch=RPGLiving.channel(for:c.employer,s)
                command += "\nCOUNTEROFFER: \(c.employer) [\(ch)]: \"\((draft.counterMessage ?? "").trimmingCharacters(in:.whitespacesAndNewlines))\" — oyuncu \"\(c.title)\" işi için ücretin yaklaşık %\(pct) artırılmasını istiyor."
                duration += 5
            }
            if ordered.isEmpty && draft.free.isEmpty && !s.combat && (!currentMessage.isEmpty || !draft.extraDialogues.isEmpty) { duration=max(duration,1) }
            if !flow.isEmpty {
                command += "\nGM FLOW: \(flow). Oyuncu adına söz yazma. END ise önce varsa yazılı son sözü eksiksiz işleyip NPC tepkisini anlat, sonra diyaloğu kapat; yeni soru döngüsü açma. CONTINUE ise oyuncu hiçbir kişisel eylem yapmaz; NPC kendi iradesiyle somut iş yapar, dünya bir dakika ilerler. SPEAK yalnızca verilen sözlerdir; NPC cevap verir ve kendi gündemini sürdürür."
                duration = flow == "CONTINUE" || !currentMessage.isEmpty ? 1 : 0
            }
            if draft.finishBlock && queued.count<=1 && (draft.free.isEmpty || ordered.isEmpty) && !s.combat && !gmOnly {command += "\nBLOCK END: close the completed decision block, without inventing player actions."}
            if !draft.gm.isEmpty {command += "\nGM ONLY: \(draft.gm)"}
            if s.combat {command += "\nABSTRACT COMBAT: \(draft.primary) | \(draft.target) | \(draft.equipment) | \(draft.intensity) | \(draft.auxiliary.joined(separator:", "))"; duration=s.halfRound == true ? 1 : 0}
            if duration==0 && !s.combat && !startScene && !gmOnly && flow.isEmpty && ordered.isEmpty && draft.extraDialogues.isEmpty && currentMessage.isEmpty {duration=5}
            guard duration <= 720 else {throw RPGError.message("12 saati aşan kişisel eylemleri böl; süre sessizce kısaltılmadı.")}
            duration=startScene || gmOnly ? 0 : max(0,duration)
            guard command.count<=1400 else {throw RPGError.message("Karar paketi 1400 karakterden uzun. Model kapasitesi için daha kısa paket kullan; hiçbir metin sessizce kesilmedi.")}
            s.draft=draft
            // Motor: risk, beceri ve eşik koddan; yapay zekâ sonucu belirlemez.
            let combatTurn=s.combat && flow.isEmpty && !startScene && !gmOnly
            let freeRisky=command.contains("FREE ACTION:") && ["saldir","vur","ates","kos","kac","firla","tirman","kir","tekme","disari cik","koridora","atla","zorla"].contains{RPGCodex.norm(draft.free).contains($0)}
            let contractTitle=draft.contract.flatMap{id in s.contracts?.first{$0.id==id}}
            let risk=combatTurn ? "ORTA" : ((ordered.map(\.risk)+(freeRisky ? ["ORTA"]:[])+(contractTitle.map{[$0.risk]} ?? [])).max{RPGRules.rank($0)<RPGRules.rank($1)} ?? "YOK")
            let skill=combatTurn ? (["ATTACK","FIRING RETREAT"].contains(draft.primary) ? "Ateşli Silahlar" : "Muharebe Yetkinliği") : RPGRules.skill(for:(ordered.map(\.title)+[draft.free]+(contractTitle.map{[$0.title]} ?? [])).joined(separator:" "))
            let counterPct=counter.map{_ in min(25,max(5,draft.counterPercent ?? 10))}
            let negoSkill=(s.skills["İletişim"] ?? 0) >= (s.skills["Diplomasi"] ?? 0) ? "İletişim" : "Diplomasi"
            let finalRisk=counterPct.map{RPGLiving.counterRisk($0)} ?? risk
            let finalSkill=counterPct != nil ? negoSkill : skill
            let needCheck=combatTurn || RPGRules.rank(finalRisk) >= 2 || contractTitle != nil || counterPct != nil
            var threshold=RPGRules.threshold(risk:finalRisk,skill:finalSkill,state:s)
            var attack: RPGAttackPlan? = nil
            var resources=RPGResources(loadout:s.loadout ?? RPGLoadout(),inventory:s.inventory)
            var strikes=1
            if combatTurn {
                if draft.auxiliary.contains(where:{RPGCodex.norm($0).contains("zirh")}) { RPGArmory.equipProtection(inventory:s.inventory,loadout:&resources.loadout) }
                if draft.primary=="DEFEND",let weapon=s.statBank?.weapon(draft.equipment),draft.auxiliary.contains("RELOAD") { _=RPGArmory.reload(weapon,resources:&resources) }
                if ["ATTACK","FIRING RETREAT"].contains(draft.primary) {
                    guard draft.equipment.isEmpty || (s.inventory[draft.equipment] ?? 0) > 0 else { throw RPGError.message("Ekipman envanterde yok.") }
                    guard RPGEngine.visibleHostiles(s).contains(draft.target) else { throw RPGError.message("Geçerli hedef seç.") }
                    if let bank=s.statBank, !bank.weapons.isEmpty {
                        guard let weapon=bank.weapon(draft.equipment) else {throw RPGError.message("Bu ekipman saldırı bankasında yok.")}
                        if draft.auxiliary.contains(where:{RPGCodex.norm($0).contains("reload") || RPGCodex.norm($0).contains("sarjor")}) {
                            _=RPGArmory.reload(weapon,resources:&resources)
                        }
                    }
                    attack = RPGCombatBalance.plan(draft.equipment, mode:draft.intensity, state:s)
                    if draft.intensity == "AUTO" {
                        let protection=RPGCombatBalance.protection(draft.target,state:s)
                        let hp=protection.hp
                        let plans = ["NORMAL","INTENSIVE","ULTRA"].map { RPGCombatBalance.plan(draft.equipment, mode:$0, state:s) }.filter { plan in
                            let loaded=resources.loadout.magazines[plan.weaponID ?? "",default:0]
                            let stock=plan.weaponID=="GR01" ? resources.inventory[draft.equipment,default:0] : loaded
                            return plan.energy <= (s.energy ?? 100) && (plan.cost ?? 0)<=stock
                        }
                        attack = plans.first(where: { plan in var trial=protection;trial.hit(plan.damage);return trial.hp==0 && hp>0 }) ?? plans.last
                    }
                    guard let selected = attack, selected.energy <= (s.energy ?? 100) else { throw RPGError.message("Bu saldırı için EN yetersiz.") }
                    let maxStrikes=RPGCombatBalance.capacity(s,skill:selected.skillName ?? "Ateşli Silahlar")
                    strikes=max(1,draft.attackCount ?? 1)
                    let retreatCost=draft.primary=="FIRING RETREAT" ? 3:0
                    guard strikes<=maxStrikes, selected.energy*strikes+retreatCost <= (s.energy ?? 100) else {throw RPGError.message("MULTI kapasite/EN yetersiz. Azami: \(maxStrikes).")}
                    let stock=selected.weaponID=="GR01" ? resources.inventory[draft.equipment,default:0] : resources.loadout.magazines[selected.weaponID ?? "",default:0]
                    guard (selected.cost ?? 0)*strikes <= stock else {throw RPGError.message("Kaynak yetersiz. RELOAD seç veya daha düşük yoğunluk kullan.")}
                    threshold = selected.threshold
                } else if draft.primary == "DEFEND" { threshold = 35 }
                else if draft.primary == "RETREAT" { threshold = 45; guard (s.energy ?? 100) >= 3 else { throw RPGError.message("Geri çekilmek için EN yetersiz.") } }
            }
            s.pending=RPGEngine.prepare(state:s,command:command,minutes:duration,finish:draft.finishBlock && queued.count<=1 && (draft.free.isEmpty || ordered.isEmpty),opening:startScene,gmOnly:gmOnly,check:needCheck,threshold:threshold)
            s.pending?.attack=attack
            s.pending?.jobs=proposedJobs
            if !combatTurn && !startScene && !gmOnly && duration>0 {
                let plans=RPGWorldLedger.initiatives(s, through: s.minute+duration)
                s.pending?.initiatives=plans
                if var prepared=s.pending {
                    for plan in plans {
                        prepared.dice.append(RPGDie(id:s.dice.count+prepared.dice.count+1,subject:"NPC INITIATIVE: "+plan.actorID,threshold:nil,value:plan.value,minute:s.minute))
                    }
                    s.pending=prepared
                }
            }
            if combatTurn {s.pending?.resources=resources}
            if combatTurn {
                var rng = SystemRandomNumberGenerator()
                var dice = s.pending?.dice ?? []
                let defence = draft.primary == "DEFEND" && dice.first(where: { $0.threshold != nil }).map { $0.result == "SUCCESS" || $0.result == "CRITICAL SUCCESS" } == true
                // Roll each hostile independently, before narrative. Insert before world ticks, then renumber.
                let world = dice.filter { $0.threshold == nil }
                dice.removeAll { $0.threshold == nil }
                if attack != nil, !dice.isEmpty {dice[0].subject="PLAYER: "+draft.target+" / "+(attack?.weaponID ?? draft.equipment)+" / "+(attack?.mode ?? draft.intensity)}
                if attack != nil && strikes>1 {
                    for _ in 1..<strikes {dice.append(RPGDie(id:0,subject:"MULTI",threshold:threshold,value:Int.random(in:1...100,using:&rng),minute:s.minute))}
                }
                if draft.primary=="FIRING RETREAT" {dice.append(RPGDie(id:0,subject:"RETREAT",threshold:45,value:Int.random(in:1...100,using:&rng),minute:s.minute))}
                let nearby=(s.actors ?? []).filter{a in
                    a.state=="ACTIVE" && (a.hp ?? 0)>0 && (s.present ?? []).contains(a.name) && a.location==s.location
                }.map(\.id).sorted()
                for name in RPGEngine.visibleHostiles(s) {
                    let enemy=s.statBank?.enemy(name)
                    for _ in 0..<(enemy?.capacity ?? 1) {
                        let targetRoll=Int.random(in:1...100,using:&rng)
                        let targetIndex=(targetRoll-1) % (nearby.count+1)
                        let targetActor=targetIndex==0 ? nil : nearby[targetIndex-1]
                        let modifier=targetActor == nil ? (defence ? 20:0) : 20 // unarmed NPC protects itself
                        dice.append(RPGDie(id:0,subject:"ENEMY: "+name,threshold:min(95,(enemy?.threshold ?? 65)+modifier),value:Int.random(in:1...100,using:&rng),minute:s.minute,targetActor:targetActor,targetRoll:targetRoll))
                    }
                }
                dice += world
                for i in dice.indices { dice[i].id = s.dice.count+i+1 }
                s.pending?.dice=dice
            }
            s.pending?.risk=finalRisk; s.pending?.skill=finalSkill
            if combatTurn {
                s.pending?.combatAction=draft.primary+"|"+draft.target
                if var prepared=s.pending {
                    let predicted=RPGRules.outcome(state:s,pending:prepared)
                    for actor in (s.actors ?? []).filter({$0.state=="DOWN" || predicted.actorHealth[$0.id]==0}) {
                        if (s.present ?? []).contains(actor.name) {
                            prepared.dice.append(RPGDie(id:s.dice.count+prepared.dice.count+1,subject:"NPC BLEED: "+actor.id,threshold:nil,value:Int.random(in:1...100),minute:s.minute))
                        }
                    }
                    s.pending=prepared
                }
            }
            s.pending?.contractID=contractTitle?.id
            s.pending?.counterContractID=counter?.id; s.pending?.counterPercent=counterPct
            // Bu eylemin süresi içinde sonuçlanan VEGA araştırmaları sahnede bildirilir.
            let until=s.minute+duration
            s.pending?.dueRequests=(s.requests ?? []).filter{$0.kind=="RESEARCH" && $0.status=="PENDING" && $0.dueMinute<=until}.map(\.id)
            // Persist before generation: interruption/retry cannot silently reroll.
            try commit(s)
            status="Karar kayıtlı · sahne ve sonuç üretiliyor…"
            if let committed=state {await resolve(committed)}
        } catch {status=error.localizedDescription}
    }
    private func resolve(_ s:RPGState) async {
        guard let pending=s.pending else{return}
        guard ai.isReady else {status=ai.readinessHint+" Bekleyen karar ve zarlar kayıtlı.";return}
        busy=true;defer{busy=false}
        do {
            let answer=try await generateTurn(s,pending)
            var next=s
            let rendered=answer.narrative.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !rendered.isEmpty else {throw RPGError.message("Model boş sahne döndürdü. Bekleyen karar korunuyor.")}
            if !pending.opening && !pending.gmOnly && rendered == s.scene.trimmingCharacters(in:.whitespacesAndNewlines) {
                throw RPGError.message("Model önceki sahneyi aynen tekrarladı. İşlem uygulanmadı; aynı kayıt ve zarlarla yeniden deneyebilirsin.")
            }
            if pending.gmOnly {
                next.note("RULE PROPOSAL",pending.command+"\n"+answer.narrative)
                next.scene=answer.narrative
            } else {
                guard (!pending.opening || (answer.xpGain == 0 && answer.hpDelta == 0 && answer.creditsDelta == 0 && answer.personalKills == 0 && answer.teamKills == 0 && answer.items.allSatisfy{$0.delta == 0})),
                      (0...100000).contains(answer.xpGain), (-next.hp...0).contains(min(0,answer.hpDelta)), absBound(answer.hpDelta,max(100,next.maxHP)), absBound(answer.creditsDelta,100000), answer.creditsDelta >= -next.credits,
                      (0...100).contains(answer.personalKills), (answer.personalKills...100).contains(answer.teamKills) else {throw RPGError.message("Modelin sayı önerileri geçersiz. Kayıt ilerletilmedi.")}
                next.minute += pending.minutes
                var phys=next.physiology ?? RPGPhysiology()
                phys.advance(pending.minutes,combat:s.combat,damage:answer.hpDelta)
                next.physiology=phys
                next.xp += answer.xpGain
                next.hp=min(next.maxHP,max(0,next.hp+answer.hpDelta))
                next.credits += answer.creditsDelta
                next.personalKills += answer.personalKills; next.teamKills += answer.teamKills
                next.dice.append(contentsOf:pending.dice)
                if let sk=pending.skill, pending.dice.contains(where:{$0.threshold != nil}) {RPGRules.gainSkill(sk,amount:answer.personalKills > 0 ? 2 : 1,state:&next)}
                if pending.combatAction != nil {
                    let outcome=RPGRules.outcome(state:s,pending:pending)
                    if let res=outcome.resources {next.loadout=res.loadout;next.inventory=res.inventory}
                    if var actors=next.actors {
                        for i in actors.indices {
                            if let hp=outcome.actorHealth[actors[i].id] {
                                actors[i].hp=hp
                                actors[i].activity=hp==0 ? "YERDE · tıbbi yardım gerekli" : "Kendini savunuyor"
                                if hp==0 {actors[i].state="DOWN"}
                            }
                            if outcome.actorDeaths.contains(actors[i].id) {
                                actors[i].state="DEAD"; actors[i].activity="PERMANENT DEATH"
                                next.note("WORLD","Doğrulanmış NPC ölümü · "+actors[i].name)
                            }
                        }
                        next.actors=actors
                    }
                    if let prot=outcome.targetProtection,let target=pending.combatAction?.components(separatedBy:"|").dropFirst().first {next.protections=(next.protections ?? [:]);next.protections?[target]=prot}
                    next.energy=min(100,max(0,(s.energy ?? 100)-outcome.energyCost))
                    next.halfRound = !(s.halfRound ?? false)
                    if let hp=outcome.targetHP, let target=pending.combatAction?.components(separatedBy:"|").dropFirst().first {
                        var health=next.enemyHealth ?? [:]
                        health[target]=hp
                        next.enemyHealth=health
                    }
                }
                RPGWorldLedger.advance(&next,pending:pending)
                for die in pending.dice where die.threshold==nil && die.subject.hasPrefix("WORLD DAY") {next.note("GM LOG","CHECK \(die.id): \(die.subject) / \(die.value) / \(RPGEngine.category(die.value))")}
                for item in answer.items.prefix(20) {
                    let name=item.name.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !name.isEmpty,name.count<=100,absBound(item.delta,1000), (next.inventory[name] ?? 0)+item.delta>=0 else {throw RPGError.message("Envanter önerisi geçersiz: \(name)")}
                    let new=(next.inventory[name] ?? 0)+item.delta
                    if new==0 {next.inventory.removeValue(forKey:name)} else {next.inventory[name]=new}
                    if item.delta != 0 {next.note("ECONOMY","\(name): \(item.delta > 0 ? "+":"")\(item.delta)")}
                }
                let forbidden=["observer","mimic","mass effect","tekken"]
                let late=["dante","vergil","trish","kratos","mimir","guts","casca","schierke","skull knight"]
                func validName(_ name:String)->Bool {
                    let l=name.lowercased();return !name.isEmpty && name.count<=100 && !forbidden.contains(where:{l.contains($0)}) && (s.turn>=200 || !late.contains(where:{l.contains($0)}))
                }
                for name in (pending.opening ? [] : Array(answer.knownNPCs.prefix(20))) where validName(name) && !next.knownNPCs.contains(name) {next.knownNPCs.append(name)}
                var seenHostiles=Set<String>()
                next.hostiles=answer.hostiles.map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{validName($0) && !RPGEngine.isOpeningSlayer($0,state:s) && seenHostiles.insert($0).inserted}.prefix(20).map{$0}
                if pending.combatAction == nil {
                    var health=next.enemyHealth ?? [:]
                    for name in next.hostiles where health[name] == nil || health[name] == 0 { health[name]=next.statBank?.enemy(name)?.hp ?? RPGCombatBalance.health(name);next.protections?.removeValue(forKey:name) }
                    next.enemyHealth=health
                }
                if pending.opening {
                    // Opening constitution guarantees observation, not allegiance.
                    for name in Self.openingCast where !next.knownNPCs.contains(where:{$0.localizedCaseInsensitiveContains(name)}) {next.knownNPCs.append(name)}
                } else if s.turn == 1 && s.day == 1 && s.hostiles.contains(where:RPGEngine.isSlayer) {
                    next.note("UNCERTAINTY","V1.0 açılışındaki Slayer düşman sınıflandırması kaldırıldı; ittifak varsayılmadı.")
                }
                let retreat=pending.combatAction.map { $0.hasPrefix("RETREAT") || $0.hasPrefix("FIRING RETREAT") } == true && RPGRules.outcome(state:s,pending:pending).success
                if (!s.combat || retreat) && !answer.location.isEmpty && !answer.location.contains("R-000") {next.location=String(answer.location.prefix(250))}
                for note in (pending.opening ? [] : Array(answer.notes.prefix(25))) {
                    let category=note.category.uppercased()
                    next.note(allowedCategories.contains(category) ? category:"UNCERTAINTY",String(note.text.prefix(1200)))
                }
                func choice(_ c:ModelChoice)->RPGChoice {RPGChoice(title:String(c.title.prefix(180)),minutes:min(720,max(0,c.minutes)),risk:["YOK","DÜŞÜK","ORTA","YÜKSEK","KRİTİK"].contains(c.risk.uppercased()) ? c.risk.uppercased():"TAHMİNİ",person:next.knownNPCs.contains(c.person) ? c.person:"")}
                next.choices=answer.choices.prefix(6).filter{!$0.title.isEmpty}.map(choice)
                next.parallelChoices=answer.parallel.prefix(4).filter{next.knownNPCs.contains($0.person) && !$0.title.isEmpty}.map(choice)
                next.scene=answer.narrative
                if let priorities=answer.scenePriorities {next.scenePriorities=priorities}
                next.present=Array((codex?.canonical(answer.present) ?? answer.present).filter{name in validName(name) && !(next.actors ?? []).contains(where:{$0.name==name && $0.state=="DEAD"})}.prefix(8))
                if pending.opening {
                    // Internal starting location is kept; player-visible location is discovery-gated.
                    next.hostiles=[]
                    // Fresh options derive from the actual opening, never a fixed script.
                    next.parallelChoices=[]
                    next.present=Self.openingCast
                } else if !answer.memory.isEmpty {
                    next.note("SUMMARY","DAY \(next.day) \(RPGState.time(s.minute)) · "+String(answer.memory.prefix(300)))
                }
                if answer.notes.contains(where:{$0.category.uppercased() == "DECISION REQUIRED"}) || answer.combatActive {next.autonomousFlow=false}
                if next.location != s.location {
                    // A known previous room cannot remain the current room after a move.
                    if let discovered=answer.discoveredLocation, !discovered.isEmpty,
                       RPGCodex.norm(discovered) != RPGCodex.norm(s.revealedLocation ?? s.location) {
                        next.revealedLocation=String(discovered.prefix(180))
                    } else {
                        next.revealedLocation=nil
                    }
                } else if let discovered=answer.discoveredLocation, !discovered.isEmpty {
                    next.revealedLocation=String(discovered.prefix(180))
                }
                if answer.discoveredDate {next.revealedDate=true}
                next.opened=true
                next.combat = pending.opening ? false : !next.hostiles.isEmpty
                next.round=next.combat ? (s.combat ? s.round+1:1):0
                next.notes.append(RPGNote(category:"CHRONICLE",text:pending.command+"\n"+next.scene,turn:next.turn,minute:next.minute,sceneCommand:pending.command))
                next.note("MECHANICS","XP +\(answer.xpGain); HP \(answer.hpDelta); CR \(answer.creditsDelta); personal/team kill +\(answer.personalKills)/\(answer.teamKills). Motor sonucu; envanter ve sahne önerileri ayrıca denetlendi.")
                if !pending.opening && !s.combat && !next.combat && (pending.finishBlock || s.block != next.block || s.day != next.day) {
                    next.completed+=1;next.turn=next.completed+1
                    if next.completed.isMultiple(of:10) {next.checkpoint="TURN \(next.completed) · DAY \(next.day) \(RPGState.time(next.minute))";next.note("CHECKPOINT",next.checkpoint)}
                }
                if next.hp==0 {next.criticalHealth="DOWN";next.note("WORLD","YERDE · kan kaybı riski. Kalıcı ölüm henüz gerçekleşmedi.");next.choices=[];next.parallelChoices=[]}
            }
            if !pending.opening && !pending.gmOnly && !answer.memory.isEmpty {
                let witnesses=(s.present ?? []).filter{(next.present ?? []).contains($0)}
                let dialogue=pending.command.components(separatedBy:.newlines).filter{$0.hasPrefix("DIALOGUE:")}.joined(separator:"\n")
                let record=dialogue.isEmpty ? answer.memory : answer.memory+" | "+dialogue
                next.witnessMemory=(next.witnessMemory ?? [])+witnesses.map{RPGWitnessMemory(actor:$0,minute:next.minute,text:record)}
            }
            next.lastReceipt=RPGReceipt(command:pending.command,beforeMinute:s.minute,afterMinute:next.minute,beforeTurn:s.turn,afterTurn:next.turn,xpDelta:next.xp-s.xp,hpDelta:next.hp-s.hp,creditsDelta:next.credits-s.credits,locationChanged:next.location != s.location,newNotes:next.notes.count-s.notes.count)
            if !pending.opening && !pending.gmOnly {
                var list=next.contracts ?? []
                RPGLiving.ensure(&next)
                var people=next.contacts ?? []
                for o in answer.offers.prefix(2) where !list.contains(where:{$0.title==o.title && $0.status=="OFFERED"}) {
                    list.append(o); next.note("ECONOMY","Teklif · \(o.employer) · \(o.title) · \(o.code) · \(o.reward) CR")
                    if !people.contains(where:{$0.name==o.employer}) {people.append(RPGContact(name:o.employer,role:"İŞVEREN",channel:"VEGA",sinceDay:next.day))}
                }
                for c in answer.newContacts where !people.contains(where:{$0.name.lowercased()==c.name.lowercased()}) {
                    people.append(c); next.note("SOCIAL","Yeni temas · \(c.name) · \(c.role.lowercased()) · \(c.channel)")
                }
                next.contacts=Array(people.prefix(40))
                let o=RPGRules.outcome(state:s,pending:pending)
                if let cid=pending.contractID, let i=list.firstIndex(where:{$0.id==cid}) {
                    let before=list[i].progress ?? 0
                    let after=min(100,max(0,before+RPGLiving.progressDelta(success:o.success,critical:o.critical)))
                    list[i].progress=after
                    if after>=100 {list[i].status="COMPLETED";next.note("ECONOMY","Sözleşme tamamlandı · \(list[i].employer) ödedi · \(list[i].title) · +\(list[i].reward) CR")}
                    else {next.note("OPERATION","Görev ilerleyişi · \(list[i].title) · %\(before) → %\(after)")}
                }
                if let cid=pending.counterContractID, let i=list.firstIndex(where:{$0.id==cid}) {
                    let pct=pending.counterPercent ?? 10, old=list[i].reward
                    list[i].negotiated=true
                    if o.success {list[i].reward=Int((Double(old)*(1+Double(pct)/100)).rounded(.toNearestOrAwayFromZero))}
                    else if o.critical {list[i].status="REJECTED"}
                    next.note("ECONOMY","Karşı teklif %\(pct) · \(list[i].employer) · "+(o.success ? "kabul · \(old) → \(list[i].reward) CR" : o.critical ? "teklif geri çekildi" : "ret · \(old) CR"))
                }
                next.contracts=list
                if var reqs=next.requests {
                    for (n,id) in (pending.dueRequests ?? []).enumerated() {
                        guard let i=reqs.firstIndex(where:{$0.id==id && $0.status=="PENDING"}) else {continue}
                        let ok=RPGLiving.researchSucceeded(reqs[i])
                        reqs[i].status=ok ? "DONE":"FAILED"
                        reqs[i].result=answer.findings[n+1] ?? (ok ? "VEGA bulguyu bildirdi (ayrıntı sahnede)." : "VEGA bir sonuç bulamadı.")
                        next.note("MESSAGE","VEGA bildirimi · \(reqs[i].text) · \(reqs[i].result)")
                    }
                    next.requests=reqs
                }
            }
            if !pending.gmOnly {
                if next.actors == nil {next.actors=RPGWorldLedger.seedActors(disk.masterText)}
                RPGWorldLedger.observeActors(&next)
            }
            RPGEconomy.refreshBoard(&next)
            next.pending=nil;next.draft=RPGDraft()
            if !pending.opening && !pending.gmOnly && pending.combatAction==nil && !s.draft.personal.isEmpty {
                let remaining=Array(s.draft.personal.dropFirst())
                let retained=s.choices.filter{remaining.contains($0.id)}
                next.choices=retained+next.choices
                next.draft.personal=remaining
                next.draft.free=s.draft.free;next.draft.freeMinutes=s.draft.freeMinutes
                for id in remaining {next.draft.dialogues[id.uuidString]=s.draft.dialogues[id.uuidString]}
                if !remaining.isEmpty || !next.draft.free.isEmpty {next.note("OPERATION","Kuyruk duraklatıldı; kalan eylemler yeniden onay bekliyor.")}
            }
            if s.draft.flowAction == "SPEAK" && next.autonomousFlow == true {next.draft.extraPerson=s.draft.extraPerson;next.draft.extraChannel=s.draft.extraChannel}
            try commit(next)
            var checkpointResult=""
            if next.completed>s.completed && next.completed.isMultiple(of:10),next.hp>0 {
                do {checkpointResult=" · "+(try disk.chainCheckpoint(next))+" doğrulandı"} catch {checkpointResult=" · CHECKPOINT HATASI: "+error.localizedDescription}
            }
            if !pending.opening && !pending.gmOnly && !answer.memory.isEmpty {
                let witnesses=(s.present ?? []).filter { (next.present ?? []).contains($0) }
                codex?.remember(witnesses,"TURN \(s.turn) · DAY \(s.day) \(RPGState.time(s.minute)) · "+answer.memory,campaign:next.campaignID)
            }
            liveScene=""
            status="İşlem tamamlandı · kayıt \(next.revision) · TURN \(next.turn) · \(RPGState.time(next.minute))"+checkpointResult
        } catch {liveScene="";status="İşlem tamamlanmadı; bekleyen karar korunuyor. \(error.localizedDescription)"}
    }
    private func absBound(_ x:Int,_ limit:Int)->Bool {x >= -limit && x <= limit}
    // MARK: Ekonomi eylemleri (yapay zekâ çağrısı yok; anında motor işlemi)
    func economy(_ change:(inout RPGState) throws -> String) {
        guard !busy, var s=state else {return}
        guard s.pending == nil else {status="Bekleyen bir karar var; önce onu tamamla.";return}
        do { RPGEconomy.refreshBoard(&s); RPGLiving.ensure(&s); let msg=try change(&s); try commit(s); status=msg } catch {status=error.localizedDescription}
    }
    func ensureBoard() {
        guard let s=state, s.opened, s.pending == nil, s.contacts == nil || (s.contracts ?? []).contains(where:{$0.source=="BOARD" && $0.status=="OFFERED"}) else {return}
        economy { _ in "Temaslar ve teklifler güncellendi." }
    }
    func counterOffer(_ id:UUID,percent:Int,message:String) async {
        var d=RPGDraft(); d.counterContract=id; d.counterPercent=percent; d.counterMessage=message
        await execute(d)
    }
    func runContract(_ id:UUID) async {
        var d=RPGDraft(); d.contract=id
        await execute(d)
    }
    // MARK: Anlatı hattı — model yalnızca anlatır; kurallar, zar, saat ve kayıt koddadır.
    static let openingCast=["Elara Voss","VEGA","Red Queen"]
    // SAVE1 is the sole narrative constitution in new compact-master campaigns.
    // Keep the original bytes in RPGDisk; this only selects text for the GM request.
    nonisolated static func rootSections(_ master:String)->[(id:String, body:String)] {
        var result:[(id:String, body:String)]=[]
        var id=""
        var lines:[String]=[]
        for line in master.components(separatedBy:"\n") {
            if line.range(of:#"^\[[A-Z0-9]+\] "#,options:.regularExpression) != nil,
               let end=line.firstIndex(of:"]") {
                if !lines.isEmpty {result.append((id,lines.joined(separator:"\n")))}
                id=String(line[line.index(after:line.startIndex)..<end])
                lines=[]
            }
            lines.append(line)
        }
        if !lines.isEmpty {result.append((id,lines.joined(separator:"\n")))}
        return result
    }
    nonisolated static func hasRootGM(_ master:String)->Bool {
        let ids=Set(rootSections(master).map(\.id))
        return Set(["0","A","B","C","C1","C2","D","L"]).isSubset(of:ids)
    }
    nonisolated static func rootGMContext(_ master:String,opening:Bool,cast:[String],command:String,combat:Bool)->String {
        if opening {return master}
        // Preserve original prose of relevant sections, not a second authored synopsis.
        // Only the currently relevant personality rows travel; the common C2 rules remain.
        let names=Set(cast.map{RPGCodex.norm(RPGCodex.fileName($0))})
        let text=RPGCodex.norm(command)
        var ids: Set<String> = ["","0","A","B","C","C1","C2","D"]
        if names.contains("vega") || names.contains("red queen") || names.contains("kızıl kraliçe") {ids.insert("D1")}
        // A discovered room label may omit the planet. Keep R001's ongoing catastrophe
        // as GM background rather than dropping it when a room name changes.
        ids.insert("D3")
        if combat {ids.insert("D2");ids.insert("G3")}
        if ["muzik","telefon","sarki","rammstein","playlist"].contains(where:{text.contains($0)}) {ids.insert("B1")}
        if ["market","contract","sozlesme","alisveris","arastir","gorev"].contains(where:{text.contains($0)}) {ids.insert("H")}
        return rootSections(master).compactMap { part -> String? in
            if part.id=="J" {
                // Native UI owns layout, but the dialogue-interrupt contract is narrative.
                let dialogue=part.body.components(separatedBy:"\n").filter{$0.hasPrefix("DIALOGUE CONTRACT")}.joined(separator:"\n")
                return dialogue.isEmpty ? nil : dialogue
            }
            guard ids.contains(part.id) else {return nil}
            guard part.id=="C2" else {return part.body}
            return part.body.components(separatedBy:"\n").filter { line in
                guard line.range(of:#"^(N\d{3}|OPT\d{2}) \| "#,options:.regularExpression) != nil else {return true}
                let fields=line.components(separatedBy:" | ")
                guard fields.count>=2 else {return false}
                return names.contains(RPGCodex.norm(RPGCodex.fileName(fields[1])))
            }.joined(separator:"\n")
        }.joined(separator:"\n\n")
    }
    private static func diceText(_ d:RPGDie)->String {
        guard d.threshold != nil else {return "Dünya olayı eğilimi (\(d.subject)): \(RPGEngine.category(d.value))"}
        let r=["CRITICAL FAILURE":"KRİTİK BAŞARISIZLIK","CRITICAL SUCCESS":"KRİTİK BAŞARI","SUCCESS":"BAŞARI","FAILURE":"BAŞARISIZLIK"][d.result] ?? d.result
        return "\(d.subject): \(r)"
    }
    private func generateTurn(_ s:RPGState,_ p:RPGPending) async throws -> ModelScene {
        guard let codex else {throw RPGError.message("Kodeks hazır değil. DOOM RPG klasörünü yeniden seç.")}
        let mentioned=codex.characters().filter{c in
            let t=" "+RPGCodex.norm(p.command).map{$0.isLetter || $0.isNumber ? $0:" "}.reduce(into:""){$0.append($1)}+" "
            return ([c.name]+c.aliases).contains{a in let k=RPGCodex.norm(a);return k.count>=3 && t.contains(" "+k+" ")}
        }.map(\.name)
        let cast=codex.canonical((s.present ?? Self.openingCast)+mentioned.filter{RPGLiving.reachable($0,s)})
        let terms=Set(RPGCodex.norm(p.command).split(whereSeparator:{!$0.isLetter}).filter{$0.count>3}.map(String.init))
        let witnessed=(s.witnessMemory ?? []).filter{cast.contains($0.actor)}
        let recentWitnesses=Array(witnessed.suffix(12))
        let matching=Array(witnessed.filter{w in terms.contains(where:{RPGCodex.norm(w.text).contains($0)})}.suffix(8))
        let related=matching.filter{w in !recentWitnesses.contains(where:{$0.actor==w.actor && $0.minute==w.minute && $0.text==w.text})}+recentWitnesses
        let summaries=s.notes.filter{$0.category=="SUMMARY"}.suffix(10).map{"- "+$0.text}.joined(separator:"\n")
        let witnessContext=related.map{"\($0.actor) yalnız kendi tanıklığı: \($0.text)"}.joined(separator:"\n")
        let initiatives=(p.initiatives ?? []).map{"\($0.actorName): planlı girişim için motor sonucu \($0.value >= $0.threshold ? "olumlu" : "olumsuz"); \($0.activity)"}.joined(separator:"\n")
        let actorContext=(s.actors ?? []).filter{cast.contains($0.name) && $0.state=="ACTIVE"}.map{"\($0.name): gündem \($0.agenda); sınır \($0.boundary)"}.joined(separator:"\n")
        let jobContext=((s.jobs ?? [])+(p.jobs ?? [])).map{"\($0.actor): \($0.title) / \($0.status) / hedef zaman \($0.due)"}.suffix(12).joined(separator:"\n")
        let inventory=s.inventory.isEmpty ? "yok" : s.inventory.sorted{$0.key<$1.key}.map{"\($0.key) ×\($0.value)"}.joined(separator:", ")
        let useRoot=s.rootGM == true
        let chronology=(!useRoot && s.day<=3) ? (s.scenarioOpening ?? codex.openingContext()) : ""
        // Replay actual alternating player/GM messages, not a repeated report in one user prompt.
        // Legacy archives have no exact separator; recover standard single-line command headers.
        let chronicles=s.notes.filter{$0.category=="CHRONICLE"}
        var history:[AIMessage]=[]
        for note in chronicles.suffix(8) {
            let trimmed=note.text.trimmingCharacters(in:.newlines)
            let command:String
            let prose:String
            if let exact=note.sceneCommand, note.text.hasPrefix(exact+"\n") {
                command=exact
                prose=String(note.text.dropFirst(exact.count+1))
            } else {
                let lines=trimmed.components(separatedBy:"\n")
                let prefixes=["START GAME","PERSONAL:","PARALLEL REQUEST:","CUSTOM PARALLEL:","FREE ACTION:","DIALOGUE:","CONTRACT:","COUNTEROFFER:","GM FLOW:","GM ONLY:","ABSTRACT COMBAT:","BLOCK END:"]
                let headers=lines.prefix(while:{line in prefixes.contains(where:{line.hasPrefix($0)})})
                guard !headers.isEmpty else {continue}
                command=headers.joined(separator:"\n")
                prose=lines.dropFirst(headers.count).joined(separator:"\n")
            }
            guard !prose.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {continue}
            history.append(.user(String(command.prefix(1400))))
            history.append(.assistant(String(prose.prefix(6000))))
        }
        if history.isEmpty && !s.scene.isEmpty {
            history=[.user("Önceki tamamlanmış sahne (kayıttan)."),.assistant(String(s.scene.suffix(6000)))]
        }
        let sectorOverview=(s.sectors ?? []).reduce(into:[String:Int]()) { counts, sector in counts[sector.damage,default:0]+=1 }
            .sorted{$0.key<$1.key}.map{"\($0.key): \($0.value) bölge"}.joined(separator:", ")
        let lastWorldEvents=(s.worldEvents ?? []).suffix(3).map{"\($0.zone): \($0.category)"+($0.consequence.map{" — "+$0} ?? "")}.joined(separator:"; ")
        // Offscreen categories are not player-local encounter commands; reveal only verified evidence.
        let dice=""
        let outcome=RPGRules.outcome(state:s,pending:p)
        let contract=p.contractID.flatMap{id in s.contracts?.first{$0.id==id}}
        var contractBrief=""
        if let c=contract {
            let before=c.progress ?? 0
            let after=min(100,max(0,before+RPGLiving.progressDelta(success:outcome.success,critical:outcome.critical)))
            contractBrief="\nBu bir sözleşmeli görev oturumu: \(c.employer) için \"\(c.title)\". İlerleme %\(before) → %\(after). "+(after>=100 ? "Görev bu oturumda TAMAMLANIYOR; işveren (\(RPGLiving.channel(for:c.employer,s)) üzerinden ya da yüz yüze) işi onaylıyor ve ödemeyi hesaba geçiriyor." : (after>before ? "Somut bir aşama ilerliyor ama iş henüz bitmedi; sahne bir sonraki aşamaya bağlanan bir noktada dursun." : "Bu oturumda ilerleme olmuyor ya da bir aksilik işi geriye atıyor."))
        }
        if let cid=p.counterContractID, let c=s.contracts?.first(where:{$0.id==cid}) {
            let pct=p.counterPercent ?? 10
            contractBrief += "\nKarşı teklif: oyuncu \(c.employer)'dan \"\(c.title)\" için ücretin %\(pct) artırılmasını istiyor. "+(outcome.success ? "\(c.employer) kabul ediyor (kendi karakterine uygun, belki isteksizce)." : (outcome.critical ? "\(c.employer) kırılıyor ya da sinirleniyor ve teklifi geri çekiyor." : "\(c.employer) reddediyor; teklif eski şartlarıyla masada kalıyor."))+" Rakam söyleme."
        }
        let due=(p.dueRequests ?? []).compactMap{id in s.requests?.first{$0.id==id}}
        let dueBrief=due.enumerated().map{i,r in "[\(i+1)] \"\(r.text)\" → "+(RPGLiving.researchSucceeded(r) ? "VEGA somut ve kullanılabilir bir bulguyla dönüyor." : "VEGA erişebildiği kaynaklarda bir şey bulamıyor ya da veri bozuk; bunu dürüstçe söylüyor.")}.joined(separator:"\n")
        let contactsLine=RPGLiving.contacts(s).map{"\($0.name) (\($0.role.lowercased()), \((s.present ?? []).contains($0.name) ? "yanında" : $0.channel == "Yüz yüze" ? "VEGA üzerinden" : $0.channel))"}.joined(separator:", ")
        let lastChronicle=s.notes.lastIndex{$0.category=="CHRONICLE"} ?? -1
        let recentComms=s.notes.enumerated().filter{$0.offset>lastChronicle && ["ECONOMY","MESSAGE"].contains($0.element.category)}.map{"- "+$0.element.text}.suffix(6).joined(separator:"\n")
        let activeContracts=(s.contracts ?? []).filter{$0.status=="ACCEPTED"}.map{"\($0.employer): \($0.title)"}.joined(separator:"; ").nilIfEmpty ?? "yok"
        // Oyuncunun kendi ağzından söyledikleri: NPC'lerin onun hakkında bilebileceği tek kaynak.
        let pastActions=s.notes.filter{$0.category=="CHRONICLE"}.compactMap{$0.sceneCommand ?? $0.text.trimmingCharacters(in:.newlines).components(separatedBy:"\n").first}
        let disclosed=(pastActions.suffix(20)+[p.command]).map{"- "+String($0.prefix(500))}.joined(separator:"\n")
        let introduced=(pastActions+[p.command]).contains{let t=RPGCodex.norm($0);return t.contains("zihnican") || t.contains("kabukcu") || t.contains("kabukçu")}
        let charter="""
        Sen Türkçe interaktif bilimkurgu RPG anlatıcısısın. İyi bir insan yönetmenin oynattığı rol yapma sohbeti gibi yaz: sahici karakterler, anlamlı konuşmalar, olaydan doğan atmosfer. Oynanan an başlı başına değerlidir; bir sonraki kilometre taşına yetişmek amaç değildir. Geçmiş sahneler olay hafızasıdır, anlatım kalıbı veya tekrar edilmesi gereken davranış örneği değildir.
        """
        let authoredRules=useRoot ? "" : (codex.text("Anlatici.txt",limit:3500).nilIfEmpty ?? CodexSeeds.narrator)
        let rootRules=useRoot ? Self.rootGMContext(disk.masterText,opening:p.opening,cast:cast,command:p.command,combat:s.combat) : ""
        let playerWorld=useRoot ? "" : """
        OYUNCU KARAKTERİ:
        \(s.scenarioPlayer ?? codex.text("Oyuncu.txt",limit:1800))

        DÜNYA (GM bilgisi; oyuncuya toplu ifşa etme, fakat NPC'nin kendi geçmişinden ve eriştiği kaynaklardan bildiği kısmı doğal biçimde aktar):
        \(s.scenarioWorld ?? codex.text("Dunya.txt",limit:1800))
        """
        // In root mode the original C2 cards define personality; disk profiles contribute memory only.
        let rootNames: Set<String> = useRoot ? Set(Self.rootSections(disk.masterText).filter{$0.id=="C2"}.flatMap{$0.body.components(separatedBy:"\n")}.compactMap { line -> String? in
            guard line.range(of:#"^(N\d{3}|OPT\d{2}) \| "#, options:.regularExpression) != nil else {return nil}
            let f=line.components(separatedBy:" | ")
            return f.count>=2 ? RPGCodex.norm(RPGCodex.fileName(f[1])) : nil
        }) : []
        let personContext=useRoot ? cast.map{ name in
            let fromRoot=rootNames.contains(RPGCodex.norm(RPGCodex.fileName(name)))
            return name+"\n"+codex.context(for:[name],campaign:s.campaignID,profileLimit:fromRoot ? 0 : 5000)
        }.joined(separator:"\n\n") : (codex.context(for:cast,campaign:s.campaignID).nilIfEmpty ?? cast.joined(separator:", "))
        let narrativeStyle=useRoot ? """
        Orijinal SAVE1 anlatım, karakter, tempo ve diyalog anayasasıdır. Oyun motorunun kesin sonuçları ve son gerçek sahne güncel otoritedir. Açılış kronolojisi giriş sınırıdır, acele hedefi değildir; önemli anlarda oyuncu iradesi korunur. Felaketin nedeni bilinmese de NPC kendi yaşadıklarını ve ulaşan bilgileri bilir. Kaydı olmayan mekanik sonucu kesinleştirme. Türkçe sahne ve AD: "söz" biçimiyle yaz; yalnız motorun aşağıdaki iki bloğu ekle.
        """ : """
        ANLATIM VE OYUNCU İRADESİ (öncelikli; eski tempo ve duraklatma talimatlarını bu şekilde yorumla):
        - Önce insanı dinle. Bir soru doğrudan sorulduysa karakter bildiği yanıtı doğal olarak verir. Şaşkınlık, güvensizlik, yalnızlık, mizah, yas veya bilimsel merak bir "iş emri" değildir; cevabı yalnız prosedüre veya çıkışa çevirme. Bir itiraz ya da yeni bilgi karşısında samimi tepki, kısa bir sessizlik veya anlamlı soru tek başına tamamlanmış bir sahne olabilir. Belirsizliği her replikte açıklama; gerçekten bilinmeyen neden ile zaten bilinen olayı ayır.
        - Her NPC'yi kendi kişilik, meslek, duygusal geçmiş, bilgi ve mevcut ilişkisinden oynat. Bir yabancıya doğal ihtiyat ve insani ilgi birlikte mümkündür. Kendine ait hayatı olması her yanıtta bağımsız görev yapmasını gerektirmez. Uygun olduğunda konuşur, susar, şaka yapar, itiraz eder, yardımcı olur veya işine döner. Bir bilim insanı sürekli asker ya da dedektif gibi davranmaz; bir asker de sürekli danışman gibi konuşmaz. Karakterler aynı konuşma biçimini paylaşmaz.
        - Korku ve tempo yerel tehlikenin NİTELİĞİNE bağlıdır: görece güvenli bir odada birkaç dakikalık konuşma, şoku sindirme, mevcut kayıtları gösterme ve temel yardım makuldür; yakın ve somut tehditte öncelikler değişir ve karakter kendi adına harekete geçer. Genel felaket tek başına her cümleyi acele tahliyeye, sürekli alarma veya yeni saldırıya dönüştürmez. Sessizlik ve geçici güvenlik de gerilim yaratır. Ne yapay gecikme ne zorunlu hızlanma. Olaylar saat ve gerçek mesafeyle tutarlı olsun.
        - Krizden önce orada yaşayan karakterler kendi yaşadıklarını hatırlar; ağ kesintisi geçmişte duyulan anonsu, AI raporunu ya da kişisel tanıklığı silmez. Açılışta ağır felaket oyuncudan önce gerçekleşmiştir; uygun karakter, kendi yaşadığı veya erişilebilir kayıtların gösterdiği ciddi hasarı, tahliye/kayıp haberlerini ve kendi kaygılarını paylaşabilir. Kesin kökeni, anlık erişimi veya güncel kapsamı bilmeyebilir. Yerleşik tarih ve konum sorulursa açıkça söyle; doğrulanmış bilgiyi gereksiz şüpheye çevirme. AI'lar birbirinden bağımsızdır, yalnız anlamlı katkıları olduğunda konuşur.
        - Örnek yaklaşım (replik, olay veya rota olarak kopyalama): yabancı imkânsız bir yer ve tarih söylediğinde bilim insanı gerçekten şaşırır, kısa bir açıklama yapar, bir kanıt sunabilir; yakınlarına ulaşamadığını anlatırken kişisel duygusu görünür. Yakın tehdit, kendi ihtiyacı veya gelişen konuşma gerektiriyorsa sözü kesebilir; yoksa sohbet kendi ritminde sürer. Aynı kişinin bir sonraki sakin sahnede aynı korku hatırlatmasını yapması gerekmez.
        - Oyuncunun söylediği söz ve açıkça seçtiği eylem dışında ona düşünce, duygu, hareket veya karar atama. Bir NPC kendi adına hazırlık yapabilir, konuşabilir veya ayrılabilir; bu oyuncunun onu takip ettiğini göstermez. Birlikte gitmek açıkça kabul edildiyse makul mesafeyi ilerlet, yeni ciddi tehlike/karar varsa dur. Her yanıtta rota seçeneği, soru, yeni ipucu veya eylem zorunlu değil. Doğal bir konuşma anında durmak oyuncu kontrolünü elinden almak değildir. Önemli karar gerektiğinde KARAR alanını işaretle.
        - Türkçe gündelik ve karaktere uygun replikler; seçici, akıcı sahne betimi. Bir elin/ekranın/kapının her küçük hareketini rapor etme. Konuşulan duyguyu ve anlamlı davranışı göster. Korku, kayıp, bilimkurgu, aksiyon, mizah ve güvenli yaşam birbirinin doğal karşıtıdır. Mahrem sahneler açık cinsel betimleme olmadan yazılır.
        - Kesin mekanik sonucu değiştirme. Kaydı olmayan erişim, eşya, hasar veya ölümü kendiliğinden kesinleştirme. Önceki olayları tekrar başlatma. Yalnız sahne metni; oyun dışı yönlendirme, Markdown, istatistik yok. Konuşma satırı biçimi: AD: "söz". Oyuncuya "sen" diye hitap et.
        """
        let prompt=Self.maskName("""
        \(playerWorld)
        \(chronology.isEmpty ? "" : "\nKampanyanın arka planı ve karşılaşma sırası yalnız süreklilik/erken giriş sınırıdır. Bir yapılacaklar listesi, süre hedefi veya oyuncuyu sıradaki olaya itme emri DEĞİLDİR.\n"+chronology+"\n")
        SAHNEDEKİ KARAKTERLER:
        \(personContext)
        \(actorContext)
        \(initiatives.isEmpty ? "" : "ARKA PLAN MEKANİK KONTROLÜ (konuşma konusu veya zorunlu sahne eylemi değildir; yalnız gerçekten girişilen ilgili işte kullan, gerçekleşmediyse anlatma):\n"+initiatives)

        DURUM: Gün \(s.day), saat \(RPGState.time(s.minute)), \(s.location). Oyuncu HP \(s.hp)/\(s.maxHP)\(s.combat ? ", ÇATIŞMA SÜRÜYOR":""). Envanter: \(inventory). Görünen düşmanlar: \(s.hostiles.isEmpty ? "yok":s.hostiles.joined(separator:", ")).
        \(summaries.isEmpty ? "" : "SON OLAYLAR:\n"+summaries)
        KAMPANYANIN CANLI DURUMU (GM özel): \(sectorOverview). Son dünya olayları: \(lastWorldEvents).
        Bunlar genel arka plan, oyuncu için yerel saldırı emri veya bilinen kayıp istatistiği değildir. Mevcut konuşmadaki yerel gerçeklik ve tanık bilgisi esas.
        SAHNENİN SÜREN DURUMU (hatırlatma, tekrar edilecek görev listesi değil): \(s.scenePriorities ?? "Henüz ayrı kayıt yok; önceki sahnelerden ve dünyadan çıkar.")
        Geçmiş diyaloglar ayrı sohbet mesajlarındadır; yeniden yazma.
        \(dice.isEmpty ? "" : "DÜNYA EĞİLİMİ (arka planda hissettir, sayı söyleme):\n"+dice)

        MOTORUN KESİN KARARI (oyun motoru hesapladı; değiştirme, yumuşatma, sayı söyleme):
        \(outcome.narratorBrief)\(contractBrief)

        TEMASLAR (oyuncunun ulaşabildiği kişiler; listede olmayan biriyle iletişim kuramaz, uzaktakilerle yalnızca VEGA/telsiz üzerinden konuşur): \(contactsLine)
        \(recentComms.isEmpty ? "" : "SON TURDAN BERİ OYUNCUNUN YAPTIĞI İLETİŞİM/İŞLEMLER (sahnede doğal biçimde yansıt; VEGA aracılık ettiyse VEGA'nın bunu bildirmesi gibi):\n"+recentComms)
        \(dueBrief.isEmpty ? "" : "BU SAHNEDE SONUÇLANAN VEGA ARAŞTIRMALARI (VEGA bulguyu sahnede bildirir; sonucu motor belirledi):\n"+dueBrief)
        EKONOMİ: Oyuncunun \(s.credits) CR'si var. Gerçekçi ol: ortada bir işveren, kurum veya satıcıyla temas yokken para, iş ya da ödeme ortaya çıkmaz. Aktif sözleşmeler: \(activeContracts). Ücret ve fiyatları motor belirler; NPC'ler rakam uydurmaz, ücret konuşulurken "ücreti yönetimle/kayıtla netleştiririz" gibi davranır.

        OYUNCUNUN ŞİMDİYE KADAR YAPTIKLARI VE SÖYLEDİKLERİ (eskiden yeniye):
        \(disclosed)

        BİLGİ SINIRI: NPC'ler oyuncu hakkında YALNIZCA yukarıdaki listede oyuncunun kendi ağzıyla söylediklerini ve kendi gözleriyle gördüklerini bilir. Adını, mesleğini, yaşını, nereden geldiğini oyuncu söylemediyse BİLMEZLER; tahmin etseler bile "sanırım", "galiba" diye konuşur, ona "sen" ya da "yabancı" derler. \(introduced ? "" : "Oyuncu adını henüz kimseye SÖYLEMEDİ; hiçbir NPC onun adını kullanamaz.")

        TANIK HAFIZASI (yalnız adı belirtilen aktör bilir): \(witnessContext)\n        BAĞIMSIZ GÖREVLER (kayıtlı durum; rıza/sonuç uydurma): \(jobContext)\n
        Bu tur motorun ayırdığı süre: \(p.minutes) dakika; bu süreyi doldurmak için ek olay üretme. Son kullanıcı mesajı bu turun girdisidir. FREE ACTION etiketi bir görev zorunluluğu değil, oyuncunun kendi sözü veya eylemi olabilir; niyetini Türkçe bağlamdan anla.

        GÖREV: Oyun dünyasının canlı, edebi sahnesini yaz. \(p.opening ? "İlk sahne: kampanya açılış koşullarından yeni bir başlangıç üret. Önceden yazılmış diyalog veya seçim listesi yok. Oyuncu konumu, tarihi ve kimlikleri henüz bilmiyor; doğal tanışma ve keşifle öğrenir. Başlangıçta silah/para/XP kazanımı veya oyuncu eylemi yok." : "Son verilen söze veya eyleme gerçekten yanıt ver; önceki sahnenin kaldığı yerden devam et.")
        \(narrativeStyle)
        SAHNEDEN SONRA şu iki bloğu aynen bu biçimde ekle (oyun motoru okur, oyuncu görmez):
        ### DURUM
        YER: <oyuncu açıkça izin verdiği eylemle fiziksel olarak başka yere geçtiyse gerçek yeni yer adı; konuştuysa/yerindeyse boş>
        BİLİNEN YER: <oyuncunun şu an bulunduğu yerin gerçekten öğrendiği adı; yeni yere geçildiyse eski konumu tekrar yazma; bilinmiyorsa boş>
        BİLİNEN TARİH: <tam tarih/yıl oyuncuya gerçekten bildirildiyse EVET; yoksa HAYIR>
        SAHNEDE: <fiziksel olarak burada olan karakterler ve yerel cihaz üzerinden gerçekten erişilen AI; uzaktaki konuşmacıları ekleme; değişmediyse boş>
        KARAR: <oyuncunun gerçekten önemli kişisel kararına gerek varsa EVET, diğer durumda HAYIR>
        DÜŞMAN: <şu an görünen düşman yaratıklar, virgülle; yoksa boş>
        EŞYA: <oyuncunun bu sahnede eline gerçekten geçen ya da kaybettiği eşya, örn. +Fener, -Anahtar kart; yoksa boş>
        ÖZET: <bu sahnede ne olduğunu ve kimin neyi öğrendiğini anlatan tek kısa cümle>
        GÜNDEM: <mevcut yerel koşul (görece güvenli/belirsiz/yakın tehdit), açık konuşma konusu ve karakterin süren duygusu veya niyeti, kısa tek satır; değişmişse güncelle; yeni olay/iş üretme zorunluluğu yok>
        İŞ: <bir NPC/kurum bu sahnede oyuncuya AÇIKÇA ücretli bir iş teklif ettiyse: işveren | görev | kademe C00–C05 (rutin…stratejik) | normal/geniş | normal/acil; yoksa boş. Elara gibi kendi derdindeki biri durup dururken ücretli iş vermez.>
        TEMAS: <oyuncu bu sahnede birine sonradan da ulaşabileceği bir iletişim kanalı kurduysa: isim | rol (işveren/satıcı/yetkili/müttefik/diğer) | kanal (VEGA/telsiz/yüz yüze); yoksa boş>
        BULGU: <yukarıda numaralı VEGA araştırması varsa her biri için ayrı satır: numara | bulgunun tek cümlelik özeti; yoksa boş>
        ### SEÇENEKLER
        - eylem | dakika | risk | kişi
        0–4 isteğe bağlı seçenek yaz; doğal diyalogda hiç seçenek gerekmeyebilir. Seçenek yoksa bloğu boş bırak. Risk: YOK, DÜŞÜK, ORTA, YÜKSEK, KRİTİK. Kişi yoksa boş bırak. Seçenekler bu ana özel ve somut olsun; "çevreyi incele", "bekle" gibi genel kalıplar yok; riskli seçenek zorunlu değil; gerçek tehlikeyi düşük gösterme. Konuşma veya sadece izleme seçeneği de geçerlidir. Seçenekler oyuncunun bilmediği bilgiyi varsaymasın ve oyuncunun adını, mesleğini ya da geçmişini söyletmesin.
        """,introduced)
        liveScene=""
        status="Sahne yazılıyor…"
        let speakerNames=cast+codex.characters().filter{cast.contains($0.name)}.flatMap(\.aliases)
        // Bulut modelleri nadiren döngüye girer; koruma yalnızca gerçek döngüde (4+ tekrar) devreye girer.
        let rootBridge="""
        Aşağıdaki SAVE1 kullanıcının oyun anayasasıdır; GM için kaynak gerçeklik ve anlatım sözleşmesi. Bu bir eski kampanya ya da yaşanmış örnek değildir. Kuralları özetleme ve örnekleri sahne olarak tekrarlama. Swift motoru statları, RNG, zaman, kayıt ve kullanıcı arayüzünü yönetir; bunları tekrar hesaplama veya HUD/SAVE/menü metnini sahneye basma. Ana dosyanın eski yardımcı Kodeks özetlerine ilişkin uygulama tercihi artık geçerli değildir: doğrudan bu kök anayasayı kullan. NPC bilgisi, oyuncunun bildiği ve GM bilgisi ayrı; GM-only içeriği ifşa etme.
        """
        let system=useRoot
            ? rootBridge+"\n\n"+rootRules+"\n\nUYGULAMA AKTİF SAHNE BAĞLAMI (güncel gerçek durum ve çıktı biçimi):\n"+prompt
            : Self.maskName(charter+"\n"+authoredRules+"\n\n"+prompt,introduced)
        // Current player input stays the final user message, like a normal conversation.
        let raw=try await ai.stream(system:system,messages:history+[.user(p.command)],maxTokens:3200,
                                    onText:{[weak self] t in self?.liveScene=NarrativeText.tidy(NarrativeText.dedupe(NarrativeText.split(t).scene),speakerNames:speakerNames)},
                                    stopWhen:{NarrativeText.repeats(NarrativeText.split($0).scene) >= 4})
        let parts=NarrativeText.split(raw)
        let narrative=NarrativeText.trimToSentence(NarrativeText.tidy(NarrativeText.dedupe(parts.scene),speakerNames:speakerNames))
        let narratorChoices=NarrativeText.parseChoices(parts.choices)
        guard !narrative.isEmpty else {throw RPGError.message("Model boş sahne döndürdü.")}
        if p.gmOnly {var a=ModelScene(narrative:narrative);a.present=cast;return a}
        // İkinci yapay zekâ çağrısı yok: kayıt motor tarafından kurulur.
        var scene=ModelScene(narrative:narrative)
        let footer=NarrativeText.status(parts.status)
        if let priorities=footer["GÜNDEM"] ?? footer["GUNDEM"], !priorities.isEmpty {scene.scenePriorities=String(priorities.prefix(500))}
        let others=codex.characters()
        let speakerLines=narrative.components(separatedBy:.newlines).compactMap { line -> String? in
            guard let colon=line.firstIndex(of:":") else { return nil }
            return RPGCodex.norm(String(line[..<colon]))
        }
        let speakers=others.filter{c in ([c.name]+c.aliases).contains{a in let k=RPGCodex.norm(a);return k.count>=3 && speakerLines.contains(k)}}.map(\.name)
        let previous=s.present ?? Self.openingCast
        let physical=(footer["SAHNEDE"] ?? "").components(separatedBy:",").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
        let verified=codex.canonical(physical).filter{previous.contains($0) || speakers.contains($0)}
        scene.present=physical.isEmpty ? previous : verified
        scene.knownNPCs=codex.canonical(scene.present + speakers.filter{RPGLiving.reachable($0,s)})
        if let y=footer["YER"], y.count>=3 {scene.location=y}
        if let value=footer["BİLİNEN YER"], value.count>=3, !["yok","bilinmiyor","boş"].contains(value.lowercased()),
           narrative.localizedCaseInsensitiveContains(value) {scene.discoveredLocation=value}
        scene.discoveredDate=footer["BİLİNEN TARİH"]?.uppercased()=="EVET" && narrative.contains("2149")
        // Watching or speaking never authorizes the narrator to move the player.
        if !s.combat && !p.opening && (p.command.contains("GM FLOW:") || (!p.command.contains("PERSONAL:") && !p.command.contains("FREE ACTION:") && !p.command.contains("CONTRACT:"))) { scene.location="" }
        var hostiles=(footer["DÜŞMAN"] ?? "").components(separatedBy:",").map{$0.trimmingCharacters(in:.whitespaces)}.filter{$0.count>=2 && !["yok","-"].contains($0.lowercased())}
        if p.combatAction != nil {
            let primary=p.combatAction?.components(separatedBy:"|").first ?? ""
            if ["RETREAT","FIRING RETREAT"].contains(primary) && outcome.success { hostiles=[] }
            else { hostiles=s.hostiles.filter { $0 != outcome.killed } }
        }
        scene.hostiles=hostiles
        scene.combatActive = !hostiles.isEmpty
        for raw in (p.combatAction == nil ? (footer["EŞYA"] ?? "") : "").components(separatedBy:",") {
            let t=raw.trimmingCharacters(in:.whitespaces)
            guard let f=t.first, f=="+" || f=="-" else {continue}
            let name=String(t.dropFirst()).trimmingCharacters(in:.whitespaces)
            guard name.count>=2 else {continue}
            if f=="-" && (s.inventory[name] ?? 0)<1 {continue}
            scene.items.append(ModelItem(name:name,delta:f=="+" ? 1:-1))
        }
        scene.xpGain=outcome.xp
        scene.hpDelta=max(outcome.hp,-s.hp)
        let completes=contract.map{min(100,($0.progress ?? 0)+RPGLiving.progressDelta(success:outcome.success,critical:outcome.critical)) >= 100} ?? false
        scene.creditsDelta=outcome.credits+(completes ? contract?.reward ?? 0 : 0)
        if let line=footer["İŞ"] ?? footer["IS"], let offer=RPGEconomy.storyOffer(line,day:s.day) {scene.offers=[offer]}
        if let line=footer["TEMAS"], !line.isEmpty, let c=RPGLiving.contact(from:line,day:s.day) {scene.newContacts=[c]}
        for raw in parts.status.components(separatedBy:.newlines) where RPGCodex.norm(raw).hasPrefix("bulgu") {
            let body=raw.split(separator:":",maxSplits:1).dropFirst().first.map(String.init) ?? ""
            let f=body.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespaces)}
            if f.count>=2, let n=Int(f[0].filter(\.isNumber)) {scene.findings[n]=String(f[1].prefix(300))}
        }
        scene.personalKills=outcome.kills; scene.teamKills=outcome.kills
        if p.opening {scene.items=[];scene.xpGain=0;scene.hpDelta=0;scene.creditsDelta=0;scene.personalKills=0;scene.teamKills=0;scene.hostiles=[];scene.combatActive=false}
        let actionLine=p.command.components(separatedBy:"\n").filter{!$0.isEmpty}.map{$0.replacingOccurrences(of:"PERSONAL: ",with:"").replacingOccurrences(of:"FREE ACTION: ",with:"")}.joined(separator:"; ")
        let summary=(footer["ÖZET"] ?? footer["OZET"] ?? "").trimmingCharacters(in:.whitespaces)
        scene.memory=summary.count>=8 ? String(summary.prefix(300)) : String(actionLine.prefix(200))+" → "+outcome.label.lowercased()
        if p.dice.contains(where:{$0.threshold != nil}) {
            scene.notes=[ModelNote(category:"OPERATION",text:"\(outcome.skill ?? "Kontrol"): \(outcome.label)\(outcome.killed.map{" · \($0) etkisiz"} ?? "")")]
        }
        // Sahneyi yazan model seçenekleri de yazdıysa onlar kullanılır (sahneye en uygun olanlar).
        scene.choices=narratorChoices
        if footer["KARAR"]?.uppercased() == "EVET" && !p.opening {
            scene.notes.append(ModelNote(category:"DECISION REQUIRED",text:"Önemli kişisel karar için akış durdu."))
        }
        return scene
    }
    /// Conservative shortcut for the natural-language box; mixed speech/actions stay FREE ACTION.
    nonisolated static func isBriefSpeech(_ input:String) -> Bool {
        let t=RPGCodex.norm(input).replacingOccurrences(of:"ı",with:"i")
        guard !t.isEmpty, t.count <= 320 else {return false}
        // Actual movement, action orders and explicit time must not be mistaken for conversation.
        let actionPattern = #"\b(cikalim|cikiyoruz|cikiyorum|gidelim|gidiyorum|gecelim|geciyorum|yuruyorum|yuruyelim|kosuyorum|kosalim|takip ediyorum|takip edelim|aciyorum|acalim|kapat[ıi]yorum|kapat[ıi]alim|saldir|vur|ates et|bekliyorum|bekleyelim|inceleyelim|inceliyorum|ariyorum|arayalim|aliyorum|alalim|veriyorum|uzatiyorum|tutuyorum|oturuyorum|kalkiyorum|saat boyunca)\b"#
        if t.range(of:actionPattern,options:.regularExpression) != nil {return false}
        let cues=["neredeyim","nerede","ne oluyor","ne oldu","ne alarmi","ne marsi","hangi yil","kimsiniz","kim","hanimefendi","beyefendi","merhaba","mars mi","hangi gezegen","gercekten","hatirlamiyorum","anlamiyorum","tesekkur","korkuyor","emin","saka","dalga","misiniz","musunuz","miyim","miyiz","mi ","mu "]
        return input.contains("?") || cues.contains{t.contains($0)}
    }

    /// Oyuncu kendini tanıtmadıysa adını modelden tamamen gizler; model bilmediği adı sızdıramaz.
    nonisolated static func maskName(_ text:String,_ introduced:Bool)->String {
        guard !introduced else {return text}
        var t=text
        for k in ["ZİHNİCAN KABUKÇU","Zihnican Kabukçu","ZİHNİCAN","Zihnican","Kabukçu","KABUKÇU"] {
            t=t.replacingOccurrences(of:k,with:"oyuncu karakteri (adı henüz kimseye söylenmedi)")
        }
        return t
    }

}

extension String {
    var nilIfEmpty:String? {let t=trimmingCharacters(in:.whitespacesAndNewlines);return t.isEmpty ? nil:self}
}



/// Oyunun kendi yapay zekâ seçimleri (asistan uygulamasından bağımsız).
enum GameAI {
    @MainActor static let engine = AIEngine(namespace: "origins")
}
