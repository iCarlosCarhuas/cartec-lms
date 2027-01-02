#!/usr/bin/env bash
# =====================================================================
# Despliega el LMS en TU cuenta de AWS, en este orden:
#   0. Crea la app de Amplify si no existe      -> aws amplifygen3 create
#   1. Web Flutter (versión provisional) + backend Amplify (crea la base y
#      aplica migrations/)                      -> aws amplifygen3 deploy --prebuilt
#   2. Lee la URL del backend y su clave pública -> aws amplifygen3 backend info
#   3. Compila la API Rust para Lambda (arm64)   -> cargo lambda build
#   4. Crea/actualiza la Lambda con su URL       -> sam deploy
#      (ROL_LAMBDA_ARN=<arn> usa un rol ya creado en vez de crearlo)
#   5. Recompila la web apuntando a la API y la vuelve a subir
#
# Uso:   bash scripts/desplegar.sh preview
#        bash scripts/desplegar.sh production     (pide confirmación; en CI no se permite)
# En GitHub Actions (CI=true) no hace preguntas: SEMBRAR=1 carga los cursos de ejemplo.
# Requisitos: aws (CLI v2), node 24+, flutter, rust + cargo-lambda (con zig), sam, jq.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

ENTORNO="${1:-preview}"
REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-us-east-2}}"
export AWS_REGION="$REGION"
INSTITUCION="${INSTITUCION:-cartec}"
# Versión de la web: el commit (en GitHub Actions) o la hora, si no hay git.
VERSION_APP="${GITHUB_SHA:-$(git rev-parse --short=12 HEAD 2>/dev/null || date +%s)}"
VERSION_APP="${VERSION_APP:0:12}"
EN_CI="${CI:-false}"

case "$ENTORNO" in
  preview) ;;
  production)
    if [ "$EN_CI" = true ]; then
      echo "Este flujo de GitHub solo despliega a preview. Producción se hace a mano."; exit 1
    fi
    echo "Vas a desplegar a PRODUCCIÓN (usuarios reales)."
    read -r -p "Escribe 'produccion' para continuar: " ok
    [ "$ok" = "produccion" ] || { echo "Cancelado."; exit 1; }
    ;;
  *) echo "Entorno desconocido: $ENTORNO (usa preview o production)"; exit 1 ;;
esac

for cmd in aws flutter cargo sam jq; do
  command -v "$cmd" >/dev/null || { echo "Falta '$cmd'. Revisa docs/GUIA_DESPLIEGUE.md"; exit 1; }
done
cargo lambda --version >/dev/null 2>&1 || { echo "Falta cargo-lambda"; exit 1; }
aws sts get-caller-identity >/dev/null || { echo "Sin credenciales de AWS (en tu PC: 'aws login'; en GitHub: revisa el rol OIDC)"; exit 1; }

DEPLOY_FLAGS=(--prebuilt app/build/web)
[ "$ENTORNO" = production ] && DEPLOY_FLAGS+=(--env production)

compilar_web () {
  local api_url="$1"
  # --wasm: compila a WebAssembly (más rápido) y deja JavaScript de respaldo
  #         para navegadores viejos. --no-web-resources-cdn: CanvasKit se sirve
  #         desde nuestro dominio, sin cargar nada de terceros.
  (cd app && flutter pub get >/dev/null && flutter build web --release --wasm --no-web-resources-cdn \
     --dart-define=API_URL="$api_url" --dart-define=INSTITUCION="$INSTITUCION" \
     --dart-define=VERSION_APP="$VERSION_APP")
  # La app compara esta versión con la suya y se recarga si el celular
  # guardó una vieja (ver app/lib/estado/actualizar_web.dart).
  printf '%s\n' "$VERSION_APP" > app/build/web/version-app.txt
  poner_csp "$api_url"
  romper_cache
}

# El navegador guarda main.dart.wasm/js hasta un año: sin esto, tras un
# despliegue la gente sigue viendo la versión vieja. Les ponemos ?v=<huella>
# (cambia solo si cambia el código) en index.html y flutter_bootstrap.js.
romper_cache () {
  local web=app/build/web
  local v
  v=$(cat "$web/main.dart.wasm" "$web/main.dart.mjs" "$web/main.dart.js" 2>/dev/null | sha256sum | cut -c1-12)
  python3 - "$web" "$v" <<'PY'
import sys, pathlib
web, v = pathlib.Path(sys.argv[1]), sys.argv[2]
html = web / "index.html"
t = html.read_text(encoding="utf-8")
html.write_text(t.replace('src="flutter_bootstrap.js"', f'src="flutter_bootstrap.js?v={v}"'), encoding="utf-8")
boot = web / "flutter_bootstrap.js"
b = boot.read_text(encoding="utf-8")
for nombre in ("main.dart.wasm", "main.dart.mjs", "main.dart.js"):
    b = b.replace(f'"{nombre}"', f'"{nombre}?v={v}"')
boot.write_text(b, encoding="utf-8")
PY
  grep -q "flutter_bootstrap.js?v=$v" "$web/index.html" || { echo "No pude versionar flutter_bootstrap.js"; exit 1; }
}

# Content-Security-Policy del sitio (OWASP A03/A05). Amplify Gen 3 no deja
# poner cabeceras a un sitio estático, así que va como <meta> en index.html.
# Solo permite: nuestro dominio, la API, los videos de YouTube/Vimeo, los
# archivos firmados de S3/CloudFront y las fuentes de respaldo de Flutter.
# 'wasm-unsafe-eval' es obligatorio para WebAssembly; no habilita eval().
poner_csp () {
  local api_origen
  api_origen=$(printf '%s' "$1" | sed -E 's#^(https?://[^/]+).*#\1#')
  local csp="default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; \
img-src 'self' data: blob: https:; media-src 'self' blob: https://*.cloudfront.net; font-src 'self' data: https://fonts.gstatic.com; \
connect-src 'self' $api_origen https://fonts.gstatic.com https://*.cloudfront.net https://*.amazonaws.com; \
frame-src https://www.youtube-nocookie.com https://player.vimeo.com https://*.cloudfront.net; worker-src 'self' blob:; \
object-src 'none'; base-uri 'self'; form-action 'self'; upgrade-insecure-requests"
  local meta="<meta http-equiv=\"Content-Security-Policy\" content=\"$csp\">"
  local html=app/build/web/index.html
  grep -q 'http-equiv="Content-Security-Policy"' "$html" && return 0
  python3 - "$html" "$meta" <<'PY'
import sys
ruta, meta = sys.argv[1], sys.argv[2]
texto = open(ruta, encoding="utf-8").read()
open(ruta, "w", encoding="utf-8").write(texto.replace("<meta charset=\"UTF-8\">", "<meta charset=\"UTF-8\">\n  " + meta, 1))
PY
  grep -q 'http-equiv="Content-Security-Policy"' "$html" || { echo "No pude poner la CSP en index.html"; exit 1; }
}

echo "==> 0/5 App de Amplify"
if ! aws amplifygen3 app get --app cartec-lms >/dev/null 2>&1; then
  # "create" reescribe amplify.jsonc (y borra sus comentarios): lo guardamos y lo reponemos.
  cp amplify.jsonc /tmp/amplify.jsonc.respaldo
  aws amplifygen3 create --name cartec-lms || {
    cp /tmp/amplify.jsonc.respaldo amplify.jsonc
    echo "No pude crear la app cartec-lms. Créala una vez a mano (docs/GUIA_GITHUB.md, paso 6)."; exit 1; }
  cp /tmp/amplify.jsonc.respaldo amplify.jsonc
fi

echo "==> 1/5 Web provisional + backend (migraciones)"
# Si la API ya existe, usamos su dirección desde el inicio; si no, una provisional
# que solo sirve para crear el sitio y saber su dirección (la necesita el CORS de la API).
url_api_actual () {
  aws cloudformation describe-stacks --region "$REGION" --stack-name "cartec-lms-api-$ENTORNO" \
    --query "Stacks[0].Outputs[?OutputKey=='FunctionUrl'].OutputValue" --output text 2>/dev/null || true
}
API_PREVIA="$(url_api_actual)"; API_PREVIA="${API_PREVIA%/}"
[ -n "$API_PREVIA" ] && [ "$API_PREVIA" != None ] || API_PREVIA="https://api-pendiente.invalid"
compilar_web "$API_PREVIA"
SALIDA="$(aws amplifygen3 deploy "${DEPLOY_FLAGS[@]}" | tee /dev/stderr)"
# La salida trae líneas "  Visit:  https://..." (con sangría). En el primer
# despliegue solo existe la dirección de ese despliegue; después aparece la
# del entorno (estable), que es la que preferimos para el CORS.
VISITAS="$(printf '%s\n' "$SALIDA" | sed -n 's/^[[:space:]]*Visit:[[:space:]]*\(https:\/\/[^[:space:]]*\).*/\1/p')"
SITIO="$(printf '%s\n' "$VISITAS" | grep -Ev '^https://[a-z0-9]{10}--' | tail -1 || true)"
[ -n "$SITIO" ] || SITIO="$(printf '%s\n' "$VISITAS" | tail -1)"
ORIGEN="${SITIO%/}"
[ -n "$ORIGEN" ] || { echo "No encontré la línea 'Visit:' en la salida de deploy."; exit 1; }

if [ "$ENTORNO" = preview ]; then
  if [ "$EN_CI" = true ]; then
    sem=$([ "${SEMBRAR:-0}" = 1 ] && echo s || echo N)
  else
    read -r -p "¿Cargar los cursos de EJEMPLO (seed.sql) en preview? [s/N] " sem || sem=N
  fi
  [ "${sem:-N}" = s ] && aws amplifygen3 backend seed --app cartec-lms --env preview
fi

echo "==> 2/5 Datos del backend ($ENTORNO)"
INFO="$(aws amplifygen3 backend info --app cartec-lms --env "$ENTORNO" --output json)"
BACKEND_URL="$(jq -r '.BackendUrl // empty' <<<"$INFO")"
CLAVE="$(jq -r '.PublishableKey // empty' <<<"$INFO")"
# Sin estos dos datos la API no puede hablar con Auth ni con la base: mejor
# detenerse aquí que desplegar una API que responde "inicia sesión" a todo.
case "$BACKEND_URL" in https://*) ;; *) echo "backend info no devolvió BackendUrl"; exit 1 ;; esac
case "$CLAVE" in ""|null) echo "backend info no devolvió la clave pública (PublishableKey). ¿Falta amplifygen3:ListAliases en el rol?"; exit 1 ;; esac

# Materiales: si existe la pila cartec-lms-almacen-<entorno> (la creas una vez,
# ver docs/GUIA_DESPLIEGUE.md), la API recibe el bucket y la llave de CloudFront.
salida_almacen () {
  aws cloudformation describe-stacks --region "$REGION" --stack-name "cartec-lms-almacen-$ENTORNO" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text 2>/dev/null || true
}
MATERIALES=()
BUCKET="$(salida_almacen MaterialesBucket)"
if [ -n "$BUCKET" ] && [ "$BUCKET" != None ]; then
  MATERIALES=(MaterialesBucket="$BUCKET" CloudFrontDominio="$(salida_almacen CloudFrontDominio)"
              CloudFrontIdLlave="$(salida_almacen CloudFrontIdLlave)" CloudFrontLlaveSsm="$(salida_almacen CloudFrontLlaveSsm)")
  echo "    Materiales: bucket $BUCKET"
else
  echo "    Materiales: sin pila cartec-lms-almacen-$ENTORNO (la API arranca sin subida de archivos)"
fi

echo "==> 3/5 Compilando la API Rust para Lambda (arm64)"
(cd backend && cargo lambda build --release --arm64 --bin api)

echo "    Empaquetando el convertidor de materiales (Python, arm64)"
# Ruedas ya compiladas para Lambda arm64 (no compila nada aquí). Versiones
# fijas en functions/convertidor/requirements.txt.
rm -rf functions/convertidor/build && mkdir -p functions/convertidor/build
python3 -m pip install --quiet --disable-pip-version-check --no-compile --target functions/convertidor/build \
  --platform manylinux2014_aarch64 --implementation cp --python-version 3.12 --only-binary=:all: \
  -r functions/convertidor/requirements.txt
cp functions/convertidor/convertir.py functions/convertidor/build/
# LibreOffice recortado (lo arma functions/convertidor/libreoffice/empaquetar.sh).
# Sin él, Word, PowerPoint y Excel se siguen descargando como antes.
if [ -f functions/convertidor/lo.tar.xz ]; then
  cp functions/convertidor/lo.tar.xz functions/convertidor/build/
fi
echo "    Convertidor: $(du -sh functions/convertidor/build | cut -f1) descomprimido (Lambda admite 250 MB)"

echo "==> 4/5 Desplegando la Lambda"
(cd functions && sam deploy --template-file template.yaml --stack-name "cartec-lms-api-$ENTORNO" \
   --region "$REGION" --resolve-s3 --capabilities CAPABILITY_NAMED_IAM \
   --no-confirm-changeset --no-fail-on-empty-changeset \
   --parameter-overrides BackendUrl="$BACKEND_URL" PublishableKey="$CLAVE" AppOrigin="$ORIGEN" Entorno="$ENTORNO" \
      RolLambdaArn="${ROL_LAMBDA_ARN:-}" "${MATERIALES[@]}")
API_URL="$(url_api_actual)"; API_URL="${API_URL%/}"

if [ "$API_URL" != "$API_PREVIA" ]; then
  echo "==> 5/5 Web final apuntando a la API"
  compilar_web "$API_URL"
  aws amplifygen3 deploy "${DEPLOY_FLAGS[@]}"
else
  echo "==> 5/5 La web ya apuntaba a la API: no hace falta subirla otra vez"
fi

echo
echo "Listo ($ENTORNO)"
echo "  Sitio: $ORIGEN"
echo "  API:   $API_URL   (prueba: curl $API_URL/salud)"
