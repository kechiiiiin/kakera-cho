#if DEBUG
import Foundation
import UIKit

// 検査だけ（DEBUG）: サーバーを立てずに画面を出すための「録った応答の再生」（かけら帳・すぐ届く作り設計 段階2）。
//
//   - 起動引数（読むのは App/Debug/Scenes.swift・Fixtures/api の絶対パスを渡す）で API.shared の URLSession にこの URLProtocol を差す（呼び出し側は変えない）
//   - GET は録ったファイル（<service>/<METHOD>_<path の / を _>[@<query>].<json|jpg|png|txt|bin>）から返す
//   - POST・PATCH・DELETE は決まった応答（かけら・写真の upload など）。写真の upload は受け取った画像を覚え、その URL で返す
//   - 写真の GET は 既定 600ms（起動引数で変えられる）だけ遅らせる（読み込みが遅いときの見え方を毎回同じに出す）
//   - 録る指定（起動引数）を足すと、本物の検証用サーバー（:4321・:8793）へ流して、返ってきたものを録る（make fixtures-record）
//   - 録ったものが無い GET は 404 にして build/fixture-misses.log に1行残す（足りない録りが分かるように）
//   シミュレータのアプリは Mac のファイルをそのまま読めるので、Fixtures はアプリに同梱しない（Release に入らない）

/// 通信の出入り（場面の「読み込みが全部済んだ」を見るため）
final class FixtureTraffic: @unchecked Sendable {
    static let shared = FixtureTraffic()
    private let lock = NSLock()
    private var inflight = 0
    private var lastChange = Date()

    func begin() { lock.lock(); inflight += 1; lastChange = Date(); lock.unlock() }
    func end() { lock.lock(); inflight -= 1; lastChange = Date(); lock.unlock() }

    /// 通信が quiet 秒以上止まっているか
    func isIdle(quiet: TimeInterval) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return inflight == 0 && Date().timeIntervalSince(lastChange) >= quiet
    }
}

final class FixtureURLProtocol: URLProtocol {
    nonisolated(unsafe) static var root: URL?
    nonisolated(unsafe) static var record = false
    nonisolated(unsafe) static var photoDelay: TimeInterval = 0.6

    private static let lock = NSLock()
    nonisolated(unsafe) private static var uploads: [String: Data] = [:]
    nonisolated(unsafe) private static var uploadCount = 0
    private static let passthrough = URLSession(configuration: .ephemeral)

    static func install(root: URL, record: Bool, photoDelayMs: Int?) {
        Self.root = root
        Self.record = record
        if let ms = photoDelayMs { photoDelay = TimeInterval(ms) / 1000 }
        API.debugProtocolClasses = [FixtureURLProtocol.self]
        // つなぎ先は検証用サーバーの場所のまま（ローカル扱い＝トークンを付けない）。再生のときは実際には誰にもつながない
        ServerConfig.setDebugURL(.kakera, "http://127.0.0.1:4321")
        ServerConfig.setDebugURL(.minato, "http://127.0.0.1:8793")
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard root != nil, let host = request.url?.host else { return false }
        return host == "127.0.0.1" || host == "localhost"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        FixtureTraffic.shared.begin()
        let req = request
        let body = Self.bodyData(req)
        // 書き込み（かけら・写真の upload・軌跡・消す）は録るときも本物へ流さない（検証用 D1 を汚さず、録りに日ごとに変わる id を残さない）
        if Self.record, Self.canned(req, body: body) == nil {
            var fwd = req
            fwd.httpBody = body
            Self.passthrough.dataTask(with: fwd) { [weak self] data, resp, err in
                let http = resp as? HTTPURLResponse
                if let http, let data, (200..<300).contains(http.statusCode) {
                    Self.save(req, data: data, contentType: http.value(forHTTPHeaderField: "Content-Type"))
                }
                if let err { self?.fail(err); return }
                self?.deliver(status: http?.statusCode ?? 500, data: data ?? Data(), type: http?.value(forHTTPHeaderField: "Content-Type") ?? "application/json")
            }.resume()
            return
        }
        let (status, data, type, delay) = Self.respond(req, body: body)
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.deliver(status: status, data: data, type: type)
        }
    }

    override func stopLoading() {}

    private func deliver(status: Int, data: Data, type: String) {
        defer { FixtureTraffic.shared.end() }
        guard let url = request.url,
              let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func fail(_ e: Error) {
        defer { FixtureTraffic.shared.end() }
        client?.urlProtocol(self, didFailWithError: e)
    }

    // MARK: ファイルの名前

    static func service(_ url: URL) -> String { url.port == 8793 ? "minato" : "kakera" }

    /// <METHOD>_<path の / を _>[@<query>]（拡張子なし）
    static func baseName(_ req: URLRequest) -> String {
        let url = req.url!
        let method = req.httpMethod ?? "GET"
        let path = url.path.replacingOccurrences(of: "/", with: "_")
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery
        return "\(method)\(path)" + (q.map { "@" + $0 } ?? "")
    }

    private static let exts = ["json", "jpg", "png", "txt", "bin"]

    private static func ext(for type: String?) -> String {
        let t = (type ?? "").lowercased()
        if t.contains("json") { return "json" }
        if t.contains("jpeg") { return "jpg" }
        if t.contains("png") { return "png" }
        if t.hasPrefix("text/") { return "txt" }
        return "bin"
    }

    private static func mime(_ ext: String) -> String {
        ["json": "application/json", "jpg": "image/jpeg", "png": "image/png", "txt": "text/plain; charset=utf-8"][ext] ?? "application/octet-stream"
    }

    private static func save(_ req: URLRequest, data: Data, contentType: String?) {
        guard let root, let url = req.url else { return }
        let dir = root.appendingPathComponent(service(url), isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(baseName(req) + "." + ext(for: contentType))
        // JSON は読みやすく並べ直して残す（差分を見やすく）
        if ext(for: contentType) == "json", let obj = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? pretty.write(to: file)
        } else {
            try? data.write(to: file)
        }
    }

    private static func recorded(_ req: URLRequest) -> (Data, String)? {
        guard let root, let url = req.url else { return nil }
        let dir = root.appendingPathComponent(service(url), isDirectory: true)
        let base = baseName(req)
        for e in exts {
            let f = dir.appendingPathComponent(base + "." + e)
            if let d = try? Data(contentsOf: f) { return (d, mime(e)) }
        }
        return nil
    }

    private static func noteMiss(_ req: URLRequest) {
        guard let root, let url = req.url else { return }
        let log = root.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/fixture-misses.log")
        let line = "\(service(url)) \(req.httpMethod ?? "GET") \(url.path)\(url.query.map { "?" + $0 } ?? "")\n"
        if let h = try? FileHandle(forWritingTo: log) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: log)
        }
    }

    // MARK: 応答

    private static func json(_ obj: Any, _ status: Int = 200) -> (Int, Data, String, TimeInterval) {
        (status, (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8), "application/json", 0)
    }

    /// 決まった応答（書き込み・上げた写真）。録ったファイルより先に見る。当てはまらなければ nil
    static func canned(_ req: URLRequest, body: Data?) -> (Int, Data, String, TimeInterval)? {
        guard let url = req.url else { return json(["error": "URL がありません"], 400) }
        let method = req.httpMethod ?? "GET"
        let path = url.path
        if method == "GET", path.hasPrefix("/api/photo/") {
            lock.lock(); let up = uploads[path]; lock.unlock()
            if let up { return (200, up, "image/jpeg", photoDelay) }
            if let d = sample(path) { return (200, d, "image/jpeg", photoDelay) }
        }
        if method == "DELETE" { return json(["ok": true]) }
        guard service(url) == "kakera" else { return nil }
        switch (method, path) {
        case ("POST", "/api/photo"):
            return upload(body ?? Data(), contentType: req.value(forHTTPHeaderField: "Content-Type") ?? "")
        case ("POST", "/api/kakera"):
            let j = (body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            let at = j["written_at"] as? String ?? "2026-11-27T21:00:00+09:00"
            return json(["kakera": ["id": j["id"] ?? "", "body": j["body"] ?? "", "written_at": at, "katachi_id": NSNull(), "updated_at": at]], 201)
        case ("PATCH", let p) where p.hasPrefix("/api/kakera/"):
            let j = (body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            let at = j["written_at"] as? String ?? "2026-11-27T21:00:00+09:00"
            return json(["kakera": ["id": String(p.dropFirst("/api/kakera/".count)), "body": j["body"] ?? "", "written_at": at,
                                    "katachi_id": NSNull(), "updated_at": at]])
        case ("POST", "/api/track"):
            let n = ((body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["points"] as? [Any])?.count ?? 0
            return json(["added": n, "skipped": 0])
        default:
            return nil
        }
    }

    /// 見本の写真 /api/photo/kakera/fixture/sample-<幅>x<高さ>.jpg（寸法の分からない既存の写真の代わり・場面 editor.photos-in-text）
    static func sample(_ path: String) -> Data? {
        let prefix = "/api/photo/kakera/fixture/sample-"
        guard path.hasPrefix(prefix), path.hasSuffix(".jpg") else { return nil }
        let wh = path.dropFirst(prefix.count).dropLast(4).split(separator: "x").compactMap { Int($0) }
        guard wh.count == 2, (1...4000).contains(wh[0]), (1...4000).contains(wh[1]) else { return nil }
        let size = CGSize(width: wh[0], height: wh[1])
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.7) { ctx in
            UIColor(red: 0.42, green: 0.52, blue: 0.40, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.85, green: 0.82, blue: 0.70, alpha: 1).setFill()
            ctx.fill(CGRect(x: size.width * 0.25, y: size.height * 0.25, width: size.width * 0.5, height: size.height * 0.5))
        }
    }

    static func respond(_ req: URLRequest, body: Data?) -> (Int, Data, String, TimeInterval) {
        if let c = canned(req, body: body) { return c }
        if let (d, type) = recorded(req) {
            return (200, d, type, type.hasPrefix("image/") ? photoDelay : 0)
        }
        if (req.httpMethod ?? "GET") == "GET" {
            noteMiss(req)
            return json(["error": "録った応答がありません（make fixtures-record）"], 404)
        }
        return json(["ok": true])
    }

    /// multipart の file を取り出して覚え、本文に書く URL を返す（サーバーと同じ形 {key, url}）
    private static func upload(_ body: Data, contentType: String) -> (Int, Data, String, TimeInterval) {
        guard let b = contentType.components(separatedBy: "boundary=").last, !b.isEmpty else { return json(["error": "multipart ではありません"], 400) }
        let sep = Data("--\(b)".utf8)
        var file: Data?
        var parts: [Data] = []
        var rest = body[...]
        while let r = rest.range(of: sep) {
            parts.append(Data(rest[rest.startIndex..<r.lowerBound]))
            rest = rest[r.upperBound...]
        }
        for p in parts {
            guard let h = p.range(of: Data("\r\n\r\n".utf8)) else { continue }
            let head = String(decoding: p[p.startIndex..<h.lowerBound], as: UTF8.self)
            guard head.contains("name=\"file\"") else { continue }
            var content = Data(p[h.upperBound...])
            if content.suffix(2) == Data("\r\n".utf8) { content.removeLast(2) }
            file = content
        }
        guard let file else { return json(["error": "file がありません"], 400) }
        lock.lock()
        uploadCount += 1
        let key = "kakera/2026/11/fixture-upload-\(uploadCount).jpg"
        uploads["/api/photo/" + key] = file
        lock.unlock()
        return json(["key": key, "url": "/api/photo/" + key], 201)
    }

    /// URLProtocol に来た時点で httpBody はストリームに変わっていることがある
    private static func bodyData(_ req: URLRequest) -> Data? {
        if let b = req.httpBody { return b }
        guard let s = req.httpBodyStream else { return nil }
        s.open(); defer { s.close() }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 64 * 1024)
        while s.hasBytesAvailable {
            let n = s.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            out.append(buf, count: n)
        }
        return out
    }
}
#endif
