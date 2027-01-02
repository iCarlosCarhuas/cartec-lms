//! Capa de aplicación: casos de uso y PUERTOS.
//!
//! Un puerto es un trait que dice "necesito poder hacer esto" sin decir
//! cómo. El adaptador de Amplify los implementa hoy; mañana podría ser un
//! Postgres propio, Supabase o una base en memoria para pruebas, y estos
//! casos de uso no cambiarían ni una línea.

mod acceso;
pub mod casos_de_uso;
mod cuenta;
mod cursos;
mod ejercicios;
mod gestion;
mod materiales;
pub mod matricula;
mod pedidos;
pub mod puertos;

pub use acceso::PeriodoEntrada;
pub use casos_de_uso::{DetalleCurso, Lms};
pub use gestion::{PanelDocente, PreguntaEntrada};
pub use materiales::{pase_en_url, AlmacenNoConfigurado, EnlaceMaterial, VistaMaterial};
pub use puertos::Contexto;
