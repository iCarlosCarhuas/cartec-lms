//! Puertos (interfaces) que la aplicación necesita del mundo exterior.

use async_trait::async_trait;

use dominio::acceso::{Autorizado, EstadoAcceso, NuevoPlan, PagoRegistrado, Periodo, PeriodoDado, Plan};
use dominio::aprendizaje::{ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::{EstructuraCurso, EvaluacionResumen, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, Rol, UsuarioId};
use dominio::identidad::{Contrasena, Credenciales, Email, NombrePersona, Registro, Sesion, TokenAcceso, TokenRestablecer, TokenSesion};
use dominio::ids::{AutorizadoId, CursoId, EvaluacionId, InscripcionId, LeccionId, MaterialId, ModuloId, PlanId, TenantId};
use dominio::institucion::{Institucion, Slug};
use dominio::materiales::{ClaveObjeto, EstadoMaterial, Material, MaterialRegistrado, NuevoMaterial, ParteSubida, UbicacionMaterial};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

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
    /// Crea la cuenta. Si Auth pide verificar el correo, manda el enlace
    /// y devuelve `Registro::VerificarCorreo` (sin sesión).
    async fn registrar(&self, credenciales: &Credenciales, nombre: &NombrePersona) -> Resultado<Registro>;
    /// Con el correo sin verificar falla con `CorreoSinVerificar` y manda
    /// un enlace nuevo.
    async fn ingresar(&self, credenciales: &Credenciales) -> Resultado<dominio::identidad::Ingreso>;
    /// Termina el ingreso con el código de la app o uno de respaldo.
    async fn segundo_paso(
        &self,
        desafio: &dominio::identidad::TokenDesafio,
        codigo: &dominio::identidad::CodigoSegundoPaso,
    ) -> Resultado<Sesion>;
    /// Empieza a activar el doble factor (pide la contraseña otra vez).
    async fn activar_doble_factor(
        &self,
        sesion: &TokenSesion,
        contrasena: &dominio::identidad::Contrasena,
    ) -> Resultado<dominio::identidad::ActivacionDobleFactor>;
    /// Lo deja activo con el primer código de la app. Puede devolver una
    /// sesión nueva (Auth cambia la sesión al activarlo).
    async fn confirmar_doble_factor(
        &self,
        sesion: &TokenSesion,
        codigo: &dominio::identidad::CodigoSegundoPaso,
    ) -> Resultado<Option<Sesion>>;
    /// El otpauth:// otra vez, para pasar el doble factor a un celular nuevo.
    async fn uri_doble_factor(&self, sesion: &TokenSesion, contrasena: &dominio::identidad::Contrasena) -> Resultado<String>;
    /// Cambia la contraseña con la actual. Si `cerrar_otras`, Auth cierra
    /// las demás sesiones y puede devolver una sesión nueva para esta.
    async fn cambiar_contrasena(
        &self,
        _sesion: &TokenSesion,
        _actual: &dominio::identidad::Contrasena,
        _nueva: &dominio::identidad::Contrasena,
        _cerrar_otras: bool,
    ) -> Resultado<Option<Sesion>> {
        Err(dominio::ErrorDominio::NoDisponible("cambiar contraseña no está disponible".into()))
    }
    /// Sesiones abiertas de la cuenta (sin tokens).
    async fn sesiones(&self, _sesion: &TokenSesion) -> Resultado<Vec<dominio::identidad::SesionAbierta>> {
        Err(dominio::ErrorDominio::NoDisponible("las sesiones no están disponibles".into()))
    }
    /// Cierra una sesión por su id (nunca la actual: para eso, salir).
    async fn cerrar_sesion(&self, _sesion: &TokenSesion, _id: &str) -> Resultado<()> {
        Err(dominio::ErrorDominio::NoDisponible("las sesiones no están disponibles".into()))
    }
    /// Cierra todas las demás sesiones.
    async fn cerrar_otras_sesiones(&self, _sesion: &TokenSesion) -> Resultado<()> {
        Err(dominio::ErrorDominio::NoDisponible("las sesiones no están disponibles".into()))
    }
    /// Reemplaza los 10 códigos de respaldo.
    async fn nuevos_codigos_respaldo(&self, sesion: &TokenSesion, contrasena: &dominio::identidad::Contrasena) -> Resultado<Vec<String>>;
    /// Manda otra vez el enlace de verificación. Responde igual exista o
    /// no la cuenta (no revelamos qué correos están registrados).
    async fn reenviar_verificacion(&self, email: &Email) -> Resultado<()>;
    /// Manda el enlace de "olvidé mi contraseña". Misma respuesta siempre.
    async fn pedir_restablecer(&self, email: &Email) -> Resultado<()>;
    /// Cambia la contraseña con el token del enlace y cierra todas las sesiones.
    async fn restablecer(&self, token: &TokenRestablecer, nueva: &Contrasena) -> Resultado<()>;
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

/// Pedidos de ejercicios alternativos (migración 20). El LMS no llama a
/// ninguna IA: los resuelve el Claude del dueño con el conector.
#[async_trait]
pub trait RepositorioPedidos: Send + Sync {
    async fn crear(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        material: Option<uuid::Uuid>,
        ejercicio: Option<uuid::Uuid>,
        p: &dominio::ejercicios::PedidoEjercicios,
    ) -> Resultado<uuid::Uuid>;
    async fn del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<serde_json::Value>;
    async fn pendientes(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<serde_json::Value>;
    /// "tomar", "terminar", "fallar" o "cancelar".
    async fn cambiar(&self, ctx: &Contexto, pedido: uuid::Uuid, accion: &str, resultado: Option<&str>) -> Resultado<()>;
    /// Guarda un ejercicio del pedido apenas sale; (pedido, número) es
    /// único, así un reintento devuelve el mismo id sin duplicar.
    async fn guardar(
        &self,
        ctx: &Contexto,
        pedido: uuid::Uuid,
        numero: u32,
        origen: Option<uuid::Uuid>,
        e: &dominio::ejercicios::NuevoEjercicio,
    ) -> Resultado<uuid::Uuid>;
}

/// Cursos: editar, estado, papelera y deshacer (migración 17).
#[async_trait]
pub trait RepositorioCursos: Send + Sync {
    async fn editar(&self, ctx: &Contexto, curso: CursoId, nuevo: &NuevoCurso) -> Resultado<()>;
    /// Solo "borrador" o "archivado"; publicar va por el catálogo.
    async fn cambiar_estado(&self, ctx: &Contexto, curso: CursoId, estado: &str) -> Resultado<()>;
    async fn eliminar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()>;
    async fn restaurar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()>;
    /// Devuelve qué se deshizo: editar, estado, eliminar o restaurar.
    async fn deshacer(&self, ctx: &Contexto, curso: CursoId) -> Resultado<String>;
    async fn papelera(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<serde_json::Value>;
    async fn eliminar_definitivo(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()>;
}

#[async_trait]
pub trait RepositorioAprendizaje: Send + Sync {
    async fn inscribir(&self, ctx: &Contexto, curso: CursoId) -> Resultado<InscripcionId>;
    async fn contenido(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<ContenidoLeccion>;
    async fn completar(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<bool>;
    async fn mis_cursos(&self, ctx: &Contexto) -> Resultado<Vec<CursoEnProgreso>>;
}

/// Acceso por correo autorizado (migración 10).
#[async_trait]
pub trait RepositorioAcceso: Send + Sync {
    /// ¿Este correo puede crear cuenta? (antes de llamar a Auth).
    async fn correo_autorizado(&self, slug: &Slug, email: &Email) -> Resultado<bool>;
    /// En cada ingreso: enlaza la cuenta con su autorización y dice si entra.
    async fn activar_acceso(&self, ctx: &Contexto, slug: &Slug, nombre: Option<&NombrePersona>) -> Resultado<EstadoAcceso>;
    // Dashboard (solo admin; lo hace cumplir la base):
    async fn autorizados(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Autorizado>>;
    async fn autorizar(
        &self,
        ctx: &Contexto,
        tenant: TenantId,
        email: &Email,
        nombre: &NombrePersona,
        periodo: &Periodo,
    ) -> Resultado<(AutorizadoId, PeriodoDado)>;
    async fn renovar(&self, ctx: &Contexto, autorizado: AutorizadoId, periodo: &Periodo) -> Resultado<PeriodoDado>;
    async fn revocar(&self, ctx: &Contexto, autorizado: AutorizadoId, motivo: Option<&str>) -> Resultado<()>;
    async fn restaurar(&self, ctx: &Contexto, autorizado: AutorizadoId) -> Resultado<()>;
    async fn editar(&self, ctx: &Contexto, autorizado: AutorizadoId, nombre: &NombrePersona, email: &Email) -> Resultado<()>;
    async fn pagos(&self, ctx: &Contexto, tenant: TenantId, autorizado: Option<AutorizadoId>) -> Resultado<Vec<PagoRegistrado>>;
    async fn perfil_alumno(&self, ctx: &Contexto, autorizado: AutorizadoId) -> Resultado<dominio::acceso::PerfilAlumno>;
    async fn planes(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Plan>>;
    async fn crear_plan(&self, ctx: &Contexto, tenant: TenantId, plan: &NuevoPlan) -> Resultado<PlanId>;
    async fn activar_plan(&self, ctx: &Contexto, plan: PlanId, activo: bool) -> Resultado<()>;
    /// true = ya tenía cuenta y el rol es inmediato; false = quedó invitado.
    async fn dar_rol_por_correo(&self, ctx: &Contexto, tenant: TenantId, email: &Email, rol: Rol) -> Resultado<bool>;
    /// Límite de intentos anti-bots: false si `clave` ya pasó de `max` en la ventana.
    async fn permitir_intento(&self, clave: &str, max: u32, segundos: u32) -> Resultado<bool>;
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
        ubicacion: UbicacionMaterial,
        nuevo: &NuevoMaterial,
    ) -> Resultado<MaterialRegistrado>;
    async fn de_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<Material>>;
    async fn uno(&self, ctx: &Contexto, id: MaterialId) -> Resultado<Material>;
    async fn marcar_subido(&self, ctx: &Contexto, id: MaterialId, tamano_real: u64, tipo_real: &str) -> Resultado<EstadoMaterial>;
    /// Mueve el archivo (curso, módulo o lección) y/o cambia su categoría.
    async fn reubicar(
        &self,
        ctx: &Contexto,
        id: MaterialId,
        ubicacion: UbicacionMaterial,
        seccion: dominio::materiales::SeccionMaterial,
    ) -> Resultado<()>;
    /// Borra la fila y devuelve la clave del objeto para borrarlo de S3.
    async fn eliminar(&self, ctx: &Contexto, id: MaterialId) -> Resultado<ClaveObjeto>;
    /// Registra que quien llama abre el material (con tope por hora) y
    /// devuelve el texto de su marca de agua (nombre, correo, fecha).
    async fn abrir(&self, ctx: &Contexto, id: MaterialId) -> Resultado<String>;
    async fn aperturas(&self, ctx: &Contexto, curso: CursoId, dias: u32) -> Resultado<Vec<dominio::materiales::AperturasAlumno>>;
    /// ¿Quien llama gestiona el curso (docente o admin)? Por defecto no.
    async fn gestiono_curso(&self, _ctx: &Contexto, _curso: CursoId) -> Resultado<bool> {
        Ok(false)
    }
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

    // --- Derivados (mosaicos de PDF y HLS). Las claves las arma el caso de
    // uso desde ids validados; por defecto "no disponible" (sin almacén). ---

    /// Lee un objeto pequeño (manifest, playlist, llave). None si no existe.
    async fn leer(&self, _clave: &str) -> Resultado<Option<Vec<u8>>> {
        Ok(None)
    }
    /// URL firmada de un objeto derivado (un mosaico).
    fn url_derivado(&self, _clave: &str, _vence_epoch: u64) -> Resultado<String> {
        Err(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))
    }
    /// Firma con comodín una carpeta: devuelve la URL base de la carpeta y
    /// el query que vale para todo lo que está dentro (trozos del HLS).
    fn firmar_carpeta(&self, _carpeta: &str, _vence_epoch: u64) -> Resultado<(String, String)> {
        Err(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))
    }
    /// Pase firmado (texto + vencimiento) para pedidos sin cabecera de
    /// sesión, como los del reproductor de video.
    fn firmar_pase(&self, _texto: &str, _vence_epoch: u64) -> Resultado<String> {
        Err(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))
    }
    /// Devuelve el texto si el pase es auténtico y no venció.
    fn leer_pase(&self, _pase: &str) -> Option<String> {
        None
    }
    async fn eliminar_carpeta(&self, _carpeta: &str) -> Resultado<()> {
        Ok(())
    }
    /// Borra un objeto derivado (no falla si no existe).
    async fn eliminar_derivado(&self, _clave: &str) -> Resultado<()> {
        Ok(())
    }
}

/// Práctica y Refuerzo. La base revisa quién gestiona el curso y quién
/// está inscrito; la lista llega como JSON listo para la pantalla (el
/// alumno nunca recibe clave, solución ni fuente).
#[async_trait]
pub trait RepositorioEjercicios: Send + Sync {
    async fn del_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<serde_json::Value>;
    async fn crear(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        e: &dominio::ejercicios::NuevoEjercicio,
        fuente: Option<&str>,
    ) -> Resultado<uuid::Uuid>;
    async fn crear_variante(
        &self,
        ctx: &Contexto,
        origen: uuid::Uuid,
        e: &dominio::ejercicios::NuevoEjercicio,
        por_ia: bool,
    ) -> Resultado<uuid::Uuid>;
    async fn publicar(&self, ctx: &Contexto, id: uuid::Uuid, publicar: bool) -> Resultado<()>;
    async fn borrar(&self, ctx: &Contexto, id: uuid::Uuid) -> Resultado<()>;
    async fn revisar(&self, ctx: &Contexto, id: uuid::Uuid, letra: char) -> Resultado<serde_json::Value>;
    async fn a_evaluacion(&self, ctx: &Contexto, id: uuid::Uuid, evaluacion: EvaluacionId) -> Resultado<uuid::Uuid>;
    /// Reserva cupo de IA antes de llamar al proveedor (falla si no hay).
    async fn reservar_ia(&self, ctx: &Contexto, origen: uuid::Uuid, cantidad: u8) -> Resultado<u32>;
}

/// Quien propone variantes (una IA). Independiente del proveedor: hoy el
/// único adaptador real es "apagado"; uno con Claude se enchufa aquí.
#[async_trait]
pub trait GeneradorEjercicios: Send + Sync {
    async fn variantes(&self, pedido: &dominio::ejercicios::PedidoVariantes) -> Resultado<Vec<dominio::ejercicios::NuevoEjercicio>>;
}

/// Sin proveedor de IA configurado (lo de fábrica: no hay costo).
pub struct GeneradorApagado;

#[async_trait]
impl GeneradorEjercicios for GeneradorApagado {
    async fn variantes(&self, _: &dominio::ejercicios::PedidoVariantes) -> Resultado<Vec<dominio::ejercicios::NuevoEjercicio>> {
        Err(ErrorDominio::Regla(ReglaIncumplida::IaNoActivada))
    }
}

/// Avisos (correo, WhatsApp, cola...). Hoy hay un adaptador que solo
/// escribe en el log; mañana uno con Amazon SES sin tocar los casos de uso.
#[async_trait]
pub trait Notificador: Send + Sync {
    async fn certificado_emitido(&self, codigo: &CodigoCertificado, evaluacion: &str) -> Resultado<()>;
}

/// Operaciones de la matrícula por grupos (migración 23). Cada una es una
/// función de la base que revisa el rol; aquí solo se elige cuál.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OpMatricula {
    Estructura,
    Modo,
    GuardarPeriodo,
    EliminarPeriodo,
    GuardarGrupo,
    EliminarGrupo,
    CursoEnGrupo,
    GuardarHorario,
    EliminarHorario,
    DocenteACargo,
    Matricular,
    Retirar,
    Trasladar,
    AsignarCurso,
    Buscar,
    MiMatricula,
    Calendario,
}

impl OpMatricula {
    pub fn funcion(self) -> &'static str {
        match self {
            Self::Estructura => "estructura_matricula",
            Self::Modo => "usar_matricula_por_grupos",
            Self::GuardarPeriodo => "guardar_periodo",
            Self::EliminarPeriodo => "eliminar_periodo",
            Self::GuardarGrupo => "guardar_grupo",
            Self::EliminarGrupo => "eliminar_grupo",
            Self::CursoEnGrupo => "curso_en_grupo",
            Self::GuardarHorario => "guardar_horario",
            Self::EliminarHorario => "eliminar_horario",
            Self::DocenteACargo => "docente_a_cargo",
            Self::Matricular => "matricular",
            Self::Retirar => "retirar_matricula",
            Self::Trasladar => "trasladar",
            Self::AsignarCurso => "asignar_curso_alumno",
            Self::Buscar => "buscar_alumnos",
            Self::MiMatricula => "mi_matricula",
            Self::Calendario => "calendario",
        }
    }
}

#[async_trait]
pub trait RepositorioMatricula: Send + Sync {
    /// Llama a la función de la base con sus argumentos (p_*). Devuelve lo
    /// que ella devuelve (JSON, un id o nada).
    async fn llamar(&self, ctx: &Contexto, op: OpMatricula, args: serde_json::Value) -> Resultado<serde_json::Value>;
}

/// Mi perfil y Ajustes (migración 25): funciones de la base que solo
/// tocan la fila de quien llama.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OpCuenta {
    MiPerfil,
    GuardarPerfil,
    GuardarFoto,
    GuardarPreferencias,
}

impl OpCuenta {
    pub fn funcion(self) -> &'static str {
        match self {
            Self::MiPerfil => "mi_perfil",
            Self::GuardarPerfil => "guardar_mi_perfil",
            Self::GuardarFoto => "guardar_mi_foto",
            Self::GuardarPreferencias => "guardar_preferencias",
        }
    }
}

#[async_trait]
pub trait RepositorioCuenta: Send + Sync {
    async fn llamar(&self, ctx: &Contexto, op: OpCuenta, args: serde_json::Value) -> Resultado<serde_json::Value>;
}
