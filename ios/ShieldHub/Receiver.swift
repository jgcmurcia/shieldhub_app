import AVKit
import SwiftUI
import LocalAuthentication

@MainActor final class Receiver: ObservableObject {
    @Published var me: Me?
    @Published var message = ""
    @Published var busy = false
    @Published var playing = false
    @Published var ready = false
    @Published var pip = false
    @Published var direct: Direct?
    @Published var viewers: [Viewer] = []
    @Published var audio: AudioInfo?
    @Published var mode = "hls"
    @Published var route = "off"
    @Published var profile = "1080-60"
    @Published var locked = UserDefaults.standard.string(forKey:"lockedOrigin")
    @Published var connected = false
    @Published var foreground = true
    let player = AVPlayer()
    private(set) var hub: Hub?
    private var keyBusy = false
    private var play: Task<Void,Never>?
    private var leaseID: String?
    private var mediaPath: String?
    private var edition = 0
    private var pollID = 0
    var canListen: Bool { me?.user.permissions?.contains("audio") == true }
    var biometrics: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil) }
    var engine: String { me?.capture?.transport ?? mode }
    var needsConsent: Bool { me?.capture == nil && mode == "hls" && route == "auto" }
    var title: String { me?.capture == nil ? "Ver en directo" : "Unirme al directo" }

    func errorText(_ error: Error) -> String {
        if let e = error as? HubError { return e.message }
        if let e = error as? URLError {
            switch e.code {
            case .serverCertificateUntrusted, .secureConnectionFailed, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                return "Comprueba la fecha, la dirección y la confianza del certificado en Ajustes de iOS."
            default: return "Servidor inaccesible. Revisa la dirección, la conexión y el permiso de red local."
            }
        }
        return "No se pudo completar la operación. Verifica que usas Shield Hub 0.4.0."
    }
    private func issue(_ error: Error) {
        if (error as? HubError)?.status == 401 { logout(revoke:false) }
        message = errorText(error)
    }
    func signIn(address: String, user: String, password: String, otp: String, remember: Bool,
                unlock: Bool = false) async {
        guard !busy, hub == nil else { return }
        busy = true; message = ""
        defer { busy = false }
        do {
            let base = try Hub.origin(address)
            let client: Hub
            if unlock {
                guard locked == base.absoluteString else { throw HubError("Servidor distinto.") }
                client = try await Hub(base:base, token:Vault.unlock(base))
            } else {
                client = try await Hub.login(base:base,name:user.trimmingCharacters(in:.whitespacesAndNewlines),
                                             password:password,factor:otp.trimmingCharacters(in:.whitespacesAndNewlines))
            }
            try await client.post("presence")
            let snapshot: Me = try await client.call("me")
            guard foreground else { return }
            if !unlock {
                forget()
                Vault.clear(base)
                if remember {
                    if Vault.save(client) { locked = base.absoluteString }
                    else { message = "No se pudo proteger la sesión. Solo estará disponible en memoria." }
                }
            }
            UserDefaults.standard.set(base.absoluteString,forKey:"server")
            hub = client; me = snapshot; connected = true
            if canListen {
                Task {
                    let info: AudioInfo? = try? await client.call("audio/capabilities",[:])
                    if hub === client { audio = info }
                }
            }
        } catch {
            if unlock && (error as? HubError)?.status == 401 { forget() }
            message = errorText(error)
        }
    }
    func forget() {
        if let locked, let base = URL(string:locked) { Vault.clear(base) }
        locked = nil
    }
    func logout(revoke: Bool = true, lockOnly: Bool = false) {
        let old = hub
        stop()
        hub = nil; me = nil; connected = false; audio = nil; viewers = []; message = ""
        route = "off"; mode = "hls"; profile = "1080-60"; pollID += 1
        if !lockOnly { forget() }
        if revoke, let old { Task { try? await old.post("logout") } }
    }
    func background() {
        foreground = false
        if !pip {
            stop()
            if locked != nil { logout(revoke:false,lockOnly:true) }
        }
    }
    func refresh() async {
        guard let client = hub, foreground || pip else { return }
        pollID += 1
        let tick = pollID
        do {
            try await client.post("presence")
            let snapshot: Me = try await client.call("me")
            guard client === hub, tick == pollID else { return }
            me = snapshot; connected = true
            if !snapshot.view_allowed && playing { stop(); message = "El servidor ha cerrado la visualización." }
        } catch {
            guard client === hub, tick == pollID else { return }
            connected = false; issue(error)
        }
    }
    func action(_ endpoint: String, _ body: [String:Any], reload: Bool = true) async {
        guard let client = hub else { return }
        do {
            try await client.post(endpoint,body)
            guard client === hub else { return }
            if endpoint == "privacy" { stop() }
            if reload { await refresh() }
        } catch { if client === hub { issue(error) } }
    }
    func key(_ name: String) {
        guard !keyBusy, connected, (name == "wake" ? me?.controls.wake : me?.controls.control) == true else { return }
        keyBusy = true
        UIImpactFeedbackGenerator(style:.soft).impactOccurred()
        Task {
            await action("key",["key":name],reload:false)
            try? await Task.sleep(nanoseconds:120_000_000)
            keyBusy = false
        }
    }
    func list() async {
        guard let client = hub else { return }
        do {
            let rows: ViewerList = try await client.call("viewers")
            if client === hub { viewers = rows.viewers }
        } catch { if client === hub { issue(error) } }
    }

    func start(consent: Bool = false) {
        guard let client = hub, connected, me?.view_allowed == true, !playing, foreground else { return }
        let preferred = mode
        let requested = route
        let requestedProfile = profile
        playing = true; ready = false; message = ""; route = "off"
        UIApplication.shared.isIdleTimerDisabled = true
        edition += 1
        let ticket = edition
        play = Task {
            do {
                let fresh: Me = try await client.call("me")
                guard ticket == edition else { return }
                guard fresh.view_allowed else { throw HubError("Visualización bloqueada.") }
                me = fresh
                let shared = fresh.capture
                let quality = shared?.profile ?? (fresh.controls.quality ? requestedProfile : "1080-60")
                let transport = shared?.transport ?? preferred
                if transport == "direct" {
                    let stream = Direct()
                    direct = stream
                    try stream.start(client,profile:quality) { [weak self] error in
                        Task { @MainActor in
                            guard let self, self.edition == ticket else { return }
                            self.stop(); self.issue(error)
                        }
                    }
                    for _ in 0..<180 {
                        try await Task.sleep(nanoseconds:250_000_000)
                        guard ticket == edition else { return }
                        if stream.decoder.layer.isReadyForDisplay { ready = true; return }
                    }
                    throw HubError("Sin imagen. Comprueba la Shield o cambia a HLS.")
                }
                guard transport == "hls" else { throw HubError("Motor desconocido.") }
                let sound = shared?.audio ?? requested
                guard ["off","auto","aac","dup"].contains(sound), sound == "off" || canListen else {
                    throw HubError("La emisión actual requiere permiso de audio.")
                }
                if shared == nil && sound == "auto" && !consent { throw HubError("Confirma el cambio de audio antes de iniciar.") }
                let clientID = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
                leaseID = clientID
                let didConfirm = shared == nil && sound == "auto" && consent
                var body: [String:Any] = ["client":clientID,"profile":quality,"audio":sound,"start":true,"web_confirmed":didConfirm]
                var waiting = 0
                while ticket == edition {
                    let result: Lease = try await client.call("lease",body)
                    guard ticket == edition else {
                        Task { try? await client.post("stop",["client":clientID]) }
                        return
                    }
                    body = ["client":clientID]
                    if let path = result.stream {
                        if path != mediaPath {
                            let url = try client.media(path)
                            let audioSession = AVAudioSession.sharedInstance()
                            try audioSession.setCategory(.playback,mode:.moviePlayback,options:sound == "off" ? [.mixWithOthers] : [])
                            try audioSession.setActive(true)
                            let asset = AVURLAsset(url:url,options:[AVURLAssetHTTPCookiesKey:[client.cookie]])
                            player.replaceCurrentItem(with:AVPlayerItem(asset:asset))
                            player.play()
                            mediaPath = path
                        }
                    } else if mediaPath != nil {
                        player.replaceCurrentItem(with:nil); mediaPath = nil; ready = false
                    }
                    if !ready { waiting += 1 }
                    if waiting > 20 { throw HubError("Sin imagen tras un minuto. Comprueba la Shield.") }
                    for _ in 0..<12 {
                        try await Task.sleep(nanoseconds:250_000_000)
                        guard ticket == edition else { return }
                        if player.currentItem?.status == .failed {
                            throw HubError("HLS no ha podido abrir el vídeo. Comprueba el certificado o prueba Directo.")
                        }
                        if player.timeControlStatus == .playing && !ready { ready = true }
                    }
                }
            } catch {
                if ticket == edition { stop(); issue(error) }
            }
        }
    }
    func stop() {
        edition += 1
        play?.cancel(); play = nil
        direct?.stop(); direct = nil
        if let id = leaseID, let client = hub {
            Task { try? await client.post("stop",["client":id]) }
        }
        leaseID = nil; mediaPath = nil
        player.pause(); player.replaceCurrentItem(with:nil)
        if playing { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
        UIApplication.shared.isIdleTimerDisabled = false
        playing = false; ready = false; pip = false
    }
}
