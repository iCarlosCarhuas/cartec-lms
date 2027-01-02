#!/usr/bin/env bash
# Crea una base vacía, aplica la simulación de Amplify, las migraciones,
# el seed y las pruebas de RLS. Uso:
#   PGHOST=/tmp/pg PGPORT=5433 PGUSER=postgres scripts/probar-base-local.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB="${DB:-lms_cartec_test}"
dropdb --if-exists "$DB"
createdb "$DB"
run() { psql -v ON_ERROR_STOP=1 -q -X -d "$DB" -f "$1"; }
run tests/sql/00_simular_amplify.sql
for f in migrations/*.sql; do echo "-> $f"; run "$f"; done
echo "-> seed.sql (2 veces: debe ser idempotente)"; run seed.sql; run seed.sql
echo "-> tests/sql/10_rls_y_reglas.sql"; run tests/sql/10_rls_y_reglas.sql
echo "-> tests/sql/30_gestion.sql"; run tests/sql/30_gestion.sql
echo "-> tests/sql/50_accesos.sql"; run tests/sql/50_accesos.sql
echo "-> tests/sql/40_materiales.sql"; run tests/sql/40_materiales.sql
echo "-> tests/sql/60_admins.sql"; run tests/sql/60_admins.sql
echo "-> tests/sql/70_ejercicios.sql"; run tests/sql/70_ejercicios.sql
echo "-> tests/sql/80_cursos.sql"; run tests/sql/80_cursos.sql
echo "-> tests/sql/85_pedidos.sql"; run tests/sql/85_pedidos.sql
echo "-> tests/sql/90_matricula.sql"; run tests/sql/90_matricula.sql
echo "-> tests/sql/95_perfil.sql"; run tests/sql/95_perfil.sql
echo "-> tests/sql/20_auditoria.sql"; run tests/sql/20_auditoria.sql
echo "OK: migraciones, seed y pruebas pasaron"
