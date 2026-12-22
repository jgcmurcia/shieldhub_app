import SwiftUI
import AVKit

let lime = Color(red:0.68,green:0.96,blue:0.49)
let panel = Color(red:0.10,green:0.14,blue:0.16)
let deep = Color(red:0.04,green:0.06,blue:0.08)

@main struct ShieldHubApp: App {
    @StateObject private var model = Receiver()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ZStack {
                LinearGradient(colors:[Color(red:0.075,green:0.17,blue:0.16),deep,deep],
                               startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
                if model.me != nil { Home() } else { SignIn() }
                if phase != .active && !model.pip { deep.ignoresSafeArea() }
            }
            .environmentObject(model)
            .preferredColorScheme(.dark)
            .tint(lime)
            .onChange(of:phase) { _, value in
                if value == .background { model.background() }
                if value == .active { model.foreground = true; Task { await model.refresh() } }
            }
            .task {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--integration") { await Smoke.run(model); return }
                #endif
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds:6_000_000_000)
                    if !Task.isCancelled { await model.refresh() }
                }
            }
        }
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:"play.tv.fill").foregroundStyle(lime)
            Text("Shield Hub").fontDesign(.rounded).fontWeight(.bold)
        }.font(.title2)
    }
}
struct ActionStyle: ButtonStyle {
    var destructive = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth:.infinity).frame(height:52)
            .background(destructive ? Color(red:0.31,green:0.15,blue:0.16) : lime,
                        in:RoundedRectangle(cornerRadius:17))
            .foregroundStyle(destructive ? Color(red:1,green:0.77,blue:0.74) : deep)
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
struct SignIn: View {
    @EnvironmentObject var model: Receiver
    @State private var address = UserDefaults.standard.string(forKey:"server") ?? ""
    @State private var user = ""
    @State private var password = ""
    @State private var otp = ""
    @State private var remember = false
    @State private var showOTP = false
    @FocusState private var focused: Bool
    var canEnter: Bool { !user.isEmpty && !password.isEmpty && !address.isEmpty && !model.busy }
    func enter() {
        guard canEnter else { return }
        focused = false
        Task {
            await model.signIn(address:address,user:user,password:password,otp:otp,remember:remember)
            if model.me != nil { password = ""; otp = "" }
            if model.message.contains("segundo factor") { showOTP = true }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Brand().padding(.top,30)
                VStack(alignment:.leading,spacing:8) {
                    Text("Tu Shield,\nen la mano.").font(.system(size:39,weight:.bold,design:.rounded))
                    Text("Conéctate al servidor de tu red para ver la tele o usar el mando.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical,4)
                if let base = model.locked {
                    Text(base).font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        Task { await model.signIn(address:base,user:"",password:"",otp:"",remember:false,unlock:true) }
                    } label: { Label("Desbloquear sesión",systemImage:"faceid") }.buttonStyle(ActionStyle())
                    Button("Usar otra cuenta") { model.forget() }
                } else {
                    VStack(alignment:.leading,spacing:0) {
                        row("network") {
                            TextField("IP o servidor HTTPS",text:$address).keyboardType(.URL).textContentType(.URL)
                        }
                        Divider()
                        row("person") { TextField("Usuario",text:$user).textContentType(.username) }
                        Divider()
                        row("lock") { SecureField("Contraseña",text:$password).textContentType(.password) }
                        if showOTP {
                            Divider()
                            row("number") { SecureField("Código o recuperación",text:$otp).textContentType(.oneTimeCode) }
                        }
                    }.textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused)
                        .padding(.horizontal,16).background(panel,in:RoundedRectangle(cornerRadius:21))
                    if !showOTP { Button("Tengo doble factor") { showOTP = true }.font(.subheadline) }
                    if model.biometrics {
                        Toggle("Guardar sesión con biometría",isOn:$remember).font(.subheadline)
                    }
                    Button(action:enter) {
                        if model.busy { ProgressView().tint(deep) }
                        else { Label("Conectar",systemImage:"arrow.right") }
                    }.buttonStyle(ActionStyle()).disabled(!canEnter).opacity(canEnter ? 1:0.64)
                }
                if !model.message.isEmpty { Text(model.message).font(.subheadline).foregroundStyle(.orange) }
                Label("Solo HTTPS. Si escribes la IP sin puerto, se usará 8097.",systemImage:"lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth:510,alignment:.leading).padding(24).frame(maxWidth:.infinity)
        }.scrollDismissesKeyboard(.interactively)
    }
    func row<Content:View>(_ icon:String,@ViewBuilder content:()->Content) -> some View {
        HStack(spacing:14) { Image(systemName:icon).frame(width:22).foregroundStyle(lime); content() }.frame(minHeight:57)
    }
}

struct PlayerBox: UIViewControllerRepresentable {
    let model: Receiver
    @MainActor class Delegate: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        weak var owner: Receiver?
        init(_ model:Receiver) { owner = model }
        func playerViewControllerWillStartPictureInPicture(_ playerViewController:AVPlayerViewController) { owner?.pip = true }
        func playerViewControllerDidStopPictureInPicture(_ playerViewController:AVPlayerViewController) {
            owner?.pip = false
            if owner?.foreground == false { owner?.background() }
        }
        func playerViewController(_ playerViewController:AVPlayerViewController, failedToStartPictureInPictureWithError error:Error) {
            owner?.pip = false
            if owner?.foreground == false { owner?.background() }
        }
    }
    func makeCoordinator() -> Delegate { Delegate(model) }
    func makeUIViewController(context:Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = model.player; c.delegate = context.coordinator
        c.allowsPictureInPicturePlayback = true
        c.canStartPictureInPictureAutomaticallyFromInline = false
        return c
    }
    func updateUIViewController(_ c:AVPlayerViewController,context:Context) {}
}

final class Monitor: UIView {
    var videoLayer:AVSampleBufferDisplayLayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let videoLayer { layer.addSublayer(videoLayer) }
            setNeedsLayout()
        }
    }
    override func layoutSubviews() { super.layoutSubviews(); videoLayer?.frame = bounds }
}
struct DirectBox: UIViewRepresentable {
    let decoder: Decoder
    func makeUIView(context:Context)->Monitor {
        let screen = Monitor()
        screen.videoLayer = decoder.layer
        return screen
    }
    func updateUIView(_ screen:Monitor,context:Context) {
        if screen.videoLayer !== decoder.layer { screen.videoLayer = decoder.layer }
    }
}
