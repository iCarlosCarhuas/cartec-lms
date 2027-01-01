//! Videos de YouTube y Vimeo dentro de una lección.
//!
//! Guardamos SOLO qué video es: (proveedor, id). Nunca la URL que pegó
//! el docente ni un código `<iframe>`: la app arma la dirección del
//! reproductor con dominios fijos. Así no hay HTML ni dominios elegidos
//! por un usuario que puedan colarse en la página (OWASP A03 y A10).

use std::fmt;
use std::str::FromStr;

use crate::{ErrorDominio, Resultado};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProveedorVideo {
    YouTube,
    Vimeo,
}

impl ProveedorVideo {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::YouTube => "youtube",
            Self::Vimeo => "vimeo",
        }
    }
}

impl FromStr for ProveedorVideo {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "youtube" => Ok(Self::YouTube),
            "vimeo" => Ok(Self::Vimeo),
            _ => Err(ErrorDominio::validacion("proveedor de video desconocido")),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VideoExterno {
    proveedor: ProveedorVideo,
    id: String,
}

fn id_youtube_valido(id: &str) -> bool {
    id.len() == 11 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

fn id_vimeo_valido(id: &str) -> bool {
    (1..=12).contains(&id.len()) && id.chars().all(|c| c.is_ascii_digit())
}

const MENSAJE_ENLACE: &str = "pega el enlace de un video de YouTube o Vimeo (por ejemplo https://youtu.be/… o https://vimeo.com/…)";

impl VideoExterno {
    /// Desde lo que ya está guardado (o viene de la base). Revalida.
    pub fn desde_partes(proveedor: &str, id: &str) -> Resultado<Self> {
        let proveedor: ProveedorVideo = proveedor.parse()?;
        let valido = match proveedor {
            ProveedorVideo::YouTube => id_youtube_valido(id),
            ProveedorVideo::Vimeo => id_vimeo_valido(id),
        };
        if !valido {
            return Err(ErrorDominio::validacion("id de video inválido"));
        }
        Ok(Self { proveedor, id: id.to_owned() })
    }

    /// Desde el enlace que copia el docente del navegador o del botón
    /// "Compartir". Acepta las formas comunes y rechaza todo lo demás.
    pub fn desde_enlace(enlace: &str) -> Resultado<Self> {
        let e = enlace.trim();
        if e.starts_with('<') || e.to_ascii_lowercase().contains("iframe") {
            return Err(ErrorDominio::validacion("pega el enlace del video, no el código para insertar (<iframe>)"));
        }
        if e.len() > 300 || e.chars().any(|c| c.is_whitespace() || c.is_control()) {
            return Err(ErrorDominio::validacion(MENSAJE_ENLACE));
        }
        let sin_esquema = e.strip_prefix("https://").or_else(|| e.strip_prefix("http://")).unwrap_or(e);
        let (anfitrion, resto) = sin_esquema.split_once('/').unwrap_or((sin_esquema, ""));
        let anfitrion = anfitrion.to_ascii_lowercase();
        let (ruta, consulta) = resto.split_once('?').unwrap_or((resto, ""));
        let ruta = ruta.split('#').next().unwrap_or_default();
        let segmentos: Vec<&str> = ruta.split('/').filter(|s| !s.is_empty()).collect();

        let yt = |id: &str| id_youtube_valido(id).then(|| Self { proveedor: ProveedorVideo::YouTube, id: id.to_owned() });
        let vm = |id: &str| id_vimeo_valido(id).then(|| Self { proveedor: ProveedorVideo::Vimeo, id: id.to_owned() });

        let video = match (anfitrion.as_str(), segmentos.as_slice()) {
            ("youtu.be", [id, ..]) => yt(id),
            ("youtube.com" | "www.youtube.com" | "m.youtube.com" | "youtube-nocookie.com" | "www.youtube-nocookie.com", ["watch"]) => {
                consulta.split(['&', '#']).find_map(|par| par.strip_prefix("v=")).and_then(yt)
            }
            (
                "youtube.com" | "www.youtube.com" | "m.youtube.com" | "youtube-nocookie.com" | "www.youtube-nocookie.com",
                ["embed" | "shorts" | "live" | "v", id, ..],
            ) => yt(id),
            ("vimeo.com" | "www.vimeo.com", [id, ..]) => vm(id),
            ("player.vimeo.com", ["video", id, ..]) => vm(id),
            _ => None,
        };
        video.ok_or_else(|| ErrorDominio::validacion(MENSAJE_ENLACE))
    }

    pub fn proveedor(&self) -> ProveedorVideo {
        self.proveedor
    }

    pub fn id(&self) -> &str {
        &self.id
    }
}

impl fmt::Display for VideoExterno {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}:{}", self.proveedor.como_texto(), self.id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(enlace: &str) -> String {
        VideoExterno::desde_enlace(enlace).unwrap().to_string()
    }

    #[test]
    fn enlaces_de_youtube() {
        for e in [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://youtube.com/watch?feature=share&v=dQw4w9WgXcQ&t=42s",
            "https://m.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://youtu.be/dQw4w9WgXcQ?si=abc",
            "youtu.be/dQw4w9WgXcQ",
            "https://www.youtube.com/embed/dQw4w9WgXcQ",
            "https://www.youtube.com/shorts/dQw4w9WgXcQ",
            "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
            "  https://WWW.YOUTUBE.COM/watch?v=dQw4w9WgXcQ  ",
        ] {
            assert_eq!(ok(e), "youtube:dQw4w9WgXcQ", "{e}");
        }
    }

    #[test]
    fn enlaces_de_vimeo() {
        assert_eq!(ok("https://vimeo.com/76979871"), "vimeo:76979871");
        assert_eq!(ok("https://player.vimeo.com/video/76979871?h=abc"), "vimeo:76979871");
    }

    #[test]
    fn lo_demas_se_rechaza() {
        for e in [
            "<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ\"></iframe>",
            "https://evil.example/watch?v=dQw4w9WgXcQ",
            "https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ",
            "https://www.youtube.com/watch?v=corto",
            "https://www.youtube.com/watch?v=dQw4w9WgXc<",
            "https://vimeo.com/canal/abc",
            "javascript:alert(1)",
            "https://www.youtube.com/embed/dQw4w9WgXcQ onload=x",
            "",
        ] {
            assert!(VideoExterno::desde_enlace(e).is_err(), "{e}");
        }
    }

    #[test]
    fn desde_partes_revalida() {
        assert!(VideoExterno::desde_partes("youtube", "dQw4w9WgXcQ").is_ok());
        assert!(VideoExterno::desde_partes("youtube", "../../x").is_err());
        assert!(VideoExterno::desde_partes("dailymotion", "x7tgad0").is_err());
    }
}
