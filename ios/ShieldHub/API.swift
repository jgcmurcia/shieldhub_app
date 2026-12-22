import Foundation
import Security
import LocalAuthentication

struct Person: Codable, Identifiable {
    let id: Int
    let name: String
    let permissions: [String]?
}
struct Capture: Codable {
    let transport: String
    let profile: String
    let viewers: Int
    let audio: String
}
struct Me: Decodable {
    struct Controls: Decodable { let control, wake, quality: Bool }
    let user: Person
    let controller: Person?
    let controls: Controls
    let capture: Capture?
    let view_allowed, can_privacy, can_reclaim: Bool
    let delegation_targets: [Person]
    let `private`: Bool
}
struct Viewer: Decodable, Identifiable {
    let id, name, transport: String
    let own: Bool
}
struct ViewerList: Decodable { let viewers: [Viewer] }
struct AudioInfo: Decodable { let sdk: Int?; let duplicate: Bool }
struct Lease: Decodable { let stream: String?; let state: String; let viewers: Int }
struct Ack: Decodable { let ok: Bool }
struct HubError: LocalizedError {
    let message: String
    let status: Int
    init(_ message: String, _ status: Int = 0) { self.message = message; self.status = status }
    var errorDescription: String? { message }
}

class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class Hub {
    let base: URL
    let cookie: HTTPCookie
    let session: URLSession
    static let cookieName = "__Host-shieldhub"

    static func origin(_ input: String) throws -> URL {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = value.contains("://")
        let raw = hasScheme ? value : "https://" + value + (value.contains(":") ? "" : ":8097")
        guard !value.isEmpty, !value.contains("\\"), !value.contains("%"),
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              var c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty, !host.hasSuffix("."),
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/", (1...65535).contains(c.port ?? 443) else {
            throw HubError("Escribe solo la dirección HTTPS del servidor, sin usuario ni rutas.")
        }
        c.scheme = "https"
        c.path = ""
        c.host = host.lowercased()
        guard let url = c.url else { throw HubError("Dirección no válida.") }
        return url
    }
    static func config() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 18
        return config
    }
    init(base: URL, token: String) throws {
        guard token.utf8.count == 43, token.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              let cookie = HTTPCookie(properties: [.name: Self.cookieName, .value: token, .originURL: base,
                                                   .path: "/", .secure: "TRUE", .version: "0"]) else {
            throw HubError("La sesión no es válida.")
        }
        self.cookie = cookie
        self.base = base
        self.session = URLSession(configuration: Self.config(), delegate: NoRedirect(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    static func request(_ base: URL, _ path: String, _ body: [String:Any]?, _ cookie: HTTPCookie? = nil) throws -> URLRequest {
        let endpoints = ["login","me","presence","lease","stop","logout","key","viewers","viewers/kick",
                         "direct","privacy","control/delegate","control/reclaim","audio/capabilities"]
        guard endpoints.contains(path), (path == "login") == (cookie == nil),
              let url = URL(string: base.absoluteString + "/api/" + path) else { throw HubError("Petición inválida.") }
        var r = URLRequest(url: url)
        r.setValue("close", forHTTPHeaderField: "Connection")
        if let cookie { r.setValue(cookie.name + "=" + cookie.value, forHTTPHeaderField: "Cookie") }
        if let body {
            r.httpMethod = "POST"
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
            r.setValue("1", forHTTPHeaderField: "X-Shield-Control")
        }
        return r
    }
    static func check(_ response: URLResponse, _ data: Data) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse, data.count <= 262144 else { throw HubError("Respuesta no válida.") }
        guard http.statusCode == 200 else {
            let text = (try? JSONSerialization.jsonObject(with: data) as? [String:Any])?["error"] as? String
            let fallback = http.statusCode == 428 ? "Introduce el segundo factor." : "Respuesta HTTP \(http.statusCode)."
            throw HubError(String((text ?? fallback).prefix(180)), http.statusCode)
        }
        return http
    }
    static func login(base: URL, name: String, password: String, factor: String) async throws -> Hub {
        var fields = ["name": name, "password": password]
        if !factor.isEmpty { fields["code"] = factor }
        let session = URLSession(configuration: config(), delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request(base,"login",fields))
        let http = try check(response, data)
        guard let raw = http.value(forHTTPHeaderField: "Set-Cookie"),
              !raw.lowercased().contains("domain="),
              let c = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": raw], for: base)
                .first(where: { $0.name == cookieName && $0.isSecure && $0.isHTTPOnly && $0.path == "/" }) else {
            throw HubError("El servidor no ha entregado una sesión segura.")
        }
        return try Hub(base: base, token: c.value)
    }
    func call<T: Decodable>(_ path: String, _ body: [String:Any]? = nil) async throws -> T {
        let (data, response) = try await session.data(for: Self.request(base,path,body,cookie))
        _ = try Self.check(response, data)
        return try JSONDecoder().decode(T.self, from: data)
    }
    func post(_ path: String, _ body: [String:Any] = [:]) async throws {
        let ack: Ack = try await call(path, body)
        guard ack.ok else { throw HubError("El servidor rechazó la orden.") }
    }
    func media(_ path: String) throws -> URL {
        guard path.range(of: #"^/media/[a-f0-9]{16}/[a-f0-9]{64}/live\.m3u8\z"#, options: .regularExpression) != nil,
              let url = URL(string: base.absoluteString + path) else { throw HubError("Lista HLS incorrecta.") }
        return url
    }
}

// One session per installation. The password and second factor are never persisted.
enum Vault {
    static func query(_ base: URL) -> [String:Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ShieldHub.session.v1",
         kSecAttrAccount as String: base.absoluteString]
    }
    static func clear(_ base: URL) {
        SecItemDelete(query(base) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "lockedOrigin")
    }
    static func save(_ hub: Hub) -> Bool {
        guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                        .biometryCurrentSet, nil) else { return false }
        var q = query(hub.base)
        q[kSecAttrAccessControl as String] = acl
        q[kSecValueData as String] = Data(hub.cookie.value.utf8)
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { return false }
        UserDefaults.standard.set(hub.base.absoluteString, forKey:"lockedOrigin")
        return true
    }
    static func unlock(_ base: URL) async throws -> String {
        try await Task.detached {
            var q = query(base)
            let context = LAContext()
            context.localizedReason = "Abrir tu sesión de Shield Hub"
            q[kSecUseAuthenticationContext as String] = context
            q[kSecReturnData as String] = true
            var item: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary, &item)
            guard status == errSecSuccess, let d = item as? Data, let value = String(data:d,encoding:.utf8)
            else { throw HubError("No se pudo desbloquear. Usa tu contraseña.") }
            return value
        }.value
    }
}
