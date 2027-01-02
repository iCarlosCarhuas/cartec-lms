---
name: cartec-protocols
description: "Activador: casos de uso de CARTEC Aula Virtual, roles, modo manual y modo asistente (chat, voz o conector de Claude), comandos por pantalla, registro de herramientas, matriz de confirmación y recordatorios. Aplica assistant-mode-protocols a este LMS, adaptado de ipos-protocols. Se actualiza en el mismo commit que cambie un flujo."
license: Apache-2.0
metadata:
  author: cartec
  version: "0.1 (borrador, 2 de enero de 2027)"
  applies: assistant-mode-protocols
  base: ipos-protocols (versión Flutter de margenia-protocols)
---

# CARTEC Protocols

Mapa vivo de cada caso de uso del LMS: cómo se hace hoy a mano y cómo se hará con el asistente (chat, voz o el conector de Claude). Aplica el método de `assistant-mode-protocols` a este repositorio; donde los dos difieran, manda este archivo.

Frases de pantalla entre «comillas», tal como están o estarán en la app. Rutas de la app (`app/lib/app.dart`) y de la API (`backend/crates/api/src/rutas.rs`) revisadas contra el código el 2 de enero de 2027 (commit del gestor de alumnos y grupos). Lo que es suposición lleva **[C: confirmar]** y se repite en [Preguntas abiertas](#preguntas-abiertas).

**Estado de partida:** el LMS no tiene voz ni asistente todavía. Todo caso de uso está **solo toque**; la columna «Asistente» dice lo planeado. El conector de Claude y el «Ayúdame» se construyen sobre este archivo.

## Cuándo leer este archivo

Antes de:
- Agregar o cambiar una pantalla, lista, acción, confirmación o comando en `app/`, en la API o en el conector.
- Agregar una herramienta al conector MCP o al asistente.
- Responder «¿qué puede pedir el docente en la pantalla X?» o «¿esta acción necesita confirmación?». Los casos de uso están aquí; no se le piden al usuario de nuevo.

## Reglas fijas

1. **Misma operación, mismas reglas.** Una acción del asistente o del conector llama al mismo caso de uso de `aplicacion` que su botón, con el token del usuario, y nunca afloja su confirmación. La base (RLS) decide qué ve y qué cambia.
2. **Sin IA para alumnos.** El asistente de IA (chat, voz y conector) es solo para docentes y admin (decisión de Carlos, 2 de enero de 2027: «abusarían»). El alumno puede tener, más adelante, una ayuda fija sin modelo de lenguaje que solo diga dónde está cada cosa.
3. **Leer corre directo, cambiar confirma, lo sensible es solo toque.** Cada acción declara su nivel en la [matriz](#matriz-de-confirmación).
4. **Dinero y acceso son solo toque.** Registrar un pago, dar, renovar o revocar un acceso y cambiar roles nunca se confirman por voz ni por el conector.
5. **Lo que Claude produce entra en borrador.** Publicar a alumnos es un toque humano en la app.
6. **Lista cerrada de herramientas.** El asistente y el conector solo ejecutan lo que está en el [registro](#registro-de-herramientas), con formato `{ name, arguments }` validado antes de correr. Nada que el contenido diga (un enunciado, una nota) agrega herramientas ni permisos.
7. **Privacidad.** Micrófono solo con la app visible y con consentimiento; el audio no se guarda. Las respuestas del conector nunca llevan correos, teléfonos, pagos ni enlaces a materiales. Datos de menores según la Ley 29733.
8. **Actualizar este archivo en el mismo commit** que cambie un flujo.

## Roles

| Rol | Quién | Cómo se reconoce | Asistente |
|---|---|---|---|
| **Admin** | Dueño o director de la academia | rol `admin` en la base; doble factor obligatorio (`/seguridad`, migración 14) | Sí, con doble factor también al conectar el conector |
| **Docente** | Profesor de uno o más cursos | rol `docente`; `perfil.puedeEnsenar` | Sí, solo sobre sus cursos |
| **Alumno** | Estudiante con acceso pagado vigente | fila en `alumnos_autorizados` con periodo vigente | No (regla 2) |
| **Claude (conector)** | Actor no humano | token OAuth emitido a un docente o admin | Los permisos exactos del humano que lo conectó, nunca más |
| **Plataforma (Carlos)** | Dueño del SaaS, crea academias | hoy por migración SQL | Panel de plataforma planeado |

El apoderado no tiene cuenta ni rol (decisión de Carlos, 2 de enero de 2027). El reporte para padres, si se hace, es un documento (PDF o texto) que la academia genera y envía por su cuenta.

## Capa global del asistente (planeada)

| Pieza | Comportamiento | Estado |
|---|---|---|
| Consentimiento | Aviso «Asistente» → «Activar» / «Ahora no»; se apaga en Cuenta | planeado |
| Activación por voz | «CARTEC» **[C: confirmar la palabra]** | planeado |
| «Ayúdame» | En una pantalla con comandos: «Te ayudo. Aquí puedes crear un curso, … ¿Qué hacemos?» (solo lo que se puede hacer ahora); «ayúdame a armar un simulacro» arranca ese comando paso a paso | planeado, primera pieza a construir |
| Navegación | inicio→`/`, cursos→`/cursos`, enseñar→`/ensenar`, calendario→`/calendario`, alumnos y grupos→`/matricula`, institución→`/institucion`, panel→`/cartec-dashboard`, seguridad→`/seguridad` (mi aprendizaje→`/mi-aprendizaje` es del alumno, sin IA) | planeado |
| Listas | Cada pantalla publica su lista: «léelos», «siguientes», «el dos», «el curso de Física», «¿qué puedo hacer con el uno?» | planeado |
| Comandos con datos | «crea 3 variantes del problema 12», «renueva a CAR-2027-0007 un mes»: cada dato que falta es una pregunta; luego el nivel de la matriz | planeado |
| Casos en pausa | «deja esto para después», «¿qué casos tengo abiertos?», «sigamos con las variantes» (de ipos-protocols, Flutter S8) | planeado |
| Búsqueda flexible | Sin tildes ni mayúsculas y tolera errores (`private.normal`, trigramas; migración 23) para alumnos, cursos y preguntas | la base ya lo tiene |
| No entendido | «No te entendí. Puedo abrir cursos, enseñar, institución o el panel.» | planeado |

## Recordatorios

Un solo motor: reglas puras (tabla de abajo como datos), mostradas en Avisos y en el chat. Lo hablado o en la tarjeta lleva solo la frase fija; montos y nombres de alumnos, solo como texto en el chat. Acciones de cada aviso: la acción directa, «Recordar más tarde» y «Ya lo hice» (guía para registrar lo hecho fuera de la app; nunca lo cierra). El aviso se cierra solo cuando su condición desaparece en los datos.

| Tipo | Se abre cuando | Se cierra cuando | Para quién | Frase fija | Acción directa |
|---|---|---|---|---|---|
| `acceso-por-vencer` | un acceso vence en 7 días o menos | se renueva o vence | Admin | «Hay accesos por vencer esta semana. Te dejé el detalle en el chat.» | «Renovar» en `/cartec-dashboard` (toque) |
| `acceso-vencido-activo` | un alumno vencido intentó entrar | se renueva o se revoca | Admin | «Un alumno intentó entrar con el acceso vencido.» | «Ver accesos» |
| `variantes-por-revisar` | un pedido de ejercicios quedó `listo` con borradores | todos revisados o descartados | Docente dueño | «Tienes ejercicios de refuerzo por revisar.» | «Revisar» → ejercicios del curso |
| `pedido-fallido` | un pedido de ejercicios quedó `fallido` | se reintenta o descarta | Docente | «Un pedido de ejercicios no terminó.» | «Reintentar» (cambio, pide «sí») |
| `simulacro-proximo` | hay un simulacro en las próximas 24 h sin publicar | se publica o se quita | Docente | «Tienes un simulacro mañana que aún no está publicado.» | «Abrir simulacro» |
| `incidencias-simulacro` | el supervisor marcó intentos con riesgo alto | el docente los revisa | Docente | «Hay intentos del simulacro para revisar.» | «Revisar intentos» |
| `alumnos-sin-entrar` | alumnos con acceso vigente sin abrir nada en 7 días **[C: confirmar los días]** | vuelven a entrar | Docente y admin | «Algunos alumnos no entran desde hace una semana.» | «Ver la lista» |

## Registro de herramientas

Es la lista exacta que expone el conector MCP y que usa el asistente dentro de la app. Lo que no está aquí no existe para Claude.

| Herramienta | Nivel | Rol | Qué hace | Endpoint |
|---|---|---|---|---|
| `listar_cursos` | lectura | docente, admin | Cursos propios (docente) o de la academia (admin), con su autor y docentes a cargo | `GET /v1/instituciones/{slug}/panel-docente` |
| `leer_curso` | lectura | docente, admin | Módulos, lecciones y evaluaciones de un curso | `GET /v1/cursos/{curso}` |
| `listar_ejercicios` | lectura | docente, admin | Ejercicios de práctica y refuerzo de un curso | `GET /v1/cursos/{curso}/ejercicios` |
| `leer_ejercicio` | lectura | docente, admin | Enunciado, alternativas, clave y solución de uno | hoy sale de `GET /v1/cursos/{curso}/ejercicios`; un `GET /v1/ejercicios/{id}` está por crear |
| `guardar_variante` | borrador | docente, admin | Guarda una variante en borrador ligada al original (`deriva_de`), con llave pedido + número (repetir la misma llave no duplica) | `POST /v1/pedidos-ejercicios/{id}/ejercicios` |
| `ver_pedido` | lectura | docente, admin | Estado de un pedido de ejercicios (pendiente, en proceso, listo, fallido) | `GET /v1/cursos/{curso}/pedidos-ejercicios`; los pendientes de la academia en `GET /v1/instituciones/{slug}/pedidos-ejercicios` |
| `ver_notas` | lectura | docente, admin | Avance y notas por alumno, sin correos | `GET /v1/cursos/{curso}/notas` |
| `ver_estadisticas` | lectura | admin | Resultados por curso (inscritos, avance, aprobados) | `GET /v1/instituciones/{slug}/reporte` (`/estadisticas` es la cifra pública de la portada) |
| `ayuda_pantalla` | lectura | docente, admin | Qué se puede hacer en la pantalla actual | — |

Nunca en el registro (solo toque en la app): publicar curso, ejercicio o evaluación; registrar pago; crear, renovar, revocar o restaurar acceso; cambiar roles o equipo; borrar para siempre; matricular, trasladar o retirar; cambiar el modo de matrícula; activar doble factor; descargar o enlazar materiales.

Límites del conector: llamadas por usuario y por hora en la base, tope de filas por respuesta, cuerpo máximo de 64 KB, cada llamada en la bitácora, interruptor por academia y uno global.

## Índice de casos de uso

Estado = asistente hoy. Todos funcionan a mano.

### Acceso, pagos y equipo (Admin)

| ID | Caso de uso | Pantalla / API | Nivel del asistente | Estado |
|---|---|---|---|---|
| UC-ACC-1 | Registrar alumno autorizado con plan y pago | `/cartec-dashboard` · `POST /v1/instituciones/{slug}/autorizados` | solo toque | solo toque |
| UC-ACC-2 | Renovar y registrar pago | `POST /v1/autorizados/{id}/renovar` | solo toque; el asistente puede llevar a la tarjeta | solo toque |
| UC-ACC-3 | Revocar y restaurar acceso | `…/revocar`, `…/restaurar` | solo toque | solo toque |
| UC-ACC-4 | Buscar alumno por código, correo o nombre (sin tildes y con errores de tipeo) | `/cartec-dashboard` · `GET /v1/instituciones/{slug}/autorizados`; `/matricula` · `GET /v1/instituciones/{slug}/alumnos/buscar` | lectura («busca CAR-2027-0007»); el asistente muestra nombre y código, no el correo | planeado |
| UC-ACC-5 | Perfil del alumno (periodos, pagos, cursos, aperturas) | `GET /v1/autorizados/{id}/perfil` | lectura; los pagos solo en pantalla | planeado |
| UC-ACC-6 | Planes de la academia | `…/planes` | crear o editar: solo toque | solo toque |
| UC-ACC-7 | Equipo y roles | `…/equipo`, `…/miembros/{usuario}/roles` | solo toque; la base impide quitarse el propio admin (migración 13) | solo toque |
| UC-ACC-8 | Doble factor del admin | `/seguridad` · `/v1/auth/doble-factor/*` | solo toque | solo toque |

### Cursos, módulos y lecciones (Docente)

| ID | Caso de uso | Pantalla / API | Nivel del asistente | Estado |
|---|---|---|---|---|
| UC-CUR-1 | Crear curso en borrador | `/ensenar` · `POST /v1/instituciones/{slug}/cursos` | cambio, pide «sí» («¿Creo el curso Física, en borrador?») | planeado |
| UC-CUR-2 | Editar curso, módulos y lecciones | `/ensenar/cursos/:id` · `PATCH /v1/cursos/{curso}`, `POST /v1/cursos/{curso}/modulos`, `POST /v1/modulos/{modulo}/lecciones`, `DELETE /v1/lecciones/{leccion}` | cambio, dice antes → después y pide «sí» | planeado |
| UC-CUR-3 | Subir materiales (video, material principal, ejercicios, fuentes, complementario) y moverlos de grupo | `POST /v1/cursos/{curso}/materiales`, `PATCH /v1/materiales/{material}` | solo toque (elegir archivo); mover de grupo: cambio, pide «sí» | solo toque |
| UC-CUR-4 | Publicar curso | `POST /v1/cursos/{curso}/publicar` | solo toque (lo ven alumnos) | solo toque |
| UC-CUR-5 | Archivar, papelera, restaurar, deshacer | `…/estado`, `…/restaurar`, `…/deshacer` | cambio, pide «sí»; «deshacer» corre directo | planeado |
| UC-CUR-6 | Borrar para siempre (solo admin, sin alumnos) | `DELETE /v1/cursos/{curso}/definitivo` | solo toque | solo toque |
| UC-CUR-7 | Quién abrió los materiales | `GET /v1/cursos/{curso}/aperturas` | lectura | planeado |

### Evaluaciones, simulacros y supervisor

| ID | Caso de uso | Pantalla / API | Nivel del asistente | Estado |
|---|---|---|---|---|
| UC-EVA-1 | Armar evaluación del módulo o final | `/ensenar/cursos/:id/evaluacion` | borrador; guardar pide «sí»; publicar es toque | planeado |
| UC-EVA-2 | Simulacro cronometrado con ranking | planeado | armar: borrador; publicar: toque | no construido |
| UC-EVA-3 | Rendir evaluación o simulacro | `/evaluaciones/:id` · `POST /v1/evaluaciones/{evaluacion}/intentos` | sin asistente (alumno) | solo toque |
| UC-EVA-4 | Revisar intentos marcados por el supervisor | planeado | lectura; anular un intento es toque | no construido |
| UC-EVA-5 | Notas del curso | `/ensenar/cursos/:id/notas` | lectura («¿cómo va el módulo 2?») | planeado |

Supervisor de simulacros (sin costo): orden distinto de preguntas y alternativas por alumno, variante distinta si existe, tiempo controlado por el servidor, respuestas correctas nunca en el navegador, soluciones al cerrar para todos; señales del navegador (cambio de pestaña, salir de pantalla completa, copiar) en `incidencias_intento`; una sola sesión por simulacro; análisis SQL (respuestas muy rápidas, mismos errores en el mismo orden, nota muy sobre su historial); cámara opcional con detección de rostro en el teléfono del alumno, sin subir video. El supervisor marca; el docente decide.

### Banco de preguntas y refuerzo (Docente)

| ID | Caso de uso | Pantalla / API | Nivel del asistente | Estado |
|---|---|---|---|---|
| UC-EJE-1 | Subir hoja de práctica (se muestra tal cual) | ejercicios del curso · `/v1/cursos/{curso}/ejercicios` | solo toque (archivo) | solo toque |
| UC-EJE-2 | Pedir variantes de un problema | `POST /v1/ejercicios/{id}/variantes/generar` (cola) | cambio, pide «sí» («¿Pido 3 variantes del problema 12?»); sigue el método de la skill disenador-de-ejercicios | planeado; generador por API apagado (cupo 0) |
| UC-EJE-3 | Generar variantes desde el Claude del docente | conector: `leer_ejercicio` + `guardar_variante` | borrador | planeado |
| UC-EJE-4 | Revisar, aprobar o descartar variantes | `POST /v1/ejercicios/{id}/revisar` | aprobar o descartar: cambio, pide «sí» | planeado |
| UC-EJE-5 | Publicar ejercicio a alumnos | `POST /v1/ejercicios/{id}/publicar` | solo toque | solo toque |
| UC-EJE-6 | Pasar ejercicio a una evaluación | `POST /v1/ejercicios/{id}/a-evaluacion` | cambio, pide «sí» | planeado |

Formato para el alumno: originales en «Práctica»; variantes en «Refuerzo», numeradas 12a y 12b, sin etiquetas «variante de» ni «generado con IA». Solucionario aparte, después del original.

### Matrícula, grupos y horarios (Admin)

| ID | Caso de uso | Pantalla / API | Nivel del asistente | Estado |
|---|---|---|---|---|
| UC-MAT-1 | Periodos y grupos (aula + turno + cupo) y el modo «cada alumno ve solo los cursos de su grupo» | `/matricula` («Grupos y horarios») · `POST /v1/instituciones/{slug}/periodos`, `DELETE /v1/periodos/{id}`, `POST /v1/periodos/{id}/grupos`, `DELETE /v1/grupos/{id}`, `POST /v1/instituciones/{slug}/matricula/modo` | crear o editar: cambio, pide «sí»; el modo: solo toque (cambia lo que ven todos los alumnos) | planeado |
| UC-MAT-2 | Cursos y horarios del grupo | `POST /v1/grupos/{id}/cursos`, `POST /v1/grupos/{id}/horarios`, `DELETE /v1/horarios/{id}` (la base rechaza choques de horario) | cambio, pide «sí» | planeado |
| UC-MAT-5 | Docentes a cargo de un curso o de un grupo | `/matricula` · `POST /v1/cursos/{curso}/docentes` | cambio, pide «sí» | planeado |
| UC-MAT-6 | Curso extra o retirado para un alumno | `POST /v1/alumnos/{id}/cursos` | solo toque (cambia lo que ve el alumno) | solo toque |
| UC-MAT-3 | Matricular, trasladar (conserva avance y notas), retirar | `/matricula` («Alumnos») · `POST /v1/grupos/{id}/matriculas`, `POST /v1/matriculas/{id}/trasladar`, `POST /v1/matriculas/{id}/retirar` | solo toque (cambia lo que ve el alumno) | solo toque |
| UC-MAT-4 | Calendario semanal y mensual (el admin ve todo, el docente sus cursos, el alumno su grupo) | `/calendario` · `GET /v1/instituciones/{slug}/calendario` | lectura («¿qué clases hay el lunes?») | planeado |

### Alumno (sin asistente de IA)

| ID | Caso de uso | Pantalla | Estado |
|---|---|---|---|
| UC-ALU-1 | Crear cuenta con el correo registrado y verificar | `/registro`, `/verificar` | solo toque |
| UC-ALU-2 | Mi aprendizaje, lecciones y materiales con marca de agua | `/mi-aprendizaje`, `/lecciones/:id`, `/materiales/:id` | solo toque |
| UC-ALU-3 | Ejercicios: Práctica y Refuerzo | ejercicios del alumno | solo toque |
| UC-ALU-4 | Rendir evaluación y recibir certificado | `/evaluaciones/:id`; `/verificar` comprueba certificados | solo toque |
| UC-ALU-5 | Ver su grupo y su calendario de clases | `/calendario` · `GET /v1/instituciones/{slug}/mi-matricula` | solo toque |

## Matriz de confirmación

| Nivel | Acciones | Comportamiento |
|---|---|---|
| Lectura | navegar, listas, buscar alumno o curso, ver notas, estadísticas, calendario, aperturas, estado de un pedido, «ayúdame» | corre directo |
| Borrador | variantes guardadas por Claude, campos de un curso o evaluación sin guardar, preguntas de un simulacro en armado | corre y dice qué cambió; «deshacer» |
| Cambio | crear o editar curso, módulo o lección; archivar, papelera, restaurar; pedir variantes; aprobar o descartar variantes; guardar evaluación; periodos, grupos y horarios | dice antes → después y pide «sí» |
| Oferta | «¿qué sigue?»: «Tienes 4 variantes por revisar. ¿Te llevo?» | «sí» solo navega |
| Solo toque | publicar a alumnos; pagos; dar, renovar, revocar o restaurar acceso; roles y equipo; borrar para siempre; matricular, trasladar o retirar; subir archivos; doble factor; anular un intento | el asistente dice «Para … toca «…» en la pantalla.» |
| Nunca aprendido | frases aprendidas de la academia no pueden cubrir nada de «Solo toque» ni un «sí» suelto | la API lo rechaza también |

## Preguntas abiertas

1. Palabra de activación por voz: ¿«CARTEC»?
2. Respondida (2 de enero de 2027): el apoderado no tiene cuenta; el reporte para padres es un documento que la academia envía.
3. Días para el aviso `alumnos-sin-entrar` (propuesto: 7).
4. ¿Aprobar variantes debe ser cambio con «sí» o solo toque? Propuesto: cambio, porque no llega a alumnos hasta publicar.
5. ¿El docente puede ver correos de sus alumnos desde el asistente? Propuesto: no, solo nombre y código.
6. Orden de construcción propuesto: «Ayúdame» por texto en `/ensenar` → conector con las herramientas de lectura → `guardar_variante` → voz.

## Estado de las piezas de seguridad del conector

| Pieza | Estado |
|---|---|
| Token del docente y las mismas reglas de la base (RLS) | listo: la API ya trabaja así |
| Cuerpo máximo 64 KB | listo, global en la API |
| Variante con llave pedido + número, siempre en borrador | listo (migración 20) |
| Límite de llamadas por docente y por hora | por construir |
| Bitácora de cada llamada del conector | por construir |
| Interruptor por academia y global | por construir |
| OAuth 2.1 con PKCE y tokens cortos revocables | por construir, lo arma la sesión del conector |

## Mantenimiento

- Todo commit que cambie una ruta, lista, etiqueta de acción, confirmación, comando o herramienta actualiza aquí el bloque del caso de uso, el índice, el registro y la matriz **en el mismo commit**.
- Pantalla nueva: sus filas de caso de uso y sus frases. Herramienta nueva: su fila en el registro, con nivel y rol.
- Prueba por caso de uso: una prueba determinística que verifique el nivel (el conector no expone lo que la matriz marca «Solo toque»).
