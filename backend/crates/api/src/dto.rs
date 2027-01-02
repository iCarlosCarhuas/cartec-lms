//! Formas JSON de la API (lo que ve la app Flutter). Separadas del
//! dominio a propósito: podemos cambiar el JSON sin tocar las reglas, y
//! nunca exponemos por accidente un campo interno.

use serde::{Deserialize, Serialize};
use uuid::Uuid;

use aplicacion::EnlaceMaterial;
use aplicacion::{DetalleCurso, PanelDocente, PreguntaEntrada};
use dominio::aprendizaje::{ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::ResumenCurso;
use dominio::certificado::CertificadoVerificado;
use dominio::evaluacion::{EvaluacionParaRendir, ResultadoIntento};
use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno};
use dominio::identidad::Sesion;
use dominio::institucion::Institucion;
use dominio::materiales::{Material, PlanSubida};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};

// ------------------------------- Entradas -----------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RegistroIn {
    pub institucion: String,
    pub email: String,
    pub contrasena: String,
    pub nombre: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct IngresoIn {
    pub email: String,
    pub contrasena: String,
    /// Institución desde la que entra (slug). Sirve para unirla en su
    /// primer ingreso, después de verificar el correo.
    #[serde(default)]
    pub institucion: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ReenviarIn {
    pub email: String,
    pub contrasena: String,
    #[serde(default)]
    pub institucion: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CorreoIn {
    pub email: String,
    /// Institución (slug). Sin ella, la de por defecto de la app.
    #[serde(default)]
    pub institucion: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RestablecerIn {
    pub token: String,
    pub contrasena: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SesionIn {
    pub sesion: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SegundoPasoIn {
    pub desafio: String,
    pub codigo: String,
    #[serde(default)]
    pub institucion: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DobleFactorContrasenaIn {
    pub sesion: String,
    pub contrasena: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CambiarContrasenaIn {
    pub sesion: String,
    pub actual: String,
    pub nueva: String,
    #[serde(default)]
    pub cerrar_otras: bool,
}

#[derive(Deserialize)]
pub struct SoloSesionIn {
    pub sesion: String,
}

#[derive(Deserialize)]
pub struct CerrarSesionIn {
    pub sesion: String,
    pub id: String,
}

#[derive(Deserialize)]
pub struct MiPerfilIn {
    pub nombre: String,
    #[serde(default)]
    pub telefono: Option<String>,
}

#[derive(Deserialize)]
pub struct MiFotoIn {
    pub foto: Option<String>,
}

#[derive(Serialize)]
pub struct SesionAbiertaOut {
    pub id: String,
    pub dispositivo: String,
    pub creada: String,
    pub ultima: String,
    pub actual: bool,
}

impl From<dominio::identidad::SesionAbierta> for SesionAbiertaOut {
    fn from(s: dominio::identidad::SesionAbierta) -> Self {
        Self { id: s.id, dispositivo: s.dispositivo, creada: s.creada, ultima: s.ultima, actual: s.actual }
    }
}

#[derive(Deserialize)]
pub struct DobleFactorCodigoIn {
    pub sesion: String,
    pub codigo: String,
}

/// Se muestra una sola vez: el QR (otpauth://), la clave para escribirla a
/// mano y los códigos de respaldo.
#[derive(Serialize)]
pub struct ActivacionOut {
    pub uri: String,
    pub clave: Option<String>,
    pub codigos_respaldo: Vec<String>,
}

impl From<dominio::identidad::ActivacionDobleFactor> for ActivacionOut {
    fn from(a: dominio::identidad::ActivacionDobleFactor) -> Self {
        // La clave es el parámetro secret= del otpauth:// (para quien no
        // puede escanear el QR).
        let clave = a.uri_totp.split_once('?').and_then(|(_, q)| q.split('&').find_map(|p| p.strip_prefix("secret="))).map(str::to_owned);
        Self { uri: a.uri_totp, clave, codigos_respaldo: a.codigos_respaldo }
    }
}

/// Respuesta de /v1/auth/ingreso: la sesión, o que falta el segundo paso.
pub fn ingreso_out(i: dominio::identidad::Ingreso) -> serde_json::Value {
    match i {
        dominio::identidad::Ingreso::Listo(s) => serde_json::to_value(SesionOut::from(s)).unwrap_or_default(),
        dominio::identidad::Ingreso::SegundoPaso(d) => {
            serde_json::json!({ "segundo_paso": true, "desafio": d.revelar(), "metodos": ["app", "respaldo"] })
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PedidoEjerciciosIn {
    #[serde(default)]
    pub material_id: Option<Uuid>,
    #[serde(default)]
    pub ejercicio_id: Option<Uuid>,
    pub grado: String,
    pub cantidad: u8,
    pub pct_basico: u8,
    pub pct_intermedio: u8,
    pub pct_avanzado: u8,
    #[serde(default)]
    pub con_figuras: bool,
    #[serde(default = "fuentes_documento")]
    pub fuentes: String,
    #[serde(default)]
    pub notas: String,
}

fn fuentes_documento() -> String {
    "documento".into()
}

impl PedidoEjerciciosIn {
    pub fn dominio(&self) -> dominio::ejercicios::PedidoEjercicios {
        dominio::ejercicios::PedidoEjercicios {
            grado: self.grado.trim().to_owned(),
            cantidad: self.cantidad,
            pct_basico: self.pct_basico,
            pct_intermedio: self.pct_intermedio,
            pct_avanzado: self.pct_avanzado,
            con_figuras: self.con_figuras,
            fuentes: self.fuentes.clone(),
            notas: self.notas.trim().to_owned(),
        }
    }
}

#[derive(Deserialize)]
pub struct EjercicioDePedidoIn {
    pub numero: u32,
    #[serde(default)]
    pub origen_id: Option<Uuid>,
    #[serde(flatten)]
    pub ejercicio: EjercicioSinFuenteIn,
}

#[derive(Deserialize)]
pub struct EjercicioSinFuenteIn {
    pub enunciado: String,
    pub nivel: String,
    pub opciones: Vec<String>,
    pub clave: String,
    pub solucion: String,
}

#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
pub struct CambioPedidoIn {
    #[serde(default)]
    pub resultado: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EditarCursoIn {
    pub titulo: String,
    #[serde(default)]
    pub descripcion: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EstadoCursoIn {
    pub estado: String,
}

#[derive(Serialize)]
pub struct DeshechoOut {
    pub deshecho: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NuevoCursoIn {
    pub titulo: String,
    #[serde(default)]
    pub descripcion: String,
    pub categoria_id: Option<Uuid>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RespuestaIn {
    pub pregunta_id: Uuid,
    pub opciones: Vec<Uuid>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct IntentoIn {
    pub respuestas: Vec<RespuestaIn>,
}

#[derive(Deserialize)]
pub struct BusquedaIn {
    pub q: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TituloIn {
    pub titulo: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NuevaLeccionIn {
    pub titulo: String,
    pub tipo: String,
    pub duracion_min: Option<u16>,
    #[serde(default)]
    pub cuerpo: String,
    /// El enlace que pega el docente; se convierte en (proveedor, id).
    pub url_video: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OpcionIn {
    pub texto: String,
    #[serde(default)]
    pub correcta: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PreguntaIn {
    pub enunciado: String,
    pub puntaje: Option<f64>,
    pub opciones: Vec<OpcionIn>,
}

impl From<PreguntaIn> for PreguntaEntrada {
    fn from(p: PreguntaIn) -> Self {
        Self { enunciado: p.enunciado, puntaje: p.puntaje, opciones: p.opciones.into_iter().map(|o| (o.texto, o.correcta)).collect() }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NuevaEvaluacionIn {
    pub titulo: String,
    pub modulo_id: Option<Uuid>,
    #[serde(default = "sesenta")]
    pub nota_aprobacion: f64,
    #[serde(default = "tres")]
    pub max_intentos: u8,
    pub preguntas: Vec<PreguntaIn>,
}

fn sesenta() -> f64 {
    60.0
}
fn tres() -> u8 {
    3
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RolIn {
    pub rol: String,
}

// ------------------------------- Salidas ------------------------------

#[derive(Serialize)]
pub struct SesionOut {
    pub sesion: String,
    pub acceso: String,
    pub acceso_expira_en_seg: u32,
}

impl From<Sesion> for SesionOut {
    fn from(s: Sesion) -> Self {
        Self { sesion: s.sesion.revelar().into(), acceso: s.acceso.revelar().into(), acceso_expira_en_seg: s.acceso_expira_en_seg }
    }
}

#[derive(Serialize)]
pub struct AccesoOut {
    pub acceso: String,
    pub acceso_expira_en_seg: u32,
}

#[derive(Serialize)]
pub struct InstitucionOut {
    pub id: Uuid,
    pub slug: String,
    pub nombre: String,
    pub registro_abierto: bool,
}

impl From<&Institucion> for InstitucionOut {
    fn from(i: &Institucion) -> Self {
        Self { id: i.id.0, slug: i.slug.as_str().into(), nombre: i.nombre.clone(), registro_abierto: i.registro_abierto }
    }
}

#[derive(Serialize)]
pub struct CursoOut {
    pub id: Uuid,
    pub titulo: String,
    pub descripcion: String,
    pub categoria: Option<String>,
    pub estado: &'static str,
    /// Nombre de quien creó el curso.
    pub autor: Option<String>,
    /// Docentes a cargo (del curso o de sus grupos), sin repetir.
    pub docentes: Vec<String>,
}

impl From<&ResumenCurso> for CursoOut {
    fn from(c: &ResumenCurso) -> Self {
        Self {
            id: c.id.0,
            titulo: c.titulo.clone(),
            descripcion: c.descripcion.clone(),
            categoria: c.categoria.clone(),
            estado: c.estado.como_texto(),
            autor: c.equipo.autor.clone(),
            docentes: c.equipo.docentes.clone(),
        }
    }
}

#[derive(Serialize)]
pub struct CatalogoOut {
    pub institucion: InstitucionOut,
    pub cursos: Vec<CursoOut>,
}

#[derive(Serialize)]
pub struct LeccionOut {
    pub id: Uuid,
    pub titulo: String,
    pub tipo: &'static str,
    pub duracion_min: Option<u16>,
    pub completada: bool,
}

#[derive(Serialize)]
pub struct ModuloOut {
    pub id: Uuid,
    pub titulo: String,
    pub lecciones: Vec<LeccionOut>,
}

#[derive(Serialize)]
pub struct AvanceOut {
    pub completadas: u32,
    pub total: u32,
    pub porcentaje: f64,
}

#[derive(Serialize)]
pub struct EvaluacionResumenOut {
    pub id: Uuid,
    pub titulo: String,
    pub es_final: bool,
    pub modulo_id: Option<Uuid>,
}

#[derive(Serialize)]
pub struct DetalleOut {
    pub curso: CursoOut,
    pub modulos: Vec<ModuloOut>,
    pub total_lecciones: u32,
    pub duracion_total_min: u32,
    pub inscrito: bool,
    pub avance: Option<AvanceOut>,
    pub evaluaciones: Vec<EvaluacionResumenOut>,
}

impl From<DetalleCurso> for DetalleOut {
    fn from(d: DetalleCurso) -> Self {
        let hechas: std::collections::HashSet<_> = d.personal.lecciones_completadas.iter().copied().collect();
        Self {
            curso: (&d.estructura.curso).into(),
            total_lecciones: d.estructura.total_lecciones(),
            duracion_total_min: d.estructura.duracion_total_min(),
            modulos: d
                .estructura
                .modulos
                .iter()
                .map(|m| ModuloOut {
                    id: m.id.0,
                    titulo: m.titulo.clone(),
                    lecciones: m
                        .lecciones
                        .iter()
                        .map(|l| LeccionOut {
                            id: l.id.0,
                            titulo: l.titulo.clone(),
                            tipo: l.tipo.como_texto(),
                            duracion_min: l.duracion_min,
                            completada: hechas.contains(&l.id),
                        })
                        .collect(),
                })
                .collect(),
            inscrito: d.personal.inscrito,
            avance: d.avance.map(|a| AvanceOut { completadas: a.completadas, total: a.total, porcentaje: a.porcentaje() }),
            evaluaciones: d
                .personal
                .evaluaciones
                .into_iter()
                .map(|e| EvaluacionResumenOut { id: e.id.0, titulo: e.titulo, es_final: e.es_final, modulo_id: e.modulo_id.map(|m| m.0) })
                .collect(),
        }
    }
}

#[derive(Serialize)]
pub struct VideoOut {
    pub proveedor: &'static str,
    pub id: String,
}

#[derive(Serialize)]
pub struct ContenidoOut {
    pub cuerpo: String,
    /// Solo qué video es. La app arma el reproductor con dominios fijos.
    pub video: Option<VideoOut>,
    /// La clave del archivo NO se expone; cuando exista el adaptador de
    /// almacenamiento, aquí irá una URL firmada que caduca.
    pub tiene_archivo: bool,
}

impl From<ContenidoLeccion> for ContenidoOut {
    fn from(c: ContenidoLeccion) -> Self {
        Self {
            cuerpo: c.cuerpo,
            video: c.video.map(|v| VideoOut { proveedor: v.proveedor().como_texto(), id: v.id().to_owned() }),
            tiene_archivo: c.recurso_clave.is_some(),
        }
    }
}

#[derive(Serialize)]
pub struct SiguienteOut {
    pub id: Uuid,
    pub titulo: String,
}

#[derive(Serialize)]
pub struct MiCursoOut {
    pub inscripcion_id: Uuid,
    pub curso_id: Uuid,
    pub titulo: String,
    pub avance: AvanceOut,
    pub siguiente: Option<SiguienteOut>,
    pub ultima_actividad: Option<String>,
}

impl From<CursoEnProgreso> for MiCursoOut {
    fn from(c: CursoEnProgreso) -> Self {
        Self {
            inscripcion_id: c.inscripcion_id.0,
            curso_id: c.curso_id.0,
            titulo: c.titulo,
            avance: AvanceOut { completadas: c.avance.completadas, total: c.avance.total, porcentaje: c.avance.porcentaje() },
            siguiente: c.siguiente.map(|s| SiguienteOut { id: s.id.0, titulo: s.titulo }),
            ultima_actividad: c.ultima_actividad,
        }
    }
}

#[derive(Serialize)]
pub struct OpcionOut {
    pub id: Uuid,
    pub texto: String,
}

#[derive(Serialize)]
pub struct PreguntaOut {
    pub id: Uuid,
    pub enunciado: String,
    pub puntaje: f64,
    pub opciones: Vec<OpcionOut>,
}

#[derive(Serialize)]
pub struct EvaluacionOut {
    pub id: Uuid,
    pub titulo: String,
    pub nota_aprobacion: f64,
    pub max_intentos: u16,
    pub es_final: bool,
    pub preguntas: Vec<PreguntaOut>,
}

impl From<EvaluacionParaRendir> for EvaluacionOut {
    fn from(e: EvaluacionParaRendir) -> Self {
        Self {
            id: e.id.0,
            titulo: e.titulo,
            nota_aprobacion: e.nota_aprobacion,
            max_intentos: e.max_intentos,
            es_final: e.es_final,
            preguntas: e
                .preguntas
                .into_iter()
                .map(|p| PreguntaOut {
                    id: p.id.0,
                    enunciado: p.enunciado,
                    puntaje: p.puntaje,
                    opciones: p.opciones.into_iter().map(|o| OpcionOut { id: o.id.0, texto: o.texto }).collect(),
                })
                .collect(),
        }
    }
}

#[derive(Serialize)]
pub struct ResultadoOut {
    pub numero: u16,
    pub nota: f64,
    pub aprobado: bool,
    pub nota_aprobacion: f64,
    pub intentos_restantes: u16,
    pub certificado: Option<String>,
}

impl From<ResultadoIntento> for ResultadoOut {
    fn from(r: ResultadoIntento) -> Self {
        Self {
            numero: r.numero,
            nota: r.nota,
            aprobado: r.aprobado,
            nota_aprobacion: r.nota_aprobacion,
            intentos_restantes: r.intentos_restantes,
            certificado: r.certificado.map(|c| c.as_str().to_owned()),
        }
    }
}

#[derive(Serialize)]
pub struct CertificadoOut {
    pub codigo: String,
    pub institucion: String,
    pub curso: String,
    pub alumno: String,
    pub emitido_en: String,
}

impl From<CertificadoVerificado> for CertificadoOut {
    fn from(c: CertificadoVerificado) -> Self {
        Self { codigo: c.codigo.as_str().into(), institucion: c.institucion, curso: c.curso, alumno: c.alumno, emitido_en: c.emitido_en }
    }
}

#[derive(Serialize)]
pub struct EstadisticasOut {
    pub cursos_activos: u64,
    pub alumnos: u64,
    pub certificados: u64,
    pub tasa_aprobacion: f64,
}

impl From<EstadisticasPublicas> for EstadisticasOut {
    fn from(e: EstadisticasPublicas) -> Self {
        Self { cursos_activos: e.cursos_activos, alumnos: e.alumnos, certificados: e.certificados, tasa_aprobacion: e.tasa_aprobacion }
    }
}

#[derive(Serialize)]
pub struct FilaReporteOut {
    pub curso_id: Uuid,
    pub titulo: String,
    pub estado: String,
    pub inscritos: u64,
    pub certificados: u64,
    pub avance_promedio: f64,
    pub intentos: u64,
    pub nota_promedio: f64,
    pub tasa_aprobacion: f64,
}

impl From<FilaReporte> for FilaReporteOut {
    fn from(f: FilaReporte) -> Self {
        Self {
            curso_id: f.curso_id.0,
            titulo: f.titulo,
            estado: f.estado,
            inscritos: f.inscritos,
            certificados: f.certificados,
            avance_promedio: f.avance_promedio,
            intentos: f.intentos,
            nota_promedio: f.nota_promedio,
            tasa_aprobacion: f.tasa_aprobacion,
        }
    }
}

#[derive(Serialize)]
pub struct IdOut {
    pub id: Uuid,
}

#[derive(Serialize)]
pub struct CompletadaOut {
    pub nueva: bool,
}

// ------------------------------- Gestión ------------------------------

#[derive(Serialize)]
pub struct ContextoOut {
    pub institucion: String,
    pub nombre: Option<String>,
    pub roles: Vec<&'static str>,
    pub puede_ensenar: bool,
    pub es_admin: bool,
    /// "AAAA-MM-DD" o null. La app avisa cuando faltan 7 días o menos.
    pub acceso_vence: Option<String>,
    /// false: es admin pero falta activar el doble factor (la base no le
    /// deja administrar hasta entonces). null: no se sabe.
    pub doble_factor: Option<bool>,
}

impl From<MiContexto> for ContextoOut {
    fn from(c: MiContexto) -> Self {
        Self {
            puede_ensenar: c.puede_ensenar(),
            es_admin: c.tiene(dominio::gestion::Rol::Admin),
            acceso_vence: c.acceso_vence.as_ref().map(|f| f.as_str().to_owned()),
            doble_factor: c.doble_factor,
            roles: c.roles.iter().map(|r| r.como_texto()).collect(),
            institucion: c.institucion,
            nombre: c.nombre,
        }
    }
}

#[derive(Serialize)]
pub struct CursoGestionadoOut {
    pub id: Uuid,
    pub titulo: String,
    pub descripcion: String,
    pub estado: &'static str,
    pub categoria: Option<String>,
    pub modulos: u32,
    pub lecciones: u32,
    pub evaluaciones: u32,
    pub inscritos: u32,
    pub autor: Option<String>,
    pub docentes: Vec<String>,
}

impl From<CursoGestionado> for CursoGestionadoOut {
    fn from(c: CursoGestionado) -> Self {
        Self {
            id: c.id.0,
            titulo: c.titulo,
            descripcion: c.descripcion,
            estado: c.estado.como_texto(),
            categoria: c.categoria,
            modulos: c.modulos,
            lecciones: c.lecciones,
            evaluaciones: c.evaluaciones,
            inscritos: c.inscritos,
            autor: c.equipo.autor,
            docentes: c.equipo.docentes,
        }
    }
}

#[derive(Serialize)]
pub struct PanelDocenteOut {
    pub contexto: ContextoOut,
    pub cursos: Vec<CursoGestionadoOut>,
}

impl From<PanelDocente> for PanelDocenteOut {
    fn from(p: PanelDocente) -> Self {
        Self { contexto: p.contexto.into(), cursos: p.cursos.into_iter().map(Into::into).collect() }
    }
}

#[derive(Serialize)]
pub struct NotaOut {
    pub alumno_id: String,
    pub nombre: String,
    pub completadas: u32,
    pub total: u32,
    pub porcentaje: u8,
    pub intentos: u32,
    pub mejor_nota: Option<f64>,
    pub aprobado: bool,
    pub certificado: Option<String>,
}

impl From<NotaAlumno> for NotaOut {
    fn from(n: NotaAlumno) -> Self {
        Self {
            porcentaje: n.porcentaje_avance(),
            alumno_id: n.alumno,
            nombre: n.nombre,
            completadas: n.completadas,
            total: n.total,
            intentos: n.intentos,
            mejor_nota: n.mejor_nota,
            aprobado: n.aprobado,
            certificado: n.certificado,
        }
    }
}

#[derive(Serialize)]
pub struct MiembroOut {
    pub usuario_id: String,
    pub nombre: String,
    pub roles: Vec<&'static str>,
    pub desde: String,
    pub es_yo: bool,
}

impl From<Miembro> for MiembroOut {
    fn from(m: Miembro) -> Self {
        Self {
            usuario_id: m.usuario.as_str().to_owned(),
            nombre: m.nombre,
            roles: m.roles.iter().map(|r| r.como_texto()).collect(),
            desde: m.desde,
            es_yo: m.es_yo,
        }
    }
}

// ------------------------------ Materiales ----------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NuevoMaterialIn {
    pub titulo: String,
    pub nombre_archivo: String,
    pub tipo_mime: String,
    pub tamano_bytes: u64,
    #[serde(default)]
    pub modulo_id: Option<Uuid>,
    #[serde(default)]
    pub leccion_id: Option<Uuid>,
    /// "practica" para un documento de práctica; si falta, material.
    #[serde(default)]
    pub seccion: Option<String>,
}

// ---------------- Matrícula por grupos ----------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct UsarIn {
    pub usar: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PeriodoMatriculaIn {
    #[serde(default)]
    pub id: Option<Uuid>,
    pub nombre: String,
    pub inicio: String,
    pub fin: String,
    #[serde(default)]
    pub plan_id: Option<Uuid>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GrupoIn {
    #[serde(default)]
    pub id: Option<Uuid>,
    pub nombre: String,
    #[serde(default)]
    pub turno: Option<String>,
    #[serde(default)]
    pub cupo: Option<u32>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CursoEnGrupoIn {
    pub curso_id: Uuid,
    pub poner: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HorarioIn {
    #[serde(default)]
    pub id: Option<Uuid>,
    pub curso_id: Uuid,
    pub dia: u8,
    pub inicio: String,
    pub fin: String,
    #[serde(default)]
    pub lugar: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DocenteACargoIn {
    #[serde(default)]
    pub grupo_id: Option<Uuid>,
    pub usuario_id: String,
    pub poner: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MatricularIn {
    pub autorizado_id: Uuid,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TrasladarIn {
    pub grupo_id: Uuid,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AsignarCursoIn {
    pub curso_id: Uuid,
    pub periodo_id: Uuid,
    #[serde(default)]
    pub tipo: Option<String>,
}

#[derive(Deserialize, Default)]
pub struct BuscarAlumnosQ {
    #[serde(default)]
    pub texto: Option<String>,
    #[serde(default)]
    pub periodo: Option<Uuid>,
    #[serde(default)]
    pub grupo: Option<Uuid>,
    #[serde(default)]
    pub curso: Option<Uuid>,
    #[serde(default)]
    pub acceso: Option<String>,
    #[serde(default)]
    pub sin_grupo: Option<bool>,
}

#[derive(Deserialize)]
pub struct CalendarioQ {
    pub desde: String,
    pub hasta: String,
    #[serde(default)]
    pub grupo: Option<Uuid>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ReubicarMaterialIn {
    #[serde(default)]
    pub modulo_id: Option<Uuid>,
    #[serde(default)]
    pub leccion_id: Option<Uuid>,
    pub seccion: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PartesIn {
    pub upload_id: String,
    pub numeros: Vec<u32>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ParteIn {
    pub numero: u32,
    pub etag: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CompletarIn {
    #[serde(default)]
    pub upload_id: Option<String>,
    #[serde(default)]
    pub partes: Vec<ParteIn>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CancelarIn {
    #[serde(default)]
    pub upload_id: Option<String>,
}

#[derive(Serialize)]
pub struct UrlParteOut {
    pub numero: u32,
    pub url: String,
}

#[derive(Serialize)]
#[serde(tag = "modo", rename_all = "snake_case")]
pub enum PlanOut {
    /// Un PUT con la cabecera Content-Type igual al tipo declarado.
    Simple { material_id: Uuid, url: String },
    /// Partes de `tamano_parte` bytes; pide más URL con /partes.
    Multiparte { material_id: Uuid, upload_id: String, tamano_parte: u64, total_partes: u32, urls: Vec<UrlParteOut> },
}

impl PlanOut {
    pub fn de(id: Uuid, p: PlanSubida) -> Self {
        match p {
            PlanSubida::Simple { url } => Self::Simple { material_id: id, url },
            PlanSubida::Multiparte { upload_id, tamano_parte, total_partes, urls } => Self::Multiparte {
                material_id: id,
                upload_id,
                tamano_parte,
                total_partes,
                urls: urls.into_iter().map(|(numero, url)| UrlParteOut { numero, url }).collect(),
            },
        }
    }
}

#[derive(Serialize)]
pub struct MaterialOut {
    pub id: Uuid,
    pub modulo_id: Option<Uuid>,
    pub leccion_id: Option<Uuid>,
    pub seccion: &'static str,
    pub titulo: String,
    pub nombre_archivo: String,
    pub tipo_mime: String,
    pub categoria: &'static str,
    pub tamano_bytes: u64,
    pub estado: &'static str,
    // La clave de S3 NO sale: el cliente pide un enlace firmado.
}

impl From<Material> for MaterialOut {
    fn from(m: Material) -> Self {
        Self {
            id: m.id.0,
            modulo_id: m.modulo.map(|x| x.0),
            leccion_id: m.leccion.map(|l| l.0),
            seccion: m.seccion.como_texto(),
            titulo: m.titulo,
            nombre_archivo: m.nombre_archivo,
            tipo_mime: m.tipo_mime,
            categoria: m.categoria.como_texto(),
            tamano_bytes: m.tamano_bytes,
            estado: m.estado.como_texto(),
        }
    }
}

#[derive(Serialize)]
pub struct EnlaceOut {
    /// original | paginas | hls | preparando
    pub modo: &'static str,
    /// Solo en modo original.
    pub url: Option<String>,
    pub expira_en_seg: u64,
    pub paginas: Option<Vec<PaginaOut>>,
    /// Ruta de la API (relativa) con el pase: /v1/materiales/{id}/hls.m3u8?pase=…
    pub hls: Option<String>,
    /// Solo para quien gestiona el curso.
    pub original: Option<String>,
    pub aviso: Option<String>,
    pub material: MaterialOut,
    pub marca_agua: String,
}

#[derive(Serialize)]
pub struct PaginaOut {
    pub ancho: u32,
    pub alto: u32,
    pub mosaicos: Vec<MosaicoOut>,
}

#[derive(Serialize)]
pub struct MosaicoOut {
    pub url: String,
    pub x: u32,
    pub y: u32,
    pub ancho: u32,
    pub alto: u32,
}

impl From<EnlaceMaterial> for EnlaceOut {
    fn from(e: EnlaceMaterial) -> Self {
        use aplicacion::VistaMaterial as V;
        let id = e.material.id.0;
        let (modo, url, expira_en_seg, paginas, hls) = match e.vista {
            V::Original { url, expira_en_seg } => ("original", Some(url), expira_en_seg, None, None),
            V::Paginas(p) => (
                "paginas",
                None,
                600,
                Some(
                    p.into_iter()
                        .map(|p| PaginaOut {
                            ancho: p.ancho,
                            alto: p.alto,
                            mosaicos: p
                                .mosaicos
                                .into_iter()
                                .map(|m| MosaicoOut { url: m.url, x: m.x, y: m.y, ancho: m.ancho, alto: m.alto })
                                .collect(),
                        })
                        .collect(),
                ),
                None,
            ),
            V::Hls { pase, expira_en_seg } => {
                ("hls", None, expira_en_seg, None, Some(format!("/v1/materiales/{id}/hls.m3u8?pase={}", aplicacion::pase_en_url(&pase))))
            }
            V::Preparando => ("preparando", None, 0, None, None),
        };
        Self {
            modo,
            url,
            expira_en_seg,
            paginas,
            hls,
            original: e.original,
            aviso: e.aviso,
            material: e.material.into(),
            marca_agua: e.marca_agua,
        }
    }
}

#[derive(Serialize)]
pub struct AperturasOut {
    pub nombre: String,
    pub aperturas: u64,
    pub materiales_distintos: u64,
    pub ultima: String,
}

impl From<dominio::materiales::AperturasAlumno> for AperturasOut {
    fn from(a: dominio::materiales::AperturasAlumno) -> Self {
        Self { nombre: a.nombre, aperturas: a.aperturas, materiales_distintos: a.materiales_distintos, ultima: a.ultima }
    }
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DiasQuery {
    #[serde(default)]
    pub dias: Option<u32>,
}

#[derive(Serialize)]
pub struct EstadoOut {
    pub estado: &'static str,
}

// ------------------------------ Acceso --------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PeriodoIn {
    pub plan_id: String,
    #[serde(default)]
    pub inicio: Option<String>,
    #[serde(default)]
    pub monto_centimos: Option<i64>,
    #[serde(default)]
    pub metodo: Option<String>,
    #[serde(default)]
    pub referencia: Option<String>,
}

impl From<PeriodoIn> for aplicacion::PeriodoEntrada {
    fn from(p: PeriodoIn) -> Self {
        Self { plan_id: p.plan_id, inicio: p.inicio, monto_centimos: p.monto_centimos, metodo: p.metodo, referencia: p.referencia }
    }
}

/// Alta en el dashboard: correo + nombre + el periodo y su pago.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AutorizarIn {
    pub email: String,
    pub nombre: String,
    pub plan_id: String,
    #[serde(default)]
    pub inicio: Option<String>,
    #[serde(default)]
    pub monto_centimos: Option<i64>,
    #[serde(default)]
    pub metodo: Option<String>,
    #[serde(default)]
    pub referencia: Option<String>,
}

impl AutorizarIn {
    pub fn periodo(&self) -> aplicacion::PeriodoEntrada {
        aplicacion::PeriodoEntrada {
            plan_id: self.plan_id.clone(),
            inicio: self.inicio.clone(),
            monto_centimos: self.monto_centimos,
            metodo: self.metodo.clone(),
            referencia: self.referencia.clone(),
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EditarAutorizadoIn {
    pub email: String,
    pub nombre: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MotivoIn {
    #[serde(default)]
    pub motivo: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RolPorCorreoIn {
    pub email: String,
    pub rol: String,
}

#[derive(Deserialize)]
pub struct PagosQuery {
    pub autorizado: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NuevoPlanIn {
    pub nombre: String,
    pub duracion_dias: u32,
    pub precio_centimos: i64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ActivoIn {
    pub activo: bool,
}

#[derive(Serialize)]
pub struct AutorizadoOut {
    pub id: Uuid,
    pub codigo: String,
    pub email: String,
    pub nombre: String,
    pub cuenta_creada: bool,
    pub plan: Option<String>,
    pub inicio: Option<String>,
    pub vence: Option<String>,
    pub estado: String,
    pub dias_restantes: Option<i32>,
    pub motivo_revocacion: Option<String>,
}

impl From<dominio::acceso::Autorizado> for AutorizadoOut {
    fn from(a: dominio::acceso::Autorizado) -> Self {
        Self {
            id: a.id.0,
            codigo: a.codigo,
            email: a.email,
            nombre: a.nombre,
            cuenta_creada: a.cuenta_creada,
            plan: a.plan,
            inicio: a.inicio.map(|f| f.as_str().into()),
            vence: a.vence.map(|f| f.as_str().into()),
            estado: a.estado,
            dias_restantes: a.dias_restantes,
            motivo_revocacion: a.motivo_revocacion,
        }
    }
}

#[derive(Serialize)]
pub struct AltaOut {
    pub id: Uuid,
    pub inicio: String,
    pub vence: String,
}

#[derive(Serialize)]
pub struct PagoOut {
    pub id: Uuid,
    pub autorizado_id: Uuid,
    pub email: String,
    pub nombre: String,
    pub plan: String,
    pub monto_centimos: i64,
    pub moneda: String,
    pub metodo: String,
    pub referencia: Option<String>,
    pub pagado_en: String,
    pub inicio: String,
    pub vence: String,
    pub registrado_por: Option<String>,
}

impl From<dominio::acceso::PagoRegistrado> for PagoOut {
    fn from(p: dominio::acceso::PagoRegistrado) -> Self {
        Self {
            id: p.id,
            autorizado_id: p.autorizado.0,
            email: p.email,
            nombre: p.nombre,
            plan: p.plan,
            monto_centimos: p.monto_centimos,
            moneda: p.moneda,
            metodo: p.metodo,
            referencia: p.referencia,
            pagado_en: p.pagado_en,
            inicio: p.inicio.as_str().into(),
            vence: p.vence.as_str().into(),
            registrado_por: p.registrado_por,
        }
    }
}

#[derive(Serialize)]
pub struct PeriodoOut {
    pub inicio: String,
    pub vence: String,
}

impl From<dominio::acceso::PeriodoDado> for PeriodoOut {
    fn from(p: dominio::acceso::PeriodoDado) -> Self {
        Self { inicio: p.inicio.as_str().into(), vence: p.vence.as_str().into() }
    }
}

#[derive(Serialize)]
pub struct PlanSuscripcionOut {
    pub id: Uuid,
    pub nombre: String,
    pub duracion_dias: u32,
    pub precio_centimos: i64,
    pub moneda: String,
    pub activo: bool,
}

impl From<dominio::acceso::Plan> for PlanSuscripcionOut {
    fn from(p: dominio::acceso::Plan) -> Self {
        Self {
            id: p.id.0,
            nombre: p.nombre,
            duracion_dias: p.duracion_dias,
            precio_centimos: p.precio_centimos,
            moneda: p.moneda,
            activo: p.activo,
        }
    }
}

#[derive(Serialize)]
pub struct PeriodoPerfilOut {
    pub plan: String,
    pub inicio: String,
    pub vence: String,
    pub cancelada: bool,
}

#[derive(Serialize)]
pub struct CursoPerfilOut {
    pub curso_id: String,
    pub titulo: String,
    pub inscrito_en: String,
    pub lecciones: u64,
    pub completadas: u64,
    pub certificado: Option<String>,
}

#[derive(Serialize)]
pub struct PerfilAlumnoOut {
    pub id: Uuid,
    pub codigo: String,
    pub email: String,
    pub nombre: String,
    pub cuenta_creada: bool,
    pub alta: String,
    pub revocado_en: Option<String>,
    pub motivo_revocacion: Option<String>,
    pub periodos: Vec<PeriodoPerfilOut>,
    pub cursos: Vec<CursoPerfilOut>,
    pub aperturas_30_dias: u64,
    pub ultima_apertura: Option<String>,
}

impl From<dominio::acceso::PerfilAlumno> for PerfilAlumnoOut {
    fn from(p: dominio::acceso::PerfilAlumno) -> Self {
        Self {
            id: p.id.0,
            codigo: p.codigo,
            email: p.email,
            nombre: p.nombre,
            cuenta_creada: p.cuenta_creada,
            alta: p.alta,
            revocado_en: p.revocado_en,
            motivo_revocacion: p.motivo_revocacion,
            periodos: p
                .periodos
                .into_iter()
                .map(|x| PeriodoPerfilOut { plan: x.plan, inicio: x.inicio, vence: x.vence, cancelada: x.cancelada })
                .collect(),
            cursos: p
                .cursos
                .into_iter()
                .map(|c| CursoPerfilOut {
                    curso_id: c.curso_id,
                    titulo: c.titulo,
                    inscrito_en: c.inscrito_en,
                    lecciones: c.lecciones,
                    completadas: c.completadas,
                    certificado: c.certificado,
                })
                .collect(),
            aperturas_30_dias: p.aperturas_30_dias,
            ultima_apertura: p.ultima_apertura,
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EjercicioIn {
    pub enunciado: String,
    pub nivel: String,
    /// Cinco textos, en orden A–E.
    pub opciones: Vec<String>,
    pub clave: String,
    pub solucion: String,
    #[serde(default)]
    pub fuente: Option<String>,
}

impl EjercicioIn {
    pub fn dominio(&self) -> dominio::Resultado<dominio::ejercicios::NuevoEjercicio> {
        dominio::ejercicios::NuevoEjercicio::parse(&self.enunciado, &self.nivel, &self.opciones, &self.clave, &self.solucion)
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GenerarIn {
    pub curso: Uuid,
    pub grado: String,
    pub cantidad: u8,
    #[serde(default)]
    pub nivel: Option<String>,
    #[serde(default)]
    pub con_figura: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PublicarIn {
    pub publicar: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RevisarIn {
    pub letra: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AEvaluacionIn {
    pub evaluacion: Uuid,
}
