#!/usr/bin/env bash
#
# Separa una wordlist UTF-8 en ASCII y no-ASCII y genera una variante CP1252.
# Las lineas no representables en CP1252 se conservan en un fichero de rechazo;
# nunca se usa //IGNORE porque podria cambiar un candidato silenciosamente.
#
# Uso: ./split_dict.sh <diccionario.txt>
#
set -euo pipefail

IN="${1:?Uso: $0 <diccionario.txt>}"
[ -f "$IN" ] || { echo "No existe el fichero: $IN" >&2; exit 2; }

if ! iconv -f UTF-8 -t UTF-8 "$IN" >/dev/null; then
  echo "Entrada no valida como UTF-8: $IN" >&2
  exit 2
fi

NAME="$(basename "${IN%.*}")"
DIR="$(cd "$(dirname "$IN")" && pwd)"
PREFIX="$DIR/$NAME"
ASCII_OUT="${PREFIX}-ascii.txt"
UTF8_OUT="${PREFIX}-nonascii-utf8.txt"
CP1252_OUT="${PREFIX}-nonascii-cp1252.txt"
REJECTED_OUT="${PREFIX}-cp1252-rejected-utf8.txt"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

# Se opera por bytes con locale C. Las wordlists son ficheros de una entrada
# por linea; NUL no es una entrada valida para este preparador.
LC_ALL=C grep -aP '^[\x00-\x7F]*$' "$IN" > "$TMP/ascii" || true
LC_ALL=C grep -aP '[^\x00-\x7F]' "$IN" > "$TMP/nonascii" || true
: > "$TMP/cp1252"
: > "$TMP/rejected"

if [ -s "$TMP/nonascii" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    if printf '%s\n' "$line" | iconv -f UTF-8 -t WINDOWS-1252 > "$TMP/line" 2>/dev/null; then
      command cat "$TMP/line" >> "$TMP/cp1252"
    else
      printf '%s\n' "$line" >> "$TMP/rejected"
    fi
  done < "$TMP/nonascii"
fi

mv "$TMP/ascii" "$ASCII_OUT"
mv "$TMP/nonascii" "$UTF8_OUT"
mv "$TMP/cp1252" "$CP1252_OUT"
mv "$TMP/rejected" "$REJECTED_OUT"

printf 'Generados:\n'
printf '  %s\n' "$ASCII_OUT" "$UTF8_OUT" "$CP1252_OUT" "$REJECTED_OUT"
printf 'Lineas: ascii=%s nonascii=%s cp1252=%s rechazadas=%s\n' \
  "$(wc -l < "$ASCII_OUT")" \
  "$(wc -l < "$UTF8_OUT")" \
  "$(wc -l < "$CP1252_OUT")" \
  "$(wc -l < "$REJECTED_OUT")"

if [ -s "$REJECTED_OUT" ]; then
  echo "AVISO: hay lineas UTF-8 no representables en CP1252; revisa $REJECTED_OUT" >&2
fi
