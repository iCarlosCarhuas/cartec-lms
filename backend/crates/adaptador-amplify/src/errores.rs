//! Traduce las respuestas de error del Data API / Auth a errores del
//! dominio. El detalle técnico se queda en el log; al usuario solo le
//! llega un error con significado (OWASP A05: no filtrar internals).

use dominio::{ErrorDominio, ReglaIncumplida};
use serde_json::Value;

/// `_con_token` queda para registrar en el futuro si el 401 vino con o sin sesión.
pub(crate) fn traducir(estado: u16, cuerpo: &str, _con_token: bool) -> ErrorDominio {
    let v: Value = serde_json::from_str(cuerpo).unwrap_or(Value::Null);
    let code = v.get("code").and_then(Value::as_str).unwrap_or("");
    let message = v.get("message").and_then(Value::as_str).unwrap_or("");
    let texto = format!("{code} {message}");

    if let Some(regla) = ReglaIncumplida::desde_codigo(&texto) {
        return ErrorDominio::Regla(regla);
    }
    if texto.contains("RESPUESTA_INVALIDA") || code == "22P02" || code == "22023" {
        return ErrorDominio::validacion("hay datos con formato inválido");
    }
    if texto.contains("NO_AUTORIZADO") {
        return ErrorDominio::NoAutorizado;
    }
    if texto.contains("SIN_SESION") || texto.contains("invalid_credential") || estado == 401 {
        return ErrorDominio::SinSesion;
    }
    if texto.contains("NO_EXISTE") || estado == 404 {
        return ErrorDominio::NoEncontrado("recurso");
    }
    if estado == 429 {
        return ErrorDominio::DemasiadosIntentos;
    }
    // 42501 = permiso denegado; WRITE_CONFLICT = una política RLS rechazó la escritura.
    if estado == 403 || code == "42501" || texto.contains("WRITE_CONFLICT") || texto.contains("row-level security") {
        return ErrorDominio::NoAutorizado;
    }
    if code == "23505" || estado == 409 {
        return ErrorDominio::Conflicto("ya existe".into());
    }
    if code == "23503" {
        return ErrorDominio::validacion("hace referencia a algo que no existe");
    }
    if code == "23514" || code == "23502" || estado == 400 || estado == 422 {
        return ErrorDominio::validacion("hay datos fuera de rango o incompletos");
    }
    ErrorDominio::NoDisponible(format!("HTTP {estado} code={code}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reglas_de_negocio() {
        let e = traducir(400, r#"{"code":"P0001","message":"NO_INSCRITO"}"#, true);
        assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::NoInscrito));
        let e = traducir(400, r#"{"code":"P0001","message":"SIN_INTENTOS"}"#, true);
        assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::SinIntentos));
    }

    #[test]
    fn permisos() {
        assert_eq!(traducir(403, r#"{"code":"42501","message":"permission denied for table cursos"}"#, true), ErrorDominio::NoAutorizado);
        assert_eq!(traducir(409, r#"{"code":"WRITE_CONFLICT"}"#, true), ErrorDominio::NoAutorizado);
        assert_eq!(traducir(401, r#"{"code":"invalid_credential"}"#, true), ErrorDominio::SinSesion);
        assert_eq!(traducir(400, r#"{"code":"42501","message":"NO_AUTORIZADO"}"#, true), ErrorDominio::NoAutorizado);
    }

    #[test]
    fn otros() {
        assert_eq!(traducir(409, r#"{"code":"23505"}"#, true), ErrorDominio::Conflicto("ya existe".into()));
        assert!(matches!(traducir(400, r#"{"code":"22P02"}"#, true), ErrorDominio::Validacion(_)));
        assert_eq!(traducir(429, "", false), ErrorDominio::DemasiadosIntentos);
        assert!(matches!(traducir(502, "<html>", false), ErrorDominio::NoDisponible(_)));
    }
}
