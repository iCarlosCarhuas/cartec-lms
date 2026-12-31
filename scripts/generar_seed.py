#!/usr/bin/env python3
"""Genera seed.sql con IDs fijos (uuid5), para que el seed sea
idempotente: correrlo dos veces no duplica nada (ON CONFLICT DO NOTHING).
Todo lo que crea son DATOS DE EJEMPLO para probar la plataforma."""
import uuid, pathlib

NS = uuid.UUID("5b1f0c3e-6c2a-4b7e-9a51-1c0de0cafe00")
def U(*partes): return str(uuid.uuid5(NS, "/".join(map(str, partes))))
def q(s): return "'" + s.replace("'", "''") + "'"

TENANT = U("tenant", "cartec")
DOCENTE = "ejemplo-docente-cartec"   # perfil de ejemplo (no es un usuario real)

CURSOS = [
  {"clave": "fisica-caida-libre", "cat": "Física", "estado": "publicado",
   "titulo": "Cinemática y caída libre",
   "desc": "Movimiento rectilíneo, gravedad y problemas tipo examen de admisión. [datos de ejemplo]",
   "modulos": [
     ("Movimiento rectilíneo", [("¿Qué es la velocidad?", "video", 8), ("MRU y MRUV con ejemplos", "texto", 12)]),
     ("Caída libre", [("La gravedad y g = 9,8 m/s²", "video", 10), ("Problemas resueltos de caída libre", "texto", 15)]),
   ],
   "preguntas": [
     ("Un objeto se suelta desde el reposo. ¿Qué velocidad tiene después de 2 s? (g = 10 m/s²)",
      ["10 m/s", "20 m/s", "40 m/s", "5 m/s"], [1]),
     ("En caída libre, la aceleración del objeto...",
      ["aumenta con el tiempo", "es constante", "depende de la masa", "es cero en la altura máxima"], [1]),
     ("¿Qué distancia recorre un objeto que cae 3 s desde el reposo? (g = 10 m/s²)",
      ["30 m", "45 m", "90 m", "15 m"], [1]),
   ]},
  {"clave": "matematica-divisibilidad", "cat": "Matemática", "estado": "publicado",
   "titulo": "Divisibilidad y números primos",
   "desc": "Criterios de divisibilidad, MCD, MCM y descomposición en factores primos. [datos de ejemplo]",
   "modulos": [
     ("Criterios de divisibilidad", [("Divisibilidad por 2, 3, 5 y 9", "texto", 10), ("Divisibilidad por 4, 6 y 11", "texto", 10)]),
     ("Primos, MCD y MCM", [("Descomposición en factores primos", "video", 12), ("MCD y MCM en problemas", "texto", 15)]),
   ],
   "preguntas": [
     ("¿Cuál de estos números es divisible por 9?", ["1 234", "2 718", "3 141", "4 445"], [1]),
     ("El MCD de 18 y 24 es:", ["3", "6", "12", "72"], [1]),
     ("¿Cuáles de estos números son primos? (marca todos)", ["21", "23", "29", "33"], [1, 2]),
   ]},
  {"clave": "ciencia-metodo-cientifico", "cat": "Ciencia", "estado": "publicado",
   "titulo": "El método científico en la práctica",
   "desc": "Observar, formular hipótesis, experimentar y comunicar resultados. [datos de ejemplo]",
   "modulos": [
     ("Preguntas e hipótesis", [("Observar y preguntar", "video", 7), ("Cómo escribir una hipótesis", "texto", 9)]),
     ("Experimentos", [("Variables y control", "texto", 11), ("Registrar y presentar datos", "archivo", 10)]),
   ],
   "preguntas": [
     ("Una hipótesis es...", ["un hecho comprobado", "una explicación que se puede poner a prueba", "una opinión", "una ley"], [1]),
     ("La variable que el investigador cambia a propósito es la...", ["dependiente", "controlada", "independiente", "aleatoria"], [2]),
     ("¿Para qué sirve un grupo de control?", ["Para comparar resultados", "Para aumentar la muestra", "Para evitar medir", "No sirve"], [0]),
   ]},
  {"clave": "matematica-triangulos", "cat": "Matemática", "estado": "borrador",
   "titulo": "Triángulos y congruencia (borrador)",
   "desc": "Curso en preparación: solo lo ve su docente. [datos de ejemplo]",
   "modulos": [("Clasificación de triángulos", [("Por sus lados y ángulos", "texto", 10)])],
   "preguntas": []},
]

L = ["-- GENERADO por scripts/generar_seed.py. Datos de EJEMPLO para preview/local.",
     "-- Idempotente: se puede correr varias veces. Amplify lo corre en UNA transacción.",
     f"insert into public.tenants (id, slug, nombre, registro_abierto) values ({q(TENANT)}, 'cartec', 'Academia CARTEC', true) on conflict (id) do nothing;",
     f"insert into public.perfiles (usuario_id, nombre) values ({q(DOCENTE)}, 'Docente de ejemplo') on conflict (usuario_id) do nothing;",
     f"insert into public.membresias (tenant_id, usuario_id, rol) values ({q(TENANT)}, {q(DOCENTE)}, 'docente') on conflict (tenant_id, usuario_id, rol) do nothing;"]
for cat in ["Ciencia", "Matemática", "Física"]:
    L.append(f"insert into public.categorias (id, tenant_id, nombre) values ({q(U('cat', cat))}, {q(TENANT)}, {q(cat)}) on conflict (id) do nothing;")

for c in CURSOS:
    cid = U("curso", c["clave"])
    L.append(f"insert into public.cursos (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado) values "
             f"({q(cid)}, {q(TENANT)}, {q(U('cat', c['cat']))}, {q(DOCENTE)}, {q(c['titulo'])}, {q(c['desc'])}, {q(c['estado'])}) on conflict (id) do nothing;")
    for mi, (mt, lecs) in enumerate(c["modulos"], 1):
        mid = U("mod", c["clave"], mi)
        L.append(f"insert into public.modulos (id, curso_id, titulo, orden) values ({q(mid)}, {q(cid)}, {q(mt)}, {mi}) on conflict (id) do nothing;")
        for li, (lt, tipo, dur) in enumerate(lecs, 1):
            lid = U("lec", c["clave"], mi, li)
            L.append(f"insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values "
                     f"({q(lid)}, {q(mid)}, {q(lt)}, {q(tipo)}, {dur}, {li}) on conflict (id) do nothing;")
            cuerpo = f"## {lt}\n\nContenido de ejemplo de la lección. Reemplázalo por el material real del curso."
            L.append(f"insert into public.contenidos_leccion (leccion_id, cuerpo) values ({q(lid)}, {q(cuerpo)}) on conflict (leccion_id) do nothing;")
    if c["preguntas"]:
        eid = U("eval", c["clave"])
        L.append(f"insert into public.evaluaciones (id, curso_id, titulo, nota_aprobacion, max_intentos) values "
                 f"({q(eid)}, {q(cid)}, {q('Evaluación final: ' + c['titulo'])}, 60, 3) on conflict (id) do nothing;")
        for pi, (enun, ops, correctas) in enumerate(c["preguntas"], 1):
            pid = U("preg", c["clave"], pi)
            L.append(f"insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ({q(pid)}, {q(eid)}, {q(enun)}, 1, {pi}) on conflict (id) do nothing;")
            for oi, texto in enumerate(ops):
                oid = U("op", c["clave"], pi, oi)
                L.append(f"insert into public.opciones (id, pregunta_id, texto, orden) values ({q(oid)}, {q(pid)}, {q(texto)}, {oi + 1}) on conflict (id) do nothing;")
                if oi in correctas:
                    L.append(f"insert into public.respuestas_correctas (pregunta_id, opcion_id) values ({q(pid)}, {q(oid)}) on conflict (pregunta_id, opcion_id) do nothing;")
out = pathlib.Path(__file__).resolve().parent.parent / "seed.sql"   # Amplify lo busca aquí: aws amplifygen3 backend seed
out.write_text("\n".join(L) + "\n", encoding="utf-8")
print("escrito", out)
