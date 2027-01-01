# Desplegar desde GitHub (sin depender de tu computadora)

Cada push a `main` corre las pruebas y, cuando el rol de AWS esté listo, despliega a **preview**. GitHub no guarda ninguna clave de AWS: usa OIDC (un token de pocos minutos que AWS cambia por credenciales temporales).

```
push a main ─▶ GitHub Actions ─▶ pruebas (SQL + Rust + Flutter)
                     │
                     └─ token OIDC ─▶ AWS STS ─▶ rol cartec-github-deploy (solo este repo y main)
                                                    └─▶ amplifygen3 deploy + sam deploy
```

**No uses "Continuar con GitHub" en la consola de Amplify.** Esa opción hace que Amplify compile en sus servidores, y allí no hay Flutter ni Rust. Aquí compila GitHub y Amplify recibe la web ya lista (`--prebuilt`), como recomienda la guía oficial.

## Pasos de root (una sola vez, en este orden)

Entra como **root con MFA**, región **us-east-2 (Ohio)**. Tu usuario `cartec` no puede hacer estos pasos a propósito: no tiene permiso para crear proveedores de identidad ni para poner políticas insertadas en roles, y así nadie que use ese usuario puede darse más poder.

1. Proveedor OIDC de GitHub.
2. Rol `cartec-lms-api-preview-lambda` con `iam/4` (confianza) + `iam/5` (permisos).
3. Rol `cartec-github-deploy` con `iam/1` (confianza) + `iam/3` (permisos).
4. Repo privado `cartec-lms` en GitHub, con acceso para la app de Claude.
5. Variable `AWS_ROLE_ARN` en el repo.

Los JSON están en la carpeta `iam/`. El detalle de cada paso va abajo.

### 1. Conectar GitHub con AWS (proveedor OIDC)

IAM → **Proveedores de identidad** → **Agregar proveedor**:
- Tipo: **OpenID Connect**
- URL del proveedor: `https://token.actions.githubusercontent.com`
- Público (audience): `sts.amazonaws.com`

### 2. Rol de la Lambda `cartec-lms-api-preview-lambda`

IAM → **Roles** → **Crear rol** → **Política de confianza personalizada** → pega `iam/4-confianza-rol-lambda.json` → sin políticas administradas → nombre `cartec-lms-api-preview-lambda`. Luego **Crear política insertada** → pega `iam/5-permisos-rol-lambda.json` → nombre `permisos-api-preview`.

Para qué sirve: el rol de GitHub **no** puede crear roles; solo puede "pasar" este rol ya hecho a la Lambda. Así, aunque alguien tomara control del workflow, no podría fabricarse un rol con más poder. Este rol escribe sus logs y, para los materiales, solo toca archivos bajo `t/` del bucket `cartec-lms-materiales-preview-717827130960` y lee su llave de firma en SSM (`/cartec-lms/preview/*`). Si ya creaste el rol con la versión anterior de `iam/5`, reemplaza su política insertada con la nueva.

### 3. Rol `cartec-github-deploy`

IAM → **Roles** → **Crear rol** → **Política de confianza personalizada** → pega `iam/1-confianza-github.json`.
- No adjuntes políticas administradas → Siguiente.
- Nombre: `cartec-github-deploy` → Crear.
- Abre el rol → **Agregar permisos** → **Crear política insertada** → JSON → pega `iam/3-permisos-cartec-github-deploy.json` → nombre `desplegar-cartec-lms`.

La confianza solo acepta la rama `main` de este repo: otro repo, otra rama o un fork no pueden usar el rol. GitHub manda la identidad (`sub`) con los números fijos de tu cuenta y del repo (`repo:iCarlosCarhuas@87269782/cartec-lms@1520129658:ref:refs/heads/main`), así que la política acepta esa forma y la clásica sin números. Los números no cambian si renombras la cuenta o el repo, y evitan que alguien que registre después el mismo nombre use el rol.

### 4. Crear el repo privado y dar acceso a Claude

En github.com → **New repository** → nombre `cartec-lms`, **Private**, sin README ni .gitignore (vacío). Luego en **Settings → GitHub Apps** (o en tu cuenta: Settings → Applications → Claude → Configure) dale acceso a `cartec-lms` a la app de Claude, para que pueda subir el código.

### 5. Decirle a GitHub qué rol usar

En el repo: **Settings → Secrets and variables → Actions → pestaña Variables → New repository variable**
- Nombre: `AWS_ROLE_ARN`
- Valor: `arn:aws:iam::717827130960:role/cartec-github-deploy`

Es una variable, no un secreto: el ARN no da acceso por sí solo.

Con esta variable puesta, cada push a `main` despliega a preview. Sin ella, solo corren las pruebas.

### 6. Crear la app de Amplify (una vez)

Abre **CloudShell** (ícono `>_` arriba en la consola, región us-east-2) y pega:

```bash
mkdir -p ~/cartec && cd ~/cartec
cat > amplify.jsonc <<'JSON'
{
  "name": "cartec-lms",
  "deploy": { "output_directory": "app/build/web" },
  "spa_fallback": "/index.html",
  "backend": {}
}
JSON
aws amplifygen3 create --name cartec-lms
```

`create` también crea roles de servicio llamados `Amplify-cartec-lms-...`. Tu usuario `cartec` solo puede crear roles que empiecen con `cartec-`, así que si ves `AccessDenied` sobre un rol, corre lo mismo en CloudShell como root. El rol de GitHub no puede hacerlo a propósito (no crea ni lee roles).

El primer deploy desde GitHub crea la base, aplica las migraciones y configura el login con el `amplify.jsonc` real del repo.

### 7. Primer despliegue (cuando lo apruebes)

Repo → **Actions** → *Pruebas y despliegue a preview* → **Run workflow** (marca "Cargar cursos de EJEMPLO" si quieres los cursos de prueba). Al terminar, el log muestra la dirección del sitio y de la API.

### 8. Materiales y videos (cuando quieras activarlos, con tu usuario `cartec`)

No necesita root: tu usuario `cartec` puede crear buckets, CloudFront y parámetros de SSM. Lo más cómodo es **CloudShell** en us-east-2 con el repo clonado.

1. `bash scripts/crear-llaves-cloudfront.sh preview`: guarda la llave privada cifrada en SSM y deja la pública en `/tmp`.
2. Crea la pila del almacén (usa la dirección del sitio que mostró el primer despliegue):
   ```
   aws cloudformation deploy --region us-east-2 --template-file infra/almacenamiento.yaml \
     --stack-name cartec-lms-almacen-preview \
     --parameter-overrides Entorno=preview AppOrigin=https://TU-SITIO \
       LlavePublicaPem="$(cat /tmp/cartec-cloudfront-preview.pub.pem)"
   ```
3. Vuelve a correr el workflow: el despliegue encuentra la pila y le pasa el bucket y la llave a la API.

Hasta que hagas esto, la API funciona igual y la sección de materiales responde "no disponible".

## Qué puede y qué no puede hacer el rol

| Puede | No puede |
|---|---|
| Desplegar la app `cartec-lms` (web + migraciones) y leer su URL y clave pública | Crear o borrar apps, entornos o ramas de Amplify; leer datos de la base (`amplifygen3:Connect`) |
| Crear/actualizar la pila `cartec-lms-api-*`, su Lambda, su grupo de logs y el bucket de SAM | Tocar cualquier otra Lambda, pila, bucket o grupo de logs |
| Pasar el rol ya creado `cartec-lms-api-preview-lambda` a la Lambda | Crear, editar o borrar roles; pasar roles a otro servicio |
| Leer las salidas de la pila `cartec-lms-almacen-*` | Crear, cambiar o borrar el bucket, CloudFront o las llaves |

La guía de AWS advierte que los permisos de despliegue de backend alcanzan a todos los backends de la cuenta. Si mañana tienes otros clientes, lo más seguro es una cuenta de AWS por entorno o por cliente.

## Si el primer run falla con `AccessDenied`

El mensaje dice qué acción falta (por ejemplo `amplifygen3:Algo`). Agrégala a la política insertada del rol solo con el mismo `Resource` de su grupo, y vuelve a correr. No le pongas `"Action": "*"` ni `AdministratorAccess`.

## Cargar los cursos de ejemplo desde GitHub (opcional)

`backend seed` necesita acceso total a la base de preview. Si quieres que GitHub lo haga, agrega también `iam/opcional-sembrar-preview.json` como segunda política insertada. Si prefieres no darle ese poder a GitHub, corre `aws amplifygen3 backend seed --env preview` una vez desde CloudShell con el repo clonado.

## Producción

Este workflow solo despliega a preview. Para producción, lo recomendado es un segundo workflow manual (`workflow_dispatch`) con un **environment** de GitHub llamado `production` que pida tu aprobación, y una segunda condición en la confianza del rol: `repo:iCarlosCarhuas/cartec-lms:environment:production`.
