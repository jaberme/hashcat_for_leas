# Kit hashcat para contraseñas en español

Charsets listos para hashcat (ficheros `.hcchr`) y un script para separar
diccionarios por codificación. Pensado para recuperar contraseñas con
caracteres españoles (á é í ó ú ñ ü ç Á…Ç ¿ ¡ ·) en sistemas intervenidos
con autorización judicial.

> Idea clave: hashcat trabaja con **bytes**, no con caracteres. Un carácter
> acentuado es 1 byte en Latin-1/Windows-1252 pero **2 bytes** en UTF-8.
> Por eso hay dos juegos de ficheros.

## Contenido

```
charsets/
  es-latin1.hcchr          19 bytes  -> para hashes de sistemas Latin-1 / Windows-1252
  es-utf8-b1.hcchr          1 byte   -> primer byte UTF-8 de las acentuadas (siempre C3)
  es-utf8-b2-lower.hcchr    8 bytes  -> segundo byte UTF-8, minúsculas (á é í ó ú ñ ü ç)
  es-utf8-b2-upper.hcchr    8 bytes  -> segundo byte UTF-8, mayúsculas (Á É Í Ó Ú Ñ Ü Ç)
  es-utf8-b2-all.hcchr     16 bytes  -> segundo byte UTF-8, may + min
  es-ascii.hcmask                    -> máscaras de estructuras ASCII frecuentes
  es-latin1-accent.hcmask            -> máscaras con 1 acentuada (Latin-1/CP1252)
  es-utf8-accent.hcmask              -> máscaras con 1 acentuada (UTF-8, hex inline)
dicc-es-base.txt                     -> diccionario semilla en español (575 entradas, UTF-8)
split_dict.sh                        -> separa un diccionario ASCII / no-ASCII y genera variantes
run.sh                               -> encadena todo el flujo recomendado sobre un fichero de hashes
```

## Flujo automático - run.sh

Encadena las tres fases (diccionario+reglas → variantes de codificación →
máscaras) sobre un fichero de hashes, compartiendo un potfile para no repetir
lo ya roto. Trata el caso NTLM automáticamente (añade el ataque `-m 900` y
omite las máscaras UTF-8, inútiles ahí).

```
./run.sh <fichero_hashes> <modo_hashcat> [diccionario_extra]

./run.sh ntlm.txt   1000                      # NTLM (Windows)
./run.sh shadow.txt 1800 /ruta/rockyou.txt    # sha512crypt + diccionario grande
```

Variables de entorno: `HASHCAT` (binario), `RULES_DIR` (carpeta de `.rule`,
para best64 / OneRule), `POT` (potfile), `GPUOPTS` (p. ej. `"-w 3 -O"`).
Genera un `run-<fecha>.log` con cada comando ejecutado, útil para el informe.

Los `.hcchr` contienen los **bytes crudos** del charset, sin salto de línea
final. Al usarlos **no** necesitas `--hex-charset`: hashcat toma los bytes
tal cual. (Compruébalos con `od -An -tx1 charsets/es-latin1.hcchr`.)

---

## Caso A - El hash viene de un sistema Latin-1 / Windows-1252

Un carácter especial = 1 posición de máscara. Usa `es-latin1.hcchr`.

Ejemplo: palabra de 6 letras con una acentuada en 3ª posición + 2 dígitos:

```
hashcat -m 0 -a 3 hash.txt -1 charsets/es-latin1.hcchr ?l?l?1?l?l?l?d?d
```

`?1` prueba cualquiera de los caracteres especiales españoles en esa posición.

---

## Caso B - El hash viene de un sistema UTF-8 (Linux, web, BBDD modernas)

Cada acentuada ocupa **2 posiciones**: primer byte (`C3`) + segundo byte.

```
hashcat -m 0 -a 3 hash.txt \
  -1 charsets/es-utf8-b1.hcchr \
  -2 charsets/es-utf8-b2-all.hcchr \
  ?l?l?1?2?l?l
```

`?1?2` = una letra acentuada cualquiera (sus dos bytes). Separa `-lower` /
`-upper` si sabes el caso y quieres recortar el espacio de búsqueda.

Equivalente en una línea con `--hex-charset` (sin ficheros):

```
hashcat -m 0 -a 3 hash.txt --hex-charset -1 c3 -2 a1a9adb3bab1bca7 ?l?l?1?2?l?l
```

---

## Caso C - NTLM (Windows, `-m 1000`) con caracteres no ASCII

NTLM hashea en UTF-16LE y el kernel optimizado solo trata bien ASCII.
Ataca el MD4 subyacente (`-m 900`) y deja que hashcat convierta:

```
hashcat -m 900 -a 0 hash.txt dicc-utf8.txt --encoding-from=utf-8 --encoding-to=utf-16le
```

El valor del hash es idéntico al de `-m 1000`.

---

## split_dict.sh - separar un diccionario por codificación

```
./split_dict.sh diccionario.txt
```

Genera:

- `diccionario-ascii.txt` - solo ASCII (atácalo con reglas normalmente).
- `diccionario-nonascii-utf8.txt` - palabras con acentos/ñ, en UTF-8.
- `diccionario-nonascii-cp1252.txt` - las mismas, convertidas a Windows-1252.

Lanza la parte no-ASCII en **ambas** codificaciones: la que casa te dice
además qué codificación usaba el sistema de origen.

---

## Máscaras e híbridos (ficheros .hcmask)

Un `.hcmask` es una lista de máscaras; hashcat las prueba en orden. Hay tres:

**ASCII** (la mayoría de las contraseñas, aunque "parezcan" complejas):
```
hashcat -m 0 -a 3 hash.txt charsets/es-ascii.hcmask
```

**Latin-1 / Windows-1252 con 1 acentuada** (la especial = 1 posición):
```
hashcat -m 0 -a 3 hash.txt -1 charsets/es-latin1.hcchr charsets/es-latin1-accent.hcmask
```

**UTF-8 con 1 acentuada** (la especial = 2 posiciones; charsets hex en cada línea):
```
hashcat -m 0 -a 3 --hex-charset hash.txt charsets/es-utf8-accent.hcmask
```

Consejo: para `palabra+año` o `palabra+símbolo`, un ataque **híbrido** suele
rendir más que la fuerza bruta de la palabra. Diccionario + sufijo:
```
# palabra del diccionario + 4 dígitos (años, p. ej. Madrid2024)
hashcat -m 0 -a 6 hash.txt dicc-es.txt ?d?d?d?d
# palabra del diccionario + 1 símbolo
hashcat -m 0 -a 6 hash.txt dicc-es.txt ?s
```

---

## dicc-es-base.txt - diccionario semilla en español

Lista curada (no es un volcado filtrado): nombres, apellidos, ciudades y
provincias, equipos, meses/estaciones, palabras frecuentes y patrones de
teclado, con sus variantes **con y sin tilde**. Pensada como *semilla* para
combinar con reglas e híbridos, no para usarla a pelo.

```
# base + reglas (capitaliza, añade dígitos/símbolos, l33t...)
hashcat -m 0 -a 0 hash.txt dicc-es-base.txt -r rules/best64.rule
hashcat -m 0 -a 0 hash.txt dicc-es-base.txt -r rules/OneRuleToRuleThemAll.rule

# base + año (híbrido)
hashcat -m 0 -a 6 hash.txt dicc-es-base.txt ?d?d?d?d
```

Para objetivos en Windows-1252, pásala antes por `split_dict.sh` y usa la
variante `-cp1252` en la parte con acentos. Amplíala con tus propios términos
del caso (nombres propios, mascotas, matrículas, localidades): suelen ser los
que más rinden.

---

## Self-test: ¿tu hashcat mezcla bien built-ins y charsets hex?

Antes de confiar en las máscaras UTF-8, verifica el mecanismo con un hash
conocido. La contraseña es `cañas` (MD5 de sus bytes UTF-8):

```
echo 7709c65e0df3d771d0c8336cb75920db > test.hash
hashcat -m 0 -a 3 --hex-charset test.hash -1 c3 -2 a1a9adb3bab1bca7 ?l?l?1?2?l?l
```

Debe recuperar `cañas` (o su equivalente en hex `6361c3b16173`). Si cae, tu
build maneja correctamente `?l` junto a charsets hex y los `.hcmask` UTF-8 van
a funcionar. Si no, actualiza hashcat o tira de diccionario + `-m 900`.

---

## Recordatorio de dimensionado de máscara

Cuenta **bytes**, no letras visibles. En UTF-8, por cada acentuada añade
una posición extra a la máscara. Si te sale *exhausted* con una contraseña
que "debería" estar, casi siempre es: (1) codificación equivocada, o
(2) máscara demasiado corta por no contar el byte extra.
