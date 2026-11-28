# Publicar el repositorio y obtener el DMG

No necesitas un Mac para compilar Umbral: GitHub lo compila en sus ordenadores Mac con Apple Silicon (gratis para repositorios públicos). Estos pasos se pueden hacer desde Windows con JAWS o NVDA.

## Opción A: con la terminal (recomendada)

Necesitas Git (https://git-scm.com) y, opcionalmente, GitHub CLI (https://cli.github.com).

1. Descomprime `Umbral.zip` en una carpeta, por ejemplo `C:\Proyectos\Umbral`.
2. Abre una terminal (Windows + R, escribe `cmd`, Intro) y entra en la carpeta:
   ```
   cd C:\Proyectos\Umbral
   ```
3. Inicia sesión en GitHub (solo la primera vez):
   ```
   gh auth login
   ```
   Elige GitHub.com, HTTPS y "Login with a web browser"; copia el código que te da y pégalo en la página que se abre.
4. Crea el repositorio y súbelo:
   ```
   git init -b main
   git add .
   git commit -m "Umbral 1.0.0"
   gh repo create umbral --public --source . --push
   ```
5. La compilación empieza sola. Para seguirla:
   ```
   gh run watch
   ```
   Tarda unos 15–25 minutos (instala QEMU, compila, ejecuta las pruebas y crea el DMG).
6. Cuando termine, busca el número de la ejecución y descarga el DMG:
   ```
   gh run list --limit 1
   gh run download NUMERO --name Umbral-1.0.0
   ```
   Sustituye NUMERO por el identificador que aparece en la lista.
   Se crea una carpeta con `Umbral-1.0.0.dmg`, su suma `.sha256` y `Umbral-1.0.0-app.zip`.

Si la compilación falla, `gh run view --log-failed` muestra el error (archivo y línea). Pégalo en la conversación para corregirlo.

## Opción B: con el navegador

La carpeta `.github` empieza por un punto y algunos navegadores no la suben al arrastrar carpetas. Por eso es mejor la opción A o GitHub Desktop (https://desktop.github.com, accesible con lector de pantalla): Archivo, Añadir repositorio local, elegir la carpeta, Publicar repositorio.

Después, en la página del repositorio: pestaña Actions, la ejecución más reciente, sección Artifacts, enlace `Umbral-1.0.0`.

## Publicar una versión

**Sin abrir GitHub:** cambia `VERSION` y `docs/NOTAS_VERSION.md` y envía el commit a main con «[publicar]» en el mensaje. GitHub Actions compila, prueba y, si todo va bien, crea la versión `v<VERSION>` con el DMG y esas notas. Si esa versión ya existe, no hace nada.

**Desde la web de GitHub:**

1. Cambia el número del archivo `VERSION` y actualiza `docs/NOTAS_VERSION.md`. Numeración de Umbral:
   - Solo correcciones de errores: sube el segundo número (1.0 → 1.1 → 1.2…).
   - Funciones nuevas: sube el primer número (1.x → 2.0 → 3.0…).
2. Súbelo a main y espera a que la compilación termine bien (pestaña Actions).
3. En Releases, crea una versión con la etiqueta `v` seguida del mismo número (por ejemplo `v1.1`) sobre main y publícala.

Al publicar, GitHub adjunta en menos de un minuto el DMG que ya se compiló y probó en el paso 2, y las copias instaladas de Umbral se actualizan solas al abrirse. Si el número de `VERSION` no coincide con la etiqueta, GitHub compila el DMG de nuevo (unos 15 minutos).

## Firma y notarización (opcional)

Con una cuenta de Apple Developer, añade en Settings, Secrets and variables, Actions los secretos: `MACOS_CERTIFICATE` (certificado Developer ID Application exportado en .p12 y codificado en base64), `MACOS_CERTIFICATE_PASSWORD`, `SIGN_IDENTITY` (por ejemplo `Developer ID Application: Nombre (EQUIPO)`), `APPLE_ID`, `APPLE_TEAM_ID` y `APPLE_APP_PASSWORD`. Las siguientes compilaciones saldrán firmadas y, en las versiones etiquetadas, notarizadas: se abrirán sin avisos de Gatekeeper.
