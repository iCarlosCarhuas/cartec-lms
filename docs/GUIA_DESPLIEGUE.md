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

Primero crea tu cuenta desde la app (botón *Entrar al aula* → *Crear cuenta*). Luego:

```bash
CORREO=tu-correo@ejemplo.com
id=$(aws amplifygen3 backend user get --app cartec-lms --env preview --email "$CORREO" --query Id --output text)
aws amplifygen3 db query --app cartec-lms "insert into public.membresias (tenant_id, usuario_id, rol)
  select t.id, '$id', r from public.tenants t, unnest(array['admin','docente']) r
  where t.slug = 'cartec' on conflict do nothing" --env preview
```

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
