use crate::ids::TenantId;
use crate::{ErrorDominio, Resultado};

/// Slug de una institución, p. ej. "cartec". Mismo formato que el CHECK de la base.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Slug(String);

impl Slug {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let s = texto.trim().to_ascii_lowercase();
        let valido = (3..=40).contains(&s.len())
            && s.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-');
        if valido {
            Ok(Slug(s))
        } else {
            Err(ErrorDominio::validacion("el identificador de la institución no es válido"))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Institucion {
    pub id: TenantId,
    pub slug: Slug,
    pub nombre: String,
    pub registro_abierto: bool,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slug_valido_y_normalizado() {
        assert_eq!(Slug::parse(" CARTEC ").unwrap().as_str(), "cartec");
    }

    #[test]
    fn slug_rechaza_caracteres_raros() {
        assert!(Slug::parse("car tec").is_err());
        assert!(Slug::parse("ca").is_err());
        assert!(Slug::parse("cartec'; drop table x;--").is_err());
    }
}
