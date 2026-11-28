# Documentación técnica

## 1. Decisión de arquitectura

| Opción | Windows 11 ARM | Audio para lectores de pantalla | Veredicto |
|---|---|---|---|
| Virtualization.framework | **No compatible.** Un ingeniero de Apple lo confirma en los foros de desarrolladores (hilo 784051): solo admite invitados macOS y Linux. Además no hay controladores de audio ni gráficos de Windows para sus dispositivos virtio. | No | Descartado |
| Hypervisor.framework directo | Habría que escribir un monitor de máquinas virtuales completo (dispositivos, firmware, USB, audio) | — | Inviable para un proyecto de este tamaño |
| **QEMU + HVF** (el motor de UTM y AVM) | Sí: Windows 11 ARM64 funciona con `-M virt -accel hvf -cpu host` | Sí, con `usb-audio` (Windows ARM trae controlador USB Audio de serie) | **Elegido** |

Por eso Umbral es una aplicación Swift nativa (SwiftUI + AppKit) que dirige QEMU como proceso separado y lo controla por QMP. QEMU usa internamente Hypervisor.framework (HVF), así que la virtualización es por hardware, a velocidad casi nativa.

## 2. Máquina virtual

```
qemu-system-aarch64
  -machine virt,highmem=on -accel hvf -cpu host -smp N -m MB
  -rtc base=localtime,clock=host -nodefaults
  -drive if=pflash  (edk2-aarch64-code.fd, solo lectura)
  -drive if=pflash  (efi_vars.fd de la máquina)
  -device ramfb                         pantalla con el controlador básico de Windows
  -display none | cocoa
  -device qemu-xhci                     USB 3
  -device usb-kbd, usb-tablet           teclado y ratón absoluto
  -device nvme (disk.qcow2), bootindex=0   controlador NVMe integrado en Windows
  -device usb-storage (ISO de Windows, bootindex=1; ISO desatendida; ISO virtio-win)
  -audiodev coreaudio + -device usb-audio
  -netdev user (NAT, hostfwd opcionales) + -device virtio-net-pci
  -device virtio-rng-pci
  -device tpm-tis-device (swtpm, opcional)
  -qmp unix:$TMPDIR/umbral-xxxxxxxx.qmp
```

Motivos:

- **NVMe** en vez de virtio-blk: Windows lo reconoce sin cargar controladores durante la instalación (VMware recomienda lo mismo para Windows ARM).
- **usb-audio** en vez de intel-hda: Windows ARM no trae controlador para HDA de QEMU, pero sí para USB Audio Class; así el Narrador suena desde el primer inicio de sesión.
- **Disco primero en el orden de arranque**: el primer arranque cae a la ISO porque el disco está vacío; en los reinicios de Windows Setup arranca el disco y el mensaje "Press any key to boot from CD" no puede reiniciar la instalación.
- **Sockets en `$TMPDIR` con nombre corto**: las rutas de sockets Unix están limitadas a 104 bytes.

## 3. Instalación desatendida

1. `WindowsDownloader` obtiene el enlace oficial siguiendo el mismo procedimiento que la página de Microsoft (sesión, comprobación anti-abuso `ov-df`, `getskuinformationbyproductedition`, `GetProductDownloadLinksBySku` con `DownloadType == 2` = ARM64). Extrae de la página la tabla de SHA-256 por idioma.
2. `FileDownloader` descarga con reanudación y reintentos; `Checksum` verifica SHA-256 por bloques.
3. `DiskImageInspector` monta la ISO en solo lectura y comprueba `efi/boot/bootaa64.efi`, `sources/install.wim|esd` y el idioma en `sources/lang.ini`.
4. `UnattendGenerator` crea `autounattend.xml` (componentes `arm64`): particiones GPT (EFI 300 MB, MSR 16 MB, Windows hasta el final), clave genérica de instalación de la edición, `LabConfig` para omitir TPM/arranque seguro/RAM, `BypassNRO`, OOBE oculto, cuenta local administradora, inicio de sesión automático una vez y `FirstLogonCommands`.
5. `UnattendMediaBuilder` crea una ISO pequeña (`hdiutil makehybrid -iso -joliet`) con el XML y los guiones de `GuestScripts`. Permisos 0600/0700. Se borra cuando Windows informa de que está listo.
6. En Windows, `firstlogon.ps1` activa el Narrador, instala NetKVM/Balloon/vioserial/viorng/pvpanic con `pnputil` (confiando antes en el certificado del editor extraído del `.cat`), espera a la red, instala NVDA si se eligió (verificando su firma Authenticode de NV Access), registra el agente como tarea programada elevada al iniciar sesión, borra `Panther\unattend.xml` y la contraseña de inicio automático, y envía `ready`.

## 4. Canal con Windows (agente)

En la red NAT de QEMU, la dirección 10.0.2.2 de Windows corresponde a 127.0.0.1 del Mac. `GuestBridgeServer` (Network.framework) escucha solo en 127.0.0.1, en un puerto fijo por máquina, y exige la cabecera `X-Umbral-Token` (comparación en tiempo constante; cabeceras ≤ 16 KB; cuerpo ≤ 4 MB; cierre a los 15 s).

- `POST /status`: estados (`drivers-installed`, `nvda-*`, `ready`, `agent-started`, `partition-*`), que Umbral anuncia.
- `POST /clipboard`: texto de Windows (base64).
- `GET /poll?seq=N`: texto del Mac pendiente y órdenes (`extend-c`).

`agent.ps1` consulta cada 0,8 s, sincroniza el portapapeles en ambos sentidos sin eco y amplía C: cuando se le pide.

## 5. Teclado y accesibilidad

- `KeyCaptureView` (AppKit) recibe `keyDown`, `keyUp`, `flagsChanged` y `performKeyEquivalent`. Con el teclado capturado, cada tecla se traduce por posición física (`KeyMapper`, misma tabla que la interfaz cocoa de QEMU) y se envía en orden estricto mediante `KeyEventPump` (un `AsyncStream` con un solo consumidor) como `input-send-event`.
- Las combinaciones con Comando se envían como pulsación completa porque AppKit no entrega `keyUp` mientras Comando está pulsado.
- Al perder el foco se sueltan todas las teclas pulsadas.
- `KeyboardRemapper` usa `hidutil` para que Bloq Mayús sea Insertar (HID 0x49 → `kVK_Help` → qcode `insert`), conservando y restaurando las reasignaciones previas del usuario, incluso tras un cierre inesperado.
- `Announcer`: anuncios de accesibilidad (`NSAccessibility.post(.announcementRequested)`) con VoiceOver activado; voz del sistema (`AVSpeechSynthesizer`) con VoiceOver desactivado; sonidos opcionales; historial.
- Todas las vistas usan controles estándar con etiquetas, encabezados (`.isHeader`), foco de accesibilidad al cambiar de paso, valores en los reguladores y confirmaciones con Cancelar por defecto.

## 6. Estructura del código

```
Sources/UmbralCore/        lógica sin interfaz (probada con XCTest)
  Model/                   VMConfiguration, VMLibrary, HostResources
  QEMU/                    QEMUTools, QEMUCommandBuilder, QMPClient, VMRunner
  Install/                 UnattendGenerator, GuestScripts, InstallMedia, WindowsLocale
  Download/                FileDownloader, Checksum, WindowsDownloader
  Bridge/                  GuestBridgeServer
  Input/                   KeyMapper, TextTyper, KeyboardRemapper
  Storage/                 SnapshotManager, ExchangeDisk, USBDevices
  Support/                 L10n, Log, Shell, UpdateChecker
Sources/Umbral/            aplicación
  App/                     UmbralApp (escenas, menús), AppDelegate
  Machine/                 AppModel, MachineController, InstallCoordinator
  Console/                 ConsoleWindowController, KeyCaptureView
  Views/                   ContentView, asistente, ajustes, instantáneas, USB, ayuda
  Support/                 Announcer, Preferences
Resources/                 Info.plist, derechos, es/en.lproj, icono
Tests/UmbralCoreTests/     pruebas unitarias y de integración con QEMU
scripts/                   compilación, integración de QEMU, firma, DMG, notarización
tools/                     cadenas traducidas (generación y comprobación)
.github/workflows/         integración continua
```

## 7. Datos en disco

- `~/Library/Application Support/Umbral/Machines/<nombre>.umbralvm/` (ver `VMBundle`).
- `~/Library/Application Support/Umbral/Cache/` (ISO de Windows y virtio-win reutilizables).
- `~/Library/Logs/Umbral/umbral.log` (rotación a 5 MB; sin pulsaciones ni contraseñas; la carpeta personal aparece como `~`).

## 8. Compilación

- Local (en un Mac con Xcode 15 o posterior): `brew install qemu swtpm` y `scripts/build-app.sh 1.0.0 1`; después `scripts/make-dmg.sh 1.0.0`.
- Pruebas: `swift test`; con QEMU instalado, `UMBRAL_QEMU_INTEGRATION=1 swift test --filter QEMUIntegrationTests`.
- Cadenas: editar `tools/strings_data.py` y ejecutar `python3 tools/gen_strings.py`.
- GitHub Actions (`.github/workflows/build.yml`): en cada envío compila, ejecuta las pruebas (incluida la integración real con QEMU en TCG), monta la app con QEMU integrado, comprueba que no depende de Homebrew, crea DMG y ZIP y los sube como artefactos. Con una etiqueta `v*` publica una versión.
- Firma y notarización: definir los secretos `MACOS_CERTIFICATE` (p12 en base64), `MACOS_CERTIFICATE_PASSWORD`, `SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.
