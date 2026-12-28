import Foundation
import Compression
import Combine
struct ZipError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

struct ZipEntry {
    let name: String
    let method: Int
    let compressedSize: Int
    let size: Int
    let localOffset: Int
}

// Minimal ZIP reader (stored and deflate entries, no ZIP64).
struct ZipReader {
    private let bytes: [UInt8]
    private(set) var entries: [ZipEntry] = []

    private static func u16(_ b: [UInt8], _ o: Int) -> Int { Int(b[o]) | (Int(b[o + 1]) << 8) }
    private static func u32(_ b: [UInt8], _ o: Int) -> Int {
        Int(b[o]) | (Int(b[o + 1]) << 8) | (Int(b[o + 2]) << 16) | (Int(b[o + 3]) << 24)
    }

    init(data: Data) throws {
        let b = [UInt8](data)
        bytes = b
        guard b.count >= 22 else { throw ZipError(text: "This file is not a ZIP archive.") }
        var eocd = -1
        var i = b.count - 22
        let lowest = max(0, b.count - 22 - 65535)
        while i >= lowest {
            if b[i] == 0x50 && b[i + 1] == 0x4b && b[i + 2] == 5 && b[i + 3] == 6 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError(text: "This file is not a ZIP archive.") }
        let count = ZipReader.u16(b, eocd + 10)
        var p = ZipReader.u32(b, eocd + 16)
        var list: [ZipEntry] = []
        for _ in 0..<count {
            guard p + 46 <= b.count, ZipReader.u32(b, p) == 0x02014b50 else {
                throw ZipError(text: "The ZIP directory is damaged.")
            }
            let method = ZipReader.u16(b, p + 10)
            let csize = ZipReader.u32(b, p + 20)
            let size = ZipReader.u32(b, p + 24)
            let nlen = ZipReader.u16(b, p + 28)
            let elen = ZipReader.u16(b, p + 30)
            let clen = ZipReader.u16(b, p + 32)
            let off = ZipReader.u32(b, p + 42)
            guard p + 46 + nlen <= b.count else { throw ZipError(text: "The ZIP directory is damaged.") }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            list.append(ZipEntry(name: name, method: method, compressedSize: csize, size: size, localOffset: off))
            p += 46 + nlen + elen + clen
        }
        entries = list
    }

    func extract(_ e: ZipEntry) throws -> Data {
        let o = e.localOffset
        guard o + 30 <= bytes.count, ZipReader.u32(bytes, o) == 0x04034b50 else {
            throw ZipError(text: "Damaged ZIP entry: \(e.name)")
        }
        let start = o + 30 + ZipReader.u16(bytes, o + 26) + ZipReader.u16(bytes, o + 28)
        guard start + e.compressedSize <= bytes.count else { throw ZipError(text: "Damaged ZIP entry: \(e.name)") }
        let raw = Data(bytes[start..<(start + e.compressedSize)])
        switch e.method {
        case 0:
            return raw
        case 8:
            if e.size == 0 { return Data() }
            guard raw.count > 0 else { throw ZipError(text: "Damaged ZIP entry: \(e.name)") }
            var out = [UInt8](repeating: 0, count: e.size)
            let n = raw.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                              src.bindMemory(to: UInt8.self).baseAddress!, raw.count,
                                              nil, COMPRESSION_ZLIB)
                }
            }
            guard n == e.size else { throw ZipError(text: "Could not unpack \(e.name).") }
            return Data(out)
        default:
            throw ZipError(text: "Unsupported ZIP compression in \(e.name).")
        }
    }
}

// Minimal ZIP writer (entries are stored, which every ZIP reader accepts).
struct ZipWriter {
    private var body = Data()
    private var central = Data()
    private var count = 0

    private static let table: [UInt32] = (0..<256).map { (i: Int) -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }

    private static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    private static func le32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    mutating func add(name: String, data: Data) {
        let nameBytes = Array(name.utf8)
        let crc = ZipWriter.crc32(data)
        let size = UInt32(data.count)
        let offset = UInt32(body.count)

        var local: [UInt8] = []
        local += ZipWriter.le32(0x04034b50)
        local += ZipWriter.le16(20)
        local += ZipWriter.le16(0x0800)          // UTF-8 names
        local += ZipWriter.le16(0)               // stored
        local += ZipWriter.le16(0)               // time
        local += ZipWriter.le16(0x21)            // date: 1980-01-01
        local += ZipWriter.le32(crc)
        local += ZipWriter.le32(size)
        local += ZipWriter.le32(size)
        local += ZipWriter.le16(nameBytes.count)
        local += ZipWriter.le16(0)
        local += nameBytes
        body.append(contentsOf: local)
        body.append(data)

        var c: [UInt8] = []
        c += ZipWriter.le32(0x02014b50)
        c += ZipWriter.le16(20)
        c += ZipWriter.le16(20)
        c += ZipWriter.le16(0x0800)
        c += ZipWriter.le16(0)
        c += ZipWriter.le16(0)
        c += ZipWriter.le16(0x21)
        c += ZipWriter.le32(crc)
        c += ZipWriter.le32(size)
        c += ZipWriter.le32(size)
        c += ZipWriter.le16(nameBytes.count)
        c += ZipWriter.le16(0)
        c += ZipWriter.le16(0)
        c += ZipWriter.le16(0)
        c += ZipWriter.le16(0)
        c += ZipWriter.le32(0)
        c += ZipWriter.le32(offset)
        c += nameBytes
        central.append(contentsOf: c)
        count += 1
    }

    func finish() -> Data {
        var out = body
        out.append(central)
        var e: [UInt8] = []
        e += ZipWriter.le32(0x06054b50)
        e += ZipWriter.le16(0)
        e += ZipWriter.le16(0)
        e += ZipWriter.le16(count)
        e += ZipWriter.le16(count)
        e += ZipWriter.le32(UInt32(central.count))
        e += ZipWriter.le32(UInt32(body.count))
        e += ZipWriter.le16(0)
        out.append(contentsOf: e)
        return out
    }
}
