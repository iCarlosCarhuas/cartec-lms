//! Extractor: convierte la cabecera Authorization en un `Contexto`.
//! Sin cabecera = visitante. Cabecera mal formada = 401 (no se adivina).

use axum::extract::FromRequestParts;
use axum::http::header::AUTHORIZATION;
use axum::http::request::Parts;

use aplicacion::Contexto;
use dominio::identidad::TokenAcceso;
use dominio::ErrorDominio;

use crate::error::ErrorApi;

pub struct Ctx(pub Contexto);

impl<S: Send + Sync> FromRequestParts<S> for Ctx {
    type Rejection = ErrorApi;

    async fn from_request_parts(parts: &mut Parts, _estado: &S) -> Result<Self, Self::Rejection> {
        let Some(valor) = parts.headers.get(AUTHORIZATION) else {
            return Ok(Ctx(Contexto::visitante()));
        };
        let texto = valor.to_str().map_err(|_| ErrorApi(ErrorDominio::SinSesion))?;
        let token = texto.strip_prefix("Bearer ").ok_or(ErrorApi(ErrorDominio::SinSesion))?;
        Ok(Ctx(Contexto::con_token(TokenAcceso::parse(token)?)))
    }
}
