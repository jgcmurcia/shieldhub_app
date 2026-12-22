import Foundation
import AVFoundation
import UIKit

// The gateway sends 13-byte headers followed by H.264 Annex B access units.
struct Wire {
    private var bytes = Data()
    mutating func receive(_ data: Data, packet: (UInt8, Int64, Data) throws -> Void) throws {
        bytes.append(data)
        let bad = HubError("Paquete de vídeo incorrecto.")
        var offset = 0
        while bytes.count - offset >= 13 {
            let kind = bytes[offset]
            let length = bytes[(offset+9)..<(offset+13)].reduce(0) { ($0 << 8) | Int($1) }
            guard (1...9).contains(kind), length <= 4*1024*1024, kind != 7 || length == 8,
                  kind != 8 || length == 0, kind > 3 || length > 0 else { throw bad }
            let end = offset + 13 + length
            if end > bytes.count { break }
            let pts = bytes[(offset+1)..<(offset+9)].reduce(Int64(0)) { ($0 << 8) | Int64($1) }
            try packet(kind, pts, bytes.subdata(in: (offset+13)..<end))
            offset = end
        }
        if offset > 0 { bytes.removeSubrange(0..<offset) }
    }
    static func units(_ data: Data) -> [Data] {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Data] in
            var start: Int?
            var zeros = 0
            var result: [Data] = []
            for i in 0..<raw.count {
                if raw[i] == 0 { zeros += 1; continue }
                if raw[i] == 1 && zeros >= 2 {
                    if let s = start, i - zeros > s { result.append(data.subdata(in: s..<(i-zeros))) }
                    start = i+1
                    if result.count > 256 { return [] }
                }
                zeros = 0
            }
            if let s = start, s < data.count { result.append(data.subdata(in:s..<data.count)) }
            return result
        }
    }
}

final class Decoder {
    let layer = AVSampleBufferDisplayLayer()
    private var format: CMVideoFormatDescription?
    private var waitingForKey = true
    private let bad = HubError("No se pudo decodificar H.264. Prueba HLS.")
    init() { layer.videoGravity = .resizeAspect }
    private func configure(_ units: [Data]) throws {
        guard let sps = units.first(where: { ($0.first ?? 0) & 31 == 7 }),
              let pps = units.first(where: { ($0.first ?? 0) & 31 == 8 }) else { throw bad }
        let sizes = [sps.count, pps.count]
        let code = sps.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            pps.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                let ptrs = [a.bindMemory(to: UInt8.self).baseAddress!,b.bindMemory(to: UInt8.self).baseAddress!]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault,
                    parameterSetCount: 2, parameterSetPointers: ptrs, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        guard code == noErr else { throw bad }
        waitingForKey = true
    }
    func accept(_ type: UInt8, _ pts: Int64, _ data: Data) throws {
        if type == 9 { throw HubError("La captura se ha interrumpido.") }
        if type == 1 { try configure(Wire.units(data)); return }
        guard type == 2 || type == 3, let format, !waitingForKey || type == 2 else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { throw bad }
        if !renderer.isReadyForMoreMediaData { waitingForKey = true; return }
        var avcc = Data()
        for unit in Wire.units(data) {
            var n = UInt32(unit.count).bigEndian
            withUnsafeBytes(of: &n) { avcc.append(contentsOf:$0) }
            avcc.append(unit)
        }
        guard !avcc.isEmpty else { throw bad }
        let size = avcc.count
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator:kCFAllocatorDefault,memoryBlock:nil,blockLength:size,
            blockAllocator:kCFAllocatorDefault,customBlockSource:nil,offsetToData:0,dataLength:size,
            flags:0,blockBufferOut:&block) == noErr, let block else { throw bad }
        let result = avcc.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            CMBlockBufferReplaceDataBytes(with:p.baseAddress!,blockBuffer:block,offsetIntoDestination:0,dataLength:size)
        }
        guard result == noErr else { throw bad }
        var timing = CMSampleTimingInfo(duration:.invalid, presentationTimeStamp:CMTime(value:pts,timescale:1000000),
                                        decodeTimeStamp:.invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator:kCFAllocatorDefault,dataBuffer:block,formatDescription:format,
            sampleCount:1,sampleTimingEntryCount:1,sampleTimingArray:&timing,sampleSizeEntryCount:1,
            sampleSizeArray:[size],sampleBufferOut:&sample) == noErr, let sample else { throw bad }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments,0),to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        waitingForKey = false
        renderer.enqueue(sample)
    }
}

// URLSession uses a single ordered delegate queue. No redirects, retries or audio capture.
final class Direct: NoRedirect, URLSessionDataDelegate, @unchecked Sendable {
    let decoder = Decoder()
    private var wire = Wire()
    private var session: URLSession?
    private var failed: ((Error) -> Void)?
    func start(_ hub: Hub, profile: String, onFailure: @escaping (Error)->Void) throws {
        let request = try Hub.request(hub.base, "direct", ["profile":profile, "audio":"off", "web_confirmed":false], hub.cookie)
        failed = onFailure
        let config = Hub.config()
        config.timeoutIntervalForResource = 24 * 3600
        session = URLSession(configuration:config, delegate:self, delegateQueue:.main)
        session?.dataTask(with:request).resume()
    }
    func stop() {
        failed = nil
        session?.invalidateAndCancel()
        session = nil
        decoder.layer.removeFromSuperlayer()
    }
    private func fail(_ error: Error) {
        let callback = failed
        stop()
        callback?(error)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition)->Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, response.mimeType == "application/octet-stream" else {
            completionHandler(.cancel)
            fail(HubError("Directo no disponible (\(code)). Comprueba los permisos y la captura activa.",code))
            return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failed != nil else { return }
        do { try wire.receive(data, packet: decoder.accept) } catch { fail(error) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        fail(error ?? HubError("Emisión finalizada. Pulsa Ver en directo para volver a entrar."))
    }
}
