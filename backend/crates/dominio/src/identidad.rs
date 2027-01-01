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
