//! Editar, estado, papelera y deshacer de cursos (migración 17). Todo por
//! funciones de la base, que revisan que gestiones el curso.

use async_trait::async_trait;
use serde_json::{json, Value};

use aplicacion::puertos::{Contexto, RepositorioCursos};
use dominio::catalogo::NuevoCurso;
use dominio::ids::{CursoId, TenantId};
use dominio::Resultado;

use crate::cliente::ClienteAmplify;

impl ClienteAmplify {
    async fn accion_curso(&self, ctx: &Contexto, funcion: &str, curso: CursoId) -> Resultado<()> {
        let _: Value = self.rpc(ctx, funcion, json!({ "p_curso": curso.0 })).await?;
        Ok(())
    }
}

#[async_trait]
impl RepositorioCursos for ClienteAmplify {
    async fn editar(&self, ctx: &Contexto, curso: CursoId, nuevo: &NuevoCurso) -> Resultado<()> {
        let _: Value = self
            .rpc(ctx, "editar_curso", json!({ "p_curso": curso.0, "p_titulo": nuevo.titulo, "p_descripcion": nuevo.descripcion }))
            .await?;
        Ok(())
    }

    async fn cambiar_estado(&self, ctx: &Contexto, curso: CursoId, estado: &str) -> Resultado<()> {
        let _: Value = self.rpc(ctx, "cambiar_estado_curso", json!({ "p_curso": curso.0, "p_estado": estado })).await?;
        Ok(())
    }

    async fn eliminar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        self.accion_curso(ctx, "eliminar_curso", curso).await
    }

    async fn restaurar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        self.accion_curso(ctx, "restaurar_curso", curso).await
    }

    async fn deshacer(&self, ctx: &Contexto, curso: CursoId) -> Resultado<String> {
        self.rpc(ctx, "deshacer_cambio_curso", json!({ "p_curso": curso.0 })).await
    }

    async fn papelera(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Value> {
        self.rpc(ctx, "cursos_en_papelera", json!({ "p_tenant": tenant.0 })).await
    }

    async fn eliminar_definitivo(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        self.accion_curso(ctx, "eliminar_curso_definitivo", curso).await
    }
}
