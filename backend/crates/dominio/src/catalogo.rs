//! Catálogo: cursos, módulos y lecciones.

use std::str::FromStr;

use crate::ids::{CategoriaId, CursoId, EvaluacionId, LeccionId, ModuloId};
use crate::{ErrorDominio, ReglaIncumplida, Resultado};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EstadoCurso {
    Borrador,
    Publicado,
    Archivado,
}

impl EstadoCurso {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Borrador => "borrador",
            Self::Publicado => "publicado",
            Self::Archivado => "archivado",
        }
    }
}

impl FromStr for EstadoCurso {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "borrador" => Ok(Self::Borrador),
            "publicado" => Ok(Self::Publicado),
            "archivado" => Ok(Self::Archivado),
            _ => Err(ErrorDominio::validacion("estado de curso desconocido")),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TipoLeccion {
    Video,
    Texto,
    Archivo,
}

impl TipoLeccion {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Video => "video",
            Self::Texto => "texto",
            Self::Archivo => "archivo",
        }
    }
}

impl FromStr for TipoLeccion {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "video" => Ok(Self::Video),
            "texto" => Ok(Self::Texto),
            "archivo" => Ok(Self::Archivo),
            _ => Err(ErrorDominio::validacion("tipo de lección desconocido")),
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct ResumenCurso {
    pub id: CursoId,
    pub titulo: String,
    pub descripcion: String,
    pub categoria: Option<String>,
    pub estado: EstadoCurso,
    pub equipo: EquipoCurso,
}

/// Quién dicta el curso: solo nombres (el catálogo es público).
#[derive(Debug, Clone, PartialEq, Default)]
pub struct EquipoCurso {
    pub autor: Option<String>,
    pub docentes: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Leccion {
    pub id: LeccionId,
    pub titulo: String,
    pub tipo: TipoLeccion,
    pub duracion_min: Option<u16>,
    pub orden: i16,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Modulo {
    pub id: ModuloId,
    pub titulo: String,
    pub orden: i16,
    pub lecciones: Vec<Leccion>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EstructuraCurso {
    pub curso: ResumenCurso,
    pub modulos: Vec<Modulo>,
}

impl EstructuraCurso {
    pub fn total_lecciones(&self) -> u32 {
        self.modulos.iter().map(|m| m.lecciones.len() as u32).sum()
    }

    pub fn duracion_total_min(&self) -> u32 {
        self.modulos.iter().flat_map(|m| &m.lecciones).filter_map(|l| l.duracion_min).map(u32::from).sum()
    }

    /// Regla: un curso sin lecciones no se publica.
    pub fn validar_publicable(&self) -> Resultado<()> {
        if self.total_lecciones() == 0 {
            Err(ErrorDominio::Regla(ReglaIncumplida::CursoSinLecciones))
        } else {
            Ok(())
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct EvaluacionResumen {
    pub id: EvaluacionId,
    pub titulo: String,
    pub es_final: bool,
    pub modulo_id: Option<ModuloId>,
}

/// Datos para crear un curso. Las validaciones replican los CHECK de la
/// base: así el usuario recibe un mensaje claro ANTES de ir a la red.
#[derive(Debug, Clone, PartialEq)]
pub struct NuevoCurso {
    pub titulo: String,
    pub descripcion: String,
    pub categoria_id: Option<CategoriaId>,
}

impl NuevoCurso {
    pub fn parse(titulo: &str, descripcion: &str, categoria_id: Option<CategoriaId>) -> Resultado<Self> {
        let titulo = titulo.trim().to_owned();
        let descripcion = descripcion.trim().to_owned();
        if !(3..=120).contains(&titulo.chars().count()) {
            return Err(ErrorDominio::validacion("el título debe tener entre 3 y 120 caracteres"));
        }
        if descripcion.chars().count() > 2000 {
            return Err(ErrorDominio::validacion("la descripción admite hasta 2000 caracteres"));
        }
        Ok(Self { titulo, descripcion, categoria_id })
    }
}

/// Texto de búsqueda del catálogo, limpio y acotado.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TerminoBusqueda(String);

impl TerminoBusqueda {
    pub fn parse(texto: Option<&str>) -> Option<Self> {
        let limpio: String =
            texto?.chars().filter(|c| c.is_alphanumeric() || c.is_whitespace() || "-áéíóúñü".contains(*c)).take(80).collect();
        let limpio = limpio.split_whitespace().collect::<Vec<_>>().join(" ");
        (!limpio.is_empty()).then_some(TerminoBusqueda(limpio))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use uuid::Uuid;

    fn leccion(min: Option<u16>) -> Leccion {
        Leccion { id: LeccionId(Uuid::new_v4()), titulo: "L".into(), tipo: TipoLeccion::Texto, duracion_min: min, orden: 1 }
    }

    fn estructura(lecciones_por_modulo: &[usize]) -> EstructuraCurso {
        EstructuraCurso {
            curso: ResumenCurso {
                id: CursoId(Uuid::new_v4()),
                titulo: "Física".into(),
                descripcion: String::new(),
                categoria: None,
                estado: EstadoCurso::Borrador,
                equipo: EquipoCurso::default(),
            },
            modulos: lecciones_por_modulo
                .iter()
                .enumerate()
                .map(|(i, n)| Modulo {
                    id: ModuloId(Uuid::new_v4()),
                    titulo: format!("M{i}"),
                    orden: i as i16 + 1,
                    lecciones: (0..*n).map(|_| leccion(Some(10))).collect(),
                })
                .collect(),
        }
    }

    #[test]
    fn totales() {
        let e = estructura(&[2, 3]);
        assert_eq!(e.total_lecciones(), 5);
        assert_eq!(e.duracion_total_min(), 50);
    }

    #[test]
    fn no_se_publica_vacio() {
        assert_eq!(estructura(&[0, 0]).validar_publicable(), Err(ErrorDominio::Regla(ReglaIncumplida::CursoSinLecciones)));
        assert!(estructura(&[1]).validar_publicable().is_ok());
    }

    #[test]
    fn nuevo_curso_valida_titulo() {
        assert!(NuevoCurso::parse("  ", "", None).is_err());
        assert_eq!(NuevoCurso::parse("  Óptica ", "", None).unwrap().titulo, "Óptica");
    }

    #[test]
    fn busqueda_se_limpia() {
        assert_eq!(TerminoBusqueda::parse(Some("  caída   libre;-- ")).unwrap().as_str(), "caída libre--");
        assert_eq!(TerminoBusqueda::parse(Some("  ")), None);
        assert_eq!(TerminoBusqueda::parse(None), None);
    }
}
