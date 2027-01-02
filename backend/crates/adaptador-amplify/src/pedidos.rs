//! Pedidos de ejercicios alternativos (migración 20), por funciones.

use async_trait::async_trait;
use serde_json::{json, Value};
use uuid::Uuid;

use aplicacion::puertos::{Contexto, RepositorioPedidos};
use dominio::ejercicios::PedidoEjercicios;
use dominio::ids::{CursoId, TenantId};
use dominio::Resultado;

use crate::cliente::ClienteAmplify;

#[async_trait]
impl RepositorioPedidos for ClienteAmplify {
    async fn crear(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        material: Option<Uuid>,
        ejercicio: Option<Uuid>,
        p: &PedidoEjercicios,
    ) -> Resultado<Uuid> {
        self.rpc(
            ctx,
            "crear_pedido_ejercicios",
            json!({
                "p_curso": curso.0, "p_material": material, "p_ejercicio": ejercicio,
                "p_grado": p.grado, "p_cantidad": p.cantidad,
                "p_basico": p.pct_basico, "p_intermedio": p.pct_intermedio, "p_avanzado": p.pct_avanzado,
                "p_con_figuras": p.con_figuras, "p_fuentes": p.fuentes, "p_notas": p.notas,
            }),
        )
        .await
    }

    async fn del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Value> {
        self.rpc(ctx, "pedidos_ejercicios_del_curso", json!({ "p_curso": curso.0 })).await
    }

    async fn pendientes(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Value> {
        self.rpc(ctx, "pedidos_ejercicios_pendientes", json!({ "p_tenant": tenant.0 })).await
    }

    async fn cambiar(&self, ctx: &Contexto, pedido: Uuid, accion: &str, resultado: Option<&str>) -> Resultado<()> {
        let (funcion, cuerpo) = match accion {
            "tomar" => ("tomar_pedido_ejercicios", json!({ "p_pedido": pedido })),
            "terminar" => ("terminar_pedido_ejercicios", json!({ "p_pedido": pedido, "p_resultado": resultado })),
            "fallar" => ("fallar_pedido_ejercicios", json!({ "p_pedido": pedido, "p_motivo": resultado })),
            _ => ("cancelar_pedido_ejercicios", json!({ "p_pedido": pedido })),
        };
        let _: Value = self.rpc(ctx, funcion, cuerpo).await?;
        Ok(())
    }

    async fn guardar(
        &self,
        ctx: &Contexto,
        pedido: Uuid,
        numero: u32,
        origen: Option<Uuid>,
        e: &dominio::ejercicios::NuevoEjercicio,
    ) -> Resultado<Uuid> {
        let opciones: Vec<Value> =
            e.opciones.iter().zip(['A', 'B', 'C', 'D', 'E']).map(|(t, l)| json!({ "letra": l.to_string(), "texto": t })).collect();
        self.rpc(
            ctx,
            "guardar_ejercicio_de_pedido",
            json!({
                "p_pedido": pedido, "p_numero": numero, "p_origen": origen,
                "p_enunciado": e.enunciado, "p_nivel": e.nivel.como_texto(), "p_opciones": opciones,
                "p_clave": e.clave.to_string(), "p_solucion": e.solucion,
            }),
        )
        .await
    }
}
