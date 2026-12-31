//! Reportes: cifras que salen de la vista materializada.

use crate::ids::CursoId;

#[derive(Debug, Clone, PartialEq)]
pub struct EstadisticasPublicas {
    pub cursos_activos: u64,
    pub alumnos: u64,
    pub certificados: u64,
    pub tasa_aprobacion: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct FilaReporte {
    pub curso_id: CursoId,
    pub titulo: String,
    pub estado: String,
    pub inscritos: u64,
    pub certificados: u64,
    pub avance_promedio: f64,
    pub intentos: u64,
    pub nota_promedio: f64,
    pub tasa_aprobacion: f64,
}
