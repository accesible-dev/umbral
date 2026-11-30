# Umbral

**Windows 11 para ARM en tu Mac, accesible desde el primer minuto.**

Umbral es una aplicación libre y gratuita para Macs con Apple Silicon que descarga, instala, ejecuta y gestiona Windows 11 ARM en máquinas virtuales. Está diseñada para que una persona ciega pueda hacerlo todo de forma autónoma con VoiceOver y, dentro de Windows, con el Narrador, NVDA o JAWS. También la puede usar cualquier persona.

> **Versión 1.0.** Probada en un Mac con Apple Silicon: instalación desatendida completa, Narrador, teclado, portapapeles, disco de intercambio, instantáneas y actualizaciones. Qué está probado y qué no: [docs/FUNCIONALIDADES.md](docs/FUNCIONALIDADES.md). Limitaciones: [docs/LIMITACIONES.md](docs/LIMITACIONES.md).

## Qué hace

- Descarga la ISO oficial de Windows 11 ARM64 desde Microsoft y comprueba su integridad.
- Instala Windows sin ninguna interacción: particiones, cuenta local (sin cuenta de Microsoft), sin pantallas de configuración inicial.
- Activa el Narrador en el primer inicio de sesión o instala NVDA automáticamente.
- Anuncia por voz cada paso: descarga, reinicios, progreso y cuándo Windows está listo.
- Consola con captura y liberación del teclado por atajo; las teclas Comando y Opción se colocan como en un PC (o como en un Mac, a elegir) y Bloq Mayús es la tecla del lector de pantalla.
- Abrir aplicaciones de Windows desde el Mac e imprimir en la impresora del Mac desde Windows.
- Portapapeles de texto compartido y envío de archivos en los dos sentidos (también arrastrando), disco de intercambio, instantáneas, modo deshacer, copias de seguridad, clonación, varias máquinas, arranque automático, reenvío de puertos y USB experimental.
- Interfaz en español e inglés, menús nativos con atajos, ayuda integrada.

## Instalación

Ver [docs/INSTALACION.md](docs/INSTALACION.md). Requisitos: Mac con Apple Silicon, macOS 13 o posterior, 60 GB libres.

## Documentación

| Documento | Contenido |
|---|---|
| [docs/MANUAL_USUARIO.md](docs/MANUAL_USUARIO.md) | Manual de usuario en español |
| [docs/ATAJOS.md](docs/ATAJOS.md) | Todos los atajos de teclado |
| [docs/PROTOCOLO_PRUEBAS.md](docs/PROTOCOLO_PRUEBAS.md) | Pruebas con VoiceOver, Narrador, NVDA y JAWS |
| [docs/FUNCIONALIDADES.md](docs/FUNCIONALIDADES.md) | Implementado, verificado y pendiente |
| [docs/LIMITACIONES.md](docs/LIMITACIONES.md) | Errores conocidos y limitaciones |
| [docs/TECNICO.md](docs/TECNICO.md) | Arquitectura y decisiones técnicas |
| [docs/SEGURIDAD.md](docs/SEGURIDAD.md) | Auditoría de seguridad y calidad |
| [docs/INVESTIGACION.md](docs/INVESTIGACION.md) | Estudio de AVM, Guest House, Parallels, UTM y QEMU |
| [docs/HOJA_DE_RUTA.md](docs/HOJA_DE_RUTA.md) | Próximas versiones |
| [docs/PUBLICAR_EN_GITHUB.md](docs/PUBLICAR_EN_GITHUB.md) | Cómo obtener el DMG con GitHub Actions |

## Compilar

GitHub Actions compila, prueba y genera el DMG en cada envío (ver [docs/PUBLICAR_EN_GITHUB.md](docs/PUBLICAR_EN_GITHUB.md)). En un Mac con Xcode:

```
brew install qemu swtpm
swift test
scripts/build-app.sh 1.0.0 1
scripts/make-dmg.sh 1.0.0
```

## Licencia

Código de Umbral: MIT. Componentes integrados (QEMU, swtpm, EDK2) con sus propias licencias: ver [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Windows es software de Microsoft y requiere licencia propia.
