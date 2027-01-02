//! Pedidos de ejercicios alternativos. El docente deja el pedido con las
//! preguntas del método; el dueño lo resuelve con su Claude y el
//! conector del LMS (que usa estas mismas funciones). Todo lo que se
//! genera entra en borrador: el docente revisa antes de publicar.

use dominio::ejercicios::PedidoEjercicios;
use dominio::ids::CursoId;
use dominio::institucion::Slug;
use dominio::{ErrorDominio, Resultado};
use uuid::Uuid;

use crate::casos_de_uso::Lms;
use crate::puertos::Contexto;

impl Lms {
    pub async fn crear_pedido_ejercicios(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        material: Option<Uuid>,
        ejercicio: Option<Uuid>,
        p: &PedidoEjercicios,
    ) -> Resultado<Uuid> {
        ctx.requiere_sesion()?;
        if material.is_some() == ejercicio.is_some() {
            return Err(ErrorDominio::validacion("el pedido es sobre un documento o sobre un ejercicio"));
        }
        p.validar()?;
        self.pedidos.crear(ctx, curso, material, ejercicio, p).await
    }

    pub async fn pedidos_del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<serde_json::Value> {
        ctx.requiere_sesion()?;
        self.pedidos.del_curso(ctx, curso).await
    }

    pub async fn pedidos_pendientes(&self, ctx: &Contexto, slug: &str) -> Resultado<serde_json::Value> {
        ctx.requiere_sesion()?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.pedidos.pendientes(ctx, institucion.id).await
    }

    pub async fn cambiar_pedido(&self, ctx: &Contexto, pedido: Uuid, accion: &str, resultado: Option<&str>) -> Resultado<()> {
        ctx.requiere_sesion()?;
        if !matches!(accion, "tomar" | "terminar" | "fallar" | "cancelar") {
            return Err(ErrorDominio::validacion("acción desconocida"));
        }
        if resultado.is_some_and(|r| r.chars().count() > 1000) {
            return Err(ErrorDominio::validacion("el resultado puede tener hasta 1000 caracteres"));
        }
        self.pedidos.cambiar(ctx, pedido, accion, resultado).await
    }

    pub async fn guardar_ejercicio_de_pedido(
        &self,
        ctx: &Contexto,
        pedido: Uuid,
        numero: u32,
        origen: Option<Uuid>,
        e: &dominio::ejercicios::NuevoEjercicio,
    ) -> Resultado<Uuid> {
        ctx.requiere_sesion()?;
        if numero == 0 {
            return Err(ErrorDominio::validacion("el número empieza en 1"));
        }
        self.pedidos.guardar(ctx, pedido, numero, origen, e).await
    }
}
