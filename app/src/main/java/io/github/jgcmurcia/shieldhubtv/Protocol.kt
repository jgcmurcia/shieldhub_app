package io.github.jgcmurcia.shieldhubtv

import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONObject
import java.io.DataInputStream
import java.io.IOException
import java.nio.ByteBuffer

class HubFailure(val status: Int, message: String) : IOException(message)

object Protocol {
    const val COOKIE = "__Host-shieldhub"
    const val DIRECT = "direct"
    const val HLS = "hls"
    const val MAX_PACKET = 4 * 1024 * 1024
    val tokenPattern = Regex("[A-Za-z0-9_-]{43}")
    val playlist = Regex("/media/[a-f0-9]{16}/[a-f0-9]{64}/live[.]m3u8")
    val media = Regex("/media/[a-f0-9]{16}/[a-f0-9]{64}/(live[.]m3u8|seg[0-9]{9}[.]ts)")
    val keys = setOf("up","down","left","right","ok","back","play","channelup","channeldown")

    fun origin(raw: String): HttpUrl {
        val value = raw.trim().trimEnd('/')
        require(value.isNotEmpty() && value.none { it.isWhitespace() || it in "@?#\\" })
        val address = if ("://" in value) value else "https://" + value + if (':' in value) "" else ":8097"
        require('/' !in address.substringAfter("://"))
        val url = requireNotNull(address.toHttpUrlOrNull())
        require(url.isHttps && url.username.isEmpty() && url.password.isEmpty() && url.encodedPath == "/")
        return url
    }

    fun checkPath(base: HttpUrl, url: HttpUrl) {
        if (!url.isHttps || url.host != base.host || url.port != base.port ||
            url.username.isNotEmpty() || url.password.isNotEmpty() || url.query != null || url.fragment != null ||
            !(url.encodedPath in setOf("/api/login","/api/logout","/api/me","/api/presence",
                "/api/key","/api/direct","/api/lease","/api/stop") || media.matches(url.encodedPath)))
            throw IOException("El servidor ha solicitado una ruta no permitida.")
    }

    // TV receivers never ask Android to redirect sound. A shared HLS stream can
    // already contain audio. Match that lease without consenting to a new one.
    fun start(info: JSONObject, preferred: String): Plan {
        if (!info.optBoolean("view_allowed")) throw HubFailure(403, "Modo privado o acceso restringido.")
        val shared = info.optJSONObject("capture")
        val mode = shared?.getString("transport") ?: preferred
        require(mode == DIRECT || mode == HLS)
        val profile = shared?.getString("profile") ?: "1080-60"
        require(profile in setOf("480","720","1080","1080-60"))
        val audio = if (mode == HLS && shared != null) shared.getString("audio") else "off"
        require(audio in setOf("off","auto","aac","dup"))
        return Plan(mode, profile, audio)
    }

    data class Plan(val mode: String, val profile: String, val audio: String) {
        fun body() = JSONObject().put("audio",audio).put("profile",profile).put("web_confirmed",false)
    }
    data class Packet(val kind: Int, val pts: Long, val bytes: ByteArray) {
        fun size(): Pair<Int, Int> {
            val b = ByteBuffer.wrap(bytes)
            val w = b.int
            val h = b.int
            require(w in 1..4096 && h in 1..4096)
            return w to h
        }
    }

    fun next(input: DataInputStream): Packet {
        val kind = input.readUnsignedByte()
        val timestamp = input.readLong()
        val length = input.readInt()
        if (kind !in 1..9 || length !in 0..MAX_PACKET || (kind == 7 && length != 8) ||
            (kind == 8 && length != 0) || (kind in 1..3 && length == 0))
            throw IOException("Paquete de vídeo incorrecto.")
        return Packet(kind,timestamp,ByteArray(length).also { input.readFully(it) })
    }

    // Convert Annex B codec configuration into the two Android AVC CSD buffers.
    fun avcConfig(src: ByteArray): Pair<ByteArray,ByteArray> {
        val starts = mutableListOf<Int>()
        var i=0
        while (i+3 < src.size) {
            if(src[i].toInt()==0 && src[i+1].toInt()==0) {
                val n=when {
                    src[i+2].toInt()==1 -> 3
                    src[i+2].toInt()==0 && src[i+3].toInt()==1 -> 4
                    else -> 0
                }
                if(n>0) {
                    if(i+n<src.size) starts.add(i+n)
                    i+=n
                    continue
                }
            }
            i++
        }
        fun unit(type:Int):ByteArray {
            val index=starts.indexOfFirst { (src[it].toInt() and 31)==type }
            require(index >= 0)
            val from=starts[index]
            var end=starts.getOrNull(index+1)?.minus(1) ?: src.size
            while(end>from && src[end-1].toInt()==0) end--
            return byteArrayOf(0,0,0,1)+src.copyOfRange(from,end)
        }
        return unit(7) to unit(8)
    }
}
