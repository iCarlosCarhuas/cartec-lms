//! Casos de uso de "Mis cursos": editar, despublicar, archivar, papelera,
//! deshacer y borrar para siempre.
//!
//! "Eliminar" no borra: manda a la papelera, y todo cambio se puede
//! deshacer porque la base guarda la versión anterior (migración 17).
//! Borrar para siempre es solo del admin, desde la papelera, y se lleva
//! también los archivos del almacén.

use dominio::catalogo::NuevoCurso;
use dominio::ids::CursoId;
use dominio::institucion::Slug;
use dominio::{ErrorDominio, Resultado};

use crate::casos_de_uso::Lms;
use crate::puertos::Contexto;

impl Lms {
    pub async fn editar_curso(&self, ctx: &Contexto, curso: CursoId, titulo: &str, descripcion: &str) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let nuevo = NuevoCurso::parse(titulo, descripcion, None)?;
        self.cursos.editar(ctx, curso, &nuevo).await
    }

    pub async fn cambiar_estado_curso(&self, ctx: &Contexto, curso: CursoId, estado: &str) -> Resultado<()> {
        ctx.requiere_sesion()?;
        match estado {
            "borrador" | "archivado" => self.cursos.cambiar_estado(ctx, curso, estado).await,
            "publicado" => self.publicar_curso(ctx, curso).await,
            _ => Err(ErrorDominio::validacion("el estado debe ser borrador, publicado o archivado")),
        }
    }

    pub async fn eliminar_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.cursos.eliminar(ctx, curso).await
    }

    pub async fn restaurar_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.cursos.restaurar(ctx, curso).await
    }

    pub async fn deshacer_cambio_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<String> {
        ctx.requiere_sesion()?;
        self.cursos.deshacer(ctx, curso).await
    }

    pub async fn cursos_en_papelera(&self, ctx: &Contexto, slug: &str) -> Resultado<serde_json::Value> {
        ctx.requiere_sesion()?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.cursos.papelera(ctx, institucion.id).await
    }

    /// Primero anota los archivos (después de borrar ya no se pueden
    /// listar), luego borra en la base (que revisa admin, papelera y que
    /// nadie se haya inscrito) y al final limpia el almacén.
    pub async fn eliminar_curso_definitivo(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let claves: Vec<_> = self.materiales.de_curso(ctx, curso).await.unwrap_or_default().into_iter().map(|m| m.clave).collect();
        self.cursos.eliminar_definitivo(ctx, curso).await?;
        for clave in claves {
            for r in [
                self.almacen.eliminar_carpeta(&clave.carpeta_derivados()).await,
                self.almacen.eliminar_derivado(&clave.llave_video()).await,
                self.almacen.eliminar(&clave).await,
            ] {
                if let Err(e) = r {
                    tracing::warn!(error = %e, clave = %clave, "no se pudo borrar un archivo del curso eliminado");
                }
            }
        }
        Ok(())
    }
}
