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
//! * Verificación de correo y "olvidé mi contraseña" usan ENLACES que
//!   manda Amplify (remitente compartido, con el nombre "CARTEC Aula
//!   Virtual"). Cada enlace vuelve a una página de nuestro sitio.
//!
//! Errores: leemos el `code` de Auth y lo convertimos en un error con
//! significado para la persona. Nunca registramos contraseñas ni tokens.

use async_trait::async_trait;
use reqwest::{header, Method, StatusCode};
use serde::Deserialize;
use serde_json::json;

use aplicacion::puertos::ProveedorIdentidad;
use aplicacion::Contexto;
use dominio::identidad::{Contrasena, Credenciales, Email, NombrePersona, Registro, Sesion, TokenAcceso, TokenRestablecer, TokenSesion};
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::cliente::ClienteAmplify;
use crate::errores::traducir;

/// Le decimos a la app que renueve a los 14 min (el token dura 15).
const VIDA_ACCESO_SEG: u32 = 14 * 60;

/// Adónde vuelve cada enlace que manda Auth (rutas de la app Flutter).
const VOLVER_VERIFICADO: &str = "/ingresar?verificado=1";
const VOLVER_RESTABLECER: &str = "/restablecer";

#[derive(Deserialize)]
struct RespuestaToken {
    token: String,
}

#[derive(Deserialize, Default)]
struct UsuarioAuth {
    #[serde(default)]
    name: Option<String>,
}

#[derive(Deserialize, Default)]
struct RespuestaIngreso {
    #[serde(default)]
    user: Option<UsuarioAuth>,
}

/// El `code` que devuelve Auth en un error ({"code":"EMAIL_NOT_VERIFIED",...}).
pub(crate) fn codigo_auth(cuerpo: &str) -> String {
    serde_json::from_str::<serde_json::Value>(cuerpo)
        .ok()
        .and_then(|v| v.get("code").and_then(|c| c.as_str()).map(str::to_owned))
        .unwrap_or_default()
}

fn cookies_de(resp: &reqwest::Response) -> Vec<String> {
    resp.headers().get_all(header::SET_COOKIE).iter().filter_map(|v| v.to_str().ok()).map(str::to_owned).collect()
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
        // Idioma de los correos que manda Auth (verificación, contraseña).
        let mut rb = self.peticion(metodo, &format!("auth/{ruta}"), &Contexto::visitante()).header("X-AmplifyGen3-Locale", "es");
        if let Some(origen) = &self.cfg.origen_app {
            rb = rb.header(header::ORIGIN, origen);
        }
        rb
    }

    /// URL de nuestro sitio a la que vuelve un enlace. Sin origen
    /// configurado (desarrollo sin sitio) el enlace abre la página de Auth.
    fn volver_a(&self, ruta: &str) -> Option<String> {
        self.cfg.origen_app.as_deref().map(|o| format!("{}{ruta}", o.trim_end_matches('/')))
    }

    /// POST a Auth que solo manda un correo. Responde Ok aunque el correo
    /// no exista (así no revelamos cuentas); solo falla si Auth no está
    /// disponible o si hay que esperar (429).
    async fn pedir_correo(&self, ruta: &str, cuerpo: serde_json::Value) -> Resultado<()> {
        let resp =
            self.auth(Method::POST, ruta).json(&cuerpo).send().await.map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        if estado.is_success() {
            return Ok(());
        }
        let codigo = codigo_auth(&resp.text().await.unwrap_or_default());
        tracing::warn!(ruta, estado = estado.as_u16(), codigo = %codigo, "Auth no aceptó el pedido de correo");
        match estado {
            StatusCode::TOO_MANY_REQUESTS => Err(ErrorDominio::DemasiadosIntentos),
            // 400 = correo que Auth no acepta o ya verificado: misma respuesta.
            StatusCode::BAD_REQUEST => Ok(()),
            _ => Err(ErrorDominio::NoDisponible(format!("{ruta} respondió {estado} {codigo}"))),
        }
    }

    /// Con la cookie que devolvió Auth pide el JWT y arma la sesión.
    async fn sesion_desde(&self, cookies: &[String], nombre: Option<NombrePersona>) -> Resultado<Option<Sesion>> {
        let Some(par) = extraer_sesion(cookies.iter().map(String::as_str)) else { return Ok(None) };
        let sesion = TokenSesion::parse(&par).map_err(|_| ErrorDominio::NoDisponible("cookie de sesión con formato inesperado".into()))?;
        let acceso = self.renovar(&sesion).await?;
        Ok(Some(Sesion { sesion, acceso, acceso_expira_en_seg: VIDA_ACCESO_SEG, nombre }))
    }

    async fn iniciar(&self, credenciales: &Credenciales, reenviar_si_falta_verificar: bool) -> Resultado<Sesion> {
        let resp = self
            .auth(Method::POST, "sign-in/email")
            .json(&json!({ "email": credenciales.email.as_str(), "password": credenciales.contrasena.revelar() }))
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        let cookies = cookies_de(&resp);
        let cuerpo = resp.text().await.unwrap_or_default();
        if !estado.is_success() {
            let codigo = codigo_auth(&cuerpo);
            tracing::warn!(estado = estado.as_u16(), codigo = %codigo, "sign-in rechazado");
            return Err(match (estado, codigo.as_str()) {
                (_, "EMAIL_NOT_VERIFIED") => {
                    if reenviar_si_falta_verificar {
                        // Un enlace nuevo que vuelve a nuestra pantalla de ingreso.
                        if let Err(e) = self.reenviar_verificacion(&credenciales.email).await {
                            tracing::warn!(error = %e, "no pude reenviar la verificación");
                        }
                    }
                    ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar)
                }
                (StatusCode::TOO_MANY_REQUESTS, _) => ErrorDominio::DemasiadosIntentos,
                (StatusCode::UNAUTHORIZED | StatusCode::BAD_REQUEST, _) => ErrorDominio::CredencialesInvalidas,
                (_, c) if c.starts_with("INVALID_EMAIL") || c.starts_with("INVALID_PASSWORD") => ErrorDominio::CredencialesInvalidas,
                // Un 403 que no es de la persona (Origin, clave) es configuración.
                _ => ErrorDominio::NoDisponible(format!("sign-in respondió {estado} {codigo}")),
            });
        }
        let nombre = serde_json::from_str::<RespuestaIngreso>(&cuerpo)
            .unwrap_or_default()
            .user
            .and_then(|u| u.name)
            .and_then(|n| NombrePersona::parse(&n).ok());
        self.sesion_desde(&cookies, nombre).await?.ok_or_else(|| {
            let nombres: Vec<&str> = cookies.iter().filter_map(|c| c.split('=').next()).collect();
            ErrorDominio::NoDisponible(format!("sign-in sin cookie de sesión con valor (cookies: {nombres:?})"))
        })
    }
}

#[async_trait]
impl ProveedorIdentidad for ClienteAmplify {
    async fn registrar(&self, credenciales: &Credenciales, nombre: &NombrePersona) -> Resultado<Registro> {
        let mut cuerpo = json!({
            "email": credenciales.email.as_str(),
            "password": credenciales.contrasena.revelar(),
            "name": nombre.as_str(),
        });
        if let Some(url) = self.volver_a(VOLVER_VERIFICADO) {
            cuerpo["callbackURL"] = url.into();
        }
        let resp = self
            .auth(Method::POST, "sign-up/email")
            .json(&cuerpo)
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        let cookies = cookies_de(&resp);
        let texto = resp.text().await.unwrap_or_default();
        if !estado.is_success() {
            let codigo = codigo_auth(&texto);
            tracing::warn!(estado = estado.as_u16(), codigo = %codigo, "sign-up rechazado");
            return Err(match (estado, codigo.as_str()) {
                (_, c) if c.starts_with("USER_ALREADY_EXISTS") => ErrorDominio::Regla(ReglaIncumplida::CorreoYaRegistrado),
                (_, "PASSWORD_TOO_SHORT") => ErrorDominio::validacion("la contraseña es muy corta: usa al menos 10 caracteres"),
                (_, "PASSWORD_TOO_LONG") => ErrorDominio::validacion("la contraseña es demasiado larga"),
                (_, "INVALID_EMAIL") => ErrorDominio::validacion("ese correo no es válido"),
                (StatusCode::TOO_MANY_REQUESTS, _) => ErrorDominio::DemasiadosIntentos,
                // Un 401/403 al REGISTRARSE no es culpa de la persona: es la
                // configuración (clave pública u Origin). Va al log como falla.
                _ => ErrorDominio::NoDisponible(format!("sign-up respondió {estado} {codigo}")),
            });
        }
        // Sin verificación obligatoria Auth deja la sesión abierta.
        if let Some(sesion) = self.sesion_desde(&cookies, Some(nombre.clone())).await? {
            return Ok(Registro::ConSesion(sesion));
        }
        // Sin cookie: o pide verificar el correo (ya mandó el enlace), o no
        // abre sesión al registrarse. Probamos ingresar sin reenviar nada.
        match self.iniciar(credenciales, false).await {
            Ok(mut sesion) => {
                sesion.nombre.get_or_insert_with(|| nombre.clone());
                Ok(Registro::ConSesion(sesion))
            }
            Err(ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar)) => Ok(Registro::VerificarCorreo),
            Err(e) => Err(e),
        }
    }

    async fn ingresar(&self, credenciales: &Credenciales) -> Resultado<Sesion> {
        self.iniciar(credenciales, true).await
    }

    async fn reenviar_verificacion(&self, email: &Email) -> Resultado<()> {
        let mut cuerpo = json!({ "email": email.as_str() });
        if let Some(url) = self.volver_a(VOLVER_VERIFICADO) {
            cuerpo["callbackURL"] = url.into();
        }
        self.pedir_correo("send-verification-email", cuerpo).await
    }

    async fn pedir_restablecer(&self, email: &Email) -> Resultado<()> {
        let mut cuerpo = json!({ "email": email.as_str() });
        if let Some(url) = self.volver_a(VOLVER_RESTABLECER) {
            cuerpo["redirectTo"] = url.into();
        }
        self.pedir_correo("request-password-reset", cuerpo).await
    }

    async fn restablecer(&self, token: &TokenRestablecer, nueva: &Contrasena) -> Resultado<()> {
        let resp = self
            .auth(Method::POST, "reset-password")
            .json(&json!({ "token": token.revelar(), "newPassword": nueva.revelar() }))
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        if estado.is_success() {
            tracing::info!("contraseña restablecida");
            return Ok(());
        }
        let codigo = codigo_auth(&resp.text().await.unwrap_or_default());
        tracing::warn!(estado = estado.as_u16(), codigo = %codigo, "reset-password rechazado");
        Err(match (estado, codigo.as_str()) {
            (_, "PASSWORD_TOO_SHORT") => ErrorDominio::validacion("la contraseña es muy corta: usa al menos 10 caracteres"),
            (_, "PASSWORD_TOO_LONG") => ErrorDominio::validacion("la contraseña es demasiado larga"),
            (StatusCode::TOO_MANY_REQUESTS, _) => ErrorDominio::DemasiadosIntentos,
            (StatusCode::BAD_REQUEST | StatusCode::UNAUTHORIZED | StatusCode::NOT_FOUND, _) => {
                ErrorDominio::Regla(ReglaIncumplida::EnlaceVencido)
            }
            (_, c) if c.contains("TOKEN") => ErrorDominio::Regla(ReglaIncumplida::EnlaceVencido),
            _ => ErrorDominio::NoDisponible(format!("reset-password respondió {estado} {codigo}")),
        })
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
