//! Identificadores con tipo propio. Un `CursoId` no se puede pasar donde
//! se espera un `LeccionId`: el compilador lo impide (evita bugs tontos).

use std::fmt;
use std::str::FromStr;
use uuid::Uuid;

use crate::ErrorDominio;

macro_rules! id {
    ($($nombre:ident),* $(,)?) => {$(
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
        pub struct $nombre(pub Uuid);

        impl fmt::Display for $nombre {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { self.0.fmt(f) }
        }

        impl FromStr for $nombre {
            type Err = ErrorDominio;
            fn from_str(s: &str) -> Result<Self, Self::Err> {
                Uuid::parse_str(s.trim())
                    .map($nombre)
                    .map_err(|_| ErrorDominio::validacion(concat!(stringify!($nombre), " no es un identificador válido")))
            }
        }

        impl From<Uuid> for $nombre {
            fn from(u: Uuid) -> Self { $nombre(u) }
        }
    )*};
}

id!(
    TenantId,
    CategoriaId,
    CursoId,
    ModuloId,
    LeccionId,
    InscripcionId,
    EvaluacionId,
    PreguntaId,
    OpcionId,
    IntentoId,
    MaterialId,
    PlanId,
    AutorizadoId,
);
