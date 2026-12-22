import SwiftUI

struct Home: View {
    @EnvironmentObject var model: Receiver
    @State private var settings = false
    @State private var confirmAudio = false
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height && model.playing
            let w = wide ? geo.size.width : min(geo.size.width-36,540)
            VStack(spacing:0) {
                if !wide {
                    HStack {
                        Brand()
                        Spacer()
                        Button { settings = true } label:{
                            Image(systemName:"person.2.fill").font(.body).frame(width:46,height:44)
                                .background(.white.opacity(0.08),in:Capsule())
                        }.accessibilityLabel("Cuenta y espectadores")
                    }.frame(width:w).padding(.bottom,12).padding(.top,6)
                }
                screen.frame(width:w,height:wide ? geo.size.height : w*9/16)
                    .clipShape(RoundedRectangle(cornerRadius:wide ? 0:20))
                    .overlay { if !wide { RoundedRectangle(cornerRadius:20).stroke(.white.opacity(0.1)) } }
                if !wide {
                    ScrollView {
                        VStack(spacing:16) {
                            if !model.message.isEmpty {
                                HStack { Text(model.message).font(.footnote).foregroundStyle(.orange)
                                    Spacer()
                                    Button { model.message = "" } label: { Image(systemName:"xmark.circle") }
                                }
                            }
                            if !model.playing { options }
                            Button {
                                if model.playing { model.stop(); Task { await model.refresh() } }
                                else if model.needsConsent { confirmAudio = true }
                                else { model.start() }
                            } label:{
                                Label(model.playing ? "Salir del directo" : model.title,systemImage:model.playing ? "stop.fill" : "play.fill")
                            }
                            .buttonStyle(ActionStyle(destructive:model.playing))
                            .disabled(!canStart && !model.playing)
                            .opacity(!canStart && !model.playing ? 0.5:1)
                            Remote()
                        }.frame(width:w).padding(.top,14).padding(.bottom,20)
                    }.scrollIndicators(.hidden)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .sheet(isPresented:$settings) { People().environmentObject(model) }
        .alert("¿Desviar el sonido de la tele?",isPresented:$confirmAudio) {
            Button("Cancelar",role:.cancel) { model.route = "off" }
            Button("Escuchar en el iPhone") { model.start(consent:true) }
        } message:{ Text("Mientras esté activa esta captura, la Shield puede quedarse sin sonido en el salón.") }
    }
    var canStart: Bool { model.me?.view_allowed == true && model.connected }
    var screen: some View {
        ZStack {
            Color.black
            if model.playing {
                if let stream = model.direct { DirectBox(decoder:stream.decoder) }
                else { PlayerBox(model:model) }
                if !model.ready {
                    VStack(spacing:10) { ProgressView(); Text("Esperando imagen…").font(.footnote) }
                        .allowsHitTesting(false)
                }
            } else {
                LinearGradient(colors:[panel,Color(red:0.065,green:0.095,blue:0.11)],startPoint:.topLeading,endPoint:.bottomTrailing)
                VStack(spacing:10) {
                    Image(systemName:canStart ? "play.tv" : "lock.shield").font(.system(size:44,weight:.light)).foregroundStyle(lime)
                    Text(!model.connected ? "Sin conexión" : (!canStart ? "Acceso restringido" : (model.me?.capture == nil ? "Tu Shield está lista" : "Hay un directo activo")))
                        .font(.headline)
                    if let capture = model.me?.capture {
                        Text("\(capture.transport.uppercased())  ·  \(capture.viewers) en directo")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
    @ViewBuilder var options: some View {
        if let shared = model.me?.capture {
            Label(shared.transport == "direct" || shared.audio == "off" ? "Te unes con imagen y sin sonido en el iPhone." : "Esta emisión HLS ya incluye sonido.",
                  systemImage:"rectangle.on.rectangle").font(.footnote).foregroundStyle(.secondary)
        } else {
            Picker("Reproductor",selection:$model.mode) {
                Text("HLS · PiP").tag("hls")
                Text("Directo · rápido").tag("direct")
            }.pickerStyle(.segmented).onChange(of:model.mode) { _,_ in model.route = "off" }
            HStack {
                if model.engine == "hls" && model.canListen {
                    Menu {
                        Picker("Sonido",selection:$model.route) {
                            Text("Solo TV").tag("off")
                            if (model.audio?.sdk ?? 30) >= 30 { Text("Solo iPhone").tag("auto") }
                            if model.audio?.duplicate == true { Text("TV + iPhone · experimental").tag("dup") }
                        }
                    } label: {
                        Label(model.route == "off" ? "Solo TV" : (model.route == "dup" ? "TV + iPhone" : "Solo iPhone"),systemImage:"speaker.wave.2")
                    }
                } else { Label("Sonido en la TV",systemImage:"tv").foregroundStyle(.secondary) }
                Spacer()
                if model.me?.controls.quality == true {
                    Menu {
                        Picker("Calidad",selection:$model.profile) {
                            Text("1080p · 60").tag("1080-60"); Text("1080p · 30").tag("1080")
                            Text("720p").tag("720"); Text("480p").tag("480")
                        }
                    } label: { Label(model.profile == "1080-60" ? "1080p60" : model.profile + "p",systemImage:"slider.horizontal.3") }
                }
            }.font(.subheadline)
        }
    }
}
struct Remote: View {
    @EnvironmentObject var model:Receiver
    func key(_ name:String,_ symbol:String,_ label:String)->some View {
        Button { model.key(name) } label: {
            Image(systemName:symbol).font(.system(size:19,weight:.semibold)).foregroundStyle(.white)
                .frame(minWidth:48,minHeight:48).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }
    var body: some View {
        VStack(spacing:14) {
            HStack {
                Text("Mando").font(.title3.bold())
                Spacer()
                Text(model.me?.controls.control == true ? "Tienes el control" : (model.me?.controller?.name ?? "Solo imagen"))
                    .lineLimit(1).font(.footnote).foregroundStyle(.secondary)
            }
            if model.me?.controls.control == true {
                HStack {
                    VStack(spacing:10) {
                        key("back","arrow.uturn.backward","Atrás")
                        key("home","house","Inicio")
                        key("menu","line.3.horizontal","Menú")
                    }.background(panel,in:Capsule())
                    Spacer()
                    ZStack {
                        Circle().fill(panel).overlay { Circle().stroke(.white.opacity(0.08)) }
                        HStack {key("left","chevron.left","Izquierda"); Spacer(); key("right","chevron.right","Derecha")}
                        VStack {key("up","chevron.up","Arriba"); Spacer(); key("down","chevron.down","Abajo")}
                        Button("OK") { model.key("ok") }.font(.headline.bold()).frame(width:62,height:62)
                            .background(lime,in:Circle()).foregroundStyle(deep).contentShape(Circle())
                    }.frame(maxWidth:187).aspectRatio(1,contentMode:.fit)
                    Spacer()
                    VStack(spacing:10) {
                        key("volumeup","plus","Subir volumen de la Shield")
                        key("mute","speaker.slash","Silenciar la Shield")
                        key("volumedown","minus","Bajar volumen de la Shield")
                    }.background(panel,in:Capsule())
                }
                HStack {
                    key("channelup","chevron.up.2","Canal siguiente"); Spacer()
                    key("rewind","backward.fill","Retroceder"); Spacer()
                    key("play","playpause.fill","Reproducir o pausar"); Spacer()
                    key("forward","forward.fill","Avanzar"); Spacer()
                    key("channeldown","chevron.down.2","Canal anterior")
                }.padding(.horizontal,6).background(panel,in:Capsule())
            } else { Text("Puedes ver la pantalla cuando tengas acceso. El mando se habilita al recibir el control.").font(.footnote).foregroundStyle(.secondary) }
            if model.me?.controls.wake == true { Button("Despertar la Shield") { model.key("wake") }.frame(minHeight:44) }
        }.disabled(!model.connected)
    }
}
struct People: View {
    @EnvironmentObject var model: Receiver
    @Environment(\.dismiss) var dismiss
    @State private var selected: Viewer?
    @State private var privacy = false
    var body: some View {
        NavigationStack {
            List {
                if let me = model.me {
                    Section {
                        Label(me.user.name,systemImage:"person.circle")
                        if let url = model.hub?.base { Text(url.absoluteString).font(.caption).foregroundStyle(.secondary) }
                        if me.can_privacy {
                            Button(me.private ? "Desactivar modo privado" : "Activar modo privado") { privacy = true }
                        }
                    }
                    if me.can_reclaim || !me.delegation_targets.isEmpty {
                        Section("Mando") {
                            if me.can_reclaim {
                                Button("Finalizar cesión") { Task { await model.action("control/reclaim",[:]) } }
                            }
                            ForEach(me.delegation_targets) { target in
                                Menu("Ceder a \(target.name)") {
                                    ForEach([5,15,30,60],id:\.self) { m in
                                        Button("\(m) minutos") { Task { await model.action("control/delegate",["id":target.id,"minutes":m]) } }
                                    }
                                }
                            }
                        }
                    }
                    Section("Espectadores visibles") {
                        if model.viewers.isEmpty { Text("Sin reproducciones visibles").foregroundStyle(.secondary) }
                        ForEach(model.viewers) { v in
                            HStack {
                                VStack(alignment:.leading) { Text(v.name); Text(v.transport.uppercased()).font(.caption) }
                                Spacer()
                                Button("Desconectar",role:.destructive) { selected = v }
                            }
                        }
                    }
                    if !model.message.isEmpty { Text(model.message).foregroundStyle(.orange) }
                    Button("Cerrar sesión",role:.destructive) { dismiss(); model.logout() }
                }
            }.navigationTitle("Mi Shield").toolbar { Button("Listo") { dismiss() } }
            .task { while !Task.isCancelled { await model.list(); try? await Task.sleep(nanoseconds:5_000_000_000) } }
            .alert("¿Cambiar el modo privado?",isPresented:$privacy) {
                Button("Cancelar",role:.cancel) {}
                Button("Continuar",role:.destructive) {
                    if let me = model.me { Task { await model.action("privacy",["enabled":!me.private]); await model.list() } }
                }
            } message: { Text("Se cerrarán todas las reproducciones remotas. La televisión seguirá funcionando.") }
            .confirmationDialog("¿Desconectar esta reproducción?",isPresented:Binding(get:{selected != nil},set:{if !$0 { selected = nil }}),titleVisibility:.visible,presenting:selected) { v in
                Button("Desconectar a \(v.name)",role:.destructive) {
                    Task { await model.action("viewers/kick",["id":v.id]); await model.list() }
                }
            }
        }
    }
}
