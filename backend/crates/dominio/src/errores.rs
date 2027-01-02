//! Errores del dominio. Son pocos y con significado: el adaptador HTTP
//! los traduce a códigos de estado sin filtrar detalles internos.

use thiserror::Error;

pub type Resultado<T> = Result<T, ErrorDominio>;

/// Reglas de negocio que la base de datos o el dominio pueden rechazar.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReglaIncumplida {
    NoInscrito,
    SinIntentos,
    YaAprobada,
    RegistroCerrado,
    EvaluacionVacia,
    CursoSinLecciones,
    UltimoAdmin,
    AdminPropio,
    IaNoActivada,
    CupoIa,
    CodigoIncorrecto,
    SegundoPasoVencido,
    FinalExiste,
    ArchivoNoPermitido,
    ArchivoDemasiadoGrande,
    CuotaExcedida,
    SubidaIncompleta,
    CorreoSinVerificar,
    CorreoYaVerificado,
    CorreoYaRegistrado,
    EnlaceVencido,
    PlanInvalido,
    CorreoEnlazado,
    SinCuenta,
    AlmacenNoActivado,
    DemasiadasAperturas,
    CursoEnPapelera,
    CursoConAlumnos,
    CursoFueraDePapelera,
    SinCambios,
    PedidoAbierto,
    PedidoCerrado,
    NombreRepetido,
    TieneAlumnosActivos,
    CupoMenorQueAlumnos,
    CursoFueraDelGrupo,
    ChoqueDeHorario,
    NoEsDocente,
    YaMatriculado,
    GrupoLleno,
    MatriculaCerrada,
    TrasladoOtroPeriodo,
    MismoGrupo,
    CursoNoAsignado,
    NombreInvalido,
    TelefonoInvalido,
    FotoInvalida,
    PreferenciaInvalida,
}

impl ReglaIncumplida {
    pub fn codigo(self) -> &'static str {
        match self {
            Self::NoInscrito => "NO_INSCRITO",
            Self::SinIntentos => "SIN_INTENTOS",
            Self::YaAprobada => "YA_APROBADA",
            Self::RegistroCerrado => "REGISTRO_CERRADO",
            Self::EvaluacionVacia => "EVALUACION_VACIA",
            Self::CursoSinLecciones => "CURSO_SIN_LECCIONES",
            Self::UltimoAdmin => "ULTIMO_ADMIN",
            Self::AdminPropio => "ADMIN_PROPIO",
            Self::IaNoActivada => "IA_NO_ACTIVADA",
            Self::CupoIa => "CUPO_IA",
            Self::CodigoIncorrecto => "CODIGO_INCORRECTO",
            Self::SegundoPasoVencido => "SEGUNDO_PASO_VENCIDO",
            Self::FinalExiste => "FINAL_EXISTE",
            Self::ArchivoNoPermitido => "ARCHIVO_NO_PERMITIDO",
            Self::ArchivoDemasiadoGrande => "ARCHIVO_DEMASIADO_GRANDE",
            Self::CuotaExcedida => "CUOTA_EXCEDIDA",
            Self::SubidaIncompleta => "SUBIDA_INCOMPLETA",
            Self::CorreoSinVerificar => "CORREO_SIN_VERIFICAR",
            Self::CorreoYaVerificado => "CORREO_YA_VERIFICADO",
            Self::CorreoYaRegistrado => "CORREO_REGISTRADO",
            Self::EnlaceVencido => "ENLACE_VENCIDO",
            Self::PlanInvalido => "PLAN_INVALIDO",
            Self::CorreoEnlazado => "CORREO_ENLAZADO",
            Self::SinCuenta => "SIN_CUENTA",
            Self::AlmacenNoActivado => "ALMACEN_NO_ACTIVADO",
            Self::DemasiadasAperturas => "DEMASIADAS_APERTURAS",
            Self::CursoEnPapelera => "CURSO_EN_PAPELERA",
            Self::CursoConAlumnos => "CURSO_CON_ALUMNOS",
            Self::CursoFueraDePapelera => "CURSO_FUERA_DE_PAPELERA",
            Self::SinCambios => "SIN_CAMBIOS",
            Self::PedidoAbierto => "PEDIDO_ABIERTO",
            Self::PedidoCerrado => "PEDIDO_CERRADO",
            Self::NombreRepetido => "NOMBRE_REPETIDO",
            Self::TieneAlumnosActivos => "TIENE_ALUMNOS_ACTIVOS",
            Self::CupoMenorQueAlumnos => "CUPO_MENOR_QUE_ALUMNOS",
            Self::CursoFueraDelGrupo => "CURSO_FUERA_DEL_GRUPO",
            Self::ChoqueDeHorario => "CHOQUE_DE_HORARIO",
            Self::NoEsDocente => "NO_ES_DOCENTE",
            Self::YaMatriculado => "YA_MATRICULADO",
            Self::GrupoLleno => "GRUPO_LLENO",
            Self::MatriculaCerrada => "MATRICULA_CERRADA",
            Self::TrasladoOtroPeriodo => "TRASLADO_OTRO_PERIODO",
            Self::MismoGrupo => "MISMO_GRUPO",
            Self::CursoNoAsignado => "CURSO_NO_ASIGNADO",
            Self::NombreInvalido => "NOMBRE_INVALIDO",
            Self::TelefonoInvalido => "TELEFONO_INVALIDO",
            Self::FotoInvalida => "FOTO_INVALIDA",
            Self::PreferenciaInvalida => "PREFERENCIA_INVALIDA",
        }
    }

    pub fn mensaje(self) -> &'static str {
        match self {
            Self::NoInscrito => "Primero inscríbete en el curso.",
            Self::SinIntentos => "Ya usaste todos los intentos de esta evaluación.",
            Self::YaAprobada => "Ya aprobaste esta evaluación.",
            Self::RegistroCerrado => "Esta institución no acepta inscripciones abiertas.",
            Self::EvaluacionVacia => "La evaluación todavía no tiene preguntas.",
            Self::CursoSinLecciones => "Un curso necesita al menos una lección para publicarse.",
            Self::UltimoAdmin => "La institución no puede quedarse sin administrador.",
            Self::CodigoIncorrecto => "Ese código no es correcto. Revisa la hora de tu celular y escribe el código que ves ahora.",
            Self::SegundoPasoVencido => "Pasó mucho tiempo o hubo muchos intentos. Vuelve a ingresar con tu contraseña.",
            Self::IaNoActivada => "La generación con IA no está activada en esta academia. Puedes agregar variantes a mano.",
            Self::CupoIa => "La academia usó todas las variantes con IA de este mes. Puedes agregar variantes a mano.",
            Self::AdminPropio => "No puedes quitarte tu propio rol de admin. Si hace falta, otro admin de la academia te lo quita.",
            Self::FinalExiste => "Este curso ya tiene una evaluación final.",
            Self::ArchivoNoPermitido => "Ese tipo de archivo no está permitido. Usa PDF, Word, PowerPoint, Excel, imágenes o video MP4.",
            Self::ArchivoDemasiadoGrande => "El archivo pesa más de lo permitido para su tipo.",
            Self::CuotaExcedida => "La academia llegó a su límite de almacenamiento. Borra materiales viejos o pide más espacio.",
            Self::SubidaIncompleta => "El archivo no llegó completo. Vuelve a subirlo.",
            Self::CorreoSinVerificar => {
                "Tu correo todavía no está verificado. Abre el enlace que te enviamos al crear tu cuenta, o pide uno nuevo."
            }
            Self::CorreoYaVerificado => "Tu correo ya está verificado. Ingresa con tu contraseña.",
            Self::CorreoYaRegistrado => "Ese correo ya tiene una cuenta. Ingresa con él o recupera tu contraseña.",
            Self::EnlaceVencido => "El enlace venció o ya se usó. Pide uno nuevo.",
            Self::PlanInvalido => "Ese plan no existe o está desactivado. Elige otro.",
            Self::CorreoEnlazado => "Esa persona ya creó su cuenta con este correo: no se puede cambiar.",
            Self::SinCuenta => "Ese correo todavía no tiene cuenta. Pide a la persona que la cree y vuelve a intentarlo.",
            Self::CursoEnPapelera => "Este curso está en la papelera. Restáuralo para cambiarlo.",
            Self::CursoConAlumnos => {
                "Este curso tuvo alumnos inscritos: no se borra para siempre, para no perder sus notas ni certificados. Puede quedarse en la papelera."
            }
            Self::CursoFueraDePapelera => "Primero manda el curso a la papelera.",
            Self::SinCambios => "No hay nada que deshacer en este curso.",
            Self::PedidoAbierto => "Ya hay un pedido abierto para esto. Espera a que esté listo o cancélalo.",
            Self::PedidoCerrado => "Este pedido ya se cerró.",
            Self::NombreRepetido => "Ya existe uno con ese nombre.",
            Self::TieneAlumnosActivos => "Tiene alumnos matriculados. Retíralos o trasládalos primero.",
            Self::CupoMenorQueAlumnos => "El cupo no puede ser menor que los alumnos que ya tiene el grupo.",
            Self::CursoFueraDelGrupo => "Ese curso no está en el grupo. Agrégalo al grupo primero.",
            Self::ChoqueDeHorario => "El grupo ya tiene una clase a esa hora ese día.",
            Self::NoEsDocente => "Esa persona no es docente de la academia.",
            Self::YaMatriculado => "Ya está matriculado en otro grupo de este periodo. Usa Trasladar para cambiarlo.",
            Self::GrupoLleno => "El grupo ya llegó a su cupo.",
            Self::MatriculaCerrada => "Esa matrícula ya se cerró.",
            Self::TrasladoOtroPeriodo => "Solo se puede trasladar a un grupo del mismo periodo.",
            Self::MismoGrupo => "Ya está en ese grupo.",
            Self::CursoNoAsignado => "Este curso no es de tu grupo en este periodo. Consulta con tu academia.",
            Self::NombreInvalido => "Escribe tu nombre (de 2 a 120 letras).",
            Self::TelefonoInvalido => "Escribe el teléfono solo con números (puede empezar con +), de 6 a 20 cifras.",
            Self::FotoInvalida => "La foto debe ser JPG, PNG o WebP de hasta 90 KB.",
            Self::PreferenciaInvalida => "Ese ajuste no existe.",
            Self::DemasiadasAperturas => "Abriste muchos materiales en poco tiempo. Espera un rato y vuelve a intentarlo.",
            Self::AlmacenNoActivado => "La subida de archivos todavía no está activada en esta academia. Mientras tanto, puedes poner videos de YouTube o Vimeo en las lecciones.",
        }
    }

    /// Reconoce el código que devuelve la base (RAISE EXCEPTION 'NO_INSCRITO').
    pub fn desde_codigo(texto: &str) -> Option<Self> {
        [
            Self::NoInscrito,
            Self::SinIntentos,
            Self::YaAprobada,
            Self::RegistroCerrado,
            Self::EvaluacionVacia,
            Self::CursoSinLecciones,
            Self::UltimoAdmin,
            Self::AdminPropio,
            Self::IaNoActivada,
            Self::CupoIa,
            Self::CodigoIncorrecto,
            Self::SegundoPasoVencido,
            Self::FinalExiste,
            Self::ArchivoNoPermitido,
            Self::ArchivoDemasiadoGrande,
            Self::CuotaExcedida,
            Self::SubidaIncompleta,
            Self::CorreoSinVerificar,
            Self::CorreoYaVerificado,
            Self::CorreoYaRegistrado,
            Self::EnlaceVencido,
            Self::PlanInvalido,
            Self::CorreoEnlazado,
            Self::SinCuenta,
            Self::AlmacenNoActivado,
            Self::DemasiadasAperturas,
            Self::CursoEnPapelera,
            Self::CursoConAlumnos,
            Self::CursoFueraDePapelera,
            Self::SinCambios,
            Self::PedidoAbierto,
            Self::PedidoCerrado,
            Self::NombreRepetido,
            Self::TieneAlumnosActivos,
            Self::CupoMenorQueAlumnos,
            Self::CursoFueraDelGrupo,
            Self::ChoqueDeHorario,
            Self::NoEsDocente,
            Self::YaMatriculado,
            Self::GrupoLleno,
            Self::MatriculaCerrada,
            Self::TrasladoOtroPeriodo,
            Self::MismoGrupo,
            Self::CursoNoAsignado,
            Self::NombreInvalido,
            Self::TelefonoInvalido,
            Self::FotoInvalida,
            Self::PreferenciaInvalida,
        ]
        .into_iter()
        .find(|r| texto.contains(r.codigo()))
    }
}

#[derive(Debug, Error, PartialEq)]
pub enum ErrorDominio {
    /// Datos de entrada mal formados (el mensaje es seguro para el usuario).
    #[error("datos inválidos: {0}")]
    Validacion(String),
    #[error("no encontrado: {0}")]
    NoEncontrado(&'static str),
    #[error("se necesita iniciar sesión")]
    SinSesion,
    #[error("correo o contraseña incorrectos")]
    CredencialesInvalidas,
    #[error("no tienes permiso para esta acción")]
    NoAutorizado,
    #[error("conflicto: {0}")]
    Conflicto(String),
    #[error("regla de negocio: {}", .0.codigo())]
    Regla(ReglaIncumplida),
    /// Falla de infraestructura. El detalle va al log, nunca al usuario.
    #[error("demasiados intentos, espera un momento")]
    DemasiadosIntentos,
    /// Tiene cuenta pero no acceso (pendiente, rechazada, vencida).
    /// El mensaje es para la persona y puede traer una fecha o un motivo.
    #[error("acceso restringido: {codigo}")]
    AccesoRestringido { codigo: &'static str, mensaje: String },
    #[error("servicio no disponible")]
    NoDisponible(String),
}

impl ErrorDominio {
    pub fn validacion(m: impl Into<String>) -> Self {
        Self::Validacion(m.into())
    }
}
