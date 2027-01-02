"""Convierte los materiales recién subidos en formatos que el alumno NO
puede descargar como archivo original.

Lo dispara S3 cuando se termina de subir un objeto bajo t/ que acaba en
.pdf o .mp4 (ver infra/almacenamiento.yaml). Escribe todo bajo
t/<academia>/d/<material>/ y, al final, un manifest.json que la API lee.

* PDF  -> una imagen JPEG por página, partida en mosaicos (2 x 2). El aula
          los dibuja juntos con la marca de agua encima. El PDF nunca llega
          al navegador del alumno.
* Word, PowerPoint y Excel -> PDF con LibreOffice (va comprimido dentro
          del zip y se descomprime en /tmp la primera vez) -> lo mismo que
          un PDF. El original tampoco llega al navegador del alumno.
* MP4  -> HLS cifrado con AES-128: trozos de 6 s que solo se pueden
          descifrar con una llave que la API entrega a quien tiene acceso.
          Si el video ya viene en H.264/AAC (lo normal) solo se corta, sin
          volver a comprimir: es rápido y sirve para videos largos. Si no,
          se recomprime, solo si dura poco (Lambda tiene 15 minutos).

Nada de esto llama a servicios de pago: corre en la capa gratuita de
Lambda. La llave de cada video va aparte, en t/<academia>/k/<material>.key,
fuera del prefijo que CloudFront firma para los trozos.
"""

from __future__ import annotations

import json
import os
import re
import secrets
import shutil
import subprocess
import tempfile
import urllib.parse
from dataclasses import dataclass

# Patrón de las claves que crea la API: t/<tenant>/c/<curso>/<material>.<ext>
CLAVE = re.compile(
    r"^t/(?P<tenant>[0-9a-f-]{36})/c/(?P<curso>[0-9a-f-]{36})/(?P<material>[0-9a-f-]{36})\.(?P<ext>pdf|mp4|docx|pptx|xlsx)$"
)

MAX_PAGINAS = 300
ANCHO_PAGINA = 1400  # px: se lee bien en pantalla grande y pesa poco
FILAS, COLUMNAS = 2, 2
CALIDAD_JPEG = 80
SEGUNDOS_TROZO = 6
# Recomprimir tarda más o menos lo que dura el video: con 15 min de Lambda
# dejamos margen. Cortar sin recomprimir (copy) no tiene este límite.
MAX_SEGUNDOS_RECOMPRIMIR = 10 * 60


@dataclass(frozen=True)
class Objeto:
    bucket: str
    clave: str
    tenant: str
    material: str
    ext: str

    @property
    def base(self) -> str:
        return f"t/{self.tenant}/d/{self.material}"

    @property
    def clave_llave(self) -> str:
        return f"t/{self.tenant}/k/{self.material}.key"


def objeto_de_evento(registro: dict) -> Objeto | None:
    """Solo acepta claves con el formato de la API (nada de rutas raras)."""
    bucket = registro["s3"]["bucket"]["name"]
    clave = urllib.parse.unquote_plus(registro["s3"]["object"]["key"])
    m = CLAVE.match(clave)
    if not m:
        return None
    return Objeto(bucket, clave, m["tenant"], m["material"], m["ext"])


# ----------------------------------------------------------------------
# PDF -> mosaicos
# ----------------------------------------------------------------------

def mosaicos_de_pdf(ruta_pdf: str, carpeta: str) -> list[dict]:
    """Dibuja cada página y la corta en FILAS x COLUMNAS JPEG.

    Devuelve, por página, su tamaño y los mosaicos (archivo local y su
    posición). No deja el PDF ni el texto en ningún lado.
    """
    import pypdfium2 as pdfium  # importación tardía: el de video no lo necesita
    from PIL import JpegImagePlugin  # noqa: F401  (registra JPEG aunque Pillow cargue plugins tarde)

    doc = pdfium.PdfDocument(ruta_pdf)
    try:
        total = len(doc)
        if total > MAX_PAGINAS:
            raise ValueError(f"el PDF tiene {total} páginas (máximo {MAX_PAGINAS})")
        paginas = []
        for i in range(total):
            pagina = doc[i]
            ancho_pt, _ = pagina.get_size()
            imagen = pagina.render(scale=ANCHO_PAGINA / ancho_pt).to_pil().convert("RGB")
            pagina.close()
            ancho, alto = imagen.size
            mosaicos = []
            for f in range(FILAS):
                for c in range(COLUMNAS):
                    x0, x1 = ancho * c // COLUMNAS, ancho * (c + 1) // COLUMNAS
                    y0, y1 = alto * f // FILAS, alto * (f + 1) // FILAS
                    nombre = f"p{i + 1:04d}-{f}{c}-{secrets.token_hex(4)}.jpg"
                    imagen.crop((x0, y0, x1, y1)).save(os.path.join(carpeta, nombre), "JPEG", quality=CALIDAD_JPEG, optimize=True)
                    mosaicos.append({"archivo": nombre, "x": x0, "y": y0, "ancho": x1 - x0, "alto": y1 - y0})
            paginas.append({"ancho": ancho, "alto": alto, "mosaicos": mosaicos})
        return paginas
    finally:
        doc.close()


# ----------------------------------------------------------------------
# Word, PowerPoint y Excel -> PDF (LibreOffice)
# ----------------------------------------------------------------------

OFIMATICA = {"docx", "pptx", "xlsx"}
LO_COMPRIMIDO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lo.tar.xz")
LO_DIR = os.path.join(tempfile.gettempdir(), "lo")
MAX_SEGUNDOS_OFIMATICA = 240


def libreoffice() -> str:
    """Descomprime LibreOffice en /tmp si hace falta (la primera vez tras
    un rato sin uso: unos 20-30 s) y devuelve la ruta de soffice."""
    import tarfile

    soffice = os.path.join(LO_DIR, "office", "program", "soffice")
    if os.access(soffice, os.X_OK):
        return soffice
    if not os.path.exists(LO_COMPRIMIDO):
        raise RuntimeError("este convertidor no trae LibreOffice")
    temporal = LO_DIR + ".parcial"
    shutil.rmtree(temporal, ignore_errors=True)
    os.makedirs(temporal)
    with tarfile.open(LO_COMPRIMIDO, "r:xz") as t:
        t.extractall(temporal, filter="tar")  # sin rutas absolutas ni "..", conserva permisos
    shutil.rmtree(LO_DIR, ignore_errors=True)
    os.rename(os.path.join(temporal, "lo"), LO_DIR)
    shutil.rmtree(temporal, ignore_errors=True)
    return soffice


def pdf_de_ofimatica(ruta: str, carpeta: str) -> str:
    """Pasa un .docx, .pptx o .xlsx a PDF. Sin red ni macros."""
    soffice = libreoffice()
    entorno = {
        **os.environ,
        "HOME": tempfile.gettempdir(),
        "LD_LIBRARY_PATH": os.path.join(LO_DIR, "libs"),
        "FONTCONFIG_FILE": os.path.join(LO_DIR, "fonts.conf"),
        "SAL_USE_VCLPLUGIN": "svp",
    }
    perfil = "file://" + os.path.join(tempfile.gettempdir(), "lo-perfil")
    r = subprocess.run(
        [soffice, "--headless", "--norestore", "--nologo", "--nolockcheck", "--nodefault",
         f"-env:UserInstallation={perfil}", "--convert-to", "pdf", "--outdir", carpeta, ruta],
        capture_output=True, text=True, env=entorno, timeout=MAX_SEGUNDOS_OFIMATICA,
    )
    salida = os.path.join(carpeta, os.path.splitext(os.path.basename(ruta))[0] + ".pdf")
    if r.returncode != 0 or not os.path.exists(salida):
        raise RuntimeError("LibreOffice no pudo convertirlo: " + (r.stderr or r.stdout)[-300:])
    return salida


# ----------------------------------------------------------------------
# MP4 -> HLS AES-128
# ----------------------------------------------------------------------

def ffmpeg() -> str:
    """El binario de imageio-ffmpeg. En Lambda el código es de solo
    lectura: si el zip perdió el permiso de ejecución, se copia a /tmp."""
    import imageio_ffmpeg

    exe = imageio_ffmpeg.get_ffmpeg_exe()
    if os.access(exe, os.X_OK):
        return exe
    copia = os.path.join(tempfile.gettempdir(), "ffmpeg")
    if not os.access(copia, os.X_OK):
        shutil.copyfile(exe, copia)
        os.chmod(copia, 0o755)
    return copia


def inspeccionar(ruta: str) -> tuple[float, str | None, str | None]:
    """Duración (s), códec de video y de audio, leídos de `ffmpeg -i`."""
    r = subprocess.run([ffmpeg(), "-hide_banner", "-i", ruta], capture_output=True, text=True)
    texto = r.stderr
    d = re.search(r"Duration: (\d+):(\d+):(\d+(?:\.\d+)?)", texto)
    dur = int(d[1]) * 3600 + int(d[2]) * 60 + float(d[3]) if d else 0.0
    v = re.search(r"Stream #\S+.*?Video: (\w+)", texto)
    a = re.search(r"Stream #\S+.*?Audio: (\w+)", texto)
    return dur, (v[1] if v else None), (a[1] if a else None)


def hls_de_mp4(ruta_mp4: str, carpeta: str, llave: bytes) -> dict:
    """Corta (o recomprime) el video en trozos .ts cifrados con `llave`.

    El playlist queda con la URI de la llave como "llave": la API la
    cambia por su propia dirección al servirlo.
    """
    duracion, vcodec, acodec = inspeccionar(ruta_mp4)
    copiar = vcodec == "h264" and acodec in (None, "aac")
    if not copiar and duracion > MAX_SEGUNDOS_RECOMPRIMIR:
        raise ValueError(
            f"el video dura {int(duracion // 60)} min y no está en H.264/AAC; súbelo en H.264 (MP4 normal) para poder cortarlo sin recomprimir"
        )
    ruta_llave = os.path.join(carpeta, "..", "llave.bin")
    with open(ruta_llave, "wb") as f:
        f.write(llave)
    info = os.path.join(carpeta, "..", "llave.info")
    with open(info, "w") as f:
        # URI, archivo local de la llave, IV (hex)
        f.write(f"llave\n{ruta_llave}\n{secrets.token_hex(16)}\n")
    codecs = ["-c", "copy"] if copiar else ["-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-c:a", "aac", "-b:a", "128k"]
    cmd = [
        ffmpeg(), "-hide_banner", "-loglevel", "error", "-y", "-i", ruta_mp4,
        *codecs,
        "-f", "hls", "-hls_time", str(SEGUNDOS_TROZO), "-hls_playlist_type", "vod",
        "-hls_key_info_file", info,
        "-hls_segment_filename", os.path.join(carpeta, "t%05d.ts"),
        os.path.join(carpeta, "video.m3u8"),
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    os.remove(ruta_llave)
    os.remove(info)
    if r.returncode != 0:
        raise RuntimeError("ffmpeg falló: " + r.stderr[-500:])
    return {"duracion_seg": round(duracion, 1), "recomprimido": not copiar}


# ----------------------------------------------------------------------
# Lambda
# ----------------------------------------------------------------------

def _s3():
    import boto3

    return boto3.client("s3")


def _manifest(s3, o: Objeto, datos: dict) -> None:
    s3.put_object(
        Bucket=o.bucket, Key=f"{o.base}/manifest.json", Body=json.dumps(datos).encode(),
        ContentType="application/json", CacheControl="no-store",
    )


def convertir(o: Objeto, s3=None) -> dict:
    s3 = s3 or _s3()
    _manifest(s3, o, {"estado": "preparando", "origen": o.clave})
    trabajo = tempfile.mkdtemp(prefix="conv-")
    try:
        entrada = os.path.join(trabajo, f"original.{o.ext}")
        s3.download_file(o.bucket, o.clave, entrada)
        salida = os.path.join(trabajo, "salida")
        os.makedirs(salida)
        if o.ext == "pdf" or o.ext in OFIMATICA:
            if o.ext in OFIMATICA:
                pdfs = os.path.join(trabajo, "pdf")
                os.makedirs(pdfs)
                entrada = pdf_de_ofimatica(entrada, pdfs)
            paginas = mosaicos_de_pdf(entrada, salida)
            for p in paginas:
                for m in p["mosaicos"]:
                    clave = f"{o.base}/pag/{m.pop('archivo')}"
                    s3.upload_file(os.path.join(salida, clave.rsplit("/", 1)[1]), o.bucket, clave,
                                   ExtraArgs={"ContentType": "image/jpeg", "CacheControl": "private, max-age=600"})
                    m["clave"] = clave
            datos = {"estado": "listo", "tipo": "paginas", "origen": o.clave, "paginas": paginas}
        else:
            llave = secrets.token_bytes(16)
            info = hls_de_mp4(entrada, salida, llave)
            # La llave va FUERA del prefijo de los trozos (que se firma con comodín).
            s3.put_object(Bucket=o.bucket, Key=o.clave_llave, Body=llave, ContentType="application/octet-stream")
            for nombre in sorted(os.listdir(salida)):
                tipo = "application/vnd.apple.mpegurl" if nombre.endswith(".m3u8") else "video/mp2t"
                s3.upload_file(os.path.join(salida, nombre), o.bucket, f"{o.base}/hls/{nombre}",
                               ExtraArgs={"ContentType": tipo, "CacheControl": "private, max-age=3600"})
            datos = {"estado": "listo", "tipo": "hls", "origen": o.clave, "playlist": f"{o.base}/hls/video.m3u8",
                     "llave": o.clave_llave, **info}
        _manifest(s3, o, datos)
        return datos
    except Exception as e:  # queda el motivo para el docente; el original sigue intacto
        datos = {"estado": "error", "origen": o.clave, "motivo": str(e)[:300]}
        _manifest(s3, o, datos)
        print(json.dumps({"nivel": "error", "material": o.material, "motivo": str(e)[:300]}))
        return datos
    finally:
        shutil.rmtree(trabajo, ignore_errors=True)


def handler(evento, _contexto):
    resultados = []
    for r in evento.get("Records", []):
        o = objeto_de_evento(r)
        if o is None:
            print(json.dumps({"nivel": "aviso", "mensaje": "clave ignorada"}))
            continue
        d = convertir(o)
        print(json.dumps({"nivel": "info", "material": o.material, "tipo": o.ext, "estado": d["estado"]}))
        resultados.append(d["estado"])
    return {"convertidos": resultados}
