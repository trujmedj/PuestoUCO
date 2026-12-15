# PuestoUCO

Reserva de espacios y recursos del campus con etiquetas NFC. Aplicación móvil en **Flutter** (Android 8.0+)
para la asignatura Ingeniería de Sistemas Móviles (4º Ingeniería Informática, UCO).

> Estado: app completa (las cinco funcionalidades y la gestión del personal) funcionando con un
> **backend simulado en memoria**. La base de datos Supabase se conectará después sin tocar la interfaz.

---

## 1. Instalar Flutter en Windows (una sola vez)

1. **Git para Windows**: <https://git-scm.com/download/win> (opciones por defecto).
2. **Android Studio**: <https://developer.android.com/studio>. Al abrirlo por primera vez deja que instale
   el *Android SDK*. Después, en *More Actions → SDK Manager → SDK Tools*, marca
   **Android SDK Command-line Tools** y **Android SDK Platform-Tools** y pulsa *Apply*.
3. **VS Code** (opcional pero cómodo): <https://code.visualstudio.com/> con la extensión **Flutter**.
4. **Flutter SDK**. La forma más sencilla:
   - En VS Code: `Ctrl+Shift+P` → *Flutter: New Project* → te ofrecerá **Download SDK**. Elige una carpeta
     sin espacios ni tildes, por ejemplo `C:\src\flutter`, y acepta *Add SDK to PATH*.
   - Alternativa manual: descarga el zip de <https://docs.flutter.dev/get-started/install/windows/mobile>,
     descomprímelo en `C:\src\flutter` y añade `C:\src\flutter\bin` a la variable de entorno `Path`.
5. Abre una terminal **nueva** (PowerShell) y ejecuta:
   ```powershell
   flutter doctor --android-licenses   # acepta todo con "y"
   flutter doctor                      # todo en verde salvo Chrome/Visual Studio, que no hacen falta
   ```

## 2. Preparar y ejecutar el proyecto

```powershell
cd C:\Users\carlo\Desktop\PuestoUCO
powershell -ExecutionPolicy Bypass -File setup.ps1
flutter run
```

`setup.ps1` genera la carpeta `android/` con `flutter create`, añade los permisos de NFC y cámara, los
App Links de las etiquetas y fija `minSdk 26`. Solo hay que ejecutarlo una vez.

**En un móvil real** (recomendado, el NFC no se puede emular): activa *Opciones de desarrollador →
Depuración USB*, conéctalo por cable y `flutter run`.
**En el emulador**: crea uno en Android Studio (*Device Manager*). Como no tiene NFC, en la pantalla
*Escanear* aparece **«Simular etiqueta»** con etiquetas de ejemplo.

### Cuentas de demostración (contraseña `puestouco`)

| Rol | Correo |
|---|---|
| Estudiante | `i22mohic@uco.es` (y el resto del equipo: `i22sagus`, `i22trmej`, `i22mamua`, `i82govij`) |
| Personal de biblioteca | `biblioteca@uco.es` |

En la pantalla de acceso hay botones que rellenan estas cuentas.

### Para la demo
En **Perfil → Demostración**:
- **Modo demo**: check-in 1 min, pausa 2 min, quórum 2 min, préstamo 3 min (apartado 1.3).
- **Conectado a la red de la universidad**: desactívalo para ver cómo se rechaza el check-in.

### Novedades (diciembre)

- **Horario de la biblioteca**: el personal lo cambia en *Gestión → Resumen → Horario* (por defecto 08:30–21:30). No se puede reservar fuera de horario ni ampliar más allá del cierre (`FUERA_HORARIO`, `CIERRE`). Si pruebas la app de noche, cambia antes el horario con la cuenta `biblioteca@uco.es`.
- **Etiquetas NFC desde la app**: en *Gestión → Puestos* (también salas) e *Inventario*, menú ⋮ → *Grabar etiqueta NFC*. Se escribe un token nuevo en la pegatina y el anterior deja de funcionar.
- **Reserva in situ**: si llegas sin reserva, acerca el móvil a un puesto libre y pulsa *Sentarme aquí*: se reserva desde ahora y se hace el check-in a la vez (sin pisar la siguiente reserva de otra persona).
- **Objetos sin etiqueta**: en *Mis objetos* se pueden registrar sin pegatina (opción por defecto). Se pueden marcar como perdidos y entran en las coincidencias de objetos encontrados, pero no tienen ficha pública.
- **Aviso al acabar cada fase del pomodoro**: notificación del sistema aunque la app esté en segundo plano (Android 13+ pide permiso la primera vez).

## 3. Pruebas

```powershell
flutter analyze
flutter test
```

| Test de la memoria | Archivo |
|---|---|
| Test-01, Test-02 máquina de estados (TDD) | `test/maquina_estados_test.dart` |
| Test-03 ventana de check-in, Test-04 concurrencia, Test-05 una reserva por persona, Test-06 vencimientos y penalización | `test/puestos_test.dart` |
| Test-08 quórum, Test-11 préstamo, Test-12 agrupación de incidencias | `test/salas_material_incidencias_test.dart` |
| Test-09 contenido de la etiqueta y NDEF | `test/etiqueta_test.dart` |
| Test-10 tarjeta de reserva activa (widget) | `test/tarjeta_reserva_test.dart` |
| Toque inteligente | `test/toque_inteligente_test.dart` |

Test-07 (RLS con pgTAP) llegará con la base de datos. Test-13, 14 y 15 son manuales en móviles reales.
La CI de GitHub Actions (`.github/workflows/ci.yml`) ejecuta análisis y tests en cada pull request.

## 4. Estructura (arquitectura en tres capas, apartado 1.4.1)

```
lib/
  core/        configuración, tema (colores corporativos), ajustes, errores, router (go_router)
  domain/      modelo de dominio, máquina de estados del puesto, toque inteligente,
               analizador de etiquetas NDEF, reglas de préstamo, estadísticas (lógica pura)
  data/
    repositorios.dart   interfaces de datos (lo que implementará Supabase)
    fake/               backend simulado: reglas de las funciones RPC, restricción de
                        exclusión, procesar_vencimientos() de pg_cron y datos de demo
  services/    NfcService (nfc_manager) detrás de una interfaz sustituible en los tests
  ui/widgets/  componentes comunes, barra inferior con «Escanear», tarjeta de reserva
  features/    una carpeta por funcionalidad (pantallas)
  providers.dart  inyección de dependencias con Riverpod
```

| Funcionalidad | Casos de uso | Pantallas |
|---|---|---|
| Base común | CU-01 a CU-03 | `auth/`, `escanear/` |
| Puestos e incidencias | CU-04 a CU-13, CU-33 | `puestos/`, `reservas/`, `escanear/incidencia_screen.dart` |
| Salas de grupo | CU-14 a CU-18 | `salas/` |
| Préstamo de material | CU-19 a CU-24 | `material/`, `gestion/` (inventario) |
| Objetos perdidos | CU-25 a CU-28 | `objetos/`, `gestion/` (encontrados) |
| Estudio y recomendaciones | CU-29 a CU-32 | `estudio/`, `puestos/mapa_screen.dart` (alertas) |
| Gestión del personal | CU-12, CU-13, CU-23, CU-24, CU-28 | `gestion/` |

## 5. Base de datos (Supabase)

La app usa el proyecto **PuestoUCO** de Supabase (Frankfurt, `kjygieusijqflbfmzjai`). El esquema completo
está en `supabase/migrations/`, en el orden en que se aplicó:

| Migración | Contenido |
|---|---|
| `…140000_esquema` | Tablas del apartado 1.4.2, restricción de exclusión `sin_solapes` e índice `una_reserva_activa` |
| `…140100_seguridad` | RLS, alta automática de perfiles (solo `@uco.es`), Realtime y bucket `fotos` |
| `…140200_funciones_base` | Funciones auxiliares en el esquema `privado` (no expuesto) |
| `…140300_rpc` | Funciones RPC que llama la app (`reservar_puesto`, `hacer_check_in`, `pausar`…) |
| `…140400_vencimientos_cron` | `procesar_vencimientos()` cada minuto con pg_cron |
| `…140500_datos_demo` | Cuentas, puestos, salas, material, objetos e histórico de 4 semanas |
| `…140600` a `…140800` | Permisos de lectura, límite de reservas y tokens de los objetos propios |

- **Los clientes solo leen.** Todo cambio de estado pasa por una función RPC que comprueba las reglas
  en una transacción (RNF-07). Los tokens de las etiquetas no son legibles.
- **Errores:** las funciones lanzan códigos (`YA_RESERVADO`, `LIMITE_RESERVAS`…) que
  `lib/core/errores.dart` traduce a mensajes.
- **Backend simulado:** `flutter run --dart-define=SUPABASE=false` usa el de memoria (los tests
  siempre lo usan).
- **Antes de una demo:** entra como personal → *Perfil → Rellenar el mapa para la demo*.
- **Antifraude de red:** desactivado por defecto (`ajustes.comprobar_red`). Para exigir la red de la UCO:
  `update ajustes set comprobar_red = true;` (rango en `redes_universidad`).

Las cuentas de demostración tienen la contraseña `puestouco`: cambiadla si el proyecto va a ser público.

### Web pública (GitHub Pages, carpeta `docs/`)

Se publica en https://trujmedj.github.io/PuestoUCO/ (Settings → Pages → *Deploy from a branch*, `main` / `docs`).

- `r/?t=<token>`: lo que se graba en las etiquetas. Con la app instalada, Android la abre directamente;
  si no, la página enseña la ficha pública del objeto (y permite avisar al dueño si está perdido) o
  explica que es una etiqueta de la biblioteca.
- `inv/?r=<reserva>`: invitación a una sala de grupo.
- Portada: ocupación de la biblioteca en tiempo real (función pública `ocupacion_publica`, solo números)
  y botón para descargar el APK. Las etiquetas de puestos, salas y material muestran su estado
  (función pública `recurso_publico`, nunca quién lo usa).

El APK lo compila `.github/workflows/apk.yml` en cada cambio de `main` y lo publica en la release
`ultima` (https://github.com/trujmedj/PuestoUCO/releases/latest/download/PuestoUCO.apk). Va firmado con
una clave de depuración distinta en cada compilación: para actualizar, desinstala antes la versión anterior.
- `.nojekyll` evita que GitHub intente compilarla con Jekyll.

Si cambia el repositorio, actualiza `hostEtiquetas` y `prefijoPages` en `lib/core/config.dart`, el
AndroidManifest (y `setup.ps1`) y `docs/config.js`.
