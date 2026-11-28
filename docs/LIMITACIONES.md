# Errores conocidos y limitaciones

## Estado general

- **El código no se ha compilado todavía.** Se escribió en un entorno sin Swift ni macOS. La primera compilación ocurrirá en GitHub Actions. Es probable que aparezcan algunos errores de compilación menores (tipos, concurrencia de Swift) que habrá que corregir; el informe del CI indicará el archivo y la línea.
- **Nada se ha probado en un Mac real.** Todo lo relacionado con Windows (instalación, Narrador, NVDA, audio, red, portapapeles) está pendiente de la prueba en hardware.

## Riesgos técnicos identificados (a confirmar en la primera prueba)

1. **"Press any key to boot from CD"**: la ISO de Windows pide pulsar una tecla. Umbral pulsa Intro durante unos 20 segundos solo en el primer arranque. Si el firmware tarda más, la instalación no empezará: en ese caso, Forzar apagado y volver a Iniciar (la máquina sigue en estado de instalación). Alternativa futura: reconstruir la ISO con `efisys_noprompt.bin`.
2. **Detención durante la primera fase de la instalación**: si se fuerza el apagado mientras Windows copia archivos (antes del primer reinicio), el disco queda a medias y el siguiente arranque puede no avanzar. Solución: eliminar la máquina y crearla de nuevo (la ISO descargada se reutiliza).
3. **Controladores virtio para ARM64**: dependen de la versión estable de virtio-win. Si alguno no se instala, la red no funcionará y Umbral no recibirá los avisos del primer inicio (pero Windows funcionará y el Narrador hablará).
4. **TPM 2.0 en ARM**: con el firmware de QEMU de Homebrew no hay arranque seguro. Windows se instala gracias a la omisión de requisitos, pero algunas actualizaciones de versión de Windows podrían pedirlos.
5. **Micrófono**: QEMU crea un dispositivo de audio USB; la entrada de micrófono en Windows ARM no está verificada.
6. **Bloq Mayús como Insertar**: usa `hidutil`, que afecta a todo el Mac mientras el teclado está en Windows. Si Umbral se cierra de golpe, se restaura al abrirlo de nuevo o al reiniciar el Mac.
7. **Imagen de pantalla**: la consola muestra una captura por segundo (para ayuda visual). No es fluida; para una persona que ve, existe la opción «Ventana gráfica de QEMU».
8. **Dispositivos USB**: experimental. macOS no deja enviar dispositivos que esté usando (por ejemplo, memorias USB montadas o teclados internos).
9. **Descarga de Microsoft**: Microsoft puede bloquear temporalmente las peticiones automáticas (error 715-123130). Umbral lo explica y ofrece la página oficial para descargar a mano.
10. **Clones**: un clon comparte con su original el puerto del canal con Windows; no pueden tener el portapapeles compartido funcionando a la vez.
11. **Firma**: sin certificado de Apple Developer, la primera apertura requiere permitirla en Privacidad y seguridad (ver INSTALACION.md).

## Limitaciones de diseño

- Solo Windows 11 para ARM64 (los Mac con Apple Silicon no pueden virtualizar Windows x64; Windows ARM emula aplicaciones x64).
- Sin funciones que requieren virtualización anidada en Windows: WSL 2, Sandbox, Hyper-V, seguridad basada en virtualización.
- Sin aceleración 3D.
- Windows se instala sin activar: hace falta una licencia propia.
- Las pantallas de recuperación de Windows (WinRE) no tienen lector de pantalla.
