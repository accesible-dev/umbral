# Investigación previa

## AVM (Accessible Virtual Machine)

- Aplicación Swift/SwiftUI (proyecto Xcode) para instalar Windows 11 ARM64 y Ubuntu ARM solo con VoiceOver. En pruebas tempranas, licencia GPL-2.0.
- Motor: QEMU, SPICE y GStreamer tomados del "sysroot" precompilado de UTM, con una capa de pantalla SPICE (CocoaSpice). No usa Virtualization.framework.
- Instalación: plantilla de respuestas desatendidas, controladores virtio ARM64 de Fedora y agente SPICE para el ratón. Arranque seguro y TPM desde la versión 0.1.4.
- Teclado: Command-Shift-E entra en Windows, Control-Command-Escape vuelve; nunca captura el teclado sin acción del usuario; nunca usa Control-Opción. Bloq Mayús como tecla del lector mientras se está en Windows.
- Accesibilidad: cada fallo debe anunciarse; vigilante que avisa si la instalación se detiene; detección de líneas braille para no enviarlas a Windows.
- Limitaciones documentadas: no descarga la ISO; la configuración inicial de Windows (OOBE) es la normal y requiere cuenta de Microsoft; sin portapapeles compartido; sin carpetas compartidas ni instantáneas; micrófono integrado del Mac no llega a Windows; memorias USB bloqueadas por macOS 27.

## Guest House

- Bifurcación de AVM (GPL-2.0), firmada y notarizada, con actualización automática. Instala NVDA en el primer inicio de sesión (JAWS opcional), ajusta región y teclado, avisa de poco espacio y permite un segundo teclado dedicado a la máquina virtual. Interfaz en inglés.

## Parallels Desktop (referencia de funciones)

- Instalación de Windows con un clic, Coherence, carpetas y portapapeles compartidos, instantáneas, red compartida y puente, USB. Propietario; usa su propio hipervisor sobre Hypervisor.framework con controladores propios para Windows ARM.

## UTM

- Interfaz de QEMU (y de Virtualization.framework para macOS/Linux). Para Windows ARM usa QEMU con HVF, TPM con swtpm y firmware con arranque seguro, controladores SPICE/virtio (guest tools). Licencia Apache-2.0.

## QEMU

- `qemu-system-aarch64 -M virt -accel hvf -cpu host` ejecuta Windows 11 ARM64 a velocidad casi nativa. Con `usb-audio` y la red `virtio-net` (controlador NetKVM) se obtiene sonido y red. `ramfb` sirve de pantalla básica.
- El protocolo QMP permite controlarlo por completo (pausa, apagado, teclas, ratón, discos en caliente, capturas).

## Virtualization.framework

- Apple confirma (foros de desarrolladores) que no admite Windows 11 como invitado. No hay controladores de Windows para sus dispositivos de audio y gráficos. Descartado.

## Hypervisor.framework

- Es la base de QEMU-HVF, Parallels y VMware. Usarlo directamente exigiría escribir un monitor de máquinas virtuales completo. Se usa indirectamente a través de QEMU.

## Controladores VirtIO

- La ISO estable de virtio-win incluye controladores ARM64 (`<controlador>\w11\ARM64`) para NetKVM, viostor, vioscsi, Balloon, vioserial, viorng y otros. Las versiones recientes (0.1.271 en adelante) se instalan sin modo de prueba.

## UEFI, TPM 2.0 y arranque seguro

- QEMU de Homebrew incluye `edk2-aarch64-code.fd` y `edk2-arm-vars.fd` (sin variables de arranque seguro precargadas). swtpm emula TPM 2.0 (`tpm-tis-device` en `virt`).
- Windows 11 exige TPM y arranque seguro en la instalación salvo que se omitan con `LabConfig` (documentado ampliamente; usado por AVM en sus primeras versiones).

## Descarga oficial de Windows 11 ARM64

- Microsoft publica la ISO ARM64 multiedición desde finales de 2024 en `microsoft.com/software-download/windows11arm64`; enlaces válidos 24 horas; tabla de sumas SHA-256 por idioma.
- La herramienta libre Fido documenta el procedimiento de peticiones (sesión, `ov-df`, SKU por idioma, enlaces por SKU con `DownloadType` 2 = ARM64) y el error 715-123130 cuando Microsoft bloquea peticiones automáticas.

## NVDA

- Compatible con Windows 11 ARM64. Instalación silenciosa con `--install-silent` y `--enable-start-on-logon=True`. Servicio de comprobación de versiones con la clave `launcherUrl`.

## Conclusión

Arquitectura elegida: aplicación Swift nativa + QEMU/HVF integrado + agente PowerShell en Windows. Diferencias con AVM/Guest House: descarga oficial automática, instalación completamente desatendida con cuenta local (sin cuenta de Microsoft ni OOBE), avisos de progreso, portapapeles compartido, disco de intercambio de archivos, instantáneas, copias de seguridad y clonación, interfaz en español e inglés, y licencia MIT para el código propio.
