-- GENERADO por scripts/generar_seed.py. Datos de EJEMPLO para preview/local.
-- Idempotente: se puede correr varias veces. Amplify lo corre en UNA transacción.
insert into public.tenants (id, slug, nombre, registro_abierto) values ('02e3e1e7-b507-58c9-80ed-112cc0719d84', 'cartec', 'Academia CARTEC', true) on conflict (id) do nothing;
insert into public.perfiles (usuario_id, nombre) values ('ejemplo-docente-cartec', 'Docente de ejemplo') on conflict (usuario_id) do nothing;
insert into public.membresias (tenant_id, usuario_id, rol) values ('02e3e1e7-b507-58c9-80ed-112cc0719d84', 'ejemplo-docente-cartec', 'docente') on conflict (tenant_id, usuario_id, rol) do nothing;
insert into public.categorias (id, tenant_id, nombre) values ('e1890181-b3e3-5e4c-a321-767c7cd61734', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Ciencia') on conflict (id) do nothing;
insert into public.categorias (id, tenant_id, nombre) values ('91076109-56fb-584f-b505-4dfa0e0e40fa', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Matemática') on conflict (id) do nothing;
insert into public.categorias (id, tenant_id, nombre) values ('32decaa6-7faf-5f04-a300-cb691ea32e2e', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Física') on conflict (id) do nothing;
insert into public.cursos (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado) values ('0b929297-166d-52d0-b44d-d95e0cd7328f', '02e3e1e7-b507-58c9-80ed-112cc0719d84', '32decaa6-7faf-5f04-a300-cb691ea32e2e', 'ejemplo-docente-cartec', 'Cinemática y caída libre', 'Movimiento rectilíneo, gravedad y problemas tipo examen de admisión. [datos de ejemplo]', 'publicado') on conflict (id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('49394ae1-62f2-544f-b451-4658a2cec04e', '0b929297-166d-52d0-b44d-d95e0cd7328f', 'Movimiento rectilíneo', 1) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('0a6fb1f7-5846-5be7-a55a-be84524afa28', '49394ae1-62f2-544f-b451-4658a2cec04e', '¿Qué es la velocidad?', 'video', 8, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('0a6fb1f7-5846-5be7-a55a-be84524afa28', '## ¿Qué es la velocidad?

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('879d0107-2240-56d9-8a47-44cfe7a51de6', '49394ae1-62f2-544f-b451-4658a2cec04e', 'MRU y MRUV con ejemplos', 'texto', 12, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('879d0107-2240-56d9-8a47-44cfe7a51de6', '## MRU y MRUV con ejemplos

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('030104b2-7c49-525e-842f-fe696cca138a', '0b929297-166d-52d0-b44d-d95e0cd7328f', 'Caída libre', 2) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('b20f14c6-4467-5ccc-ac85-c66336bf72e5', '030104b2-7c49-525e-842f-fe696cca138a', 'La gravedad y g = 9,8 m/s²', 'video', 10, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('b20f14c6-4467-5ccc-ac85-c66336bf72e5', '## La gravedad y g = 9,8 m/s²

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('8dae2b16-e8bf-57ed-9e0e-05aa6a63f040', '030104b2-7c49-525e-842f-fe696cca138a', 'Problemas resueltos de caída libre', 'texto', 15, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('8dae2b16-e8bf-57ed-9e0e-05aa6a63f040', '## Problemas resueltos de caída libre

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.evaluaciones (id, curso_id, titulo, nota_aprobacion, max_intentos) values ('d8ab5c08-6edb-5c24-ac4f-3a722c3208c3', '0b929297-166d-52d0-b44d-d95e0cd7328f', 'Evaluación final: Cinemática y caída libre', 60, 3) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('bb37d5b4-f152-517d-a9f2-424a09708aa8', 'd8ab5c08-6edb-5c24-ac4f-3a722c3208c3', 'Un objeto se suelta desde el reposo. ¿Qué velocidad tiene después de 2 s? (g = 10 m/s²)', 1, 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('a7d40dd4-0db9-50d1-a224-f0bfe30868ea', 'bb37d5b4-f152-517d-a9f2-424a09708aa8', '10 m/s', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('bd8151a7-ed72-5a49-922c-ca60d467ab06', 'bb37d5b4-f152-517d-a9f2-424a09708aa8', '20 m/s', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('bb37d5b4-f152-517d-a9f2-424a09708aa8', 'bd8151a7-ed72-5a49-922c-ca60d467ab06') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('da620411-1bd7-514a-ba01-3c940f705fc9', 'bb37d5b4-f152-517d-a9f2-424a09708aa8', '40 m/s', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('a74812e5-96cd-5d83-8c1c-68da0fef9e88', 'bb37d5b4-f152-517d-a9f2-424a09708aa8', '5 m/s', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('b7862d1c-f276-5242-9194-f2c07434f173', 'd8ab5c08-6edb-5c24-ac4f-3a722c3208c3', 'En caída libre, la aceleración del objeto...', 1, 2) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('531de803-d53d-52ce-addd-7106661f699a', 'b7862d1c-f276-5242-9194-f2c07434f173', 'aumenta con el tiempo', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('5334be75-93dc-58b5-90b3-371c9039c893', 'b7862d1c-f276-5242-9194-f2c07434f173', 'es constante', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('b7862d1c-f276-5242-9194-f2c07434f173', '5334be75-93dc-58b5-90b3-371c9039c893') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('83f78c26-e272-5319-a917-c39065c15ee9', 'b7862d1c-f276-5242-9194-f2c07434f173', 'depende de la masa', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('845fb07b-0768-54bf-b628-b65cdb65cd7b', 'b7862d1c-f276-5242-9194-f2c07434f173', 'es cero en la altura máxima', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('7408272b-390e-5526-82c8-b5491f858f8a', 'd8ab5c08-6edb-5c24-ac4f-3a722c3208c3', '¿Qué distancia recorre un objeto que cae 3 s desde el reposo? (g = 10 m/s²)', 1, 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('56f38a2a-19c6-5822-93f5-3562b9e80032', '7408272b-390e-5526-82c8-b5491f858f8a', '30 m', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('3800c5c7-6204-575e-b42c-b33297c35a34', '7408272b-390e-5526-82c8-b5491f858f8a', '45 m', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('7408272b-390e-5526-82c8-b5491f858f8a', '3800c5c7-6204-575e-b42c-b33297c35a34') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('c0422780-9107-5191-91ed-5499acbb933b', '7408272b-390e-5526-82c8-b5491f858f8a', '90 m', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('ecd4b2a0-dddd-593a-8175-290cf09441be', '7408272b-390e-5526-82c8-b5491f858f8a', '15 m', 4) on conflict (id) do nothing;
insert into public.cursos (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado) values ('21764135-a822-5261-b9c5-1747a3b4dbe4', '02e3e1e7-b507-58c9-80ed-112cc0719d84', '91076109-56fb-584f-b505-4dfa0e0e40fa', 'ejemplo-docente-cartec', 'Divisibilidad y números primos', 'Criterios de divisibilidad, MCD, MCM y descomposición en factores primos. [datos de ejemplo]', 'publicado') on conflict (id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('e223eb6f-4fcd-5f34-9bf5-186941541f78', '21764135-a822-5261-b9c5-1747a3b4dbe4', 'Criterios de divisibilidad', 1) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('eb4dc68b-a91e-5135-914e-ef3e56cfd8c4', 'e223eb6f-4fcd-5f34-9bf5-186941541f78', 'Divisibilidad por 2, 3, 5 y 9', 'texto', 10, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('eb4dc68b-a91e-5135-914e-ef3e56cfd8c4', '## Divisibilidad por 2, 3, 5 y 9

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('22f18ca1-512f-5fa9-b79d-f8078c070a65', 'e223eb6f-4fcd-5f34-9bf5-186941541f78', 'Divisibilidad por 4, 6 y 11', 'texto', 10, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('22f18ca1-512f-5fa9-b79d-f8078c070a65', '## Divisibilidad por 4, 6 y 11

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('13171283-060d-5ef6-acc6-cf2655801d53', '21764135-a822-5261-b9c5-1747a3b4dbe4', 'Primos, MCD y MCM', 2) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('8cd5f95e-d589-58e1-923d-c1cc6d30b534', '13171283-060d-5ef6-acc6-cf2655801d53', 'Descomposición en factores primos', 'video', 12, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('8cd5f95e-d589-58e1-923d-c1cc6d30b534', '## Descomposición en factores primos

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('0ead53b5-b309-587c-93c4-989468e2c122', '13171283-060d-5ef6-acc6-cf2655801d53', 'MCD y MCM en problemas', 'texto', 15, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('0ead53b5-b309-587c-93c4-989468e2c122', '## MCD y MCM en problemas

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.evaluaciones (id, curso_id, titulo, nota_aprobacion, max_intentos) values ('e35a36ae-5cdf-5239-a0b6-a0bc148ef9c7', '21764135-a822-5261-b9c5-1747a3b4dbe4', 'Evaluación final: Divisibilidad y números primos', 60, 3) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('14611dcd-3d3e-5159-af12-f44455d46f3d', 'e35a36ae-5cdf-5239-a0b6-a0bc148ef9c7', '¿Cuál de estos números es divisible por 9?', 1, 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('feeb0aa6-b2a9-5561-93b3-86fa711d0967', '14611dcd-3d3e-5159-af12-f44455d46f3d', '1 234', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('2e7d716c-717d-51e6-a43c-98dca718c3ae', '14611dcd-3d3e-5159-af12-f44455d46f3d', '2 718', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('14611dcd-3d3e-5159-af12-f44455d46f3d', '2e7d716c-717d-51e6-a43c-98dca718c3ae') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('e4bf5162-430c-5781-8ab6-187c7d67e285', '14611dcd-3d3e-5159-af12-f44455d46f3d', '3 141', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('a65d10ef-9644-5b2a-815f-768ccce9cf09', '14611dcd-3d3e-5159-af12-f44455d46f3d', '4 445', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('d91692d7-96e0-5b75-82ef-1c3129d717d1', 'e35a36ae-5cdf-5239-a0b6-a0bc148ef9c7', 'El MCD de 18 y 24 es:', 1, 2) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('c524483b-194b-5d39-b2ce-92ae4446fc4b', 'd91692d7-96e0-5b75-82ef-1c3129d717d1', '3', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('3ed7596d-7259-50d2-8cd0-b77232b8abf9', 'd91692d7-96e0-5b75-82ef-1c3129d717d1', '6', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('d91692d7-96e0-5b75-82ef-1c3129d717d1', '3ed7596d-7259-50d2-8cd0-b77232b8abf9') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('df2be1f6-f8e6-534c-b0fe-c1093d89840c', 'd91692d7-96e0-5b75-82ef-1c3129d717d1', '12', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('9dcf74e9-abcf-50cd-9460-7cef1ac209fc', 'd91692d7-96e0-5b75-82ef-1c3129d717d1', '72', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('04d27290-25f0-50d6-ae61-fa075230968c', 'e35a36ae-5cdf-5239-a0b6-a0bc148ef9c7', '¿Cuáles de estos números son primos? (marca todos)', 1, 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('8aab326f-0f89-51d2-8a55-e37864ecbef8', '04d27290-25f0-50d6-ae61-fa075230968c', '21', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('00dbf1da-3dbd-5028-9e6f-996c327fec01', '04d27290-25f0-50d6-ae61-fa075230968c', '23', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('04d27290-25f0-50d6-ae61-fa075230968c', '00dbf1da-3dbd-5028-9e6f-996c327fec01') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('22a07673-3de7-57c6-ba12-59067a1c9e94', '04d27290-25f0-50d6-ae61-fa075230968c', '29', 3) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('04d27290-25f0-50d6-ae61-fa075230968c', '22a07673-3de7-57c6-ba12-59067a1c9e94') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('561bdfa2-15cb-5ed3-8ed4-dc6584d1a098', '04d27290-25f0-50d6-ae61-fa075230968c', '33', 4) on conflict (id) do nothing;
insert into public.cursos (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado) values ('da311ba0-0105-54f0-b6cd-91a174c67730', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'e1890181-b3e3-5e4c-a321-767c7cd61734', 'ejemplo-docente-cartec', 'El método científico en la práctica', 'Observar, formular hipótesis, experimentar y comunicar resultados. [datos de ejemplo]', 'publicado') on conflict (id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('7967a4b6-bb53-581f-a209-632d752b79f9', 'da311ba0-0105-54f0-b6cd-91a174c67730', 'Preguntas e hipótesis', 1) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('b4cd2159-7f1c-5660-8d8c-32de90d1fcab', '7967a4b6-bb53-581f-a209-632d752b79f9', 'Observar y preguntar', 'video', 7, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('b4cd2159-7f1c-5660-8d8c-32de90d1fcab', '## Observar y preguntar

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('7176ffd9-f735-54ea-93e7-4f99480f1d47', '7967a4b6-bb53-581f-a209-632d752b79f9', 'Cómo escribir una hipótesis', 'texto', 9, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('7176ffd9-f735-54ea-93e7-4f99480f1d47', '## Cómo escribir una hipótesis

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('8aae9d9a-1020-5a17-a556-19899a7c7689', 'da311ba0-0105-54f0-b6cd-91a174c67730', 'Experimentos', 2) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('78244718-b0f2-5341-90f5-2678fdb00dd5', '8aae9d9a-1020-5a17-a556-19899a7c7689', 'Variables y control', 'texto', 11, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('78244718-b0f2-5341-90f5-2678fdb00dd5', '## Variables y control

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('4c5ecb0e-96b0-5229-88b4-03cb8cc7417f', '8aae9d9a-1020-5a17-a556-19899a7c7689', 'Registrar y presentar datos', 'archivo', 10, 2) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('4c5ecb0e-96b0-5229-88b4-03cb8cc7417f', '## Registrar y presentar datos

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
insert into public.evaluaciones (id, curso_id, titulo, nota_aprobacion, max_intentos) values ('7db5bfa4-eecf-5373-a108-9c2bcad8998f', 'da311ba0-0105-54f0-b6cd-91a174c67730', 'Evaluación final: El método científico en la práctica', 60, 3) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', '7db5bfa4-eecf-5373-a108-9c2bcad8998f', 'Una hipótesis es...', 1, 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('745a5306-8b67-529a-9b65-4db41785f6ba', '71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', 'un hecho comprobado', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('0b983e1f-e413-5af9-bd3e-5851342d72be', '71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', 'una explicación que se puede poner a prueba', 2) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', '0b983e1f-e413-5af9-bd3e-5851342d72be') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('d4b652c5-5071-574e-be8e-0e7236689227', '71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', 'una opinión', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('67a63149-74df-591c-9a53-d4a065a3f6de', '71d7b3f8-0e07-51b5-9ad4-e6afad1a2841', 'una ley', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('65a653c5-7149-5d86-a327-aa18b52d1e01', '7db5bfa4-eecf-5373-a108-9c2bcad8998f', 'La variable que el investigador cambia a propósito es la...', 1, 2) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('4d918bd1-f52a-56ae-ab7a-6e17915f1dda', '65a653c5-7149-5d86-a327-aa18b52d1e01', 'dependiente', 1) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('488b0092-614b-5379-bdb5-23294fd70ce0', '65a653c5-7149-5d86-a327-aa18b52d1e01', 'controlada', 2) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('497ec208-2370-53ad-97e3-1721c5be9743', '65a653c5-7149-5d86-a327-aa18b52d1e01', 'independiente', 3) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('65a653c5-7149-5d86-a327-aa18b52d1e01', '497ec208-2370-53ad-97e3-1721c5be9743') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('789bdbcd-5636-5f1c-9ba5-628f244b71d5', '65a653c5-7149-5d86-a327-aa18b52d1e01', 'aleatoria', 4) on conflict (id) do nothing;
insert into public.preguntas (id, evaluacion_id, enunciado, puntaje, orden) values ('879ad4df-e23b-57ec-b931-d5292df60e40', '7db5bfa4-eecf-5373-a108-9c2bcad8998f', '¿Para qué sirve un grupo de control?', 1, 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('37abc900-44db-55ef-b290-3b4754b51e25', '879ad4df-e23b-57ec-b931-d5292df60e40', 'Para comparar resultados', 1) on conflict (id) do nothing;
insert into public.respuestas_correctas (pregunta_id, opcion_id) values ('879ad4df-e23b-57ec-b931-d5292df60e40', '37abc900-44db-55ef-b290-3b4754b51e25') on conflict (pregunta_id, opcion_id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('33f34903-3283-5b65-9387-030d9a3fcb16', '879ad4df-e23b-57ec-b931-d5292df60e40', 'Para aumentar la muestra', 2) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('4580f81e-6b61-556a-a8e6-941293976750', '879ad4df-e23b-57ec-b931-d5292df60e40', 'Para evitar medir', 3) on conflict (id) do nothing;
insert into public.opciones (id, pregunta_id, texto, orden) values ('f6c56a64-05a7-5055-ab82-a0fa3505a10b', '879ad4df-e23b-57ec-b931-d5292df60e40', 'No sirve', 4) on conflict (id) do nothing;
insert into public.cursos (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado) values ('cb52dafd-456a-5191-8146-afa95baaa3cf', '02e3e1e7-b507-58c9-80ed-112cc0719d84', '91076109-56fb-584f-b505-4dfa0e0e40fa', 'ejemplo-docente-cartec', 'Triángulos y congruencia (borrador)', 'Curso en preparación: solo lo ve su docente. [datos de ejemplo]', 'borrador') on conflict (id) do nothing;
insert into public.modulos (id, curso_id, titulo, orden) values ('c60e6699-961c-5783-b937-a1bc5568b58e', 'cb52dafd-456a-5191-8146-afa95baaa3cf', 'Clasificación de triángulos', 1) on conflict (id) do nothing;
insert into public.lecciones (id, modulo_id, titulo, tipo, duracion_min, orden) values ('c230063a-9201-599a-bd08-8cdba73cd963', 'c60e6699-961c-5783-b937-a1bc5568b58e', 'Por sus lados y ángulos', 'texto', 10, 1) on conflict (id) do nothing;
insert into public.contenidos_leccion (leccion_id, cuerpo) values ('c230063a-9201-599a-bd08-8cdba73cd963', '## Por sus lados y ángulos

Contenido de ejemplo de la lección. Reemplázalo por el material real del curso.') on conflict (leccion_id) do nothing;
