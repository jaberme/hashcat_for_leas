# hashcat for LEAs — contraseñas en español, Unicode y NTLM

![hashcat_for_leas](banner.svg)

Material defensivo para recuperación de credenciales en análisis forense,
orientado a unidades de investigación españolas. El repositorio resuelve los
falsos negativos más frecuentes al trabajar con `á`, `é`, `í`, `ó`, `ú`, `ñ`,
`ü`, `ç`, signos de apertura y `€` en UTF-8, Windows-1252 y NTLM.

Todo el flujo presupone evidencia obtenida legalmente, trabajo offline y
autorización judicial cuando corresponda. No está diseñado para actuar sobre
sistemas vivos de terceros.

Material validado con **hashcat 8.0.0**. Consulta también la
[guía detallada](GUIA-USO.md) y la [chuleta operativa](Chuleta.md).

## Contenido

```text
.
├── README.md
├── GUIA-USO.md
├── Chuleta.md
├── run.sh
├── split_dict.sh
├── dicc-es-base.txt
└── charsets/
    ├── es-latin1.hcchr
    ├── es-utf8-b1.hcchr
    ├── es-utf8-b2-lower.hcchr
    ├── es-utf8-b2-upper.hcchr
    ├── es-utf8-b2-all.hcchr
    ├── es-ascii.hcmask
    ├── es-latin1-accent.hcmask
    ├── es-utf8-accent.hcmask
    └── es-ntlm-utf16le-accent.hcmask
```

- Los `.hcchr` contienen bytes crudos para máscaras escritas directamente en
  la línea de comandos.
- Los `.hcmask` son autocontenidos: sus charsets personalizados se declaran en
  cada línea, requisito de hashcat 7/8 cuando se usa un maskfile.
- `dicc-es-base.txt` es una semilla UTF-8 de 575 entradas, no un corpus
  exhaustivo.
- `split_dict.sh` separa ASCII/no-ASCII y convierte de forma estricta a
  Windows-1252, conservando aparte las líneas no representables.
- `run.sh` ejecuta fases reproducibles, mantiene separados los potfiles de los
  modos 1000/900 y genera un log y un manifiesto SHA-256 por ejecución.

## Inicio rápido

```bash
git clone https://github.com/jaberme/hashcat_for_leas
cd hashcat_for_leas

hashcat -V
hashcat -I

# MD5 de los bytes UTF-8 de "cañas"
printf '%s\n' 7709c65e0df3d771d0c8336cb75920db > test.hash
hashcat -m 0 -a 3 --hex-charset test.hash \
  -1 c3 -2 a1a9adb3bab1bca7 \
  '?l?l?1?2?l?l'

# Flujo automatizado; best66.rule se usa si está en RULES_DIR
RULES_DIR=/ruta/a/hashcat/rules ./run.sh hashes.txt 1000
```

`run.sh` no activa `-O` por defecto. En modo NTLM lo rechaza expresamente,
porque el kernel optimizado puede omitir candidatos Unicode. Los resultados se
escriben en `results/run-<fecha>/`, incluido el restore file, y el directorio
queda excluido de Git.

## Modelo de codificación

hashcat genera y compara bytes. Para evitar falsos negativos hay que reproducir
la transformación de la aplicación de origen:

```text
entrada → caracteres Unicode → normalización → codificación → hash/KDF
```

- UTF-8 y Windows-1252 no son intercambiables.
- Una máscara cuenta bytes, no caracteres visibles.
- NFC `á` (`c3 a1`) y NFD `a` + acento (`61 cc 81`) producen hashes distintos.
- Una regla clásica de hashcat opera sobre bytes, no implementa casing Unicode.
- `--encoding-from`/`--encoding-to` transforman wordlists, no máscaras de
  ataque `-a 3`.

La hipótesis Windows-1252 solo debe añadirse cuando sea coherente con la
aplicación que creó el hash:

```bash
TRY_CP1252=1 ./run.sh hashes.txt 0
```

## NTLM no ASCII

El NT hash es `MD4(UTF-16LE(contraseña))`; Windows-1252 no interviene.

Primera ruta en hashcat 8, con wordlist UTF-8 y kernel puro:

```bash
hashcat -m 1000 -a 0 ntlm.txt dicc-utf8.txt
```

Ruta explícita y portable:

```bash
hashcat -m 900 -a 0 ntlm.txt dicc-utf8.txt \
  --encoding-from=utf-8 --encoding-to=utf-16le
```

Para una máscara con acentos, `--encoding-to` no sirve. El maskfile incluido
genera directamente bytes UTF-16LE y se procesa como MD4 crudo:

```bash
hashcat -m 900 -a 3 --hex-charset ntlm.txt \
  charsets/es-ntlm-utf16le-accent.hcmask
```

No mezcles los potfiles de los modos `900` y `1000`. El texto recuperado por
la ruta `900` puede aparecer como `$HEX[...]`; conserva esa representación
antes de decodificarla como UTF-16LE.

## Uso manual de las máscaras

```bash
# ASCII
hashcat -m 0 -a 3 hash.txt charsets/es-ascii.hcmask

# UTF-8: charsets hex inline
hashcat -m 0 -a 3 --hex-charset hash.txt \
  charsets/es-utf8-accent.hcmask

# Latin-1 / Windows-1252: charsets hex inline
hashcat -m 0 -a 3 --hex-charset hash.txt \
  charsets/es-latin1-accent.hcmask
```

Antes de ejecutar una cola larga, calcula sus candidatos:

```bash
hashcat -m 900 -a 3 --total-candidates --hex-charset \
  charsets/es-ntlm-utf16le-accent.hcmask
```

## Trazabilidad y protección de resultados

- Trabaja sobre copias verificadas y conserva los SHA-256 de todos los insumos.
- Aísla por investigación wordlists, reglas, logs, sesiones, outfiles y
  potfiles. Estos artefactos contienen información sensible.
- Registra versión, backend, controlador, dispositivos y comando exacto.
- Verifica independientemente el digest de cada hallazgo relevante.
- No interpretes `exhausted` como prueba de que la contraseña no existe: antes
  revisa modo, codificación, normalización, reglas y espacio de máscara.

## Referencias técnicas

- [Documentación de hashcat](https://hashcat.net/wiki/doku.php?id=hashcat)
- [Mask attack y formato `.hcmask`](https://hashcat.net/wiki/doku.php?id=mask_attack)
- [Módulo NTLM de hashcat 8](https://github.com/hashcat/hashcat/blob/v8.0.0/src/modules/module_01000.c)
- [Microsoft: cálculo de NTOWFv1](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-nlmp/464551a8-9fc4-428e-b3d3-bc5bfb2e73a5)
- [Unicode Normalization Forms](https://unicode.org/reports/tr15/)
