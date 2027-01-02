#!/usr/bin/env bash
# Arma lo.tar.xz: LibreOffice (versión oficial de The Document Foundation,
# Linux aarch64) recortado a lo que hace falta para pasar Word, PowerPoint
# y Excel a PDF sin pantalla. Va dentro del zip de la Lambda del
# convertidor (0 USD: sin contenedor ni ECR) y se descomprime en /tmp la
# primera vez que la Lambda lo necesita.
#
# Corre en GitHub Actions (x86_64). Para probar que de verdad funciona en
# Lambda, lo ejecuta dentro de la imagen oficial de Lambda Python 3.12
# arm64 (con QEMU) y convierte un .docx y un .pptx de prueba.
#
# Uso: empaquetar.sh <salida.tar.xz>
set -euo pipefail

SALIDA="$(realpath -m "$1")"
AQUI="$(cd "$(dirname "$0")" && pwd)"
BASE="https://download.documentfoundation.org/libreoffice/stable"
TRABAJO="$(mktemp -d)"
trap 'rm -rf "$TRABAJO"' EXIT
cd "$TRABAJO"

# Versión: la que fije LO_VERSION, o la estable más nueva publicada.
if [ -z "${LO_VERSION:-}" ]; then
  LO_VERSION="$(curl -sSfL "$BASE/" | grep -oE 'href="[0-9]+\.[0-9]+\.[0-9]+/"' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -1)"
fi
[[ "$LO_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "versión de LibreOffice inválida: $LO_VERSION" >&2; exit 1; }
ARCHIVO="LibreOffice_${LO_VERSION}_Linux_aarch64_deb.tar.gz"
URL="$BASE/$LO_VERSION/deb/aarch64/$ARCHIVO"
echo "    LibreOffice $LO_VERSION (oficial, aarch64)"

curl -sSfL "$URL" -o "$ARCHIVO"
# Suma publicada por el mismo sitio oficial: el archivo tiene que coincidir.
ESPERADA="$(curl -sSfL "$URL.sha256" | grep -oE '^[0-9a-f]{64}')"
echo "$ESPERADA  $ARCHIVO" | sha256sum -c -

tar -xzf "$ARCHIVO"
DEBS="$(find . -maxdepth 2 -type d -name DEBS | head -1)"
mkdir raiz
# Fuera lo que no hace falta para convertir a PDF (integración con el
# escritorio, base de datos, diccionarios, extensiones, Java, ayuda…).
for d in "$DEBS"/*.deb; do
  case "$(basename "$d")" in
    *gnome-integration*|*kde-integration*|*-base_*|*librelogo*|*firebird*|*postgresql*|*report-builder*| \
    *extension-*|*dict-*|*desktop-integration*|*onlineupdate*|*pyuno*|*python-script-provider*| \
    *script-provider-for-*|*xsltfilter*|*-math_*|*-calc-extension*)
      continue ;;
  esac
  dpkg-deb -x "$d" raiz
done
OFICINA="$(find raiz/opt -maxdepth 1 -type d -name 'libreoffice*' | head -1)"
[ -x "$OFICINA/program/soffice.bin" ] || { echo "no se encontró soffice.bin" >&2; exit 1; }
mkdir -p lo
mv "$OFICINA" lo/office
rm -rf lo/office/help lo/office/share/gallery lo/office/share/template lo/office/share/wizards \
       lo/office/share/extensions lo/office/readmes lo/office/share/autotext
# Tipografías: las que trae LibreOffice (Liberation, Carlito, Caladea,
# DejaVu…) reemplazan a Arial, Calibri, Cambria y Times con la misma medida.
cat > lo/fonts.conf <<'XML'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <dir prefix="relative">office/share/fonts</dir>
  <cachedir>/tmp/lo-fontcache</cachedir>
</fontconfig>
XML
mkdir -p lo/libs

# Bibliotecas del sistema que LibreOffice espera y que la imagen de Lambda
# no trae. Se buscan solas: (1) en la imagen de Lambda se listan las que
# faltan; (2) en Amazon Linux 2023 (la misma base de Lambda) se instalan
# por su nombre de biblioteca y se copian con sus dependencias; (3) se
# vuelve a mirar, hasta que no falte ninguna.
LAMBDA=public.ecr.aws/lambda/python:3.12-arm64
AL2023=public.ecr.aws/amazonlinux/amazonlinux:2023
faltantes () {
  # La imagen de Lambda no trae find ni (quizá) ldd: se recorre con globstar
  # de bash y se pregunta al cargador dinámico directamente.
  docker run --rm --platform linux/arm64 --entrypoint /bin/bash -v "$PWD/lo:/tmp/lo" "$LAMBDA" -c '
    set -euo pipefail; shopt -s globstar nullglob
    export LD_LIBRARY_PATH=/tmp/lo/libs
    CARGADOR=""
    for c in /lib/ld-linux-aarch64.so.1 /lib64/ld-linux-aarch64.so.1 /usr/lib64/ld-linux-aarch64.so.1; do
      [ -x "$c" ] && { CARGADOR="$c"; break; }
    done
    [ -n "$CARGADOR" ] || { echo "ERROR_SIN_CARGADOR"; exit 0; }
    for f in /tmp/lo/office/program/**/*.so* /tmp/lo/office/program/soffice.bin /tmp/lo/office/program/oosplash; do
      [ -f "$f" ] || continue
      "$CARGADOR" --list "$f" 2>/dev/null | awk "/not found/ {print \$1}" || true
    done | sort -u'
}
for vuelta in 1 2 3 4; do
  FALTAN="$(faltantes)"
  [ "$FALTAN" = "ERROR_SIN_CARGADOR" ] && { echo "la imagen de Lambda no tiene el cargador dinámico esperado" >&2; exit 1; }
  [ -z "$FALTAN" ] && break
  echo "    Vuelta $vuelta, faltan: $(echo $FALTAN)"
  docker run --rm --platform linux/arm64 -v "$PWD/lo:/lo" -e FALTAN="$FALTAN" "$AL2023" bash -ec '
    pedir=""; for so in $FALTAN; do pedir="$pedir ${so}()(64bit)"; done
    dnf install -y -q --setopt=install_weak_deps=False glibc-common $pedir >/dev/null
    for so in $FALTAN; do
      ruta="$(ldconfig -p | awk -v s="$so" "\$1 == s {print \$NF; exit}")"
      [ -n "$ruta" ] || { echo "no se encontró $so en Amazon Linux 2023"; exit 1; }
      cp -Ln "$ruta" /lo/libs/
      # y lo que esa biblioteca necesita (lo que ya trae Lambda se descarta en la siguiente vuelta)
      ldd "$ruta" | awk "/=> \// {print \$3}" | while read -r dep; do cp -Ln "$dep" /lo/libs/ 2>/dev/null || true; done
    done'
done
[ -z "$(faltantes)" ] || { echo "siguen faltando bibliotecas" >&2; exit 1; }
# Fuera las que Lambda ya trae (glibc y compañía): usar las del sistema.
rm -f lo/libs/libc.so.* lo/libs/libm.so.* lo/libs/libpthread.so.* lo/libs/libdl.so.* lo/libs/librt.so.* \
      lo/libs/ld-linux-aarch64.so.* lo/libs/libresolv.so.*
echo "    Bibliotecas agregadas: $(ls lo/libs | wc -l) ($(du -sh lo/libs | cut -f1))"

# Prueba en la imagen de Lambda: convertir un Word y un PowerPoint de
# prueba, hechos aquí mismo con LibreOffice desde texto plano y desde un
# ODP de una diapositiva.
mkdir -p prueba
printf 'Caída libre\nLa aceleración es g = 9,8 m/s².\n' > prueba/texto.txt
cp "$AQUI/prueba.fodp" prueba/
docker run --rm --platform linux/arm64 --entrypoint /bin/bash -v "$PWD/lo:/tmp/lo" -v "$PWD/prueba:/prueba" \
  "$LAMBDA" -ec '
  export HOME=/tmp LD_LIBRARY_PATH=/tmp/lo/libs FONTCONFIG_FILE=/tmp/lo/fonts.conf SAL_USE_VCLPLUGIN=svp
  S="/tmp/lo/office/program/soffice --headless --norestore --nologo --nolockcheck -env:UserInstallation=file:///tmp/lo-perfil"
  cd /prueba
  $S --convert-to docx texto.txt >/dev/null
  $S --convert-to pptx prueba.fodp >/dev/null
  $S --convert-to pdf texto.docx >/dev/null
  $S --convert-to pdf prueba.pptx >/dev/null
  true
'
# La revisión va aquí afuera: la imagen de Lambda trae pocas herramientas.
for f in prueba/texto.pdf prueba/prueba.pdf; do
  [ -s "$f" ] || { echo "no salió $f" >&2; exit 1; }
  head -c 5 "$f" | grep -q "%PDF-" || { echo "$f no es un PDF" >&2; exit 1; }
done
echo "    Prueba en la imagen de Lambda: docx y pptx pasaron a PDF"

echo "$LO_VERSION" > lo/VERSION
tar -cf - lo | xz -T0 -9 > "$SALIDA"
echo "    lo.tar.xz: $(du -h "$SALIDA" | cut -f1) (descomprimido: $(du -sh lo | cut -f1))"
