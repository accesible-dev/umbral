# Manual de usuario de Umbral

Este manual reúne la ayuda integrada en la aplicación (menú Ayuda) y añade la instalación, los problemas frecuentes y el glosario. Con VoiceOver, usa VO-Comando-H para ir de un título a otro.

## Instalación de la aplicación

Sigue el archivo INSTALACION.md (también incluido en el DMG como «LEEME - Instalacion.txt»).


Umbral instala y ejecuta Windows 11 para ARM en un Mac con Apple Silicon. Está pensado para que una persona ciega pueda hacerlo todo sola con VoiceOver y, dentro de Windows, con el Narrador, NVDA o JAWS.

Esta ayuda está dividida en secciones. Con VoiceOver, pulsa VO-Comando-H para saltar de un título a otro.

## Antes de empezar

Necesitas un Mac con chip Apple (M1 o posterior), macOS 13 Ventura o posterior y al menos 50 GB libres (unos 60 GB si Umbral descarga Windows).

Ajustes del Mac recomendados para que las teclas lleguen a Windows:

- En Ajustes del Sistema, Teclado, activa «Usar las teclas F1, F2, etc. como teclas de función estándar».
- En Ajustes del Sistema, Teclado, Atajos de teclado, Mission Control: desactiva los atajos de Control con flechas si quieres usarlos en Windows.
- Si Windows no recibe una combinación, normalmente es porque macOS la está usando para otra cosa.

## Crear una máquina con Windows 11

Pulsa Comando-N o el botón «Crear una máquina con Windows 11». Se abre un asistente de cuatro pasos. Intro avanza, Escape cancela y Comando-Corchete izquierdo vuelve atrás. Al cambiar de paso, VoiceOver se sitúa en el título.

1. Origen de Windows. Elige «Descargar Windows 11 ARM desde Microsoft» y el idioma, o «Usar una ISO que ya tengo» si ya la descargaste. Umbral comprueba que la ISO es para ARM64 y detecta su idioma.
2. Cuenta de Windows. Escribe el nombre de la máquina, tu nombre de usuario de Windows, una contraseña (dos veces) y el nombre del equipo. Elige el lector de pantalla: Narrador, o NVDA (se instala solo; el Narrador habla mientras tanto). Elige la edición, Pro o Home.
3. Recursos. «Recomendada para este Mac» elige núcleos, memoria y disco por ti. «Personalizada» permite cambiarlos con los reguladores (flechas arriba y abajo).
4. Resumen. Revisa los datos y pulsa «Crear e instalar».

Umbral te irá diciendo cada paso: descarga de Windows (con el porcentaje), comprobación de la imagen, controladores, creación del disco y arranque. Puedes cerrar el asistente cuando diga que todo está preparado.

## Durante la instalación

La instalación es automática y no necesitas tocar nada. Windows se reinicia varias veces y permanece en silencio. Umbral te avisa de cada reinicio y del progreso (gigas escritos y minutos). Suele tardar entre 15 y 40 minutos.

Al terminar, Windows inicia sesión una vez de forma automática, activa el Narrador, instala los controladores de red y, si lo elegiste, descarga e instala NVDA. Umbral anuncia «Windows está listo».

Si en 25 minutos no hay ningún cambio, Umbral te avisa. Puede ser normal durante una actualización; si continúa así, usa Forzar apagado y vuelve a iniciar la máquina.

## Usar Windows: el teclado

La ventana de Windows se abre con Comando-Intro. Dentro de ella:

- Control-Comando-E envía el teclado a Windows. Umbral lo anuncia.
- Control-Comando-Escape devuelve el teclado al Mac.
- Mientras el teclado está en Windows, desactiva VoiceOver con Comando-F5 para que no se mezcle con el lector de Windows. Cuando vuelvas al Mac, actívalo otra vez con Comando-F5.
- Con VoiceOver desactivado, Umbral te habla con la voz del sistema (puedes desactivarlo en Ajustes).

Dentro de Windows:

- Por defecto las teclas están en el mismo sitio que en un teclado de PC: Comando (junto a la barra espaciadora) es Alt y Opción es la tecla Windows. Se puede cambiar a «Como un Mac» (Comando es Windows y Opción es Alt) en la configuración de la máquina, «Distribución de las teclas Comando y Opción».
- Bloq Mayús funciona como la tecla Insertar, que es la tecla del lector de pantalla para NVDA, JAWS y el Narrador. Se puede mantener pulsada. Al volver al Mac, Bloq Mayús vuelve a ser normal.
- Control-Comando-Intro activa o desactiva el Narrador (es Control-Windows-Intro).
- Función-Borrar es Suprimir. Las teclas de función se envían si están configuradas como estándar en el Mac.

macOS siempre se reserva Comando-Tab, Comando-Espacio y Comando-F5, así que siempre puedes volver al Mac aunque Windows se quede bloqueado.

Si cambias a otra ventana del Mac mientras el teclado está en Windows, Umbral suelta todas las teclas y devuelve el teclado al Mac, y te lo dice.

## Menú Máquina

Todas las acciones están en el menú Máquina de la barra de menús (VO-M para llegar a ella):

- Iniciar (Comando-R) y Mostrar Windows (Comando-Intro).
- Pausar (Opción-Comando-P) y Reanudar (Comando-R).
- Apagar (Opción-Comando-Punto): apagado ordenado de Windows.
- Forzar apagado (Mayúsculas-Opción-Comando-Punto): como desenchufar el ordenador. Pide confirmación.
- Reiniciar (Opción-Comando-R): pide confirmación.
- Enviar Control-Alt-Supr (Opción-Comando-Borrar).
- Activar o desactivar el Narrador (Opción-Comando-N).
- Escribir el portapapeles del Mac en Windows (Opción-Comando-V): escribe el texto pulsando teclas. Útil si el agente de Umbral todavía no funciona.
- Leer estado (Opción-Comando-I): dice el estado de la máquina y de la instalación.
- Disco de intercambio, dispositivos USB, instantáneas y configuración.

## Portapapeles compartido

Cuando Windows está instalado, el agente de Umbral sincroniza el texto y las imágenes copiados en ambos sentidos: lo que copias en el Mac se puede pegar en Windows y al revés. Umbral avisa cuando llega texto o una imagen desde Windows (se puede desactivar). El contenido que los gestores de contraseñas marcan como confidencial no se envía.

## Pasar archivos entre el Mac y Windows

Con Windows encendido y el agente de Umbral conectado:

- **Del Mac a Windows**: menú Máquina, «Enviar archivos a Windows…» (Opción-Comando-A), o el botón del mismo nombre en la ficha de la máquina. Elige archivos o carpetas; también puedes arrastrarlos a la ventana de Windows. Llegan al Escritorio de Windows, carpeta «Desde el Mac». Las carpetas se envían comprimidas en ZIP. Umbral avisa cuando Windows los ha recibido.
- **De Windows al Mac**: en el Explorador de archivos, selecciona los archivos, abre el menú contextual (Mayúsculas-F10 o la tecla Aplicaciones), elige «Mostrar más opciones», después «Enviar a» y «Mac (Umbral)». Llegan a la carpeta Descargas del Mac y Umbral lo anuncia. Con «Abrir en el Mac (Umbral)» además se abren en el Mac con la aplicación que corresponda.

Se puede desactivar en la configuración de la máquina («Compartir archivos entre el Mac y Windows»).

## Leer la pantalla de Windows

Menú Máquina, «Leer la pantalla de Windows» (Opción-Comando-L). Con el teclado en Windows, Control-Comando-L. Umbral lee en voz alta el texto visible en la pantalla de Windows, con el reconocimiento de texto de macOS. Es útil cuando el Narrador, NVDA o JAWS no hablan: durante el arranque, en pantallas de error o en instaladores. Opción-Mayúsculas-Comando-L copia ese texto al portapapeles del Mac.

## Instalar programas en Windows

Menú Máquina, «Instalar un programa en Windows…». Elige el instalador en el Mac (.exe, .msi o .msix, por ejemplo el de JAWS, descargado desde la web de Freedom Scientific). Umbral lo pasa a Windows y lo abre allí; pasa el teclado a Windows para seguir la instalación con el lector de pantalla.

## Si VoiceOver o algún atajo interfiere con Windows

- Para usar Windows, desactiva VoiceOver con Comando-F5 después de pasar el teclado a Windows, y vuelve a activarlo con Comando-F5 al devolver el teclado al Mac. Si VoiceOver está activo, se queda las combinaciones con Control y Opción (su tecla VO) y no llegan a Windows.
- Si alguna combinación con teclas F no llega a Windows (por ejemplo Alt-F4), pulsa también Fn: Fn-Comando-F4 con la distribución de PC.
- Si te resulta más cómodo, cambia la distribución de las teclas Comando y Opción en la configuración de la máquina («Como un PC» o «Como un Mac»).
- Umbral intenta hacer todo esto solo (desactivar VoiceOver y enviar las teclas F sin Fn) con el permiso de Accesibilidad, pero en algunos Macs macOS no lo aplica a Umbral porque la app no está firmada por Apple. En ese caso, usa los pasos de arriba.

## VoiceOver y el lector de Windows

Por defecto, al pasar el teclado a Windows Umbral desactiva VoiceOver, y lo vuelve a activar al devolver el teclado al Mac (con Control-Comando-Escape, al cambiar de ventana o al salir de Umbral). Así solo habla el lector de Windows y las combinaciones con Control y Opción, que VoiceOver usa como tecla VO, llegan a Windows (por ejemplo Control-Windows-Intro para el Narrador). Necesita el permiso de Accesibilidad. Se puede desactivar en Ajustes de Umbral, Teclado. Si Umbral se cerrara de golpe con el teclado en Windows, activa VoiceOver con Comando-F5.

## Atajos del sistema en Windows

Con el teclado en Windows, Umbral también envía a Windows las combinaciones que normalmente se queda macOS: Comando-Tabulador (que con la distribución de PC es Alt-Tabulador), Control con las flechas, y la fila de teclas F sin pulsar Fn (con la distribución de PC, Comando-F4 es Alt-F4). La primera vez macOS pide el permiso de Accesibilidad: en Ajustes del Sistema, Privacidad y seguridad, Accesibilidad, activa Umbral. Si alguna actualización de Umbral hace que deje de funcionar, desactiva y vuelve a activar Umbral en esa lista. Comando-F5 sigue activando y desactivando VoiceOver, y Control-Comando-Escape devuelve el teclado al Mac. Se puede desactivar en Ajustes de Umbral, Teclado.

## Abrir aplicaciones de Windows desde el Mac

Menú Máquina, «Abrir aplicación de Windows…» (Opción-Comando-O). Aparece la lista de aplicaciones del menú Inicio de Windows. Escribe parte del nombre en el campo de búsqueda (Umbral dice cuántas coinciden), muévete por la lista si hace falta y pulsa Intro: la aplicación se abre en Windows. Después pasa el teclado a Windows para usarla.

## Abrir enlaces de Windows en el Mac

En Windows, copia la dirección de un enlace (por ejemplo con el menú contextual del navegador, «Copiar vínculo») y pulsa Control-Alt-Mayúsculas-M: se abre en el navegador del Mac. También está en el menú Inicio como «Abrir enlace en el Mac (Umbral)». Si no hay ningún enlace copiado, Umbral lo dice.

## Imprimir en el Mac

En Windows, selecciona un documento (por ejemplo un PDF) en el Explorador de archivos y usa «Enviar a», «Imprimir en el Mac (Umbral)». Se imprime en la impresora predeterminada del Mac y Umbral lo anuncia. Para imprimir desde un programa de Windows, guarda primero como PDF con «Microsoft Print to PDF».

## Pasar archivos: el disco de intercambio

En la ficha de la máquina, crea el disco de intercambio. Es como una memoria USB que en cada momento está en un solo sistema:

- «Enviar disco de intercambio a Windows» (Opción-Comando-W): aparece en el Explorador de archivos de Windows como unidad USB llamada INTERCAMBIO.
- «Abrir disco de intercambio en el Mac» (Opción-Comando-E): Umbral lo retira de Windows y lo abre en el Finder.

Antes de pasarlo al Mac, cierra en Windows los archivos que estén abiertos en él.

## Instantáneas y copias de seguridad

Una instantánea guarda el estado del disco de Windows para poder volver a él, por ejemplo antes de instalar algo. Se crean y restauran con la máquina apagada (Mayúsculas-Comando-S).

En el menú Archivo puedes exportar una copia de seguridad en ZIP, importarla, clonar la máquina, mostrarla en el Finder o eliminarla (va a la Papelera).

## Modo deshacer y arranque automático

En la configuración de la máquina, sección Arranque:

- «Encender esta máquina al abrir Umbral». Junto con «Abrir Umbral al iniciar sesión en el Mac» (Ajustes de Umbral, sección Inicio), Windows arranca solo al encender el Mac.
- «Modo deshacer»: todo lo que hagas en Windows se descarta al apagarlo, y Windows vuelve siempre al mismo estado. Sirve para probar programas sin riesgo. Umbral lo recuerda al encender. Antes de apagar, pasa al Mac lo que quieras conservar.

Windows se pone en hora solo al reanudarlo tras una pausa y al despertar el Mac.

En la misma sección puedes activar las instantáneas automáticas: cada vez que Windows se apaga bien, Umbral guarda una instantánea y conserva solo las últimas que elijas.

## Configuración de la máquina

Opción-Comando-Coma. La parte básica permite cambiar núcleos, memoria y disco (el disco solo puede crecer; Windows amplía la unidad C solo), el portapapeles, el sonido y la red. En el teclado puedes desactivar Bloq Mayús como Insertar o Comando como tecla Windows. La configuración avanzada incluye la pantalla, el TPM, el búfer de audio y el reenvío de puertos, por ejemplo para Escritorio remoto.

## Dispositivos USB

Función experimental (Opción-Comando-U). Lista los dispositivos USB del Mac y permite enviarlos a Windows. Las líneas braille se marcan y piden confirmación, porque VoiceOver dejaría de usarlas.

## Si algo va mal

- Opción-Comando-I lee el estado actual.
- La lista «Avisos recientes» de la ficha de la máquina guarda los últimos avisos.
- Ayuda, Guardar diagnóstico crea un ZIP con los registros, sin contraseñas ni discos, para enviarlo a quien te ayude.
- Si Windows deja de responder: Control-Comando-Escape para recuperar el teclado, y luego Forzar apagado.
- Control-Comando-Punto silencia los avisos hablados.

## Actualizaciones

Cada vez que abres Umbral, comprueba en GitHub si hay una versión nueva. Si la hay, te avisa, la descarga y comprueba que es auténtica e íntegra. Si no tienes ninguna máquina encendida, Umbral se cierra y se vuelve a abrir ya actualizado; si tienes Windows en marcha, la actualización se instala cuando cierres Umbral. Puedes desactivarlo en Ajustes (Comando-Coma). Para que funcione, Umbral debe estar en la carpeta Aplicaciones.

## Privacidad

Umbral no recopila datos ni registra lo que escribes. Las únicas conexiones a Internet son la descarga de Windows y de los controladores (servidores de Microsoft y de Fedora) y, si la activas, la comprobación de actualizaciones en GitHub.

## Problemas frecuentes

### Umbral dice que falta el motor de virtualización

La versión DMG incluye QEMU. Si ves este mensaje, probablemente estás usando una compilación sin QEMU integrado. Instala el DMG publicado o, como alternativa, ejecuta en Terminal `brew install qemu swtpm`.

### La descarga de Windows se bloquea con el error 715-123130

Microsoft limita a veces las descargas automáticas. Activa el enlace «Abrir la página oficial de descarga de Microsoft», elige «Windows 11 (multi-edition ISO for Arm64)», el idioma, y descarga. Después crea la máquina con «Usar una ISO que ya tengo».

### La instalación no empieza

Si tras unos minutos no oyes ningún aviso de reinicio ni de progreso, usa Forzar apagado y vuelve a Iniciar. Si sigue sin avanzar, elimina la máquina y créala de nuevo: la ISO descargada se reutiliza.

### No oigo Windows

Comprueba la salida de sonido del Mac. En la configuración de la máquina, el sonido debe estar activado. Si se oyen cortes, aumenta el búfer de audio en la configuración avanzada (con la máquina apagada).

### Las teclas no llegan a Windows

Comprueba que el teclado está en Windows (Opción-Comando-I lee el estado, o la ventana de Windows lo dice). Algunas combinaciones las usa macOS; revisa «Antes de empezar». Si usas VoiceOver a la vez, las combinaciones con Control-Opción las recibe VoiceOver.

### El portapapeles no se comparte

Solo funciona cuando la ficha de la máquina dice «Agente de Umbral en Windows: Conectado». El agente se instala al terminar la instalación automática; en máquinas importadas de otros programas no está.

## Glosario

- **Máquina virtual**: un ordenador simulado dentro del Mac en el que funciona Windows.
- **ISO**: archivo con el instalador de Windows.
- **Instantánea**: copia del estado del disco de Windows en un momento dado.
- **Disco de intercambio**: unidad que se pasa de un sistema al otro para copiar archivos.
- **Agente de Umbral**: pequeño programa que Umbral instala en Windows para avisos y portapapeles.
- **Capturar el teclado**: enviar todas las teclas a Windows hasta pulsar el atajo de liberación.
