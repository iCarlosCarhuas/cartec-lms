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
# Sin pantalla: solo hace falta el modo "svp" (sin ventanas), que viene en
# libvcllo. Los complementos de GTK, Qt, KDE y X11, y el reproductor con
# GStreamer, piden bibliotecas de escritorio que Lambda no tiene.
rm -f lo/office/program/libvclplug_gtk* lo/office/program/libvclplug_qt* lo/office/program/libvclplug_kf* \
      lo/office/program/libvclplug_gen* lo/office/program/libavmediagst* lo/office/program/libavmediaqt* \
      lo/office/program/libavmediaQt* lo/office/program/libqt* lo/office/program/libkf* lo/office/program/libgtk*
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

# Bibliotecas del sistema que LibreOffice espera y que Lambda no trae.
# La imagen de Lambda casi no tiene herramientas (ni find, ni awk), así que:
# (1) en ella, solo con bash, se listan los nombres de las bibliotecas que
# trae; (2) en Amazon Linux 2023 (la misma base) se revisa con ldd qué pide
# cada programa de LibreOffice, y lo que Lambda no trae se instala y se
# copia a lo/libs con sus dependencias; (3) se repite hasta que no falte nada.
# La prueba final corre en la imagen de Lambda de verdad.
LAMBDA=public.ecr.aws/lambda/python:3.12-arm64
AL2023=public.ecr.aws/amazonlinux/amazonlinux:2023
docker run --rm --platform linux/arm64 --entrypoint /bin/bash "$LAMBDA" -c '
  shopt -s nullglob
  for f in /lib64/* /usr/lib64/* /lib/* /usr/lib/* /var/lang/lib/*; do echo "${f##*/}"; done' | sort -u > lambda-libs.txt
echo "    Bibliotecas que ya trae Lambda: $(wc -l < lambda-libs.txt)"
[ "$(wc -l < lambda-libs.txt)" -gt 50 ] || { echo "no se pudo listar las bibliotecas de Lambda" >&2; exit 1; }

docker run --rm --platform linux/arm64 -v "$PWD/lo:/tmp/lo" -v "$PWD/lambda-libs.txt:/lambda-libs.txt:ro" "$AL2023" bash -ec '
  dnf install -y -q --setopt=install_weak_deps=False glibc-common findutils gawk >/dev/null
  command -v ldd >/dev/null || dnf install -y -q /usr/bin/ldd >/dev/null
  faltantes () {
    export LD_LIBRARY_PATH=/tmp/lo/libs
    find /tmp/lo/office/program -type f \( -name "*.so*" -o -name soffice.bin -o -name oosplash \) -print0 |
      xargs -0 -n 50 ldd 2>/dev/null |
      awk -v lista=/lambda-libs.txt "
        BEGIN { while ((getline l < lista) > 0) trae[l] = 1 }
        /not found/ { print \$1; next }
        /=> \// { if (index(\$3, \"/tmp/lo/\") != 1 && !(\$1 in trae)) print \$1 }" |
      sort -u | grep -vxF -f /tmp/ignorar || true
  }
  : > /tmp/ignorar
  for vuelta in 1 2 3 4 5; do
    FALTAN="$(faltantes)"
    [ -z "$FALTAN" ] && { echo "    No falta ninguna biblioteca (vuelta $vuelta)"; exit 0; }
    echo "    Vuelta $vuelta, faltan: $(echo $FALTAN)"
    pedir=""; for so in $FALTAN; do pedir="$pedir ${so}()(64bit)"; done
    dnf install -y -q --setopt=install_weak_deps=False --setopt=strict=False $pedir >/dev/null
    ldconfig
    for so in $FALTAN; do
      ruta="$(ldconfig -p | awk -v s="$so" "\$1 == s {print \$NF; exit}")"
      if [ -z "$ruta" ]; then
        # La prueba real de conversión en la imagen de Lambda dirá si hacía falta.
        echo "    Aviso: $so no existe en Amazon Linux 2023; se sigue sin ella"
        echo "$so" >> /tmp/ignorar
        continue
      fi
      cp -Ln "$ruta" /tmp/lo/libs/
    done
  done
  echo "siguen faltando bibliotecas: $(faltantes | tr "\n" " ")" >&2
  exit 1'
rm -f lambda-libs.txt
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
