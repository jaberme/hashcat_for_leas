#!/usr/bin/env bash
#
# run.sh - Flujo recomendado de cracking para contrasenas en espanol.
# Encadena:  FASE 1 diccionario + reglas (ASCII)
#            FASE 2 variantes de codificacion de la parte con acentos
#            FASE 3 mascaras (ASCII, Latin-1, UTF-8)
# Comparte un potfile entre fases, asi lo ya roto no se reintenta.
#
# USO PREVISTO: analisis forense de hashes obtenidos de evidencia incautada
# con autorizacion judicial. Revisa el flujo antes de lanzarlo en un caso real.
#
#   ./run.sh <fichero_hashes> <modo_hashcat> [diccionario_extra]
#
#   ./run.sh ntlm.txt   1000                  # NTLM (Windows)
#   ./run.sh shadow.txt 1800 /ruta/rockyou.txt   # sha512crypt + dicc. grande
#
# Variables de entorno opcionales:
#   HASHCAT    binario de hashcat             (def: hashcat)
#   RULES_DIR  carpeta con los .rule          (def: rules)
#   POT        potfile compartido             (def: ./hashcat-es.potfile)
#   GPUOPTS    opciones extra de rendimiento  (def: "-w 3")
#
set -uo pipefail

HASH="${1:-}"; MODE="${2:-}"; EXTRA="${3:-}"
if [ -z "$HASH" ] || [ -z "$MODE" ]; then
  echo "Uso: $0 <fichero_hashes> <modo_hashcat> [diccionario_extra]" >&2; exit 2
fi
[ -f "$HASH" ] || { echo "No existe el fichero de hashes: $HASH" >&2; exit 2; }

HERE="$(cd "$(dirname "$0")" && pwd)"
CH="$HERE/charsets"
BASE="$HERE/dicc-es-base.txt"

HASHCAT="${HASHCAT:-hashcat}"
RULES_DIR="${RULES_DIR:-rules}"
POT="${POT:-$HERE/hashcat-es.potfile}"
GPUOPTS="${GPUOPTS:--w 3}"
LOG="$HERE/run-$(date +%Y%m%d-%H%M%S).log"

command -v "$HASHCAT" >/dev/null 2>&1 || { echo "No se encuentra hashcat ('$HASHCAT'). Define HASHCAT=/ruta/hashcat" >&2; exit 2; }

read -ra GPUARR <<< "$GPUOPTS"
COMMON=(-m "$MODE" "${GPUARR[@]}" --potfile-path "$POT")

say(){ printf '\n\033[1m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"; }
hc(){ echo "+ $HASHCAT ${COMMON[*]} $*" | tee -a "$LOG"; "$HASHCAT" "${COMMON[@]}" "$@" 2>&1 | tee -a "$LOG"; }

# Diccionarios de la fase ASCII
WLS=("$BASE"); [ -n "$EXTRA" ] && WLS+=("$EXTRA")

# Reglas que existan (se ejecutan por separado; -r apilados se COMBINAN, no encadenan)
RULEFILES=()
for r in best64.rule OneRuleToRuleThemAll.rule; do
  [ -f "$RULES_DIR/$r" ] && RULEFILES+=("$RULES_DIR/$r")
done
[ ${#RULEFILES[@]} -gt 0 ] || say "AVISO: no hay reglas en '$RULES_DIR'; la fase 1 corre sin reglas. Define RULES_DIR."

run_dict(){  # $1 = wordlist ; aplica cada regla por separado (o ninguna)
  local w="$1"
  [ -f "$w" ] || { say "Salto diccionario inexistente: $w"; return; }
  if [ ${#RULEFILES[@]} -eq 0 ]; then
    hc -a 0 "$HASH" "$w"
  else
    local rf
    for rf in "${RULEFILES[@]}"; do hc -a 0 "$HASH" "$w" -r "$rf"; done
  fi
}

say "FASE 1 - Diccionario + reglas (ASCII)"
for w in "${WLS[@]}"; do run_dict "$w"; done

say "FASE 2 - Variantes de codificacion (parte con acentos)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for w in "${WLS[@]}"; do
  [ -f "$w" ] || continue
  grep -aP '[^\x00-\x7F]' "$w" > "$TMP/na-utf8.txt" 2>/dev/null || true
  [ -s "$TMP/na-utf8.txt" ] || continue
  run_dict "$TMP/na-utf8.txt"                                   # UTF-8 tal cual
  if iconv -f UTF-8 -t WINDOWS-1252//IGNORE "$TMP/na-utf8.txt" > "$TMP/na-cp1252.txt" 2>/dev/null; then
    [ -s "$TMP/na-cp1252.txt" ] && hc -a 0 "$HASH" "$TMP/na-cp1252.txt"   # Windows-1252
  fi
  if [ "$MODE" = "1000" ]; then                                 # NTLM -> MD4(UTF-16LE)
    say "NTLM: ataque del MD4 subyacente (-m 900 + utf-16le)"
    echo "+ $HASHCAT -m 900 ${GPUARR[*]} --potfile-path $POT -a 0 ... --encoding-to=utf-16le" | tee -a "$LOG"
    "$HASHCAT" -m 900 "${GPUARR[@]}" --potfile-path "$POT" -a 0 "$HASH" "$TMP/na-utf8.txt" \
      --encoding-from=utf-8 --encoding-to=utf-16le 2>&1 | tee -a "$LOG"
  fi
done

say "FASE 3 - Mascaras"
hc -a 3 "$HASH" "$CH/es-ascii.hcmask"                                   # ASCII
hc -a 3 "$HASH" -1 "$CH/es-latin1.hcchr" "$CH/es-latin1-accent.hcmask"  # Latin-1 / CP1252
if [ "$MODE" = "1000" ]; then
  say "AVISO: las mascaras UTF-8 con acentos no son fiables en NTLM (limite del kernel). Omito es-utf8-accent.hcmask."
else
  hc -a 3 --hex-charset "$HASH" "$CH/es-utf8-accent.hcmask"             # UTF-8
fi

say "RESULTADO - contrasenas recuperadas"
"$HASHCAT" -m "$MODE" --potfile-path "$POT" --show "$HASH" 2>&1 | tee -a "$LOG"
say "Log: $LOG"
say "Potfile: $POT"
