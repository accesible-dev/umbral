# Auditoría de seguridad y calidad (versión 1.0)

Revisión manual del código completo realizada al terminar la primera versión. **No se ha podido ejecutar análisis dinámico ni Instruments** (no había macOS disponible); los puntos que dependen de ello quedan marcados como pendientes.

## 1. Ejecución de procesos

- Todos los procesos externos (`qemu-*`, `swtpm`, `hdiutil`, `diskutil`, `ditto`, `hidutil`) se lanzan con `Process` y una lista de argumentos: nunca a través de un intérprete de órdenes. No hay inyección posible por nombres de archivo o de máquina.
- En los argumentos de QEMU, las comas de las rutas se duplican (sintaxis de opciones de QEMU) y el nombre de la máquina se limpia de comas. Los reenvíos de puertos son números validados.
- Los guiones de Windows no incorporan texto del usuario: la configuración se pasa como JSON (puerto, clave, lector, idioma).

## 2. Contraseña de Windows

- Umbral no guarda la contraseña en su configuración ni en los registros.
- Solo existe en el medio desatendido (`install/umbral-unattend.iso`, permisos 0600, carpeta 0700) y se borra cuando Windows informa de que está listo. Riesgo residual: si la instalación nunca termina, la ISO permanece hasta que se elimina la máquina (documentado).
- Dentro de Windows, el guion del primer inicio borra `C:\Windows\Panther\unattend.xml` y la contraseña de inicio automático (`DefaultPassword`), y desactiva `AutoAdminLogon`.
- El asistente vacía los campos de contraseña en cuanto empieza la instalación.

## 3. Canal con Windows

- Escucha solo en 127.0.0.1 (no es accesible desde la red local).
- Clave aleatoria de 192 bits por máquina, comparación en tiempo constante.
- Límites: cabeceras 16 KB, cuerpo 4 MB (salvo la subida de archivos), conexión cerrada tras 30 s sin actividad.
- Archivos de Windows al Mac: se guardan primero en una carpeta temporal dentro de Descargas y luego con un nombre limpio (sin rutas, sin caracteres de control, sin punto inicial, sin sobrescribir nada). Tamaño máximo 32 GB. Solo se abren si se usó «Abrir en el Mac», que es una acción de la persona dentro de Windows.
- Archivos del Mac a Windows: Windows solo puede descargar los archivos que la persona eligió en el Mac, por un identificador aleatorio y mientras estén en la cola; nunca rutas arbitrarias.
- El agente se actualiza solo con el guion que va dentro de Umbral, servido por el mismo canal autenticado.
- Riesgo aceptado: cualquier proceso del Mac del mismo usuario que lea `config.json` podría hablar con el canal; podría poner texto en el portapapeles, leer el texto compartido o dejar archivos en Descargas. Ese proceso ya tendría los mismos permisos sobre la cuenta.
- El texto que los gestores de contraseñas marcan como confidencial (`org.nspasteboard.ConcealedType`) no se comparte con Windows.

## 4. Descargas

- Todas por HTTPS.
- Enlace de Windows: solo se acepta si el anfitrión termina en `microsoft.com` (u otros dominios de la red de distribución de Microsoft).
- ISO de Windows: SHA-256 comparado con la tabla publicada por Microsoft cuando se puede leer; siempre, comprobación estructural (ARM64, imagen de instalación). Si no coincide, se borra.
- virtio-win: el proyecto no publica sumas en la misma ruta; se comprueba su estructura. **Pendiente**: fijar una versión concreta con su SHA-256.
- NVDA: se instala solo si la firma Authenticode es válida y el sujeto es NV Access.

## 4 bis. Actualizaciones automáticas

- Solo se consulta `releases/latest` del repositorio configurado en la compilación (`UmbralGitHubRepository`).
- Antes de instalar: SHA-256 del DMG contra el `.sha256` publicado, identificador `org.umbral.Umbral`, versión igual a la anunciada y `codesign --verify --deep --strict`.
- La app anterior se conserva hasta que la copia termina bien; si falla, se restaura.
- Limitación: mientras las versiones no estén firmadas con Developer ID, la suma y la firma se publican desde el mismo sitio, así que protegen contra descargas dañadas, no contra una cuenta de GitHub comprometida. Con Developer ID se debería comprobar además el equipo firmante.

## 5. Permisos de macOS

- Sin sandbox (necesita lanzar QEMU y herramientas del sistema).
- No pide Accesibilidad, Grabación de pantalla, Monitorización de entrada ni Disco completo.
- Derechos: `audio-input` (micrófono para Windows). QEMU: `hypervisor` y `allow-jit`.
- Red local: lo pide macOS cuando Windows usa la red.

## 6. Privacidad

- Sin telemetría ni recogida de datos.
- No se registran pulsaciones, texto del portapapeles ni contraseñas.
- La carpeta personal aparece como `~` en los registros; el diagnóstico oculta la clave del canal y el nombre de usuario de Windows.

## 7. Estabilidad y recursos

- Escritura atómica de `config.json`.
- Los temporizadores se invalidan al detener la máquina y al cerrar la consola; el monitor de teclado de los ajustes se elimina; las sesiones de descarga se invalidan al terminar; el hilo QMP termina al cerrarse el socket.
- Los avisos guardados se limitan a 100 y el registro rota a 5 MB.
- Al salir con máquinas encendidas, se ofrece apagado ordenado, cancelación o apagado forzado.
- La reasignación de Bloq Mayús se restaura al salir, al perder el foco y al abrir de nuevo tras un cierre inesperado.
- **Pendiente**: comprobar fugas con Instruments (Leaks/Allocations) y consumo con una máquina en marcha durante horas.

## 8. Dependencias

- Código Swift: sin dependencias externas (solo frameworks de Apple).
- Binarios integrados: QEMU, swtpm y sus bibliotecas, tomados de Homebrew en el momento de compilar; versiones registradas en `VERSIONS.txt`. **Recomendación**: fijar versiones en el flujo de compilación para versiones estables.
- Acciones de GitHub usadas: `actions/checkout@v4`, `actions/upload-artifact@v4`, `softprops/action-gh-release@v2`. **Recomendación**: fijarlas por hash de commit.

## 9. Licencias

- Código propio MIT. QEMU (GPL-2.0) y swtpm (BSD) se distribuyen como ejecutables independientes, con avisos y enlaces al código fuente (`THIRD_PARTY_NOTICES.md`). No se ha copiado código de AVM/Guest House (GPL-2.0), UTM ni Parallels.

## 10. Accesibilidad (revisión de propiedades)

- Todos los controles son estándar de SwiftUI/AppKit con texto visible o `accessibilityLabel`.
- Encabezados marcados con `.isHeader`; foco de VoiceOver al cambiar de paso del asistente y al abrir la ayuda.
- Reguladores con `accessibilityValue` hablado; filas de lista combinadas en una sola descripción.
- La vista de Windows es un grupo con etiqueta, valor (estado del teclado) y ayuda.
- La imagen de la pantalla se oculta a VoiceOver (no aporta información).
- **Pendiente**: auditoría con Accessibility Inspector y pruebas con usuarios (ver PROTOCOLO_PRUEBAS.md).
