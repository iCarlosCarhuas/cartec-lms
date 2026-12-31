//! Puertos (interfaces) que la aplicación necesita del mundo exterior.

use async_trait::async_trait;

use dominio::aprendizaje::{ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::{EstructuraCurso, EvaluacionResumen, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::identidad::{Credenciales, NombrePersona, Sesion, TokenAcceso, TokenSesion};
use dominio::ids::{CursoId, EvaluacionId, InscripcionId, LeccionId, TenantId};
use dominio::institucion::{Institucion, Slug};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};
use dominio::{ErrorDominio, Resultado};

/// Quién hace la petición. Lo único que el backend conoce del usuario es
/// su token: los adaptadores lo reenvían y la BASE decide qué puede ver
/// (RLS). El backend nunca "confía" en un id de usuario que no verificó.
#[derive(Debug, Clone, Default)]
pub struct Contexto {
    pub acceso: Option<TokenAcceso>,
}

impl Contexto {
    pub fn visitante() -> Self {
        Self { acceso: None }
    }

    pub fn con_token(acceso: TokenAcceso) -> Self {
        Self { acceso: Some(acceso) }
    }

    pub fn requiere_sesion(&self) -> Resultado<&TokenAcceso> {
        self.acceso.as_ref().ok_or(ErrorDominio::SinSesion)
    }
}

/// Lo que ve un alumno (o docente) de un curso además de su estructura.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct VistaPersonal {
    pub inscrito: bool,
    pub lecciones_completadas: Vec<LeccionId>,
    pub evaluaciones: Vec<EvaluacionResumen>,
}

#[async_trait]
pub trait ProveedorIdentidad: Send + Sync {
    async fn registrar(&self, credenciales: &Credenciales, nombre: &NombrePersona) -> Resultado<Sesion>;
    async fn ingresar(&self, credenciales: &Credenciales) -> Resultado<Sesion>;
    async fn renovar(&self, sesion: &TokenSesion) -> Resultado<TokenAcceso>;
    async fn salir(&self, sesion: &TokenSesion) -> Resultado<()>;
}

#[async_trait]
pub trait RepositorioCatalogo: Send + Sync {
    async fn institucion(&self, slug: &Slug) -> Resultado<Institucion>;
    async fn cursos_publicados(&self, ctx: &Contexto, tenant: TenantId, busqueda: Option<&TerminoBusqueda>) -> Resultado<Vec<ResumenCurso>>;
    async fn estructura(&self, ctx: &Contexto, curso: CursoId) -> Resultado<EstructuraCurso>;
    async fn vista_personal(&self, ctx: &Contexto, curso: CursoId) -> Resultado<VistaPersonal>;
    async fn crear_curso(&self, ctx: &Contexto, tenant: TenantId, nuevo: &NuevoCurso) -> Resultado<CursoId>;
    async fn publicar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()>;
    async fn estadisticas(&self, slug: &Slug) -> Resultado<EstadisticasPublicas>;
    async fn reporte(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<FilaReporte>>;
}

#[async_trait]
pub trait RepositorioAprendizaje: Send + Sync {
    async fn unirse(&self, ctx: &Contexto, slug: &Slug, nombre: Option<&NombrePersona>) -> Resultado<TenantId>;
    async fn inscribir(&self, ctx: &Contexto, curso: CursoId) -> Resultado<InscripcionId>;
    async fn contenido(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<ContenidoLeccion>;
    async fn completar(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<bool>;
    async fn mis_cursos(&self, ctx: &Contexto) -> Resultado<Vec<CursoEnProgreso>>;
}

#[async_trait]
pub trait RepositorioEvaluaciones: Send + Sync {
    async fn para_rendir(&self, ctx: &Contexto, evaluacion: EvaluacionId) -> Resultado<EvaluacionParaRendir>;
    async fn enviar(&self, ctx: &Contexto, evaluacion: EvaluacionId, respuestas: &RespuestasEnviadas) -> Resultado<ResultadoIntento>;
    async fn verificar(&self, codigo: &CodigoCertificado) -> Resultado<Option<CertificadoVerificado>>;
}

/// Avisos (correo, WhatsApp, cola...). Hoy hay un adaptador que solo
/// escribe en el log; mañana uno con Amazon SES sin tocar los casos de uso.
#[async_trait]
pub trait Notificador: Send + Sync {
    async fn certificado_emitido(&self, codigo: &CodigoCertificado, evaluacion: &str) -> Resultado<()>;
}
