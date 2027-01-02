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
# no trae: se copian de Amazon Linux 2023 (la misma base que usa Lambda).
docker run --rm --platform linux/arm64 -v "$PWD/lo:/lo" public.ecr.aws/amazonlinux/amazonlinux:2023 bash -ec '
  dnf install -y -q fontconfig freetype libxslt libxml2 expat nss nspr cups-libs dbus-libs \
      libX11 libXext libXrender libxcb libXau libpng libjpeg-turbo libtiff libstdc++ libuuid \
      libxcrypt-compat >/dev/null
  for f in libfontconfig.so.1 libfreetype.so.6 libexpat.so.1 libxml2.so.2 libxslt.so.1 libexslt.so.0 \
           libnss3.so libnssutil3.so libsmime3.so libssl3.so libsoftokn3.so libfreebl3.so libfreeblpriv3.so \
           libnspr4.so libplc4.so libplds4.so libcups.so.2 libdbus-1.so.3 libX11.so.6 libX11-xcb.so.1 \
           libXext.so.6 libXrender.so.1 libxcb.so.1 libXau.so.6 libpng16.so.16 libbrotlidec.so.1 \
           libbrotlicommon.so.1 libbz2.so.1 libharfbuzz.so.0 libgraphite2.so.3 libglib-2.0.so.0 libpcre2-8.so.0 \
           libcrypt.so.1 libstdc++.so.6 libgcc_s.so.1 libuuid.so.1; do
    for dir in /usr/lib64 /lib64; do
      [ -e "$dir/$f" ] && cp -L "$dir/$f" /lo/libs/ && break
    done
  done
'

# Prueba en la imagen de Lambda: convertir un Word y un PowerPoint de
# prueba, hechos aquí mismo con LibreOffice desde texto plano y desde un
# ODP de una diapositiva.
mkdir -p prueba
printf 'Caída libre\nLa aceleración es g = 9,8 m/s².\n' > prueba/texto.txt
cp "$AQUI/prueba.fodp" prueba/
docker run --rm --platform linux/arm64 --entrypoint /bin/bash -v "$PWD/lo:/tmp/lo" -v "$PWD/prueba:/prueba" \
  public.ecr.aws/lambda/python:3.12-arm64 -ec '
  export HOME=/tmp LD_LIBRARY_PATH=/tmp/lo/libs FONTCONFIG_FILE=/tmp/lo/fonts.conf SAL_USE_VCLPLUGIN=svp
  S="/tmp/lo/office/program/soffice --headless --norestore --nologo --nolockcheck -env:UserInstallation=file:///tmp/lo-perfil"
  faltan="$(ldd /tmp/lo/office/program/soffice.bin /tmp/lo/office/program/libmergedlo.so 2>/dev/null | grep "not found" || true)"
  [ -z "$faltan" ] || { echo "Faltan bibliotecas: $faltan"; exit 1; }
  cd /prueba
  $S --convert-to docx texto.txt >/dev/null
  $S --convert-to pptx prueba.fodp >/dev/null
  $S --convert-to pdf texto.docx >/dev/null
  $S --convert-to pdf prueba.pptx >/dev/null
  for f in texto.pdf prueba.pdf; do
    [ -s "$f" ] || { echo "no salió $f"; exit 1; }
    head -c 5 "$f" | grep -q "%PDF-" || { echo "$f no es un PDF"; exit 1; }
  done
  echo "    Prueba en la imagen de Lambda: docx y pptx pasaron a PDF"
'

echo "$LO_VERSION" > lo/VERSION
tar -cf - lo | xz -T0 -9 > "$SALIDA"
echo "    lo.tar.xz: $(du -h "$SALIDA" | cut -f1) (descomprimido: $(du -sh lo | cut -f1))"
