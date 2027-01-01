# Arquitectura del LMS de CARTEC (para reutilizar en otros SaaS)

Este documento explica **por qué** el LMS está hecho así, para que copies las mismas decisiones en otro SaaS (una tienda, un sistema de citas, un CRM...). Cada sección termina con la regla que te llevas.

```
Flutter (web, luego móvil) ──HTTPS──▶ API Rust en Lambda ──token del usuario──▶ Amplify Data API ──▶ PostgreSQL 17 (RLS)
                                          └───────── login (BFF) ─────────▶ Amplify Auth (Better Auth)
```

## 1. Primero los datos: esquema 3FN

Se empezó por la base, no por las pantallas. Cada dato vive en **un solo lugar** y todo lo demás lo referencia por id.

| Grupo | Tablas | Idea clave |
|---|---|---|
| Institución | `tenants`, `perfiles`, `roles`, `membresias` | Una persona puede estar en varias academias con distintos roles. El rol es una fila, no una columna. |
| Catálogo | `categorias`, `cursos`, `modulos`, `lecciones`, `contenidos_leccion` | El contenido pesado (texto, video) va aparte de la lección, así listar un temario no carga todo. |
| Aprendizaje | `inscripciones`, `progreso_lecciones`, vista `v_mi_avance` | El avance **se calcula** (vista), no se guarda: nunca se desincroniza. |
| Evaluación | `evaluaciones`, `preguntas`, `opciones`, `respuestas_correctas`, `intentos`, `respuestas`, `certificados` | Las respuestas correctas están en su propia tabla, sin acceso para el alumno: no se pueden leer desde el navegador. |
| Materiales | `materiales`, `tipos_archivo` | Los tipos permitidos y sus tamaños son datos (tabla), no un `if` en el código. |
| Acceso y cobro | `planes`, `alumnos_autorizados`, `suscripciones`, `pagos`, `invitaciones_equipo` | El estado "vigente / vencido / por vencer" **no se guarda**: sale de comparar `vence` con la fecha de hoy. |
| Auditoría | `bitacora` (particionada por mes), `private.intentos` (límite de pedidos) | Quién hizo qué, sin que nadie pueda borrarlo desde la app. |

Reglas de diseño que se repiten en todas las tablas:

- **`tenant_id` en toda tabla de negocio** y llaves compuestas `(id, tenant_id)`, para que una fila nunca apunte a otra academia aunque alguien adivine un id.
- **Cada llave foránea tiene su índice** (la prueba `tests/sql/20_auditoria.sql` falla si falta uno).
- **Restricciones en la base** (`check`, `unique`, `not null`), no solo en la app: la base es la última defensa.
- **Dinero en céntimos** (`monto_centimos integer`) y moneda aparte: nunca `float` para plata.
- **Preparado para crecer sin rehacer**: `pagos` ya tiene `origen` (manual | pasarela), `proveedor` e `id_externo` único. Conectar Culqi o Mercado Pago es agregar un webhook que inserte pagos.

**Códigos legibles (código de estudiante).** El `id` (uuid) sigue siendo la llave; el código `CAR-2027-0001` es una llave *alternativa* para personas: `unique (tenant_id, codigo)` y un `check` con su formato. Lo genera un trigger con un contador por academia y año (`private.contadores`, un `insert … on conflict do update` que bloquea solo esa fila), no con `max()+1`, que repite números cuando dos admins guardan a la vez. El trigger también impide cambiarlo: un código que ya se entregó nunca se reasigna.

> **Regla que te llevas:** diseña las tablas antes que las pantallas; lo que se puede calcular no se guarda; el dinero en enteros.

## 2. Multitenant con RLS: la base decide quién ve qué

Todas las tablas tienen **Row Level Security**. La API llama a la base **con el token del usuario**, así que Postgres sabe quién es y filtra solo:

- `private.mis_tenants()`, `private.tengo_rol(tenant, rol)`, `private.mis_inscripciones_activas()`: funciones pequeñas que usan todas las políticas.
- Para un alumno, "pertenecer a la academia" exige además un periodo vigente (`private.vence_vigente`). Al vencer, **todas** las políticas lo cortan a la vez, sin ningún proceso nocturno.
- Las acciones con reglas (inscribirse, enviar un intento, autorizar un alumno) son funciones `security definer` que revisan el rol adentro y toman el correo de `auth."user"`, **nunca de un parámetro** (un usuario no puede hacerse pasar por otro correo).
- El esquema `private` no se expone por la Data API.

Ocultar un botón en la app **no** es seguridad. Si alguien escribe `/cartec-dashboard` a mano o llama a la API directamente, la base le responde "sin permiso".

> **Regla que te llevas:** en un SaaS multitenant, el aislamiento va en la base (RLS), no en el código de la API ni en la UI.

## 3. Backend en Rust con arquitectura hexagonal (simplificada)

Cuatro crates, cada uno solo conoce a los de adentro:

```
dominio  ←  aplicacion  ←  adaptador-amplify / adaptador-s3  ←  api
(reglas)    (casos de uso    (hablan con Amplify Auth,           (HTTP con axum,
             y puertos)       Data API, S3, CloudFront)           corre en Lambda)
```

- **dominio**: tipos que no pueden existir inválidos (`Email`, `Contrasena` de 10+ caracteres, `Slug`, `Fecha`, `NombrePersona`). Si compila, el dato ya está validado. Sin HTTP ni base.
- **aplicacion**: los casos de uso (`registrar`, `ingresar`, `autorizar_alumno`...) y los **puertos**: traits como `ProveedorIdentidad` o `RepositorioAcceso`. No saben que existe Amplify.
- **adaptadores**: implementan los puertos. Cambiar Amplify por Supabase o por tu propio Postgres es escribir otro adaptador; dominio y casos de uso no se tocan.
- **api**: traduce HTTP ↔ casos de uso y errores de dominio ↔ códigos HTTP con un mensaje claro en español.

Por qué conviene: los casos de uso se prueban con adaptadores falsos en milisegundos (hoy hay 113 pruebas en Rust), y las reglas de negocio no dependen del proveedor.

> **Regla que te llevas:** el negocio en el centro, los proveedores en el borde, conectados por traits. "Simplificada" = sin capas extra que no aportan (no hay DTOs por capa ni inyección de dependencias con frameworks).

## 4. Seguridad (OWASP Top 10)

| Riesgo | Qué se hizo |
|---|---|
| A01 Control de acceso | RLS en todas las tablas, funciones con revisión de rol, `/cartec-dashboard` protegido en la API y la base. Pruebas SQL de cada regla (`tests/sql/`). |
| A02 Criptografía | Solo HTTPS (HSTS en la API). Contraseñas las guarda Amplify Auth, nunca la API. Claves del limitador con sha256. |
| A03 Inyección | Sin SQL armado con texto: todo pasa por la Data API con JSON o por funciones con parámetros. CSP en el sitio contra XSS. |
| A04 Diseño inseguro | Solo correos autorizados crean cuenta. Los pasos que cuestan (mandar un correo) van detrás de la lista y de la contraseña. |
| A05 Configuración | Cabeceras: CSP, `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy`, `Permissions-Policy`, `Cache-Control: no-store`. Cuerpo máximo de 64 KB. CORS solo para el dominio de la app. |
| A06 Componentes | Dependencias fijadas en `Cargo.lock` y `pubspec.lock`; `cargo audit` para revisar avisos. |
| A07 Autenticación | Mismo mensaje para "correo no existe" y "contraseña mala", límite por IP y por correo, verificación de correo obligatoria, sesión que se cierra si el acceso venció. Doble factor (TOTP + 10 códigos de respaldo) obligatorio para admin, exigido en la base (ver abajo). Nadie puede quitarse su propio rol admin ni dejar la academia sin admin (trigger en `membresias`). |
| A08 Integridad | Despliegue por GitHub Actions con OIDC (sin llaves de AWS guardadas), solo desde `main`. |
| A09 Registros | Logs en CloudWatch sin correos, contraseñas ni tokens; los detalles técnicos van al log, nunca al usuario. |
| A10 SSRF | La API no descarga URLs que mande el usuario. De los videos solo se guarda el id de YouTube o Vimeo. |

Lo que **no** se puede hacer con este hosting: Amplify Gen 3 no deja poner cabeceras HTTP a un sitio estático. Por eso la CSP va como `<meta>` (la inserta `scripts/desplegar.sh`), y `X-Frame-Options`/`frame-ancestors` del sitio no aplican (una `<meta>` no los admite). Con dominio propio y Cloudflare delante se pueden agregar sin costo.

### Doble factor para admin: dónde se exige y por qué ahí

- **Gratis**: el plugin `twoFactor` de Amplify Auth (TOTP + códigos de respaldo). SMS cuesta por mensaje y el código por correo gasta la cuota diaria de correos; por eso se dejó solo la app.
- **Flujo BFF**: `POST /v1/auth/ingreso` devuelve `segundo_paso` + un `desafio` (la cookie firmada y corta que Auth entrega tras la contraseña). La app manda el código a `POST /v1/auth/doble-factor`, y recién ahí hay sesión. Activar, ver el QR otra vez o crear códigos de respaldo vuelve a pedir la **contraseña**: una sesión robada sola no puede cambiar el segundo factor.
- **La base decide**: `private.tengo_rol` (que usan todas las políticas RLS y funciones de admin) solo cuenta el rol `admin` si `auth."user"."twoFactorEnabled"` es verdadero. Como Auth no abre sesión a una cuenta con doble factor sin el código, esa marca basta. Aunque alguien llame a la Data API directo con su token, sin doble factor no administra.
- **Sin quedarse fuera**: si la base no pudiera leer la marca (cambio en Auth), `doble_factor_activo()` devuelve NULL y no bloquea; el dueño de la base tiene además el interruptor `private.seguridad_academia`. Lo del celular perdido está en la Guía de uso.
- **Autoprotección del admin**: un trigger `BEFORE DELETE OR UPDATE` en `membresias` rechaza `ADMIN_PROPIO` y `ULTIMO_ADMIN` por cualquier camino. La regla en la tabla, no en una función, porque la RLS también deja borrar filas directo.

> **Regla que te llevas:** seguridad en capas: la base (RLS), la API (validación y límites) y el navegador (cabeceras). Ninguna capa confía en la de afuera.

## 5. Datos masivos y rendimiento

- **Archivos pesados nunca pasan por la Lambda**: el navegador sube directo a S3 con una URL firmada (en partes de 16 MiB si pasa de 64 MiB) y se ven por CloudFront con enlaces que vencen.
- **Bitácora particionada por mes**: las consultas recientes no recorren años de historia, y se puede archivar por partición.
- **Índices en cada FK y en los filtros frecuentes** (`tenant_id` + fecha).
- **Vistas para lo derivado** (`v_mi_avance`) y funciones que devuelven solo lo que la pantalla muestra.
- **Lambda arm64 con 256 MB** y un tope de 10 ejecuciones a la vez: el costo no puede dispararse por tráfico.

## 5b. Materiales de pago: qué se puede proteger y qué no

**Lo honesto primero:** nada que se vea en una pantalla se puede proteger del todo. Una captura o una grabación del celular siempre funcionan. Por eso la estrategia es **hacer difícil la copia masiva y fácil saber quién filtró**, no prometer lo imposible.

| Medida (gratis, hecha) | Qué frena |
|---|---|
| Archivos en S3 **privado**, sin enlaces públicos. Solo se ven por CloudFront con **enlace firmado que vence** (2 min un documento, 3 h un video). | Pasar un enlace por WhatsApp: deja de funcionar enseguida. |
| El enlace se firma **solo después** de que la base diga que sí: inscrito con acceso vigente (o docente del curso). Al vencer el plan o revocar el acceso, no hay más enlaces. | Que alguien sin pagar, o con el plan vencido, siga entrando. |
| **Registro de cada apertura** (`accesos_material`: quién, qué, cuándo) y reporte "Quién abrió" para el docente. | Descargas masivas sin que nadie lo note. |
| **Tope de 60 aperturas por hora** por alumno (`DEMASIADAS_APERTURAS`). | Scripts que bajan todo el curso de golpe. |
| **Marca de agua** con nombre, correo y fecha de quien mira, encima del video, PDF e imágenes. Un texto diagonal repetido y un sello que cambia de lugar cada 20 s. El texto lo da la base, no el navegador. | Es lo que **disuade**: toda copia lleva el nombre de quien la sacó. |
| PDF, imágenes y videos se **ven dentro del aula**, sin botón de descarga (visor sin barra, clic derecho desactivado). Word, Excel y PowerPoint sí se descargan, porque mostrarlos exige un servicio de terceros. | El "clic y guardar" casual. Alguien con conocimientos igual puede sacar el archivo. |

### PDF en canvas y video HLS cifrado (hecho, gratis)

El paso siguiente a "enlace que vence" es que **el archivo original nunca llegue al navegador del alumno**.

```
Docente sube g.pdf / clase.mp4 ──► S3 (t/<academia>/c/<curso>/<id>.pdf|mp4)
                                     │  evento ObjectCreated (solo .pdf y .mp4)
                                     ▼
                     Lambda cartec-lms-api-preview-convertir (Python, arm64)
                     ├─ PDF → cada página a 1400 px, cortada en 2×2 JPEG   → t/<a>/d/<id>/pag/*.jpg
                     ├─ MP4 → HLS AES-128 en trozos de 6 s                 → t/<a>/d/<id>/hls/*.ts + video.m3u8
                     │        llave de 16 bytes, APARTE                    → t/<a>/k/<id>.key
                     └─ manifest.json (preparando | listo | error)          → t/<a>/d/<id>/manifest.json
```

- **Documentos**: la API lee el `manifest.json`, firma cada mosaico por 10 min y la app los dibuja en su lienzo (Flutter pinta en canvas, no hay `<img>` con "Guardar imagen como…") con la marca de agua encima. El PDF no sale.
- **Video**: `/enlace` entrega un **pase** firmado (ECDSA, la misma llave de CloudFront, 2 h). Con él, `/v1/materiales/{id}/hls.m3u8` devuelve el playlist reescrito: cada trozo con una URL de CloudFront firmada **con comodín** (una firma vale para toda la carpeta `hls/`), y la llave apuntando a `/v1/materiales/{id}/llave?pase=…`. La llave vive fuera de esa carpeta: la firma con comodín no la alcanza. En Chrome/Edge/Firefox reproduce **hls.js** (servido desde el propio sitio); Safari y los celulares lo hacen solos.
- **Sin recomprimir**: si el MP4 ya es H.264/AAC (lo normal) ffmpeg solo lo corta (`-c copy`): segundos de Lambda incluso para videos largos. Si viene en otro códec y dura más de 10 min, queda en error con el motivo, y se pide subirlo en H.264. Por eso **no hace falta MediaConvert** (que cobra por minuto).
- **Quién ve qué**: el alumno nunca recibe el original (si aún se prepara ve "Se está preparando"; si la conversión falla ve el original como antes, con marca de agua). El docente o admin ve lo mismo que el alumno y un botón "Bajar el original". Lo decide `public.gestiono_curso` en la base.
- **Costo**: Lambda 2 GB × pocos segundos por archivo, dentro de la capa gratuita (400 000 GB-s al mes); S3 guarda el original y lo derivado (centavos); CloudFront entrega 1 TB al mes gratis.
- **Permisos**: el convertidor usa el mismo rol y grupo de logs que la API, que ya solo puede tocar `t/*` de su bucket. No hizo falta ningún permiso IAM nuevo.

Qué sigue sin poder impedirse: una captura o una grabación de pantalla. Para eso queda la marca de agua.

Con costo, para cuando valga la pena (no activado):

- **Marca de agua "quemada" en el PDF** (que siga en el archivo si lo descargan): una Lambda que escribe el nombre en cada página al pedirlo. Sin costo extra de AWS en el volumen de una academia, pero es trabajo de desarrollo.
- **Video con DRM** (Widevine/FairPlay, impide grabar en algunos navegadores): AWS Elemental MediaPackage o servicios como Vimeo OTT o Mux, desde unos 20 a 100 USD al mes.
- **Límite de dispositivos o sesiones a la vez**: posible con las sesiones de Amplify Auth; es desarrollo, no costo.

> **Regla que te llevas:** en contenido de pago, controla el acceso en el servidor, haz que los enlaces venzan, registra quién abre qué y pon el nombre del usuario sobre el contenido. La marca de agua disuade más que cualquier bloqueo.

## 5c. Práctica y Refuerzo: ejercicios similares generados

**Qué ve cada uno.** El docente ve cada ejercicio original con su clave y
su fuente, y debajo un grupo plegado "Refuerzo (N)" con sus variantes. El
alumno ve los originales en "Práctica" y las variantes publicadas en
"Refuerzo". Lo único que las une a sus ojos es el número: las del 12 son
12a y 12b. No hay etiquetas de "variante de"; el número basta para que
sepa de dónde viene sin sobreindicarlo. En el solucionario del docente,
cada variante va justo después de su original.

**Datos (3FN).** `ejercicios` guarda el original (`numero`, `fuente`) o la
variante (`origen_id`, `variante` a–z; la fuente vive solo en el original
y no se repite). Las alternativas van en `ejercicio_opciones` y la clave y
la solución en `ejercicio_claves`, una tabla aparte sin permisos directos:
el alumno solo la alcanza por `revisar_ejercicio`, que responde si acertó
después de que elige. `agregar_ejercicio_a_evaluacion` copia un ejercicio
(original o variante) a un simulacro con sus alternativas y su clave.

**El generador es un puerto.** `GeneradorEjercicios` recibe un
`PedidoVariantes` (el original, el grado, cuántas, la dificultad, si lleva
figura) y devuelve `NuevoEjercicio` validados: cinco alternativas
distintas, una clave de A a E y una solución. El caso de uso:

1. Comprueba el rol (solo quien gestiona el curso).
2. Reserva el cupo del mes en la base (`reservar_generacion_ia`). Con cupo
   0, que es lo que hay hoy, responde "no está activada" y **no llama a
   ningún proveedor**: cero costo, garantizado por una prueba.
3. Llama al generador, descarta lo que copie el original y guarda todo en
   **borrador**. El alumno no ve nada hasta que el docente aprueba.

Hoy el adaptador es `GeneradorApagado`. Para activarlo falta un adaptador
que llame a Claude (API de Anthropic o Claude Platform on AWS; Bedrock no
carga skills) con el método de la skill "disenador-de-ejercicios" como
instrucciones y una respuesta JSON fija (enunciado, A–E, clave, solución).
La salida del modelo es un dato no confiable: se valida igual que lo que
escribe un docente y nunca se publica sola.

**Costo estimado** (precios de la API de Anthropic a diciembre de 2026, por
llamada de 2 variantes, unas 3.500 fichas de entrada y 3.500 de salida):
Claude Sonnet 5.6 cerca de 0,04 USD, Claude Haiku 5.5 cerca de 0,002 USD,
Claude Opus 5.6 cerca de 0,08 USD. El cupo mensual por academia pone el
techo. Confirmar precios antes de activarlo.

## 6. Frontend Flutter

- `lib/dominio`: modelos, `lib/datos`: cliente de la API detrás de una interfaz (`RepositorioLms`), `lib/estado`: sesión y perfil, `lib/ui`: pantallas por rol (`publico`, `alumno`, `docente`, `admin`, `dashboard`).
- Las pruebas de pantalla usan un repositorio falso (`test/falsos.dart`): se prueban flujos completos sin red.
- El menú se arma con `GET /v1/instituciones/{slug}/yo` (roles y vencimiento). Es comodidad, no seguridad.
- Compilado a WebAssembly, sin CDN de terceros. La misma base de código sirve para Android, iOS y escritorio.

## 7. Cómo copiar esto a otro SaaS

1. Lista las entidades y sus relaciones en 3FN. Pon `tenant_id` en todo lo que sea de un cliente.
2. Escribe las migraciones con RLS y una prueba SQL por regla antes de tocar la API.
3. Crea el crate `dominio` con tipos que se validan solos, y `aplicacion` con los casos de uso y los puertos.
4. Escribe un adaptador para tu proveedor (Amplify, Supabase, RDS...).
5. La API solo traduce HTTP. La UI pinta lo que la API le da.
6. Despliega por CI con OIDC, primero a un entorno de prueba.
