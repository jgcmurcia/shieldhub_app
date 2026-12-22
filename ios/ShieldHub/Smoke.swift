#if DEBUG && targetEnvironment(simulator)
import AVKit
import SwiftUI

@MainActor enum Smoke {
    static func report(_ text: String) {
        let url = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("test.txt")
        try? text.write(to:url,atomically:true,encoding:.utf8)
    }
    static func require(_ valid: Bool,_ detail: String) throws {
        if !valid { throw HubError(detail) }
    }
    static func wait(_ time: Int, for condition: ()->Bool) async throws {
        for _ in 0..<time {
            if condition() { return }
            try await Task.sleep(nanoseconds:250_000_000)
        }
        throw HubError("Tiempo agotado")
    }
    static func screenshot(_ name: String) async throws {
        let marker = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(name + ".captured")
        report(name)
        try await wait(120) { FileManager.default.fileExists(atPath:marker.path) }
    }
    static func run(_ model: Receiver) async {
        var phase = "protocol"
        do {
            let origin = try Hub.origin("127.0.0.1")
            try require(origin.absoluteString == "https://127.0.0.1:8097","origin")
            for invalid in ["http://localhost","https://u@localhost","localhost/path","a#b","host?x"] {
                try require((try? Hub.origin(invalid)) == nil,"bad URL accepted")
            }
            var wire = Wire()
            var parts = 0
            let bytes = Data([UInt8(8)]+Array(repeating:UInt8(0),count:12))
            for byte in bytes+bytes { try wire.receive(Data([byte])) { _,_,_ in parts += 1 } }
            try require(parts == 2,"frame split")
            let bad = Data([UInt8(2)]+Array(repeating:UInt8(0),count:8)+[127,255,255,255])
            try require((try? wire.receive(bad) { _,_,_ in }) == nil,"packet limit")
            try await screenshot("login")
            phase = "HTTPS"
            guard let password = ProcessInfo.processInfo.environment["HUB_TEST_PASS"] else { throw HubError("Missing demo session") }
            await model.signIn(address:origin.absoluteString,user:"viewer",password:password,otp:"",remember:false)
            guard let hub = model.hub else { throw HubError("Login failed") }
            try require(model.me?.controls.control == false && model.me?.view_allowed == true,"guest")
            try require((try? hub.media("https://example.org/live.m3u8")) == nil,"foreign media")
            do { try await hub.post("key",["key":"ok"]); throw HubError("guest control") }
            catch let e as HubError where e.status == 403 {}
            phase = "direct"; report(phase)
            model.mode = "direct"; model.start()
            try await wait(140) { model.ready || !model.playing }
            try require(model.direct?.decoder.layer.isReadyForDisplay == true,"no decoded video")
            await model.list()
            try require(model.viewers.contains { $0.own && $0.transport == "direct" },"viewer not listed")
            try await screenshot("direct-ready")
            model.stop()
            try await Task.sleep(nanoseconds:3_000_000_000)
            await model.refresh()
            phase = "hls"; report(phase)
            model.mode = "hls"; model.start()
            try await wait(180) { model.ready || !model.playing }
            try require(model.player.timeControlStatus == .playing,"HLS not playing")
            try await screenshot("hls-ready")
            try await wait(24) { model.player.currentTime().seconds > 0 }
            try require(model.player.currentTime().seconds > 0,"HLS time")
            await model.list()
            guard let viewer = model.viewers.first(where: { $0.own && $0.transport == "hls" }) else { throw HubError("Missing lease") }
            phase = "kick"
            try await hub.post("viewers/kick",["id":viewer.id])
            try await wait(40) { !model.playing }
            try require(model.player.currentItem == nil && model.hub != nil,"kick did not stop")
            phase = "logout"
            try await hub.post("logout")
            await model.refresh()
            try require(model.hub == nil && model.me == nil,"stale session")
            phase = "remote"
            await model.signIn(address:origin.absoluteString,user:"pilot",password:password,otp:"",remember:false)
            guard let pilot = model.hub, model.me?.controls.control == true else { throw HubError("No control") }
            let peer = try await Hub.login(base:origin,name:"guestpad",password:password,factor:"")
            await model.refresh()
            guard let target = model.me?.delegation_targets.first(where:{ $0.name == "guestpad" }) else {
                throw HubError("Missing second operator")
            }
            try await pilot.post("key",["key":"ok"])
            try await pilot.post("control/delegate",["id":target.id,"minutes":5])
            let delegated: Me = try await peer.call("me")
            try require(delegated.controls.control,"missing grant")
            await model.refresh()
            try require(model.me?.controls.control == false,"control retained")
            try await pilot.post("control/reclaim")
            await model.refresh()
            try require(model.me?.controls.control == true,"no reclaim")
            model.mode = "direct"; model.start()
            try await wait(100) { model.ready || !model.playing }
            try require(model.ready,"no remote video")
            try await screenshot("remote-ready")
            model.stop()
            try await peer.post("logout")
            try await pilot.post("logout")
            report("PASS")
        } catch {
            report("FAIL \(phase) \(error.localizedDescription) \(model.message)")
            model.stop()
        }
    }
}
#endif
