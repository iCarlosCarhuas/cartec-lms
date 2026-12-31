//! Casos de uso: cada método es una acción completa del negocio.
//! Orquestan puertos y aplican reglas del dominio. No saben de HTTP.

use std::sync::Arc;

use uuid::Uuid;

use dominio::aprendizaje::{Avance, ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::{EstructuraCurso, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::identidad::{Credenciales, NombrePersona, Sesion, TokenAcceso, TokenSesion};
use dominio::ids::{CategoriaId, CursoId, EvaluacionId, InscripcionId, LeccionId, OpcionId, PreguntaId};
use dominio::institucion::{Institucion, Slug};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::puertos::*;

#[derive(Clone)]
pub struct Lms {
    pub identidad: Arc<dyn ProveedorIdentidad>,
    pub catalogo: Arc<dyn RepositorioCatalogo>,
    pub aprendizaje: Arc<dyn RepositorioAprendizaje>,
    pub evaluaciones: Arc<dyn RepositorioEvaluaciones>,
    pub gestion: Arc<dyn RepositorioGestion>,
    pub materiales: Arc<dyn RepositorioMateriales>,
    pub almacen: Arc<dyn AlmacenArchivos>,
    pub notificador: Arc<dyn Notificador>,
}

/// Detalle de un curso tal como lo ve quien pregunta.
#[derive(Debug, Clone, PartialEq)]
pub struct DetalleCurso {
    pub estructura: EstructuraCurso,
    pub personal: VistaPersonal,
    pub avance: Option<Avance>,
}

impl Lms {
    // ------------------------------------------------------------------
    // Identidad
    // ------------------------------------------------------------------

    /// Crea la cuenta y la une a la institución como alumno.
    /// Revisa ANTES si la institución acepta registros, para no crear
    /// cuentas huérfanas.
    pub async fn registrar(&self, slug: &str, email: &str, contrasena: &str, nombre: &str) -> Resultado<Sesion> {
        let slug = Slug::parse(slug)?;
        let credenciales = Credenciales::parse(email, contrasena)?;
        let nombre = NombrePersona::parse(nombre)?;

        let institucion = self.catalogo.institucion(&slug).await?;
        if !institucion.registro_abierto {
            return Err(ErrorDominio::Regla(ReglaIncumplida::RegistroCerrado));
        }

        let sesion = self.identidad.registrar(&credenciales, &nombre).await?;
        let ctx = Contexto::con_token(sesion.acceso.clone());
        self.aprendizaje.unirse(&ctx, &slug, Some(&nombre)).await?;
        tracing::info!(institucion = slug.as_str(), "cuenta registrada");
        Ok(sesion)
    }

    pub async fn ingresar(&self, email: &str, contrasena: &str) -> Resultado<Sesion> {
        // Mismo error para "correo no existe" y "contraseña mala": no
        // revelamos qué correos tienen cuenta (enumeración, OWASP A07).
        let credenciales = Credenciales::parse(email, contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        self.identidad.ingresar(&credenciales).await
    }

    pub async fn renovar(&self, sesion: &str) -> Resultado<TokenAcceso> {
        self.identidad.renovar(&TokenSesion::parse(sesion)?).await
    }

    pub async fn salir(&self, sesion: &str) -> Resultado<()> {
        self.identidad.salir(&TokenSesion::parse(sesion)?).await
    }

    // ------------------------------------------------------------------
    // Catálogo
    // ------------------------------------------------------------------

    pub async fn catalogo(&self, ctx: &Contexto, slug: &str, q: Option<&str>) -> Resultado<(Institucion, Vec<ResumenCurso>)> {
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        let busqueda = TerminoBusqueda::parse(q);
        let cursos = self.catalogo.cursos_publicados(ctx, institucion.id, busqueda.as_ref()).await?;
        Ok((institucion, cursos))
    }

    pub async fn estadisticas(&self, slug: &str) -> Resultado<EstadisticasPublicas> {
        self.catalogo.estadisticas(&Slug::parse(slug)?).await
    }

    pub async fn detalle_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<DetalleCurso> {
        let estructura = self.catalogo.estructura(ctx, curso).await?;
        let personal = if ctx.acceso.is_some() { self.catalogo.vista_personal(ctx, curso).await? } else { VistaPersonal::default() };
        let avance = personal
            .inscrito
            .then(|| Avance { completadas: personal.lecciones_completadas.len() as u32, total: estructura.total_lecciones() });
        Ok(DetalleCurso { estructura, personal, avance })
    }

    pub async fn crear_curso(
        &self,
        ctx: &Contexto,
        slug: &str,
        titulo: &str,
        descripcion: &str,
        categoria: Option<Uuid>,
    ) -> Resultado<CursoId> {
        ctx.requiere_sesion()?;
        let nuevo = NuevoCurso::parse(titulo, descripcion, categoria.map(CategoriaId))?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.catalogo.crear_curso(ctx, institucion.id, &nuevo).await
    }

    /// Regla del dominio: no se publica un curso sin lecciones.
    pub async fn publicar_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let estructura = self.catalogo.estructura(ctx, curso).await?;
        estructura.validar_publicable()?;
        self.catalogo.publicar(ctx, curso).await
    }

    pub async fn reporte(&self, ctx: &Contexto, slug: &str) -> Resultado<Vec<FilaReporte>> {
        ctx.requiere_sesion()?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.catalogo.reporte(ctx, institucion.id).await
    }

    // ------------------------------------------------------------------
    // Aprendizaje
    // ------------------------------------------------------------------

    /// Inscribirse: se une a la institución si hace falta (idempotente) y
    /// luego se inscribe (idempotente). Dos pasos, un solo caso de uso.
    pub async fn inscribirme(&self, ctx: &Contexto, slug: &str, curso: CursoId) -> Resultado<InscripcionId> {
        ctx.requiere_sesion()?;
        let slug = Slug::parse(slug)?;
        self.aprendizaje.unirse(ctx, &slug, None).await?;
        self.aprendizaje.inscribir(ctx, curso).await
    }

    pub async fn contenido_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<ContenidoLeccion> {
        ctx.requiere_sesion()?;
        self.aprendizaje.contenido(ctx, leccion).await
    }

    pub async fn completar_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<bool> {
        ctx.requiere_sesion()?;
        self.aprendizaje.completar(ctx, leccion).await
    }

    pub async fn mi_aprendizaje(&self, ctx: &Contexto) -> Resultado<Vec<CursoEnProgreso>> {
        ctx.requiere_sesion()?;
        self.aprendizaje.mis_cursos(ctx).await
    }

    // ------------------------------------------------------------------
    // Evaluaciones y certificados
    // ------------------------------------------------------------------

    pub async fn evaluacion(&self, ctx: &Contexto, id: EvaluacionId) -> Resultado<EvaluacionParaRendir> {
        ctx.requiere_sesion()?;
        self.evaluaciones.para_rendir(ctx, id).await
    }

    /// Valida la forma en el dominio, califica en la base (atómico) y, si
    /// salió certificado, avisa. Si el aviso falla, el certificado ya está
    /// emitido: solo se registra el problema.
    pub async fn rendir(&self, ctx: &Contexto, id: EvaluacionId, crudas: Vec<(Uuid, Vec<Uuid>)>) -> Resultado<ResultadoIntento> {
        ctx.requiere_sesion()?;
        let evaluacion = self.evaluaciones.para_rendir(ctx, id).await?;
        let crudas = crudas.into_iter().map(|(p, os)| (PreguntaId(p), os.into_iter().map(OpcionId).collect())).collect();
        let respuestas = RespuestasEnviadas::validar(&evaluacion, crudas)?;
        let resultado = self.evaluaciones.enviar(ctx, id, &respuestas).await?;

        if let Some(codigo) = &resultado.certificado {
            if let Err(e) = self.notificador.certificado_emitido(codigo, &evaluacion.titulo).await {
                tracing::warn!(error = %e, "no se pudo avisar del certificado");
            }
        }
        Ok(resultado)
    }

    pub async fn verificar_certificado(&self, codigo: &str) -> Resultado<CertificadoVerificado> {
        let codigo = CodigoCertificado::parse(codigo)?;
        self.evaluaciones.verificar(&codigo).await?.ok_or(ErrorDominio::NoEncontrado("certificado"))
    }
}

#[cfg(test)]
mod tests;
