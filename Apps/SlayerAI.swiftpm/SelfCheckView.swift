import SwiftUI

struct SelfCheckView: View {
    @State private var report = ""
    var body: some View {
        Form {
            Section {
                Button("Yerel testleri çalıştır") { report = SelfCheck.report(SelfCheck.run()) }
                Text("Hazır örneklerle hesaplama, tablo, RNG ve araç sonucu ayrımı test edilir. Hesaplara veya kişisel dosyalara erişilmez.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !report.isEmpty {
                Section("Gerçek test sonucu") {
                    Text(report).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Sistem denetimi")
    }
}
