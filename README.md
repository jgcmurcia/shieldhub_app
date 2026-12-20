# Shield Hub TV

Cliente nativo para Android TV 6.0 o posterior. Se conecta por HTTPS a [Shield Hub 0.4.0](https://github.com/jgcmurcia/shieldhub/releases/tag/v0.4.0) en la red local. Una Shield reproduce el contenido y los televisores comparten su pantalla. Todos ven el mismo canal. El cliente no abre conexiones con el proveedor IPTV ni pide sus credenciales.

## Primera conexión

1. Crea una cuenta independiente de **invitado** por televisor en Shield Hub. Activa los permisos de vídeo y audio para poder entrar también en sesiones HLS con sonido. Si necesitas recibir una cesión de mando, utiliza una cuenta normal con permiso de control.
2. Instala la APK firmada en cada receptor Android TV y abre **Shield Hub TV**. Introduce el mismo origen HTTPS que usa la web, sin rutas. Si solo escribes la IP, se añade el puerto 8097.
3. Verifica los 32 bytes de la huella SHA-256 del certificado de servidor en una fuente de confianza antes de aceptarla. En el servidor con el despliegue oficial puedes obtenerla con el siguiente comando.

```bash
sudo openssl x509 -in /srv/docker/shieldhub-live/tls/server.crt -noout -fingerprint -sha256
```

4. Entra con tu usuario, contraseña y código de doble factor si corresponde. Selecciona **Ver en directo** en la primera Xiaomi y **Unirme al directo** en la otra. Si el primer usuario ya ha iniciado la captura desde la web, la app adopta su motor y su calidad.

## Reproducción y mando

- Directo usa H.264 con MediaCodec. HLS usa Media3 y tiene más retardo. Si un motor falla, detén a todos los espectadores antes de iniciar una nueva captura con el otro motor.
- Una captura iniciada por una Xiaomi deja el audio en la Shield. El cliente Directo de esta versión recibe solo vídeo. Si ya hay una sesión HLS con audio, puede oírse en la Xiaomi con los permisos adecuados. La app nunca solicita desviar el sonido de la TV ni garantiza duplicación en Android 11.
- Atrás sale del directo local. El volumen pertenece al receptor. Las flechas, OK, reproducción y cambio de canal actúan sobre la Shield solo si el servidor ha concedido el mando. Menú envía Atrás a la Shield. Con una cuenta de invitado se mantiene el modo espectador.
- Se respeta el modo privado. Tras un cierre o una expulsión hay que volver a pulsar Ver en directo. No hay reproducción en segundo plano.

## Privacidad

La sesión se cifra con Android Keystore cuando está disponible. Si no es posible se conserva solo en memoria. Nunca se guarda la contraseña. La app comprueba la huella, la vigencia y el nombre del certificado antes de enviar las credenciales. Para renovar el certificado, cierra sesión y selecciona Cambiar servidor. No abras puertos a Internet.

## Compilación

JDK 17, Android SDK 35, Gradle 8.11.1. Desde la raíz del proyecto ejecuta `gradle :app:testReleaseUnitTest :app:assembleRelease`. Los artefactos de CI son de compilación y no contienen la clave privada. El trabajo de emulador usa una clave efímera. Para actualizar una instalación conserva el mismo identificador, firma con la clave original e incrementa versionCode. No publiques tu almacén de claves ni su contraseña.
