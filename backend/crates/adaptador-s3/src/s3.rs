//! S3 con el SDK oficial de AWS para Rust. Las credenciales salen del
//! rol de la Lambda (nunca de una clave en el código o en variables).

use std::time::Duration;

use async_trait::async_trait;
use aws_sdk_s3::presigning::PresigningConfig;
use aws_sdk_s3::types::{CompletedMultipartUpload, CompletedPart};
use aws_sdk_s3::Client;

use aplicacion::puertos::{AlmacenArchivos, InfoObjeto};
use dominio::materiales::{ClaveObjeto, ParteSubida};
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::cloudfront::FirmanteCloudFront;

#[derive(Debug, Clone)]
pub struct ConfigAlmacen {
    pub bucket: String,
    /// Dominio de CloudFront (d123.cloudfront.net). Vacío = descargas por S3.
    pub cloudfront_dominio: Option<String>,
    pub cloudfront_id_llave: Option<String>,
    /// Nombre del parámetro SecureString de SSM con la llave privada.
    pub cloudfront_llave_ssm: Option<String>,
}

impl ConfigAlmacen {
    /// None si el bucket no está configurado (la API arranca sin materiales).
    pub fn desde_entorno() -> Option<Self> {
        let v = |n: &str| std::env::var(n).ok().map(|s| s.trim().to_owned()).filter(|s| !s.is_empty());
        Some(Self {
            bucket: v("MATERIALES_BUCKET")?,
            cloudfront_dominio: v("CLOUDFRONT_DOMINIO"),
            cloudfront_id_llave: v("CLOUDFRONT_ID_LLAVE"),
            cloudfront_llave_ssm: v("CLOUDFRONT_LLAVE_SSM"),
        })
    }
}

pub struct AlmacenS3 {
    s3: Client,
    bucket: String,
    cloudfront: Option<FirmanteCloudFront>,
}

fn falla<E: std::fmt::Display>(que: &'static str) -> impl FnOnce(E) -> ErrorDominio {
    move |e| ErrorDominio::NoDisponible(format!("s3 {que}: {e}"))
}

fn firma(vida_seg: u64) -> Resultado<PresigningConfig> {
    PresigningConfig::expires_in(Duration::from_secs(vida_seg)).map_err(falla("presign"))
}

impl AlmacenS3 {
    pub async fn nuevo(cfg: ConfigAlmacen) -> Resultado<Self> {
        let aws = aws_config::load_from_env().await;
        let cloudfront = match (&cfg.cloudfront_dominio, &cfg.cloudfront_id_llave, &cfg.cloudfront_llave_ssm) {
            (Some(d), Some(id), Some(param)) => {
                let ssm = aws_sdk_ssm::Client::new(&aws);
                let r = ssm.get_parameter().name(param).with_decryption(true).send().await.map_err(falla("ssm"))?;
                let pem = r.parameter().and_then(|p| p.value()).ok_or(ErrorDominio::NoDisponible("parámetro SSM vacío".into()))?;
                Some(FirmanteCloudFront::nuevo(d, id, pem)?)
            }
            _ => {
                tracing::warn!("CloudFront no configurado: las descargas usarán URL prefirmadas de S3");
                None
            }
        };
        Ok(Self::con_cliente(Client::new(&aws), cfg.bucket, cloudfront))
    }

    pub fn con_cliente(s3: Client, bucket: String, cloudfront: Option<FirmanteCloudFront>) -> Self {
        Self { s3, bucket, cloudfront }
    }
}

#[async_trait]
impl AlmacenArchivos for AlmacenS3 {
    async fn url_subida(&self, clave: &ClaveObjeto, tipo_mime: &str, tamano: u64, vida_seg: u64) -> Resultado<String> {
        // Content-Type y Content-Length quedan DENTRO de la firma: el
        // navegador no puede subir otro tipo ni otro tamaño con esta URL.
        let p = self
            .s3
            .put_object()
            .bucket(&self.bucket)
            .key(clave.as_str())
            .content_type(tipo_mime)
            .content_length(tamano as i64)
            .presigned(firma(vida_seg)?)
            .await
            .map_err(falla("put presign"))?;
        Ok(p.uri().to_owned())
    }

    async fn iniciar_partes(&self, clave: &ClaveObjeto, tipo_mime: &str) -> Resultado<String> {
        let r = self
            .s3
            .create_multipart_upload()
            .bucket(&self.bucket)
            .key(clave.as_str())
            .content_type(tipo_mime)
            .send()
            .await
            .map_err(falla("create multipart"))?;
        r.upload_id().map(str::to_owned).ok_or(ErrorDominio::NoDisponible("S3 no devolvió upload_id".into()))
    }

    async fn urls_partes(&self, clave: &ClaveObjeto, upload_id: &str, numeros: &[u32], vida_seg: u64) -> Resultado<Vec<(u32, String)>> {
        let mut urls = Vec::with_capacity(numeros.len());
        for n in numeros {
            let p = self
                .s3
                .upload_part()
                .bucket(&self.bucket)
                .key(clave.as_str())
                .upload_id(upload_id)
                .part_number(*n as i32)
                .presigned(firma(vida_seg)?)
                .await
                .map_err(falla("part presign"))?;
            urls.push((*n, p.uri().to_owned()));
        }
        Ok(urls)
    }

    async fn completar_partes(&self, clave: &ClaveObjeto, upload_id: &str, partes: &[ParteSubida]) -> Resultado<()> {
        let partes = partes.iter().map(|p| CompletedPart::builder().part_number(p.numero as i32).e_tag(&p.etag).build()).collect();
        self.s3
            .complete_multipart_upload()
            .bucket(&self.bucket)
            .key(clave.as_str())
            .upload_id(upload_id)
            .multipart_upload(CompletedMultipartUpload::builder().set_parts(Some(partes)).build())
            .send()
            .await
            .map_err(falla("complete multipart"))?;
        Ok(())
    }

    async fn abortar_partes(&self, clave: &ClaveObjeto, upload_id: &str) -> Resultado<()> {
        self.s3
            .abort_multipart_upload()
            .bucket(&self.bucket)
            .key(clave.as_str())
            .upload_id(upload_id)
            .send()
            .await
            .map_err(falla("abort multipart"))?;
        Ok(())
    }

    async fn info(&self, clave: &ClaveObjeto) -> Resultado<Option<InfoObjeto>> {
        match self.s3.head_object().bucket(&self.bucket).key(clave.as_str()).send().await {
            Ok(r) => Ok(Some(InfoObjeto {
                tamano_bytes: r.content_length().unwrap_or(0).max(0) as u64,
                tipo_mime: r.content_type().unwrap_or_default().to_owned(),
            })),
            Err(e) if e.as_service_error().is_some_and(|s| s.is_not_found()) => Ok(None),
            Err(e) => Err(falla("head")(e)),
        }
    }

    async fn url_descarga(&self, clave: &ClaveObjeto, vida_seg: u64) -> Resultado<String> {
        if let Some(cf) = &self.cloudfront {
            return cf.firmar(clave, vida_seg);
        }
        let p = self
            .s3
            .get_object()
            .bucket(&self.bucket)
            .key(clave.as_str())
            .presigned(firma(vida_seg.min(3600))?)
            .await
            .map_err(falla("get presign"))?;
        Ok(p.uri().to_owned())
    }

    async fn eliminar(&self, clave: &ClaveObjeto) -> Resultado<()> {
        self.s3.delete_object().bucket(&self.bucket).key(clave.as_str()).send().await.map_err(falla("delete"))?;
        Ok(())
    }

    async fn leer(&self, clave: &str) -> Resultado<Option<Vec<u8>>> {
        if !crate::cloudfront::clave_segura(clave) {
            return Err(ErrorDominio::NoDisponible("clave derivada inesperada".into()));
        }
        match self.s3.get_object().bucket(&self.bucket).key(clave).send().await {
            Ok(r) => {
                // Solo objetos chicos (manifest, playlist, llave).
                if r.content_length().unwrap_or(0) > 4 * 1024 * 1024 {
                    return Err(ErrorDominio::NoDisponible("objeto derivado demasiado grande".into()));
                }
                let bytes = r.body.collect().await.map_err(falla("get body"))?.into_bytes();
                Ok(Some(bytes.to_vec()))
            }
            Err(e) if e.as_service_error().is_some_and(|s| s.is_no_such_key()) => Ok(None),
            Err(e) => Err(falla("get")(e)),
        }
    }

    fn url_derivado(&self, clave: &str, vence_epoch: u64) -> Resultado<String> {
        self.cloudfront.as_ref().ok_or(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))?.firmar_texto(clave, vence_epoch)
    }

    fn firmar_carpeta(&self, carpeta: &str, vence_epoch: u64) -> Resultado<(String, String)> {
        self.cloudfront.as_ref().ok_or(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))?.firmar_carpeta(carpeta, vence_epoch)
    }

    fn firmar_pase(&self, texto: &str, vence_epoch: u64) -> Resultado<String> {
        self.cloudfront.as_ref().ok_or(ErrorDominio::Regla(ReglaIncumplida::AlmacenNoActivado))?.firmar_pase(texto, vence_epoch)
    }

    fn leer_pase(&self, pase: &str) -> Option<String> {
        self.cloudfront.as_ref()?.leer_pase(pase)
    }

    async fn eliminar_derivado(&self, clave: &str) -> Resultado<()> {
        if !crate::cloudfront::clave_segura(clave) {
            return Err(ErrorDominio::NoDisponible("clave derivada inesperada".into()));
        }
        self.s3.delete_object().bucket(&self.bucket).key(clave).send().await.map_err(falla("delete"))?;
        Ok(())
    }

    async fn eliminar_carpeta(&self, carpeta: &str) -> Resultado<()> {
        if !crate::cloudfront::clave_segura(carpeta) || !carpeta.ends_with('/') {
            return Err(ErrorDominio::NoDisponible("carpeta derivada inesperada".into()));
        }
        let mut token = None;
        loop {
            let r = self
                .s3
                .list_objects_v2()
                .bucket(&self.bucket)
                .prefix(carpeta)
                .set_continuation_token(token)
                .send()
                .await
                .map_err(falla("list"))?;
            for o in r.contents() {
                if let Some(k) = o.key() {
                    self.s3.delete_object().bucket(&self.bucket).key(k).send().await.map_err(falla("delete"))?;
                }
            }
            match r.next_continuation_token() {
                Some(t) => token = Some(t.to_owned()),
                None => break,
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use aws_sdk_s3::config::{Credentials, Region};

    const U: &str = "00000000-0000-0000-0000-000000000001";

    /// Prefirmar no usa la red: se prueba con credenciales falsas.
    fn almacen() -> AlmacenS3 {
        let cfg = aws_sdk_s3::Config::builder()
            .behavior_version_latest()
            .region(Region::new("us-east-2"))
            .credentials_provider(Credentials::new("AKIDPRUEBA", "secreto-de-prueba", None, None, "pruebas"))
            .build();
        AlmacenS3::con_cliente(Client::from_conf(cfg), "cartec-lms-materiales-preview".into(), None)
    }

    fn clave() -> ClaveObjeto {
        ClaveObjeto::parse(&format!("t/{U}/c/{U}/{U}.pdf")).unwrap()
    }

    #[tokio::test]
    async fn url_de_subida_firma_tipo_y_tamano() {
        let url = almacen().url_subida(&clave(), "application/pdf", 2048, 300).await.unwrap();
        assert!(url.starts_with("https://cartec-lms-materiales-preview.s3.us-east-2.amazonaws.com/t/"));
        assert!(url.contains("X-Amz-Expires=300"));
        let firmadas = url.split("X-Amz-SignedHeaders=").nth(1).unwrap().split('&').next().unwrap();
        assert!(firmadas.contains("content-type"), "el tipo va dentro de la firma: {firmadas}");
        assert!(!url.contains("secreto-de-prueba"), "la clave secreta nunca viaja en la URL");
    }

    #[tokio::test]
    async fn urls_de_partes_llevan_numero_y_upload_id() {
        let urls = almacen().urls_partes(&clave(), "UPLOAD-1", &[1, 2, 3], 600).await.unwrap();
        assert_eq!(urls.len(), 3);
        assert!(urls[2].1.contains("partNumber=3"));
        assert!(urls[0].1.contains("uploadId=UPLOAD-1"));
    }

    #[tokio::test]
    async fn sin_cloudfront_la_descarga_es_prefirmada_de_s3_y_corta() {
        let url = almacen().url_descarga(&clave(), 4 * 3600).await.unwrap();
        assert!(url.contains("X-Amz-Expires=3600"), "S3 limitado a 1 hora: {url}");
    }
}
