#!/usr/bin/env bash
# =====================================================================
# Despliega el LMS en TU cuenta de AWS, en este orden:
#   1. Web Flutter (versión provisional) + backend Amplify (crea la base y
#      aplica migrations/)          -> aws amplifygen3 deploy --prebuilt
#   2. Lee la URL del backend y su clave pública -> aws amplifygen3 backend info
#   3. Compila la API Rust para Lambda (arm64)   -> cargo lambda build
#   4. Crea/actualiza la Lambda con su URL       -> sam deploy
#   5. Recompila la web apuntando a la API y la vuelve a subir
#
# Uso:   bash scripts/desplegar.sh preview
#        bash scripts/desplegar.sh production     (pide confirmación)
# Requisitos: aws (CLI v2, con "aws login" hecho), node 24+, docker,
#             flutter, rust + cargo-lambda + zig, sam, jq.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

ENTORNO="${1:-preview}"
REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-us-east-2}}"
export AWS_REGION="$REGION"
INSTITUCION="${INSTITUCION:-cartec}"

case "$ENTORNO" in
  preview) ;;
  production)
    echo "Vas a desplegar a PRODUCCIÓN (usuarios reales)."
    read -r -p "Escribe 'produccion' para continuar: " ok
    [ "$ok" = "produccion" ] || { echo "Cancelado."; exit 1; }
    ;;
  *) echo "Entorno desconocido: $ENTORNO (usa preview o production)"; exit 1 ;;
esac

for cmd in aws flutter cargo sam jq; do
  command -v "$cmd" >/dev/null || { echo "Falta '$cmd' en tu computadora. Revisa docs/GUIA_DESPLIEGUE.md"; exit 1; }
done
cargo lambda --version >/dev/null 2>&1 || { echo "Falta cargo-lambda (cargo install cargo-lambda)"; exit 1; }
aws sts get-caller-identity >/dev/null || { echo "Sin credenciales: corre 'aws login'"; exit 1; }

DEPLOY_FLAGS=(--prebuilt app/build/web)
[ "$ENTORNO" = production ] && DEPLOY_FLAGS+=(--env production)

compilar_web () {
  local api_url="$1"
  (cd app && flutter pub get >/dev/null && flutter build web --release \
     --dart-define=API_URL="$api_url" --dart-define=INSTITUCION="$INSTITUCION")
}

echo "==> 0/5 App de Amplify"
if ! aws amplifygen3 app get --app cartec-lms >/dev/null 2>&1; then
  # "create" reescribe amplify.jsonc (y borra sus comentarios): lo guardamos y lo reponemos.
  cp amplify.jsonc /tmp/amplify.jsonc.respaldo
  aws amplifygen3 create --name cartec-lms
  cp /tmp/amplify.jsonc.respaldo amplify.jsonc
fi

echo "==> 1/5 Web provisional + backend (migraciones)"
# La primera vez aún no existe la API: la web provisional solo sirve
# para crear el sitio y saber su dirección (la necesita el CORS de la API).
compilar_web "https://api-pendiente.invalid"
SALIDA="$(aws amplifygen3 deploy "${DEPLOY_FLAGS[@]}" | tee /dev/stderr)"
SITIO="$(printf '%s\n' "$SALIDA" | sed -n 's/^Visit:[[:space:]]*//p' | tail -1)"
ORIGEN="${SITIO%/}"
[ -n "$ORIGEN" ] || { echo "No encontré la línea 'Visit:' en la salida de deploy."; exit 1; }

if [ "$ENTORNO" = preview ]; then
  read -r -p "¿Cargar los cursos de EJEMPLO (seed.sql) en preview? [s/N] " sem
  [ "${sem:-N}" = s ] && aws amplifygen3 backend seed --env preview
fi

echo "==> 2/5 Datos del backend ($ENTORNO)"
INFO="$(aws amplifygen3 backend info --env "$ENTORNO" --output json)"
BACKEND_URL="$(jq -r '.BackendUrl' <<<"$INFO")"
CLAVE="$(jq -r '.PublishableKey' <<<"$INFO")"

echo "==> 3/5 Compilando la API Rust para Lambda (arm64)"
(cd backend && cargo lambda build --release --arm64 --bin api)

echo "==> 4/5 Desplegando la Lambda"
(cd functions && sam deploy --template-file template.yaml --stack-name "cartec-lms-api-$ENTORNO" \
   --region "$REGION" --resolve-s3 --capabilities CAPABILITY_IAM \
   --no-confirm-changeset --no-fail-on-empty-changeset \
   --parameter-overrides BackendUrl="$BACKEND_URL" PublishableKey="$CLAVE" AppOrigin="$ORIGEN" Entorno="$ENTORNO")
API_URL="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "cartec-lms-api-$ENTORNO" \
   --query "Stacks[0].Outputs[?OutputKey=='FunctionUrl'].OutputValue" --output text)"
API_URL="${API_URL%/}"

echo "==> 5/5 Web final apuntando a la API"
compilar_web "$API_URL"
aws amplifygen3 deploy "${DEPLOY_FLAGS[@]}"

echo
echo "Listo ($ENTORNO)"
echo "  Sitio: $ORIGEN"
echo "  API:   $API_URL   (prueba: curl $API_URL/salud)"
