package io.github.jgcmurcia.shieldhubtv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.security.KeyStore
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.net.ssl.*

/** A credential-free, deliberately aborted handshake to display the leaf certificate.
 * The application client is constructed separately, after the user checks the digest.
 */
object ServerIdentity {
    fun fingerprint(c:X509Certificate):String =
        MessageDigest.getInstance("SHA-256").digest(c.encoded)
            .joinToString(":") { "%02X".format(it.toInt() and 255) }

    fun probe(url:HttpUrl):X509Certificate {
        var offered:X509Certificate? = null
        val inspect=object:X509TrustManager {
            override fun getAcceptedIssuers()=emptyArray<X509Certificate>()
            override fun checkClientTrusted(chain:Array<X509Certificate>,authType:String) {
                throw CertificateException("Cliente no admitido")
            }
            override fun checkServerTrusted(chain:Array<X509Certificate>,authType:String) {
                offered=chain.firstOrNull()
                throw CertificateException("Solo identificación, sin sesión")
            }
        }
        val ctx=SSLContext.getInstance("TLS")
        ctx.init(null,arrayOf<TrustManager>(inspect),null)
        Socket().use { socket ->
            socket.connect(InetSocketAddress(url.host,url.port),6500)
            (ctx.socketFactory.createSocket(socket,url.host,url.port,true) as SSLSocket).use {
                it.soTimeout=6500
                try { it.startHandshake() } catch (e:IOException) { if(offered==null) throw e }
            }
        }
        val cert=offered ?: throw IOException("El servidor no ha presentado su certificado.")
        cert.checkValidity()
        return cert
    }

    fun decode(encoded:String):X509Certificate =
        CertificateFactory.getInstance("X.509").generateCertificate(
            ByteArrayInputStream(Base64.decode(encoded,Base64.NO_WRAP))) as X509Certificate
    fun encode(cert:X509Certificate):String=Base64.encodeToString(cert.encoded,Base64.NO_WRAP)
}

class SessionVault(context:Context) {
    private val preferences=context.getSharedPreferences("private",Context.MODE_PRIVATE)
    private val alias="shieldhub.tv.session.1"
    private fun key():SecretKey {
        val store=KeyStore.getInstance("AndroidKeyStore").apply {load(null)}
        val existing=store.getKey(alias,null) as? SecretKey
        if(existing!=null) return existing
        val spec=KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore")
            .apply {init(spec)}.generateKey()
    }
    fun clear() {preferences.edit().clear().apply()}
    fun save(scope:String, token:String):Boolean {
        clear()
        return runCatching {
            val cipher=Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE,key())
            cipher.updateAAD(scope.toByteArray())
            val data=cipher.iv+cipher.doFinal(token.toByteArray())
            preferences.edit().putString("session",Base64.encodeToString(data,Base64.NO_WRAP)).apply()
        }.isSuccess
    }
    fun read(scope:String):String? {
        val blob=preferences.getString("session",null) ?: return null
        return runCatching {
            val data=Base64.decode(blob,Base64.NO_WRAP)
            val cipher=Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,data,0,12))
            cipher.updateAAD(scope.toByteArray())
            String(cipher.doFinal(data,12,data.size-12)).also {require(Protocol.tokenPattern.matches(it))}
        }.onFailure {clear()}.getOrNull()
    }
}

class Hub(val base:HttpUrl, val certificate:X509Certificate) {
    val origin=base.toString().removeSuffix("/")
    val scope=origin+"#"+ServerIdentity.fingerprint(certificate)
    @Volatile var token:String?=null
    private val json="application/json; charset=utf-8".toMediaType()
    val client: OkHttpClient
    init {
        certificate.checkValidity()
        val trust=KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null,null)
            setCertificateEntry("hub",certificate)
        }
        val factory=TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        factory.init(trust)
        val tm=factory.trustManagers.filterIsInstance<X509TrustManager>().single()
        val ctx=SSLContext.getInstance("TLS")
        ctx.init(null,arrayOf<TrustManager>(tm),null)
        client=OkHttpClient.Builder()
            .sslSocketFactory(ctx.socketFactory,tm)
            .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false)
            .connectTimeout(7,TimeUnit.SECONDS).readTimeout(20,TimeUnit.SECONDS)
            .writeTimeout(8,TimeUnit.SECONDS)
            .addInterceptor { chain ->
                val r=chain.request()
                Protocol.checkPath(base,r.url)
                // Shield Hub 0.4 uses HTTP/1.0 and closes each response. Never
                // reuse that socket for a subsequent POST or replay controls.
                val req=r.newBuilder().removeHeader("Cookie").header("Connection","close")
                if(r.url.encodedPath!="/api/login") {
                    val session=token ?: throw HubFailure(401,"Inicia sesión.")
                    req.header("Cookie",Protocol.COOKIE+"="+session)
                }
                if(r.method=="POST") req.header("Origin",origin).header("X-Shield-Control","1")
                chain.proceed(req.build())
            }
            .addNetworkInterceptor { chain ->
                val leaf=chain.connection()?.handshake()?.peerCertificates?.firstOrNull()
                if (leaf!=certificate) throw SSLPeerUnverifiedException("Certificado distinto.")
                try { certificate.checkValidity() }
                catch(e:CertificateException){throw SSLPeerUnverifiedException("Certificado caducado.")}
                chain.proceed(chain.request())
            }.build()
    }

    private fun request(path:String,body:JSONObject?):Call {
        val r=Request.Builder().url(base.newBuilder().encodedPath(path).build())
        if(body!=null) r.post(body.toString().toRequestBody(json))
        return client.newCall(r.build())
    }
    fun direct(plan:Protocol.Plan)=request("/api/direct",plan.body())
    fun check(r:Response) {
        if(r.isSuccessful) return
        val detail=runCatching { JSONObject(r.peekBody(4096).string()).optString("error") }.getOrNull()
        throw HubFailure(r.code, detail?.takeIf{it.isNotBlank()}?.take(220) ?: when(r.code){
            401 -> "Vuelve a iniciar sesión."
            403 -> "Sin acceso. Comprueba los permisos y el modo privado."
            409 -> "La captura ha cambiado. Vuelve a entrar."
            428 -> "Introduce el código de doble factor."
            429 -> "Demasiados intentos. Espera antes de repetir."
            else -> "Shield Hub ha respondido con el código "+r.code
        })
    }
    fun api(path:String,body:JSONObject?=JSONObject()):JSONObject {
        request(path,body).execute().use { r ->
            check(r)
            val bytes=r.peekBody(131073).bytes()
            if(bytes.size>131072) throw IOException("Respuesta demasiado larga.")
            val value=JSONObject(String(bytes))
            if(path=="/api/login"){
                val cookie=Cookie.parseAll(base,r.headers).firstOrNull { it.name==Protocol.COOKIE && it.secure &&
                    it.httpOnly && it.hostOnly && it.path=="/" && Protocol.tokenPattern.matches(it.value) }
                token=cookie?.value ?: throw IOException("El servidor no ha iniciado una sesión válida.")
            }
            return value
        }
    }
    fun me()=api("/api/me",null)
    fun key(name:String) {
        require(name in Protocol.keys)
        api("/api/key",JSONObject().put("key",name))
    }
}
