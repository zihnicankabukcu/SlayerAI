import Foundation

/// ZIP32 stored records, deterministic names, CRC32. No executable content.
enum DocumentZip {
    private static let table: [UInt32] = (0..<256).map { x in
        var c = UInt32(x)
        for _ in 0..<8 { c = (c & 1 != 0) ? (0xedb88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }
    static func crc(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xffffffff
        for byte in data { c = (c >> 8) ^ table[Int((c ^ UInt32(byte)) & 255)] }
        return c ^ 0xffffffff
    }
    static func make(_ entries: [String: String]) throws -> Data {
        guard !entries.isEmpty, entries.count < 1024 else { throw DocumentError.invalid("ZIP kayıt sayısı") }
        var out = Data(), central = Data()
        for (path, value) in entries.sorted(by: { $0.key < $1.key }) {
            let name = Data(path.utf8), data = Data(value.utf8)
            guard name.count < 256, data.count < 16_000_000, out.count + data.count < 18_000_000 else {
                throw DocumentError.invalid("Belge boyutu sınırı")
            }
            let offset = UInt32(out.count), n = UInt32(data.count), checksum = crc(data)
            out.le32(0x04034b50); out.le16(20); out.le16(0x0800); out.le16(0)
            out.le16(0); out.le16(33); out.le32(checksum); out.le32(n); out.le32(n)
            out.le16(UInt16(name.count)); out.le16(0); out.append(name); out.append(data)
            central.le32(0x02014b50); central.le16(20); central.le16(20); central.le16(0x0800); central.le16(0)
            central.le16(0); central.le16(33); central.le32(checksum); central.le32(n); central.le32(n)
            central.le16(UInt16(name.count)); central.le16(0); central.le16(0); central.le16(0); central.le16(0)
            central.le32(0); central.le32(offset); central.append(name)
        }
        let offset = UInt32(out.count)
        out.append(central)
        out.le32(0x06054b50); out.le16(0); out.le16(0); out.le16(UInt16(entries.count)); out.le16(UInt16(entries.count))
        out.le32(UInt32(central.count)); out.le32(offset); out.le16(0)
        return out
    }
}

private extension Data {
    mutating func le16(_ n: UInt16) { append(UInt8(truncatingIfNeeded: n)); append(UInt8(truncatingIfNeeded: n >> 8)) }
    mutating func le32(_ n: UInt32) { le16(UInt16(truncatingIfNeeded: n)); le16(UInt16(truncatingIfNeeded: n >> 16)) }
}
