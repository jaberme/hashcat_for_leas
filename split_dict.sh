#!/usr/bin/env bash
#
# split_dict.sh - Separa un diccionario en ASCII puro y no-ASCII, y genera
#                 una variante Windows-1252 de la parte no-ASCII.
#
# Uso:   ./split_dict.sh <diccionario.txt>
# Asume que el diccionario de entrada esta en UTF-8 (lo habitual).
#
set -euo pipefail

IN="${1:?Uso: $0 <diccionario.txt>}"
[ -f "$IN" ] || { echo "No existe el fichero: $IN" >&2; exit 1; }

BASE="$(basename "${IN%.*}")"
DIR="$(dirname "$IN")"
OUT="${DIR}/${BASE}"

# Palabras SOLO ASCII (todos los bytes en 0x00-0x7F)
grep -aP '^[\x00-\x7F]*$' "$IN" > "${OUT}-ascii.txt" || true

# Palabras con AL MENOS un byte no-ASCII
grep -aP '[^\x00-\x7F]' "$IN" > "${OUT}-nonascii-utf8.txt" || true

# Variante Windows-1252 de la parte no-ASCII.
# //IGNORE descarta caracteres fuera de CP1252 (p. ej. emojis, otros alfabetos)
# sin abortar; los caracteres espanoles si existen en CP1252 y se conservan.
if [ -s "${OUT}-nonascii-utf8.txt" ]; then
  iconv -f UTF-8 -t WINDOWS-1252//IGNORE \
        "${OUT}-nonascii-utf8.txt" > "${OUT}-nonascii-cp1252.txt" \
    || echo "[!] iconv tuvo problemas convirtiendo a Windows-1252." >&2
fi

echo "Generados:"
printf '  %s\n' \
  "${OUT}-ascii.txt            (solo ASCII)" \
  "${OUT}-nonascii-utf8.txt    (con acentos/ñ, UTF-8)" \
  "${OUT}-nonascii-cp1252.txt  (con acentos/ñ, Windows-1252)"

printf 'Lineas: ascii=%s  nonascii=%s\n' \
  "$(wc -l < "${OUT}-ascii.txt" 2>/dev/null || echo 0)" \
  "$(wc -l < "${OUT}-nonascii-utf8.txt" 2>/dev/null || echo 0)"
