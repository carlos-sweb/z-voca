# Auditoría de rendimiento de z-voca

> Este documento conserva el análisis anterior a los cambios. Los fixes aplicados y las mediciones posteriores están en [FIXES.md](FIXES.md).

Fecha: 2026-10-11 (America/Santiago). Se revisaron las 69 funciones de strings/consulta exportadas por `src/root.zig`, el liberador `freeWords`, la constante `version` y el helper de escritura `printAnotherMessage`.

## Resultado y prioridades

Los primeros cambios deben eliminar recorridos cuadráticos. No hace falta reescribir las funciones que ya realizan una pasada sin heap. La biblioteca de producción permanece sin cambios de rendimiento: los tres cambios de prueba están en una copia temporal y en `proposals.patch` para revisión.

1. **P0 — `titleCase`:** calcular `isExtendedAscii(str)` una vez por llamada, fuera del bucle de palabras/separadores. En ASCII/Latin-1 válido la clasificación recorre n bytes en cada vuelta; con muchos segmentos el trabajo es cuadrático. Después, reducir los buffers por palabra.
2. **P0 — `countSubstrings`:** avanzar un cursor de bytes después de cada coincidencia no solapada, sin reconstruir posiciones UTF-16 desde el inicio. Validar equivalencia en entradas inválidas antes de integrar.
3. **P0 — `lastIndexOf`:** corregir el algoritmo en z-string. Hoy enumera todas las coincidencias y convierte cada prefijo a UTF-16. Buscar hacia atrás y convertir una sola posición; el prototipo solo acelera el caso `position == null` y conserva el resto.
4. **P0 — `replaceAll` con `$`:** no convertir posiciones de todos los matches a UTF-16, no copiar texto/grupos que solo se usan para generar la salida y no volver a buscar el texto del match. El adaptador de z-string es donde debe corregirse.
5. **P1 — `words` y cinco funciones Case:** reducir compilaciones repetidas y copias. Preferir un iterador compartido que reconozca las dos reglas ASCII fijas. Alternativa inicial: compilar una vez ambos patrones por llamada, usando slices prestados entre pasos. Conservar exactamente acrónimos, dígitos, separadores y comportamiento no ASCII.
6. **P1/P2:** eliminar buffers temporales en reverse/reverseGrapheme y mejorar rutas comunes de búsqueda. Después, asignación exacta/reserva en transformaciones simples. Las APIs de vistas prestadas serían adiciones opcionales, nunca un cambio silencioso del contrato actual.

## Método y límites

- Zig **0.17.0**, `ReleaseFast`, target nativo x86_64-linux. CPU: **Intel Core i3-10100F**, 8 CPUs lógicas. z-string 0.5.0 y módulo regex efectivo z-regex 0.9.1, conforme al build migrado.
- **75 casos × 3 entradas × 3 tamaños = 675 mediciones**. Incluye 69 funciones, `version` y cinco variantes: last con N=8, replace/replaceAll con capturas, words con patrón custom y split con separador vacío. `freeWords` se ejecuta al liberar resultados de cada operación que devuelve strings.
- Patrones repetidos: ASCII `aBirdXMLHttp cat dog 123 <b>&amp;</b> `; Unicode `aCafé😀 man\u{0303}ana <b>日本</b> `; denso `aaaaaaaaaaaaaaaa`. Se repiten patrones enteros para no cortar UTF-8. Tamaños nominales 64, 1024 y 8192; CSV registra bytes reales (p. ej., ASCII 76/1026/8208).
- Calentamiento, lote adaptativo de 1–128 llamadas y **mediana de cinco lotes**. Reloj `std.Io.Clock.awake`. Entrada creada en runtime; llamada noinline y checksum observable para evitar eliminación del trabajo. Incluye liberación de resultados, sin crear fixtures ni escribir CSV dentro del intervalo cronometrado.
- Tiempo con `std.heap.smp_allocator`. Asignaciones contadas en una llamada separada con un wrapper del mismo allocator; mide solo solicitudes que pasan por él. `requested_bytes` suma tamaños de alloc exitosos, excluye resize/remap. `peak_live_bytes` es máximo de memoria solicitada viva: **no RSS ni tamaño físico reservado por el allocator**. `resize_remap_attempts` cuenta intentos, incluso fallidos.
- Las cifras dependen del hardware, el allocator, las entradas y la carga del sistema. No se fijó frecuencia/afinidad ni se midieron percentiles de servicio. Medidas nanosegundo de O(1) son dominadas por el harness. No cubre todas las posiciones, límites, errores, precisiones o patrones regex posibles. La complejidad se obtiene de inspección del código; el regex general no tiene un coste universal O(n).
- Las fixtures válidas no verifican equivalencia completa en UTF-8 malformado, búsquedas dentro de pares surrogate, patrones vacíos o todos los casos de regex. Para `tr` se midió un mapa pequeño de 3 caracteres; para formato `%s %d %.2f`; para extracción índice 0 o rango inicial de 8 unidades; para truncate/prune longitud 32. No extrapolar esas ramas al peor caso.

## Mediciones que justifican actuar

| Caso, ~8 KiB | Base | Prototipo | Observación |
|---|---:|---:|---|
| titleCase, ASCII con muchos segmentos | 193,171 ms | 0,532 ms | Clasificación fuera del bucle; ~363× en esta fixture. |
| countSubstrings, coincidencias densas | 949,707 ms | 0,068 ms | Cursor de bytes; ~14.000× en esta fixture. |
| lastIndexOf, coincidencias densas, position null | 241,208 ms | 0,055 ms | Búsqueda inversa + una conversión; ~4.377×. |
| replaceAll con capturas, coincidencias densas | 237,002 ms | No prototipado | 65.722 allocs; pico solicitado ~3,68 MiB. |
| words, ASCII con muchos segmentos | 9,030 ms | No prototipado | 173.512 allocs; el motor y las copias dominan. |

Las entradas ASCII de 1026 y 8208 bytes crecen exactamente 8×; titleCase crece ~64× y countSubstrings ~64×. lastIndexOf y replaceAll con capturas también se acercan al crecimiento cuadrático. En contraste, titleCase con un único bloque denso no mejora: 0,200 ms base frente a 0,223 ms prototipo; no se promete acelerar todas las entradas.

Los **479/479 tests existentes pasan** con los tres prototipos en Debug. Esto respalda las rutas cubiertas por la suite, pero no basta para integrar los cambios sin tests diferenciales y de bordes. Los CSV de ambos ejecutables se conservan por separado; no mezclar los tiempos de prototipos con la base.

## Revisión de cada función

`n`: bytes de entrada; `m`: número de coincidencias. Los tiempos son microsegundos por llamada para las fixtures grandes; columnas ASCII/Unicode/denso usan sus respectivos tamaños reales. `allocs` se refiere a la fixture ASCII grande. Las prioridades expresan propuesta, no cambios implementados.

| Función | ASCII µs | Unicode µs | Denso µs | allocs ASCII | Coste y evaluación | Propuesta |
|---|---:|---:|---:|---:|---|---|
| `camelCase` | 8930.967 | 6815.191 | 1131.335 | 173518 | Separación regex + O(n) de copia | P1: tokenizar sin copias internas; evitar recompilar el patrón por pieza; reservar salida. |
| `capitalize` | 6.332 | 6.313 | 6.308 | 7 | O(n), salida de n bytes | P2: una asignación exacta; transformar el buffer sin ArrayList incremental. |
| `decapitalize` | 0.117 | 0.116 | 0.116 | 2 | O(n), salida de n bytes | P2: una asignación exacta; transformar el buffer sin ArrayList incremental. |
| `kebabCase` | 8812.980 | 7126.173 | 1120.406 | 173520 | Separación regex + O(n) de copia | P1: tokenizar sin copias internas; evitar recompilar el patrón por pieza; reservar salida. |
| `lowerCase` | 8821.589 | 6744.252 | 1088.335 | 173520 | Separación regex + O(n) de copia | P1: tokenizar sin copias internas; evitar recompilar el patrón por pieza; reservar salida. |
| `snakeCase` | 8879.976 | 6912.885 | 1088.814 | 173520 | Separación regex + O(n) de copia | P1: tokenizar sin copias internas; evitar recompilar el patrón por pieza; reservar salida. |
| `swapCase` | 9.761 | 10.318 | 6.419 | 7 | O(n), salida de n bytes | P2: una asignación exacta; transformar el buffer sin ArrayList incremental. |
| `titleCase` | 193171.059 | 495.960 | 200.436 | 11671 | O(n²) en ASCII/Latin-1 con muchos segmentos; O(n) si la clasificación falla pronto | P0: sacar isExtendedAscii del bucle. P2: evitar strings temporales por palabra. |
| `upperCase` | 8765.181 | 10072.609 | 1254.720 | 173520 | Separación regex + O(n) de copia | P1: tokenizar sin copias internas; evitar recompilar el patrón por pieza; reservar salida. |
| `charAt` | 0.022 | 0.022 | 0.022 | 1 | O(prefijo hasta índice); O(1) en índice 0 | Mantener; ya evita contar toda la entrada. El coste crece con el índice. |
| `first` | 0.027 | 0.027 | 0.027 | 1 | O(prefijo solicitado + salida) | Mantener; null/1 ya recorre un único codepoint. |
| `last` | 0.029 | 0.029 | 0.029 | 1 | O(1) con null; O(n) con longitud explícita | P2: escanear desde el final para longitud explícita pequeña; preservar UTF-8 inválido. |
| `codePointAt` | 0.014 | 0.014 | 0.014 | 0 | O(prefijo hasta índice); O(1) en índice 0 | Mantener; ya evita contar toda la entrada. El coste crece con el índice. |
| `slice` | 55.131 | 43.769 | 55.082 | 1 | O(n + salida), varios recorridos UTF-16 | P1 en z-string: resolver ambos límites en un recorrido; evitar contar n si límites positivos acotados. |
| `substr` | 115.964 | 91.551 | 116.007 | 1 | O(n + salida), cuenta n y vuelve a delegar en slice | P1: normalización compartida con z-string para eliminar el recorrido adicional. |
| `substring` | 55.404 | 42.036 | 53.229 | 1 | O(n + salida), varios recorridos UTF-16 | P1 en z-string: resolver ambos límites en un recorrido; evitar contar n si límites positivos acotados. |
| `truncate` | 0.208 | 0.144 | 0.183 | 1 | O(prefijo conservado + salida) | Mantener contrato de bytes; optimizar boundary solo si un perfil lo justifica. |
| `prune` | 0.066 | 0.047 | 4.123 | 1 | O(n + salida) en peor caso | P2: parar cuando ya no cabe otra palabra; hoy continúa hasta el final. |
| `graphemeAt` | 0.047 | 0.041 | 0.040 | 1 | O(prefijo hasta posición + salida) | Mantener; puede recorrer una secuencia larga de marcas para el primer grafema. |
| `indexOf` | 56.964 | 43.508 | 55.075 | 0 | O(n + búsqueda + prefijo), aunque coincida al inicio | P1 en z-string: quitar lengthUtf16 incondicional y convertir solo la posición requerida. |
| `lastIndexOf` | 19330.036 | 27012.513 | 241207.823 | 0 | O(n·m) por reconvertir cada coincidencia; O(n²) cuando m≈n | P0 en z-string: búsqueda inversa + una conversión UTF-16; respetar position y solapamientos. |
| `search` | 1.137 | 1.136 | 6.363 | 25 | Compilación regex + búsqueda + conversión de posición | P1: patrón compilado reutilizable con propiedad explícita; no caché global implícita. |
| `count` | 53.041 | 40.919 | 54.938 | 0 | O(n), sin heap | Mantener; mejora ASCII/SIMD solo tras perfilar z-string. |
| `countSubstrings` | 74734.143 | 106597.057 | 949706.957 | 0 | O(n·m), O(n²) con coincidencias densas | P0: cursor de bytes monotónico, sin ida y vuelta a UTF-16 por coincidencia. |
| `countWords` | 121.640 | 115.034 | 19.102 | 2225 | Regex + materialización de todos los fragmentos | P1: contar intervalos sin copiar strings; ruta por defecto con semántica exacta de \s+. |
| `countWhere` | 57.302 | 42.378 | 54.959 | 0 | O(n·coste del predicado), sin heap | Mantener; variante comptime solo si se justifica eliminar llamadas indirectas. |
| `countGraphemes` | 147.442 | 108.077 | 169.008 | 0 | O(n), sin heap | Mantener; examina la cabeza del siguiente grafema dos veces, mejora menor. |
| `isAlpha` | 0.007 | 0.005 | 4.364 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isAlphaDigit` | 0.009 | 0.005 | 4.498 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isBlank` | 0.003 | 0.003 | 0.003 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isDigit` | 0.003 | 0.003 | 0.003 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isEmpty` | 0.003 | 0.003 | 0.003 | 0 | O(1), sin heap | Mantener; están cerca del coste del harness, no usar estos ns para comparar algoritmos. |
| `isLowerCase` | 0.004 | 0.004 | 5.194 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isUpperCase` | 0.003 | 0.003 | 0.003 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isNumeric` | 0.005 | 0.005 | 0.005 | 0 | O(n) peor caso, salida temprana, sin heap | Mantener; los tiempos con rechazo temprano no representan un recorrido completo. |
| `isString` | 0.002 | 0.002 | 0.002 | 0 | O(1), sin heap | Mantener; están cerca del coste del harness, no usar estos ns para comparar algoritmos. |
| `matches` | 1.274 | 1.297 | 5.569 | 29 | Compilación + búsqueda + copia de match y array de grupos | P1 en z-string: usar test/find y devolver bool sin extraer ni copiar capturas. |
| `endsWith` | 174.726 | 129.557 | 170.143 | 0 | O(n + patrón), varios recorridos UTF-16 | P1 en z-string: comparar sufijo directamente cuando endPosition es null; preservar límites Unicode. |
| `includes` | 55.031 | 42.305 | 56.983 | 0 | Delega en indexOf; convierte índice que luego descarta | P1 en z-string: buscar bytes desde posición normalizada y devolver bool directamente. |
| `startsWith` | 60.920 | 46.845 | 63.721 | 0 | O(n) incluso para position null/0 | P1 en z-string: comparar prefijo directamente en position null/0, sin contar la cadena completa. |
| `escapeHtml` | 11.161 | 11.262 | 10.608 | 7 | O(n + salida), crecimiento incremental | P2: copiar bloques sin escapes; reserva inicial; exact-size en dos pasadas si compensa. |
| `escapeRegExp` | 12.710 | 11.159 | 10.331 | 7 | O(n + salida), crecimiento incremental | P2: copiar bloques sin escapes; reserva inicial; exact-size en dos pasadas si compensa. |
| `unescapeHtml` | 4.253 | 4.410 | 4.605 | 8 | O(n + salida), lista fija de entidades | P2: reservar n, copiar bloques ordinarios; no necesita motor regex. |
| `stripBom` | 0.095 | 0.095 | 0.095 | 1 | O(salida), detección O(1) | Mantener; una copia es necesaria por contrato de memoria propia. |
| `stripTags` | 58.331 | 83.168 | 8.688 | 488 | Compilación regex fijo + todos los matches + salida | P1: ruta sin < que solo copie; patrón reutilizable; estudiar scanner equivalente para <[^>]*>. |
| `chars` | 263.500 | 190.670 | 271.308 | 8217 | O(n), una asignación por codepoint + array | P2: reservar array; vistas prestadas como API adicional opcional. Mantener propiedad actual. |
| `codePoints` | 76.648 | 57.878 | 72.428 | 9 | O(n), un array que crece | P2: reservar capacidad, equilibrando peor caso ASCII frente a memoria desperdiciada en Unicode. |
| `split` | 26.491 | 20.769 | 6.096 | 1088 | O(búsqueda + salida), una asignación por fragmento | Mantener ruta literal; si limit pequeño, comprobar salida temprana. Vacío produce una asignación por carácter. |
| `words` | 9030.351 | 6929.590 | 1097.464 | 173512 | Default: dos niveles regex, compilación por pieza y copias duplicadas | P1 compartido con Case: iterador de límites con slices prestados; copiar solo el resultado público. Con patrón custom, filtrar sin dupe adicional. |
| `graphemes` | 339.962 | 247.082 | 339.270 | 8217 | O(n), una asignación por grafema + array | P2: capacidad inicial; vistas opcionales para consumidores internos, sin cambiar el resultado público. |
| `insert` | 0.198 | 0.199 | 0.199 | 2 | O(recorrido de borrado + salida) | P2: asignación exacta y tres memcpy; insert no necesita recorrido Unicode. |
| `splice` | 0.121 | 0.122 | 0.121 | 2 | O(recorrido de borrado + salida) | P2: asignación exacta y tres memcpy; insert no necesita recorrido Unicode. |
| `reverse` | 120.966 | 88.003 | 116.581 | 16 | O(n), tabla temporal de slices O(codepoints) | P1: recorrer hacia delante y escribir cada unidad desde el final en buffer de n bytes. |
| `repeat` | 0.227 | 0.223 | 0.218 | 1 | O(salida), una asignación exacta | Mantener; duplicación exponencial solo si se repiten mucho strings muy cortos. |
| `pad` | 54.701 | 44.700 | 54.033 | 4 | O(n + padding), dos buffers intermedios + salida | P2: generar ambos lados directamente en la asignación final. |
| `padLeft` | 55.261 | 45.463 | 56.716 | 1 | O(n + padding), una asignación exacta | Mantener; optimizar conteo UTF-16 en z-string si aparece en perfiles. |
| `padRight` | 58.102 | 46.858 | 55.168 | 1 | O(n + padding), una asignación exacta | Mantener; optimizar conteo UTF-16 en z-string si aparece en perfiles. |
| `replace` | 1.470 | 1.414 | 5.379 | 27 | Regex; con $ recompila y vuelve a buscar | P1: una compilación y un Match con offsets/capturas prestados para construir la salida. |
| `replaceAll` | 119.302 | 98.409 | 5.238 | 1767 | Regex + salida; con $ O(n·m) en adaptador matchAll | P0 para capturas: offsets de bytes, sin byteIndexToUtf16 por match ni copias de capturas. P1: emitir reemplazo directamente. |
| `trim` | 0.124 | 0.120 | 0.113 | 1 | O(bordes + salida), una asignación | Mantener; el coste de copiar la salida es parte del contrato de propiedad. |
| `trimLeft` | 0.108 | 0.105 | 0.104 | 1 | O(bordes + salida), una asignación | Mantener; el coste de copiar la salida es parte del contrato de propiedad. |
| `trimRight` | 0.113 | 0.112 | 0.104 | 1 | O(bordes + salida), una asignación | Mantener; el coste de copiar la salida es parte del contrato de propiedad. |
| `latinise` | 124.618 | 93.733 | 124.572 | 7 | O(codepoints·log tabla + salida) | P2: ruta ASCII que evite búsqueda binaria por carácter; reservar salida. |
| `slugify` | 136.583 | 111.857 | 136.997 | 15 | Transliteración + segundo recorrido + buffer temporal | P2: emitir transliteración y slug en un recorrido, manteniendo el mapa compartido. |
| `tr` | 115.580 | 79.391 | 85.953 | 9 | O(codepoints·tamaño de from + salida) | P1 para mapas grandes: lookup preconstruido; tabla ASCII de 256 posiciones y mapa Unicode. No penalizar mapas pequeños. |
| `wordWrap` | 12.161 | 8.655 | 2.148 | 15 | O(n + salida), tabla temporal de palabras | P2: emitir mientras tokeniza, sin materializar la tabla de slices. |
| `reverseGrapheme` | 195.159 | 150.680 | 193.651 | 16 | O(n), tabla de offsets + salida | P1: recorrer grafemas hacia delante y escribirlos desde el final en buffer de n bytes. |
| `sprintf` | 0.291 | 0.299 | 0.291 | 5 | O(formato + args + salida + conversión numérica) | P2: argumentos en stack con longitud comptime; menos temporales; vprintf usa el mismo núcleo. |
| `vprintf` | 0.292 | 0.293 | 0.291 | 5 | O(formato + args + salida + conversión numérica) | P2: argumentos en stack con longitud comptime; menos temporales; vprintf usa el mismo núcleo. |

### Helpers y constante

- `freeWords`: O(número de fragmentos), sin asignaciones nuevas; una liberación por fragmento y otra para el array. Sus costes están incluidos en las operaciones que producen esos resultados. Reducir el número de asignaciones aguas arriba; no cambiar el liberador por microoptimización.
- `version`: constante estática, O(1), sin asignaciones. El caso del benchmark lee su longitud; no aporta información de rendimiento útil.
- `printAnotherMessage`: helper del esqueleto de Zig que escribe texto fijo en un `Io.Writer`; coste dominado por el writer/destino. No está cronometrado porque no es una operación de strings y el coste depende del sink.

## Orden de implementación y validación propuesto

1. Integrar el hoisting de titleCase: cambio pequeño, sin modificar su regla de clasificación. Repetir la suite y benchmark ASCII/Latin-1/Unicode, bloques largos y muchas palabras.
2. Integrar countSubstrings con cursor monotónico tras validar resultados frente a la versión anterior: ASCII, emoji, UTF-8 malformado, substring vacío, substring mayor y coincidencias solapadas.
3. Resolver lastIndexOf y las rutas comunes startsWith/endsWith/includes **en z-string**, con actualización de dependencia posterior. Validar posición null/negativa/fin, coincidencias solapadas y traducción UTF-16. No copiar el núcleo de búsqueda en varias categorías de z-voca.
4. Resolver extracción/matchAll/replace en z-string: patrones compilados con propiedad explícita, resultados con offsets de bytes y capturas prestadas, liberación clara. Diferenciales con lookarounds, matches de ancho cero, capturas opcionales y `$`.
5. Cambiar el separador por defecto compartido en util; hacer diferenciales contra el algoritmo anterior y medir tanto strings cortos como muchas palabras. Evitar optimizar solo el caso grande a costa de entradas comunes cortas.
6. Revisar reverse/reverseGrapheme, countWords, tr y reservas. El beneficio esperado es memoria y constantes, no eliminar un orden cuadrático. Cada parche debe reportar tiempo, allocs y pico solicitado antes/después.

Objetivo de aceptación: eliminar las pendientes cuadráticas en las fixtures afectadas; conservar resultados y propiedad de memoria; no fijar un speedup universal a partir de un microbenchmark.

## Hallazgos adyacentes que afectan las mejoras

Algunos temporales tienen simultáneamente `errdefer ...deinit` y `defer ...deinit` (reverse, tr, wordWrap y helpers de formato). En una salida con error se ejecutarían ambos. Antes de refactorizar asignaciones debe revisarse ese manejo y probarse OutOfMemory. El benchmark de éxito no ejercita esos caminos.

Los comentarios de first/last todavía describen un conteo completo dentro de charAt, pero el z-string 0.5.0 fijado ya no lo hace. La auditoría usa el código efectivo, no esa descripción antigua.

## Reproducción y artefactos

Desde la raíz del proyecto:

```bash
ZIG_GLOBAL_CACHE_DIR=/tmp/z-voca-zig17-cache zig build --build-file benchmarks/build.zig -Doptimize=ReleaseFast > /tmp/z-voca-perf.stdout 2> /tmp/z-voca-perf.csv
```

El CSV se escribe en stderr usando `std.debug.print`; mantener stdout separado y revisar el exit code antes de consumirlo. Los mensajes de error de compilación también irían a stderr. El build del benchmark es independiente del build de producción y depende del paquete de la carpeta superior.

- [Código del benchmark](performance.zig)
- [Mediciones base, 675 filas](results.csv)
- [Mediciones de prototipos, 27 filas](results-prototype.csv)
- [Parche de los tres prototipos](proposals.patch): aplicar en una copia temporal del proyecto, nunca automáticamente sobre producción. Para comparar esos tres casos se filtró el bucle de ops del benchmark a titleCase/countSubstrings/lastIndexOf; las demás condiciones se mantuvieron.

Fuentes del análisis: archivos de `src/` y el código fijado de z-string/z-regex en `zig-pkg/`. Las mejoras del motor se proponen para su dependencia correspondiente; no se atribuyen por defecto a Zig 0.17 ni se asume que una versión distinta tenga los mismos costes.
