import Foundation

struct VideoProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum VideoCore {
    enum Input { case text, image(Data), edit(Data) }
    static func mp4(_ bytes: Data) -> Bool {
        bytes.count >= 24 && bytes.dropFirst(4).prefix(4).elementsEqual("ftyp".utf8)
    }
    static func request(prompt: String, source: Input, seconds: Int, resolution: String, aspect: String, key: String) throws -> URLRequest {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !text.isEmpty, (3...15).contains(seconds),
              ["360p","720p","1080p"].contains(resolution), ["16:9","9:16"].contains(aspect)
        else { throw VideoProblem("Anahtarı ve video ayarlarını kontrol et.") }
        var format = ["type":"video", "duration":"\(seconds)s", "resolution":resolution, "aspect_ratio":aspect]
        var body: [String:Any] = ["model":"gemini-omni-1.2-flash", "store":false, "stream":false]
        switch source {
        case .text: body["input"] = text
        case .image(let data), .edit(let data):
            let editing: Bool
            if case .edit = source { editing = true } else { editing = false }
            guard data.count <= 12_000_000, editing ? mp4(data) : data.starts(with:[0xff,0xd8,0xff])
            else { throw VideoProblem("Geçerli bir JPEG veya MP4 seç. En fazla 12 MB gönderebilirsin.") }
            let content = [["type":editing ? "video":"image", "mime_type":editing ? "video/mp4":"image/jpeg",
                            "data":data.base64EncodedString()], ["type":"text","text":text]]
            if editing {
                body["input"] = [["type":"user_input", "content":content] as [String:Any]]
                format = ["type":"video"]
            } else {
                body["input"] = content
                body["generation_config"] = ["video_config":["task":"image_to_video"]]
            }
        }
        body["response_format"] = format
        var request = URLRequest(url: URL(string:"https://generativelanguage.googleapis.com/v1beta/interactions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue(key, forHTTPHeaderField:"x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        return request
    }

    static func decode(_ data: Data, status: Int) throws -> Data {
        switch status {
        case 200..<300: break
        case 401,403: throw VideoProblem("Gemini anahtarını ve video erişimini kontrol et.")
        case 429: throw VideoProblem("Gemini kotası veya istek sınırı doldu.")
        default: throw VideoProblem("Google isteği tamamlamadı (HTTP \(status)). Model erişimini ve giriş biçimini kontrol et.")
        }
        guard let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              object["error"] == nil, object["status"] == nil || object["status"] as? String == "completed",
              let steps = object["steps"] as? [[String:Any]] else { throw VideoProblem("Tamamlanmış video yanıtı alınamadı.") }
        for step in steps where step["type"] as? String == "model_output" {
            for part in step["content"] as? [[String:Any]] ?? [] where part["type"] as? String == "video" {
                if part["mime_type"] as? String == "video/mp4", let value = part["data"] as? String,
                   let bytes = Data(base64Encoded:value), mp4(bytes) { return bytes }
            }
        }
        throw VideoProblem("Google kullanılabilir bir MP4 döndürmedi.")
    }
    static func generate(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 660
        config.urlCache = nil
        let session = URLSession(configuration:config, delegate:VideoRedirectGuard(), delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (data,response) = try await session.data(for:request)
        return try decode(data, status:(response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

private final class VideoRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
