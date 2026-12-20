package io.github.jgcmurcia.shieldhubtv

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.*
import android.view.inputmethod.InputMethodManager
import android.widget.*
import org.json.JSONObject
import java.io.EOFException
import java.security.cert.CertificateException
import java.util.concurrent.Executors
import javax.net.ssl.SSLException

@Suppress("DEPRECATION")
class MainActivity:Activity() {
    private val ui=Handler(Looper.getMainLooper())
    private val apiThread=Executors.newSingleThreadExecutor()
    private val prefs by lazy {getSharedPreferences("hub",MODE_PRIVATE)}
    private val vault by lazy {SessionVault(this)}
    private val lime=Color.rgb(173,242,121)
    private val ink=Color.rgb(12,17,23)
    private val muted=Color.rgb(174,190,199)
    private val white=Color.rgb(242,247,250)
    private val pane=Color.rgb(25,35,45)
    private val full=-1
    private val wrap=-2
    @Volatile private var page=0
    private var busy=false
    private var foreground=false
    @Volatile private var screen=""
    private var hub:Hub?=null
    private var active:Playback?=null
    private var engine=Protocol.DIRECT
    private var controls=false
    private var keyPending=false
    private lateinit var panel:LinearLayout
    private lateinit var message:TextView
    private lateinit var liveInfo:TextView
    private lateinit var modeButton:Button
    private lateinit var watch:Button
    private lateinit var overlay:TextView

    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE,WindowManager.LayoutParams.FLAG_SECURE)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        engine=prefs.getString("mode",Protocol.DIRECT) ?: Protocol.DIRECT
        val saved=prefs.getString("origin",null)
        val der=prefs.getString("certificate",null)
        if(saved==null || der==null) { setup();return }
        try {
            val h=Hub(Protocol.origin(saved),ServerIdentity.decode(der))
            hub=h
            h.token=vault.read(h.scope)
            if(h.token==null) login() else dashboard()
        }catch(e:Exception){ setup("Comprueba otra vez el certificado del servidor.") }
    }
    override fun onStart(){
        super.onStart()
        foreground=true
        ui.removeCallbacks(refresh)
        if(screen=="dashboard") ui.post(refresh)
    }
    override fun onStop(){
        foreground=false
        ui.removeCallbacks(refresh)
        if(screen=="video") dashboard()
        super.onStop()
    }
    override fun onDestroy(){
        page++
        active?.stop()
        ui.removeCallbacksAndMessages(null)
        apiThread.shutdown()
        super.onDestroy()
    }
    override fun onWindowFocusChanged(hasFocus:Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if(hasFocus) window.decorView.systemUiVisibility=View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_FULLSCREEN
    }

    private fun dp(n:Int)=(n*resources.displayMetrics.density+0.5f).toInt()
    private fun bg(color:Int,r:Int=12,line:Int=0)=GradientDrawable().apply {
        setColor(color);cornerRadius=dp(r).toFloat()
        if(line!=0) setStroke(dp(2),line)
    }
    private fun label(value:String,size:Int,color:Int=white,bold:Boolean=false)=TextView(this).apply {
        text=value;textSize=size.toFloat();setTextColor(color)
        if(bold) typeface=Typeface.create("sans-serif-medium",Typeface.NORMAL)
        includeFontPadding=false
    }
    private fun LinearLayout.put(v:View,top:Int=0,height:Int=wrap,width:Int=full){
        addView(v,LinearLayout.LayoutParams(width,if(height>0)dp(height) else height).apply {topMargin=dp(top)})
    }
    private fun button(title:String,primary:Boolean=false,onTap:()->Unit):Button {
        val focus=intArrayOf(android.R.attr.state_focused)
        val pressed=intArrayOf(android.R.attr.state_pressed)
        val rest=intArrayOf()
        val b=Button(this).apply {
            isAllCaps=false;text=title;textSize=16f
            isFocusable=true;isFocusableInTouchMode=true
            typeface=Typeface.create("sans-serif-medium",Typeface.NORMAL)
            setPadding(dp(13),0,dp(13),0)
            background=StateListDrawable().apply {
                addState(pressed,bg(Color.WHITE,10))
                addState(focus,bg(lime,10,Color.WHITE))
                addState(rest,bg(if(primary)Color.rgb(43,75,60) else Color.rgb(38,51,63),10))
            }
            setTextColor(ColorStateList(arrayOf(focus,pressed,rest),intArrayOf(ink,ink,if(primary)lime else white)))
            setOnClickListener { if(!busy) onTap() }
        }
        panel.put(b,10,46)
        return b
    }
    private fun entry(title:String,hintValue:String,kind:Int,initial:String=""):EditText {
        panel.put(label(title,13,muted,true),10)
        val field=EditText(this).apply {
            inputType=kind;setSingleLine(true);setText(initial)
            hint=hintValue;setHintTextColor(Color.rgb(136,153,167));textSize=16f;setTextColor(white)
            setPadding(dp(12),0,dp(12),0);isSaveEnabled=false
            background=StateListDrawable().apply {
                addState(intArrayOf(android.R.attr.state_focused),bg(ink,9,lime))
                addState(intArrayOf(),bg(ink,9))
            }
        }
        panel.put(field,5,43)
        return field
    }
    private fun page(name:String,title:String,description:String) {
        page++
        screen=name
        busy=false;controls=false;keyPending=false
        ui.removeCallbacks(refresh)
        active?.stop();active=null
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
            .hideSoftInputFromWindow(window.decorView.windowToken,0)
        if(name=="video") return
        val content=LinearLayout(this).apply {
            orientation=LinearLayout.HORIZONTAL;gravity=Gravity.CENTER_VERTICAL
            setPadding(dp(48),dp(26),dp(48),dp(26))
            background=GradientDrawable(GradientDrawable.Orientation.TL_BR,
                intArrayOf(Color.rgb(19,39,42),ink,Color.rgb(14,22,32)))
        }
        val brand=LinearLayout(this).apply {orientation=LinearLayout.VERTICAL;gravity=Gravity.CENTER_VERTICAL}
        val row=LinearLayout(this).apply {gravity=Gravity.CENTER_VERTICAL}
        row.addView(ImageView(this).apply {setImageResource(io.github.jgcmurcia.shieldhubtv.R.drawable.icon)},dp(46),dp(46))
        row.addView(label("  Shield Hub",23,white,true))
        row.addView(label("  TV",20,lime,true))
        brand.put(row)
        brand.put(label(title,32,white,true),30)
        brand.put(label(description,16,muted).apply {setLineSpacing(dp(2).toFloat(),1.1f)},14)
        brand.put(label("ANDROID TV     /     0.1.0",11,lime,true).apply {letterSpacing=0.11f},32)
        content.addView(brand,LinearLayout.LayoutParams(0,full,0.44f).apply {rightMargin=dp(30)})
        val scroller=ScrollView(this).apply {isFillViewport=true;isFocusable=false;isVerticalScrollBarEnabled=false}
        panel=LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL;gravity=Gravity.CENTER_VERTICAL
            setPadding(dp(25),dp(18),dp(25),dp(18));background=bg(pane,20)
        }
        scroller.addView(panel,full,wrap)
        content.addView(scroller,LinearLayout.LayoutParams(0,full,0.56f))
        setContentView(content)
        message=label("",14,Color.rgb(255,199,136))
    }
    private fun footer(initial:String="") {panel.put(message,10);message.text=initial}
    private fun describe(e:Exception):String=when(e){
        is HubFailure -> e.message ?: "Sesión interrumpida."
        is SSLException, is CertificateException -> "El certificado o la dirección no coinciden. Verifica el servidor antes de volver a enlazar."
        is EOFException -> "La sesión ha terminado. Pulsa Ver en directo para volver a entrar."
        is java.net.UnknownHostException -> "No se encuentra el servidor. Comprueba su nombre."
        is java.net.SocketTimeoutException -> "El servidor ha tardado demasiado en responder."
        is java.net.ConnectException -> "No hay conexión. Comprueba la red, la dirección y el puerto."
        is android.media.MediaCodec.CodecException -> "No se pudo decodificar el vídeo. Prueba HLS."
        else -> "No se ha podido completar la conexión. Comprueba Shield Hub o prueba otro motor."
    }
    private fun problem(e:Exception) {
        if(e is HubFailure && e.status==401){
            hub?.token=null;vault.clear();login(describe(e))
        }else if(screen=="video") dashboard(describe(e))
        else message.text=describe(e)
    }
    private fun <T> task(progress:String, action:()->T, done:(T)->Unit) {
        if(busy) return
        val id=page
        busy=true
        message.text=progress
        apiThread.execute {
            try {
                val result=action()
                ui.post {
                    if(id==page && !isDestroyed){
                        busy=false;message.text=""
                        try{done(result)}catch(e:Exception){problem(e)}
                    }
                }
            }catch(e:Exception){
                ui.post { if(id==page && !isDestroyed){busy=false;problem(e)} }
            }
        }
    }

    private fun setup(note:String="") {
        page("setup","Conecta tu\ntelevisión","Introduce la dirección de Shield Hub que usas en el navegador. La Xiaomi se conectará al servidor de tu red.")
        panel.put(label("Tu servidor",23,white,true))
        val addr=entry("Dirección de Shield Hub","IP o nombre del servidor",InputType.TYPE_CLASS_TEXT or
            InputType.TYPE_TEXT_VARIATION_URI,prefs.getString("origin","") ?: "")
        panel.put(label("Para una IP sin puerto se usará HTTPS en el puerto 8097.",14,muted),10)
        button("Comprobar conexión",true) {
            val url=runCatching {Protocol.origin(addr.text.toString())}.getOrNull()
            if(url==null) message.text="Introduce una dirección HTTPS sin rutas ni credenciales."
            else task("Leyendo el certificado…",{ServerIdentity.probe(url)}) { cert ->
                page("confirm","Verifica el\nservidor","Compara esta huella SHA-256 con la del certificado del servidor antes de iniciar sesión.")
                panel.put(label(url.toString().removeSuffix("/"),17,white,true))
                panel.put(label("HUELLA DEL CERTIFICADO",12,muted,true),14)
                val digest=ServerIdentity.fingerprint(cert).split(":").chunked(8).joinToString("\n"){it.joinToString(":")}
                panel.put(label(digest,15,lime).apply {typeface=Typeface.MONOSPACE;setLineSpacing(dp(5).toFloat(),1f)},12)
                panel.put(label("Si no coincide, vuelve atrás. No introduzcas tu contraseña.",14,muted),12)
                button("La huella coincide",true){
                    task("Verificando…",{ Hub(url,cert) }) { h ->
                        vault.clear()
                        prefs.edit().putString("origin",h.origin).putString("certificate",ServerIdentity.encode(cert)).apply()
                        hub=h; login()
                    }
                }
                button("Volver atrás"){setup()}.requestFocus()
                footer()
            }
        }
        footer(note)
        addr.requestFocus()
    }

    private fun forget(){
        hub?.token=null
        hub=null;vault.clear();prefs.edit().clear().apply()
        engine=Protocol.DIRECT
        setup()
    }
    private fun login(note:String="") {
        val h=hub ?: return setup()
        page("login","Inicia sesión","Usa una cuenta de Shield Hub. Para ver sin controlar la Shield, elige una cuenta de invitado.")
        panel.put(label(h.origin,15,lime,true))
        val user=entry("Usuario","Nombre de la cuenta",InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,prefs.getString("name","") ?: "")
        val password=entry("Contraseña","Contraseña de Shield Hub",InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        val code=entry("Doble factor · opcional","Código si está activado",InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        val submit=button("Entrar",true) {
            val name=user.text.toString().trim()
            if(name.isEmpty() || password.text.isEmpty()){message.text="Introduce el usuario y la contraseña.";return@button}
            val data=JSONObject().put("name",name).put("password",password.text.toString())
            if(code.text.isNotBlank()) data.put("code",code.text.toString().trim())
            task("Iniciando sesión…",{
                h.api("/api/login",data)
                vault.save(h.scope,checkNotNull(h.token))
            }) { saved ->
                password.text.clear();code.text.clear()
                prefs.edit().putString("name",name).apply()
                dashboard(if(saved) "" else "Esta sesión solo se mantendrá mientras la app esté abierta.")
            }
        }
        val change=button("Cambiar servidor"){forget()}
        // Keep D-pad order deterministic, even when the keyboard resizes the panel.
        val fields=listOf(user,password,code,submit,change)
        val ids=listOf(R.id.username,R.id.password,R.id.otp,R.id.submit,R.id.change_server)
        fields.forEachIndexed { index, field ->
            field.id=ids[index]
            if(index>0) field.nextFocusUpId=ids[index-1]
            if(index<ids.lastIndex) {
                field.nextFocusDownId=ids[index+1]
                field.nextFocusForwardId=ids[index+1]
            }
        }
        footer(note)
        if(user.text.isEmpty()) user.requestFocus() else password.requestFocus()
    }

    private fun modeText()="Motor preferido    ·    "+if(engine==Protocol.DIRECT) "Directo" else "HLS"
    private fun dashboard(note:String="") {
        val h=hub ?: return setup()
        page("dashboard","Tu Shield\nen directo","Comparte la imagen del salón. Al iniciar una captura desde esta tele, el sonido se queda en la Shield.")
        panel.put(label(prefs.getString("name","Mi cuenta") ?: "Mi cuenta",23,white,true))
        panel.put(label(h.origin,14,muted),6)
        liveInfo=label("Consultando la Shield…",15,lime,true)
        panel.put(liveInfo,18)
        watch=button("Ver en directo",true){showVideo(h)}
        watch.id=R.id.watch
        modeButton=button(modeText()){
            engine=if(engine==Protocol.DIRECT) Protocol.HLS else Protocol.DIRECT
            prefs.edit().putString("mode",engine).apply()
            modeButton.text=modeText()
        }
        panel.put(label("Si ya hay espectadores, usarás su motor y calidad. Atrás cierra solo tu reproducción.",14,muted),12)
        button("Cerrar sesión"){
            // Forget the credential here even if the LAN is down.
            val old=h.token
            h.token=null
            vault.clear()
            apiThread.execute {
                runCatching {Hub(h.base,h.certificate).apply {token=old}.api("/api/logout")}
            }
            login()
        }
        footer(note)
        watch.requestFocus()
        watch.post { if(screen=="dashboard" && currentFocus==null) watch.requestFocus() }
        if(foreground) ui.post(refresh)
    }
    private var polling=false
    private val refresh=object:Runnable {
        override fun run() {
            if(!foreground || (screen!="dashboard" && screen!="video")) return
            ui.postDelayed(this,8000)
            if(polling) return
            val h=hub ?: return
            val id=page
            polling=true
            apiThread.execute {
                val result=runCatching {h.api("/api/presence");h.me()}
                ui.post {
                    polling=false
                    if(page!=id || !foreground || isDestroyed) return@post
                    val failure=result.exceptionOrNull()
                    if(failure!=null) {
                        controls=false
                        if(failure is HubFailure && failure.status==401) problem(failure)
                        else if(screen=="dashboard") liveInfo.text="Sin conexión · pulsa Ver en directo para reintentar"
                        return@post
                    }
                    val state=result.getOrThrow()
                    controls=state.optJSONObject("controls")?.optBoolean("control")==true
                    val allowed=state.optBoolean("view_allowed")
                    if(screen=="video") {
                        if(!allowed) dashboard("Visualización bloqueada por el servidor.")
                        return@post
                    }
                    val capture=state.optJSONObject("capture")
                    val n=capture?.optInt("viewers") ?: 0
                    val transport=if(capture?.optString("transport")=="hls") "HLS" else "Directo"
                    watch.isEnabled=allowed
                    watch.alpha=if(allowed) 1f else .45f
                    watch.text=if(capture==null) "Ver en directo" else "Unirme al directo"
                    liveInfo.text=when{
                        !allowed -> "Modo privado o acceso restringido"
                        n>0 -> "$transport  ·  $n "+(if(n==1)"espectador" else "espectadores")
                        else -> "Conectado  ·  Listo para ver"
                    }
                }
            }
        }
    }

    private fun showVideo(h:Hub) {
        if(!foreground) return
        val canControl=controls
        page("video","","")
        // The dashboard will be rebuilt when this receiver leaves.
        controls=canControl
        val id=page
        val root=FrameLayout(this).apply {setBackgroundColor(Color.BLACK)}
        val surface=SurfaceView(this).apply {setSecure(true)}
        root.addView(surface,FrameLayout.LayoutParams(full,full,Gravity.CENTER))
        overlay=label("Conectando…",16,white,true).apply {
            setPadding(dp(18),dp(12),dp(18),dp(12))
            background=bg(Color.argb(230,19,30,39),12)
        }
        root.addView(overlay,FrameLayout.LayoutParams(wrap,wrap,Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL)
            .apply {bottomMargin=dp(32)})
        surface.holder.addCallback(object:SurfaceHolder.Callback {
            override fun surfaceCreated(holder:SurfaceHolder) {
                if(id!=page || !foreground || active!=null) return
                val stream=Playback(this@MainActivity,surface,h,engine,
                    {text -> if(id==page){overlay.text=text;overlay.visibility=View.VISIBLE}},
                    { if(id==page){
                        surface.contentDescription="En directo · Atrás para salir"
                        overlay.text=if(controls) "Mando habilitado  ·  Atrás para salir" else "En directo  ·  Atrás para salir"
                        ui.postDelayed({if(id==page) overlay.visibility=View.GONE},2200)
                    } },
                    { error -> if(id==page) problem(error) })
                active=stream
                stream.start()
            }
            override fun surfaceChanged(holder:SurfaceHolder,format:Int,width:Int,height:Int){}
            override fun surfaceDestroyed(holder:SurfaceHolder){
                if(id==page){
                    active?.stop();active=null
                    ui.post { if(id==page && foreground && active==null) dashboard("Reproducción detenida.") }
                }
            }
        })
        setContentView(root)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        ui.post(refresh)
    }
    private fun toast(value:String) {Toast.makeText(this,value,Toast.LENGTH_SHORT).show()}
    override fun onKeyDown(code:Int,event:KeyEvent):Boolean {
        if(screen=="video"){
            val action=when(code){
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> "ok"
                KeyEvent.KEYCODE_DPAD_UP -> "up"
                KeyEvent.KEYCODE_DPAD_DOWN -> "down"
                KeyEvent.KEYCODE_DPAD_LEFT -> "left"
                KeyEvent.KEYCODE_DPAD_RIGHT -> "right"
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> "play"
                KeyEvent.KEYCODE_CHANNEL_UP -> "channelup"
                KeyEvent.KEYCODE_CHANNEL_DOWN -> "channeldown"
                KeyEvent.KEYCODE_MENU -> "back"
                else -> null
            }
            if(action!=null) {
                if(event.repeatCount!=0 || keyPending) return true
                if(!controls) {
                    if(action=="ok") toast("Solo visualización · Atrás para salir")
                    return true
                }
                val id=page
                val h=hub ?: return true
                keyPending=true
                apiThread.execute {
                    val result=runCatching {if(screen=="video" && page==id) h.key(action)}
                    ui.post {
                        if(id==page) {
                            keyPending=false
                            if(result.isFailure) toast("No se pudo enviar la orden.")
                        }
                    }
                }
                return true
            }
        }
        return super.onKeyDown(code,event)
    }
    override fun onBackPressed(){
        when(screen){
            "video" -> dashboard()
            "confirm" -> setup()
            else -> finish()
        }
    }
}
