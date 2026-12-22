import SwiftUI
import Charts
import UIKit

/// All controls are native SwiftUI. The model supplies bounded data, not executable code.
struct AssistantMessageContent: View {
    let text: String
    var streaming = false
    var sourceID: UUID? = nil
    var active = false
    var drafts: [String: InterfaceDraft] = [:]
    var onDraft: (String, InterfaceDraft) -> Void = { _, _ in }
    var onSend: (String, String, InterfaceDraft) -> Bool = { _, _, _ in false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(InterfaceMessageParser.parse(text, streaming: streaming).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .prose(let value):
                    if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        MarkdownView(text: value).textSelection(.enabled)
                    }
                case .panel(let panel):
                    DynamicInterfaceView(panel: panel, sourceID: sourceID, saved: drafts[panel.id], active: active && !streaming && sourceID != nil,
                                         onDraft: { onDraft(panel.id, $0) }, onSend: { action, draft in onSend(panel.id, action, draft) })
                        .id(panel.id)
                case .pending:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Etkileşimli ekran hazırlanıyor…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct DynamicInterfaceView: View {
    let panel: DynamicInterface
    let sourceID: UUID?
    let saved: InterfaceDraft?
    let active: Bool
    let onDraft: (InterfaceDraft) -> Void
    let onSend: (String, InterfaceDraft) -> Bool
    @State private var draft: InterfaceDraft
    @State private var saveTask: Task<Void, Never>?
    @State private var sending = false
    @State private var feedback = ""
    @State private var remoteConflict = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(panel: DynamicInterface, sourceID: UUID?, saved: InterfaceDraft?, active: Bool,
         onDraft: @escaping (InterfaceDraft) -> Void, onSend: @escaping (String, InterfaceDraft) -> Bool) {
        self.panel = panel
        self.sourceID = sourceID
        self.saved = saved
        self.active = active
        self.onDraft = onDraft
        self.onSend = onSend
        _draft = State(initialValue: panel.normalized(saved ?? InterfaceDraft()))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: panel.hasSubmission ? "slider.horizontal.3" : "chart.bar.xaxis")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(AssistantTheme.accent).padding(.top, 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: panel.title).font(.headline.weight(.semibold))
                    if let subtitle = panel.subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle).font(.caption).foregroundStyle(AssistantTheme.dim)
                    }
                }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)

            ForEach(Array(panel.displayGroups.enumerated()), id: \.offset) { _, group in
                if group.first?.kind == .metric {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 230 : 108), spacing: 7)], alignment: .leading, spacing: 7) {
                        ForEach(group) { b in block(b) }
                    }
                } else {
                    ForEach(group) { b in block(b) }
                }
            }
            if panel.hasSubmission {
                if active {
                    if let reason = panel.validationError(draft) {
                        Text(verbatim: reason).font(.caption).foregroundStyle(.secondary)
                    }
                    if remoteConflict {
                        Text("Diğer cihazda taslak değişti. Bu ekrandaki seçimler korunuyor; hangi taslağı kullanacağını seç.")
                            .font(.caption).foregroundStyle(.orange)
                        HStack {
                            Button("iCloud taslağı") {
                                remoteConflict = false
                                draft = panel.normalized(saved ?? InterfaceDraft())
                            }.buttonStyle(.bordered)
                            Button("Yerel taslağı sakla") {
                                remoteConflict = false
                                onDraft(draft)
                            }.buttonStyle(.bordered)
                        }
                    }
                    if !feedback.isEmpty {
                        Text(verbatim: feedback).font(.caption).foregroundStyle(.orange)
                    }
                    if panel.hasInputs {
                        HStack(spacing: 10) {
                            Button {
                                draft = panel.normalized(InterfaceDraft())
                                feedback = ""
                            } label: {
                                Label("Temizle", systemImage: "arrow.counterclockwise").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .disabled(sending)
                            Button {
                                if let sourceID, let action = panel.availableActions.first,
                                   let value = panel.submission(draft, source: sourceID, actionID: action.id) {
                                    UIPasteboard.general.string = value
                                    feedback = "Seçim kopyalandı."
                                }
                            } label: {
                                Label("Seçimi kopyala", systemImage: "doc.on.doc").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .disabled(sending || panel.validationError(draft) != nil)
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 250 : 150), spacing: 8)], spacing: 8) {
                    ForEach(panel.availableActions) { action in
                        Button {
                            guard active, !sending, !remoteConflict,
                                  action.requiresValid == false || panel.validationError(draft) == nil else { return }
                            sending = true
                            saveTask?.cancel()
                            if !onSend(action.id, draft) {
                                sending = false
                                feedback = "Gönderilemedi; sohbetin, bağlantının ve modelin hazır olduğunu kontrol et."
                            }
                        } label: {
                            Text(verbatim: action.label)
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .padding(8)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(action.id == panel.availableActions.first?.id ? Color.black : AssistantTheme.accent)
                        .background(action.id == panel.availableActions.first?.id ? AssistantTheme.accent : AssistantTheme.field, in: RoundedRectangle(cornerRadius: 11))
                        .disabled(sending || remoteConflict || (action.requiresValid != false && panel.validationError(draft) != nil))
                        .opacity(sending || remoteConflict || (action.requiresValid != false && panel.validationError(draft) != nil) ? 0.48 : 1)
                    }
                    }
                } else {
                    Label("Salt okunur ekran", systemImage: "lock")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AssistantTheme.panel, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(AssistantTheme.dim.opacity(0.16)))
        .onChange(of: draft) { _, next in
            guard active, !sending, !remoteConflict, next != panel.normalized(saved ?? InterfaceDraft()) else { return }
            saveTask?.cancel()
            saveTask = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: 550_000_000) } catch { return }
                guard !Task.isCancelled else { return }
                onDraft(next)
            }
        }
        .onChange(of: saved) { old, next in
            let previous = panel.normalized(old ?? InterfaceDraft())
            let incoming = panel.normalized(next ?? InterfaceDraft())
            if draft == incoming { remoteConflict = false; return }
            saveTask?.cancel()
            if draft == previous || !active {
                remoteConflict = false
                draft = incoming
            } else {
                remoteConflict = true
            }
        }
        .onChange(of: active) { _, isActive in
            if !isActive { saveTask?.cancel(); sending = false }
        }
        .onDisappear {
            saveTask?.cancel()
            if active && !sending && !remoteConflict && draft != panel.normalized(saved ?? InterfaceDraft()) { onDraft(draft) }
        }
    }

    @ViewBuilder private func block(_ b: InterfaceBlock) -> some View {
        switch b.kind {
        case .textDisplay:
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: b.label).font(.headline).foregroundStyle(tone(b.tone))
                if let detail = b.detail { Text(verbatim: detail).font(.subheadline) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        case .metric:
            let v = b.value ?? 0, lo = b.min ?? 0, hi = b.max ?? 0
            let fraction = hi > lo ? min(1, max(0, (v-lo)/(hi-lo))) : 0
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: b.label).font(.caption.weight(.semibold)).foregroundStyle(tone(b.tone))
                Text(verbatim: "\(DynamicInterface.numberLabel(v)) / \(DynamicInterface.numberLabel(hi))" + (b.unit.map { " " + $0 } ?? ""))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10))
                        Capsule().fill(tone(b.tone)).frame(width: geo.size.width * CGFloat(fraction))
                    }
                }.frame(height: 4).accessibilityHidden(true)
                if let detail = b.detail { Text(verbatim: detail).font(.caption2).foregroundStyle(AssistantTheme.dim) }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone(b.tone).opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
        case .choices:
            choiceGroup(b)
        case .text:
            VStack(alignment: .leading, spacing: 6) {
                fieldHeader(b)
                TextField(b.placeholder ?? "Yaz…", text: textBinding(b.id, limit: 8000), axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(AssistantTheme.field, in: RoundedRectangle(cornerRadius: 10))
                    .disabled(!active || sending)
                    .accessibilityLabel(Text(verbatim: b.label))
            }
        case .number:
            VStack(alignment: .leading, spacing: 6) {
                fieldHeader(b)
                HStack {
                    TextField(b.placeholder ?? "Sayı", text: textBinding(b.id, limit: 64))
                        .keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder)
                        .disabled(!active || sending)
                        .accessibilityLabel(Text(verbatim: b.label))
                    if let unit = b.unit { Text(verbatim: unit).foregroundStyle(.secondary) }
                }
                if let lo = b.min, let hi = b.max {
                    Text(verbatim: "Aralık: \(DynamicInterface.numberLabel(lo)) – \(DynamicInterface.numberLabel(hi))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        case .slider:
            let lo = b.min ?? 0, hi = b.max ?? 1, step = b.step ?? 1
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(verbatim: b.label).font(.subheadline.weight(.medium))
                    Spacer()
                    Text(verbatim: DynamicInterface.numberLabel(draft.numbers[b.id] ?? lo) + (b.unit.map { " " + $0 } ?? ""))
                        .monospacedDigit().foregroundStyle(AssistantTheme.accent)
                }
                if let detail = b.detail { Text(verbatim: detail).font(.caption).foregroundStyle(.secondary) }
                Slider(value: Binding(get: { draft.numbers[b.id] ?? lo }, set: { draft.numbers[b.id] = $0 }),
                       in: lo...hi, step: step)
                .tint(AssistantTheme.accent)
                .disabled(!active || sending)
                .accessibilityLabel(Text(verbatim: b.label))
            }
        case .toggle:
            Toggle(isOn: Binding(get: { draft.flags[b.id] ?? false }, set: { draft.flags[b.id] = $0 })) {
                fieldHeader(b)
            }
            .tint(AssistantTheme.accent)
            .disabled(!active || sending)
        case .formula:
            VStack(alignment: .leading, spacing: 5) {
                fieldHeader(b)
                if let result = panel.result(b, draft: draft) {
                    Text(verbatim: DynamicInterface.numberLabel(result) + (b.unit.map { " " + $0 } ?? ""))
                        .font(.title2.monospacedDigit().weight(.semibold)).foregroundStyle(tone(b.tone))
                        .textSelection(.enabled)
                } else {
                    Text("Geçerli bir sonuç yok.").font(.caption).foregroundStyle(.orange)
                }
                if let expression = b.expression {
                    Text(verbatim: expression).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        case .table:
            VStack(alignment: .leading, spacing: 6) {
                fieldHeader(b)
                InterfaceTable(headers: b.headers ?? [], rows: b.rows ?? [])
            }
        case .chart:
            VStack(alignment: .leading, spacing: 6) {
                fieldHeader(b)
                InterfaceChart(block: b)
            }
        }
    }

    private func fieldHeader(_ b: InterfaceBlock) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: b.label + (b.required == true ? " *" : "")).font(.subheadline.weight(.medium))
            if let detail = b.detail { Text(verbatim: detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func choiceGroup(_ b: InterfaceBlock) -> some View {
        let selected = draft.selections[b.id] ?? []
        let options = b.options ?? []
        let windows = InterfaceClock.windows(b, selection: selected)
        return VStack(alignment: .leading, spacing: 8) {
            fieldHeader(b)
            if b.scheduleStart != nil {
                Text("Saatler tahmini · seçili sıraya göre").font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 375 : 310), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
                ForEach(options) { option in
                    choice(option, block: b, index: selected.firstIndex(of: option.id), window: windows[option.id])
                }
            }
            if b.ordered == true && !selected.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Seçili sıra").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Array(selected.enumerated()), id: \.element) { index, id in
                        HStack(spacing: 8) {
                            Text("\(index+1).").font(.caption.monospaced()).foregroundStyle(AssistantTheme.accent)
                            Text(verbatim: options.first(where: { $0.id == id })?.label ?? id).font(.caption)
                            Spacer(minLength: 0)
                            if active {
                                Button { move(b.id, from: index, to: index-1) } label: { Image(systemName: "chevron.up") }
                                    .disabled(index == 0 || sending).accessibilityLabel("Yukarı taşı")
                                Button { move(b.id, from: index, to: index+1) } label: { Image(systemName: "chevron.down") }
                                    .disabled(index == selected.count-1 || sending).accessibilityLabel("Aşağı taşı")
                            }
                        }.buttonStyle(.borderless)
                    }
                    if let last = selected.last, let window = windows[last] {
                        Text(verbatim: "Tahmini bitiş: " + InterfaceClock.display(window.earliestEnd) +
                            (window.latestEnd == window.earliestEnd ? "" : "–" + InterfaceClock.display(window.latestEnd)))
                            .font(.caption.monospacedDigit()).foregroundStyle(AssistantTheme.accent)
                    }
                }.padding(9).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func choice(_ o: InterfaceOption, block b: InterfaceBlock, index: Int?, window: InterfaceClock.Window?) -> some View {
        let selected = index != nil
        return VStack(alignment: .leading, spacing: 5) {
            Button {
                var values = draft.selections[b.id] ?? []
                if let i = values.firstIndex(of: o.id) { values.remove(at: i) }
                else if b.multiple == true { values.append(o.id) }
                else { values = [o.id] }
                draft.selections[b.id] = values
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 19)).foregroundStyle(selected ? AssistantTheme.accent : Color.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: o.label).font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if let index, b.ordered == true {
                                Text("#\(index+1)").font(.caption.monospaced()).foregroundStyle(AssistantTheme.accent)
                            }
                        }
                        if let detail = o.detail { Text(verbatim: detail).font(.footnote).foregroundStyle(AssistantTheme.dim).fixedSize(horizontal: false, vertical: true) }
                        if let note = o.note { Text(verbatim: note).font(.caption).foregroundStyle(.secondary) }
                        if o.risk != nil || o.durationMin != nil {
                            HStack {
                                if let risk = o.risk { Text(verbatim: "Risk: " + risk).foregroundStyle(risk.uppercased() == "YOK" ? Color.secondary : Color.orange) }
                                Spacer(minLength: 0)
                                if let lo = o.durationMin {
                                    let hi = o.durationMax ?? lo
                                    Text(hi == lo ? "\(lo) dk" : "\(lo)–\(hi) dk").foregroundStyle(.secondary)
                                }
                            }.font(.caption)
                        }
                        if let window { Text(verbatim: window.label).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        if let reason = o.disabledReason { Text(verbatim: reason).font(.caption).foregroundStyle(.orange) }
                    }
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? AssistantTheme.accent.opacity(0.10) : AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? AssistantTheme.accent.opacity(0.75) : AssistantTheme.dim.opacity(0.13)))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .disabled(!active || sending || o.disabledReason != nil)
                .accessibilityAddTraits(selected ? .isSelected : [])
            if selected, let prompt = o.messagePrompt {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: prompt).font(.caption).foregroundStyle(.secondary)
                    TextField("Mesaj…", text: Binding(get: { draft.messages[b.id]?[o.id] ?? "" }, set: {
                        draft.messages[b.id, default: [:]][o.id] = String($0.prefix(3000))
                    }), axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)
                    .padding(9).background(AssistantTheme.field, in: RoundedRectangle(cornerRadius: 9))
                    .disabled(!active || sending)
                    .accessibilityLabel(Text(verbatim: prompt))
                }.padding(.leading, 28)
            }
        }
    }

    private func textBinding(_ id: String, limit: Int) -> Binding<String> {
        Binding(get: { draft.text[id] ?? "" }, set: { draft.text[id] = String($0.prefix(limit)) })
    }

    private func move(_ id: String, from: Int, to: Int) {
        var values = draft.selections[id] ?? []
        guard values.indices.contains(from), values.indices.contains(to) else { return }
        values.swapAt(from, to)
        draft.selections[id] = values
    }

    private func tone(_ value: String?) -> Color {
        switch value {
        case "green": return .green
        case "red": return .red
        case "amber": return .orange
        case "purple": return .purple
        case "blue": return .blue
        case "gray": return .secondary
        case "pink": return .pink
        default: return AssistantTheme.accent
        }
    }
}

private struct InterfaceTable: View {
    let headers: [String]
    let rows: [[String]]
    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                GridRow {
                    ForEach(headers.indices, id: \.self) { i in Text(verbatim: headers[i]).font(.caption.bold()).foregroundStyle(AssistantTheme.accent) }
                }
                Divider()
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            Text(verbatim: rows[r][c]).font(.caption).textSelection(.enabled)
                        }
                    }
                    if r < rows.count-1 { Divider().opacity(0.4) }
                }
            }.padding(8)
        }.background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct InterfaceChart: View {
    let block: InterfaceBlock
    @State private var chosen: String?
    var body: some View {
        let series = block.series ?? []
        let labels = series.first?.points.map(\.label) ?? []
        VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(series, id: \.label) { s in
                    ForEach(s.points, id: \.label) { p in
                        if block.chart == "bar" {
                            BarMark(x: .value("X", p.label), y: .value(block.unit ?? "Değer", p.value))
                                .foregroundStyle(by: .value("Seri", s.label))
                                .position(by: .value("Seri", s.label))
                        } else {
                            LineMark(x: .value("X", p.label), y: .value(block.unit ?? "Değer", p.value))
                                .foregroundStyle(by: .value("Seri", s.label))
                            PointMark(x: .value("X", p.label), y: .value(block.unit ?? "Değer", p.value))
                                .foregroundStyle(by: .value("Seri", s.label))
                        }
                    }
                }
                if let chosen {
                    RuleMark(x: .value("X", chosen)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartXScale(domain: labels)
            .chartXSelection(value: $chosen)
            .frame(height: 200)
            .accessibilityLabel(Text(verbatim: block.label))
            if !labels.isEmpty {
                Picker("Veri noktası", selection: $chosen) {
                    Text("Nokta seç…").tag(String?.none)
                    ForEach(labels, id: \.self) { label in Text(verbatim: label).tag(Optional(label)) }
                }.pickerStyle(.menu)
            }
            if let chosen {
                ForEach(series, id: \.label) { s in
                    if let p = s.points.first(where: { $0.label == chosen }) {
                        Text(verbatim: "\(s.label): \(DynamicInterface.numberLabel(p.value))" + (block.unit.map { " " + $0 } ?? ""))
                            .font(.caption.monospacedDigit())
                    }
                }
            }
            DisclosureGroup("Grafik verileri") {
                InterfaceTable(headers: ["X"] + series.map(\.label), rows: labels.indices.map { i in
                    [labels[i]] + series.map { DynamicInterface.numberLabel($0.points[i].value) }
                })
            }.font(.caption)
        }
    }
}
