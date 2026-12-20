<p align="center">
  <picture>
    <img src="docs/shield-hub-tv.png" width="100%" alt="Shield Hub TV · La misma pantalla en el salón y en dos habitaciones">
  </picture>
</p>

<h1 align="center">Shield Hub TV</h1>
<p align="center"><b>Lo que ves en el salón, también en las demás televisiones.</b></p>
<p align="center">Cliente nativo de Android TV para <a href="https://github.com/jgcmurcia/shieldhub">Shield Hub</a>. Una captura compartida por tu red local y un mando por habitación.</p>

<p align="center">
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><img src="docs/boton-apk.svg" alt="Descargar la última APK firmada" width="315"></a>
</p>
<p align="center">
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><b>ShieldHub-TV.apk</b></a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest">Notas de versión</a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/SHA256SUMS">SHA-256</a> ·
  <a href="https://github.com/jgcmurcia/shieldhub_app/actions/workflows/tv.yml">Pruebas</a> ·
  <a href="README.en.md">English</a>
</p>

## Instala la app

<a href="https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk"><img align="right" src="docs/descarga.svg" width="180" alt="Código QR de la última APK firmada"></a>

1. Pulsa **Descargar APK** o escanea el QR con el móvil. Ambos descargan la última versión firmada directamente. No necesitas una cuenta de GitHub.
2. Pasa el archivo al receptor Android TV por USB o por tu red local. Abre la APK con el gestor de archivos. Si Android lo pide, permite la instalación desde ese gestor y retira el permiso al terminar.
3. Abre **Shield Hub TV** desde el menú de aplicaciones. Usa la misma APK en cada televisor.

Necesitas un receptor con **Android TV 6.0 o posterior**, una NVIDIA Shield y el [servidor Shield Hub 0.4.0](https://github.com/jgcmurcia/shieldhub/releases/tag/v0.4.0) funcionando en tu red. La APK se conecta a tu servidor. Deja la reproducción del canal en la Shield y cierra las aplicaciones de IPTV en los receptores. Así las Xiaomi no abren más conexiones con el proveedor.

<br clear="right">

<details>
<summary>Descargar desde un ordenador o un servidor con curl</summary>

Ejecuta estos dos comandos en la misma carpeta. El segundo comprueba la integridad del archivo antes de copiarlo a la tele.

```bash
curl -fL --proto '=https' --proto-redir '=https' -o ShieldHub-TV.apk https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk
curl -fsSL --proto '=https' --proto-redir '=https' https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/SHA256SUMS | sha256sum -c -
```

</details>

## Conecta tu primera televisión

**En el servidor**, crea una cuenta de invitado por habitación. Una cuenta de invitado puede ver el directo sin cambiar el canal de la Shield. Usa una cuenta normal con permisos de mando si quieres recibir el control.

**En la Xiaomi**, introduce la dirección de Shield Hub que usas en el navegador. Si solo escribes la IP del servidor, la app usa HTTPS y el puerto 8097. Introduce el origen sin rutas y asegúrate de que coincide con `PUBLIC_ORIGIN`.

**Comprueba el certificado** antes de iniciar sesión. Compara los 32 bytes de la huella SHA-256 con los del certificado del servidor. Si utilizas el despliegue oficial, ejecuta en el servidor lo siguiente.

```bash
sudo openssl x509 -in /srv/docker/shieldhub-live/tls/server.crt -noout -fingerprint -sha256
```

Cuando coincidan, inicia sesión con la cuenta de esa habitación y el segundo factor si está activado. Elige **Ver en directo** en la primera Xiaomi y **Unirme al directo** en la segunda.

## Una Shield, varias pantallas

La Shield ejecuta la aplicación que reproduce el contenido. El servidor comparte una sola captura con hasta ocho espectadores. Todos ven el mismo canal. Las pantallas pueden llevar algo de retardo entre sí.

| | Directo | HLS |
|---|---|---|
| Cuándo elegirlo | Para reducir el retardo | Si falla el decodificador directo |
| Reproductor | H.264 con MediaCodec | Media3 con ExoPlayer |
| Sonido al iniciar desde la APK | En la Shield | En la Shield |
| Al unirse a una captura con audio | Solo vídeo en esta versión | Puede oírse si la cuenta está autorizada |

La primera pantalla elige el motor. La APK pide 1080p a 60 fps cuando abre una captura nueva. El resto adopta la captura activa. Para cambiar el motor, sal del directo en todos los clientes. **La versión 0.1.0 prioriza la imagen y mantiene el sonido en el salón al iniciar una captura.** No activa la duplicación del audio.

## Usa el mando de la tele

| Botón | Función |
|---|---|
| Atrás | Salir del directo solo en esta televisión |
| Volumen | Ajustar el sonido local de la Xiaomi |
| Flechas y OK | Navegar en la Shield cuando tengas el control |
| Reproducción, pausa y canal | Enviar una orden si tu cuenta tiene el mando |
| Menú | Enviar Atrás a la Shield si el mando tiene esa tecla |

El propietario puede activar el modo privado o retirar una sesión desde la web. Una sesión expulsada requiere volver a pulsar **Ver en directo**. Al salir de la app se detiene la reproducción local.

## Si algo falla

<details>
<summary>La aplicación no conecta o ha cambiado el certificado</summary>

Comprueba que el navegador llega a la misma dirección desde la red de la Xiaomi. Verifica el puerto, la hora del receptor y el nombre o la IP del certificado. Si el certificado se ha renovado, cierra sesión, selecciona **Cambiar servidor** y comprueba la nueva huella. No aceptes cambios inesperados.
</details>

<details>
<summary>La segunda televisión no recibe imagen</summary>

Comprueba el permiso de vídeo y el modo privado. Una captura HLS con audio requiere también permiso de audio. Si el modo Directo no funciona en tu dispositivo, sal del directo en todos los clientes y selecciona **HLS** antes de iniciar la primera reproducción. Algunas aplicaciones impiden capturar su contenido.
</details>

<details>
<summary>Cómo actualizar sin perder la instalación</summary>

Usa el mismo botón de descarga para obtener la última APK. Instálala sobre la anterior. Si Android indica una firma incompatible, comprueba el origen del archivo antes de continuar. El certificado de firma de la app es independiente del certificado HTTPS de tu servidor.
</details>

## Privacidad y desarrollo

La contraseña no se guarda. La app protege la sesión con Android Keystore cuando está disponible y, en caso contrario, solo la mantiene en memoria. No hace falta configurar ADB en las Xiaomi ni abrir puertos a Internet.

[Servidor Docker](https://github.com/jgcmurcia/shieldhub) · [Guía de compilación](docs/BUILD.md) · [Informar de un problema](https://github.com/jgcmurcia/shieldhub_app/issues/new?template=reproduccion.md)

Proyecto independiente. La imagen de portada ilustra el uso en varias habitaciones. El contenido real depende de la Shield y de las aplicaciones que permitan compartirlo.
