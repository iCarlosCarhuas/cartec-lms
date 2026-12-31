//! Traducción de errores del dominio a respuestas HTTP.
//! Formato único: {"error": "CODIGO", "mensaje": "texto para la persona"}.

use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde_json::json;

use dominio::ErrorDominio;

pub struct ErrorApi(pub ErrorDominio);

impl From<ErrorDominio> for ErrorApi {
    fn from(e: ErrorDominio) -> Self {
        ErrorApi(e)
    }
}

impl IntoResponse for ErrorApi {
    fn into_response(self) -> Response {
        let (estado, codigo, mensaje) = match &self.0 {
            ErrorDominio::Validacion(m) => (StatusCode::BAD_REQUEST, "VALIDACION", m.clone()),
            ErrorDominio::NoEncontrado(que) => (StatusCode::NOT_FOUND, "NO_ENCONTRADO", format!("No encontramos el {que}.")),
            ErrorDominio::SinSesion => (StatusCode::UNAUTHORIZED, "SIN_SESION", "Inicia sesión para continuar.".into()),
            ErrorDominio::CredencialesInvalidas => {
                (StatusCode::UNAUTHORIZED, "CREDENCIALES_INVALIDAS", "Correo o contraseña incorrectos.".into())
            }
            ErrorDominio::NoAutorizado => (StatusCode::FORBIDDEN, "NO_AUTORIZADO", "No tienes permiso para esta acción.".into()),
            ErrorDominio::Conflicto(m) => (StatusCode::CONFLICT, "CONFLICTO", m.clone()),
            ErrorDominio::Regla(r) => (StatusCode::UNPROCESSABLE_ENTITY, r.codigo(), r.mensaje().into()),
            ErrorDominio::DemasiadosIntentos => {
                (StatusCode::TOO_MANY_REQUESTS, "DEMASIADOS_INTENTOS", "Demasiados intentos. Espera un momento.".into())
            }
            ErrorDominio::NoDisponible(detalle) => {
                // El detalle técnico va al log (CloudWatch), nunca al cliente.
                tracing::error!(detalle = %detalle, "falla de infraestructura");
                (StatusCode::SERVICE_UNAVAILABLE, "NO_DISPONIBLE", "El servicio no responde. Intenta de nuevo en unos segundos.".into())
            }
        };
        (estado, Json(json!({ "error": codigo, "mensaje": mensaje }))).into_response()
    }
}

pub type RespuestaApi<T> = Result<T, ErrorApi>;
