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
use dominio::identidad::{
    dispositivo_de, ActivacionDobleFactor, CodigoSegundoPaso, Contrasena, Credenciales, Email, Ingreso, NombrePersona, Registro, Sesion,
    SesionAbierta, TokenAcceso, TokenDesafio, TokenRestablecer, TokenSesion,
};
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
    /// Cuenta con doble factor: falta el código (Auth no abre sesión).
    #[serde(default, rename = "twoFactorRedirect")]
    segundo_paso: bool,
}

#[derive(Deserialize)]
struct RespuestaActivar {
    #[serde(rename = "totpURI")]
    uri: String,
    #[serde(rename = "backupCodes")]
    respaldo: Vec<String>,
}

#[derive(Deserialize)]
struct RespuestaRespaldo {
    #[serde(rename = "backupCodes")]
    respaldo: Vec<String>,
}

/// La cookie del paso intermedio del doble factor ("...two_factor").
pub(crate) fn extraer_desafio<'a>(set_cookies: impl Iterator<Item = &'a str>) -> Option<String> {
    set_cookies
        .filter_map(|c| c.split(';').next())
        .map(str::trim)
        .find(|par| {
            par.split_once('=').is_some_and(|(nombre, valor)| nombre.ends_with("two_factor") && !valor.trim().trim_matches('"').is_empty())
        })
        .map(str::to_owned)
}

/// Errores de Auth en el segundo paso, con sentido para la persona.
fn error_segundo_paso(estado: StatusCode, codigo: &str, donde: &str) -> ErrorDominio {
    match (estado, codigo) {
        (_, "INVALID_CODE" | "INVALID_BACKUP_CODE" | "INVALID_TWO_FACTOR_AUTHENTICATION") => {
            ErrorDominio::Regla(ReglaIncumplida::CodigoIncorrecto)
        }
        (_, "INVALID_TWO_FACTOR_COOKIE" | "TOO_MANY_ATTEMPTS_REQUEST_NEW_CODE" | "OTP_HAS_EXPIRED") => {
            ErrorDominio::Regla(ReglaIncumplida::SegundoPasoVencido)
        }
        (_, "INVALID_PASSWORD") => ErrorDominio::CredencialesInvalidas,
        (StatusCode::TOO_MANY_REQUESTS, _) | (_, "ACCOUNT_TEMPORARILY_LOCKED") => ErrorDominio::DemasiadosIntentos,
        (StatusCode::UNAUTHORIZED, _) => ErrorDominio::SinSesion,
        _ => ErrorDominio::NoDisponible(format!("{donde} respondió {estado} {codigo}")),
    }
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

/// El token de la sesión dentro de la cookie "nombre=token.firma"
/// (el valor puede venir con %2E y similares).
pub(crate) fn token_de_cookie(cookie: &str) -> Option<String> {
    let valor = cookie.split_once('=').map(|(_, v)| v).unwrap_or(cookie);
    let valor = valor.replace("%2E", ".").replace("%2e", ".");
    let token = valor.split('.').next()?.trim();
    (!token.is_empty()).then(|| token.to_owned())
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

    /// Nunca manda correos: si falta verificar, solo lo dice. El reenvío
    /// lo decide el caso de uso (y solo para correos de la academia).
    async fn iniciar(&self, credenciales: &Credenciales) -> Resultado<Ingreso> {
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
                (_, "EMAIL_NOT_VERIFIED") => ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar),
                (StatusCode::TOO_MANY_REQUESTS, _) => ErrorDominio::DemasiadosIntentos,
                (StatusCode::UNAUTHORIZED | StatusCode::BAD_REQUEST, _) => ErrorDominio::CredencialesInvalidas,
                (_, c) if c.starts_with("INVALID_EMAIL") || c.starts_with("INVALID_PASSWORD") => ErrorDominio::CredencialesInvalidas,
                // Un 403 que no es de la persona (Origin, clave) es configuración.
                _ => ErrorDominio::NoDisponible(format!("sign-in respondió {estado} {codigo}")),
            });
        }
        let respuesta = serde_json::from_str::<RespuestaIngreso>(&cuerpo).unwrap_or_default();
        if respuesta.segundo_paso {
            let par = extraer_desafio(cookies.iter().map(String::as_str))
                .ok_or_else(|| ErrorDominio::NoDisponible("sign-in pidió doble factor sin cookie del paso".into()))?;
            let desafio = TokenDesafio::parse(&par)
                .map_err(|_| ErrorDominio::NoDisponible("cookie del doble factor con formato inesperado".into()))?;
            return Ok(Ingreso::SegundoPaso(desafio));
        }
        let nombre = respuesta.user.and_then(|u| u.name).and_then(|n| NombrePersona::parse(&n).ok());
        self.sesion_desde(&cookies, nombre).await?.map(Ingreso::Listo).ok_or_else(|| {
            let nombres: Vec<&str> = cookies.iter().filter_map(|c| c.split('=').next()).collect();
            ErrorDominio::NoDisponible(format!("sign-in sin cookie de sesión con valor (cookies: {nombres:?})"))
        })
    }

    /// Pedido a Auth con la cookie de la sesión; devuelve estado, cookies y
    /// cuerpo sin interpretar (cada caso traduce sus errores).
    async fn con_sesion(
        &self,
        metodo: Method,
        ruta: &str,
        sesion: &TokenSesion,
        cuerpo: Option<serde_json::Value>,
    ) -> Resultado<(StatusCode, Vec<String>, String)> {
        let mut rb = self.auth(metodo, ruta).header(header::COOKIE, sesion.revelar());
        if let Some(c) = cuerpo {
            rb = rb.json(&c);
        }
        let resp = rb.send().await.map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        let cookies = cookies_de(&resp);
        Ok((estado, cookies, resp.text().await.unwrap_or_default()))
    }

    /// POST a Auth con una cookie (sesión o paso del doble factor).
    async fn con_cookie(&self, ruta: &str, cookie: &str, cuerpo: serde_json::Value) -> Resultado<(Vec<String>, String)> {
        let resp = self
            .auth(Method::POST, ruta)
            .header(header::COOKIE, cookie)
            .json(&cuerpo)
            .send()
            .await
            .map_err(|e| ErrorDominio::NoDisponible(format!("auth: {e}")))?;
        let estado = resp.status();
        let cookies = cookies_de(&resp);
        let texto = resp.text().await.unwrap_or_default();
        if !estado.is_success() {
            let codigo = codigo_auth(&texto);
            tracing::warn!(ruta, estado = estado.as_u16(), codigo = %codigo, "Auth rechazó el doble factor");
            return Err(error_segundo_paso(estado, &codigo, ruta));
        }
        Ok((cookies, texto))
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
        // abre sesión al registrarse. Probamos ingresar (no manda correos).
        match self.iniciar(credenciales).await {
            Ok(Ingreso::Listo(mut sesion)) => {
                sesion.nombre.get_or_insert_with(|| nombre.clone());
                Ok(Registro::ConSesion(sesion))
            }
            // Una cuenta nueva no tiene doble factor: si lo pide, ya existía.
            Ok(Ingreso::SegundoPaso(_)) => Err(ErrorDominio::Regla(ReglaIncumplida::CorreoYaRegistrado)),
            Err(ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar)) => Ok(Registro::VerificarCorreo),
            Err(e) => Err(e),
        }
    }

    async fn ingresar(&self, credenciales: &Credenciales) -> Resultado<Ingreso> {
        self.iniciar(credenciales).await
    }

    async fn segundo_paso(&self, desafio: &TokenDesafio, codigo: &CodigoSegundoPaso) -> Resultado<Sesion> {
        // trustDevice no: cada ingreso pide el código (la app no guarda
        // la cookie de "dispositivo de confianza").
        let ruta = if codigo.es_de_app() { "two-factor/verify-totp" } else { "two-factor/verify-backup-code" };
        let (cookies, texto) = self.con_cookie(ruta, desafio.revelar(), json!({ "code": codigo.revelar() })).await?;
        let nombre = serde_json::from_str::<RespuestaIngreso>(&texto)
            .unwrap_or_default()
            .user
            .and_then(|u| u.name)
            .and_then(|n| NombrePersona::parse(&n).ok());
        self.sesion_desde(&cookies, nombre)
            .await?
            .ok_or_else(|| ErrorDominio::NoDisponible("el segundo paso no devolvió cookie de sesión".into()))
    }

    async fn activar_doble_factor(&self, sesion: &TokenSesion, contrasena: &Contrasena) -> Resultado<ActivacionDobleFactor> {
        let (_, texto) = self.con_cookie("two-factor/enable", sesion.revelar(), json!({ "password": contrasena.revelar() })).await?;
        let r: RespuestaActivar =
            serde_json::from_str(&texto).map_err(|e| ErrorDominio::NoDisponible(format!("two-factor/enable: {e}")))?;
        Ok(ActivacionDobleFactor { uri_totp: r.uri, codigos_respaldo: r.respaldo })
    }

    async fn confirmar_doble_factor(&self, sesion: &TokenSesion, codigo: &CodigoSegundoPaso) -> Resultado<Option<Sesion>> {
        if !codigo.es_de_app() {
            return Err(ErrorDominio::validacion("escribe el código de 6 dígitos que muestra tu app"));
        }
        let (cookies, _) = self.con_cookie("two-factor/verify-totp", sesion.revelar(), json!({ "code": codigo.revelar() })).await?;
        // Al activarlo, Auth cambia la sesión por una nueva: la devolvemos.
        self.sesion_desde(&cookies, None).await
    }

    async fn uri_doble_factor(&self, sesion: &TokenSesion, contrasena: &Contrasena) -> Resultado<String> {
        #[derive(Deserialize)]
        struct R {
            #[serde(rename = "totpURI")]
            uri: String,
        }
        let (_, texto) = self.con_cookie("two-factor/get-totp-uri", sesion.revelar(), json!({ "password": contrasena.revelar() })).await?;
        let r: R = serde_json::from_str(&texto).map_err(|e| ErrorDominio::NoDisponible(format!("get-totp-uri: {e}")))?;
        Ok(r.uri)
    }

    async fn nuevos_codigos_respaldo(&self, sesion: &TokenSesion, contrasena: &Contrasena) -> Resultado<Vec<String>> {
        let (_, texto) =
            self.con_cookie("two-factor/generate-backup-codes", sesion.revelar(), json!({ "password": contrasena.revelar() })).await?;
        let r: RespuestaRespaldo =
            serde_json::from_str(&texto).map_err(|e| ErrorDominio::NoDisponible(format!("generate-backup-codes: {e}")))?;
        Ok(r.respaldo)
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

    async fn cambiar_contrasena(
        &self,
        sesion: &TokenSesion,
        actual: &Contrasena,
        nueva: &Contrasena,
        cerrar_otras: bool,
    ) -> Resultado<Option<Sesion>> {
        let cuerpo = json!({
            "currentPassword": actual.revelar(),
            "newPassword": nueva.revelar(),
            "revokeOtherSessions": cerrar_otras,
        });
        let (estado, cookies, texto) = self.con_sesion(Method::POST, "change-password", sesion, Some(cuerpo)).await?;
        if !estado.is_success() {
            let codigo = codigo_auth(&texto);
            tracing::warn!(estado = estado.as_u16(), codigo = %codigo, "Auth no cambió la contraseña");
            return Err(match (estado, codigo.as_str()) {
                (StatusCode::UNAUTHORIZED, _) if codigo.is_empty() => ErrorDominio::SinSesion,
                (_, "INVALID_PASSWORD") | (StatusCode::BAD_REQUEST, "") => ErrorDominio::CredencialesInvalidas,
                (_, "PASSWORD_TOO_SHORT") | (_, "PASSWORD_TOO_LONG") => {
                    ErrorDominio::validacion(format!("la contraseña debe tener al menos {} caracteres", Contrasena::MIN))
                }
                (StatusCode::TOO_MANY_REQUESTS, _) => ErrorDominio::DemasiadosIntentos,
                _ => traducir(estado.as_u16(), &texto, true),
            });
        }
        // Con "cerrar las demás", Auth emite una sesión nueva para esta.
        if cerrar_otras {
            return self.sesion_desde(&cookies, None).await;
        }
        Ok(None)
    }

    async fn sesiones(&self, sesion: &TokenSesion) -> Resultado<Vec<SesionAbierta>> {
        #[derive(Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct S {
            id: String,
            token: String,
            #[serde(default)]
            user_agent: Option<String>,
            #[serde(default)]
            created_at: Option<String>,
            #[serde(default)]
            updated_at: Option<String>,
        }
        let (estado, _, texto) = self.con_sesion(Method::GET, "list-sessions", sesion, None).await?;
        if !estado.is_success() {
            return Err(traducir(estado.as_u16(), &texto, true));
        }
        let lista: Vec<S> = serde_json::from_str(&texto).map_err(|e| ErrorDominio::NoDisponible(format!("list-sessions: {e}")))?;
        let mia = token_de_cookie(sesion.revelar());
        Ok(lista
            .into_iter()
            .map(|s| SesionAbierta {
                actual: mia.as_deref() == Some(s.token.as_str()),
                id: s.id,
                dispositivo: dispositivo_de(s.user_agent.as_deref().unwrap_or("")),
                creada: s.created_at.clone().unwrap_or_default(),
                ultima: s.updated_at.or(s.created_at).unwrap_or_default(),
            })
            .collect())
    }

    async fn cerrar_sesion(&self, sesion: &TokenSesion, id: &str) -> Resultado<()> {
        #[derive(Deserialize)]
        struct S {
            id: String,
            token: String,
        }
        let (estado, _, texto) = self.con_sesion(Method::GET, "list-sessions", sesion, None).await?;
        if !estado.is_success() {
            return Err(traducir(estado.as_u16(), &texto, true));
        }
        let lista: Vec<S> = serde_json::from_str(&texto).map_err(|e| ErrorDominio::NoDisponible(format!("list-sessions: {e}")))?;
        let Some(objetivo) = lista.into_iter().find(|s| s.id == id) else {
            return Err(ErrorDominio::NoEncontrado("sesión"));
        };
        if token_de_cookie(sesion.revelar()).as_deref() == Some(objetivo.token.as_str()) {
            return Err(ErrorDominio::validacion("para cerrar esta sesión usa «Cerrar sesión»"));
        }
        let (estado, _, texto) = self.con_sesion(Method::POST, "revoke-session", sesion, Some(json!({ "token": objetivo.token }))).await?;
        if !estado.is_success() {
            return Err(traducir(estado.as_u16(), &texto, true));
        }
        Ok(())
    }

    async fn cerrar_otras_sesiones(&self, sesion: &TokenSesion) -> Resultado<()> {
        let (estado, _, texto) = self.con_sesion(Method::POST, "revoke-other-sessions", sesion, Some(json!({}))).await?;
        if !estado.is_success() {
            return Err(traducir(estado.as_u16(), &texto, true));
        }
        Ok(())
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
    fn encuentra_la_cookie_del_doble_factor() {
        let cs = [
            "__Host-amplifygen3.session_token=; Max-Age=0; Path=/",
            "__Host-amplifygen3.two_factor=firmado.abc%3D; Max-Age=600; Path=/; HttpOnly; Secure",
        ];
        assert_eq!(extraer_desafio(cs.into_iter()).as_deref(), Some("__Host-amplifygen3.two_factor=firmado.abc%3D"));
        assert_eq!(extraer_desafio(["__Host-amplifygen3.two_factor=; Max-Age=0"].into_iter()), None);
    }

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
