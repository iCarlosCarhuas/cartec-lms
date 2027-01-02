//! Materiales del curso: documentos, imágenes y videos.
//!
//! El dominio decide CÓMO se sube un archivo (de una vez o en partes)
//! y valida lo que el docente declara. Las mismas reglas están en la
//! tabla `tipos_archivo` de la base, que es la que manda: aquí se
//! repiten solo para avisar rápido, sin ir a la red.

use std::fmt;
use std::str::FromStr;

use crate::ids::{CursoId, LeccionId, MaterialId, ModuloId};
use crate::{ErrorDominio, ReglaIncumplida, Resultado};

pub const MIB: u64 = 1024 * 1024;
/// Hasta este tamaño, una sola petición PUT. Más grande: subida en partes.
pub const UMBRAL_MULTIPARTE: u64 = 64 * MIB;
/// Tamaño de cada parte. S3 pide mínimo 5 MiB (salvo la última) y
/// máximo 10 000 partes; con 16 MiB un video de 4 GiB son 256 partes.
pub const TAMANO_PARTE: u64 = 16 * MIB;
/// Cuántas URL de partes se piden de una vez (las demás, a medida que avanza).
pub const PARTES_POR_LOTE: u32 = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Categoria {
    Documento,
    Imagen,
    Video,
}

impl Categoria {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Documento => "documento",
            Self::Imagen => "imagen",
            Self::Video => "video",
        }
    }
}

impl FromStr for Categoria {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "documento" => Ok(Self::Documento),
            "imagen" => Ok(Self::Imagen),
            "video" => Ok(Self::Video),
            _ => Err(ErrorDominio::validacion("categoría de archivo desconocida")),
        }
    }
}

/// Tipos permitidos: (tipo MIME, categoría, tamaño máximo).
/// Lista blanca: todo lo que no está aquí se rechaza (OWASP A04).
const PERMITIDOS: [(&str, Categoria, u64); 8] = [
    ("application/pdf", Categoria::Documento, 50 * MIB),
    ("application/vnd.openxmlformats-officedocument.wordprocessingml.document", Categoria::Documento, 50 * MIB),
    ("application/vnd.openxmlformats-officedocument.presentationml.presentation", Categoria::Documento, 100 * MIB),
    ("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", Categoria::Documento, 50 * MIB),
    ("image/png", Categoria::Imagen, 10 * MIB),
    ("image/jpeg", Categoria::Imagen, 10 * MIB),
    ("image/webp", Categoria::Imagen, 10 * MIB),
    ("video/mp4", Categoria::Video, 4096 * MIB),
];

pub fn tipo_permitido(tipo_mime: &str) -> Option<(Categoria, u64)> {
    PERMITIDOS.iter().find(|(m, _, _)| *m == tipo_mime).map(|(_, c, max)| (*c, *max))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EstadoMaterial {
    Pendiente,
    Procesando,
    Listo,
    Error,
}

impl EstadoMaterial {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Pendiente => "pendiente",
            Self::Procesando => "procesando",
            Self::Listo => "listo",
            Self::Error => "error",
        }
    }
}

impl FromStr for EstadoMaterial {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "pendiente" => Ok(Self::Pendiente),
            "procesando" => Ok(Self::Procesando),
            "listo" => Ok(Self::Listo),
            "error" => Ok(Self::Error),
            _ => Err(ErrorDominio::validacion("estado de material desconocido")),
        }
    }
}

/// Clave del objeto en S3. Solo puede crearse con la forma que decide
/// la base: `t/<academia>/c/<curso>/<id>.<ext>`. Así, aunque algo
/// fallara más arriba, nunca se firma una URL para otra ruta del bucket.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClaveObjeto(String);

impl ClaveObjeto {
    pub fn parse(s: &str) -> Resultado<Self> {
        let partes: Vec<&str> = s.split('/').collect();
        let es_uuid = |x: &str| x.len() == 36 && x.chars().all(|c| c.is_ascii_hexdigit() || c == '-');
        let valida = partes.len() == 5
            && partes[0] == "t"
            && es_uuid(partes[1])
            && partes[2] == "c"
            && es_uuid(partes[3])
            && partes[4].split_once('.').is_some_and(|(id, ext)| {
                es_uuid(id) && (2..=5).contains(&ext.len()) && ext.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
            });
        if valida {
            Ok(Self(s.to_owned()))
        } else {
            Err(ErrorDominio::NoDisponible(format!("clave de objeto inesperada: {s}")))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }

    fn parte(&self, i: usize) -> &str {
        self.0.split('/').nth(i).unwrap_or_default()
    }

    /// Id de la academia (segundo tramo de la clave).
    pub fn academia(&self) -> &str {
        self.parte(1)
    }

    /// Id del material (el nombre del archivo sin extensión).
    pub fn material(&self) -> &str {
        self.parte(4).split_once('.').map(|(id, _)| id).unwrap_or_default()
    }

    pub fn extension(&self) -> &str {
        self.parte(4).split_once('.').map(|(_, e)| e).unwrap_or_default()
    }

    /// Carpeta de lo que el convertidor saca de este archivo (mosaicos, HLS).
    pub fn carpeta_derivados(&self) -> String {
        derivados(self.academia(), self.material())
    }

    /// Llave AES del video: FUERA de la carpeta de derivados, que se firma
    /// con comodín para los trozos.
    pub fn llave_video(&self) -> String {
        llave_video(self.academia(), self.material())
    }
}

/// Carpeta de derivados a partir de ids ya validados (p. ej. de un pase).
pub fn derivados(academia: &str, material: &str) -> String {
    format!("t/{academia}/d/{material}/")
}

pub fn llave_video(academia: &str, material: &str) -> String {
    format!("t/{academia}/k/{material}.key")
}

/// Qué preparó el convertidor para un material (manifest.json).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Derivado {
    /// Todavía no hay (recién subido, o tipo que no se convierte).
    Ninguno,
    Preparando,
    Paginas(Vec<PaginaDerivada>),
    Hls {
        playlist: String,
    },
    Error(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PaginaDerivada {
    pub ancho: u32,
    pub alto: u32,
    pub mosaicos: Vec<Mosaico>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Mosaico {
    /// Clave en S3 (se valida que esté dentro de la carpeta de derivados).
    pub clave: String,
    pub x: u32,
    pub y: u32,
    pub ancho: u32,
    pub alto: u32,
}

impl fmt::Display for ClaveObjeto {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

/// En qué grupo ve el alumno el archivo dentro de la lección (o del curso).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SeccionMaterial {
    /// Material principal: teoría, diapositivas.
    #[default]
    Material,
    /// Ejercicios y práctica.
    Practica,
    /// Video de la clase.
    Video,
    /// Fuentes y bibliografía.
    Fuentes,
    /// Material complementario.
    Complementario,
}

impl SeccionMaterial {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Material => "material",
            Self::Practica => "practica",
            Self::Video => "video",
            Self::Fuentes => "fuentes",
            Self::Complementario => "complementario",
        }
    }
}

impl std::str::FromStr for SeccionMaterial {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "material" => Ok(Self::Material),
            "practica" => Ok(Self::Practica),
            "video" => Ok(Self::Video),
            "fuentes" => Ok(Self::Fuentes),
            "complementario" => Ok(Self::Complementario),
            _ => Err(ErrorDominio::validacion("la categoría debe ser material, practica, video, fuentes o complementario")),
        }
    }
}

/// Lo que el docente declara antes de subir.
#[derive(Debug, Clone, PartialEq)]
pub struct NuevoMaterial {
    pub titulo: String,
    pub nombre_archivo: String,
    pub tipo_mime: String,
    pub tamano_bytes: u64,
    pub categoria: Categoria,
    /// Grupo en que lo ve el alumno (material principal, práctica…).
    pub seccion: SeccionMaterial,
}

impl NuevoMaterial {
    pub fn parse(titulo: &str, nombre_archivo: &str, tipo_mime: &str, tamano_bytes: u64) -> Resultado<Self> {
        let titulo = titulo.trim().to_owned();
        if !(2..=160).contains(&titulo.chars().count()) {
            return Err(ErrorDominio::validacion("el título debe tener entre 2 y 160 caracteres"));
        }
        // Solo para mostrar: quitamos rutas y caracteres de control.
        let nombre: String =
            nombre_archivo.rsplit(['/', '\\']).next().unwrap_or_default().chars().filter(|c| !c.is_control()).take(255).collect();
        if nombre.trim().is_empty() {
            return Err(ErrorDominio::validacion("falta el nombre del archivo"));
        }
        let (categoria, max) = tipo_permitido(tipo_mime).ok_or(ErrorDominio::Regla(ReglaIncumplida::ArchivoNoPermitido))?;
        if tamano_bytes == 0 || tamano_bytes > max {
            return Err(ErrorDominio::Regla(ReglaIncumplida::ArchivoDemasiadoGrande));
        }
        Ok(Self {
            titulo,
            nombre_archivo: nombre.trim().to_owned(),
            tipo_mime: tipo_mime.to_owned(),
            tamano_bytes,
            categoria,
            seccion: SeccionMaterial::Material,
        })
    }

    pub fn en_partes(&self) -> bool {
        self.tamano_bytes > UMBRAL_MULTIPARTE
    }

    pub fn total_partes(&self) -> u32 {
        total_partes(self.tamano_bytes)
    }
}

pub fn total_partes(tamano: u64) -> u32 {
    tamano.div_ceil(TAMANO_PARTE).max(1) as u32
}

/// Lo que devuelve la base al registrar.
#[derive(Debug, Clone, PartialEq)]
pub struct MaterialRegistrado {
    pub id: MaterialId,
    pub clave: ClaveObjeto,
}

/// Dónde aparece un material: en todo el curso, en un módulo o en una lección.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UbicacionMaterial {
    Curso,
    Modulo(ModuloId),
    Leccion(LeccionId),
}

impl UbicacionMaterial {
    /// Del formulario: a lo más uno de los dos.
    pub fn desde(modulo: Option<ModuloId>, leccion: Option<LeccionId>) -> Resultado<Self> {
        match (modulo, leccion) {
            (None, None) => Ok(Self::Curso),
            (Some(m), None) => Ok(Self::Modulo(m)),
            (None, Some(l)) => Ok(Self::Leccion(l)),
            (Some(_), Some(_)) => Err(ErrorDominio::validacion("elige un módulo o una lección, no ambos")),
        }
    }
    pub fn modulo(self) -> Option<ModuloId> {
        match self {
            Self::Modulo(m) => Some(m),
            _ => None,
        }
    }
    pub fn leccion(self) -> Option<LeccionId> {
        match self {
            Self::Leccion(l) => Some(l),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Material {
    pub id: MaterialId,
    pub curso: CursoId,
    pub modulo: Option<ModuloId>,
    pub leccion: Option<LeccionId>,
    pub seccion: SeccionMaterial,
    pub titulo: String,
    pub nombre_archivo: String,
    pub tipo_mime: String,
    pub categoria: Categoria,
    pub tamano_bytes: u64,
    pub estado: EstadoMaterial,
    pub clave: ClaveObjeto,
}

/// Una parte ya subida: su número y la ETag que devolvió S3.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParteSubida {
    pub numero: u32,
    pub etag: String,
}

impl ParteSubida {
    pub fn parse(numero: u32, etag: &str) -> Resultado<Self> {
        let etag = etag.trim();
        let valida = (1..=200).contains(&etag.len()) && etag.chars().all(|c| c.is_ascii_hexdigit() || c == '"' || c == '-');
        if numero == 0 || numero > 10_000 || !valida {
            return Err(ErrorDominio::validacion("parte de subida inválida"));
        }
        Ok(Self { numero, etag: etag.to_owned() })
    }
}

/// Cómo debe subir el navegador.
#[derive(Debug, Clone, PartialEq)]
pub enum PlanSubida {
    /// Un solo PUT a esta URL, con el Content-Type indicado.
    Simple { url: String },
    /// En partes de `tamano_parte` bytes; `urls` trae el primer lote.
    Multiparte { upload_id: String, tamano_parte: u64, total_partes: u32, urls: Vec<(u32, String)> },
}

/// Vida de un enlace de descarga: corta para documentos, larga para
/// videos (el reproductor sigue pidiendo pedazos mientras se ve).
/// Cuánto vive un enlace firmado. Corto a propósito: si alguien lo copia
/// y lo reparte, deja de funcionar enseguida. Un documento se descarga al
/// instante (2 min sobran); un video se va pidiendo por partes mientras se
/// ve, así que necesita lo que dura una clase larga.
pub fn vida_enlace_seg(c: Categoria) -> u64 {
    match c {
        Categoria::Video => 3 * 3600,
        _ => 2 * 60,
    }
}

/// Resumen de aperturas de un alumno en un curso (para detectar a quien
/// descarga todo para repartirlo).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AperturasAlumno {
    pub nombre: String,
    pub aperturas: u64,
    pub materiales_distintos: u64,
    pub ultima: String,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lista_blanca_y_limites() {
        assert!(NuevoMaterial::parse("Guía", "guia.pdf", "application/pdf", 1024).is_ok());
        assert_eq!(
            NuevoMaterial::parse("Programa", "x.exe", "application/x-msdownload", 10),
            Err(ErrorDominio::Regla(ReglaIncumplida::ArchivoNoPermitido))
        );
        assert_eq!(
            NuevoMaterial::parse("Foto", "a.png", "image/png", 11 * MIB),
            Err(ErrorDominio::Regla(ReglaIncumplida::ArchivoDemasiadoGrande))
        );
        assert!(NuevoMaterial::parse("Clase", "c.mp4", "video/mp4", 4096 * MIB).is_ok());
        assert!(NuevoMaterial::parse("Clase", "c.mp4", "video/mp4", 4096 * MIB + 1).is_err());
    }

    #[test]
    fn nombre_sin_rutas() {
        let m = NuevoMaterial::parse("Guía", "C:\\Users\\ana\\..\\guia\u{0007}.pdf", "application/pdf", 10).unwrap();
        assert_eq!(m.nombre_archivo, "guia.pdf");
    }

    #[test]
    fn partes() {
        let video = NuevoMaterial::parse("Clase", "c.mp4", "video/mp4", 4096 * MIB).unwrap();
        assert!(video.en_partes());
        assert_eq!(video.total_partes(), 256);
        let pdf = NuevoMaterial::parse("Guía", "g.pdf", "application/pdf", 3 * MIB).unwrap();
        assert!(!pdf.en_partes());
        assert_eq!(total_partes(16 * MIB + 1), 2);
    }

    #[test]
    fn clave_solo_con_la_forma_de_la_base() {
        let u = "00000000-0000-0000-0000-000000000001";
        assert!(ClaveObjeto::parse(&format!("t/{u}/c/{u}/{u}.mp4")).is_ok());
        assert!(ClaveObjeto::parse(&format!("t/{u}/c/{u}/../{u}.mp4")).is_err());
        assert!(ClaveObjeto::parse("publico/index.html").is_err());
    }

    #[test]
    fn etag_valida() {
        assert!(ParteSubida::parse(1, "\"9b2cf535f27731c974343645a3985328\"").is_ok());
        assert!(ParteSubida::parse(0, "abc").is_err());
        assert!(ParteSubida::parse(2, "<script>").is_err());
    }
}
