# Componentes de terceros

El código de Umbral (carpetas `Sources`, `Tests`, `scripts`, `tools`) es original y se publica con licencia MIT (archivo `LICENSE`). No contiene código copiado de AVM, Guest House, UTM ni Parallels Desktop.

El DMG de Umbral incluye, como programas independientes que Umbral ejecuta (no enlazados con su código), estos componentes:

| Componente | Uso | Licencia | Código fuente |
|---|---|---|---|
| QEMU (`qemu-system-aarch64`, `qemu-img`) | Motor de virtualización | GPL-2.0 (partes LGPL/BSD/MIT) | https://www.qemu.org/download/ |
| EDK2 / firmware UEFI de QEMU (`edk2-aarch64-code.fd`, `edk2-arm-vars.fd`) | Firmware de la máquina | BSD-2-Clause-Patent | https://github.com/tianocore/edk2 |
| swtpm y libtpms | TPM 2.0 por software | BSD-3-Clause | https://github.com/stefanberger/swtpm |
| GLib, pixman, libslirp, libusb, gnutls, nettle, zstd, libpng, jpeg, libssh, snappy, lzo, capstone, dtc y otras bibliotecas que QEMU necesita | Dependencias de QEMU | LGPL, MIT, BSD y similares | Recetas de Homebrew: https://github.com/Homebrew/homebrew-core |

Las versiones exactas integradas en cada DMG se guardan en `Umbral.app/Contents/Resources/qemu/VERSIONS.txt`. Para cumplir la GPL, el código fuente correspondiente de QEMU y swtpm se puede obtener en los enlaces anteriores con la versión indicada; quien distribuya el DMG debe poder facilitarlo a petición (por ejemplo, adjuntando el código fuente de esa versión a la versión publicada en GitHub).

Umbral descarga, a petición del usuario y desde sus servidores oficiales:

- Windows 11 para ARM64: software de Microsoft sujeto a su licencia. Umbral no lo distribuye ni lo activa; el usuario necesita su propia licencia.
- Controladores virtio-win (proyecto Fedora / Red Hat): https://github.com/virtio-win/kvm-guest-drivers-windows (licencias BSD-3-Clause y GPL según el controlador).
- NVDA (opcional, dentro de Windows): https://www.nvaccess.org, GPL-2.0. Umbral comprueba su firma digital antes de instalarlo.

Se han estudiado como referencia, sin reutilizar código: AVM (Accessible Virtual Machine, GPL-2.0), Guest House (bifurcación de AVM, GPL-2.0), UTM (Apache-2.0), Parallels Desktop (propietario; solo como referencia de funciones) y la herramienta Fido (GPL-3.0; solo se ha seguido la documentación de su procedimiento de peticiones a Microsoft, no su código).
