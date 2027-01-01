# CARTEC Aula Virtual (LMS)

LMS de Academia CARTEC (Ciencia · Matemática · Física), multitenant y listo para varias academias.

```
lms-cartec/
├── amplify.jsonc          # Hosting + backend de Amplify (Auth, Postgres, Data API)
├── migrations/            # 10 migraciones SQL: esquema 3FN, RLS, vistas, funciones, bitácora, accesos
├── seed.sql               # cursos de EJEMPLO (solo preview/local)
├── backend/               # API en Rust, arquitectura hexagonal
│   └── crates/
│       ├── dominio/            reglas y tipos del negocio (sin HTTP ni base)
│       ├── aplicacion/         casos de uso + puertos (traits)
│       ├── adaptador-amplify/  implementa los puertos con Amplify Auth + Data API
│       └── api/                HTTP (axum); corre local o en AWS Lambda
├── app/                   # Flutter (web hoy; Android, iOS y escritorio después)
├── functions/template.yaml# Lambda de la API (AWS SAM)
├── .github/workflows/   # pruebas + despliegue a preview con OIDC
├── iam/                 # roles de GitHub y de la Lambda (confianza y permisos mínimos)
├── scripts/               # desplegar.sh, probar-base-local.sh, generar_seed.py
├── tests/sql/             # pruebas de RLS y auditoría del esquema
└── docs/                  # GUIA_USO, ARQUITECTURA, GUIA_DESPLIEGUE, GUIA_GITHUB
```

Flujo de una petición:

```
Flutter ──HTTPS──▶ Lambda (Rust) ──token del usuario──▶ Amplify Data API ──▶ PostgreSQL (RLS)
                        └──────────── login (BFF) ─────▶ Amplify Auth
```

- Cómo se usa (admin, docente, alumno): `docs/GUIA_USO.md`.
- Por qué está hecho así (3FN, RLS multitenant, hexagonal, OWASP), para reutilizar en otros SaaS: `docs/ARQUITECTURA.md`.
- Despliegue automático desde GitHub: `docs/GUIA_GITHUB.md` (recomendado).
- Despliegue manual desde una terminal: `docs/GUIA_DESPLIEGUE.md`.
- Pruebas: `cd backend && cargo test --workspace`, `bash scripts/probar-base-local.sh` y `cd app && flutter test`.

## La app por rol

| Rol | Qué ve | Pantallas |
|---|---|---|
| Visitante | Portada, catálogo, detalle de curso, verificar certificado | `ui/publico/` |
| Alumno | Mi aprendizaje, lecciones, evaluaciones, certificado | `ui/alumno/` |
| Docente | Mis cursos, editor (módulos, lecciones con vista previa), constructor de evaluaciones, notas | `ui/docente/` |
| Admin | Resumen de la institución y miembros con sus roles | `ui/admin/` |
| Admin | `/cartec-dashboard`: quién entra y hasta cuándo (accesos, pagos, planes, equipo) | `ui/dashboard/` |

El menú se arma con `GET /v1/instituciones/{slug}/yo`, pero ocultar un botón no es seguridad: cada petición la revisa la base con RLS.
