//! Certificados con código verificable (OWASP A08: integridad).

use crate::{ErrorDominio, Resultado};

/// Formato: 4 grupos de 4 hexadecimales en mayúscula: "A1B2-C3D4-E5F6-0718".
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CodigoCertificado(String);

impl CodigoCertificado {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let c = texto.trim().to_ascii_uppercase();
        let grupos: Vec<&str> = c.split('-').collect();
        let ok = grupos.len() == 4
            && grupos.iter().all(|g| g.len() == 4 && g.chars().all(|ch| matches!(ch, '0'..='9' | 'A'..='F')));
        if ok {
            Ok(CodigoCertificado(c))
        } else {
            Err(ErrorDominio::validacion("el código de certificado no tiene el formato correcto"))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct CertificadoVerificado {
    pub codigo: CodigoCertificado,
    pub institucion: String,
    pub curso: String,
    pub alumno: String,
    pub emitido_en: String,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formato() {
        assert_eq!(CodigoCertificado::parse(" a1b2-c3d4-e5f6-0718 ").unwrap().as_str(), "A1B2-C3D4-E5F6-0718");
        for malo in ["A1B2C3D4E5F60718", "G1B2-C3D4-E5F6-0718", "A1B2-C3D4-E5F6", "'; drop--"] {
            assert!(CodigoCertificado::parse(malo).is_err(), "{malo}");
        }
    }
}
