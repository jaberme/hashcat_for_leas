# Guía de uso — hashcat, español, Unicode y NTLM

Esta guía acompaña al kit de charsets, máscaras, diccionario y scripts. Está
orientada a análisis defensivo y forense offline sobre evidencia obtenida con
autorización. Los ejemplos se han validado con hashcat 8.0.0.

## 1. Preparar y registrar el entorno

Antes de iniciar un caso:

```bash
hashcat -V
hashcat -I
hashcat -hh > hashcat-ayuda-versionada.txt
sha256sum hashes.txt dicc-es-base.txt charsets/*.hcmask
```

Separa por investigación los hashes, wordlists, reglas, logs, restore files,
outfiles y potfiles. Una contraseña recuperada y los candidatos personalizados
son información operacional sensible.

No deduzcas el modo solo por la longitud del digest:

```bash
hashcat --identify hashes.txt
hashcat -H | less
```

Un valor de 32 caracteres hexadecimales puede ser MD4, MD5, NTLM u otra
construcción. El contexto de adquisición tiene prioridad sobre la detección
por formato.

## 2. Caracteres, normalización y bytes

Hashcat debe reproducir los bytes que recibió la función de hash:

```text
entrada → caracteres Unicode → [normalización] → codificación → hash/KDF
```

Ejemplo con `otoño`:

```bash
printf %s 'otoño' | xxd -p
# 6f746fc3b16f (UTF-8)

printf %s 'otoño' | iconv -f UTF-8 -t WINDOWS-1252 | xxd -p
# 6f746ff16f (Windows-1252)
```

| Carácter | UTF-8 | Windows-1252 | UTF-16LE |
| --- | --- | --- | --- |
| á | `c3 a1` | `e1` | `e1 00` |
| é | `c3 a9` | `e9` | `e9 00` |
| í | `c3 ad` | `ed` | `ed 00` |
| ó | `c3 b3` | `f3` | `f3 00` |
| ú | `c3 ba` | `fa` | `fa 00` |
| ñ | `c3 b1` | `f1` | `f1 00` |
| ü | `c3 bc` | `fc` | `fc 00` |
| ¿ / ¡ | `c2 bf` / `c2 a1` | `bf` / `a1` | `bf 00` / `a1 00` |
| € | `e2 82 ac` | `80` | `ac 20` |

NFC y NFD tampoco equivalen. `á` puede ser U+00E1 (`c3 a1`) o U+0061
U+0301 (`61 cc 81`). Genera ambas variantes cuando el origen lo justifique:

```bash
uconv -f UTF-8 -t UTF-8 -x any-nfc dicc.txt > dicc-nfc.txt
uconv -f UTF-8 -t UTF-8 -x any-nfd dicc.txt > dicc-nfd.txt
```

## 3. Máscaras y charsets

Los tokens básicos son `?l`, `?u`, `?d`, `?s`, `?a` y `?b`. Hashcat 7/8
admite charsets personalizados `-1`…`-8`, que se consumen como `?1`…`?8`.
Entrecomilla siempre la máscara para que el shell no interprete sus símbolos:

```bash
hashcat -m 0 -a 3 hash.txt -1 '?l?d' '?1?1?1?1?1?1'
```

Los `.hcchr` contienen bytes crudos y siguen siendo útiles cuando la máscara
se escribe directamente:

```bash
hashcat -m 0 -a 3 hash.txt \
  -1 charsets/es-latin1.hcchr \
  '?l?l?1?l?l'
```

### `--hex-charset`

Con esta opción, los charsets y las partes literales de una máscara se leen
como pares hexadecimales. Los tokens integrados continúan funcionando:

```bash
hashcat -m 0 -a 3 --hex-charset hash.txt \
  -1 c3 -2 a1a9adb3bab1bca7 \
  '?l?l?1?2?l?l?l'
```

`?1?2` son los dos bytes de una letra UTF-8. La máscara describe bytes; no
garantiza por sí misma que todas las combinaciones sean Unicode válido.

### `.hcmask` autocontenido en hashcat 7/8

No combines `-1 fichero.hcchr` con un fichero `.hcmask`: hashcat 7/8 aborta
porque los custom charsets deben declararse dentro de cada línea. Este kit ya
usa el formato compatible:

```text
c3,a1a9adb3bab1bca7,?l?l?1?2?l?l
```

```bash
hashcat -m 0 -a 3 --hex-charset hash.txt \
  charsets/es-utf8-accent.hcmask

hashcat -m 0 -a 3 --hex-charset hash.txt \
  charsets/es-latin1-accent.hcmask
```

La última máscara contiene una línea con `80` para `€`; esa línea es
Windows-1252, no ISO-8859-1.

## 4. Wordlists y conversión estricta

Comprueba primero que la entrada es UTF-8 válida:

```bash
iconv -f UTF-8 -t UTF-8 diccionario.txt > /dev/null
./split_dict.sh diccionario.txt
```

Se generan:

- `diccionario-ascii.txt`;
- `diccionario-nonascii-utf8.txt`;
- `diccionario-nonascii-cp1252.txt`;
- `diccionario-cp1252-rejected-utf8.txt`.

La conversión es línea a línea y estricta. Los candidatos con emojis u otros
caracteres no representables quedan en el fichero de rechazo. No se usa
`//IGNORE`, porque eliminar un carácter produciría una contraseña diferente.

Una variante CP1252 solo tiene sentido si la aplicación de origen consumió
esa página de códigos. No es una hipótesis válida para NTLM.

## 5. Reglas y Unicode

El motor clásico de reglas opera sobre bytes. Las operaciones de mayúsculas y
posiciones no implementan casing Unicode y pueden cortar una secuencia UTF-8.
Usa reglas revisadas para el caso; un sufijo ASCII es menos problemático que
intentar convertir `ñ` en `Ñ`.

La distribución actual de hashcat incluye `best66.rule`; `best64.rule` fue
renombrada. Para la ruta NTLM portable, expande las reglas antes de convertir:

```bash
hashcat --quiet --stdout dicc-utf8.txt \
  -r rules/best66.rule > candidatos-utf8.txt

hashcat -m 900 -a 0 ntlm.txt candidatos-utf8.txt \
  --encoding-from=utf-8 --encoding-to=utf-16le
```

Conserva el diccionario original, el expandido y sus SHA-256. Revisa también
que los candidatos expandidos continúen siendo UTF-8 válidos.

## 6. NTLM con caracteres no ASCII

Microsoft define el NT hash como `MD4(UTF-16LE(contraseña))`. No depende de
Windows-1252.

### Ruta nativa de hashcat 8

El módulo NTLM puro implementa UTF-16; el optimizado simplifica la codificación
y puede perder candidatos no ASCII. Empieza sin `-O`:

```bash
hashcat -m 1000 -a 0 ntlm.txt dicc-utf8.txt
```

### Ruta portable con wordlist

El digest que compara `-m 900` es el mismo, pero el candidato se convierte de
UTF-8 a UTF-16LE antes de calcular MD4:

```bash
hashcat -m 900 -a 0 ntlm.txt dicc-utf8.txt \
  --encoding-from=utf-8 --encoding-to=utf-16le \
  --potfile-path caso-ntlm-m900.potfile
```

Usa un potfile distinto al de `-m 1000` y muestra con el mismo modo:

```bash
hashcat -m 900 --potfile-path caso-ntlm-m900.potfile \
  --show ntlm.txt
```

El texto puede aparecer como bytes UTF-16LE en `$HEX[...]`. Ejemplo de
decodificación:

```bash
printf %s 63006100f10061007300 | xxd -r -p | \
  iconv -f UTF-16LE -t UTF-8
# cañas
```

### NTLM por máscara con acentos

`--encoding-to` solo se aplica a wordlists; no transforma candidatos de
`-a 3`. El fichero específico genera cada unidad UTF-16LE directamente:

```bash
hashcat -m 900 -a 3 --hex-charset ntlm.txt \
  charsets/es-ntlm-utf16le-accent.hcmask
```

Cada carácter visible consume dos posiciones: `a` es `61 00`, `ñ` es
`f1 00` y `€` es `ac 20`. No añadas `--encoding-to=utf-16le` a esta orden.

Self-test exacto para `cañas`:

```bash
printf '%s\n' 635130087cd1d34bdbdf03203059fc9e > ntlm-test.hash
hashcat -m 900 -a 3 --hex-charset ntlm-test.hash \
  -1 00 -2 f1 \
  '63006100?2?16e0061007300'
```

## 7. Flujo automatizado

```bash
./run.sh <fichero_hashes> <modo_hashcat> [diccionario_extra_utf8]

./run.sh ntlm.txt 1000
RULES_DIR=/opt/hashcat/rules ./run.sh ntlm.txt 1000 caso.txt
TRY_CP1252=1 ./run.sh aplicacion.txt 0
```

Fases:

1. wordlists UTF-8, primero sin reglas y después con cada regla encontrada;
2. para NTLM, ruta separada `-m 900` y preexpansión de reglas;
3. máscaras ASCII y, según el modo, UTF-8/CP1252 o NTLM UTF-16LE;
4. `--show` con el modo y potfile correspondientes.

Variables principales:

| Variable | Función |
| --- | --- |
| `HASHCAT` | Ruta del binario |
| `RULES_DIR` | Directorio que puede contener `best66.rule` y OneRule |
| `GPUOPTS` | Opciones adicionales; por defecto `-w 3` |
| `OUT_DIR` | Directorio aislado para log, manifiesto y potfiles |
| `TRY_CP1252=1` | Añade esa hipótesis en modos distintos de NTLM |

En modo 1000, el script rechaza `-O`. Mantiene potfiles independientes para
1000 y 900, y detiene la ejecución ante errores de sintaxis, fichero o backend.
El código de hashcat `1` se registra correctamente como espacio agotado, no
como fallo técnico.

El manifiesto SHA-256, el log, el restore file y los potfiles quedan en
`results/run-<fecha>/`. El directorio está excluido de Git, pero debe
custodiarse como parte del caso.

## 8. Dimensionado y criterio de parada

Hashcat 8 puede contar los candidatos totales de toda la cola:

```bash
hashcat -m 900 -a 3 --total-candidates --hex-charset \
  charsets/es-ntlm-utf16le-accent.hcmask

hashcat -m 1000 -a 3 --total-candidates \
  '?u?l?l?l?l?l?d?d'

hashcat -b -m 1000
```

Reduce posiciones y charsets con información autorizada del caso. La velocidad
debe medirse en el nodo operativo con su versión, kernel, backend, controlador
y parámetros de coste.

## 9. Antes de declarar `exhausted`

- Confirma el modo por el origen del artefacto.
- Distingue NT hash (`1000`) de NetNTLMv1/v2 (`5500`/`5600`).
- Comprueba UTF-8, Windows-1252, NFC y NFD cuando proceda.
- Cuenta bytes y no glifos en las máscaras.
- Confirma que el `.hcmask` lleva charsets inline.
- Para NTLM no ASCII, evita `-O` o usa la ruta `-m 900`.
- Aplica reglas antes de convertir a UTF-16LE.
- Conserva cualquier `$HEX[...]` antes de decodificar.
- Distingue agotamiento de fallo técnico en el log.

## Referencias

- [hashcat](https://hashcat.net/wiki/doku.php?id=hashcat)
- [Mask attack](https://hashcat.net/wiki/doku.php?id=mask_attack)
- [Módulo NTLM de hashcat 8](https://github.com/hashcat/hashcat/blob/v8.0.0/src/modules/module_01000.c)
- [Microsoft NTOWFv1](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-nlmp/464551a8-9fc4-428e-b3d3-bc5bfb2e73a5)
- [Unicode UAX #15](https://unicode.org/reports/tr15/)
