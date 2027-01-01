//! Aprendizaje: avance del alumno.

use crate::ids::{CursoId, InscripcionId, LeccionId};

/// Avance = lecciones completadas / lecciones del curso.
/// Misma fórmula que la vista public.v_avance (redondeo a 1 decimal).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Avance {
    pub completadas: u32,
    pub total: u32,
}

impl Avance {
    pub fn porcentaje(&self) -> f64 {
        if self.total == 0 {
            return 0.0;
        }
        let p = 100.0 * f64::from(self.completadas.min(self.total)) / f64::from(self.total);
        (p * 10.0).round() / 10.0
    }

    pub fn completo(&self) -> bool {
        self.total > 0 && self.completadas >= self.total
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct SiguienteLeccion {
    pub id: LeccionId,
    pub titulo: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct CursoEnProgreso {
    pub inscripcion_id: InscripcionId,
    pub curso_id: CursoId,
    pub titulo: String,
    pub avance: Avance,
    pub siguiente: Option<SiguienteLeccion>,
    pub ultima_actividad: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ContenidoLeccion {
    pub cuerpo: String,
    pub video: Option<crate::video::VideoExterno>,
    pub recurso_clave: Option<String>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn porcentaje_redondeado() {
        assert_eq!(Avance { completadas: 1, total: 3 }.porcentaje(), 33.3);
        assert_eq!(Avance { completadas: 1, total: 4 }.porcentaje(), 25.0);
        assert_eq!(Avance { completadas: 0, total: 0 }.porcentaje(), 0.0);
    }

    #[test]
    fn nunca_pasa_de_100() {
        assert_eq!(Avance { completadas: 9, total: 4 }.porcentaje(), 100.0);
        assert!(Avance { completadas: 4, total: 4 }.completo());
        assert!(!Avance { completadas: 0, total: 0 }.completo());
    }
}
