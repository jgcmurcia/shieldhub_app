# Shield Hub para iPhone

Cliente nativo SwiftUI para iOS 17.4 o posterior, en pruebas. La Shield sigue reproduciendo el contenido. El iPhone se conecta a [Shield Hub 0.4.0](https://github.com/jgcmurcia/shieldhub/releases/tag/v0.4.0) a través de HTTPS y comparte la captura con la web y Android TV.

<p align="center">
  <img src="screenshots/login.png" width="29%" alt="Acceso al servidor de Shield Hub">
  <img src="screenshots/remote.png" width="29%" alt="Emisión en directo y mando del iPhone">
  <img src="screenshots/viewer.png" width="29%" alt="Usuario invitado sin control del mando">
</p>

Las capturas son del simulador de iPhone. Las barras de color corresponden al vídeo de prueba.

## Probarlo en tu iPhone

1. [Descarga la rama de iOS](https://github.com/jgcmurcia/shieldhub_app/archive/refs/heads/feature/ios-client.zip) y descomprime el ZIP en un Mac. Abre `ios/ShieldHub.xcodeproj` con Xcode y selecciona el esquema **ShieldHub**.
2. Inicia sesión con tu cuenta de Apple en Xcode. En el destino **ShieldHub**, abre **Signing & Capabilities**. Selecciona tu equipo y cambia el identificador de la app por uno único que administres. Mantén activada la firma automática.
3. Conecta el iPhone, selecciónalo como dispositivo de destino y pulsa **Run**. Si iOS lo solicita, habilita el [modo de desarrollador](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
4. Comprueba en Safari que puedes abrir la dirección de Shield Hub mediante HTTPS sin avisos. Si usas la CA privada del servidor, verifica su huella antes de instalar únicamente el certificado público de esa CA en tu iPhone. Sigue la [guía del servidor](https://github.com/jgcmurcia/shieldhub/blob/main/deploy/INSTALL.md). Nunca exportes claves privadas.
5. Concede acceso a la red local al abrir la app. Introduce el origen HTTPS sin rutas, igual que en `PUBLIC_ORIGIN`. Para una IP sin protocolo ni puerto, la app añade HTTPS y el puerto 8097. Usa tu cuenta de Shield Hub. Puedes introducir un segundo factor y guardar la sesión en el llavero con Face ID o Touch ID. La app no guarda tu contraseña.

El archivo de dispositivo generado por Actions está **sin firmar**. Para probarlo con una cuenta gratuita, sigue los pasos de Xcode con tu [equipo personal de Apple](https://developer.apple.com/help/account/basics/about-your-developer-account). El perfil caduca a los siete días y tendrás que volver a instalar la app desde Xcode. La firma de Android es independiente.

## Ver y controlar

| Función | Comportamiento |
|---|---|
| HLS | AVPlayer con controles de pantalla completa y opción de imagen dentro de imagen cuando el sistema lo permite. |
| Directo | Vídeo H.264 de baja latencia. Gira el iPhone para verlo en horizontal. Esta versión recibe solo imagen en Directo. |
| Audio | Por defecto queda en la tele. En HLS, desviar el audio al iPhone pide confirmación. La opción de duplicar solo se muestra si el servidor detecta Android 13 o posterior compatible. |
| Varias pantallas | Si ya hay espectadores, la app usa la captura activa. Para cambiar el motor hay que salir en todas las pantallas. |
| Mando | Los permisos y la prioridad los determina el servidor. El volumen del mando actúa sobre la Shield. |
| Cuenta | Muestra las reproducciones que puedes administrar, permite ceder o recuperar el mando y cambiar el modo privado si tienes permiso. |

Cerrar un directo local deja a los demás espectadores conectados. El cambio de modo privado del propietario interrumpe todas las capturas remotas. Para evitar abrir otra sesión de IPTV, deja la reproducción en la Shield y usa el botón **Unirme al directo** en los demás receptores. Algunas aplicaciones bloquean la captura.

## Verificación

El [ensayo de integración en GitHub Actions](https://github.com/jgcmurcia/shieldhub_app/actions/runs/51171955880) usa un simulador de iPhone, una CA desechable y el servidor de pruebas local con la revisión de Shield Hub 0.4.0 fijada. Sustituye la captura física por vídeo sintético. Se comprueban HTTPS, el rechazo de órdenes de invitado, el primer fotograma de Directo, el avance de HLS, la expulsión y el cierre de sesión. También se comprueba que la Shield simulada reciba la orden OK, que una segunda cuenta pueda tomar el mando y que la primera lo recupere. El código de prueba solo se incluye en compilaciones Debug del simulador.

En el dispositivo físico hay que comprobar por separado la biometría, el acceso a la LAN, PiP, la sincronización del sonido y la convivencia con otros receptores. El certificado del servidor debe ser de confianza para iOS. No hay excepciones de TLS ni claves de firma en el proyecto.
