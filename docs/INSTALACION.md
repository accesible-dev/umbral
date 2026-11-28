INSTALAR UMBRAL (instrucciones accesibles)
==========================================

Este texto está pensado para leerse con VoiceOver o cualquier lector de pantalla. No hay imágenes ni pasos que dependan de ver la pantalla.

Requisitos
----------

- Mac con chip Apple (M1, M2, M3, M4 o posterior). Los Mac con Intel no sirven.
- macOS 13 Ventura o posterior.
- Al menos 60 GB libres en el disco.
- Conexión a Internet para descargar Windows (unos 7 GB) y los controladores (unos 700 MB).

Paso 1. Abrir el DMG
--------------------

1. En el Finder, ve a la carpeta Descargas y abre el archivo Umbral seguido del número de versión y .dmg, por ejemplo Umbral-1.0.0.dmg (Comando-O).
2. Se abre una ventana con tres elementos: Umbral, un acceso llamado Aplicaciones y este archivo de texto.
3. Selecciona Umbral y cópialo con Comando-C. Pulsa Mayúsculas-Comando-A para ir a Aplicaciones y pega con Comando-V. Si pregunta si quieres reemplazar una versión anterior, acepta.
4. Expulsa el DMG: vuelve a su ventana y pulsa Comando-E.

Paso 2. Abrir Umbral por primera vez
-------------------------------------

Si esta copia de Umbral no está firmada con un certificado de Apple Developer (las versiones de prueba no lo están), macOS bloqueará la primera apertura. Hay dos formas de permitirla:

Forma A, con Ajustes del Sistema:

1. En Aplicaciones, abre Umbral con Comando-O. macOS dirá que no puede abrirse. Pulsa Intro en «Aceptar» o «Hecho».
2. Abre Ajustes del Sistema, Privacidad y seguridad. Baja con VO-Flecha derecha hasta la sección Seguridad. Habrá un texto que dice que se bloqueó Umbral y un botón «Abrir igualmente». Actívalo con VO-Espacio y escribe tu contraseña del Mac.
3. Vuelve a abrir Umbral y elige «Abrir».

Forma B, con el Terminal (más rápida):

1. Abre Terminal (Comando-Espacio, escribe Terminal, Intro).
2. Escribe esta orden y pulsa Intro:
   xattr -dr com.apple.quarantine /Applications/Umbral.app
3. Cierra el Terminal y abre Umbral normalmente.

Paso 3. Permisos
----------------

- La primera vez que arranque Windows, macOS puede preguntar si Umbral puede buscar dispositivos en la red local. Elige «Permitir»: Windows lo necesita para conectarse.
- Si Windows usa el micrófono, macOS pedirá permiso de micrófono para Umbral.
- Umbral no necesita permisos de Accesibilidad ni de grabación de pantalla.

Paso 4. Crear la máquina
------------------------

Pulsa Comando-N y sigue el asistente. Está explicado en la ayuda de Umbral (menú Ayuda, Comando-Mayúsculas-Barra) y en el manual de usuario.

Desinstalar
-----------

1. Elimina las máquinas desde Umbral (menú Archivo, Eliminar máquina) o borra la carpeta:
   ~/Library/Application Support/Umbral
2. Arrastra Umbral desde Aplicaciones a la Papelera (Comando-Borrar).
3. Opcional: borra los registros en ~/Library/Logs/Umbral.
