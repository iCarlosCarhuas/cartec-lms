//! Identidad con Amplify Auth.
//!
//! El backend hace de "BFF" (backend for frontend) del login: la app
//! Flutter (web, Android, iOS, escritorio) habla solo con este backend,
//! y este habla con Amplify Auth. Así todas las plataformas funcionan
//! igual, sin depender de cookies de terceros en el navegador.
//!
//! * La SESIÓN (7 días) es la cookie `...session_token` que devuelve
//!   Amplify Auth. Se la entregamos a la app como texto opaco.
//! * El TOKEN DE ACCESO (JWT de 15 min) se pide con la sesión en
//!   GET /auth/token y es el que va al Data API.

use async_trait::async_trait;
use reqwest::{header, Method, StatusCode};
use serde::Deserialize;
use serde_json::json;

use aplicacion::puertos::ProveedorIdentidad;
use aplicacion::Contexto;
use dominio::identidad::{Credenciales, NombrePersona, Sesion, TokenAcceso, TokenSesion};
use dominio::{ErrorDominio, Resultado};

use crate::cliente::ClienteAmplify;
use crate::errores::traducir;

/// Le decimos a la app que renueve a los 14 min (el token dura 15).
const VIDA_ACCESO_SEG: u32 = 14 * 60;

#[derive(Deserialize)]
struct RespuestaToken {
    token: String,
}

/// De los encabezados Set-Cookie, toma "nombre=valor" de la cookie de
/// sesión (en la nube se llama __Host-amplifygen3.session_token; en local,
/// amplifygen3.session_token). Ignora atributos como Path o Secure.
///
/// En la nube el backend manda ADEMÁS copias VACÍAS de la misma cookie
/// para borrar versiones viejas; hay que quedarse con la que tiene valor
/// (así lo dice la guía de Amplify para server-side). El valor viene
/// codificado (%2B...) y se devuelve tal cual en el encabezado Cookie.
pub(crate) fn extraer_sesion<'a>(set_cookies: impl Iterator<Item = &'a str>) -> Option<String> {
    set_cookies
        .filter_map(|c| c.split(';').next())
        .map(str::trim)
        .filter(|par| {
            par.split_once('=')
                .is_some_and(|(nombre, valor)| nombre.ends_with("session_token") && !valor.trim().trim_matches('"').is_empty())
        })
        .last()
        .map(str::to_owned)
}

impl ClienteAmplify {
    fn auth(&self, metodo: Method, ruta: &str) -> reqwest::RequestBuilder {
        let mut rb = self.peticion(metodo, &format!("auth/{ruta}"), &Contexto::visitante());
        if let Some(origen) = &self.cfg.origen_app {
            rb = rb.header(header::ORIGIN, origen);
        }
        rb
    }

    async fn iniciar(&self, credenciales: &Credenciales) -> Resultado<Sesion> {
        let resp = self
            .auth(Method::POST, "sign-in/email")
            .json(&json!({ "email": credenciales.email.as_str(), "password": credenciales.contrasena.revelar() }))
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        if estado == StatusCode::UNAUTHORIZED || estado == StatusCode::FORBIDDEN || estado == StatusCode::BAD_REQUEST {
            return Err(ErrorDominio::CredencialesInvalidas);
        }
        if !estado.is_success() {
            let cuerpo = resp.text().await.unwrap_or_default();
            return Err(traducir(estado.as_u16(), &cuerpo, false));
        }
        let cookies: Vec<&str> = resp.headers().get_all(header::SET_COOKIE).iter().filter_map(|v| v.to_str().ok()).collect();
        // Solo nombres y si traen valor: nunca el valor mismo.
        let resumen: Vec<String> = cookies
            .iter()
            .filter_map(|c| c.split(';').next()?.split_once('='))
            .map(|(n, v)| format!("{}{}", n.trim(), if v.is_empty() { "(vacía)" } else { "" }))
            .collect();
        tracing::info!(cookies = ?resumen, "sign-in aceptado");
        let sesion =
            extraer_sesion(cookies.into_iter()).ok_or_else(|| ErrorDominio::NoDisponible("Auth no devolvió la cookie de sesión".into()))?;
        let sesion =
            TokenSesion::parse(&sesion).map_err(|_| ErrorDominio::NoDisponible("cookie de sesión con formato inesperado".into()))?;
        let acceso = self.renovar(&sesion).await?;
        Ok(Sesion { sesion, acceso, acceso_expira_en_seg: VIDA_ACCESO_SEG })
    }
}

#[async_trait]
impl ProveedorIdentidad for ClienteAmplify {
    async fn registrar(&self, credenciales: &Credenciales, nombre: &NombrePersona) -> Resultado<Sesion> {
        let resp = self
            .auth(Method::POST, "sign-up/email")
            .json(&json!({
                "email": credenciales.email.as_str(),
                "password": credenciales.contrasena.revelar(),
                "name": nombre.as_str(),
            }))
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        if !estado.is_success() {
            let cuerpo = resp.text().await.unwrap_or_default();
            // Un 401/403 al REGISTRARSE no es culpa de la persona: es la
            // configuración (clave pública u Origin). Va al log como falla.
            if estado == StatusCode::UNAUTHORIZED || estado == StatusCode::FORBIDDEN {
                return Err(ErrorDominio::NoDisponible(format!(
                    "sign-up respondió {estado}: {}",
                    cuerpo.chars().take(300).collect::<String>()
                )));
            }
            if cuerpo.contains("USER_ALREADY_EXISTS") || cuerpo.to_lowercase().contains("already exists") {
                return Err(ErrorDominio::Conflicto("ese correo ya tiene una cuenta: ingresa con él".into()));
            }
            if cuerpo.contains("PASSWORD") {
                return Err(ErrorDominio::validacion("la contraseña no cumple los requisitos"));
            }
            return Err(traducir(estado.as_u16(), &cuerpo, false));
        }
        // Iniciamos sesión explícitamente: así no dependemos de si el
        // registro deja la sesión abierta o pide verificar el correo.
        self.iniciar(credenciales).await
    }

    async fn ingresar(&self, credenciales: &Credenciales) -> Resultado<Sesion> {
        self.iniciar(credenciales).await
    }

    async fn renovar(&self, sesion: &TokenSesion) -> Resultado<TokenAcceso> {
        let resp = self
            .auth(Method::GET, "token")
            .header(header::COOKIE, sesion.revelar())
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        if estado == StatusCode::UNAUTHORIZED || estado == StatusCode::FORBIDDEN {
            // Sin datos de la sesión en el log: solo el estado y el código.
            let cuerpo = resp.text().await.unwrap_or_default();
            tracing::warn!(estado = estado.as_u16(), respuesta = %cuerpo.chars().take(200).collect::<String>(), "auth/token rechazó la sesión");
            return Err(ErrorDominio::SinSesion);
        }
        if !estado.is_success() {
            let cuerpo = resp.text().await.unwrap_or_default();
            return Err(traducir(estado.as_u16(), &cuerpo, true));
        }
        let r: RespuestaToken = resp.json().await.map_err(|e| ErrorDominio::NoDisponible(format!("token: {e}")))?;
        TokenAcceso::parse(&r.token).map_err(|_| ErrorDominio::NoDisponible("token con formato inesperado".into()))
    }

    async fn salir(&self, sesion: &TokenSesion) -> Resultado<()> {
        let resp = self
            .auth(Method::POST, "sign-out")
            .header(header::COOKIE, sesion.revelar())
            .json(&json!({}))
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        if !resp.status().is_success() {
            tracing::warn!(estado = resp.status().as_u16(), "sign-out no confirmó el cierre");
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encuentra_la_cookie_de_sesion() {
        let cs = [
            "__Host-amplifygen3.session_data=xyz; Path=/; Secure",
            "__Host-amplifygen3.session_token=abc.def%2B; Path=/; HttpOnly; Secure; SameSite=None",
        ];
        assert_eq!(extraer_sesion(cs.into_iter()).as_deref(), Some("__Host-amplifygen3.session_token=abc.def%2B"));
        assert_eq!(extraer_sesion(["amplifygen3.session_token=1; Path=/"].into_iter()).as_deref(), Some("amplifygen3.session_token=1"));
        assert_eq!(extraer_sesion(["otra=1"].into_iter()), None);
    }

    /// Lo que pasó en preview el 1 ene: la copia vacía llegaba primero y
    /// la API pedía el token con una sesión vacía (401, "inicia sesión").
    #[test]
    fn ignora_las_copias_vacias_que_borran_cookies_viejas() {
        let cs = [
            "__Host-amplifygen3.session_token=; Max-Age=0; Path=/; Secure",
            "__Host-amplifygen3.session_token=tok.firma%3D; Max-Age=604800; Path=/; HttpOnly; Secure",
            "__Secure-amplifygen3.session_token=; Max-Age=0; Path=/; Secure",
        ];
        assert_eq!(extraer_sesion(cs.into_iter()).as_deref(), Some("__Host-amplifygen3.session_token=tok.firma%3D"));
        assert_eq!(extraer_sesion(["__Host-amplifygen3.session_token=; Max-Age=0"].into_iter()), None);
    }
}
