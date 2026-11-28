# hashcat for LEAs - Password cracking de contraseñas en español

![hashcat_for_leas](banner.svg)

Materiales para la recuperación de credenciales en **análisis forense** de
sistemas intervenidos con autorización judicial, con foco en el problema de los
**caracteres no estándar del español** (á é í ó ú ñ ü ç ¿ ¡ €) en hashcat.

Pensado como apoyo técnico y de formación para unidades de investigación
tecnológica. Todo el flujo asume trabajo **offline**, sobre copias o imágenes
forenses montadas en solo lectura, con trazabilidad documentada.

> **Uso responsable.** Este repositorio es para recuperación de credenciales
> sobre evidencia incautada con la correspondiente autorización judicial, o
> sobre sistemas propios. No lo uses contra sistemas de terceros sin
> autorización.

---

## Contenido del repositorio

```
.
├── README.md                   Este índice
├── GUIA-USO.md                 Manual de uso detallado (comandos paso a paso)
├── run.sh                      Orquestador: encadena todo el flujo
├── split_dict.sh               Separa un diccionario ASCII / no-ASCII
├── dicc-es-base.txt            Diccionario semilla en español (575 entradas, UTF-8)
└── charsets/
    ├── es-latin1.hcchr         Charset de especiales en Latin-1/CP1252 (1 byte)
    ├── es-utf8-b1.hcchr        Primer byte UTF-8 de las acentuadas (C3)
    ├── es-utf8-b2-lower.hcchr  Segundo byte UTF-8, minúsculas
    ├── es-utf8-b2-upper.hcchr  Segundo byte UTF-8, mayúsculas
    ├── es-utf8-b2-all.hcchr    Segundo byte UTF-8, may + min
    ├── es-ascii.hcmask         Máscaras de estructuras ASCII frecuentes
    ├── es-latin1-accent.hcmask Máscaras con 1 acentuada (Latin-1/CP1252)
    └── es-utf8-accent.hcmask   Máscaras con 1 acentuada (UTF-8, hex inline)
```

**Ficheros `.hcchr`** - charsets con los bytes crudos de los caracteres
españoles, sin salto de línea final. Dos juegos, porque una acentuada ocupa
1 byte en Latin-1/Windows-1252 pero 2 bytes en UTF-8.

**Ficheros `.hcmask`** - listas de máscaras con las estructuras de contraseña
más típicas (`Mayús+palabra+año`, `+2 dígitos`, `+símbolo`, con y sin acentuada).

**`dicc-es-base.txt`** - lista curada (no un volcado filtrado): nombres,
apellidos, ciudades y provincias, equipos, meses, palabras y patrones de
teclado, con variantes con y sin tilde. Semilla para combinar con reglas.

**`split_dict.sh`** / **`run.sh`** - utilidades de preparación y orquestación
del ataque (ver `GUIA-USO.md`).

---

## Inicio rápido

```bash
git clone https://github.com/jaberme/hashcat_for_leas
cd hashcat_for_leas

# 1) Valida que tu hashcat maneja bien los charsets hex (self-test MD5 "cañas")
echo 7709c65e0df3d771d0c8336cb75920db > test.hash
hashcat -m 0 -a 3 --hex-charset test.hash -1 c3 -2 a1a9adb3bab1bca7 ?l?l?1?2?l?l
# debe recuperar "cañas"

# 2) Lanza el flujo completo sobre tus hashes
RULES_DIR=/ruta/a/hashcat/rules ./run.sh mis_hashes.txt 1000
```

`run.sh` recorre: **(1)** diccionario + reglas (ASCII) → **(2)** variantes de
codificación de la parte con acentos (UTF-8, Windows-1252, y `-m 900` para
NTLM) → **(3)** máscaras. Comparte un potfile y escribe un `run-<fecha>.log`
con cada comando, útil para el informe pericial.

Modos de hashcat frecuentes: NTLM `-m 1000`, sha512crypt (`$6$`) `-m 1800`,
MD5 `-m 0`, bcrypt `-m 3200`, WPA/WPA2 `-m 22000`.

---

## Idea de fondo (si solo lees una cosa)

hashcat trabaja con **bytes**, no con caracteres, y no sabe qué codificación
usó el sistema de origen. Antes de atacar un hash con acentos o ñ, decide la
hipótesis de codificación (UTF-8 vs Windows-1252) y cuenta **bytes**, no letras,
al dimensionar la máscara. En NTLM con caracteres no ASCII, ataca el MD4
subyacente con `-m 900 --encoding-to=utf-16le`.

La explicación completa, las tablas de bytes y la guía de extracción de hashes
(SAM / NTDS.dit / shadow) están en `GUIA-USO.md`.

---

## Buenas prácticas forenses

- Trabaja sobre imagen en solo lectura; nunca sobre el original.
- Documenta por cada hash: fichero fuente, herramienta y versión, comando
  exacto y resultado. Conserva la correspondencia usuario ↔ hash ↔ texto claro.
