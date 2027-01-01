//! Dominio del LMS: las reglas del negocio, sin saber nada de HTTP,
//! Amplify ni PostgreSQL. Todo lo que entra al sistema se convierte
//! primero en un "tipo con significado" (value object) que solo se puede
//! construir si es válido. Así un `Email` inválido no puede existir.

pub mod acceso;
pub mod aprendizaje;
pub mod catalogo;
pub mod certificado;
pub mod ejercicios;
pub mod errores;
pub mod evaluacion;
pub mod gestion;
pub mod identidad;
pub mod ids;
pub mod institucion;
pub mod materiales;
pub mod reportes;
pub mod video;

pub use errores::{ErrorDominio, ReglaIncumplida, Resultado};
