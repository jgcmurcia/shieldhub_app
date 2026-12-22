# Shield Hub para iPhone

Cliente nativo SwiftUI para iOS 17.4 o posterior, en pruebas. La Shield sigue reproduciendo el contenido. El iPhone se conecta a [Shield Hub 0.4.0](https://github.com/jgcmurcia/shieldhub/releases/tag/v0.4.0) a través de HTTPS y comparte la captura con la web y Android TV.

## Ejecutar en un iPhone

1. En un Mac, abre `ios/ShieldHub.xcodeproj` en Xcode y selecciona el esquema **ShieldHub**.
2. En **Signing & Capabilities** selecciona tu equipo de Apple y cambia el identificador de la app por uno único que administres. Mantén activada la firma automática.
3. Conecta el iPhone, selecciona el dispositivo y ejecuta el proyecto. Si iOS lo solicita, habilita el modo de desarrollador para tu dispositivo de prueba.
4. Abre primero la dirección de Shield Hub en Safari y comprueba que la conexión es válida. Al usar la CA privada de la instalación oficial, verifica su huella en el servidor antes de instalar únicamente el certificado público de esa CA en tu iPhone. Sigue la [guía del servidor](https://github.com/jgcmurcia/shieldhub/blob/main/deploy/INSTALL.md). Nunca exportes claves privadas.
5. Concede acceso a la red local. Escribe el origen HTTPS sin rutas, igual que en PUBLIC_ORIGIN. Para una IP sin protocolo ni puerto, la app añade HTTPS y 8097. Usa tu cuenta de Shield Hub. Puedes introducir un segundo factor y guardar la sesión en el llavero con Face ID o Touch ID. La app no guarda tu contraseña.

El archivo de dispositivo generado por Actions está **sin firmar**. Requiere firma y aprovisionamiento de Apple antes de instalarse. Nunca uses el almacén de Android para firmar una app de iOS.

## Ver y controlar

| Función | Comportamiento |
|---|---|
| HLS | AVPlayer con controles de pantalla completa y opción de imagen dentro de imagen cuando el sistema lo permite. |
| Directo | Vídeo H.264 de baja latencia. Gira el iPhone para verlo en horizontal. Esta versión recibe solo imagen en Directo. |
| Audio | Por defecto queda en la tele. En HLS, desviar el audio al iPhone pide confirmación. La opción de duplicar solo se muestra si el servidor detecta Android 13 o posterior compatible. |
| Varias pantallas | Si ya hay espectadores, la app usa la captura activa. Para cambiar el motor hay que salir en todas las pantallas. |
| Mando | Los permisos y la prioridad los determina el servidor. El volumen del mando actúa sobre la Shield. |
| Cuenta | Muestra las reproducciones que puedes administrar, permite ceder o recuperar el mando y cambiar el modo privado si tienes permiso. |

Cerrar un directo local deja a los demás espectadores conectados. El cambio de modo privado del propietario interrumpe todas las capturas remotas. Mantén tus aplicaciones IPTV cerradas en los receptores. Algunas aplicaciones bloquean la captura.

## Verificación

El [flujo de GitHub Actions](https://github.com/jgcmurcia/shieldhub_app/actions/workflows/ios.yml) usa un simulador de iPhone, una CA desechable y el servidor de pruebas local con la revisión de Shield Hub 0.4.0 fijada. Sustituye la captura física por vídeo sintético. Se comprueban HTTPS, el rechazo de órdenes de invitado, el primer fotograma de Directo, el avance de HLS, la expulsión y el cierre de sesión. El código de prueba solo se incluye en compilaciones Debug del simulador.

En el dispositivo físico hay que comprobar por separado la biometría, el acceso a la LAN, PiP, la sincronización del sonido y la convivencia con otros receptores. El certificado del servidor debe ser de confianza para iOS. No hay excepciones de TLS ni claves de firma en el proyecto.
