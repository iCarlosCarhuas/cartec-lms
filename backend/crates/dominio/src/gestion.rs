//! Gestión: lo que hacen docentes (armar cursos, ver notas) y admins
//! (miembros y roles). Cada "Nuevo..." valida lo mismo que los CHECK de
//! la base, para dar un mensaje claro antes de ir a la red. La base
//! vuelve a validar: el dominio ayuda al usuario, la base protege los datos.

use std::fmt;
use std::str::FromStr;

use crate::catalogo::{EstadoCurso, TipoLeccion};
use crate::ids::{CursoId, ModuloId, TenantId};
use crate::{ErrorDominio, Resultado};

// ----------------------------------------------------------------------
// Roles y miembros
// ----------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Rol {
    Alumno,
    Docente,
    Admin,
}

impl Rol {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Alumno => "alumno",
            Self::Docente => "docente",
            Self::Admin => "admin",
        }
    }
}

impl FromStr for Rol {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim() {
            "alumno" => Ok(Self::Alumno),
            "docente" => Ok(Self::Docente),
            "admin" => Ok(Self::Admin),
            _ => Err(ErrorDominio::validacion("rol desconocido (usa alumno, docente o admin)")),
        }
    }
}

/// Convierte la lista de textos de la base en roles, ignorando roles
/// que esta versión no conoce (así un rol nuevo en la base no rompe la API).
pub fn roles_desde(textos: &[String]) -> Vec<Rol> {
    let mut roles: Vec<Rol> = textos.iter().filter_map(|t| t.parse().ok()).collect();
    roles.sort();
    roles.dedup();
    roles
}

/// Id de usuario de Amplify Auth (texto). Se acota para que nunca llegue
/// a la base algo raro desde la URL.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct UsuarioId(String);

impl UsuarioId {
    pub fn parse(s: &str) -> Resultado<Self> {
        let s = s.trim();
        let valido = (1..=128).contains(&s.len()) && s.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_');
        if valido {
            Ok(Self(s.to_owned()))
        } else {
            Err(ErrorDominio::validacion("id de usuario inválido"))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl fmt::Display for UsuarioId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

/// Quién soy en una institución. La app lo usa para armar su menú; los
/// permisos reales los decide la base en cada petición.
#[derive(Debug, Clone, PartialEq)]
pub struct MiContexto {
    pub tenant: TenantId,
    pub institucion: String,
    pub nombre: Option<String>,
    pub roles: Vec<Rol>,
}

impl MiContexto {
    pub fn tiene(&self, rol: Rol) -> bool {
        self.roles.contains(&rol)
    }

    /// Un admin también puede gestionar cursos (la RLS se lo permite).
    pub fn puede_ensenar(&self) -> bool {
        self.tiene(Rol::Docente) || self.tiene(Rol::Admin)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Miembro {
    pub usuario: UsuarioId,
    pub nombre: String,
    pub roles: Vec<Rol>,
    pub desde: String,
}

// ----------------------------------------------------------------------
// Cursos que gestiono y notas
// ----------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq)]
pub struct CursoGestionado {
    pub id: CursoId,
    pub titulo: String,
    pub descripcion: String,
    pub estado: EstadoCurso,
    pub categoria: Option<String>,
    pub modulos: u32,
    pub lecciones: u32,
    pub evaluaciones: u32,
    pub inscritos: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct NotaAlumno {
    pub alumno: String,
    pub nombre: String,
    pub completadas: u32,
    pub total: u32,
    pub intentos: u32,
    pub mejor_nota: Option<f64>,
    pub aprobado: bool,
    pub certificado: Option<String>,
}

impl NotaAlumno {
    pub fn porcentaje_avance(&self) -> u8 {
        if self.total == 0 {
            0
        } else {
            ((self.completadas.min(self.total) as f64 / self.total as f64) * 100.0).round() as u8
        }
    }
}

// ----------------------------------------------------------------------
// Crear módulos, lecciones y evaluaciones
// ----------------------------------------------------------------------

fn texto_entre(texto: &str, min: usize, max: usize, que: &str) -> Resultado<String> {
    let t = texto.trim();
    let n = t.chars().count();
    if (min..=max).contains(&n) {
        Ok(t.to_owned())
    } else {
        Err(ErrorDominio::validacion(format!("{que} debe tener entre {min} y {max} caracteres")))
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct NuevoModulo {
    pub titulo: String,
}

impl NuevoModulo {
    pub fn parse(titulo: &str) -> Resultado<Self> {
        Ok(Self { titulo: texto_entre(titulo, 2, 120, "el título del módulo")? })
    }
}

/// Dominios de video permitidos: los mismos del CHECK de la base. Un
/// docente no puede incrustar una página cualquiera (OWASP A03/A10).
const PREFIJOS_VIDEO: [&str; 3] = ["https://www.youtube.com/embed/", "https://youtu.be/", "https://player.vimeo.com/video/"];

pub fn url_video_valida(url: &str) -> bool {
    PREFIJOS_VIDEO.iter().any(|p| {
        url.strip_prefix(p).is_some_and(|resto| {
            (1..=200).contains(&resto.len()) && resto.chars().all(|c| c.is_ascii_alphanumeric() || "_?=&/-".contains(c))
        })
    })
}

/// Convierte un enlace común de YouTube ("watch?v=") al formato embebible.
/// Así el docente puede pegar el enlace que copia del navegador.
pub fn normalizar_url_video(url: &str) -> String {
    let u = url.trim();
    if let Some(resto) = u.strip_prefix("https://www.youtube.com/watch?v=").or_else(|| u.strip_prefix("https://youtube.com/watch?v=")) {
        let id: String = resto.chars().take_while(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-').collect();
        return format!("https://www.youtube.com/embed/{id}");
    }
    if let Some(resto) = u.strip_prefix("https://vimeo.com/") {
        let id: String = resto.chars().take_while(char::is_ascii_digit).collect();
        if !id.is_empty() {
            return format!("https://player.vimeo.com/video/{id}");
        }
    }
    u.to_owned()
}

#[derive(Debug, Clone, PartialEq)]
pub struct NuevaLeccion {
    pub titulo: String,
    pub tipo: TipoLeccion,
    pub duracion_min: Option<u16>,
    pub cuerpo: String,
    pub url_video: Option<String>,
}

impl NuevaLeccion {
    pub fn parse(titulo: &str, tipo: &str, duracion_min: Option<u16>, cuerpo: &str, url_video: Option<&str>) -> Resultado<Self> {
        let titulo = texto_entre(titulo, 2, 160, "el título de la lección")?;
        let tipo: TipoLeccion = tipo.parse()?;
        if tipo == TipoLeccion::Archivo {
            return Err(ErrorDominio::validacion("subir archivos todavía no está disponible; usa texto o video"));
        }
        if let Some(d) = duracion_min {
            if !(1..=600).contains(&d) {
                return Err(ErrorDominio::validacion("la duración va de 1 a 600 minutos"));
            }
        }
        if cuerpo.chars().count() > 100_000 {
            return Err(ErrorDominio::validacion("el contenido admite hasta 100 000 caracteres"));
        }
        let url_video = url_video.map(normalizar_url_video).filter(|u| !u.is_empty());
        match (&url_video, tipo) {
            (Some(u), _) if !url_video_valida(u) => {
                return Err(ErrorDominio::validacion("el video debe ser un enlace de YouTube o Vimeo"));
            }
            (None, TipoLeccion::Video) => return Err(ErrorDominio::validacion("una lección de video necesita su enlace")),
            _ => {}
        }
        if tipo == TipoLeccion::Texto && cuerpo.trim().is_empty() {
            return Err(ErrorDominio::validacion("una lección de texto necesita contenido"));
        }
        Ok(Self { titulo, tipo, duracion_min, cuerpo: cuerpo.to_owned(), url_video })
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct NuevaOpcion {
    pub texto: String,
    pub correcta: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct NuevaPregunta {
    pub enunciado: String,
    pub puntaje: f64,
    pub opciones: Vec<NuevaOpcion>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct NuevaEvaluacion {
    pub titulo: String,
    pub modulo: Option<ModuloId>,
    pub nota_aprobacion: f64,
    pub max_intentos: u8,
    pub preguntas: Vec<NuevaPregunta>,
}

/// Forma "cruda" que llega del cliente, antes de validar.
pub struct PreguntaCruda {
    pub enunciado: String,
    pub puntaje: Option<f64>,
    pub opciones: Vec<(String, bool)>,
}

impl NuevaEvaluacion {
    pub fn parse(
        titulo: &str,
        modulo: Option<ModuloId>,
        nota_aprobacion: f64,
        max_intentos: u8,
        preguntas: Vec<PreguntaCruda>,
    ) -> Resultado<Self> {
        let titulo = texto_entre(titulo, 3, 160, "el título de la evaluación")?;
        if !(0.0..=100.0).contains(&nota_aprobacion) {
            return Err(ErrorDominio::validacion("la nota de aprobación va de 0 a 100"));
        }
        if !(1..=20).contains(&max_intentos) {
            return Err(ErrorDominio::validacion("los intentos van de 1 a 20"));
        }
        if !(1..=100).contains(&preguntas.len()) {
            return Err(ErrorDominio::validacion("una evaluación lleva entre 1 y 100 preguntas"));
        }
        let preguntas = preguntas
            .into_iter()
            .enumerate()
            .map(|(i, p)| {
                let n = i + 1;
                let enunciado = texto_entre(&p.enunciado, 3, 4000, &format!("el enunciado de la pregunta {n}"))?;
                let puntaje = p.puntaje.unwrap_or(1.0);
                if !(puntaje > 0.0 && puntaje <= 1000.0) {
                    return Err(ErrorDominio::validacion(format!("el puntaje de la pregunta {n} debe ser mayor que 0")));
                }
                if !(2..=8).contains(&p.opciones.len()) {
                    return Err(ErrorDominio::validacion(format!("la pregunta {n} lleva entre 2 y 8 opciones")));
                }
                if !p.opciones.iter().any(|(_, c)| *c) {
                    return Err(ErrorDominio::validacion(format!("marca al menos una opción correcta en la pregunta {n}")));
                }
                let opciones = p
                    .opciones
                    .into_iter()
                    .map(|(t, correcta)| {
                        Ok(NuevaOpcion { texto: texto_entre(&t, 1, 1000, &format!("cada opción de la pregunta {n}"))?, correcta })
                    })
                    .collect::<Resultado<_>>()?;
                Ok(NuevaPregunta { enunciado, puntaje, opciones })
            })
            .collect::<Resultado<_>>()?;
        Ok(Self { titulo, modulo, nota_aprobacion, max_intentos, preguntas })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roles_se_leen_y_ordenan() {
        let r = roles_desde(&["docente".into(), "alumno".into(), "raro".into(), "docente".into()]);
        assert_eq!(r, vec![Rol::Alumno, Rol::Docente]);
        assert!("superusuario".parse::<Rol>().is_err());
    }

    #[test]
    fn usuario_id_acotado() {
        assert!(UsuarioId::parse("abc_123-X").is_ok());
        assert!(UsuarioId::parse("a/b").is_err());
        assert!(UsuarioId::parse("").is_err());
        assert!(UsuarioId::parse(&"a".repeat(129)).is_err());
    }

    #[test]
    fn videos_permitidos_y_normalizados() {
        assert!(url_video_valida("https://www.youtube.com/embed/abc_12-3"));
        assert!(!url_video_valida("https://evil.example/embed/abc"));
        assert!(!url_video_valida("https://www.youtube.com/embed/<script>"));
        assert_eq!(normalizar_url_video("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10"), "https://www.youtube.com/embed/dQw4w9WgXcQ");
        assert_eq!(normalizar_url_video("https://vimeo.com/76979871"), "https://player.vimeo.com/video/76979871");
    }

    #[test]
    fn leccion_valida_segun_tipo() {
        assert!(NuevaLeccion::parse("Intro", "video", Some(5), "", None).is_err());
        assert!(NuevaLeccion::parse("Intro", "texto", None, "  ", None).is_err());
        assert!(NuevaLeccion::parse("Intro", "archivo", None, "x", None).is_err());
        let l = NuevaLeccion::parse(" Intro ", "video", Some(5), "", Some("https://youtube.com/watch?v=abc")).unwrap();
        assert_eq!(l.url_video.as_deref(), Some("https://www.youtube.com/embed/abc"));
        assert_eq!(l.titulo, "Intro");
    }

    fn pregunta(opciones: &[(&str, bool)]) -> PreguntaCruda {
        PreguntaCruda {
            enunciado: "¿Cuánto es 2 + 2?".into(),
            puntaje: None,
            opciones: opciones.iter().map(|(t, c)| (t.to_string(), *c)).collect(),
        }
    }

    #[test]
    fn evaluacion_valida_preguntas() {
        assert!(NuevaEvaluacion::parse("Examen", None, 60.0, 3, vec![]).is_err());
        assert!(NuevaEvaluacion::parse("Examen", None, 60.0, 3, vec![pregunta(&[("4", false), ("5", false)])]).is_err());
        assert!(NuevaEvaluacion::parse("Examen", None, 60.0, 3, vec![pregunta(&[("4", true)])]).is_err());
        assert!(NuevaEvaluacion::parse("Examen", None, 120.0, 3, vec![pregunta(&[("4", true), ("5", false)])]).is_err());
        let e = NuevaEvaluacion::parse("Examen", None, 60.0, 3, vec![pregunta(&[("4", true), ("5", false)])]).unwrap();
        assert_eq!(e.preguntas[0].puntaje, 1.0);
    }

    #[test]
    fn avance_en_porcentaje() {
        let n = NotaAlumno {
            alumno: "a".into(),
            nombre: "A".into(),
            completadas: 1,
            total: 3,
            intentos: 0,
            mejor_nota: None,
            aprobado: false,
            certificado: None,
        };
        assert_eq!(n.porcentaje_avance(), 33);
    }
}
