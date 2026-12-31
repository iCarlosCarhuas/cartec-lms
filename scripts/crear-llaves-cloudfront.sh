#!/usr/bin/env bash
# =====================================================================
# Crea el par de llaves ECDSA P-256 con el que la API firma los enlaces
# de CloudFront.
#   * La PRIVADA va directo a SSM Parameter Store como SecureString
#     (cifrada con KMS). Nunca se imprime ni se sube a Git.
#   * La PÚBLICA queda en /tmp para pasarla a infra/almacenamiento.yaml.
# Uso:  bash scripts/crear-llaves-cloudfront.sh preview
# Requisitos: aws (CLI v2) con tu usuario `cartec`, openssl.
# =====================================================================
set -euo pipefail
ENTORNO="${1:-preview}"
REGION="${AWS_REGION:-us-east-2}"
case "$ENTORNO" in preview|production) ;; *) echo "Usa preview o production"; exit 1 ;; esac

PARAM="/cartec-lms/$ENTORNO/cloudfront-llave-privada"
DIR="$(mktemp -d)"; chmod 700 "$DIR"
trap 'rm -rf "$DIR"' EXIT
PRIV="$DIR/privada.pem"
PUB="/tmp/cartec-cloudfront-$ENTORNO.pub.pem"

if aws ssm get-parameter --region "$REGION" --name "$PARAM" >/dev/null 2>&1; then
  read -r -p "Ya existe $PARAM. ¿Reemplazarla? (los enlaces firmados vigentes dejarán de servir) [s/N] " ok
  [ "${ok:-N}" = s ] || { echo "Sin cambios."; exit 0; }
  SOBRESCRIBIR=(--overwrite)
else
  SOBRESCRIBIR=()
fi

# PKCS#8 ("BEGIN PRIVATE KEY"): el formato que lee la API.
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$PRIV"
openssl pkey -in "$PRIV" -pubout -out "$PUB"

aws ssm put-parameter --region "$REGION" --name "$PARAM" --type SecureString \
  --description "Llave privada para firmar enlaces de CloudFront (LMS CARTEC $ENTORNO)" \
  --value "file://$PRIV" "${SOBRESCRIBIR[@]}" >/dev/null

echo "Llave privada guardada en SSM: $PARAM (cifrada)."
echo "Llave pública (no es secreta): $PUB"
echo
echo "Siguiente paso (docs/GUIA_DESPLIEGUE.md, sección Materiales):"
echo "  aws cloudformation deploy --region $REGION --template-file infra/almacenamiento.yaml \\"
echo "    --stack-name cartec-lms-almacen-$ENTORNO \\"
echo "    --parameter-overrides Entorno=$ENTORNO AppOrigin=https://TU-SITIO LlavePublicaPem=\"\$(cat $PUB)\""
