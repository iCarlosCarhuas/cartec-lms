//! Firma de URL de CloudFront con una llave ECDSA P-256 y SHA-256
//! ("canned policy"). CloudFront guarda solo la llave PÚBLICA; la
//! privada vive en SSM Parameter Store (cifrada) y la lee la Lambda.

use std::time::{SystemTime, UNIX_EPOCH};

use aws_lc_rs::rand::SystemRandom;
use aws_lc_rs::signature::{EcdsaKeyPair, ECDSA_P256_SHA256_ASN1_SIGNING};
use base64::engine::general_purpose::STANDARD;
use base64::Engine;

use dominio::materiales::ClaveObjeto;
use dominio::{ErrorDominio, Resultado};

pub struct FirmanteCloudFront {
    dominio: String,
    id_llave: String,
    llave: EcdsaKeyPair,
    rng: SystemRandom,
}

impl std::fmt::Debug for FirmanteCloudFront {
    // La llave privada nunca se imprime, ni en logs ni en errores.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("FirmanteCloudFront").field("dominio", &self.dominio).field("id_llave", &self.id_llave).finish()
    }
}

/// Base64 "seguro para URL" a la manera de CloudFront: + → -, = → _, / → ~.
pub(crate) fn base64_cloudfront(bytes: &[u8]) -> String {
    STANDARD.encode(bytes).replace('+', "-").replace('=', "_").replace('/', "~")
}

fn pem_a_der(pem: &str) -> Resultado<Vec<u8>> {
    if !pem.contains("BEGIN PRIVATE KEY") {
        return Err(ErrorDominio::NoDisponible("la llave de CloudFront debe estar en PEM PKCS#8 (BEGIN PRIVATE KEY)".into()));
    }
    let cuerpo: String = pem.lines().filter(|l| !l.starts_with("-----")).map(str::trim).collect();
    STANDARD.decode(cuerpo).map_err(|_| ErrorDominio::NoDisponible("la llave de CloudFront no es base64 válido".into()))
}

impl FirmanteCloudFront {
    pub fn nuevo(dominio: &str, id_llave: &str, llave_pem: &str) -> Resultado<Self> {
        let dominio = dominio.trim().trim_start_matches("https://").trim_end_matches('/').to_owned();
        let dominio_valido = !dominio.is_empty() && dominio.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '-');
        if !dominio_valido || id_llave.trim().is_empty() {
            return Err(ErrorDominio::NoDisponible("configuración de CloudFront incompleta".into()));
        }
        let der = pem_a_der(llave_pem)?;
        let llave = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, &der)
            .map_err(|_| ErrorDominio::NoDisponible("la llave de CloudFront no es ECDSA P-256 válida".into()))?;
        Ok(Self { dominio, id_llave: id_llave.trim().to_owned(), llave, rng: SystemRandom::new() })
    }

    /// URL firmada que vence en `vida_seg` segundos.
    pub fn firmar(&self, clave: &ClaveObjeto, vida_seg: u64) -> Resultado<String> {
        let ahora = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        self.firmar_hasta(clave, ahora + vida_seg)
    }

    pub(crate) fn firmar_hasta(&self, clave: &ClaveObjeto, vence: u64) -> Resultado<String> {
        // La clave solo tiene letras, números, guiones, puntos y "/" (lo
        // garantiza ClaveObjeto), así que no hace falta codificarla.
        let recurso = format!("https://{}/{}", self.dominio, clave.as_str());
        let politica = politica_canned(&recurso, vence);
        let firma = self
            .llave
            .sign(&self.rng, politica.as_bytes())
            .map_err(|_| ErrorDominio::NoDisponible("no se pudo firmar la URL de CloudFront".into()))?;
        Ok(format!(
            "{recurso}?Expires={vence}&Signature={}&Key-Pair-Id={}&Hash-Algorithm=SHA256",
            base64_cloudfront(firma.as_ref()),
            self.id_llave
        ))
    }
}

/// Política "canned" exactamente como la espera CloudFront (sin espacios).
pub(crate) fn politica_canned(recurso: &str, vence: u64) -> String {
    format!(r#"{{"Statement":[{{"Resource":"{recurso}","Condition":{{"DateLessThan":{{"AWS:EpochTime":{vence}}}}}}}]}}"#)
}

#[cfg(test)]
mod tests {
    use super::*;
    use aws_lc_rs::signature::{KeyPair, UnparsedPublicKey, ECDSA_P256_SHA256_ASN1};

    const U: &str = "00000000-0000-0000-0000-000000000001";

    fn pem_de_prueba() -> (String, Vec<u8>) {
        let rng = SystemRandom::new();
        let pkcs8 = EcdsaKeyPair::generate_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, &rng).unwrap();
        let par = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, pkcs8.as_ref()).unwrap();
        let publica = par.public_key().as_ref().to_vec();
        let b64 = STANDARD.encode(pkcs8.as_ref());
        let lineas: Vec<String> = b64.as_bytes().chunks(64).map(|c| String::from_utf8(c.to_vec()).unwrap()).collect();
        (format!("-----BEGIN PRIVATE KEY-----\n{}\n-----END PRIVATE KEY-----\n", lineas.join("\n")), publica)
    }

    fn deshacer_base64(s: &str) -> Vec<u8> {
        STANDARD.decode(s.replace('-', "+").replace('_', "=").replace('~', "/")).unwrap()
    }

    #[test]
    fn politica_sin_espacios() {
        assert_eq!(
            politica_canned("https://d1.cloudfront.net/a.mp4", 1700000000),
            r#"{"Statement":[{"Resource":"https://d1.cloudfront.net/a.mp4","Condition":{"DateLessThan":{"AWS:EpochTime":1700000000}}}]}"#
        );
    }

    #[test]
    fn firma_verificable_con_la_llave_publica() {
        let (pem, publica) = pem_de_prueba();
        let f = FirmanteCloudFront::nuevo("https://d1234.cloudfront.net/", "K2ABC", &pem).unwrap();
        let clave = ClaveObjeto::parse(&format!("t/{U}/c/{U}/{U}.mp4")).unwrap();
        let url = f.firmar_hasta(&clave, 1_800_000_000).unwrap();
        assert!(url.starts_with(&format!("https://d1234.cloudfront.net/t/{U}/c/{U}/{U}.mp4?Expires=1800000000&Signature=")));
        assert!(url.ends_with("&Key-Pair-Id=K2ABC&Hash-Algorithm=SHA256"));
        assert!(!url.contains('+') && !url.contains('/') || url.matches('/').count() == 7, "la firma no lleva + ni /");

        let firma = url.split("Signature=").nth(1).unwrap().split('&').next().unwrap();
        let politica = politica_canned(&format!("https://d1234.cloudfront.net/t/{U}/c/{U}/{U}.mp4"), 1_800_000_000);
        UnparsedPublicKey::new(&ECDSA_P256_SHA256_ASN1, &publica)
            .verify(politica.as_bytes(), &deshacer_base64(firma))
            .expect("CloudFront podrá verificar la firma con la llave pública");
    }

    /// Llave hecha con openssl, como en scripts/crear-llaves-cloudfront.sh.
    /// Se corre con: PEM_OPENSSL=/ruta/privada.pem cargo test -p adaptador-s3
    #[test]
    fn acepta_la_llave_que_genera_openssl() {
        let Ok(ruta) = std::env::var("PEM_OPENSSL") else { return };
        let pem = std::fs::read_to_string(ruta).unwrap();
        assert!(FirmanteCloudFront::nuevo("d1.cloudfront.net", "K", &pem).is_ok());
    }

    #[test]
    fn configuracion_mala_se_rechaza_sin_mostrar_la_llave() {
        let (pem, _) = pem_de_prueba();
        assert!(FirmanteCloudFront::nuevo("evil.com/x?y", "K", &pem).is_err());
        assert!(FirmanteCloudFront::nuevo("d1.cloudfront.net", "", &pem).is_err());
        assert!(FirmanteCloudFront::nuevo("d1.cloudfront.net", "K", "-----BEGIN RSA PRIVATE KEY-----\nabc").is_err());
        let f = FirmanteCloudFront::nuevo("d1.cloudfront.net", "K", &pem).unwrap();
        assert!(!format!("{f:?}").contains("PRIVATE"));
    }
}
