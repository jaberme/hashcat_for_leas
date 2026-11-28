# Chuleta — hashcat, español, Unicode y NTLM

Validada con hashcat 8.0.0. En hashcat 7/8 hay hasta ocho charsets
personalizados (`-1`…`-8`) y un fichero `.hcmask` debe declararlos **inline**;
no combines `-1 fichero.hcchr` con un maskfile.

Véase la [guía de uso](GUIA-USO.md) para contexto, límites y trazabilidad.

## Bytes frecuentes

|  | á | é | í | ó | ú | ñ | ü | ç |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| UTF-8 | c3a1 | c3a9 | c3ad | c3b3 | c3ba | c3b1 | c3bc | c3a7 |
| CP1252 | e1 | e9 | ed | f3 | fa | f1 | fc | e7 |
| UTF-16LE | e100 | e900 | ed00 | f300 | fa00 | f100 | fc00 | e700 |

|  | Á | É | Í | Ó | Ú | Ñ | Ü | ¿ | ¡ | € |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| UTF-8 | c381 | c389 | c38d | c393 | c39a | c391 | c39c | c2bf | c2a1 | e282ac |
| CP1252 | c1 | c9 | cd | d3 | da | d1 | dc | bf | a1 | 80 |
| UTF-16LE | c100 | c900 | cd00 | d300 | da00 | d100 | dc00 | bf00 | a100 | ac20 |

NFC y NFD no equivalen: `á` es `c3a1` en UTF-8 NFC, pero `61cc81` en NFD.

## Comandos rápidos

```bash
hashcat -V
hashcat -I
sha256sum hashes.txt dicc.txt reglas.rule mascara.hcmask
```

UTF-8, una minúscula acentuada en tercera posición:

```bash
hashcat -m 0 -a 3 --hex-charset hash.txt \
  -1 c3 -2 a1a9adb3bab1bca7 \
  '?l?l?1?2?l?l?l'
```

Windows-1252/Latin-1, una especial ocupa un byte:

```bash
hashcat -m 0 -a 3 --hex-charset hash.txt \
  -1 e1e9edf3faf1fce7 \
  '?l?l?1?l?l?l'
```

Maskfiles incluidos:

```bash
hashcat -m 0 -a 3 hash.txt charsets/es-ascii.hcmask
hashcat -m 0 -a 3 --hex-charset hash.txt charsets/es-utf8-accent.hcmask
hashcat -m 0 -a 3 --hex-charset hash.txt charsets/es-latin1-accent.hcmask
```

Conversión estricta:

```bash
iconv -f UTF-8 -t UTF-8 dicc.txt > /dev/null
./split_dict.sh dicc.txt
```

No uses `//IGNORE`: puede eliminar caracteres y cambiar candidatos.

## NTLM no ASCII

NT hash = `MD4(UTF-16LE(contraseña))`; no interviene CP1252.

Hashcat 8, kernel puro y wordlist UTF-8, sin `-O`:

```bash
hashcat -m 1000 -a 0 ntlm.txt dicc-utf8.txt
```

Ruta explícita:

```bash
hashcat -m 900 -a 0 ntlm.txt dicc-utf8.txt \
  --encoding-from=utf-8 --encoding-to=utf-16le
```

Con reglas, expande primero y convierte después:

```bash
hashcat --quiet --stdout dicc-utf8.txt \
  -r rules/best66.rule > candidatos-utf8.txt
hashcat -m 900 -a 0 ntlm.txt candidatos-utf8.txt \
  --encoding-from=utf-8 --encoding-to=utf-16le
```

NTLM por máscara con acentos; la máscara ya genera UTF-16LE:

```bash
hashcat -m 900 -a 3 --hex-charset ntlm.txt \
  charsets/es-ntlm-utf16le-accent.hcmask
```

Self-test de un candidato, contraseña `cañas`:

```bash
printf '%s\n' 635130087cd1d34bdbdf03203059fc9e > ntlm-test.hash
hashcat -m 900 -a 3 --hex-charset ntlm-test.hash \
  -1 00 -2 f1 \
  '63006100?2?16e0061007300'
```

Decodificar los bytes UTF-16LE mostrados por la ruta `-m 900`:

```bash
printf %s 63006100f10061007300 | xxd -r -p | \
  iconv -f UTF-16LE -t UTF-8
```

## Automatización

```bash
# NTLM: rutas 1000 y 900, potfiles independientes
RULES_DIR=/ruta/hashcat/rules ./run.sh ntlm.txt 1000

# Añadir CP1252 para un formato que realmente lo usase
TRY_CP1252=1 ./run.sh aplicacion.txt 0
```

`run.sh` crea `results/run-<fecha>/run.log`, un manifiesto SHA-256 y potfiles
separados. Detiene fallos técnicos; `rc=1` de hashcat se registra como
agotamiento normal.

## Si termina en `exhausted`

1. Confirma el modo por el origen; 32 hex es ambiguo.
2. Distingue NTLM (`1000`) de NetNTLMv1/v2 (`5500`/`5600`).
3. Comprueba UTF-8, CP1252, NFC y NFD según el origen.
4. Cuenta bytes, no caracteres visibles.
5. En NTLM no ASCII evita `-O`; usa kernel puro o `-m 900`.
6. No apliques reglas a bytes UTF-16LE ya convertidos.
7. Conserva `$HEX[...]`: el potfile no garantiza texto UTF-8.
8. Calcula antes la cola con `--total-candidates`.
