# Guía de despliegue en AWS (Amplify + Lambda)

> Lo recomendado es desplegar desde GitHub: ver `docs/GUIA_GITHUB.md`. Esta guía es para hacerlo a mano desde una terminal.

Todo se corre en **tu computadora**, con **tus** credenciales. Nunca pegues claves de AWS en un chat.

## Qué se crea en tu cuenta de AWS (y en qué orden)

| # | Recurso | Qué es | Cómo se crea |
|---|---------|--------|--------------|
| 1 | App de Amplify `cartec-lms` | Hosting de la web Flutter (CDN + HTTPS) | `aws amplifygen3 create` |
| 2 | Backend de Amplify (uno por entorno: `preview`, `production`) | PostgreSQL 17 serverless + Auth + Data API. Al desplegar aplica `migrations/` en orden | primer `aws amplifygen3 deploy` |
| 3 | Pila CloudFormation `cartec-lms-api-<entorno>` | Lambda `cartec-lms-api-<entorno>` (Rust, arm64) + Function URL + rol `cartec-lms-api-<entorno>-lambda` solo con permiso de logs + grupo de logs (30 días) | `sam deploy` |
| 4 | Bucket S3 de SAM | Guarda el zip de la Lambda | `sam deploy --resolve-s3` (automático) |
| 5 | Datos de ejemplo (solo `preview`, opcional) | Cursos de Ciencia, Matemática y Física marcados `[datos de ejemplo]` | `aws amplifygen3 backend seed --app cartec-lms` |

La Lambda **no** recibe permisos sobre la base: habla con el Data API usando el token de cada usuario, y la base decide con RLS.

## 0. Antes de empezar (una sola vez)

1. **No uses la cuenta root para el día a día.** Crea un usuario en IAM Identity Center con MFA y entra con `aws sso login`.
2. Instala en tu computadora:
   - AWS CLI v2 (incluye `aws amplifygen3`), Node.js 24+, Docker (para el backend local)
   - Flutter 3.27+ (`flutter doctor`)
   - Rust (`rustup`), `cargo install cargo-lambda` y Zig (cargo-lambda lo usa para compilar a Linux arm64)
   - AWS SAM CLI y `jq`
3. Inicia sesión y verifica:
   ```bash
   aws login            # o: aws sso login
   aws sts get-caller-identity
   aws configure set region us-east-2
   ```
4. Genera las carpetas de plataforma de Flutter (no sobrescribe `lib/`):
   ```bash
   cd app && flutter create . --project-name cartec_aula --platforms web,android,ios && cd ..
   ```

## 1. Probar en tu computadora (opcional, recomendado)

```bash
# Backend de Amplify local (Docker): Postgres + Auth + Data API en http://localhost:3001
aws amplifygen3 local run
aws amplifygen3 local migration apply      # si no se aplicaron solas
aws amplifygen3 backend seed               # carga seed.sql en el backend local (si tu versión lo permite)

# API Rust (otra terminal)
cd backend
AMPLIFY_BACKEND_URL=http://localhost:3001 AMPLIFY_BACKEND_PUBLISHABLE_KEY=hpk_v1.local \
ORIGEN_APP=http://localhost:8081 CORS_ORIGENES=http://localhost:8081 cargo run -p api

# App Flutter (otra terminal)
cd app && flutter run -d chrome --web-port 8081 --dart-define=API_URL=http://127.0.0.1:8080
```

Pruebas sin AWS:
```bash
cd backend && cargo test --workspace                       # 45 pruebas del backend
PGHOST=... bash scripts/probar-base-local.sh               # migraciones + RLS en un Postgres cualquiera
cd app && flutter test
```

## 2. Desplegar en `preview`

Si ya creaste el rol `cartec-lms-api-preview-lambda` (paso 2 de `docs/GUIA_GITHUB.md`), exporta `ROL_LAMBDA_ARN=arn:aws:iam::717827130960:role/cartec-lms-api-preview-lambda` antes del script y la plantilla lo usará en vez de crear uno.

```bash
SEMBRAR=1 bash scripts/desplegar.sh preview     # SEMBRAR=1 carga los cursos de ejemplo
```

El script hace, en orden: crea la app si no existe → lee la URL de la API si ya existe → compila la web y despliega (crea el backend y aplica las migraciones) → lee `BackendUrl` y `PublishableKey` → compila la API Rust para Lambda → `sam deploy` → si la API es nueva, recompila la web con su URL y la vuelve a desplegar. Al final imprime la dirección del sitio y de la API.

Comprueba:
```bash
curl https://<tu-function-url>/salud                         # {"ok":true}
curl https://<tu-function-url>/v1/instituciones/cartec/cursos
aws amplifygen3 migration list --app cartec-lms --env preview                   # las 6 migraciones "applied"
aws amplifygen3 db lint --app cartec-lms --env preview --level error            # sin errores de RLS
```

## 3. Darte rol de admin (y docente)

Los comandos de `aws amplifygen3` necesitan saber de qué app hablas. Por eso todos llevan `--app cartec-lms`; sin eso toman el nombre de la carpeta donde estás (en CloudShell sale `App with name 'cloudshell-user' not found`). También sirven si los corres desde `~/cartec`, donde está el `amplify.jsonc` de la app.

Primero crea tu cuenta desde la app (botón *Entrar al aula* → *Crear cuenta*). Luego, en CloudShell:

```bash
CORREO=tu-correo@ejemplo.com
# 1. Tu correo verificado (o abre el enlace que te llega al crear la cuenta)
aws amplifygen3 backend user edit --app cartec-lms --env preview --email "$CORREO" --email-verified
# 2. Tu id de usuario
id=$(aws amplifygen3 backend user get --app cartec-lms --env preview --email "$CORREO" --query Id --output text); echo "$id"
```

### Paso 3, opción A (la más simple): Editor de SQL de la consola

En la consola de Amplify Gen 3: app **cartec-lms** → **Base de datos** → **Editor de SQL**. Arriba a la derecha elige el entorno **preview**. Pega esto, cambia `TU_ID` por el id del paso 2 (deja las comillas) y pulsa **Ejecutar**:

```sql
insert into public.perfiles (usuario_id, nombre) values ('TU_ID', 'Carlos') on conflict do nothing;
insert into public.membresias (tenant_id, usuario_id, rol)
  select t.id, 'TU_ID', r from public.tenants t, unnest(array['admin','docente']) r
  where t.slug = 'cartec' on conflict do nothing;
select rol from public.membresias where usuario_id = 'TU_ID';
```

Al final deben salir dos filas: `admin` y `docente`. Lo que ejecutas ahí cambia los datos al instante y no queda como migración, así que revisa el entorno antes de pulsar Ejecutar (sobre todo si algún día eliges `production`).

### Paso 3, opción B: psql en CloudShell

Para el paso 3 (escribir en la base) **no uses `aws amplifygen3 db query` en CloudShell**. Ese comando sí va a la base de tu entorno en AWS, pero cuando hay Docker (CloudShell lo tiene) primero descarga la imagen del *backend local* para sacar de ahí `psql`, y CloudShell solo tiene 1 GB de disco: falla con `no space left on device`. En tu computadora con Docker sí funciona.

En CloudShell, usa el `psql` del sistema con un token de un solo uso:

```bash
# Libera lo que dejó la descarga fallida e instala psql 16 (una sola vez)
docker system prune -af
sudo dnf install -y postgresql16

# 3. Tu perfil y tus roles de admin y docente (no necesitan suscripción)
PGSSLMODE=require psql "$(aws amplifygen3 db token --app cartec-lms --env preview --output text --query uri)" \
  -v ON_ERROR_STOP=1 -v id="$id" <<'SQL'
insert into public.perfiles (usuario_id, nombre) values (:'id', 'Carlos') on conflict do nothing;
insert into public.membresias (tenant_id, usuario_id, rol)
  select t.id, :'id', r from public.tenants t, unnest(array['admin','docente']) r
  where t.slug = 'cartec' on conflict do nothing;
select rol from public.membresias where usuario_id = :'id';
SQL
```

El token va directo a `psql` y no se muestra en pantalla; vence en una hora. No lo copies a ningún lado: sirve como contraseña de la base.

Desde ahí, en la app verás **Dashboard** (`/cartec-dashboard`): ahí creas tus planes y registras los correos de los alumnos.

## Cómo entra un alumno (correo autorizado por la academia)

1. La persona **paga** (efectivo, Yape, Plin, transferencia...) y la academia le pide su nombre y el correo que usará.
2. Un admin entra a **`/cartec-dashboard` → Accesos → Nuevo acceso**, escribe ese correo y su nombre, elige el plan y registra el pago. Queda guardado en la base (`alumnos_autorizados`, `suscripciones`, `pagos`).
3. **Recién entonces** esa persona puede crear su cuenta con ese correo. Le llega el enlace de verificación de "CARTEC Aula Virtual"; lo abre e ingresa.
4. Entra hasta la fecha de vencimiento. Desde 7 días antes ve un aviso. **Al vencer, la base le corta el acceso sola** (la regla compara con la fecha de hoy; no hay proceso nocturno). Sus certificados siguen siendo suyos.
5. Desde el dashboard: **Renovar y registrar pago** (si aún tenía días, el periodo nuevo empieza al terminar esos), **Revocar** con motivo (deja de entrar al instante; lo ve al ingresar), **Restaurar**, **Editar** (el correo no se cambia si ya creó su cuenta), y el **historial de pagos**.
6. **Equipo:** en la pestaña Equipo se da rol de docente o admin por correo. Si la persona ya tiene cuenta, el rol es inmediato; si no, queda invitada y lo recibe al crear su cuenta con ese correo. Docentes y admins no necesitan suscripción.

Quien no esté en la lista ve *"Ese correo no tiene acceso al aula. Si ya pagaste, pide a la academia que registre este correo."* Si su acceso venció o lo revocaron, ve la fecha o el motivo.

**La seguridad no es esconder la ruta.** `/cartec-dashboard` solo aparece a los admins, pero lo que protege es la API y la base: cada función del dashboard revisa en Postgres que quien llama sea admin de esa academia, y las tablas tienen RLS. Un alumno o docente que escriba la ruta o llame a la API recibe 403. El usuario IAM `cartec` es de AWS y no tiene nada que ver: los admins de la app son correos con rol `admin` en `membresias`.

La suscripción está en 3FN y lista para una pasarela (Culqi, Mercado Pago, Niubiz...): `pagos` ya tiene `origen` (manual | pasarela), `proveedor` e `id_externo` único, así que un webhook solo insertaría pagos sin rehacer nada.

### Bots que prueban correos al azar (cómo no gastar correos ni llamadas)

Un bot puede mandar miles de correos inventados al registro o a "olvidé mi contraseña" para gastar los 100 correos diarios de Amplify o llenar bandejas ajenas. Lo que está hecho:

| Medida | Qué logra |
|---|---|
| **Primero la lista, después Auth.** Registro y olvidé contraseña preguntan a la base (`correo_autorizado`) antes de llamar a Amplify Auth. | Un correo que no está autorizado **no crea cuenta, no manda correo y no gasta cuota de Auth**. Cuesta una consulta SQL. |
| **El reenvío de verificación pide la contraseña.** La pantalla que sale tras el registro no tiene botón de reenviar y no hace ninguna llamada. "Reenviar el enlace" solo aparece después de ingresar con correo y contraseña correctos cuando falta verificar. La API lo vuelve a comprobar en este orden: límite de intentos → lista de la academia (si el correo no está, corta ahí con "correo o contraseña incorrectos", sin tocar Auth) → contraseña en Auth → recién entonces el correo. Ingresar por sí solo tampoco manda correos. | Un correo no aprobado no llega ni a Auth; uno aprobado necesita su contraseña real. |
| **Misma respuesta para todos.** El registro responde "Si la academia registró tu correo, te enviamos un enlace..." exista o no el correo en la lista. | El bot no puede usar el formulario para averiguar qué correos son alumnos (enumeración, OWASP A07). |
| **Límite por IP y por correo, guardado en la base** (`private.intentos`, clave sha256 con ventana que vence). Correos: 10 por IP y 3 por correo cada hora. Ingresos: 30 por IP y 10 por correo cada 15 min. | Pasado el límite responde 429 *sin* tocar Auth. Si el limitador falla, deja pasar (no bloquea a los alumnos). |
| **Amplify ya limita** 1 correo por minuto a la misma dirección. | Aunque algo se cuele, no inunda a una persona. |

Lo que **no** se pudo o no conviene:

- **Concurrencia reservada de la Lambda:** esta cuenta tiene un límite total de 10 ejecuciones a la vez y AWS exige dejar 10 sin reservar, así que no se puede reservar. En la práctica ese mismo límite de 10 ya pone techo al gasto: un ataque no puede lanzar más de 10 Lambdas a la vez.
- **Igualar el tiempo de respuesta** del todo: un correo autorizado tarda un poco más (llama a Auth). La diferencia es pequeña y el límite de intentos impide medirla a escala.
- **Honeypot** (campo oculto que solo un bot llena): aporta poco aquí, porque Flutter dibuja la pantalla en un canvas y los bots llaman directo a la API sin ver el formulario.

Siguiente paso recomendado, cuando lo decidas:

- **Cloudflare Turnstile** (gratis, el "no soy un robot" sin puzles): necesita que crees el sitio en tu cuenta de Cloudflare y pases la *site key* (pública) y la *secret key* (va en una variable de la Lambda, nunca en el repo ni en el chat). Con eso se agrega la verificación en registro, ingreso y olvidé contraseña.
- **AWS WAF** con regla de límite por IP delante de la API: unos **5 USD al mes** por la lista de reglas, **1 USD al mes** por regla y **0,60 USD por millón** de peticiones. Para el tráfico de una academia, unos 6 USD al mes. No está activado. Además, la Function URL de Lambda no admite WAF directo: habría que poner CloudFront o API Gateway delante.

### Correos de verificación y contraseña

- Los manda Amplify con su **remitente compartido**, a nombre de "CARTEC Aula Virtual", en español. No hay que configurar nada.
- Límite: unos **100 correos al día** por cuenta de AWS y región (se reinicia a las 19:00 de Lima, medianoche UTC), y como mucho un correo por minuto a la misma dirección.
- Si algún día no alcanza, o quieren que salgan desde un dominio propio, la opción más barata es **Amazon SES** (unos 0.10 USD por cada 1 000 correos) conectado como SMTP en `amplify.jsonc` (`platform.customEmail.smtp`). Necesita un dominio propio verificado en SES y salir del *sandbox* de SES (una solicitud a AWS). Con una sola dirección verificada en el sandbox solo sirve para probar.

## 4. Producción (solo cuando lo apruebes)

```bash
bash scripts/desplegar.sh production     # pide escribir "produccion" para seguir
```
No cargues `seed.sql` en producción.

## Materiales y videos

Los archivos de los docentes viven en un bucket S3 **privado** y se ven a través de **CloudFront** con enlaces firmados que vencen (10 minutos un documento, 4 horas un video). El archivo nunca pasa por la Lambda: la API solo revisa permisos en la base y firma URL; el navegador sube directo a S3 (en partes de 16 MiB si pasa de 64 MiB).

Activarlo, una vez por entorno, con tu usuario `cartec`:

```bash
bash scripts/crear-llaves-cloudfront.sh preview
aws cloudformation deploy --region us-east-2 --template-file infra/almacenamiento.yaml \
  --stack-name cartec-lms-almacen-preview \
  --parameter-overrides Entorno=preview AppOrigin=https://TU-SITIO \
    LlavePublicaPem="$(cat /tmp/cartec-cloudfront-preview.pub.pem)"
bash scripts/desplegar.sh preview      # pasa bucket y llave a la API
```

Tipos permitidos: PDF, Word, Excel, PowerPoint, PNG, JPG, WebP y MP4. Cada academia tiene una cuota (20 GiB por defecto, columna `tenants.cuota_almacenamiento_bytes`). Para que un video se reproduzca en cualquier navegador, súbelo en MP4 con H.264 y AAC (lo que exportan casi todos los programas por defecto).

Costos de referencia (Ohio, precios públicos de AWS a dic. 2026): S3 0,023 USD por GB al mes; CloudFront da gratis 1 TB de salida y 10 millones de peticiones al mes, y después cobra unos 0,11 USD por GB hacia Sudamérica. Convertir videos a HLS con MediaConvert costaría aparte (0,0075 USD por minuto en SD, 0,015 en HD) y hoy no está activado.

## Costos y "sueño" del backend

- El backend duerme tras 5 minutos sin tráfico y despierta en segundos. En el plan gratuito, si nadie lo usa en 7 días se **pausa**: `aws amplifygen3 backend resume --app cartec-lms --env preview`.
- Lambda arm64 con 256 MB: dentro de la capa gratuita para el tráfico de una academia.
- Para borrar todo (irreversible): `aws amplifygen3 app delete --app cartec-lms --yes` y `sam delete --stack-name cartec-lms-api-preview`.

## Lo que hay que verificar en el primer despliegue

Probado aquí con un Postgres 16 real y con servidores simulados; **no** contra tu AWS:

1. **Respuestas de Auth.** El backend toma la cookie cuyo nombre termina en `session_token` tras `sign-in/email` y la canjea en `GET /auth/token`. Si el registro o el ingreso fallan con `NO_DISPONIBLE`, mira los logs: `aws logs tail /aws/lambda/cartec-lms-api-preview --follow`.
2. **Límite de Auth por IP.** Todas las llamadas de login salen de la Lambda, así que comparten el límite de Amplify (600 verificaciones de contraseña por minuto). Sobra para CARTEC; para miles de alumnos a la vez, conviene que la app hable directo con Auth.
3. **Flutter no se compiló aquí** (este entorno no tiene Flutter). Corre `flutter analyze` y `flutter test` primero.
