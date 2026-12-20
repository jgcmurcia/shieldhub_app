# Compilar y verificar Shield Hub TV

[Inicio](../README.md) · [Última APK firmada](https://github.com/jgcmurcia/shieldhub_app/releases/latest/download/ShieldHub-TV.apk)

Para instalar la app desde un televisor usa la APK de Releases. Los artefactos de Actions son para desarrollo y contienen una compilación sin firmar.

## Entorno

Usa JDK 17, Android SDK 35, Build Tools 35.0.0 y Gradle 8.11.1. La versión y el SHA-256 de Gradle están fijados en [tv.yml](../.github/workflows/tv.yml).

```bash
gradle --no-daemon :app:testReleaseUnitTest :app:assembleRelease
```

El archivo de salida es `app/build/outputs/apk/release/app-release-unsigned.apk`. Para pruebas propias, `gradle :app:assembleDebug` genera una variante firmada con la clave de depuración de tu máquina. Esa clave no actualiza la instalación oficial.

## Pruebas

- Los tests JVM comprueban orígenes HTTPS, rutas de sesión, permisos, elección del transporte, límites del paquete y cabeceras AVC.
- El trabajo de emulador instala el mismo contenido con una clave temporal. Usa la revisión fijada de Shield Hub 0.4.0, una cuenta de prueba, un certificado local y vídeo generado por FFmpeg. Comprueba el acceso, la reproducción directa, la salida con Atrás y la recuperación de sesión.
- Para probar hardware, inicia una captura con una cuenta de invitado en el primer receptor. Entra con una segunda cuenta en el otro receptor. Confirma que el servidor muestra dos espectadores en la misma captura. Cierra uno y verifica que el otro continúa. Repite con HLS y prueba el modo privado.

## Verificar la descarga

Descarga la APK y el archivo `SHA256SUMS` de la misma versión. En la carpeta de descarga ejecuta lo siguiente con las herramientas del SDK.

```bash
sha256sum -c SHA256SUMS
apksigner verify --verbose --print-certs ShieldHub-TV.apk
```

Comprueba que el certificado de firma de la aplicación tiene esta huella SHA-256.

```text
98:0E:A1:B7:F2:6A:D3:AF:69:1B:4D:7B:29:B3:82:72:2B:76:D8:52:B7:48:2C:19:AC:24:C1:C6:DA:FF:36:05
```

El certificado de tu conexión HTTPS será distinto. Para las actualizaciones conserva el identificador de paquete, incrementa `versionCode` y usa la clave de firma original. La clave y las credenciales se mantienen fuera del repositorio y de los trabajos públicos.
