# CARTEC Aula Virtual (LMS)

LMS de Academia CARTEC (Ciencia · Matemática · Física), multitenant y listo para varias academias.

```
lms-cartec/
├── amplify.jsonc          # Hosting + backend de Amplify (Auth, Postgres, Data API)
├── migrations/            # 6 migraciones SQL: esquema 3FN, RLS, vistas, funciones, bitácora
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
└── docs/GUIA_DESPLIEGUE.md
```

Flujo de una petición:

```
Flutter ──HTTPS──▶ Lambda (Rust) ──token del usuario──▶ Amplify Data API ──▶ PostgreSQL (RLS)
                        └──────────── login (BFF) ─────▶ Amplify Auth
```

- Despliegue automático desde GitHub: `docs/GUIA_GITHUB.md` (recomendado).
- Despliegue manual desde una terminal: `docs/GUIA_DESPLIEGUE.md`.
- Pruebas: `cd backend && cargo test --workspace` y `bash scripts/probar-base-local.sh`.
