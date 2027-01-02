//! Identidad: correo, contraseña, nombre y tokens.
//! Los secretos implementan `Debug` ocultando su valor, para que nunca
//! terminen en un log por accidente (OWASP A09).

use std::fmt;

use crate::{ErrorDominio, Resultado};

#[derive(Clone, PartialEq, Eq)]
pub struct Email(String);

impl Email {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let e = texto.trim().to_lowercase();
        let mut partes = e.split('@');
        let (local, dominio, sobra) = (partes.next(), partes.next(), partes.next());
        let ok = match (local, dominio, sobra) {
            (Some(l), Some(d), None) => {
                !l.is_empty()
                    && d.contains('.')
                    && !d.starts_with('.')
                    && !d.ends_with('.')
                    && e.len() <= 254
                    && !e.chars().any(|c| c.is_whitespace() || c.is_control())
            }
            _ => false,
        };
        if ok {
            Ok(Email(e))
        } else {
            Err(ErrorDominio::validacion("el correo no es válido"))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl fmt::Debug for Email {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        // Solo el dominio: suficiente para depurar, sin exponer a la persona.
        let dominio = self.0.split('@').nth(1).unwrap_or("?");
        write!(f, "Email(***@{dominio})")
    }
}

/// Contraseña en tránsito. No se guarda: se entrega a Amplify Auth,
/// que la almacena con su propio hash.
#[derive(Clone)]
pub struct Contrasena(String);

impl Contrasena {
    pub const MIN: usize = 10;
    pub const MAX: usize = 128;

    pub fn parse(texto: &str) -> Resultado<Self> {
        let n = texto.chars().count();
        if n < Self::MIN {
            return Err(ErrorDominio::validacion(format!("la contraseña debe tener al menos {} caracteres", Self::MIN)));
        }
        if n > Self::MAX {
            return Err(ErrorDominio::validacion("la contraseña es demasiado larga"));
        }
        Ok(Contrasena(texto.to_owned()))
    }

    pub fn revelar(&self) -> &str {
        &self.0
    }
}

impl fmt::Debug for Contrasena {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("Contrasena(***)")
    }
}

#[derive(Debug, Clone)]
pub struct Credenciales {
    pub email: Email,
    pub contrasena: Contrasena,
}

impl Credenciales {
    pub fn parse(email: &str, contrasena: &str) -> Resultado<Self> {
        Ok(Self { email: Email::parse(email)?, contrasena: Contrasena::parse(contrasena)? })
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NombrePersona(String);

impl NombrePersona {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let n: String = texto.split_whitespace().collect::<Vec<_>>().join(" ");
        let largo = n.chars().count();
        if (2..=120).contains(&largo) && !n.chars().any(char::is_control) {
            Ok(NombrePersona(n))
        } else {
            Err(ErrorDominio::validacion("el nombre debe tener entre 2 y 120 caracteres"))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

macro_rules! secreto {
    ($nombre:ident) => {
        #[derive(Clone, PartialEq, Eq)]
        pub struct $nombre(String);

        impl $nombre {
            /// Acepta solo caracteres visibles ASCII y un largo razonable:
            /// así no se pueden inyectar saltos de línea en cabeceras HTTP.
            pub fn parse(texto: &str) -> Resultado<Self> {
                let t = texto.trim();
                let ok = !t.is_empty() && t.len() <= 4096 && t.bytes().all(|b| (0x21..=0x7e).contains(&b));
                if ok {
                    Ok($nombre(t.to_owned()))
                } else {
                    Err(ErrorDominio::SinSesion)
                }
            }

            pub fn revelar(&self) -> &str {
                &self.0
            }
        }

        impl fmt::Debug for $nombre {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                write!(f, concat!(stringify!($nombre), "(***)"))
            }
        }
    };
}

// Token corto (JWT de 15 min) con el que se habla con el Data API.
secreto!(TokenAcceso);
// Sesión larga (7 días) que permite pedir nuevos tokens de acceso.
secreto!(TokenSesion);
// Paso intermedio del doble factor: la contraseña ya fue correcta y falta
// el código. Dura pocos minutos y solo sirve para ese segundo paso.
secreto!(TokenDesafio);

/// Resultado de ingresar con la contraseña.
#[derive(Debug, Clone)]
pub enum Ingreso {
    Listo(Sesion),
    /// La cuenta tiene doble factor: falta el código de la app
    /// autenticadora (o uno de respaldo).
    SegundoPaso(TokenDesafio),
}

/// Código de 6 dígitos de la app autenticadora o código de respaldo.
#[derive(Clone, PartialEq, Eq)]
pub struct CodigoSegundoPaso(String);

impl CodigoSegundoPaso {
    /// Solo letras, dígitos y guiones, de 6 a 32 caracteres (los de
    /// respaldo son más largos). Quita espacios que se cuelan al copiar.
    pub fn parse(texto: &str) -> Resultado<Self> {
        let t: String = texto.chars().filter(|c| !c.is_whitespace()).collect();
        let ok = (6..=32).contains(&t.len()) && t.chars().all(|c| c.is_ascii_alphanumeric() || c == '-');
        if ok {
            Ok(Self(t))
        } else {
            Err(ErrorDominio::validacion("escribe el código de 6 dígitos de tu app o un código de respaldo"))
        }
    }

    pub fn revelar(&self) -> &str {
        &self.0
    }

    /// Los de la app son 6 dígitos; cualquier otro es de respaldo.
    pub fn es_de_app(&self) -> bool {
        self.0.len() == 6 && self.0.bytes().all(|b| b.is_ascii_digit())
    }
}

impl fmt::Debug for CodigoSegundoPaso {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("CodigoSegundoPaso(***)")
    }
}

/// Lo que se muestra UNA vez al activar el doble factor.
#[derive(Clone)]
pub struct ActivacionDobleFactor {
    /// otpauth://… para el código QR.
    pub uri_totp: String,
    pub codigos_respaldo: Vec<String>,
}

impl fmt::Debug for ActivacionDobleFactor {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("ActivacionDobleFactor(***)")
    }
}

#[derive(Debug, Clone)]
pub struct Sesion {
    pub sesion: TokenSesion,
    pub acceso: TokenAcceso,
    /// Segundos de vida que le damos al token de acceso en el cliente.
    pub acceso_expira_en_seg: u32,
    /// Nombre guardado en Auth (para crear el perfil la primera vez).
    pub nombre: Option<NombrePersona>,
}

/// Resultado de crear una cuenta.
/// * `ConSesion`: Auth dejó la sesión abierta (verificación apagada).
/// * `VerificarCorreo`: Auth mandó un enlace; la persona ingresa
///   después de abrirlo. No hay sesión todavía.
#[derive(Debug, Clone)]
pub enum Registro {
    ConSesion(Sesion),
    VerificarCorreo,
}

/// Token de un enlace de "olvidé mi contraseña". Es un secreto: no sale
/// en Debug ni en logs. Si viene mal formado, el enlace no sirve.
#[derive(Clone, PartialEq, Eq)]
pub struct TokenRestablecer(String);

impl TokenRestablecer {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let t = texto.trim();
        let ok = !t.is_empty() && t.len() <= 512 && t.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.~".contains(&b));
        if ok {
            Ok(TokenRestablecer(t.to_owned()))
        } else {
            Err(ErrorDominio::Regla(crate::ReglaIncumplida::EnlaceVencido))
        }
    }

    pub fn revelar(&self) -> &str {
        &self.0
    }
}

impl fmt::Debug for TokenRestablecer {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "TokenRestablecer(***)")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn email_se_normaliza() {
        assert_eq!(Email::parse("  Ana@Cartec.EDU.pe ").unwrap().as_str(), "ana@cartec.edu.pe");
    }

    #[test]
    fn email_invalidos() {
        for e in ["ana", "ana@", "@cartec.pe", "ana@cartec", "a b@c.pe", "a@b@c.pe", "ana@.pe"] {
            assert!(Email::parse(e).is_err(), "{e} debería ser inválido");
        }
    }

    #[test]
    fn contrasena_corta_rechazada() {
        assert!(Contrasena::parse("123456789").is_err());
        assert!(Contrasena::parse("una frase larga").is_ok());
    }

    #[test]
    fn los_secretos_no_salen_en_debug() {
        let c = Credenciales::parse("ana@cartec.pe", "secreto-super-largo").unwrap();
        let texto = format!("{c:?}");
        assert!(!texto.contains("secreto"));
        assert!(!texto.contains("ana@"));
        let t = TokenAcceso::parse("eyJhbGciOi.abc.def").unwrap();
        assert_eq!(format!("{t:?}"), "TokenAcceso(***)");
    }

    #[test]
    fn token_con_salto_de_linea_rechazado() {
        assert!(TokenAcceso::parse("abc\r\nX-Inyectado: 1").is_err());
    }

    #[test]
    fn token_de_restablecer() {
        assert!(TokenRestablecer::parse("abcDEF123_-.").is_ok());
        assert_eq!(TokenRestablecer::parse("abc\r\nX: 1").unwrap_err(), ErrorDominio::Regla(crate::ReglaIncumplida::EnlaceVencido));
        assert_eq!(format!("{:?}", TokenRestablecer::parse("secreto").unwrap()), "TokenRestablecer(***)");
    }

    #[test]
    fn nombre_compacta_espacios() {
        assert_eq!(NombrePersona::parse("  Ana   María ").unwrap().as_str(), "Ana María");
        assert!(NombrePersona::parse("A").is_err());
    }
}

#[cfg(test)]
mod pruebas_doble_factor {
    use super::*;

    #[test]
    fn codigo_de_app_o_de_respaldo() {
        let app = CodigoSegundoPaso::parse(" 123 456 ").unwrap();
        assert!(app.es_de_app());
        assert_eq!(app.revelar(), "123456");
        assert!(!CodigoSegundoPaso::parse("abcde-12345").unwrap().es_de_app());
        assert!(CodigoSegundoPaso::parse("12345").is_err());
        assert!(CodigoSegundoPaso::parse("12345'; drop").is_err());
        assert_eq!(format!("{app:?}"), "CodigoSegundoPaso(***)", "no sale en logs");
    }
}

/// Una sesión abierta de la cuenta (otro navegador o celular). El token de
/// Auth nunca sale del servidor: se identifica por su id.
#[derive(Debug, Clone, PartialEq)]
pub struct SesionAbierta {
    pub id: String,
    /// Navegador y sistema en pocas palabras ("Chrome en Windows").
    pub dispositivo: String,
    pub creada: String,
    pub ultima: String,
    pub actual: bool,
}

/// "Chrome en Windows" a partir del User-Agent (sin guardar el texto entero).
pub fn dispositivo_de(user_agent: &str) -> String {
    let ua = user_agent.to_ascii_lowercase();
    let navegador = if ua.contains("edg/") {
        "Edge"
    } else if ua.contains("opr/") || ua.contains("opera") {
        "Opera"
    } else if ua.contains("firefox/") {
        "Firefox"
    } else if ua.contains("chrome/") || ua.contains("crios/") {
        "Chrome"
    } else if ua.contains("safari/") {
        "Safari"
    } else if ua.contains("dart") || ua.contains("reqwest") {
        "App"
    } else {
        "Navegador"
    };
    let sistema = if ua.contains("android") {
        "Android"
    } else if ua.contains("iphone") || ua.contains("ipad") {
        "iPhone o iPad"
    } else if ua.contains("windows") {
        "Windows"
    } else if ua.contains("mac os") || ua.contains("macintosh") {
        "Mac"
    } else if ua.contains("linux") {
        "Linux"
    } else {
        "otro equipo"
    };
    format!("{navegador} en {sistema}")
}

#[cfg(test)]
mod pruebas_dispositivo {
    use super::dispositivo_de;

    #[test]
    fn resume_el_user_agent() {
        assert_eq!(
            dispositivo_de("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36"),
            "Chrome en Windows"
        );
        assert_eq!(
            dispositivo_de("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile Safari/604.1"),
            "Safari en iPhone o iPad"
        );
        assert_eq!(dispositivo_de(""), "Navegador en otro equipo");
    }
}
