//! Adaptador de almacenamiento: implementa `AlmacenArchivos` con
//!   * Amazon S3: URL PREFIRMADAS para que el navegador suba directo
//!     (de una vez o en partes) y consultas/borrados desde la API;
//!   * Amazon CloudFront: URL FIRMADAS de vida corta para ver o
//!     descargar (el bucket es privado; solo CloudFront puede leerlo).
//!
//! Si CloudFront no está configurado, las descargas usan una URL
//! prefirmada de S3 (sirve para empezar; CloudFront sale más barato
//! cuando hay tráfico porque trae 1 TB al mes gratis).

mod cloudfront;
mod s3;

pub use cloudfront::FirmanteCloudFront;
pub use s3::{AlmacenS3, ConfigAlmacen};
