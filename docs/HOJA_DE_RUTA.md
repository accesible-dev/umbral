# Hoja de ruta

## 1.x — Pulir la versión estable

- Probar en un Mac real lo que aún figura como «Pendiente» en FUNCIONALIDADES.md.
- Fijar versiones de QEMU, swtpm y virtio-win (con sus SHA-256) en la compilación.
- Firma y notarización con Developer ID.

## Experiencia diaria

- ISO sin el mensaje "Press any key" (reconstrucción con `efisys_noprompt.bin`), eliminando la pulsación automática.
- Firmware con arranque seguro y TPM 2.0 para recibir todas las actualizaciones de Windows.
- Ajuste automático de región, teclado y zona horaria más completo.
- Velocidad del Narrador o NVDA configurable desde el asistente.
- Aviso de poco espacio libre en el Mac.
- Atajos de menú personalizables.

## Integración con macOS

- Carpetas compartidas en vivo (SMB integrado en Umbral o virtio-fs cuando haya controlador para Windows ARM).
- Resolución de pantalla variable (necesita un controlador de vídeo virtio para Windows ARM).
- Micrófono del Mac en Windows verificado en Mac real.
- USB estable con política por dispositivo (siempre en Windows, siempre en el Mac o preguntar).

## Funciones avanzadas

- Suspender a disco e instantáneas en caliente (cambiando el disco a virtio-blk con controlador cargado en la instalación).
- Red en modo puente (si se obtiene el derecho `com.apple.vm.networking`).
- Aplicaciones de Windows en el Dock y lanzamiento desde macOS.
- Gestión automática de recursos (globo de memoria según la carga del Mac).
- Linux (Ubuntu con Orca) como segundo sistema invitado.
- Más idiomas de interfaz.
