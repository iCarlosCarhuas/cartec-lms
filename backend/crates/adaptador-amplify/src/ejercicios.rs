//! Práctica y Refuerzo con funciones de la base (migración 16). Todo pasa
//! por funciones: las tablas no tienen grants para el usuario.

use async_trait::async_trait;
use serde_json::{json, Value};
use uuid::Uuid;

use aplicacion::puertos::{Contexto, RepositorioEjercicios};
use dominio::ejercicios::NuevoEjercicio;
use dominio::ids::{CursoId, EvaluacionId};
use dominio::Resultado;

use crate::cliente::ClienteAmplify;

fn opciones(e: &NuevoEjercicio) -> Value {
    Value::Array(e.opciones.iter().zip(['A', 'B', 'C', 'D', 'E']).map(|(t, l)| json!({ "letra": l.to_string(), "texto": t })).collect())
}

#[async_trait]
impl RepositorioEjercicios for ClienteAmplify {
    async fn del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Value> {
        self.rpc(ctx, "ejercicios_del_curso", json!({ "p_curso": curso.0 })).await
    }

    async fn crear(&self, ctx: &Contexto, curso: CursoId, e: &NuevoEjercicio, fuente: Option<&str>) -> Resultado<Uuid> {
        self.rpc(
            ctx,
            "crear_ejercicio",
            json!({
                "p_curso": curso.0, "p_enunciado": e.enunciado, "p_nivel": e.nivel.como_texto(),
                "p_opciones": opciones(e), "p_clave": e.clave.to_string(), "p_solucion": e.solucion, "p_fuente": fuente,
            }),
        )
        .await
    }

    async fn crear_variante(&self, ctx: &Contexto, origen: Uuid, e: &NuevoEjercicio, por_ia: bool) -> Resultado<Uuid> {
        self.rpc(
            ctx,
            "crear_variante",
            json!({
                "p_origen": origen, "p_enunciado": e.enunciado, "p_nivel": e.nivel.como_texto(),
                "p_opciones": opciones(e), "p_clave": e.clave.to_string(), "p_solucion": e.solucion,
                "p_generado_por": if por_ia { "ia" } else { "docente" },
            }),
        )
        .await
    }

    async fn publicar(&self, ctx: &Contexto, id: Uuid, publicar: bool) -> Resultado<()> {
        let _: Value = self.rpc(ctx, "publicar_ejercicio", json!({ "p_ejercicio": id, "p_publicar": publicar })).await?;
        Ok(())
    }

    async fn borrar(&self, ctx: &Contexto, id: Uuid) -> Resultado<()> {
        let _: Value = self.rpc(ctx, "borrar_ejercicio", json!({ "p_ejercicio": id })).await?;
        Ok(())
    }

    async fn revisar(&self, ctx: &Contexto, id: Uuid, letra: char) -> Resultado<Value> {
        self.rpc(ctx, "revisar_ejercicio", json!({ "p_ejercicio": id, "p_letra": letra.to_string() })).await
    }

    async fn a_evaluacion(&self, ctx: &Contexto, id: Uuid, evaluacion: EvaluacionId) -> Resultado<Uuid> {
        self.rpc(ctx, "agregar_ejercicio_a_evaluacion", json!({ "p_ejercicio": id, "p_evaluacion": evaluacion.0 })).await
    }

    async fn reservar_ia(&self, ctx: &Contexto, origen: Uuid, cantidad: u8) -> Resultado<u32> {
        let quedan: i64 = self.rpc(ctx, "reservar_generacion_ia", json!({ "p_origen": origen, "p_cantidad": cantidad })).await?;
        Ok(quedan.max(0) as u32)
    }
}
