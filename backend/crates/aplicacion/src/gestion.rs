//! Casos de uso de gestión (paneles de docente y de admin).
//!
//! Regla de oro: el backend NO decide quién es docente o admin mirando
//! un dato que manda la app. Solo valida la forma de los datos y pasa el
//! token del usuario; la base (RLS + funciones invoker) decide el permiso.

use uuid::Uuid;

use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, PreguntaCruda, Rol, UsuarioId};
use dominio::ids::{CursoId, EvaluacionId, LeccionId, ModuloId};
use dominio::institucion::Slug;
use dominio::Resultado;

use crate::casos_de_uso::Lms;
use crate::puertos::Contexto;

/// Pregunta tal como la manda la app (antes de validar).
pub struct PreguntaEntrada {
    pub enunciado: String,
    pub puntaje: Option<f64>,
    pub opciones: Vec<(String, bool)>,
}

/// Lo que ve un docente al abrir su panel.
#[derive(Debug, Clone, PartialEq)]
pub struct PanelDocente {
    pub contexto: MiContexto,
    pub cursos: Vec<CursoGestionado>,
}

impl Lms {
    pub async fn mi_contexto(&self, ctx: &Contexto, slug: &str) -> Resultado<MiContexto> {
        ctx.requiere_sesion()?;
        self.gestion.mi_contexto(ctx, &Slug::parse(slug)?).await
    }

    pub async fn panel_docente(&self, ctx: &Contexto, slug: &str) -> Resultado<PanelDocente> {
        let contexto = self.mi_contexto(ctx, slug).await?;
        // Atajo de cortesía: si no enseña, ni preguntamos (la base igual
        // devolvería una lista vacía).
        let cursos = if contexto.puede_ensenar() { self.gestion.cursos_gestionados(ctx, contexto.tenant).await? } else { vec![] };
        Ok(PanelDocente { contexto, cursos })
    }

    pub async fn crear_modulo(&self, ctx: &Contexto, curso: CursoId, titulo: &str) -> Resultado<ModuloId> {
        ctx.requiere_sesion()?;
        self.gestion.crear_modulo(ctx, curso, &NuevoModulo::parse(titulo)?).await
    }

    pub async fn eliminar_modulo(&self, ctx: &Contexto, modulo: ModuloId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.gestion.eliminar_modulo(ctx, modulo).await
    }

    #[allow(clippy::too_many_arguments)] // son los campos del formulario, uno por parámetro
    pub async fn crear_leccion(
        &self,
        ctx: &Contexto,
        modulo: ModuloId,
        titulo: &str,
        tipo: &str,
        duracion_min: Option<u16>,
        cuerpo: &str,
        url_video: Option<&str>,
    ) -> Resultado<LeccionId> {
        ctx.requiere_sesion()?;
        let nueva = NuevaLeccion::parse(titulo, tipo, duracion_min, cuerpo, url_video)?;
        self.gestion.crear_leccion(ctx, modulo, &nueva).await
    }

    pub async fn eliminar_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.gestion.eliminar_leccion(ctx, leccion).await
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn crear_evaluacion(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        titulo: &str,
        modulo: Option<Uuid>,
        nota_aprobacion: f64,
        max_intentos: u8,
        preguntas: Vec<PreguntaEntrada>,
    ) -> Resultado<EvaluacionId> {
        ctx.requiere_sesion()?;
        let crudas = preguntas
            .into_iter()
            .map(|p| PreguntaCruda { enunciado: p.enunciado, puntaje: p.puntaje, opciones: p.opciones })
            .collect();
        let nueva = NuevaEvaluacion::parse(titulo, modulo.map(ModuloId), nota_aprobacion, max_intentos, crudas)?;
        self.gestion.crear_evaluacion(ctx, curso, &nueva).await
    }

    pub async fn notas_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<NotaAlumno>> {
        ctx.requiere_sesion()?;
        self.gestion.notas(ctx, curso).await
    }

    pub async fn miembros(&self, ctx: &Contexto, slug: &str) -> Resultado<Vec<Miembro>> {
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.gestion.miembros(ctx, contexto.tenant).await
    }

    pub async fn asignar_rol(&self, ctx: &Contexto, slug: &str, usuario: &str, rol: &str) -> Resultado<()> {
        let usuario = UsuarioId::parse(usuario)?;
        let rol: Rol = rol.parse()?;
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.gestion.asignar_rol(ctx, contexto.tenant, &usuario, rol).await?;
        tracing::info!(rol = rol.como_texto(), "rol asignado");
        Ok(())
    }

    pub async fn quitar_rol(&self, ctx: &Contexto, slug: &str, usuario: &str, rol: &str) -> Resultado<()> {
        let usuario = UsuarioId::parse(usuario)?;
        let rol: Rol = rol.parse()?;
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.gestion.quitar_rol(ctx, contexto.tenant, &usuario, rol).await?;
        tracing::info!(rol = rol.como_texto(), "rol quitado");
        Ok(())
    }
}
