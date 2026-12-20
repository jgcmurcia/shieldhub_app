package io.github.jgcmurcia.shieldhubtv

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.*

class ProtocolTest {
    private val base = Protocol.origin("hub.example:8097")
    private val info = JSONObject().put("view_allowed",true)
    private fun capture(mode:String,audio:String)=info.put("capture",JSONObject()
        .put("transport",mode).put("profile","720").put("audio",audio))

    @Test fun bareAddressUsesLocalHubPort() {
        assertEquals("https://hub.example:8097/",Protocol.origin("hub.example").toString())
        assertEquals("https://hub.example/",Protocol.origin("https://hub.example/").toString())
        for (addr in listOf("http://hub.example","https://u:pw@hub.example","hub.example/x","a#f","h?foo","")) {
            assertThrows(IllegalArgumentException::class.java){Protocol.origin(addr)}
        }
    }
    @Test fun mediaIsScopedToOrigin() {
        val path="/media/"+"a".repeat(16)+"/"+"b".repeat(64)+"/"
        Protocol.checkPath(base,base.resolve(path+"seg000000001.ts")!!)
        Protocol.checkPath(base,base.resolve(path+"live.m3u8")!!)
        for (url in listOf("https://other.example:8097/api/me","/api/users","/api/me?x=1",
            "https://hub.example/api/me", "http://hub.example:8097/api/me",path+"wrong.ts")) {
            assertThrows(IOException::class.java) { Protocol.checkPath(base,base.resolve(url)!!) }
        }
    }
    @Test fun tvNeverStartsRemoteAudio() {
        for(mode in listOf("direct","hls")) {
            val p=Protocol.start(info,mode)
            assertEquals("off",p.audio)
            assertFalse(p.body().getBoolean("web_confirmed"))
            assertEquals("1080-60",p.profile)
        }
    }
    @Test fun secondReceiverFollowsTransportAndProfile() {
        val p=Protocol.start(capture("direct","auto"),"hls")
        assertEquals("direct",p.mode)
        assertEquals("720",p.profile)
        assertEquals("off",p.audio)
    }
    @Test fun activeHlsNeverCreatesNewExclusiveAudioSession() {
        val p=Protocol.start(capture("hls","auto"),"direct")
        assertEquals("hls",p.mode)
        assertEquals("auto",p.audio)
        assertFalse(p.body().getBoolean("web_confirmed"))
    }
    @Test fun privateModeDeniesStart() {
        assertThrows(HubFailure::class.java){ Protocol.start(info.put("view_allowed",false),"direct") }
    }
    private fun input(kind:Int,size:Int,data:ByteArray=byteArrayOf()): DataInputStream {
        val b=ByteArrayOutputStream()
        DataOutputStream(b).use { it.writeByte(kind);it.writeLong(123456L);it.writeInt(size);it.write(data) }
        return DataInputStream(b.toByteArray().inputStream())
    }
    @Test fun framingAndSize() {
        val p=Protocol.next(input(7,8,byteArrayOf(0,0,7,-128,0,0,4,56)))
        assertEquals(1920 to 1080,p.size())
        assertEquals(123456L,p.pts)
        assertEquals(8,Protocol.next(input(8,0)).kind)
    }
    @Test fun malformedPacketsFailBeforeAllocation() {
        for ((k,n) in listOf(0 to 0,7 to 4,1 to -1,2 to 0,3 to 4194305,8 to 20)) {
            assertThrows(IOException::class.java){Protocol.next(input(k,n))}
        }
        assertThrows(EOFException::class.java){Protocol.next(input(2,15))}
    }
    @Test fun splitAvcHeaders() {
        val (sps,pps)=Protocol.avcConfig(byteArrayOf(0,0,0,1,103,66,23,0,0,1,104,11))
        assertArrayEquals(byteArrayOf(0,0,0,1,103,66,23),sps)
        assertArrayEquals(byteArrayOf(0,0,0,1,104,11),pps)
        assertThrows(IllegalArgumentException::class.java) { Protocol.avcConfig(byteArrayOf(1,2,3)) }
    }
}
