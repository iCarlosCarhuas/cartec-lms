"""Pruebas del convertidor con un S3 falso (en memoria) y archivos reales
generados aquí: un PDF de 2 páginas y un video de 8 s."""

import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import convertir  # noqa: E402

T = "11111111-1111-1111-1111-111111111111"
C = "22222222-2222-2222-2222-222222222222"
M = "33333333-3333-3333-3333-333333333333"


class S3Falso:
    def __init__(self, originales):
        self.objetos = dict(originales)

    def download_file(self, bucket, clave, destino):
        with open(destino, "wb") as f:
            f.write(self.objetos[clave])

    def upload_file(self, origen, bucket, clave, ExtraArgs=None):
        with open(origen, "rb") as f:
            self.objetos[clave] = f.read()

    def put_object(self, Bucket, Key, Body, **_):
        self.objetos[Key] = Body


def evento(clave):
    return {"s3": {"bucket": {"name": "b"}, "object": {"key": clave}}}


def pdf_de_prueba() -> bytes:
    from PIL import Image, ImageDraw, JpegImagePlugin  # noqa: F401  (Pillow 12.2 no lo registra solo al guardar PDF)

    paginas = []
    for n in (1, 2):
        im = Image.new("RGB", (595, 842), "white")
        ImageDraw.Draw(im).text((100, 100), f"Caida libre pagina {n}", fill="black")
        paginas.append(im)
    ruta = tempfile.mktemp(suffix=".pdf")
    paginas[0].save(ruta, save_all=True, append_images=paginas[1:])
    return open(ruta, "rb").read()


def mp4_de_prueba() -> bytes:
    ruta = tempfile.mktemp(suffix=".mp4")
    subprocess.run([convertir.ffmpeg(), "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=25",
                    "-f", "lavfi", "-i", "sine=frequency=440", "-t", "8", "-c:v", "libx264", "-g", "50", "-c:a", "aac", "-shortest", ruta],
                   check=True)
    return open(ruta, "rb").read()


def test_solo_claves_de_la_api():
    assert convertir.objeto_de_evento(evento(f"t/{T}/c/{C}/{M}.pdf")).material == M
    assert convertir.objeto_de_evento(evento(f"t/{T}/d/{M}/pag/x.pdf")) is None, "lo derivado no se vuelve a convertir"
    assert convertir.objeto_de_evento(evento(f"t/{T}/c/{C}/../{M}.pdf")) is None


def test_pdf_a_mosaicos_sin_el_pdf():
    clave = f"t/{T}/c/{C}/{M}.pdf"
    s3 = S3Falso({clave: pdf_de_prueba()})
    d = convertir.convertir(convertir.objeto_de_evento(evento(clave)), s3)
    assert d["estado"] == "listo" and d["tipo"] == "paginas"
    assert len(d["paginas"]) == 2
    p = d["paginas"][0]
    assert p["ancho"] == convertir.ANCHO_PAGINA
    assert len(p["mosaicos"]) == 4
    assert sum(m["ancho"] * m["alto"] for m in p["mosaicos"]) == p["ancho"] * p["alto"], "los mosaicos cubren la página"
    derivados = [k for k in s3.objetos if k.startswith(f"t/{T}/d/{M}/")]
    assert all(k.endswith(".jpg") or k.endswith("manifest.json") for k in derivados), "no se copia el PDF"
    assert s3.objetos[derivados[0]][:2] == b"\xff\xd8" or derivados[0].endswith(".json")


def test_mp4_a_hls_cifrado_con_la_llave_aparte():
    clave = f"t/{T}/c/{C}/{M}.mp4"
    s3 = S3Falso({clave: mp4_de_prueba()})
    d = convertir.convertir(convertir.objeto_de_evento(evento(clave)), s3)
    assert d["estado"] == "listo", d
    assert d["recomprimido"] is False, "H.264/AAC se corta sin recomprimir"
    playlist = s3.objetos[d["playlist"]].decode()
    assert '#EXT-X-KEY:METHOD=AES-128,URI="llave"' in playlist
    trozos = [k for k in s3.objetos if k.startswith(f"t/{T}/d/{M}/hls/") and k.endswith(".ts")]
    assert len(trozos) >= 2
    llave = s3.objetos[f"t/{T}/k/{M}.key"]
    assert len(llave) == 16
    assert not any(k.startswith(f"t/{T}/d/{M}/") and s3.objetos[k] == llave for k in s3.objetos), "la llave no está junto a los trozos"
    # Un trozo cifrado no empieza con el byte de sincronía de MPEG-TS (0x47).
    assert s3.objetos[trozos[0]][0] != 0x47


def test_error_queda_en_el_manifest():
    clave = f"t/{T}/c/{C}/{M}.pdf"
    s3 = S3Falso({clave: b"no es un pdf"})
    d = convertir.convertir(convertir.objeto_de_evento(evento(clave)), s3)
    assert d["estado"] == "error"
    assert b'"error"' in s3.objetos[f"t/{T}/d/{M}/manifest.json"]


def test_ofimatica_acepta_su_clave_y_sin_libreoffice_deja_el_motivo(monkeypatch):
    for ext in ("docx", "pptx", "xlsx"):
        assert convertir.objeto_de_evento(evento(f"t/{T}/c/{C}/{M}.{ext}")).ext == ext
    assert convertir.objeto_de_evento(evento(f"t/{T}/c/{C}/{M}.exe")) is None
    monkeypatch.setattr(convertir, "LO_COMPRIMIDO", "/no/existe/lo.tar.xz")
    monkeypatch.setattr(convertir, "LO_DIR", tempfile.mkdtemp())
    clave = f"t/{T}/c/{C}/{M}.pptx"
    s3 = S3Falso({clave: b"PK\x03\x04 pptx de prueba"})
    d = convertir.convertir(convertir.objeto_de_evento(evento(clave)), s3)
    assert d["estado"] == "error" and "LibreOffice" in d["motivo"], d
