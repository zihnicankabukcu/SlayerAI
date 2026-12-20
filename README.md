# SLAYER

İki iOS/iPadOS uygulaması ve ortak yapay zekâ çekirdeği:

- `Apps/SlayerAI.swiftpm` — **SLAYER AI**, kişisel yapay zekâ asistanı.
- `Apps/SlayerOrigins.swiftpm` — **SLAYER ORIGINS**, DOOM RPG oyunu (anlatıcı: yapay zekâ; kurallar, zar, saat ve kayıt kodda).
- `SlayerKit/` — ortak çekirdek: Claude / ChatGPT / Gemini bağlantısı, canlı model listesi, Keychain'de anahtar, ayarlar ekranı.

Derleme: GitHub Actions `Build` (her push'ta iki uygulama), `TestFlight` (elle; uygulama seçilebilir).

## SLAYER AI — sohbet çalışma alanı (v7)

- **Projeler:** ad, talimat ve dosyalar; projedeki her sohbet talimatı ve dosyaları görür, `search_chats` ile projedeki diğer sohbetlerde arama yapabilir.
- **Çok sohbet:** kenar çubuğunda sohbetler ve proje bölümleri; yeniden adlandır, projeye taşı, sil, ara. Her sohbet kendi dosyasında (`conversations/<id>.json`); eski tek sohbet ilk açılışta "Önceki sohbet" olarak içe aktarılır, eski dosyaya dokunulmaz.
- **Mesaj işlemleri:** kopyala, kullanıcı mesajını düzenle (sonrası silinip yeniden yanıtlanır), son yanıtı yeniden üret, mesaj sil, durdur. Yanıt arka planda sürer; başka sohbete geçince kaybolmaz.
- **Dosyalar:** mesaja görsel/PDF/metin eki; sohbet ve proje bağlamına metin/PDF dosyası. Görsel ve PDF modele doğrudan gider, metin dosyaları satır içi ya da `read_file` ile okunur.
- **Araçlar (hepsi cihazda):** `web_search` (DuckDuckGo), `read_url`, `read_file`, `list_files`, `search_chats`, `current_datetime`. Ayarlardan ve sohbetteki araç menüsünden açılıp kapanır. Araç sonuçları güvenilmeyen veri sayılır (istem enjeksiyonuna karşı sistem metninde uyarı).
- **Çekirdek:** `SlayerKit` artık Claude, ChatGPT ve Gemini için araç çağırma döngüsü (`AIEngine.agent`) sunar; `stream`/`respond` değişmedi, SLAYER ORIGINS etkilenmez.

### İzinler, klasörler ve ofis dosyaları (v8)

- Asistanın her araç eylemi (web araması, sayfa okuma, dosya/klasör okuma, sohbetlerde arama) çalışmadan önce izin penceresi gösterir. **Yazma her zaman sorulur.**
- "Hep izin ver" yalnız tek bir şeye uygulanır: web araması, tek bir alan adı (`host:<alan>`), bir klasör, dosya okuma ya da proje sohbetlerinde arama. Tüm internete genel izin yoktur. Kalıcı izinler Ayarlar › Kalıcı izinler'den tek tek iptal edilir.
- Sayfa başka bir siteye yönlendirirse otomatik gidilmez; hedef için yeni izin istenir. Yerel ağ adresleri okunmaz.
- Klasörler: Ayarlar › Klasörler'den eklenir (güvenlik kapsamlı yer imi). `list_folder`, `read_folder_file`, `write_folder_file`; yollar klasör dışına çıkamaz, yazma yalnız metin/CSV (≤1 MB), üzerine yazma ayrıca onay ister.
- `.docx` ve `.xlsx` okunur (metin çıkarılır). Numbers/Pages/Keynote doğrudan okunamaz: Excel (.xlsx), CSV ya da PDF olarak dışa aktar.
- Asistan mesajlarında hoparlör düğmesi sesli okur (sistem sesi). Dikte için klavyedeki mikrofon kullanılır.
