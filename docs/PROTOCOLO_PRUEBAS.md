# Protocolo de pruebas con VoiceOver, Narrador, NVDA y JAWS

Para la persona que prueba Umbral en un Mac con Apple Silicon. Cada prueba indica qué hacer, qué debería oírse y qué anotar. Para cada una, anota: **Correcto**, **Fallo** (qué se oyó y qué se esperaba) o **No aplicable**.

Antes de empezar: anota el modelo del Mac, la versión de macOS, la memoria y la versión de Umbral (menú Umbral, Acerca de Umbral). Si algo falla, usa Ayuda, Guardar diagnóstico y adjunta el ZIP al informe.

## A. Instalación de la aplicación (VoiceOver activado)

| N.º | Acción | Resultado esperado |
|---|---|---|
| A1 | Abrir el DMG y copiar Umbral a Aplicaciones solo con teclado | Los tres elementos del DMG se leen; la copia funciona |
| A2 | Primera apertura (ver INSTALACION.md) | Se puede autorizar con «Abrir igualmente» o con `xattr` |
| A3 | Abrir Umbral | VoiceOver lee «Bienvenido a Umbral» como encabezado |
| A4 | Recorrer la ventana con VO-Flechas | Todos los botones tienen nombre; ningún elemento se lee como «botón» sin texto |
| A5 | Abrir los menús (VO-M) | Archivo, Máquina y Ayuda tienen todas las opciones con atajos anunciados |

## B. Asistente de creación

| N.º | Acción | Resultado esperado |
|---|---|---|
| B1 | Comando-N | Se abre el asistente y VoiceOver lee «¿De dónde sale Windows?» y «Paso 1 de 5» |
| B2 | Elegir descarga e idioma Español (España); Intro | Pasa al paso 2 y VoiceOver se sitúa en su título |
| B3 | Dejar las contraseñas distintas; Intro | Se anuncia «Las contraseñas no coinciden» y no avanza |
| B4 | Nombre de equipo «12345» | Se anuncia el error del nombre del equipo |
| B5 | Completar bien; elegir NVDA; Intro | Paso 3 |
| B6 | Cambiar a Personalizada y mover los reguladores con flechas | VoiceOver lee el valor («Memoria: 8 GB») |
| B7 | Comando-Corchete izquierdo | Vuelve al paso anterior |
| B8 | Resumen y «Crear e instalar» | Se anuncia cada paso y el porcentaje de descarga cada 10 % |
| B9 | Cancelar durante la descarga (Escape) | Se anuncia «Instalación cancelada» |
| B10 | Repetir con «Usar una ISO que ya tengo» y una ISO x64 | Error claro: no es ARM64 |

## C. Instalación de Windows (sin tocar nada)

| N.º | Acción | Resultado esperado |
|---|---|---|
| C1 | Esperar tras «La instalación de Windows ha empezado» | Avisos de reinicio y de GB escritos |
| C2 | Opción-Comando-I en cualquier momento | Lee el estado y el progreso |
| C3 | Al terminar | «Windows ha arrancado por primera vez…» y después «Windows está listo» |
| C4 | Dentro de Windows | El Narrador habla en el primer inicio de sesión. Con NVDA elegido: avisos de descarga e instalación de NVDA y después NVDA habla |
| C5 | Tiempo total | Anotar los minutos |
| C6 | Comprobar que no quedó la contraseña: en Windows, abrir `C:\Windows\Panther` | No existe `unattend.xml` |

## D. Teclado y lectores de pantalla

| N.º | Acción | Resultado esperado |
|---|---|---|
| D1 | Comando-Intro | Se abre «Windows – nombre»; VoiceOver lee «Pantalla de Windows, Teclado en el Mac» |
| D2 | Control-Comando-E | «Teclado en Windows…» |
| D3 | Comando-F5 (apagar VoiceOver) | VoiceOver se apaga; Umbral sigue hablando con la voz del sistema |
| D4 | Narrador: Bloq Mayús + Flecha derecha | El Narrador lee el siguiente elemento |
| D5 | NVDA: Bloq Mayús + T, Bloq Mayús + F7 | NVDA lee el título / abre la lista de elementos |
| D6 | JAWS (instalado a mano): Bloq Mayús + T, Bloq Mayús + F5 | JAWS responde |
| D7 | Opción (tecla Windows con la distribución de PC) sola | Abre el menú Inicio |
| D8 | Comando-E, Comando-R, Alt-Tab, Alt-F4 | Explorador, Ejecutar, cambio de ventana, cerrar |
| D9 | Control-Comando-Intro | El Narrador se activa o desactiva |
| D10 | Escribir eñes, tildes, ¿, ¡, @, € en el Bloc de notas | Aparecen correctamente |
| D11 | Mantener pulsada una letra | Se repite |
| D12 | Control-Comando-Escape | «Teclado en el Mac…»; Bloq Mayús vuelve a ser normal en el Mac |
| D13 | Con el teclado en Windows, Comando-Tab a otra app | Umbral avisa que otra ventana tomó el teclado; ninguna tecla queda pulsada en Windows |
| D14 | Cerrar Umbral de golpe (Forzar salida) con el teclado en Windows y volver a abrirlo | Bloq Mayús vuelve a funcionar normalmente en el Mac |
| D15 | Cambiar los atajos en Ajustes (Comando-Coma) e intentar Control-Opción-X | Rechazado con explicación |
| D16 | Latencia | Anotar si el lector de Windows responde con retraso apreciable |

## E. Funciones

| N.º | Acción | Resultado esperado |
|---|---|---|
| E1 | Copiar texto en el Mac y pegar en Windows | El texto llega (incluye tildes) |
| E2 | Copiar texto en Windows | «Texto copiado desde Windows»; se puede pegar en el Mac |
| E3 | Opción-Comando-V durante la instalación o sin agente | Escribe el texto |
| E4 | Crear disco de intercambio y enviarlo a Windows | Aparece la unidad INTERCAMBIO |
| E5 | Copiar un archivo en Windows al disco y abrirlo en el Mac (Opción-Comando-E) | Se abre en el Finder con el archivo |
| E6 | Pausar, reanudar, apagar desde Umbral | Avisos correctos; Windows se apaga ordenadamente |
| E7 | Forzar apagado y Reiniciar | Piden confirmación con Cancelar por defecto |
| E8 | Crear, restaurar y eliminar una instantánea con la máquina apagada | Avisos correctos; tras restaurar, Windows vuelve al estado anterior |
| E9 | Ampliar el disco en la configuración | Al iniciar Windows, «La unidad C de Windows se ha ampliado» |
| E10 | Exportar copia de seguridad, eliminar la máquina e importar el ZIP | La máquina vuelve y arranca |
| E11 | Clonar | El clon arranca |
| E12 | Audio | El sonido de Windows se oye por la salida del Mac sin cortes |
| E13 | Audio simultáneo | VoiceOver y Windows suenan a la vez sin bloquearse |
| E14 | Red | Navegar en Edge dentro de Windows |
| E15 | Reenvío de Escritorio remoto | Conectar desde el Mac a 127.0.0.1:3390 (tras activar Escritorio remoto en Windows Pro) |
| E16 | USB (experimental) | Enviar un dispositivo; una línea braille pide confirmación |
| E17 | Buscar actualizaciones | Respuesta hablada |
| E18 | Guardar diagnóstico | Se crea el ZIP; no contiene contraseñas |

## F. Recuperación

| N.º | Acción | Resultado esperado |
|---|---|---|
| F1 | Con Windows colgado: Control-Comando-Escape y Forzar apagado | Se recupera el control |
| F2 | Salir de Umbral con una máquina encendida | Pregunta si apagar, cancelar o forzar |
| F3 | Mover la ISO durante la instalación y volver a iniciar | Mensaje de error claro |

## G. Informe

Para cada fallo: número de prueba, qué se hizo, qué se oyó, qué se esperaba, y el ZIP de diagnóstico.
