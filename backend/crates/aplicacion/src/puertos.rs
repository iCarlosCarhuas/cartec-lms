//! Puertos (interfaces) que la aplicación necesita del mundo exterior.

use async_trait::async_trait;

use dominio::aprendizaje::{ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::{EstructuraCurso, EvaluacionResumen, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, Rol, UsuarioId};
use dominio::identidad::{Credenciales, NombrePersona, Sesion, TokenAcceso, TokenSesion};
use dominio::ids::{CursoId, EvaluacionId, InscripcionId, LeccionId, MaterialId, ModuloId, TenantId};
use dominio::institucion::{Institucion, Slug};
use dominio::materiales::{ClaveObjeto, EstadoMaterial, Material, MaterialRegistrado, NuevoMaterial, ParteSubida};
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
    async fn cursos_publicados(&self, ctx: &Contexto, tenant: TenantId, busqueda: Option<&TerminoBusqueda>)
        -> Resultado<Vec<ResumenCurso>>;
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

/// Gestión para docentes y admins. Cada método es UNA llamada a la base
/// (casi siempre una función que corre con los permisos del usuario).
#[async_trait]
pub trait RepositorioGestion: Send + Sync {
    async fn mi_contexto(&self, ctx: &Contexto, slug: &Slug) -> Resultado<MiContexto>;
    async fn cursos_gestionados(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<CursoGestionado>>;
    async fn crear_modulo(&self, ctx: &Contexto, curso: CursoId, nuevo: &NuevoModulo) -> Resultado<ModuloId>;
    async fn eliminar_modulo(&self, ctx: &Contexto, modulo: ModuloId) -> Resultado<()>;
    async fn crear_leccion(&self, ctx: &Contexto, modulo: ModuloId, nueva: &NuevaLeccion) -> Resultado<LeccionId>;
    async fn eliminar_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<()>;
    async fn crear_evaluacion(&self, ctx: &Contexto, curso: CursoId, nueva: &NuevaEvaluacion) -> Resultado<EvaluacionId>;
    async fn notas(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<NotaAlumno>>;
    async fn miembros(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Miembro>>;
    async fn asignar_rol(&self, ctx: &Contexto, tenant: TenantId, usuario: &UsuarioId, rol: Rol) -> Resultado<()>;
    async fn quitar_rol(&self, ctx: &Contexto, tenant: TenantId, usuario: &UsuarioId, rol: Rol) -> Resultado<()>;
}

/// Metadatos de los materiales, en la base (con la RLS del usuario).
#[async_trait]
pub trait RepositorioMateriales: Send + Sync {
    async fn registrar(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        leccion: Option<LeccionId>,
        nuevo: &NuevoMaterial,
    ) -> Resultado<MaterialRegistrado>;
    async fn de_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<Material>>;
    async fn uno(&self, ctx: &Contexto, id: MaterialId) -> Resultado<Material>;
    async fn marcar_subido(&self, ctx: &Contexto, id: MaterialId, tamano_real: u64, tipo_real: &str) -> Resultado<EstadoMaterial>;
    /// Borra la fila y devuelve la clave del objeto para borrarlo de S3.
    async fn eliminar(&self, ctx: &Contexto, id: MaterialId) -> Resultado<ClaveObjeto>;
}

/// Lo que S3 dice de un objeto ya subido.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InfoObjeto {
    pub tamano_bytes: u64,
    pub tipo_mime: String,
}

/// Dónde viven los ARCHIVOS (hoy S3 + CloudFront). El archivo nunca
/// pasa por la API: aquí solo se firman URL y se consulta el resultado.
#[async_trait]
pub trait AlmacenArchivos: Send + Sync {
    async fn url_subida(&self, clave: &ClaveObjeto, tipo_mime: &str, tamano: u64, vida_seg: u64) -> Resultado<String>;
    async fn iniciar_partes(&self, clave: &ClaveObjeto, tipo_mime: &str) -> Resultado<String>;
    async fn urls_partes(&self, clave: &ClaveObjeto, upload_id: &str, numeros: &[u32], vida_seg: u64) -> Resultado<Vec<(u32, String)>>;
    async fn completar_partes(&self, clave: &ClaveObjeto, upload_id: &str, partes: &[ParteSubida]) -> Resultado<()>;
    async fn abortar_partes(&self, clave: &ClaveObjeto, upload_id: &str) -> Resultado<()>;
    async fn info(&self, clave: &ClaveObjeto) -> Resultado<Option<InfoObjeto>>;
    async fn url_descarga(&self, clave: &ClaveObjeto, vida_seg: u64) -> Resultado<String>;
    async fn eliminar(&self, clave: &ClaveObjeto) -> Resultado<()>;
}

/// Avisos (correo, WhatsApp, cola...). Hoy hay un adaptador que solo
/// escribe en el log; mañana uno con Amazon SES sin tocar los casos de uso.
#[async_trait]
pub trait Notificador: Send + Sync {
    async fn certificado_emitido(&self, codigo: &CodigoCertificado, evaluacion: &str) -> Resultado<()>;
}
