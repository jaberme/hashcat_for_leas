#!/usr/bin/env bash
#
# Flujo reproducible para wordlists y mascaras espanolas.
# Uso defensivo/forense sobre hashes obtenidos con autorizacion.
#
#   ./run.sh <fichero_hashes> <modo_hashcat> [diccionario_extra_utf8]
#
# Variables:
#   HASHCAT       binario de hashcat                       (hashcat)
#   RULES_DIR     directorio de reglas                     (rules)
#   GPUOPTS       opciones adicionales                     (-w 3)
#   OUT_DIR       directorio aislado de resultados         (results/run-<fecha>)
#   POT           potfile del modo solicitado              (<OUT_DIR>/hashcat-m<modo>.potfile)
#   POT_M900      potfile NTLM de la ruta MD4/UTF-16LE     (<OUT_DIR>/hashcat-m900-utf16le.potfile)
#   TRY_CP1252    1 para anadir la hipotesis CP1252        (0)
#
set -euo pipefail

HASH="${1:-}"
MODE="${2:-}"
EXTRA="${3:-}"

if [ -z "$HASH" ] || [ -z "$MODE" ]; then
  echo "Uso: $0 <fichero_hashes> <modo_hashcat> [diccionario_extra_utf8]" >&2
  exit 2
fi
[ -f "$HASH" ] || { echo "No existe el fichero de hashes: $HASH" >&2; exit 2; }
[[ "$MODE" =~ ^[0-9]+$ ]] || { echo "Modo hashcat no numerico: $MODE" >&2; exit 2; }
[ -z "$EXTRA" ] || [ -f "$EXTRA" ] || { echo "No existe el diccionario extra: $EXTRA" >&2; exit 2; }

HERE="$(cd "$(dirname "$0")" && pwd)"
CHARSETS="$HERE/charsets"
BASE="$HERE/dicc-es-base.txt"
HASHCAT="${HASHCAT:-hashcat}"
RULES_DIR="${RULES_DIR:-rules}"
GPUOPTS="${GPUOPTS:--w 3}"
TRY_CP1252="${TRY_CP1252:-0}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${OUT_DIR:-$HERE/results/run-$STAMP}"
POT="${POT:-$OUT_DIR/hashcat-m${MODE}.potfile}"
POT_M900="${POT_M900:-$OUT_DIR/hashcat-m900-utf16le.potfile}"
LOG="$OUT_DIR/run.log"
MANIFEST="$OUT_DIR/manifest.sha256"
RESTORE="$OUT_DIR/hashcat.restore"

[ "$TRY_CP1252" = 0 ] || [ "$TRY_CP1252" = 1 ] || {
  echo "TRY_CP1252 debe valer 0 o 1" >&2
  exit 2
}
command -v "$HASHCAT" >/dev/null 2>&1 || {
  echo "No se encuentra hashcat ('$HASHCAT'). Define HASHCAT=/ruta/hashcat" >&2
  exit 2
}
command -v iconv >/dev/null 2>&1 || { echo "No se encuentra iconv" >&2; exit 2; }
mkdir -p "$OUT_DIR"

read -r -a GPUARR <<< "$GPUOPTS"
if [ "$MODE" = 1000 ]; then
  for opt in "${GPUARR[@]}"; do
    case "$opt" in
      -O|--optimized-kernel-enable|--optimized-kernel-enable=*)
        echo "NTLM no ASCII: elimina -O de GPUOPTS; el kernel optimizado puede omitir candidatos Unicode." >&2
        exit 2
        ;;
    esac
  done
fi

say() {
  printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"
}

log_command() {
  local arg
  printf '+' | tee -a "$LOG"
  for arg in "$@"; do printf ' %q' "$arg" | tee -a "$LOG"; done
  printf '\n' | tee -a "$LOG"
}

# hashcat devuelve 0 al encontrar/completar y 1 cuando agota candidatos.
# Ambos son resultados operativos; cualquier otro codigo detiene el flujo.
run_hashcat() {
  local mode="$1" pot="$2" rc
  shift 2
  local cmd=("$HASHCAT" -m "$mode" "${GPUARR[@]}" --potfile-path "$pot" \
    --restore-file-path "$RESTORE" "$@")
  log_command "${cmd[@]}"
  set +e
  "${cmd[@]}" 2>&1 | tee -a "$LOG"
  rc=${PIPESTATUS[0]}
  set -e
  case "$rc" in
    0) say "Fase completada (rc=0)" ;;
    1) say "Fase agotada sin nuevos resultados (rc=1)" ;;
    *) say "ERROR de hashcat (rc=$rc); se detiene el flujo"; exit "$rc" ;;
  esac
}

expand_rule() {
  local wordlist="$1" rule="$2" output="$3" rc
  log_command "$HASHCAT" --quiet --stdout "$wordlist" -r "$rule"
  set +e
  "$HASHCAT" --quiet --stdout "$wordlist" -r "$rule" > "$output" 2>> "$LOG"
  rc=$?
  set -e
  [ "$rc" -eq 0 ] || { say "ERROR expandiendo la regla $rule (rc=$rc)"; exit "$rc"; }
}

validate_utf8() {
  local wordlist="$1"
  if ! iconv -f UTF-8 -t UTF-8 "$wordlist" >/dev/null; then
    say "ERROR: la wordlist no es UTF-8 valida: $wordlist"
    exit 2
  fi
}

RULEFILES=()
for name in best66.rule OneRuleToRuleThemAll.rule; do
  [ -f "$RULES_DIR/$name" ] && RULEFILES+=("$RULES_DIR/$name")
done

WORDLISTS=("$BASE")
[ -z "$EXTRA" ] || WORDLISTS+=("$EXTRA")
for wordlist in "${WORDLISTS[@]}"; do validate_utf8 "$wordlist"; done

INPUTS=(
  "$HASH" "$BASE" "$HERE/run.sh"
  "$CHARSETS/es-ascii.hcmask"
  "$CHARSETS/es-latin1-accent.hcmask"
  "$CHARSETS/es-utf8-accent.hcmask"
  "$CHARSETS/es-ntlm-utf16le-accent.hcmask"
)
[ -z "$EXTRA" ] || INPUTS+=("$EXTRA")
[ ${#RULEFILES[@]} -eq 0 ] || INPUTS+=("${RULEFILES[@]}")
sha256sum -- "${INPUTS[@]}" > "$MANIFEST"

{
  printf 'Inicio: %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
  printf 'Directorio: %s\n' "$HERE"
  printf 'Hashlist: %s\nModo: %s\n' "$HASH" "$MODE"
  "$HASHCAT" -V
} | tee -a "$LOG"
say "Manifiesto SHA-256: $MANIFEST"
if [ ${#RULEFILES[@]} -eq 0 ]; then
  say "AVISO: no se encontraron best66.rule ni OneRuleToRuleThemAll.rule en $RULES_DIR"
fi

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

say "FASE 1 - Wordlists UTF-8 en modo $MODE"
for wordlist in "${WORDLISTS[@]}"; do
  run_hashcat "$MODE" "$POT" -a 0 "$HASH" "$wordlist"
  for rule in "${RULEFILES[@]}"; do
    run_hashcat "$MODE" "$POT" -a 0 "$HASH" "$wordlist" -r "$rule"
  done
done

if [ "$TRY_CP1252" = 1 ] && [ "$MODE" != 1000 ]; then
  say "FASE 2 - Hipotesis Windows-1252 solicitada"
  index=0
  for wordlist in "${WORDLISTS[@]}"; do
    index=$((index + 1))
    nonascii="$TMP/nonascii-$index.utf8"
    cp1252="$TMP/nonascii-$index.cp1252"
    LC_ALL=C grep -aP '[^\x00-\x7F]' "$wordlist" > "$nonascii" || true
    [ -s "$nonascii" ] || continue
    if iconv -f UTF-8 -t WINDOWS-1252 "$nonascii" > "$cp1252"; then
      run_hashcat "$MODE" "$POT" -a 0 "$HASH" "$cp1252"
    else
      say "AVISO: $wordlist contiene lineas no representables en CP1252; usa split_dict.sh para separarlas"
    fi
  done
fi

if [ "$MODE" = 1000 ]; then
  say "FASE 2 - NTLM portable: MD4 de candidatos UTF-16LE (modo 900)"
  index=0
  for wordlist in "${WORDLISTS[@]}"; do
    index=$((index + 1))
    run_hashcat 900 "$POT_M900" -a 0 "$HASH" "$wordlist" \
      --encoding-from=utf-8 --encoding-to=utf-16le
    for rule in "${RULEFILES[@]}"; do
      expanded="$TMP/expanded-$index-$(basename "$rule").utf8"
      expand_rule "$wordlist" "$rule" "$expanded"
      run_hashcat 900 "$POT_M900" -a 0 "$HASH" "$expanded" \
        --encoding-from=utf-8 --encoding-to=utf-16le
    done
  done
fi

say "FASE 3 - Mascaras"
run_hashcat "$MODE" "$POT" -a 3 "$HASH" "$CHARSETS/es-ascii.hcmask"

if [ "$MODE" = 1000 ]; then
  run_hashcat 900 "$POT_M900" -a 3 --hex-charset "$HASH" \
    "$CHARSETS/es-ntlm-utf16le-accent.hcmask"
else
  run_hashcat "$MODE" "$POT" -a 3 --hex-charset "$HASH" \
    "$CHARSETS/es-utf8-accent.hcmask"
  if [ "$TRY_CP1252" = 1 ]; then
    run_hashcat "$MODE" "$POT" -a 3 --hex-charset "$HASH" \
      "$CHARSETS/es-latin1-accent.hcmask"
  fi
fi

say "RESULTADOS del modo $MODE"
run_hashcat "$MODE" "$POT" --show "$HASH"
if [ "$MODE" = 1000 ]; then
  say "RESULTADOS de la ruta MD4/UTF-16LE; el texto puede aparecer como \$HEX[...]"
  run_hashcat 900 "$POT_M900" --show "$HASH"
fi

say "Log: $LOG"
say "Manifiesto: $MANIFEST"
say "Potfile modo $MODE: $POT"
[ "$MODE" != 1000 ] || say "Potfile ruta NTLM modo 900: $POT_M900"
