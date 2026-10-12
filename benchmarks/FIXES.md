# Informe de fixes de rendimiento

Fecha: 2026-10-11, America/Santiago. Zig 0.17.0. Este informe registra los fixes aplicados y su validación antes de la publicación de z-voca 0.1.0.

## Resultado

Se eliminaron los recorridos repetidos que causaban crecimiento cuadrático en titleCase, countSubstrings y lastIndexOf para las entradas cubiertas por sus rutas rápidas. replaceAll ahora utiliza offsets reales de bytes y capturas prestadas. Las conversiones Case dejaron de compilar regex para separar palabras y generan una única asignación para el resultado final.

**Validación: 490/490 tests pasan en Debug y ReleaseSafe.** Son los 479 tests originales más 11 bloques de regresión/diferenciales y fallos de asignación. El ejecutable de ejemplo también funciona; zig fmt --check y git diff --check pasan.

## Cambios aplicados

- **titleCase:** la clasificación Latin-1/Unicode de la entrada se realiza una vez, fuera del bucle. La capitalización y los separadores mantienen su contrato.
- **countSubstrings:** valida UTF-8 y avanza por bytes tras cada match no solapado. Deja de calcular longitud/índices UTF-16 para cada aparición. Para UTF-8 inválido conserva la ruta de compatibilidad anterior.
- **lastIndexOf:** búsqueda inversa de bytes con una conversión final a UTF-16; contempla límites position explícitos, solapamientos, posiciones negativas, vacíos y Unicode. Vacíos/UTF-8 inválido delegan en z-string.
- **Case y words por defecto:** WordIterator compartido reproduce separadores ASCII y límites camelCase/acrónimos. Las conversiones consumen slices prestados y reservan exactamente la salida; words duplica cada palabra una vez porque su resultado sigue siendo propio.
- **capitalize/decapitalize/swapCase:** buffer del tamaño exacto de entrada y transformación directa; eliminan crecimientos intermedios de ArrayList.
- **replace/replaceAll:** adapter compartido sobre las APIs públicas Regex.execAt/iterator, Scratch y MatchSlots del z-regex fijado. Compila una vez por llamada; no materializa todos los matches, no copia capturas, no construye un string temporal por reemplazo y no reconvierte cada prefijo a UTF-16. Slots habituales en stack y heap solo para patrones con muchas capturas.
- **countWords/words con patrón custom:** cuentan intervalos o copian únicamente los fragmentos públicos no vacíos; no materializan todos los matches. La interpretación del patrón como separador se mantiene.
- **matches:** evita la copia del match y el array de 15 grupos del adaptador antiguo. Se usa búsqueda de subcadena, no test_ del motor, porque este último exige match de toda la entrada.
- **startsWith/endsWith/includes:** rutas comunes sin índices personalizados evitan normalizaciones/conversiones innecesarias; los caminos UTF-16 especiales siguen delegando. endsWith/includes validan UTF-8 antes de comparar por bytes.
- **stripTags:** ruta directa cuando no hay `<`; en el resto, reemplazo streaming del mismo patrón, sin añadir un parser HTML ni cambiar allowed.
- **reverse/reverseGrapheme:** una asignación exacta de n bytes; recorrido hacia delante con el decodificador existente y escritura desde el final. Elimina las tablas de slices/offsets y conserva cómo se agrupan bytes inválidos.
- **insert/splice:** suma comprobada de tamaños, una asignación y copias directas de prefijo/reemplazo/sufijo.
- **sprintf/vprintf:** argumentos del tuple en array de stack con longitud conocida en compilación; elimina heap para construirlos. Las conversiones numéricas siguen usando el mismo núcleo.
- **Memoria en errores:** corregidos defer/errdefer duplicados en tr, wordWrap y temporales de formato; reverse ya no tiene ese temporal. chars/graphemes liberan el fragmento si falla insertarlo en el array. Se propaga OutOfMemory desde las nuevas rutas regex en lugar de presentarlo como ausencia de coincidencia.

No se han editado los paquetes de zig-pkg ni repositorios externos. El build da acceso al módulo zregex ya fijado para el adapter interno; la API pública de z-voca conserva las mismas firmas y propiedad de resultados. Las nuevas reglas compartidas están en util y el adapter en regex_util, evitando repetir esos algoritmos por categoría.

## Comparación medida

Mismo benchmark de la auditoría: ReleaseFast, Intel Core i3-10100F, allocator smp, entradas creadas en runtime, mediana de cinco lotes, incluye liberar la salida. Cada CSV contiene **675 filas**: 75 casos, tres fixtures y tres tamaños. La comparación siguiente usa unos 8 KiB (bytes reales en CSV). Tiempo en microsegundos por llamada; allocs son llamadas exitosas al allocator en una ejecución aparte. No son operaciones por segundo de un servicio ni cifras de RSS.

| Función / fixture | Antes µs | Después µs | Relación antes/después | Asignaciones antes → después |
|---|---:|---:|---:|---:|
| `titleCase` / ascii | 193171.059 | 520.174 | 371.4× | 11671 → 11671 |
| `countSubstrings` / dense | 949706.957 | 76.844 | 12358.9× | 0 → 0 |
| `lastIndexOf` / dense | 241207.823 | 60.443 | 3990.7× | 0 → 0 |
| `replaceAllCaptures` / dense | 237002.158 | 802.380 | 295.4× | 65722 → 34 |
| `camelCase` / ascii | 8930.967 | 24.997 | 357.3× | 173518 → 1 |
| `words` / ascii | 9030.351 | 65.605 | 137.6× | 173512 → 2169 |
| `countWords` / ascii | 121.640 | 52.741 | 2.3× | 2225 → 48 |
| `reverse` / ascii | 120.966 | 60.263 | 2.0× | 16 → 1 |
| `reverseGrapheme` / ascii | 195.159 | 160.499 | 1.2× | 16 → 1 |
| `startsWith` / ascii | 60.920 | 0.003 | 20306.7× | 0 → 0 |
| `endsWith` / ascii | 174.726 | 0.111 | 1574.1× | 0 → 0 |
| `sprintf` / ascii | 0.291 | 0.244 | 1.2× | 5 → 3 |

Los factores grandes se explican por eliminar recorridos repetidos y regex por palabra. Dependen de la fixture y no son una garantía universal. Para resultados muy cortos, especialmente booleanos, el coste del harness y el ruido importan más que el factor calculado. La pasada de clasificación titleCase sigue siendo necesaria, y con una sola palabra larga su mejora puede ser pequeña o inexistente.

- `reverse` / ascii: pico de memoria solicitada viva **209,946 → 8,208 bytes**.
- `reverseGrapheme` / ascii: pico de memoria solicitada viva **96,186 → 8,208 bytes**.
- `replaceAllCaptures` / dense: pico de memoria solicitada viva **3,861,564 → 32,993 bytes**.
- `words` / ascii: pico de memoria solicitada viva **213,291 → 67,453 bytes**.

## Pruebas y correcciones de comportamiento

- Diferenciales lastIndexOf contra la versión anterior: índices UTF-16, posiciones dentro de pares de surrogate, solapamientos, posiciones negativas/fuera de rango, needles vacíos y bytes malformados.
- Diferenciales countSubstrings: ASCII denso, emoji, caracteres multibyte, ausencia de match, vacíos y entradas malformadas en la ruta de compatibilidad.
- WordIterator: 160 entradas generadas con acrónimos, dígitos, separadores, Unicode, NUL y bytes malformados, comparadas con el separador regex anterior.
- Reemplazo literal: matriz con patrones normales/inválidos, lookarounds, match vacío, anclas, Unicode y bytes malformados, tanto primer match como todos.
- Capturas: grupos opcionales, grupos ausentes, `$0`, `$&`, `$$`, lookbehind contextual, ancho cero y patrón de 36 grupos que ejercita slots en heap.
- countWords/words custom: diferenciales con splitRegex del z-string fijado, incluyendo separadores con capturas y ancho cero.
- Fallos de asignación en Case, words, transformaciones, formateo y las nuevas rutas regex. La inyección de fallos regex deshabilita resize en el allocator de respaldo para que sus índices sean deterministas; se usa el mismo criterio que los tests de z-regex.

Se corrigió un fallo funcional de la ruta antigua de replaceAll con capturas: buscaba otra vez el texto del match desde last_end, en vez de usar su posición real. En `replaceAll("aaa", "(?<=a)(a)", "$1!")` el resultado correcto es `aa!a!`; ahora se reemplazan las ocurrencias que realmente cumplen el lookbehind. También se confirmó y corrigió la doble liberación de temporales de formato ante OutOfMemory.

## Límites y trabajo posterior

- Las rutas de compatibilidad para UTF-8 inválido conservan los costes de z-string; la eliminación del crecimiento cuadrático de búsqueda corresponde a UTF-8 válido.
- No se cambiaron las convenciones heredadas: replaceAll con search vacío sigue su rama propia; el iterador de findAll no produce match que empiece al final; los grupos ausentes `$1`–`$9` se expanden a vacío, como el adaptador anterior. Estas convenciones no equivalen necesariamente a todas las variantes de JavaScript.
- Cada llamada regex aún compila su patrón. No se añadió caché global ni una API pública de patrones compilados. Patrones arbitrarios conservan los límites y complejidad del motor.
- Las propuestas menores de la auditoría que quedan pendientes: mapas grandes de tr, last con N explícito, recorridos adicionales de slice/substr/substring/indexOf en z-string, los buffers de pad/wordWrap/slugify y reservas o procesamiento por bloques de escapes. Estas requieren medición específica antes de cambios adicionales; no son fallos pendientes de la migración.
- No se modifican Unicode/case mapping, semántica de longitudes ni propiedad de memoria para acelerar funciones. Los resultados continúan requiriendo su liberación habitual.

## Artefactos y reproducción

- [Auditoría anterior](PERFORMANCE.md).
- [CSV base](results.csv) y [CSV posterior](results-fixed.csv), conservados por separado.
- [Benchmark](performance.zig), con las mismas fixtures y configuración antes/después.

```bash
ZIG_GLOBAL_CACHE_DIR=/tmp/z-voca-zig17-cache zig build test --summary all
ZIG_GLOBAL_CACHE_DIR=/tmp/z-voca-zig17-cache zig build test -Doptimize=ReleaseSafe --summary all
ZIG_GLOBAL_CACHE_DIR=/tmp/z-voca-zig17-cache zig build --build-file benchmarks/build.zig -Doptimize=ReleaseFast > /tmp/z-voca-perf.stdout 2> /tmp/z-voca-perf.csv
```

Los tiempos se escriben a stderr; revisar el exit code antes de leerlo como CSV. Las medidas son de una ejecución en este equipo, sin fijar frecuencia/afinidad. Se repitió el benchmark completo tras las comprobaciones; no se afirma que todos los tamaños o cargas tengan el mismo speedup.

## Datos de toda la API

La tabla conserva los 75 casos del benchmark, incluidos version y variantes. Tiempos en µs para ASCII grande; son muestras de la rama y parámetros del harness, no límites universales. freeWords queda incluido al liberar cada resultado de words/chars/split/graphemes. printAnotherMessage no se mide porque depende del destino de Io.Writer.

| Caso | Antes µs | Después µs | allocs antes | allocs después |
|---|---:|---:|---:|---:|
| `camelCase` | 8930.967 | 24.997 | 173518 | 1 |
| `capitalize` | 6.332 | 3.950 | 7 | 1 |
| `decapitalize` | 0.117 | 0.097 | 2 | 1 |
| `kebabCase` | 8812.980 | 30.670 | 173520 | 1 |
| `lowerCase` | 8821.589 | 30.556 | 173520 | 1 |
| `snakeCase` | 8879.976 | 31.104 | 173520 | 1 |
| `swapCase` | 9.761 | 5.708 | 7 | 1 |
| `titleCase` | 193171.059 | 520.174 | 11671 | 11671 |
| `upperCase` | 8765.181 | 29.917 | 173520 | 1 |
| `charAt` | 0.022 | 0.022 | 1 | 1 |
| `first` | 0.027 | 0.027 | 1 | 1 |
| `last` | 0.029 | 0.029 | 1 | 1 |
| `codePointAt` | 0.014 | 0.015 | 0 | 0 |
| `slice` | 55.131 | 56.929 | 1 | 1 |
| `substr` | 115.964 | 119.865 | 1 | 1 |
| `substring` | 55.404 | 55.424 | 1 | 1 |
| `truncate` | 0.208 | 0.188 | 1 | 1 |
| `prune` | 0.066 | 0.047 | 1 | 1 |
| `graphemeAt` | 0.047 | 0.040 | 1 | 1 |
| `indexOf` | 56.964 | 56.827 | 0 | 0 |
| `lastIndexOf` | 19330.036 | 59.783 | 0 | 0 |
| `search` | 1.137 | 1.118 | 25 | 25 |
| `count` | 53.041 | 55.198 | 0 | 0 |
| `countSubstrings` | 74734.143 | 5.562 | 0 | 0 |
| `countWords` | 121.640 | 52.741 | 2225 | 48 |
| `countWhere` | 57.302 | 56.783 | 0 | 0 |
| `countGraphemes` | 147.442 | 154.484 | 0 | 0 |
| `isAlpha` | 0.007 | 0.014 | 0 | 0 |
| `isAlphaDigit` | 0.009 | 0.014 | 0 | 0 |
| `isBlank` | 0.003 | 0.003 | 0 | 0 |
| `isDigit` | 0.003 | 0.003 | 0 | 0 |
| `isEmpty` | 0.003 | 0.003 | 0 | 0 |
| `isLowerCase` | 0.004 | 0.004 | 0 | 0 |
| `isUpperCase` | 0.003 | 0.003 | 0 | 0 |
| `isNumeric` | 0.005 | 0.004 | 0 | 0 |
| `isString` | 0.002 | 0.002 | 0 | 0 |
| `matches` | 1.274 | 1.127 | 29 | 25 |
| `endsWith` | 174.726 | 0.111 | 0 | 0 |
| `includes` | 55.031 | 0.137 | 0 | 0 |
| `startsWith` | 60.920 | 0.003 | 0 | 0 |
| `escapeHtml` | 11.161 | 12.430 | 7 | 7 |
| `escapeRegExp` | 12.710 | 12.702 | 7 | 7 |
| `unescapeHtml` | 4.253 | 4.720 | 8 | 8 |
| `stripBom` | 0.095 | 0.094 | 1 | 1 |
| `stripTags` | 58.331 | 36.116 | 488 | 43 |
| `chars` | 263.500 | 255.807 | 8217 | 8217 |
| `codePoints` | 76.648 | 71.701 | 9 | 9 |
| `split` | 26.491 | 27.905 | 1088 | 1088 |
| `words` | 9030.351 | 65.605 | 173512 | 2169 |
| `graphemes` | 339.962 | 350.948 | 8217 | 8217 |
| `insert` | 0.198 | 0.130 | 2 | 1 |
| `splice` | 0.121 | 0.101 | 2 | 1 |
| `reverse` | 120.966 | 60.263 | 16 | 1 |
| `repeat` | 0.227 | 0.283 | 1 | 1 |
| `pad` | 54.701 | 55.961 | 4 | 4 |
| `padLeft` | 55.261 | 57.292 | 1 | 1 |
| `padRight` | 58.102 | 57.345 | 1 | 1 |
| `replace` | 1.470 | 1.322 | 27 | 25 |
| `replaceAll` | 119.302 | 47.882 | 1767 | 26 |
| `trim` | 0.124 | 0.120 | 1 | 1 |
| `trimLeft` | 0.108 | 0.104 | 1 | 1 |
| `trimRight` | 0.113 | 0.112 | 1 | 1 |
| `latinise` | 124.618 | 129.943 | 7 | 7 |
| `slugify` | 136.583 | 140.275 | 15 | 15 |
| `tr` | 115.580 | 118.252 | 9 | 9 |
| `wordWrap` | 12.161 | 12.223 | 15 | 15 |
| `reverseGrapheme` | 195.159 | 160.499 | 16 | 1 |
| `sprintf` | 0.291 | 0.244 | 5 | 3 |
| `vprintf` | 0.292 | 0.243 | 5 | 3 |
| `version` | 0.002 | 0.002 | 0 | 0 |
| `lastN` | 98.190 | 96.960 | 1 | 1 |
| `replaceCaptures` | 7.819 | 4.212 | 113 | 52 |
| `replaceAllCaptures` | 18750.536 | 76.702 | 5241 | 33 |
| `wordsCustom` | 170.970 | 77.868 | 3313 | 1136 |
| `splitChars` | 227.683 | 212.333 | 8217 | 8217 |
