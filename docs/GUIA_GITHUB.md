# Desplegar desde GitHub (sin depender de tu computadora)

Cada push a `main` corre las pruebas y, cuando el rol de AWS esté listo, despliega a **preview**. GitHub no guarda ninguna clave de AWS: usa OIDC (un token de pocos minutos que AWS cambia por credenciales temporales).

```
push a main ─▶ GitHub Actions ─▶ pruebas (SQL + Rust + Flutter)
                     │
                     └─ token OIDC ─▶ AWS STS ─▶ rol cartec-github-deploy (solo este repo y main)
                                                    └─▶ amplifygen3 deploy + sam deploy
```

**No uses "Continuar con GitHub" en la consola de Amplify.** Esa opción hace que Amplify compile en sus servidores, y allí no hay Flutter ni Rust. Aquí compila GitHub y Amplify recibe la web ya lista (`--prebuilt`), como recomienda la guía oficial.

## Pasos que haces tú (una sola vez, ~15 minutos)

Hazlos como **root** solo si tu usuario `cartec` no puede crear proveedores de identidad ni políticas. Región: **us-east-2 (Ohio)**. Los archivos JSON están en la carpeta `iam/` del repo.

### 1. Conectar GitHub con AWS (proveedor OIDC)

IAM → **Proveedores de identidad** → **Agregar proveedor**:
- Tipo: **OpenID Connect**
- URL del proveedor: `https://token.actions.githubusercontent.com`
- Público (audience): `sts.amazonaws.com`

### 2. Política "límite" para la Lambda

IAM → **Políticas** → **Crear política** → pestaña JSON → pega `iam/2-limite-lambda.json`.
- Nombre: `cartec-limite-lambda` (exacto: el workflow y la plantilla lo buscan por este nombre)

Para qué sirve: GitHub puede crear el rol de la Lambda, pero solo con este límite puesto. Así, aunque alguien tomara control del workflow, no podría crearse un rol con más poder que "escribir logs".

### 3. Rol `cartec-github-deploy`

IAM → **Roles** → **Crear rol** → **Política de confianza personalizada** → pega `iam/1-confianza-github.json`.
- No adjuntes políticas administradas → Siguiente.
- Nombre: `cartec-github-deploy` → Crear.
- Abre el rol → **Agregar permisos** → **Crear política insertada** → JSON → pega `iam/3-permisos-cartec-github-deploy.json` → nombre `desplegar-cartec-lms`.

La confianza solo acepta `repo:iCarlosCarhuas/cartec-lms:ref:refs/heads/main`: otro repo, otra rama o un fork no pueden usar el rol.

### 4. Crear la app de Amplify (una vez)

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

El primer deploy desde GitHub crea la base, aplica las migraciones y configura el login con el `amplify.jsonc` real del repo.

### 5. Decirle a GitHub qué rol usar

En el repo: **Settings → Secrets and variables → Actions → pestaña Variables → New repository variable**
- Nombre: `AWS_ROLE_ARN`
- Valor: `arn:aws:iam::717827130960:role/cartec-github-deploy`

Es una variable, no un secreto: el ARN no da acceso por sí solo.

### 6. Primer despliegue

Repo → **Actions** → *Pruebas y despliegue a preview* → **Run workflow** (marca "Cargar cursos de EJEMPLO" si quieres los cursos de prueba). Al terminar, el log muestra la dirección del sitio y de la API.

## Qué puede y qué no puede hacer el rol

| Puede | No puede |
|---|---|
| Desplegar la app `cartec-lms` (web + migraciones) y leer su URL y clave pública | Crear o borrar apps, entornos o ramas de Amplify; leer datos de la base (`amplifygen3:Connect`) |
| Crear/actualizar la pila `cartec-lms-api-*`, su Lambda, su grupo de logs y el bucket de SAM | Tocar cualquier otra Lambda, pila, bucket o grupo de logs |
| Crear el rol `cartec-lms-api-*` **solo con el límite** `cartec-limite-lambda` | Quitar ese límite o pasar el rol a otro servicio que no sea Lambda |

La guía de AWS advierte que los permisos de despliegue de backend alcanzan a todos los backends de la cuenta. Si mañana tienes otros clientes, lo más seguro es una cuenta de AWS por entorno o por cliente.

## Si el primer run falla con `AccessDenied`

El mensaje dice qué acción falta (por ejemplo `amplifygen3:Algo`). Agrégala a la política insertada del rol solo con el mismo `Resource` de su grupo, y vuelve a correr. No le pongas `"Action": "*"` ni `AdministratorAccess`.

## Cargar los cursos de ejemplo desde GitHub (opcional)

`backend seed` necesita acceso total a la base de preview. Si quieres que GitHub lo haga, agrega también `iam/opcional-sembrar-preview.json` como segunda política insertada. Si prefieres no darle ese poder a GitHub, corre `aws amplifygen3 backend seed --env preview` una vez desde CloudShell con el repo clonado.

## Producción

Este workflow solo despliega a preview. Para producción, lo recomendado es un segundo workflow manual (`workflow_dispatch`) con un **environment** de GitHub llamado `production` que pida tu aprobación, y una segunda condición en la confianza del rol: `repo:iCarlosCarhuas/cartec-lms:environment:production`.
