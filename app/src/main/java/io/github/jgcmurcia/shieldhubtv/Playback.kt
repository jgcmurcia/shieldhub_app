package io.github.jgcmurcia.shieldhubtv

import android.annotation.SuppressLint
import android.content.Context
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.SurfaceView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import okhttp3.Call
import org.json.JSONObject
import java.io.*
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

private class AvcDecoder(private val surface:Surface,private val ready:()->Unit) {
    private var codec:MediaCodec?=null
    private var width=1920
    private var height=1080
    private var csd:Pair<ByteArray,ByteArray>?=null
    private var waitForKey=true
    private var first=true
    private val info=MediaCodec.BufferInfo()

    fun close() {
        codec?.let { c -> runCatching { c.stop() };runCatching { c.release() } }
        codec=null
        waitForKey=true
    }
    private fun start():MediaCodec {
        val headers=checkNotNull(csd)
        val f=MediaFormat.createVideoFormat("video/avc",width,height)
        f.setByteBuffer("csd-0",ByteBuffer.wrap(headers.first))
        f.setByteBuffer("csd-1",ByteBuffer.wrap(headers.second))
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE,Protocol.MAX_PACKET)
        val c=MediaCodec.createDecoderByType("video/avc")
        codec=c
        c.configure(f,surface,null,0)
        c.start()
        return c
    }
    private fun drain(timeoutUs:Long=0) {
        val c=codec ?: return
        var timeout=timeoutUs
        while(true){
            val output=c.dequeueOutputBuffer(info,timeout)
            timeout=0
            if (output==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED || output==MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED) continue
            if (output<0) return
            val show=info.size>0
            c.releaseOutputBuffer(output,show)
            if(show && first){first=false;ready()}
        }
    }
    fun accept(p:Protocol.Packet) {
        when(p.kind) {
            7 -> {
                val (w,h)=p.size()
                if(w!=width || h!=height) close()
                width=w; height=h
            }
            1 -> { close();csd=Protocol.avcConfig(p.bytes) }
            2,3 -> {
                if(csd==null || (waitForKey && p.kind!=2)) return
                val c=codec ?: start()
                drain()
                val slot=c.dequeueInputBuffer(30000)
                if(slot<0) {close();return}
                val buf=checkNotNull(c.getInputBuffer(slot))
                buf.clear()
                if(buf.remaining()<p.bytes.size) throw IOException("El decodificador necesita un perfil de menor tamaño.")
                buf.put(p.bytes)
                c.queueInputBuffer(slot,0,p.bytes.size,p.pts,if(p.kind==2) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                waitForKey=false
                drain(if(first) 16000 else 0)
            }
            8 -> drain()
            9 -> throw HubFailure(503,String(p.bytes).take(200))
        }
    }
}

/** One playback instance owns exactly one direct connection OR one HLS lease. */
@SuppressLint("UnsafeOptInUsageError")
class Playback(private val context:Context, private val view:SurfaceView,
               private val hub:Hub, private val preferred:String,
               private val status:(String)->Unit, private val onFrame:()->Unit,
               private val fail:(Exception)->Unit) {
    private val main=Handler(Looper.getMainLooper())
    private val closed=AtomicBoolean(false)
    private val worker=Executors.newSingleThreadExecutor()
    private val leaseId=UUID.randomUUID().toString().replace("-","")
    @Volatile private var call:Call?=null
    private var player:ExoPlayer?=null
    private var stream:String?=null
    private var firstFrame=false

    private fun ui(action:()->Unit) {
        main.post { if(!closed.get()) action() }
    }
    private val startup=Runnable {
        if(!closed.get() && !firstFrame) fail(IOException("Sin imagen. Comprueba la Shield o prueba el otro motor."))
    }
    private fun ready() {
        if(!firstFrame){firstFrame=true;main.removeCallbacks(startup);onFrame()}
    }
    fun start() {
        val surface=view.holder.surface
        main.postDelayed(startup,45000)
        worker.execute {
            try {
                val plan=Protocol.start(hub.me(),preferred)
                if(!closed.get()){
                    if(plan.mode==Protocol.DIRECT) direct(surface,plan) else hls(plan)
                }
            } catch(e:Exception) {
                ui {fail(e)}
            }
        }
        worker.shutdown()
    }
    private fun direct(surface:Surface,plan:Protocol.Plan) {
        ui {status("Directo  ·  Esperando imagen de la Shield…")}
        val decoder=AvcDecoder(surface) {ui {ready()}}
        val connection=hub.direct(plan)
        call=connection
        if(closed.get()) {connection.cancel();return}
        try {
            connection.execute().use { r ->
                hub.check(r)
                val input=DataInputStream(BufferedInputStream(checkNotNull(r.body).byteStream(),65536))
                while(!closed.get()) decoder.accept(Protocol.next(input))
            }
        }finally{decoder.close();call=null}
    }
    private fun lease()=JSONObject().put("client",leaseId)
    private fun hls(plan:Protocol.Plan) {
        ui {status("HLS  ·  Preparando el directo…")}
        var initial=true
        try {
            while(!closed.get()){
                val body=if(initial) plan.body().put("client",leaseId).put("start",true) else lease()
                val result=hub.api("/api/lease",body)
                initial=false
                val path=if(result.isNull("stream")) null else result.optString("stream")
                if(path!=null){
                    if(!Protocol.playlist.matches(path)) throw IOException("Lista HLS incorrecta.")
                    ui { if(path!=stream) playHls(path) }
                } else {
                    ui {
                        if(stream!=null) {
                            player?.stop()
                            stream=null
                            firstFrame=false
                            main.removeCallbacks(startup)
                            main.postDelayed(startup,45000)
                        }
                        status("HLS  ·  Esperando segmentos…")
                    }
                }
                repeat(30){if(closed.get()) return; Thread.sleep(100)}
            }
        } finally {
            // Even when the original response is lost, end only this TV's lease.
            runCatching {hub.api("/api/stop",lease())}
        }
    }
    private fun playHls(path:String) {
        try {
            stream=path
            val exo=player ?: ExoPlayer.Builder(context).build().also { p ->
                player=p
                p.setVideoSurfaceView(view)
                p.addListener(object:Player.Listener {
                    override fun onRenderedFirstFrame(){if(!closed.get()) ready()}
                    override fun onPlayerError(error:PlaybackException){
                        if(!closed.get()) fail(IOException("HLS interrumpido. Comprueba la conexión o el permiso de reproducción."))
                    }
                })
            }
            val factory=OkHttpDataSource.Factory(hub.client)
            val item=MediaItem.fromUri(hub.origin+path)
            exo.setMediaSource(HlsMediaSource.Factory(factory).createMediaSource(item))
            exo.prepare()
            exo.play()
        }catch(e:Exception){fail(e)}
    }
    fun stop(){
        if(!closed.compareAndSet(false,true)) return
        main.removeCallbacks(startup)
        call?.cancel()
        player?.release()
        player=null
    }
}
