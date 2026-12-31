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
    FinalExiste,
    ArchivoNoPermitido,
    ArchivoDemasiadoGrande,
    CuotaExcedida,
    SubidaIncompleta,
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
            Self::FinalExiste => "FINAL_EXISTE",
            Self::ArchivoNoPermitido => "ARCHIVO_NO_PERMITIDO",
            Self::ArchivoDemasiadoGrande => "ARCHIVO_DEMASIADO_GRANDE",
            Self::CuotaExcedida => "CUOTA_EXCEDIDA",
            Self::SubidaIncompleta => "SUBIDA_INCOMPLETA",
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
            Self::FinalExiste => "Este curso ya tiene una evaluación final.",
            Self::ArchivoNoPermitido => "Ese tipo de archivo no está permitido. Usa PDF, Word, PowerPoint, Excel, imágenes o video MP4.",
            Self::ArchivoDemasiadoGrande => "El archivo pesa más de lo permitido para su tipo.",
            Self::CuotaExcedida => "La academia llegó a su límite de almacenamiento. Borra materiales viejos o pide más espacio.",
            Self::SubidaIncompleta => "El archivo no llegó completo. Vuelve a subirlo.",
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
            Self::FinalExiste,
            Self::ArchivoNoPermitido,
            Self::ArchivoDemasiadoGrande,
            Self::CuotaExcedida,
            Self::SubidaIncompleta,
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
    #[error("servicio no disponible")]
    NoDisponible(String),
}

impl ErrorDominio {
    pub fn validacion(m: impl Into<String>) -> Self {
        Self::Validacion(m.into())
    }
}
