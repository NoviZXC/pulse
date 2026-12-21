# Propuesta de interfaz para Pulse

Estado: propuesta, sin aplicar. Revisión hecha el 20-dic-2026 sobre `main` (`41a0946`).

Este documento está escrito para que otra sesión lo aplique sin el contexto de la conversación original. Las etiquetas de la interfaz siguen en inglés, como hoy.

## Cómo se hizo la revisión

- Se leyó el código de todas las vistas en `Sources/CitrusBattery/`.
- Se vio en imagen solo el panel de la barra de menú (`CitrusBattery --snapshot out.png panel`).
- **No se vio la ventana principal en pantalla.** La terminal no tiene permiso de grabación de pantalla, y `--snapshot out.png` de This Mac hoy solo dibuja la cabecera: las tarjetas (`GroupBox`) salen en blanco. Antes de empezar conviene arreglar ese snapshot o dar el permiso, para poder comparar antes y después.

## Diagnóstico

La app ya usa componentes nativos casi en todas partes: `NavigationSplitView`, `Form` agrupado, `Table`, `GroupBox`, Swift Charts. Lo que la hace sentirse poco fluida no es el estilo de los controles, es la **organización**. Cambiar colores o esquinas no lo arregla.

| # | Problema | Dónde |
|---|---|---|
| 1 | **This Mac es un solo scroll de hasta 10 tarjetas** (Battery, Preventing Sleep, Power, Charger, Fan & Temperature, Energy by App, Sleep, Battery failures, Lifetime, Details). Lo importante y lo anecdótico pesan igual. | `MacDetailView.swift:44-90` |
| 2 | **Tres selectores de periodo independientes** en la misma página (Power, Fan & Temperature, Energy by App), cada uno con su preferencia y sus propias opciones. Cambiar uno no cambia los otros. | `PowerChart.swift:33`, `ThermalCard.swift`, `AppEnergyView.swift:53` |
| 3 | **Dos rankings de apps con fuentes distintas**: la tarjeta "Energy by App" (base de datos del historial) y la página Processes (`processes.sqlite`). Pueden mostrar cifras diferentes para lo mismo. | `AppEnergyView.swift:41`, `ProcessesView.swift` |
| 4 | **Settings es una página dentro de la ventana principal**, con un selector segmentado de 6 secciones y un segundo `List` fijado abajo para simular la selección. En macOS, Settings es una ventana aparte (⌘,). | `ContentView.swift:99-110`, `SettingsView.swift:27-45` |
| 5 | **Los controles de cada página viven en una barra propia** (cabecera + `Divider`) y no en la barra de herramientas de la ventana. | `ProcessesView.swift:48-50`, `HistoryView.swift:21-24`, `SleepView.swift:21-24` |
| 6 | **Processes usa `List` + `HSplitView`**: no se puede ordenar por columna ni buscar, y apagar alertas de una app solo existe en el clic derecho. | `ProcessesView.swift:59-125` |
| 7 | **Datos repetidos**: la temperatura de CPU sale en Power y en Fan & Temperature; "Preventing Sleep" sale como tarjeta, en el panel y como evento en Processes. | `MacDetailView.swift:163`, `ThermalCard.swift` |
| 8 | **Componentes hechos a mano donde hay uno del sistema**: barras con `Capsule` + `GeometryReader` (hay `Gauge`/`ProgressView`), filas `InfoRow` en `Grid` (hay `LabeledContent`), estados vacíos distintos en cada página. | `MacDetailView.swift:469-541`, `MenuBar.swift` (`MenuMeter`, `FanRow`) |
| 9 | **Cuatro tipos de periodo** que no comparten nada: `PowerPeriod`, `ProcessPeriod`, `AppEnergyPeriod`, `SleepPeriod`. | `CitrusKit` y `ProcessesView.swift:7` |
| 10 | **El menú View no lista las páginas**: Processes no tiene comando ni atajo; History tiene ⌘Y y Sleep ninguno. | `AppCommands.swift:23-43` |
| 11 | **Settings → Processes** escribe el valor dentro de la etiqueta del `Stepper` ("Sustained CPU: above 1.0 cores"), y el periodo de la regla ocupa otra fila que empieza con "…". | `ProcessesView.swift:246-256` |
| 12 | **El panel de la barra de menú** mezcla batería y sistema bajo "Details" (Fan está entre Temperature y System usage) y no tiene acceso a Processes. | `MenuBar.swift:424-480` |

## Decisión tomada: mínimo macOS 14

Hans decidió el 20-dic-2026 subir el mínimo de macOS 13 a 14. Así se usan `inspector`, `ContentUnavailableView`, `openSettings` y `contentTransition(.numericText())` sin ramas alternativas. Forma parte de la fase 1:

- `Package.swift:34`: `.macOS(.v14)`.
- `scripts/build-app.sh`, `scripts/build-dependencies.sh` y `scripts/package-release.sh` (`CITRUS_MIN_MACOS`, `LSMinimumSystemVersion`, nombre del zip): 13.0 → 14.0.
- `.github/workflows/release.yml` y `docs/INSTALL.md`: donde digan macOS 13.
- Quitar los `if #available(macOS 14, *)` que queden sin sentido.

Costo aceptado: Pulse deja de correr en macOS 13 y se aleja un poco más de Citrus Battery, que mantiene 13.

## Principios

1. **Una pregunta por página.** Cada página responde una sola: ¿cómo está mi batería?, ¿qué consume?, ¿qué pasó mientras dormía?
2. **Un solo control de tiempo**, en la barra de herramientas, compartido por todas las páginas con gráficos.
3. **Resumen primero, detalle después.** La primera página cabe sin scroll en 1000×740 y lleva a las demás.
4. **Componente del sistema antes que uno propio.** Uno propio solo cuando el del sistema no existe.
5. **Cada dato en un solo lugar.** Los demás lugares enlazan, no repiten.

## Estructura propuesta

### Barra lateral

```
This Mac
  Overview        gauge.with.dots.needle.33percent
  Battery         battery.100percent
  Energy          bolt
  Activity        cpu
  Sleep           moon.zzz
Devices                       (solo si hay alguno conectado)
  iPhone de Hans  iphone
Records
  History         clock.arrow.circlepath
```

- **Overview** reemplaza a "This Mac" como página inicial.
- **Battery, Energy y Sleep** salen de repartir las tarjetas de This Mac.
- **Activity** es la actual Processes, más la tarjeta Energy by App.
- **Settings sale de la barra lateral** y pasa a su propia ventana. Con eso desaparecen `settingsFooter`, `SidebarList` y el manejo de foco entre dos listas.
- `SidebarItem` queda: `.overview, .battery, .energy, .activity, .sleep, .device(String), .history`. `AppCommands.swift` y `CitrusURL` deben aceptar las rutas viejas (`thisMac` → `overview`, `processes` → `activity`, `settings` → abrir la ventana de Settings).

### Barra de herramientas de la ventana

Estilo `.unified`. De izquierda a derecha:

| Elemento | Páginas | Notas |
|---|---|---|
| Título de la página | todas | `navigationTitle`; subtítulo con el estado ("On battery · 4:12 left") vía `navigationSubtitle` |
| **Rango de tiempo** (segmentado) | Energy, Activity, Sleep, History | `ToolbarItem(placement: .principal)` |
| Búsqueda | Activity, History | `.searchable(placement: .toolbar)` |
| Acciones de la página | según página | las de History quedan como están |
| Inspector | Activity | `sidebar.trailing` |

**Rango de tiempo único.** Un tipo `TimeRange` en `CitrusKit`:

```swift
public enum TimeRange: String, CaseIterable, Sendable, Identifiable {
    case hour, day, week, month, quarter
    public var duration: TimeInterval { … }
    public var bucket: TimeInterval { … }   // 60, 600, 3600, 21_600, 86_400
}
```

- Una sola preferencia (`PreferenceKey.timeRange`) y un `@AppStorage` leído por todas las páginas.
- Cada página declara qué rangos admite. Si el elegido no aplica, usa el más cercano y **no** cambia la preferencia.
  - Energy: hour, day, week, month (y "Live" como modo de la página, no como rango).
  - Activity: hour, day, week (lecturas por minuto), month y quarter desde la tabla `hours`.
  - Sleep: week, month, quarter, más "All" y "Custom" en un menú al lado.
- `ProcessPeriod`, `AppEnergyPeriod` y `PowerPeriod` se reemplazan por `TimeRange`. `SleepPeriod` se conserva solo para `all` y `custom`.

### Overview

Objetivo: saber en 3 segundos si todo está bien. Sin scroll en 1000×740.

```
┌──────────────────────────────────────────────────────────────┐
│ [icono]  MacBook Pro (14-inch, M6)                           │
│          On battery · 4:12 left · Charge limit 80%           │
├──────────────┬──────────────┬──────────────┬─────────────────┤
│ Charge       │ Health       │ Power        │ Thermal         │
│ 78%          │ 101.8%       │ 17.8 W       │ 51 °C · 2,498   │
│ ▓▓▓▓▓▓▓░░    │ ▓▓▓▓▓▓▓▓▓    │ ▁▂▃▂▁▂▅▃     │ ▁▁▂▃▂▁▁▂        │
├──────────────┴──────────────┴──────────────┴─────────────────┤
│ Needs Attention                                              │
│  ⚠ Claude Duet used 1.4 cores for 12 min        10:42   ›   │
│  ☾ Vorssaint has kept the Mac awake 2 h 36 min           ›   │
│  ⓘ Charge to 100% once to recalibrate                    ›   │
├──────────────────────────────────────────────────────────────┤
│ Top Apps · last hour                              Show All › │
│  [icono] Brave        0.42 cores   310 mWh                   │
│  [icono] Xcode        0.31 cores   240 mWh                   │
│  [icono] Claude       0.12 cores    90 mWh                   │
└──────────────────────────────────────────────────────────────┘
```

- **Cuatro mosaicos** (`OverviewTile`), cada uno es un `NavigationLink`/botón que lleva a su página: Charge y Health → Battery; Power y Thermal → Energy.
  - Charge y Health: `Gauge` con estilo `.accessoryLinearCapacity`.
  - Power y Thermal: minigráfico de la última hora (Swift Charts sin ejes, 36 pt de alto).
  - Disposición: `Grid` de 4 columnas; con menos de 760 pt de ancho, 2×2 (`ViewThatFits`).
- **Needs Attention** unifica lo que hoy está disperso. Una lista con una fila por asunto, ordenada por gravedad, máximo 5 y "Show All":
  - fallas de batería (`battery.failures`), rojo;
  - consejos (`AdviceBox`: límite de carga, balance de celdas, cargador débil, drenaje en reposo), naranja o gris;
  - apps que impiden dormir ahora (`SleepBlockers`);
  - eventos del monitor de las últimas 24 h que notifican (`sustainedCPU`, `batteryEnergy`, `sleepBlock`).
  - Si no hay nada: una sola línea "Everything looks good" con `checkmark.circle` en verde. No ocultar la sección.
- **Top Apps**: 3 filas de la consulta `store.totals(since:)` de la última hora; "Show All" abre Activity.
- En un Mac sin batería: los mosaicos Charge y Health se reemplazan por uno ancho "No battery. This Mac runs on mains power."

Un modelo nuevo, `AttentionItem` (en `CitrusKit`, con pruebas), convierte las cuatro fuentes en una lista ordenada: `id`, `severity`, `symbol`, `title`, `detail`, `date?`, `destination: SidebarItem`.

### Battery

Formulario agrupado (`Form` + `.formStyle(.grouped)`), ancho máximo 720. Es el mismo estilo que Ajustes del Sistema → Batería.

| Sección | Filas |
|---|---|
| **Charge** | `Gauge` grande con el %; Status; Time until full/empty; Charge Limit; Optimized Battery Charging; Low Power Mode |
| **Health** | `Gauge` con el %; Full charge capacity "X of Y"; Charge cycles; Health trend; macOS health; botón "Lifetime Data…" (abre la ventana que ya existe) |
| **Charger** (solo enchufado) | lo que hoy muestra `ChargerCard` |
| **Details** (`DisclosureGroup`, cerrado por defecto, estado en `@AppStorage`) | Design/Nominal capacity, Voltage, Cell voltages, Amperage, Battery serial, Manufacturer, Manufacture date, Battery age, First used, Gas gauge |
| **This Mac** (`DisclosureGroup`) | Mac serial, Mac manufactured, Up since, modelo y versión de macOS |

- Los consejos de batería se quedan aquí, al pie de su sección, además de salir en Needs Attention.
- "Advanced…" sigue en la barra de herramientas.
- La página de un iPhone/iPad (`IOSDetailView`) usa exactamente las mismas secciones y componentes.

### Energy

Reúne Power, Fan & Temperature y Charger. Una sola página con gráficos apilados que **comparten el eje de tiempo**.

```
System 17.8 W    Max (1 min) 24.1 W    Battery −17.8 W    CPU 12%    CPU 51 °C    Fan 2,498 rpm

Power (W)        ┌────────────────────────────────────────────┐
                 │  ▂▃▅▃▂▁▂▃▆▇▅▃▂   ░░sleep░░   ▂▃▂▁          │
Charge (%)       ├────────────────────────────────────────────┤
                 │  ▔▔▔▔▔▔▔▔▁▁▁▁▁▁              ▁▁▁▂▂▃        │
Temperature (°C) ├────────────────────────────────────────────┤
                 │  ▂▂▃▄▃▂▂▃▅▆▄▃▂              ▂▂▂▂          │
Fan (rpm)        ├────────────────────────────────────────────┤
                 │  ▁▁▁▂▂▁▁▁▃▄▃▂▁              ▁▁▁▁          │
                 └────────────────────────────────────────────┘
                  10:00        10:20        10:40        11:00
```

- Fila de cifras arriba: `LabeledContent` en un `Grid` horizontal, con `.contentTransition(.numericText())` donde esté disponible.
- Cuatro `Chart` con el mismo `chartXScale(domain:)`, uno debajo del otro, 110 pt cada uno. Solo el último muestra el eje X.
- **Una sola selección compartida**: al pasar el puntero, una regla vertical en los cuatro y una leyenda arriba con los valores de ese instante. `PowerChart` ya tiene la mecánica (`selectable`, `selectionRule`); se extrae a un `TimeSeriesStack` reutilizable.
- Bandas de sueño (ya existen en `PowerChart`) dibujadas en los cuatro.
- **Temperatura y ventilador en gráficos separados**, cada uno con su eje. Es más legible que la escala doble actual de `ThermalCard`, y la correlación se ve por estar alineados. En un Mac sin ventilador, el cuarto gráfico no se dibuja.
- "Live" es un botón de conmutación en la barra de herramientas (`dot.radiowaves.left.and.right`): muestra los últimos minutos en memoria e ignora el rango.
- `ThermalCard.swift` desaparece; su consulta (`thermalSeries`) alimenta los gráficos 3 y 4.

### Activity

La actual Processes, con tabla, búsqueda e inspector.

```
┌───────────────────────────────────────────┬──────────────────────┐
│ App            CPU ▾   Energy   Alerts    │ [icono] Brave        │
│ [i] Brave      0.42    310 mWh  On        │ 0.42 cores · 310 mWh │
│ [i] Xcode      0.31    240 mWh  On        │ ┌──────────────────┐ │
│ [i] Claude     0.12     90 mWh  Off       │ │   gráfico CPU    │ │
│ …                                         │ └──────────────────┘ │
│                                           │ Events               │
│                                           │  ⚠ 1.4 cores  10:42  │
│                                           │  ☾ awake 2 h   09:10 │
│                                           │ [ ] Alerts for app   │
└───────────────────────────────────────────┴──────────────────────┘
```

- **`Table`** con columnas ordenables: App (icono + nombre), CPU (núcleos promedio), Energy, Alerts. Reemplaza al `List`. El texto "Average cores: 1.0 = one core fully busy" pasa a ser el `.help` de la cabecera CPU.
- **Búsqueda** por nombre con `.searchable`.
- **Filtro "On Battery Only"** como `Toggle` con estilo de botón en la barra de herramientas. Viene de Energy by App; `samples.on_battery` ya existe en `processes.sqlite`.
- **Inspector** a la derecha con la app seleccionada: gráfico de CPU, eventos de esa app y el interruptor "Alerts for this app" (hoy escondido en el clic derecho, que se conserva).
  - Sin selección, el inspector muestra los eventos de todas las apps en el periodo.
  - Con `.inspector(isPresented:)`; el `HSplitView` actual desaparece.
- **Se retira la tarjeta Energy by App** (`AppEnergyCard`). Antes de borrarla, comprobar que nada más lee esos datos del historial (la atribución de energía durante el sueño en `SleepView`/`WakeDetailsView` podría usarlos). Si se usan, se deja el almacenamiento y solo se quita la tarjeta.

### Sleep e History

Ya son las páginas mejor resueltas (resumen, gráfico, `Table`). Cambios mínimos:

- El selector de periodo sube a la barra de herramientas. "Custom" abre un `popover` con los dos `DatePicker`.
- En History, el selector de dispositivo y "Auto-Record" suben a la barra de herramientas.
- La tarjeta Sleep de This Mac desaparece: su resumen pasa a ser una fila de Needs Attention cuando hay consejo.
- Estados vacíos con el componente común (ver abajo).

### Settings

Ventana propia con la escena `Settings { }` y pestañas con icono, como las apps de Apple. Ancho fijo de 560 pt.

| Pestaña | Contenido | Viene de |
|---|---|---|
| **General** (`gearshape`) | Open at login y arranque oculto; Show Dock icon; unidad de temperatura; unidades de capacidad; estilo del %; intervalo de actualización | General + Battery + parte de Menu Bar |
| **Menu Bar** (`menubar.rectangle`) | Show Pulse in the menu bar; vista previa; elementos mostrados; icono (posición, color, % dentro, cuándo mostrar el %, relativo al límite); Low Power Mode; dispositivos | Menu Bar |
| **Alerts** (`bell.badge`) | Batería: carga baja, tiempo bajo, cargado, dispositivo a un nivel. Apps: interruptor general, reglas, apps sin alertas | Notifications + Processes |
| **Data** (`externaldrive`) | Auto-record; copias de seguridad; qué se guarda y por cuánto (7 días por minuto, 90 días por hora); botón para borrar | History |

- Reglas de Alerts: cada una en una fila `LabeledContent` con el valor en un `TextField` numérico corto + `Stepper`, y la unidad como texto. Ejemplo: `Sustained CPU   [1.0] cores for [5] min`.
- "Apps without alerts": `List` con botones + y − al pie (el + abre un selector de apps), como las listas de Ajustes del Sistema.
- Abrir la ventana:
  - menú Pulse → Settings… (⌘,) lo da la escena;
  - desde el panel de la barra de menú, `@Environment(\.openSettings)`, precedido de `NSApp.activate(ignoringOtherApps: true)`.
  - **Riesgo**: con el icono del Dock oculto, la ventana de Settings puede abrirse detrás de otras. Probar ese caso expresamente.
- `navigator.settingsSection` pasa a ser un `@AppStorage` de la pestaña elegida, para que los enlaces profundos sigan funcionando.

### Panel de la barra de menú

Mismo ancho (300 pt). Se reordena en bloques con sentido propio:

```
MacBook Pro (14-inch, M6)
Power Adapter · 54 min until full

Charge                               78%
▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░
Health                            101.8%
▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓
────────────────────────────────────────
Battery
 Cycles                                6
 Temperature                     35.4 °C
 Charge Limit                        85%
────────────────────────────────────────
System
 Power                            17.8 W
 Charging with                    47.5 W
 CPU                             51.4 °C
 Fan                           2,498 rpm
 ▓▓░░░░░░░░░░░░░░░░░░
────────────────────────────────────────
Needs Attention                (si hay)
 [i] Claude Duet     1.4 cores, 12 min
 [i] Vorssaint       awake 2 h 36 min
────────────────────────────────────────
Open Pulse
Activity…
History…
────────────────────────────────────────
Battery Settings…
Settings…                            ⌘,
────────────────────────────────────────
Quit Pulse                           ⌘Q
```

- "Details" se divide en **Battery** y **System**. Fan y CPU van juntos en System.
- La fila Fan pierde las etiquetas de mínimo y máximo bajo la barra: van en el `.help` ("2,000–8,250 rpm").
- "Using Significant Energy" y "Preventing Sleep" se funden en **Needs Attention**, con la misma lista `AttentionItem` de Overview (máximo 4 filas). Cada fila abre su página.
- Se agrega "Activity…".
- Atajos visibles a la derecha en Settings y Quit.

### Menús y atajos

Menú **View**:

| Comando | Atajo |
|---|---|
| Overview | ⌘1 |
| Battery | ⌘2 |
| Energy | ⌘3 |
| Activity | ⌘4 |
| Sleep | ⌘5 |
| History | ⌘6 (se conserva ⌘Y) |
| — | |
| Refresh | ⌘R |
| Refresh iPhone/iPad | ⇧⌘R |
| Show/Hide Inspector | ⌥⌘I *(hoy lo usa Advanced Viewer: moverlo a ⌥⌘A)* |
| Advanced Viewer | ⌥⌘A |
| Battery Lifetime Data | ⌥⌘L |

## Componentes

Un archivo nuevo, `Sources/CitrusBattery/Components.swift`, con los bloques compartidos. Los actuales se sacan de `MacDetailView.swift`.

| Hoy | Propuesta |
|---|---|
| `Card` (GroupBox + título) | Se conserva solo para Overview y Energy. En Battery y Settings, `Form` + `Section`. |
| `MeterRow`, `MenuMeter`, barra de `FanRow` | `Gauge(value:in:)` con `.gaugeStyle(.accessoryLinearCapacity)` y `.tint`. Un solo `MeterRow` que lo envuelve, para ventana y panel. |
| `InfoRow` en `Grid` | `LabeledContent` dentro de `Form`. `InfoRow` queda como envoltorio que oculta la fila sin valor. |
| Estados vacíos escritos a mano (3 variantes) | `EmptyState(title:systemImage:message:)`. Por dentro usa `ContentUnavailableView`. |
| Cabecera + `Divider` por página | `.toolbar` |
| `AdviceBox` | Se conserva. En Needs Attention se usa como fila, sin fondo. |
| Colores `.green/.yellow/.red/.orange` repartidos | `enum Level { case good, warning, critical }` con su color, usado por salud, ventilador y eventos. |
| `String(format: "%.1f W")` repartido | Extensiones de formato en un solo lugar: `Watts`, `Cores`, `RPM`, `EnergyAmount`. Ya hay duplicados (`ThermalCard.rpm`, `FanRow.rpm`, `energyText`). |

## Fluidez

- Valores en vivo con `.contentTransition(.numericText())` y `.monospacedDigit()`, para que cambien sin saltar.
- `Gauge` y barras con `.animation(.snappy, value:)`.
- Cambio de rango: los gráficos animan el dominio (`.animation(.easeInOut(duration: 0.25), value: range)`), no se redibujan de golpe.
- Mientras carga una consulta, se mantiene el contenido anterior atenuado. Nunca un parpadeo a "vacío". `ProcessesView.reload` ya guarda el resultado anterior; falta en `ThermalCard`.
- La selección de la barra lateral y el estado del inspector se recuerdan con `@SceneStorage`.
- Respetar `accessibilityReduceMotion`: sin transiciones numéricas ni de dominio.

## Fases

Cada fase compila, pasa `swift test` y deja la app usable. Una fase por commit o PR.

| Fase | Qué | Archivos principales | Hecho cuando |
|---|---|---|---|
| 0 | Arreglar `--snapshot` de la ventana y agregar un `kind` por página, para comparar antes y después | `CitrusBatteryApp.swift` (`Snapshot`) | Sale una imagen completa de cada página |
| 1 | Subir el mínimo a macOS 14. `Components.swift`: `MeterRow` con `Gauge`, `EmptyState`, `Level`, formatos. Sin cambio de estructura | `MacDetailView.swift`, `MenuBar.swift`, `SleepView.swift`, `ProcessesView.swift`, `ThermalCard.swift` | Mismo contenido que antes; no quedan `Capsule` + `GeometryReader` para barras |
| 2 | Settings a ventana propia con 4 pestañas | `SettingsView.swift`, `ContentView.swift`, `CitrusBatteryApp.swift`, `AppCommands.swift`, `MenuBar.swift` | ⌘, abre la ventana; también desde el panel y con el Dock oculto; no hay Settings en la barra lateral |
| 3 | `TimeRange` único y controles en la barra de herramientas | `CitrusKit` (nuevo `TimeRange.swift` + pruebas), todas las páginas con gráfico | Cambiar el rango en una página lo cambia en las demás; no quedan cabeceras propias |
| 4 | Barra lateral nueva; This Mac se reparte en Battery y Energy (con `TimeSeriesStack`) | `ContentView.swift`, `MacDetailView.swift` → `BatteryView.swift`, `EnergyView.swift`; se borra `ThermalCard.swift` | Las rutas viejas siguen abriendo la página correcta; selección compartida en los 4 gráficos |
| 5 | Activity: `Table`, búsqueda, filtro de batería, inspector; retirar Energy by App | `ProcessesView.swift` → `ActivityView.swift`, `AppEnergyView.swift` | Ordenar por columna y buscar funcionan; el interruptor de alertas está en el inspector |
| 6 | `AttentionItem` + Overview | `CitrusKit` (nuevo + pruebas), `OverviewView.swift` | Overview cabe sin scroll en 1000×740; cada fila y mosaico navega |
| 7 | Panel de la barra de menú reordenado; menú View | `MenuBar.swift`, `AppCommands.swift` | Bloques Battery / System / Needs Attention; ⌘1–⌘6 |

Las fases 1 a 3 dan la mayor parte de la mejora percibida con el menor riesgo. De la 4 en adelante el cambio es estructural.

## Qué no cambiar

- La lógica de `CitrusKit` (lecturas, reglas, almacenamiento), salvo los tipos nuevos `TimeRange` y `AttentionItem`.
- El ícono de la barra de menú: lo dibuja el renderizador de macOS y ya coincide con el del sistema.
- Las tablas de History y Sleep, la ventana Advanced Viewer y la de Lifetime.
- Los nombres internos (`CitrusKit`, `CitrusBattery`), para poder seguir trayendo cambios del proyecto original.

## Riesgos

- **Divergencia con Citrus Battery.** `MacDetailView`, `ContentView`, `SettingsView` y `MenuBar` son archivos del proyecto original. Reestructurarlos hace que traer sus futuras mejoras sea manual. Las fases 4 a 7 son las que más divergen.
- **`ReadmeScreenshots.swift` y `scripts/test-app-launch.py`** abren páginas por nombre. Hay que actualizarlos junto con `SidebarItem`.
- **Ventana de Settings con el Dock oculto** (ver Settings).
- **Rendimiento de Energy**: cuatro gráficos con 7 días por hora son unos 670 puntos; con un mes, usar `bucket` de 6 horas.
- **Sin revisión visual previa.** Los tamaños y espaciados de este documento salen del código, no de capturas. La fase 0 existe para corregir eso.

## Decisiones abiertas

1. **¿Retirar Energy by App o solo moverla?** Depende de la comprobación descrita en Activity.
2. **¿Energy con cuatro gráficos apilados, o conservar la escala doble ventilador/temperatura?** Recomendación: apilados.
3. **¿Interfaz en español?** No está en esta propuesta. Si se quiere, conviene hacerlo después de la fase 7 con un String Catalog, cuando los textos ya no cambien.
