# Album Brawl

## Puesta en marcha
1. Pega tu Project URL y Publishable key en `js/supabase.js`.
2. Imagenes: cartas en `img/cartas/`; `reverso.webp`, `sobre.webp`, `creditos.webp` y `monedas.webp` en `img/ui/`.
3. Abre la carpeta en VS Code y usa **Live Server** (los modulos JS no cargan con doble clic).
4. Scripts SQL de `database/`: se pegan en Supabase > SQL Editor, **en orden y cada uno una sola vez**:
   **01, 02, 03, 04, 05, 07, 08, 09, 10, 11, 12, 13, 14, 15, 16 y 17**.
   - **09** = las 112 cartas (sin él, la tienda y los sobres solo sacan las 22 cartas del script 01: faltan épicas, míticas y legendarias).
     Se puede repetir sin problema; al final muestra una tabla de comprobación por rareza.
   - **10** y **11** = evento del día 30, álbum de 127 cartas y las 15 figuras de evento.
   - **12** = minijuegos con 20 oportunidades diarias por juego.
   - **13** = deja los 6 minijuegos actuales y sus premios (quita "¿Quién es?" y agrega los 4 nuevos). Va siempre después del 12.
   - **17** = duelos con tu pareja (Conecta 4, Memoria en pareja y Dados por turnos, con apuesta de monedas y créditos).
   - El 06 es opcional: solo si tus cartas estaban como .png y las pasaste a .webp (el 09 ya corrige la extensión solo).

## Nombre de las cartas:  NUMERO_CODIGO_nombre.webp   (ejemplo: 20_EC_piper.webp)
| Numeros | Codigo | Rareza |
|---|---|---|
| 1 | IN | inicial |
| 2-9 | EP | especial |
| 10-19 | SE | superespecial |
| 20-49 | EC | epico |
| 50-94 | MI | mitico |
| 95-109 | LE | legendario |
| 110-111 | UT | ultra |
| 112 | LM | tiempo limitado |
| 113-127 | CP | 15 figuras de EVENTO (hojas 14 y 15): se gana una por mes en el evento del día 30; no salen en sobres ni tienda |

El álbum tiene **15 hojas y 127 cartas**: hoja 1 (#1), hojas 2-13 (2-109), hoja 14 (110-118) y hoja 15 (119-127).

## Agregar cartas nuevas
1. Pon las imagenes en `img/cartas/`.
2. En la carpeta del proyecto ejecuta: `node herramientas/generar_sql_cartas.js`
3. Revisa `database/09_cartas_nuevas.sql` (nombres) y pegalo en Supabase > SQL Editor > Run.
   Se puede repetir las veces que quieras: lo que ya existe no se duplica.
Cada rareza empieza a salir en sobres y tienda en cuanto tenga al menos una carta.
Si algún nombre no sale bien (por ejemplo "Dinamike" por "Dynamike"), se corrige en `NOMBRES_ESPECIALES` dentro de `herramientas/generar_sql_cartas.js`.

## Minijuegos (scripts 12 y 13)
Están en **Inicio**. Cada juego tiene **20 oportunidades por día** (el día cambia a medianoche, hora de Lima), cada uno por separado.
- La oportunidad se gasta **al empezar**; si sales a mitad de la partida la pierdes.
- Premio en **monedas** según el puntaje (0-100): `monedas = floor(premio_máximo × puntaje / 100)`.
- El servidor cuenta las oportunidades y paga el premio: no se puede saltar el límite desde la página. Una partida terminada en menos de `min_seg` segundos no paga.
- Cada partida terminada suma a las misiones "Juega 3 / 8 minijuegos" (diarias) y "Juega 30" (semanal), y a 2 logros.

| Juego | Cómo se juega | Premio máx. |
|---|---|---|
| 🧠 Memoria | 6 parejas de cartas; menos intentos = más puntos (6 intentos = 100) | 20 |
| ⚡ Reflejos | 5 rondas; tocar cuando se pone verde (200 ms o menos = 100, 700 ms o más = 0, adelantarse = 0) | 12 |
| 🃏 Sigue la carta | Ver una carta, mirar cómo se mezclan 3 y tocar dónde quedó; 5 rondas cada vez más rápidas (20 pts c/u) | 15 |
| 🌈 Simón | Repetir secuencias de colores, hasta 8 rondas (12,5 pts por ronda completada) | 15 |
| 📦 Atrapa sobres | 20 segundos tocando sobres; cada bomba resta 2 (20 puntos o más = 100) | 15 |
| 🔢 Cálculo rápido | 8 operaciones, 8 segundos cada una (12,5 pts por acierto) | 15 |

- Se cambia sin tocar código en la tabla `configuracion`, clave `minijuegos` (límite diario, premio máximo y tiempo mínimo de cada juego). Ejemplo, Memoria a 25 monedas:
  `update public.configuracion set valor = jsonb_set(valor, '{juegos,memoria,max_monedas}', '25') where clave = 'minijuegos';`
- Para devolverte las oportunidades al probar: ver el último comando de `database/12_minijuegos.sql`.
- Cada juego es un archivo en `js/juegos/` (exporta `jugar(zona, ctx)` y devuelve `{ puntaje, texto }`). Para agregar uno: crear el archivo, sumarlo en `JUEGOS` y `ORDEN` de `js/juegos/juegos.js` y en la configuración de arriba.

## Evento del día 30
- Cada día 30 (hora de Lima; en febrero, el último día del mes) hay un evento de 24 horas. En **Inicio** aparece un contador
  "Próximamente: el evento comienza en...". Al llegar a 0 se abren **5 misiones** que se desbloquean una tras otra
  (cada una da monedas, créditos y/o sobres). Al reclamar la 5.ª se puede reclamar la **figura exclusiva**.
- La figura es la primera de la lista `evento_cartas` (113-127, una por mes = 15 meses) que el jugador todavía no tiene. Si ya tiene las 15, recibe `evento_repetido`.
- **Antes del día 30 la imagen de la figura que toca (113, 114, ...) tiene que estar cargada** (imagen en `img/cartas/` + `node herramientas/generar_sql_cartas.js` + SQL Run),
  si no el jugador verá "La figura de este evento aún no está lista".
- Las misiones se cambian en la tabla `evento_misiones_def` (columna `evento`: `sobre_abierto`, `carta_pegada`, ...). Los
  minijuegos ya llaman a `registrar_evento(uid, 'minijuego_jugado', 1)`, así que se puede poner una misión de evento con `evento = 'minijuego_jugado'`.

### Probar el evento sin esperar al día 30
Al final de `database/10_eventos_mensuales.sql` están los comandos de **modo prueba**: uno crea un evento que empieza en 2 minutos
(o ya mismo) y otro lo borra todo al terminar.

## Duelos con tu pareja (script 17)
Están en **Enamorado > Duelos** (hace falta estar vinculado). Son 3 juegos **por turnos** para dos, con apuesta opcional de monedas y créditos.
- **Conecta 4**: 7 columnas x 6 filas; gana quien junte 4 en línea. **Memoria en pareja**: 8 parejas de cartas del álbum; si aciertas sigues, gana quien junte más.
  **Dados**: tira y acumula, con un 1 pierdes lo del turno, "Guardar" lo asegura; gana quien llegue a 50.
- **Apuesta**: al retar se descuenta la apuesta del retador; al aceptar se descuenta la de la pareja. Gana quien se lleva **todo el pozo** (las dos apuestas).
  Empate: cada uno recupera la suya. Si rechaza, cancelas o no responde en 30 min, se devuelve.
- **Tiempo**: cada turno dura 3 minutos; si se acaba, gana el otro. También se puede **Rendirse**. El que empieza se sortea.
- Todo lo decide el servidor (la disposición secreta de la Memoria nunca llega a la página). La pantalla se actualiza sola cada 2-5 segundos.
- Se cambia en la tabla `configuracion`, clave `duelos`: `max_monedas`, `max_creditos`, `turno_seg`, `invitacion_min` y `meta_dados`.
- Los duelos no suman a las misiones de minijuegos ni a las del evento.
- Un duelo trabado se cierra devolviendo las apuestas con `select public.duelo_terminar(ID, null, 'empate');`.
