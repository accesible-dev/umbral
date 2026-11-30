# Estado de las funcionalidades (versión 1.0)

Leyenda:

- **CI**: lo que comprueban las pruebas automáticas que se ejecutan en cada cambio en GitHub Actions (macOS con Apple Silicon), incluido el QEMU que va dentro de la app.
- **Mac real**: «Sí» significa probada de principio a fin en un MacBook Air con Apple Silicon (16 GB de memoria) con Windows 11 ARM instalado por Umbral. «Pendiente» significa que el código está escrito y pasa las pruebas automáticas, pero todavía no se ha usado en un Mac real.

| Funcionalidad | CI | Mac real |
|---|---|---|
| Descarga de Windows 11 ARM64 desde Microsoft (enlace oficial, idioma, reintentos, reanudación) | Análisis de la página | Sí |
| Verificación SHA-256 con la suma publicada por Microsoft; comprobación de que la ISO es ARM64 | SHA-256 | Sí |
| Uso de una ISO propia, con detección del idioma (`lang.ini`) | `lang.ini` | Pendiente |
| Descarga y comprobación de controladores virtio-win ARM64 | — | Sí |
| Instalación totalmente desatendida (particiones, edición, cuenta local, sin OOBE, sin cuenta Microsoft) | XML y componentes arm64 | Sí (unos 15 minutos) |
| Omisión de TPM y arranque seguro durante la instalación | Presencia en XML | Sí |
| Pulsación automática de "Press any key to boot from CD" | — | Sí |
| Narrador activo en el primer inicio de sesión y en la pantalla de inicio de sesión | Codificación del guion | Sí |
| Instalación automática de NVDA con comprobación de firma | — | Pendiente |
| JAWS | No automática (es comercial): se instala a mano dentro de Windows | — |
| Controladores de red, globo, serie y aleatorio en el primer inicio | — | Sí |
| Borrado de la contraseña de los archivos de instalación | Permisos 0600 de la ISO | Sí |
| Avisos hablados del progreso (descarga, reinicios, GB escritos, vigilancia de bloqueo) | — | Sí |
| Varias máquinas virtuales | — | Pendiente |
| RAM, núcleos y disco: recomendación automática y ajuste manual | Recomendación y validación | Sí |
| Disco dinámico (qcow2) y ampliación posterior con extensión automática de C: | `qemu-img create/resize` | Pendiente |
| Iniciar, pausar, reanudar, apagar, forzar apagado, reiniciar | Pausa y reanudación por QMP | Sí (iniciar y apagar) |
| Teclado en Windows: capturar y devolver con atajo, botón o menú | Envío de teclas por QMP | Sí (botón, menú y Control-Comando-Escape) |
| Distribución de Comando y Opción como un PC (por defecto) o como un Mac; Bloq Mayús como Insertar (tecla del lector) | Tabla de teclas y `hidutil` | Sí (como un Mac); como un PC pendiente |
| Restauración del teclado si Umbral se cierra de forma inesperada | — | Pendiente |
| Portapapeles de texto compartido en ambos sentidos | Puente HTTP real en 127.0.0.1 | Sí |
| Imágenes en el portapapeles en ambos sentidos | Publicación de PNG | Sí (del Mac a Windows) |
| Abrir enlaces de Windows en el navegador del Mac (Control-Alt-Mayúsculas-M o accesos .url) | Filtro de enlaces seguros | Sí |
| Escribir el portapapeles del Mac pulsando teclas | Planificación de teclas | Sí |
| Enviar archivos y carpetas del Mac a Windows (menú, botón o arrastrar) | Transferencia real de 3 MB | Sí (menú) |
| Enviar archivos de Windows al Mac («Enviar a > Mac (Umbral)» y «Abrir en el Mac») | Transferencia real de 3 MB y rechazo sin token | Sí |
| Abrir aplicaciones de Windows desde el Mac (lista del menú Inicio con búsqueda) | Lista y cola de órdenes | Sí |
| Imprimir en la impresora del Mac desde Windows («Enviar a > Imprimir en el Mac») | Acción de la subida | Sí, hasta el sistema de impresión (el Mac de prueba no tenía impresora y Umbral lo anunció) |
| Atajos del sistema y teclas F sin Fn enviados a Windows (permiso de Accesibilidad) | — | Pendiente |
| Leer la pantalla de Windows con reconocimiento de texto | — | Pendiente |
| Instalar un programa en Windows desde el Mac | Marca de «abrir al recibir» | Pendiente |
| Apagado correcto de Windows al apagar o reiniciar el Mac | — | Pendiente |
| Disco de intercambio de archivos (exFAT, nunca en los dos sistemas a la vez) | Conexión y desconexión USB en caliente | Sí |
| Instantáneas con la máquina apagada | Crear, listar, restaurar, borrar | Sí (crear y borrar) |
| Modo deshacer (descartar los cambios al apagar) | Argumentos de QEMU | Sí |
| Instantáneas automáticas al apagar, conservando las N últimas | — | Pendiente |
| Uso de procesador y memoria en «Leer estado» | — | Sí |
| Encender una máquina al abrir Umbral; abrir Umbral al iniciar sesión | — | Sí (encender al abrir) |
| Hora de Windows sincronizada al reanudar y al despertar el Mac | — | Pendiente |
| Agente de Windows que se actualiza solo | — | Pendiente (el del Mac de prueba se actualizó a mano porque era anterior a esta función) |
| Copias de seguridad (ZIP), importación, clonación, mostrar en el Finder, eliminar a la Papelera | — | Pendiente |
| Red NAT con reenvío de puertos (por ejemplo, Escritorio remoto) | Reenvío aceptado por QEMU | Sí (Internet en Windows) |
| Audio de Windows por el Mac (USB Audio) | — | Sí (voz del Narrador) |
| Micrófono (opción experimental con tarjeta HD Audio) | Argumentos de QEMU | Windows reconoce la entrada de audio; grabación pendiente de probar |
| Dispositivos USB del Mac en Windows | — | Experimental |
| Protección de líneas braille (confirmación antes de enviarlas) | — | Pendiente |
| TPM 2.0 virtual (swtpm) | — | Opcional; en el Mac de prueba HVF lo rechaza y Umbral sigue sin él automáticamente |
| Actualización automática desde GitHub (al abrir la app o desde Ayuda) | Comparación de versiones y suma | Sí |
| Menús nativos y atajos, con el menú Máquina siempre al día | Lista de atajos | Sí |
| Interfaz en español e inglés | Script de cadenas | Sí (español) |
| Ayuda integrada navegable por encabezados | — | Pendiente |
| Diagnóstico exportable sin datos personales | — | Sí |
| Abrir máquinas `.umbralvm` con doble clic desde el Finder | — | Pendiente |
| Compilación, pruebas, DMG y versión automáticos (GitHub Actions) | Es el propio CI | — |
| Firma Developer ID y notarización | Preparadas (se activan con secretos) | Pendiente de certificados |

## Comparación con Parallels Desktop

Umbral cubre lo que una persona ciega necesita para usar Windows a diario. Parallels tiene más funciones visuales; estas son las equivalencias:

| Parallels Desktop | Umbral |
|---|---|
| Instalación de Windows con un clic | Instalación desatendida y hablada, sin necesidad de ver la pantalla |
| Portapapeles compartido | Sí (texto e imágenes) |
| Abrir enlaces de Windows en el navegador del Mac | Sí (copiar el enlace y Control-Alt-Mayúsculas-M) |
| Compartir archivos y arrastrar | Enviar archivos en los dos sentidos y arrastrar a la consola |
| Abrir archivos de Windows con aplicaciones del Mac | «Enviar a > Abrir en el Mac (Umbral)» |
| Instantáneas | Sí, con la máquina apagada |
| SmartGuard (instantáneas automáticas) | Instantáneas automáticas al apagar |
| Aplicaciones de Windows desde el Dock o Launchpad | «Abrir aplicación de Windows…» con búsqueda |
| Impresoras del Mac compartidas | «Enviar a > Imprimir en el Mac» |
| Monitor de recursos | «Leer estado» dice el uso de procesador y memoria |
| Modo de reversión (Rollback Mode) | Modo deshacer |
| Iniciar Windows al abrir la app o al iniciar sesión | Sí |
| Sincronización de hora | Sí |
| Dispositivos USB | Experimental |
| Modo Coherence | No (ver más abajo) |
| Carpetas compartidas en vivo | No: envío de archivos y disco de intercambio |
| Suspender a disco | No: pausa en memoria |
| Cambiar la resolución de pantalla de Windows | No: la pantalla virtual de QEMU para Windows ARM (ramfb) tiene resolución fija |

## No incluidas en esta versión

| Funcionalidad | Motivo | Alternativa actual |
|---|---|---|
| Modo puente (bridged) | Requiere el derecho `com.apple.vm.networking`, que Apple solo concede a desarrolladores aprobados, o ejecutar QEMU como administrador | NAT con reenvío de puertos |
| Carpetas compartidas en vivo | QEMU en macOS no ofrece un sistema de archivos compartido que Windows ARM entienda sin controladores adicionales (virtio-fs/9p no tienen controlador estable para Windows ARM; el SMB de QEMU necesita Samba) | Enviar archivos; disco de intercambio; o Compartir archivos de macOS (SMB) con el guion `conectar-carpeta-mac.ps1` |
| Modo Coherence (ventanas de Windows sueltas en macOS) | Necesita un agente gráfico en Windows y composición de ventanas; además, con un lector de pantalla no aporta nada | Pantalla completa |
| Instantáneas en caliente (con la memoria) y suspensión a disco | El disco NVMe de QEMU no admite migración de estado | Pausa en memoria; instantáneas con la máquina apagada |
| Instalación automática de JAWS | Software comercial con licencia | Instalación manual dentro de Windows |
| Virtualization.framework | Apple confirma que no admite Windows 11 como invitado | QEMU con Hypervisor.framework (HVF) |
