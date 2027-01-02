//! Adaptador de Amplify: implementa los puertos de `aplicacion` usando
//! el backend de Amplify por HTTPS.
//!
//! * Auth (Better Auth administrado):  /auth/sign-up/email, /auth/sign-in/email,
//!   /auth/token, /auth/sign-out
//! * Data API (compatible con PostgREST): /rest/<tabla>, /rest/rpc/<función>
//!
//! Toda consulta de datos lleva el token DEL USUARIO, así que la base
//! aplica la seguridad por fila (RLS). Este adaptador nunca usa acceso
//! total (service_role): si mañana hay un bug aquí, la base sigue
//! protegiendo los datos (defensa en profundidad).

mod acceso;
mod auth;
mod cliente;
mod cuenta;
mod cursos;
mod datos;
mod ejercicios;
mod errores;
mod gestion;
mod materiales;
mod matricula;
mod notificador;
mod pedidos;

pub use cliente::{ClienteAmplify, ConfigAmplify};
pub use notificador::NotificadorRegistro;
