import Foundation

enum CapabilityCore {
    struct Group: Identifiable {
        let title: String
        let active: [String]
        var id: String { title }
    }

    static func recurringFailures(_ history: [String], enabled: [String]) -> [String] {
        let groups = Dictionary(grouping: history, by: { $0 })
        return Set(enabled).filter { (groups[$0]?.count ?? 0) > 1 }.sorted()
    }

    static func allowed(_ name: String, personal: Bool) -> Bool {
        personal || (!name.hasPrefix("memory_") &&
            !["search_chats", "search_all_chats", "media_search", "media_read"].contains(name))
    }

    static func inventory(_ names: [String]) -> [Group] {
        var remaining = Set(names)
        let groups: [(String, [String])] = [
            ("Web ve akademik kaynak", ["web_search","read_url","research_papers"]),
            ("Bilim, istatistik ve gerçek RNG", ["scientific_calculate","calculate_integer","analyze_numbers","random_integer","analyze_table"]),
            ("Belgeler, grafikler ve metin", ["create_artifact","revise_artifact","create_chart","text_inspect"]),
            ("Uzun sohbet ve bellek", ["chat_search_current","chat_read_message","search_chats","search_all_chats","memory_search","memory_history","memory_write","memory_delete","memory_related","memory_conflicts"]),
            ("OpenAI görsel üretim ve düzenleme", ["create_image"]),
            ("Medya", ["media_search","media_read"]),
            ("Ajan ve planlama", ["expert_consult","task_plan_start","task_plan_update","capability_report","task_plan_read","audit_current_run","self_check"]),
            ("Otomasyon", ["automation_create","automation_list","automation_report","automation_cancel"]),
            ("Python sunucusu", ["python_run","python_status"]),
            ("GitHub / TestFlight", ["github_status","github_list","github_read","github_create_branch","github_write","github_open_pr","github_pr_list","github_ci","github_testflight_status","github_pr_review","github_merge_pr","github_testflight_prepare","github_testflight_dispatch"]),
            ("Dosya kapsamı", ["connect_folder","list_folder","read_folder_file","write_folder_file","read_file","list_files","search_file"]),
            ("API ölçümü", ["usage_report"]),
            ("Apple uygulamaları", ["apple_calendar_list","apple_calendar_create","apple_reminder_list","apple_reminder_create"])
        ]
        var result = groups.map { title, tools in
            Group(title: title, active: tools.filter { remaining.remove($0) != nil })
        }
        if !remaining.isEmpty { result.append(Group(title: "Diğer araçlar", active: remaining.sorted())) }
        return result
    }

    static func report(names: [String], model: String, memory: String) -> String {
        let enabled = Set(names)
        let rows = inventory(names).map { group in
            let title = group.title
            let active = group.active
            return "\(title) · \(active.isEmpty ? "KAPALI / BU SOHBETTE YOK" : active.joined(separator: ", "))"
        }
        return "SLAYER AI · ETKİN YETENEK KAYDI\nModel: \(model)\nBellek: \(memory)\n" + rows.joined(separator: "\n") +
            "\n\nYerel sohbet ekranları: slayer-ui v1 (seçimler, sıralı işlemler, alanlar, grafik, tablo ve kısıtlı yerel formüller). Yalnız açık gönderim normal kullanıcı mesajına dönüşür; araç onayları geçerlidir.\nEtkin araç, başarılı canlı işlem kanıtı değildir. Onay ve hesap yetkisi ayrıca uygulanır. Apple Sağlık yerel paneldir; sağlayıcıya otomatik aktarılmaz. Sohbetin + menüsünde kullanıcı kontrollü kamera, web sayfası görüntüsü, PDF sayfa seçimi ve fotoğraflardan sessiz MP4 hazırlama bulunur. Native Numbers okuma/yazma, kesintisiz cihaz arka planı, web sayfasında tıklama/oturum açma, metinden video üretimi, sınırsız üçüncü taraf bağlantısı ve temel modeli yeniden eğitme bu envanterde doğrulanmış değildir.\nTüm etkin araçlar (\(enabled.count)): " + enabled.sorted().joined(separator: ", ")
    }
}

enum StudioPages {
    static func parse(_ raw: String, count: Int) -> [Int]? {
        guard raw.utf8.count <= 1024 else { return nil }
        var pages = [Int]()
        for field in raw.split(separator: ",", omittingEmptySubsequences: false) {
            let parts = field.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count <= 2, let first = parts.first, let last = parts.last,
                  let a = Int(first.trimmingCharacters(in: .whitespaces)),
                  let b = Int(last.trimmingCharacters(in: .whitespaces)),
                  a > 0, a <= b, b <= count, b - a < 100 - pages.count else { return nil }
            for i in (a-1)...(b-1) {
                guard !pages.contains(i) else { return nil }
                pages.append(i)
            }
        }
        return pages.isEmpty ? nil : pages
    }
}
