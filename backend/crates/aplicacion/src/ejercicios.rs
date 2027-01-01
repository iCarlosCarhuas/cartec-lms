//! Casos de uso de Práctica y Refuerzo.
//!
//! Generar variantes con IA sigue este orden: (1) la base dice que eres
//! docente del curso y reserva cupo del mes (sin cupo, ni se llama a la
//! IA: no hay costo), (2) la IA propone, (3) cada propuesta pasa la MISMA
//! validación que una escrita a mano, (4) se guarda en borrador. El alumno
//! solo la ve cuando el docente la aprueba.

use dominio::ejercicios::{NuevoEjercicio, PedidoVariantes};
use dominio::ids::{CursoId, EvaluacionId};
use dominio::{ErrorDominio, Resultado};
use uuid::Uuid;

use crate::casos_de_uso::Lms;
use crate::puertos::Contexto;

/// El original tal como lo devuelve la base al docente (con clave).
fn original_desde_json(v: &serde_json::Value) -> Resultado<NuevoEjercicio> {
    let t = |k: &str| v.get(k).and_then(|x| x.as_str()).unwrap_or_default().to_owned();
    let mut ops: Vec<(String, String)> = v
        .get("opciones")
        .and_then(|o| o.as_array())
        .into_iter()
        .flatten()
        .map(|o| {
            (
                o.get("letra").and_then(|l| l.as_str()).unwrap_or_default().to_owned(),
                o.get("texto").and_then(|l| l.as_str()).unwrap_or_default().to_owned(),
            )
        })
        .collect();
    ops.sort();
    let textos: Vec<String> = ops.into_iter().map(|(_, t)| t).collect();
    NuevoEjercicio::parse(&t("enunciado"), &t("nivel"), &textos, &t("clave"), &t("solucion"))
}

impl Lms {
    pub async fn ejercicios_del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<serde_json::Value> {
        ctx.requiere_sesion()?;
        self.ejercicios.del_curso(ctx, curso).await
    }

    pub async fn crear_ejercicio(&self, ctx: &Contexto, curso: CursoId, e: NuevoEjercicio, fuente: Option<&str>) -> Resultado<Uuid> {
        ctx.requiere_sesion()?;
        if fuente.is_some_and(|f| f.chars().count() > 500) {
            return Err(ErrorDominio::validacion("la fuente tiene hasta 500 caracteres"));
        }
        self.ejercicios.crear(ctx, curso, &e, fuente.map(str::trim).filter(|f| !f.is_empty())).await
    }

    pub async fn crear_variante(&self, ctx: &Contexto, origen: Uuid, e: NuevoEjercicio) -> Resultado<Uuid> {
        ctx.requiere_sesion()?;
        self.ejercicios.crear_variante(ctx, origen, &e, false).await
    }

    /// Variantes con IA, en borrador. Devuelve los ids creados.
    #[allow(clippy::too_many_arguments)] // campos del formulario del docente
    pub async fn generar_variantes(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        origen: Uuid,
        grado: &str,
        cantidad: u8,
        nivel: Option<&str>,
        con_figura: bool,
    ) -> Resultado<Vec<Uuid>> {
        ctx.requiere_sesion()?;
        let lista = self.ejercicios.del_curso(ctx, curso).await?;
        let original = lista
            .as_array()
            .and_then(|l| l.iter().find(|e| e.get("id").and_then(|i| i.as_str()) == Some(&origen.to_string())))
            .filter(|e| e.get("origen_id").is_none() || e.get("origen_id").is_some_and(|o| o.is_null()))
            .ok_or(ErrorDominio::NoEncontrado("ejercicio"))?;
        let pedido = PedidoVariantes {
            original: original_desde_json(original)?,
            grado: grado.trim().to_owned(),
            cantidad,
            nivel: nivel.map(str::parse).transpose()?,
            con_figura,
        };
        pedido.validar()?;
        // Primero la base: rol y cupo. Sin cupo no se gasta nada.
        self.ejercicios.reservar_ia(ctx, origen, cantidad).await?;
        let propuestas = self.generador.variantes(&pedido).await?;
        let mut ids = Vec::new();
        for p in propuestas.into_iter().take(cantidad as usize) {
            // La misma validación que a mano (ya viene como NuevoEjercicio);
            // además, que no repita el original.
            if p.enunciado == pedido.original.enunciado {
                tracing::warn!("la IA devolvió el mismo enunciado del original; se descarta");
                continue;
            }
            ids.push(self.ejercicios.crear_variante(ctx, origen, &p, true).await?);
        }
        tracing::info!(variantes = ids.len(), "variantes generadas en borrador");
        Ok(ids)
    }

    pub async fn publicar_ejercicio(&self, ctx: &Contexto, id: Uuid, publicar: bool) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.ejercicios.publicar(ctx, id, publicar).await
    }

    pub async fn borrar_ejercicio(&self, ctx: &Contexto, id: Uuid) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.ejercicios.borrar(ctx, id).await
    }

    pub async fn revisar_ejercicio(&self, ctx: &Contexto, id: Uuid, letra: &str) -> Resultado<serde_json::Value> {
        ctx.requiere_sesion()?;
        let l = letra.trim().to_uppercase();
        let letra = match l.as_str() {
            "A" | "B" | "C" | "D" | "E" => l.chars().next().unwrap_or('A'),
            _ => return Err(ErrorDominio::validacion("elige una alternativa de la A a la E")),
        };
        self.ejercicios.revisar(ctx, id, letra).await
    }

    pub async fn ejercicio_a_evaluacion(&self, ctx: &Contexto, id: Uuid, evaluacion: EvaluacionId) -> Resultado<Uuid> {
        ctx.requiere_sesion()?;
        self.ejercicios.a_evaluacion(ctx, id, evaluacion).await
    }
}
