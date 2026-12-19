import SwiftUI
import SlayerKit

// MARK: - SLAYER ORIGINS ana ekranı
struct GameView: View {
    @StateObject private var rpg = RPGStore()
    @ObservedObject private var ai = GameAI.engine
    @State private var draft = RPGDraft()
    @State private var researchText = ""
    @State private var counterTarget: UUID? = nil
    @State private var counterPct = 10
    @State private var counterMsg = ""
    @State private var picker = false
    @State private var settingsOpen = false
    @State private var confirmNewCampaign = false
    @State private var restored = false
    @State private var section = "SAHNE"
    @State private var compactPane = "SAHNE"
    @Environment(\.scenePhase) private var scenePhase

    private var combat: Bool { rpg.state?.combat ?? false }
    private var theme: OriginsTheme { OriginsTheme(combat: combat) }

    var body: some View {
        ZStack {
            OriginsTheme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                header
                toolbar
                content
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
            ScreenAtmosphere(combat: combat)
        }
        .foregroundStyle(OriginsTheme.text)
        .preferredColorScheme(.dark)
        .tint(theme.accent)
        .animation(.easeInOut(duration: 0.5), value: combat)
        .sheet(isPresented: $picker) {
            FolderPicker(onPick: { url in picker = false; rpg.connect(url); draft = rpg.state?.draft ?? RPGDraft() },
                         onCancel: { picker = false })
        }
        .sheet(isPresented: $settingsOpen) { settingsSheet }
        .task {
            if !restored { restored = true; rpg.restore(); draft = rpg.state?.draft ?? RPGDraft(); await ai.refreshCatalogsIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && rpg.state?.pending == nil && rpg.state != nil && !rpg.busy && draft != rpg.state?.draft { rpg.saveDraft(draft) }
            if phase == .active && restored && rpg.linked && !rpg.busy && (rpg.state == nil || draft == rpg.state?.draft) { rpg.reload(); draft = rpg.state?.draft ?? RPGDraft() }
        }
        .onChange(of: rpg.state?.revision) { _, _ in if let s = rpg.state { draft = s.draft } }
        .onChange(of: rpg.state?.lastReceipt?.id) { _, _ in compactPane = "SAHNE"; section = "SAHNE" }
    }

    // MARK: Üst bölüm

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("SLAYER ORIGINS")
                    .font(.system(size: 32, weight: .black))
                    .tracking(3)
                    .foregroundStyle(LinearGradient(colors: [theme.accent, theme.accent2], startPoint: .leading, endPoint: .trailing))
                    .shadow(color: theme.accent.opacity(0.55), radius: 10)
                Text(combat ? "UAC // ÇATIŞMA PROTOKOLÜ AKTİF" : "UAC // PROMETHEUS PRIME // R-001")
                    .font(.system(size: 12, weight: .semibold)).tracking(1.5)
                    .foregroundStyle(OriginsTheme.dim)
            }
            Spacer()
            Button { settingsOpen = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(ai.isReady ? OriginsTheme.phosphor : OriginsTheme.ember).frame(width: 8, height: 8)
                        .shadow(color: ai.isReady ? OriginsTheme.phosphor : OriginsTheme.ember, radius: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ai.provider.title.uppercased()).font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.5).foregroundStyle(OriginsTheme.dim)
                        Text(ai.isReady ? ai.model : "MOTOR HAZIR DEĞİL").font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1)
                    }
                    Image(systemName: "slider.horizontal.3").font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .hudFrame(theme.accent, fill: OriginsTheme.panelHigh)
            }
            .buttonStyle(.plain)
            .disabled(rpg.busy)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button { picker = true } label: { Label("Klasör", systemImage: "folder") }
                .disabled(rpg.busy)
            Button { rpg.reload(); draft = rpg.state?.draft ?? RPGDraft() } label: { Label("Yeniden oku", systemImage: "arrow.clockwise") }
                .disabled(rpg.busy || !rpg.linked)
            if rpg.state != nil {
                Button { confirmNewCampaign = true } label: { Label("Yeni kampanya", systemImage: "arrow.counterclockwise") }
                    .disabled(rpg.busy)
                    .confirmationDialog("Mevcut kampanya yedeklenip yeni kampanya hazırlansın mı?", isPresented: $confirmNewCampaign, titleVisibility: .visible) {
                        Button("Yedekle ve yeni kampanya") { rpg.archiveAndRestart(); draft = RPGDraft() }
                        Button("Vazgeç", role: .cancel) {}
                    } message: {
                        Text("Hiçbir şey silinmez: mevcut kayıt 'DOOM RPG yedek <tarih>.txt' olarak saklanır. Karakter dosyaları ve hafızaları kalır.")
                    }
            }
            Spacer()
            HStack(spacing: 6) {
                if rpg.busy { BlinkingCursor(color: theme.accent2) }
                Text(rpg.status.isEmpty ? "HAZIR" : rpg.status)
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(OriginsTheme.dim)
                    .lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: 520, alignment: .trailing)
        }
        .buttonStyle(TerminalButtonStyle(accent: theme.accent))
    }

    @ViewBuilder private var content: some View {
        if let s = rpg.state {
            GeometryReader { geo in
                if geo.size.width >= 900 {
                    HStack(alignment: .top, spacing: 16) {
                        storyPane(s).frame(width: geo.size.width * 0.56)
                        decisionPane(s).frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 10) {
                        tabs(["SAHNE", "KARARLAR"], selection: $compactPane)
                        if compactPane == "SAHNE" { storyPane(s) } else { decisionPane(s) }
                    }
                }
            }
        } else {
            welcome
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 20)
            HUDLabel(text: "Sistem başlatılıyor", color: theme.accent2, icon: "terminal")
            Text("DOOM: SLAYER ORIGINS\(rpg.version.isEmpty ? "" : " — " + rpg.version)")
                .font(.system(size: 26, weight: .heavy, design: .monospaced)).foregroundStyle(OriginsTheme.blood)
            Text("Dosyalar › iPad'imde › DOOM RPG klasörüne SAVE1.txt dosyanı koy ve klasörü seç. Bir üst klasör seçersen uygulama içinde DOOM RPG klasörünü oluşturur. Kayıt varsa açılır; yeni kampanya yalnızca CLEAN START ile başlar.")
                .font(.body).foregroundStyle(OriginsTheme.text.opacity(0.9)).lineSpacing(5)
            if !ai.isReady {
                Label(ai.readinessHint, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(OriginsTheme.ember)
                Button("Yapay zekâ ayarlarını aç") { settingsOpen = true }.buttonStyle(TerminalButtonStyle(accent: OriginsTheme.ember))
            }
            if rpg.canStart {
                Button { Task { await rpg.start() } } label: { Text("CLEAN START ▸") }
                    .buttonStyle(PrimeButtonStyle(theme: theme)).frame(maxWidth: 420).disabled(rpg.busy)
            }
            if rpg.saveMismatch {
                Button("Eski kaydı yedekle · yeni SAVE1 ile başla") { rpg.archiveAndRestart() }
                    .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.ember)).disabled(rpg.busy)
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hudFrame(theme.accent)
    }

    private func tabs(_ items: [String], selection: Binding<String>) -> some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let on = selection.wrappedValue == item
                Button { selection.wrappedValue = item } label: {
                    VStack(spacing: 6) {
                        Text(item).font(.system(size: 14, weight: .bold)).tracking(1)
                            .foregroundStyle(on ? theme.accent : OriginsTheme.dim)
                        Rectangle().fill(on ? theme.accent : Color.white.opacity(0.08)).frame(height: on ? 2 : 1)
                            .shadow(color: on ? theme.accent : .clear, radius: 4)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Hikâye paneli

    private func storyPane(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            campaignHeader(s)
            meters(s)
            tabs(["SAHNE", "KARAKTER", "EKONOMİ", "DÜNYA", "GÖREVLER", "ARŞİV"], selection: $section)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Color.clear.frame(height: 1).id("STORY_TOP")
                        switch section {
                        case "SAHNE":
                            sceneCard(s)
                            if let r = s.lastReceipt, r.xpDelta != 0 || r.hpDelta != 0 || r.creditsDelta != 0 || r.locationChanged { receiptCard(r) }
                            panel("Son olaylar", OriginsTheme.dim) { notes(s, ["WORLD", "MESSAGE", "ARRIVAL", "SUMMARY"]) }
                        case "KARAKTER":
                            hud(s)
                            panel("Tanışılan / gözlemlenen", OriginsTheme.phosphor) {
                                Text(s.knownNPCs.isEmpty ? "Henüz kayıt yok" : s.knownNPCs.joined(separator: " · ")).font(.callout)
                                notes(s, ["RELATION", "VOICE", "NPC KNOWLEDGE", "SOCIAL"])
                            }
                        case "EKONOMİ":
                            economyPane(s)
                        case "DÜNYA":
                            registries(s)
                        case "GÖREVLER":
                            questsPane(s)
                        default:
                            panel("GM log", OriginsTheme.gold) {
                                ForEach(Array(s.dice.suffix(30))) { die in
                                    Text("CHECK \(die.id) · \(die.subject) · \(die.value) · \(die.result)").font(.caption.monospaced())
                                }
                                if s.dice.isEmpty { Text("Henüz zar yok.").font(.caption).foregroundStyle(OriginsTheme.dim) }
                            }
                            panel("Son kayıtlar", theme.accent2) {
                                ForEach(Array(s.notes.suffix(30))) { n in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("TURN \(n.turn) · \(n.category)").font(.caption2.monospaced()).foregroundStyle(theme.accent2)
                                        Text(n.text).font(.callout).textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .onChange(of: s.scene) { _, _ in section = "SAHNE"; proxy.scrollTo("STORY_TOP", anchor: .top) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Ekonomi
    @ViewBuilder private func economyPane(_ s: RPGState) -> some View {
        let contracts = s.contracts ?? []
        let open = RPGEconomy.marketOpen(s)
        panel("Cüzdan", OriginsTheme.gold) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(s.credits)").font(.system(size: 34, weight: .heavy)).foregroundStyle(OriginsTheme.gold)
                Text("CR").font(.headline).foregroundStyle(OriginsTheme.dim)
                Spacer()
                chip(open ? "PAZAR AÇIK" : "PAZAR YOK", open ? OriginsTheme.phosphor : OriginsTheme.dim)
            }
            Text("Temel yiyecek, konut, standart medkit, ikmal ve onarım ücretsiz destektir. CR; lüks, hediye ve ileri ekipman içindir.")
                .font(.caption).foregroundStyle(OriginsTheme.dim)
        }
        .onAppear { rpg.ensureBoard() }

        let vendors = RPGLiving.vendors(s)
        panel(open ? "Pazar · yerindesin" : vendors.isEmpty ? "Pazar · erişim yok (fiyatlar bilgi amaçlı)" : "Pazar · VEGA üzerinden rezervasyon", OriginsTheme.phosphor) {
            if !open {
                Text(vendors.isEmpty ? "Bir pazara gitmeden ya da bir satıcıyla iletişim kurmadan alışveriş yapamazsın." : "Satıcıya VEGA üzerinden ulaşıp ürün ayırtabilirsin; ödeme ve teslim pazarda.")
                    .font(.caption).foregroundStyle(OriginsTheme.dim)
            }
            ForEach(RPGEconomy.categoryOrder, id: \.self) { cat in
                let items = RPGEconomy.catalog.filter { $0.category == cat }
                DisclosureGroup {
                    VStack(spacing: 8) {
                        ForEach(items) { item in marketRow(item, s, open: open, vendors: vendors) }
                    }.padding(.top, 6)
                } label: {
                    Text(cat).font(.system(size: 16, weight: .semibold)).foregroundStyle(OriginsTheme.text)
                }
                .tint(OriginsTheme.phosphor)
            }
        }

        let past = contracts.filter { ["COMPLETED", "FAILED", "REJECTED", "EXPIRED"].contains($0.status) }.suffix(8)
        if !past.isEmpty {
            panel("Geçmiş sözleşmeler", OriginsTheme.dim) {
                ForEach(Array(past.reversed())) { c in
                    HStack {
                        Text(c.title).font(.callout).lineLimit(1)
                        Spacer()
                        Text(["COMPLETED": "✓ +\(c.reward)", "FAILED": "BAŞARISIZ", "REJECTED": "REDDEDİLDİ", "EXPIRED": "SÜRESİ DOLDU"][c.status] ?? c.status)
                            .font(.caption.monospaced()).foregroundStyle(c.status == "COMPLETED" ? OriginsTheme.phosphor : OriginsTheme.dim)
                    }
                }
            }
        }
    }

    // MARK: Görevler ve iletişim
    @ViewBuilder private func questsPane(_ s: RPGState) -> some View {
        let contracts = s.contracts ?? []
        let active = contracts.filter { $0.status == "ACCEPTED" }
        panel("Aktif görevler", theme.accent) {
            if active.isEmpty { Text("Aktif görev yok. İş; yerleşke yönetimi, bir işveren ya da bir NPC ile kurduğun temaslardan gelir.").font(.callout).foregroundStyle(OriginsTheme.dim) }
            ForEach(active) { c in
                contractRow(c) {
                    let pr = c.progress ?? 0
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text("İlerleme").font(.caption).foregroundStyle(OriginsTheme.dim); Spacer(); Text("%\(pr)").font(.caption.monospaced()).foregroundStyle(theme.accent) }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(theme.accent).frame(width: g.size.width * CGFloat(pr) / 100)
                            }
                        }.frame(height: 6)
                    }
                    HStack {
                        Button { Task { await rpg.runContract(c.id) } } label: { Label("Çalış", systemImage: "play.fill") }
                            .buttonStyle(TerminalButtonStyle(accent: theme.accent))
                        Button { draft.extraPerson = c.employer; draft.extraChannel = "AUTO"; section = "SAHNE"; compactPane = "KARARLAR" } label: { Label("İşverenle konuş", systemImage: "bubble.left.and.bubble.right") }
                            .buttonStyle(TerminalButtonStyle(accent: theme.accent2))
                        Button(role: .destructive) { rpg.economy { try RPGEconomy.reject(c.id, &$0) } } label: { Text("Çekil") }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.blood))
                    }
                    .disabled(rpg.busy || s.combat)
                }
            }
        }

        let offers = contracts.filter { $0.status == "OFFERED" }
        panel("Bekleyen teklifler", theme.accent2) {
            if offers.isEmpty { Text("Teklif yok. Biri sana iş teklif ettiğinde burada görünür.").font(.callout).foregroundStyle(OriginsTheme.dim) }
            ForEach(offers) { c in
                contractRow(c) {
                    HStack {
                        Button { rpg.economy { try RPGEconomy.accept(c.id, &$0) } } label: { Text("Kabul") }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.phosphor))
                        Button { counterTarget = counterTarget == c.id ? nil : c.id; counterPct = 10; counterMsg = "" } label: { Text(c.negotiated ? "Pazarlık yapıldı" : "Karşı teklif") }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.gold)).disabled(c.negotiated)
                        Button { rpg.economy { try RPGEconomy.reject(c.id, &$0) } } label: { Text("Reddet") }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.dim))
                    }
                    .disabled(rpg.busy)
                    if counterTarget == c.id {
                        VStack(alignment: .leading, spacing: 8) {
                            Stepper("İstenen artış: %\(counterPct) → \(Int((Double(c.reward) * (1 + Double(counterPct) / 100)).rounded())) CR", value: $counterPct, in: 5...25, step: 5)
                                .font(.callout)
                            TextField("\(c.employer)'a ne söylüyorsun? (\(RPGLiving.channel(for: c.employer, s)))", text: $counterMsg, axis: .vertical)
                                .lineLimit(2...4).padding(10)
                                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                            Text("Sonucu İletişim/Diplomasi zarı belirler; istek büyüdükçe zorlaşır. \(c.employer) cevabı sahnede verir.").font(.caption).foregroundStyle(OriginsTheme.dim)
                            Button("Teklifi ilet") { let id = c.id, p = counterPct, m = counterMsg; counterTarget = nil; Task { await rpg.counterOffer(id, percent: p, message: m) } }
                                .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.gold))
                                .disabled(rpg.busy || counterMsg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }

        let reqs = s.requests ?? []
        panel("VEGA · araştır, bul, haber ver", Color(red: 0.45, green: 0.85, blue: 1.0)) {
            TextField("Örn. yerleşke yönetimine ulaşabileceğim bir kanal bul, sağlam bir pazar var mı araştır…", text: $researchText, axis: .vertical)
                .lineLimit(2...4).padding(10)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
            Button("VEGA'ya ilet") { let t = researchText; rpg.economy { try RPGLiving.research(t, &$0) }; researchText = "" }
                .buttonStyle(TerminalButtonStyle(accent: Color(red: 0.45, green: 0.85, blue: 1.0)))
                .disabled(rpg.busy || researchText.trimmingCharacters(in: .whitespacesAndNewlines).count < 6)
            ForEach(Array(reqs.filter { $0.kind == "RESEARCH" }.suffix(8).reversed())) { r in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(r.text).font(.callout).lineLimit(2)
                        Spacer()
                        Text(r.status == "PENDING" ? "~\(RPGState.time(r.dueMinute))" : r.status == "DONE" ? "BULUNDU" : r.status == "FAILED" ? "SONUÇSUZ" : "İPTAL")
                            .font(.caption.monospaced()).foregroundStyle(r.status == "DONE" ? OriginsTheme.phosphor : OriginsTheme.dim)
                    }
                    if !r.result.isEmpty { Text(r.result).font(.caption).foregroundStyle(OriginsTheme.text.opacity(0.85)) }
                    if r.status == "PENDING" {
                        Button("İptal") { rpg.economy { try RPGLiving.cancel(r.id, &$0) } }.font(.caption).buttonStyle(.plain).foregroundStyle(OriginsTheme.dim)
                    }
                }
                .padding(.vertical, 4)
            }
            Text("Sonuç, oyun saati o zamana geldiğinde sahnede VEGA tarafından bildirilir.").font(.caption2).foregroundStyle(OriginsTheme.dim)
        }

        let reservations = reqs.filter { $0.kind == "RESERVE" && $0.status == "RESERVED" }
        if !reservations.isEmpty {
            panel("Rezervasyonlar", OriginsTheme.phosphor) {
                ForEach(reservations) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.text).font(.callout)
                            Text("\(r.target) · \(r.price * r.qty) CR · son gün \(r.expiresDay)").font(.caption2.monospaced()).foregroundStyle(OriginsTheme.dim)
                        }
                        Spacer()
                        Button("Teslim al") { rpg.economy { try RPGLiving.collect(r.id, &$0) } }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.phosphor)).disabled(!RPGEconomy.marketOpen(s) || rpg.busy)
                        Button("İptal") { rpg.economy { try RPGLiving.cancel(r.id, &$0) } }
                            .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.dim)).disabled(rpg.busy)
                    }
                }
            }
        }

        panel("Temaslar", OriginsTheme.dim) {
            ForEach(RPGLiving.contacts(s)) { c in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.system(size: 15, weight: .semibold))
                        Text(c.role.capitalized + (c.note.isEmpty ? "" : " · " + c.note)).font(.caption).foregroundStyle(OriginsTheme.dim).lineLimit(1)
                    }
                    Spacer()
                    chip((s.present ?? []).contains(c.name) ? "YANINDA" : c.channel.uppercased(), (s.present ?? []).contains(c.name) ? OriginsTheme.phosphor : OriginsTheme.dim)
                }
            }
        }
        .onAppear { rpg.ensureBoard() }
    }

    private func contractRow<T: View>(_ c: RPGContract, @ViewBuilder actions: () -> T) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(OriginsTheme.text)
                    Text(c.employer + (c.source == "STORY" ? " · sahneden" : " · pano")).font(.caption).foregroundStyle(OriginsTheme.dim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(c.reward) CR").font(.system(size: 18, weight: .heavy)).foregroundStyle(OriginsTheme.gold)
                    Text("\(c.code) · \(RPGEconomy.tierNames[min(5, c.tier)])").font(.caption.monospaced()).foregroundStyle(OriginsTheme.riskColor(c.risk))
                }
            }
            HStack(spacing: 6) {
                chip("~\(c.minutes) dk", OriginsTheme.dim)
                if c.scope > 1 { chip("GENİŞ ×\(String(format: "%.2f", c.scope))", theme.accent2) }
                if c.urgency > 1 { chip("ACİL ×\(String(format: "%.2f", c.urgency))", OriginsTheme.ember) }
                if c.status == "OFFERED" { chip("SON GÜN \(c.expiresDay)", OriginsTheme.dim) }
            }
            actions()
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func marketRow(_ item: MarketItem, _ s: RPGState, open: Bool, vendors: [RPGContact]) -> some View {
        let price = RPGEconomy.price(item, s)
        let left = RPGEconomy.remaining(item, s)
        let owned = s.inventory[item.name] ?? 0
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 15, weight: .semibold))
                Text("\(item.id) · \(item.pack) · stok \(left)\(owned > 0 ? " · sende \(owned)" : "")").font(.caption2.monospaced()).foregroundStyle(OriginsTheme.dim)
            }
            Spacer()
            Text(price == 0 ? "DESTEK" : "\(price) CR").font(.system(size: 14, weight: .bold)).foregroundStyle(price == 0 ? OriginsTheme.phosphor : OriginsTheme.gold)
            if open {
                Button(price == 0 ? "Al" : "Satın al") { rpg.economy { try RPGEconomy.buy(item, qty: 1, &$0) } }
                    .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.phosphor))
                    .disabled(left == 0 || price > s.credits || rpg.busy)
                if owned > 0 && item.base > 0 {
                    Button("Sat \(RPGEconomy.sellPrice(item, s))") { rpg.economy { try RPGEconomy.sell(item, &$0) } }
                        .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.gold)).disabled(rpg.busy)
                }
            } else if !vendors.isEmpty && item.base > 0 {
                Menu("Ayırt") {
                    ForEach(vendors) { v in Button(v.name) { rpg.economy { try RPGLiving.reserve(item, qty: 1, vendor: v.name, &$0) } } }
                }
                .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.phosphor))
                .disabled(left == 0 || rpg.busy)
            }
        }
        .padding(.vertical, 4)
    }

    private func campaignHeader(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                chip("TURN \(s.turn)", theme.accent)
                chip("DAY \(s.day)", theme.accent)
                if s.combat { chip("ROUND \(s.round)", OriginsTheme.blood) }
                Spacer()
                Text("\(s.date) · \(RPGState.time(s.minute)) · \(s.block)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent2)
            }
            Text(s.location)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(OriginsTheme.text)
            HStack(spacing: 10) {
                Text("SLAYER ORIGINS\(rpg.version.isEmpty ? "" : " · " + rpg.version)").foregroundStyle(OriginsTheme.blood.opacity(0.85))
                Text("CAMPAIGN \(String(s.campaignID.prefix(8))) · REV \(s.revision)").foregroundStyle(OriginsTheme.dim)
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1)
            Button("SAVE · checkpoint") { rpg.manualCheckpoint() }.disabled(rpg.busy || s.pending != nil)
            if !s.checkpoint.isEmpty { Text("CHECKPOINT: \(s.checkpoint)").font(.caption).foregroundStyle(OriginsTheme.gold) }
        }
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(1.5)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(0.45), lineWidth: 1))
    }

    private func meters(_ s: RPGState) -> some View {
        let xpLow = RPGState.xpThreshold(s.level), xpHigh = RPGState.xpThreshold(s.level + 1)
        return HStack(spacing: 10) {
            meter("HP", "\(s.hp)/\(s.maxHP)", Double(s.hp), Double(max(s.maxHP, 1)), OriginsTheme.blood)
            meter("EN", "\(s.energy ?? 100)/100", Double(s.energy ?? 100), 100, OriginsTheme.phosphor)
            meter("XP · L\(s.level)", "\(s.xp)", Double(s.xp - xpLow), Double(max(xpHigh - xpLow, 1)), OriginsTheme.gold)
            VStack(alignment: .leading, spacing: 6) {
                HUDLabel(text: "Kredi", color: OriginsTheme.phosphor)
                Text("\(s.credits) CR").font(.system(size: 18, weight: .bold, design: .monospaced))
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).hudFrame(OriginsTheme.phosphor)
        }
    }

    private func meter(_ name: String, _ value: String, _ current: Double, _ total: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HUDLabel(text: name, color: color)
                Spacer()
                Text(value).font(.system(size: 15, weight: .bold, design: .monospaced))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(color.opacity(0.12))
                    Rectangle().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * CGFloat(min(max(current / total, 0), 1)))
                        .shadow(color: color.opacity(0.7), radius: 4)
                }
            }
            .frame(height: 5)
        }
        .padding(10).frame(maxWidth: .infinity).hudFrame(color)
    }

    private static func isSpeaker(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "*", with: "")
        return !t.isEmpty && t == t.uppercased(with: Locale(identifier: "tr_TR")) && t.allSatisfy { $0.isLetter || $0 == " " || $0 == "-" || $0 == "." }
    }

    private func sceneCard(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if s.combat { PulseDot(color: OriginsTheme.blood) }
                HUDLabel(text: s.combat ? "Çatışma" : "Hikâye", color: theme.accent, icon: s.combat ? "bolt.fill" : "book.closed")
                Spacer()
                Text("DAY \(s.day) · \(RPGState.time(s.minute))").font(.system(size: 11, design: .monospaced)).foregroundStyle(OriginsTheme.dim)
            }
            let shown = rpg.busy && !rpg.liveScene.isEmpty ? rpg.liveScene : s.scene
            if shown.isEmpty {
                Text("Açılış bekleniyor.").foregroundStyle(OriginsTheme.dim)
            } else {
                ForEach(Array(shown.components(separatedBy: .newlines)
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.enumerated()), id: \.offset) { _, line in
                    if let split = line.firstIndex(of: ":"), split != line.startIndex,
                       line.distance(from: line.startIndex, to: split) <= 24, Self.isSpeaker(String(line[..<split])) {
                        let speaker = String(line[..<split]).uppercased()
                        let color = OriginsTheme.speakerColor(speaker)
                        HStack(alignment: .top, spacing: 12) {
                            Rectangle().fill(color).frame(width: 3).shadow(color: color.opacity(0.8), radius: 4)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(speaker).font(.system(size: 13, weight: .heavy)).tracking(1.5).foregroundStyle(color)
                                Text(String(line[line.index(after: split)...]).trimmingCharacters(in: .whitespaces))
                                    .font(.system(size: 18)).lineSpacing(5).textSelection(.enabled)
                            }
                        }
                        .padding(.vertical, 10).padding(.trailing, 10).padding(.leading, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        Text(line).font(.system(size: 18)).lineSpacing(7)
                            .foregroundStyle(OriginsTheme.text)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if rpg.busy && !rpg.liveScene.isEmpty { BlinkingCursor(color: theme.accent2) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudFrame(theme.accent, fill: OriginsTheme.panel)
    }

    private func receiptCard(_ r: RPGReceipt) -> some View {
        panel("Son eylem · sonuç", OriginsTheme.phosphor) {
            HStack(spacing: 8) {
                chip("\(r.afterMinute - r.beforeMinute) DK", theme.accent2)
                chip(String(format: "XP %+d", r.xpDelta), OriginsTheme.gold)
                chip(String(format: "HP %+d", r.hpDelta), OriginsTheme.blood)
                chip(String(format: "CR %+d", r.creditsDelta), OriginsTheme.phosphor)
            }
            Text("TURN \(r.beforeTurn) → \(r.afterTurn) · \(r.locationChanged ? "konum değişti" : "konum aynı") · \(r.newNotes) yeni kayıt")
                .font(.caption.monospaced()).foregroundStyle(OriginsTheme.dim)
            DisclosureGroup("Uygulanan karar paketi") { Text(r.command).font(.caption).textSelection(.enabled) }
                .font(.caption).tint(OriginsTheme.dim)
        }
    }

    private func panel<T: View>(_ title: String, _ color: Color, @ViewBuilder content: () -> T) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HUDLabel(text: title, color: color)
            content()
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .hudFrame(color, fill: OriginsTheme.panel)
    }

    private func hud(_ s: RPGState) -> some View {
        panel("Character HUD", OriginsTheme.gold) {
            Text("ZİHNİCAN KABUKÇU").font(.system(size: 18, weight: .heavy, design: .monospaced)).tracking(2)
            Text("Reality Displaced Civilian · başlangıç statüsü").font(.caption).foregroundStyle(OriginsTheme.dim)
            Text("LEVEL \(s.level) · XP \(s.xp) · NEXT \(RPGState.xpThreshold(s.level + 1) - s.xp) · CR \(s.credits)").font(.callout.monospaced())
            Text("KILL \(s.personalKills) · TEAM \(s.teamKills) · DIVINITAS LOCKED").font(.caption.monospaced()).foregroundStyle(OriginsTheme.dim)
            DisclosureGroup("ENVANTER") {
                if s.inventory.isEmpty { Text("Boş").foregroundStyle(OriginsTheme.dim) }
                else { ForEach(s.inventory.keys.sorted(), id: \.self) { k in Text("\(k) × \(s.inventory[k] ?? 0)").font(.callout.monospaced()) } }
            }
            DisclosureGroup("BECERİLER") {
                ForEach(s.skills.keys.sorted(), id: \.self) { k in
                    Text("\(k): \(s.skills[k] ?? 0) · SXP \(s.skillXP[k] ?? 0)").font(.caption.monospaced())
                }
            }
        }
    }

    private func registries(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            panel("Elara Voss", OriginsTheme.speakerColor("ELARA")) {
                Text(s.knownNPCs.contains(where: { $0.lowercased().contains("elara") }) ? "Tanışıldı / gözlem kaydı mevcut" : "UNKNOWN").font(.callout)
                notes(s, ["SOCIAL", "RELATION"], filter: "Elara")
            }
            panel("Doom Slayer", OriginsTheme.speakerColor("SLAYER")) {
                Text(s.knownNPCs.contains(where: RPGEngine.isSlayer) ? "Gözlem kaydı mevcut" : "UNKNOWN").font(.callout)
                notes(s, ["ARRIVAL", "SOCIAL"], filter: "Slayer")
            }
            panel("Müttefikler ve ilişkiler", OriginsTheme.phosphor) {
                Text(s.knownNPCs.isEmpty ? "Henüz kayıt yok" : s.knownNPCs.joined(separator: ", ")).font(.callout)
                ForEach((s.actors ?? []).filter{(s.present ?? []).contains($0.name) && $0.state != "DORMANT"},id: \.id) { actor in
                    Text(actor.name+" · "+actor.activity+(actor.hp.map{" · HP \($0)/\(actor.maxHP ?? $0)"} ?? "")).font(.caption)
                }
                notes(s, ["RELATION", "VOICE", "NPC KNOWLEDGE"])
            }
            panel("Düşmanlar / Nemesis", OriginsTheme.blood) {
                Text(RPGEngine.visibleHostiles(s).isEmpty ? "Aktif hedef kaydı yok" : RPGEngine.visibleHostiles(s).joined(separator: ", ")).font(.callout)
                notes(s, ["HOSTILE", "NEMESIS"])
            }
            panel("Görevler ve araştırma", Color(red: 0.70, green: 0.55, blue: 1.0)) { notes(s, ["RESEARCH", "PRODUCTION", "TRAINING"]) }
            panel("Yerleşkeler", Color(red: 0.45, green: 0.70, blue: 1.0)) { notes(s, ["SETTLEMENT", "FACTION", "SUPPORT"]) }
            panel("Paralel operasyonlar", Color(red: 0.45, green: 0.70, blue: 1.0)) { notes(s, ["OPERATION"]) }
            panel("Yaşayan dünya ve raporlar", OriginsTheme.dim) { notes(s, ["WORLD", "MESSAGE", "TRANSIT", "ARRIVAL", "CUSTODY", "ECONOMY"]) }
        }
    }

    private func notes(_ s: RPGState, _ categories: [String], filter: String = "") -> some View {
        let list = s.notes.filter { categories.contains($0.category) && (filter.isEmpty || $0.text.localizedCaseInsensitiveContains(filter)) }.suffix(4)
        return VStack(alignment: .leading, spacing: 6) {
            if list.isEmpty { Text("Kayıt yok / UNKNOWN").font(.caption).foregroundStyle(OriginsTheme.dim) }
            else {
                ForEach(Array(list)) { n in
                    HStack(alignment: .top, spacing: 8) {
                        Text("T\(n.turn)").font(.caption2.monospaced()).foregroundStyle(OriginsTheme.dim)
                        Text(n.text).font(.callout).textSelection(.enabled)
                    }
                }
            }
        }
    }

    // MARK: Karar paneli

    private func decisionPane(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if s.combat { PulseDot(color: OriginsTheme.blood) }
                Text(s.combat ? "MUHAREBE" : "KARAR MERKEZİ")
                    .font(.system(size: 20, weight: .black)).tracking(2)
                    .foregroundStyle(theme.accent).shadow(color: theme.accent.opacity(0.5), radius: 6)
                Spacer()
                if s.pending == nil && s.opened && !s.combat && s.hp > 0 {
                    Button(s.autonomousFlow == true ? "Seçim modu" : "GM akışı") { rpg.setFlow(s.autonomousFlow != true, draft: draft) }
                        .buttonStyle(TerminalButtonStyle(accent: theme.accent2)).disabled(rpg.busy)
                }
            }
            if s.hp == 0 && s.criticalHealth == "DOWN" {
                Text("YERDE · KAN KAYBI").font(.title.bold()).foregroundStyle(OriginsTheme.blood)
                Button("Kritik bekleme · kan kaybı kontrolü") { rpg.criticalWait() }.disabled(rpg.busy)
                Button("Mümkünse fiziksel yardım iste") {rpg.criticalWait(requestAid:true)}.disabled(rpg.busy)
            } else if s.hp==0 && s.criticalHealth=="STABILIZED" {
                Text("STABILIZED · HP 0 · İleri tıbbi yardım gerekiyor").foregroundStyle(OriginsTheme.gold)
            } else if s.hp == 0 {
                Text("PERMANENT DEATH").font(.system(size: 34, weight: .black, design: .monospaced)).foregroundStyle(OriginsTheme.blood)
                    .shadow(color: OriginsTheme.blood, radius: 12)
                Spacer()
            } else if s.pending != nil {
                panel("Bekleyen işlem", OriginsTheme.ember) {
                    Text("Karar ve zarlar kayıtlı. Yeniden deneme aynı zarları kullanır.").font(.callout)
                    Button("SÜRDÜR ▸") { Task { await rpg.execute(draft) } }.buttonStyle(PrimeButtonStyle(theme: theme)).disabled(rpg.busy)
                }
                Spacer()
            } else if !s.opened {
                Button("AÇILIŞA DEVAM ▸") { Task { await rpg.execute(RPGDraft(), opening: true) } }
                    .buttonStyle(PrimeButtonStyle(theme: theme)).disabled(rpg.busy)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if s.combat { combatPanel(s) } else if s.autonomousFlow == true { flowPanel(s) } else { normalPanel(s) }
                        if !s.combat {
                            DisclosureGroup("Fizyoloji / rutin") {
                                let phys=s.physiology ?? RPGPhysiology()
                                Text("Açlık \(phys.hunger) · Susuzluk \(phys.thirst) · Uyku ihtiyacı \(phys.sleepNeed) · Yorgunluk \(phys.physicalFatigue) · EN \(s.energy ?? 100)").font(.caption)
                                ForEach(["Dinlen 5 dk","Dinlen 30 dk","Öğün","Su","Medkit","Zırh onar","Kalkan şarj"],id:\.self) { action in
                                    Button(action) {rpg.routine(action)}.buttonStyle(TerminalButtonStyle(accent: theme.accent2))
                                }
                            }
                        }
                        panel("GM talimatı", OriginsTheme.dim) {
                            editor("Oyun dışı talimat", $draft.gm)
                            DisclosureGroup("Geliştirici: manuel zar denetimi") {
                                Text("Eşik motorun sabit formülüyle hesaplanır.")
                            }
                            .font(.caption).tint(OriginsTheme.dim)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .disabled(rpg.busy)
                if s.autonomousFlow == true && !s.combat { flowFooter(s) } else { executePanel(s) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hudFrame(theme.accent, fill: OriginsTheme.panel.opacity(0.6))
    }

    private func dialogueBinding(_ id: UUID) -> Binding<String> {
        Binding(get: { draft.dialogues[id.uuidString] ?? "" }, set: { draft.dialogues[id.uuidString] = $0 })
    }

    private func toggle(_ id: UUID, _ parallel: Bool) {
        if parallel {
            if let i = draft.parallel.firstIndex(of: id) { draft.parallel.remove(at: i) } else { draft.parallel.append(id) }
        } else {
            if let i = draft.personal.firstIndex(of: id) { draft.personal.remove(at: i) } else { draft.personal.append(id) }
        }
    }

    private func choiceCard(_ c: RPGChoice, _ s: RPGState, parallel: Bool, index: Int) -> some View {
        let selected = (parallel ? draft.parallel : draft.personal).contains(c.id)
        let order = draft.personal.compactMap { id in s.choices.first { $0.id == id } }
        let before = order.prefix(while: { $0.id != c.id }).reduce(0) { $0 + $1.minutes }
        let start = s.minute + (parallel ? 0 : before)
        let accent = parallel ? Color(red: 0.45, green: 0.70, blue: 1.0) : theme.accent
        return VStack(alignment: .leading, spacing: 6) {
            Button { toggle(c.id, parallel) } label: {
                HStack(alignment: .top, spacing: 14) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .frame(width: 34, height: 34)
                        .foregroundStyle(selected ? Color.black : accent)
                        .background(selected ? accent : accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(accent.opacity(0.5), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 7) {
                        Text(c.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(OriginsTheme.text)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 10) {
                            Label("\(c.minutes) dk", systemImage: "clock").foregroundStyle(OriginsTheme.dim)
                            Text(c.risk).foregroundStyle(OriginsTheme.riskColor(c.risk))
                            if !c.person.isEmpty { Label(c.person, systemImage: "person").foregroundStyle(OriginsTheme.dim) }
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        if selected {
                            Text("\(RPGState.time(start)) → \(RPGState.time(start + c.minutes))")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(accent)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? accent.opacity(0.16) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? accent.opacity(0.95) : Color.white.opacity(0.10), lineWidth: selected ? 1.5 : 1))
                .shadow(color: selected ? accent.opacity(0.35) : .clear, radius: 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if selected && !c.person.isEmpty { editor("\(c.person) · diyalog", dialogueBinding(c.id)) }
        }
    }

    private func normalPanel(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            panel("Ne yapıyorsun?", theme.accent2) {
                TextField("Ne yaptığını ya da ne söylediğini kendi sözlerinle yaz…", text: $draft.free, axis: .vertical)
                    .lineLimit(2...6)
                    .font(.system(size: 17))
                    .padding(12)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.accent2.opacity(0.35), lineWidth: 1))
                if !draft.free.isEmpty { Stepper("Tahmini süre: \(draft.freeMinutes) dk", value: $draft.freeMinutes, in: 5...360, step: 5).font(.callout) }
            }
            panel("Öneriler", theme.accent) {
                if s.choices.isEmpty { Text("Bu an için öneri yok; yukarıya kendi hamleni yaz.").font(.caption).foregroundStyle(OriginsTheme.dim) }
                ForEach(Array(s.choices.enumerated()), id: \.element.id) { i, c in choiceCard(c, s, parallel: false, index: i) }
            }
            if !s.parallelChoices.isEmpty || !draft.customOperation.isEmpty {
                panel("Paralel operasyonlar", Color(red: 0.45, green: 0.70, blue: 1.0)) {
                    ForEach(Array(s.parallelChoices.enumerated()), id: \.element.id) { i, c in choiceCard(c, s, parallel: true, index: i) }
                    editor("Özel görev / kişi / süre", $draft.customOperation)
                }
            }
            dialoguePanel(s)
            if !draft.personal.isEmpty || !draft.free.isEmpty {
                panel("Eylem sırası", OriginsTheme.gold) {
                    ForEach(Array(draft.personal.enumerated()), id: \.element) { i, id in
                        if let c = s.choices.first(where: { $0.id == id }) {
                            HStack {
                                Text("\(i + 1). \(c.title)").font(.callout)
                                Spacer()
                                Button { if i > 0 { draft.personal.swapAt(i, i - 1) } } label: { Image(systemName: "arrow.up") }.disabled(i == 0)
                                Button { if i + 1 < draft.personal.count { draft.personal.swapAt(i, i + 1) } } label: { Image(systemName: "arrow.down") }.disabled(i + 1 >= draft.personal.count)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    let personal = draft.personal.compactMap { id in s.choices.first { $0.id == id } }.reduce(0) { $0 + $1.minutes } + (draft.free.isEmpty ? 0 : draft.freeMinutes)
                    Text("Kişisel süre \(personal) dk · bitiş \(RPGState.time(s.minute + personal))").font(.caption.monospaced()).foregroundStyle(OriginsTheme.dim)
                    Toggle("Ana karar bloğunu bitir", isOn: $draft.finishBlock).font(.callout)
                }
            }
        }
    }

    private func dialoguePanel(_ s: RPGState) -> some View {
        panel(s.combat ? "Savaş iletişimi" : "Karakterle konuş", Color(red: 0.45, green: 0.85, blue: 1.0)) {
            HStack {
                Picker("Kişi", selection: $draft.extraPerson) {
                    Text("Kişi seç").tag("")
                    ForEach(RPGLiving.talkTargets(s), id: \.name) { t in Text("\(t.name) · \(t.channel)").tag(t.name) }
                }
                Picker("Kanal", selection: $draft.extraChannel) { ForEach(["AUTO", "Yüz yüze", "VEGA", "Telsiz"], id: \.self) { Text($0 == "AUTO" ? "Otomatik" : $0) } }
            }
            editor("Mesaj", $draft.extraMessage)
            Button("+ Mesajı ekle") {
                draft.extraDialogues.append("\(draft.extraPerson) [\(draft.extraChannel)]: \(draft.extraMessage)"); draft.extraMessage = ""
            }
            .buttonStyle(TerminalButtonStyle(accent: Color(red: 0.45, green: 0.85, blue: 1.0)))
            .disabled(draft.extraPerson.isEmpty || draft.extraMessage.isEmpty)
            ForEach(Array(draft.extraDialogues.enumerated()), id: \.offset) { i, message in
                HStack { Text(message).font(.caption); Spacer(); Button(role: .destructive) { draft.extraDialogues.remove(at: i) } label: { Image(systemName: "trash") } }
            }
        }
    }

    private func combatPanel(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            panel("Hedefler", OriginsTheme.blood) {
                FlowLayout(spacing: 8) {
                    ForEach(RPGEngine.visibleHostiles(s), id: \.self) { h in
                        let on = draft.target == h
                        Button {
                            draft.target = on ? "" : h
                            if draft.target == h && draft.primary != "FIRING RETREAT" { draft.primary = "ATTACK" }
                        } label: {
                            Label("\(h) · HP \(s.enemyHealth?[h] ?? RPGCombatBalance.health(h))", systemImage: on ? "scope" : "circle.dashed")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(on ? Color.black : OriginsTheme.blood)
                                .background(on ? OriginsTheme.blood : OriginsTheme.blood.opacity(0.10), in: RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(OriginsTheme.blood.opacity(0.7), lineWidth: 1))
                                .shadow(color: on ? OriginsTheme.blood : .clear, radius: 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if RPGEngine.visibleHostiles(s).isEmpty { Text("Görünür hedef yok.").font(.caption).foregroundStyle(OriginsTheme.dim) }
            }
            panel("Eylem", OriginsTheme.ember) {
                Picker("Ana eylem", selection: $draft.primary) { ForEach(["ATTACK", "DEFEND", "RETREAT", "FIRING RETREAT", "SPECIAL ACTION"], id: \.self) { Text($0) } }
                    .pickerStyle(.segmented)
                Picker("Ekipman", selection: $draft.equipment) { Text("Silahsız").tag(""); ForEach(s.inventory.keys.sorted(), id: \.self) { Text($0).tag($0) } }
                Picker("Yoğunluk", selection: $draft.intensity) { ForEach(["AUTO", "NORMAL", "INTENSIVE", "ULTRA-INTENSIVE"], id: \.self) { Text($0) } }
                    .disabled(!["ATTACK", "FIRING RETREAT"].contains(draft.primary))
                ForEach(["RELOAD", "Zırh / kalkan kuşan", "Yardım / destek"], id: \.self) { a in
                    Toggle(a, isOn: Binding(get: { draft.auxiliary.contains(a) },
                                            set: { v in if v { draft.auxiliary.append(a) } else { draft.auxiliary.removeAll { $0 == a } } }))
                        .font(.callout)
                }
                Stepper("MULTI: \(draft.attackCount ?? 1)", value: Binding(get: { draft.attackCount ?? 1 }, set: { draft.attackCount=$0==1 ? nil:$0 }), in:1...5)
                let weaponID=s.statBank?.weapon(draft.equipment)?.id ?? ""
                let magazine=s.loadout?.magazines[weaponID] ?? 0
                Text("AP \(s.loadout?.ap ?? 0) · SP \(s.loadout?.sp ?? 0) · Şarjör \(magazine)").font(.caption.monospaced())
                editor("Serbest eylem / savaş narası", $draft.free)
                if ["ATTACK","FIRING RETREAT"].contains(draft.primary) {
                    ForEach(["NORMAL","INTENSIVE","ULTRA"],id:\.self) { mode in
                        let plan=RPGCombatBalance.plan(draft.equipment,mode:mode,state:s)
                        Text("\(mode) · D: \(plan.damage) · T: \(plan.threshold) · EN: \(plan.energy) / \(s.energy ?? 100) · Kaynak: \(plan.cost ?? 0)").font(.caption.monospaced())
                    }
                }
                Text("ROUND: \(draft.primary)\(draft.target.isEmpty ? "" : " → " + draft.target)").font(.caption.monospaced()).foregroundStyle(OriginsTheme.ember)
            }
            dialoguePanel(s)
        }
    }

    private func flowPanel(_ s: RPGState) -> some View {
        panel("GM akışı", theme.accent2) {
            Text("Konuşabilir veya yalnızca izleyebilirsin. NPC’ler kendi kararlarını alır; senin hareketlerini sen belirlersin.").font(.caption).foregroundStyle(OriginsTheme.dim)
            Picker("Konuşulan kişi", selection: $draft.extraPerson) {
                Text("Sahneye seslen").tag("")
                ForEach(RPGLiving.talkTargets(s), id: \.name) { t in Text("\(t.name) · \(t.channel)").tag(t.name) }
            }
            editor("Sözlerin", $draft.extraMessage, height: 125)
        }
    }

    private func flowFooter(_ s: RPGState) -> some View {
        VStack(spacing: 8) {
            Button { submitFlow("SPEAK") } label: { Text("KONUŞ ▸") }
                .buttonStyle(PrimeButtonStyle(theme: theme))
                .disabled(rpg.busy || draft.extraMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            HStack {
                Button("Sahneyi izle") { submitFlow("CONTINUE") }
                    .disabled(rpg.busy || !draft.extraMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(draft.extraMessage.isEmpty ? "Konuşmayı bitir" : "Son sözü gönder, bitir") { submitFlow("END") }
                    .disabled(rpg.busy)
                Button("Temizle") { draft = RPGDraft(); rpg.saveDraft(draft) }.disabled(rpg.busy)
            }
            .buttonStyle(TerminalButtonStyle(accent: theme.accent2))
            if !draft.gm.isEmpty {
                Button("GM talimatını gönder") { let d = draft; Task { await rpg.execute(d) } }
                    .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.dim))
                    .disabled(rpg.busy || !draft.extraMessage.isEmpty)
            }
        }
    }

    private func submitFlow(_ action: String) { var d = draft; d.flowAction = action; let command = d; Task { await rpg.execute(command) } }

    private func executePanel(_ s: RPGState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(draft.personal.count) kişisel · \(draft.parallel.count) paralel · \(draft.extraDialogues.count + (draft.extraMessage.isEmpty ? 0 : 1)) mesaj")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(OriginsTheme.dim)
            HStack(spacing: 10) {
                Button { draft = RPGDraft(); rpg.saveDraft(draft) } label: { Image(systemName: "xmark") }
                    .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.dim)).accessibilityLabel("Taslağı temizle")
                Button { rpg.saveDraft(draft) } label: { Image(systemName: "square.and.arrow.down") }
                    .buttonStyle(TerminalButtonStyle(accent: OriginsTheme.dim)).accessibilityLabel("Taslağı kaydet")
                Button { let d = draft; Task { await rpg.execute(d) } } label: { Text(s.combat ? "EXECUTE ROUND ▸" : "EXECUTE ALL ▸") }
                    .buttonStyle(PrimeButtonStyle(theme: theme))
            }
            .disabled(rpg.busy)
        }
    }

    private func editor(_ label: String, _ text: Binding<String>, height: CGFloat = 64) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HUDLabel(text: label, color: OriginsTheme.dim)
            TextEditor(text: text)
                .font(.system(size: 15))
                .frame(minHeight: height, maxHeight: height + 50)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: Ayarlar

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                AIEngineSettingsSections(engine: ai)
                Section("Oyun") {
                    LabeledContent("Kampanya klasörü", value: rpg.linked ? "Bağlı" : "Seçilmedi")
                    Button("Klasörü değiştir") { settingsOpen = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { picker = true } }
                    Text("Anlatıyı seçili model yazar; seçenek çıkarma ve özetler yardımcı modelle yapılır. Kurallar, zar, saat ve kayıt uygulamanın kodundadır.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("SLAYER ORIGINS · Ayarlar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { settingsOpen = false } } }
        }
        .preferredColorScheme(.dark)
    }
}

/// Hedef düğmeleri için basit akış yerleşimi.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += row + spacing; x = 0; row = 0 }
            x += s.width + spacing; row = max(row, s.height); widest = max(widest, x)
        }
        return CGSize(width: min(widest, maxW), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}
