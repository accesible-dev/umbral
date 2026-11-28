Umbral 1.1

Corrección de errores:

- La voz del Narrador (y de cualquier lector de pantalla) se cortaba y hacía pausas de varios segundos. El búfer de audio pasa de 20 a 80 milisegundos; las máquinas ya creadas se ajustan solas al actualizar.
- La consola tomaba una imagen de la pantalla de Windows cada segundo, y cada captura detenía Windows un instante: de ahí los tirones de sonido (también en vídeos). Ahora, con VoiceOver activo, no se toma ninguna imagen; sin VoiceOver, una cada 2 segundos. Se puede cambiar en Ajustes de Umbral, «Imagen de Windows».
- Nueva opción en Configuración, Avanzado: «Tarjeta de sonido» (Audio USB o High Definition Audio), por si la voz sigue cortándose en algún Mac.
- La consola de Windows ya no dice «La máquina está apagada» cuando se vuelve a encender.
- El agente de Windows puede actualizarse solo (antes sus archivos quedaban como de solo lectura).
- El uso de procesador en «Leer estado» se leía mal en Macs en español.
