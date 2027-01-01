//! Acceso a la academia por CORREO AUTORIZADO.
//!
//! Regla de negocio: la persona paga, la academia registra su correo en
//! /cartec-dashboard con un plan, y recién ahí esa persona puede crear su
//! cuenta con ese correo y entrar, mientras su periodo esté vigente y no
//! la hayan revocado. Quien hace cumplir la regla es la base (RLS); aquí
//! están los tipos y las validaciones de entrada.

use std::fmt;

use crate::ids::{AutorizadoId, PlanId};
use crate::{ErrorDominio, Resultado};

/// Fecha de calendario "AAAA-MM-DD" (como la guarda Postgres). No usamos
/// una librería de fechas: solo validamos, comparamos y mostramos.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct Fecha(String);

impl Fecha {
    pub fn parse(texto: &str) -> Resultado<Self> {
        let t = texto.trim();
        let b = t.as_bytes();
        let forma =
            b.len() == 10 && b[4] == b'-' && b[7] == b'-' && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit());
        let invalida = || ErrorDominio::validacion("la fecha debe tener la forma AAAA-MM-DD");
        if !forma {
            return Err(invalida());
        }
        let (anio, mes, dia): (u32, u32, u32) = (t[0..4].parse().unwrap_or(0), t[5..7].parse().unwrap_or(0), t[8..10].parse().unwrap_or(0));
        let bisiesto = (anio % 4 == 0 && anio % 100 != 0) || anio % 400 == 0;
        let dias_mes = match mes {
            1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
            4 | 6 | 9 | 11 => 30,
            2 if bisiesto => 29,
            2 => 28,
            _ => 0,
        };
        if !(2000..=2100).contains(&anio) || dia == 0 || dia > dias_mes {
            return Err(invalida());
        }
        Ok(Fecha(t.to_owned()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }

    /// 31/01/2027, como se escribe en Perú.
    pub fn para_mostrar(&self) -> String {
        format!("{}/{}/{}", &self.0[8..10], &self.0[5..7], &self.0[0..4])
    }
}

impl fmt::Display for Fecha {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

/// Lo que la base responde cuando alguien ingresa.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EstadoAcceso {
    /// Puede entrar. `vence` = hasta cuándo (None si es docente/admin).
    Activo {
        vence: Option<Fecha>,
    },
    /// Su correo no está autorizado (o no está verificado).
    NoAutorizado,
    Revocado {
        motivo: Option<String>,
    },
    Vencida {
        vence: Option<Fecha>,
    },
}

/// El error de "este correo no tiene acceso", al crear cuenta o al entrar.
pub fn error_no_autorizado() -> ErrorDominio {
    ErrorDominio::AccesoRestringido {
        codigo: "ACCESO_NO_AUTORIZADO",
        mensaje: "Ese correo no tiene acceso al aula. Si ya pagaste, pide a la academia que registre este correo y vuelve a intentarlo."
            .to_owned(),
    }
}

impl EstadoAcceso {
    pub fn desde(estado: &str, vence: Option<Fecha>, motivo: Option<String>) -> Resultado<Self> {
        Ok(match estado {
            "activo" => Self::Activo { vence },
            "no_autorizado" => Self::NoAutorizado,
            "revocado" => Self::Revocado { motivo },
            "vencida" => Self::Vencida { vence },
            otro => return Err(ErrorDominio::NoDisponible(format!("estado de acceso desconocido: {otro}"))),
        })
    }

    /// El error que ve la persona cuando NO puede entrar. Mensajes claros,
    /// que dicen qué pasa y qué hacer.
    pub fn como_error(&self) -> Option<ErrorDominio> {
        let (codigo, mensaje) = match self {
            Self::Activo { .. } => return None,
            Self::NoAutorizado => return Some(error_no_autorizado()),
            Self::Revocado { motivo } => (
                "ACCESO_REVOCADO",
                match motivo {
                    Some(m) => format!("La academia desactivó tu acceso. Motivo: {m}. Si crees que es un error, comunícate con ellos."),
                    None => "La academia desactivó tu acceso. Si crees que es un error, comunícate con ellos.".to_owned(),
                },
            ),
            Self::Vencida { vence } => (
                "SUSCRIPCION_VENCIDA",
                match vence {
                    Some(f) => format!("Tu acceso venció el {}. Renueva tu pago con la academia para volver a entrar.", f.para_mostrar()),
                    None => "Tu acceso no está activo. Comunícate con la academia para renovarlo.".to_owned(),
                },
            ),
        };
        Some(ErrorDominio::AccesoRestringido { codigo, mensaje })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MetodoPago {
    Efectivo,
    Transferencia,
    Yape,
    Plin,
    Tarjeta,
    Otro,
}

impl MetodoPago {
    pub fn parse(texto: &str) -> Resultado<Self> {
        Ok(match texto.trim() {
            "efectivo" => Self::Efectivo,
            "transferencia" => Self::Transferencia,
            "yape" => Self::Yape,
            "plin" => Self::Plin,
            "tarjeta" => Self::Tarjeta,
            "otro" => Self::Otro,
            _ => return Err(ErrorDominio::validacion("método de pago no válido")),
        })
    }

    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Efectivo => "efectivo",
            Self::Transferencia => "transferencia",
            Self::Yape => "yape",
            Self::Plin => "plin",
            Self::Tarjeta => "tarjeta",
            Self::Otro => "otro",
        }
    }
}

const MAX_CENTIMOS: i64 = 100_000_000; // S/ 1 000 000

fn centimos(valor: i64) -> Resultado<i64> {
    if (0..=MAX_CENTIMOS).contains(&valor) {
        Ok(valor)
    } else {
        Err(ErrorDominio::validacion("el monto está fuera de rango"))
    }
}

/// Pago registrado a mano (efectivo, Yape...). Sin monto = precio del plan.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PagoManual {
    pub monto_centimos: Option<i64>,
    pub metodo: MetodoPago,
    pub referencia: Option<String>,
}

impl PagoManual {
    pub fn nuevo(monto_centimos: Option<i64>, metodo: &str, referencia: Option<&str>) -> Resultado<Self> {
        let referencia = referencia.map(str::trim).filter(|r| !r.is_empty()).map(str::to_owned);
        if referencia.as_ref().is_some_and(|r| r.chars().count() > 120 || r.chars().any(char::is_control)) {
            return Err(ErrorDominio::validacion("la referencia del pago es muy larga"));
        }
        Ok(Self { monto_centimos: monto_centimos.map(centimos).transpose()?, metodo: MetodoPago::parse(metodo)?, referencia })
    }
}

/// Un periodo de acceso que se da al aceptar o al renovar.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Periodo {
    pub plan: PlanId,
    /// None = hoy (o al día siguiente de lo que ya tiene pagado).
    pub inicio: Option<Fecha>,
    pub pago: Option<PagoManual>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PeriodoDado {
    pub inicio: Fecha,
    pub vence: Fecha,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Plan {
    pub id: PlanId,
    pub nombre: String,
    pub duracion_dias: u32,
    pub precio_centimos: i64,
    pub moneda: String,
    pub activo: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NuevoPlan {
    pub nombre: String,
    pub duracion_dias: u32,
    pub precio_centimos: i64,
}

impl NuevoPlan {
    pub fn validar(nombre: &str, duracion_dias: u32, precio_centimos: i64) -> Resultado<Self> {
        let nombre = nombre.split_whitespace().collect::<Vec<_>>().join(" ");
        if !(2..=60).contains(&nombre.chars().count()) {
            return Err(ErrorDominio::validacion("el nombre del plan debe tener entre 2 y 60 caracteres"));
        }
        if !(1..=1825).contains(&duracion_dias) {
            return Err(ErrorDominio::validacion("la duración debe estar entre 1 y 1825 días"));
        }
        Ok(Self { nombre, duracion_dias, precio_centimos: centimos(precio_centimos)? })
    }
}

/// Una fila del dashboard: el correo autorizado y su último periodo.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Autorizado {
    pub id: AutorizadoId,
    /// Código de estudiante (CAR-2027-0001): lo pone la base y no cambia.
    pub codigo: String,
    pub email: String,
    pub nombre: String,
    /// ¿Ya creó su cuenta y entró con ese correo?
    pub cuenta_creada: bool,
    pub plan: Option<String>,
    pub inicio: Option<Fecha>,
    pub vence: Option<Fecha>,
    /// vigente | por_vencer | programado | vencido | revocado | sin_periodo
    pub estado: String,
    pub dias_restantes: Option<i32>,
    pub motivo_revocacion: Option<String>,
}

/// Un pago del historial.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PagoRegistrado {
    pub id: uuid::Uuid,
    pub autorizado: AutorizadoId,
    pub email: String,
    pub nombre: String,
    pub plan: String,
    pub monto_centimos: i64,
    pub moneda: String,
    pub metodo: String,
    pub referencia: Option<String>,
    pub pagado_en: String,
    pub inicio: Fecha,
    pub vence: Fecha,
    pub registrado_por: Option<String>,
}

/// Motivo (de revocar): opcional, corto, sin caracteres de control.
pub fn motivo_corto(texto: Option<&str>) -> Resultado<Option<String>> {
    let m = texto.map(|t| t.split_whitespace().collect::<Vec<_>>().join(" ")).filter(|t| !t.is_empty());
    if m.as_ref().is_some_and(|t| t.chars().count() > 300) {
        return Err(ErrorDominio::validacion("el motivo es muy largo (máximo 300 caracteres)"));
    }
    Ok(m)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fechas() {
        assert_eq!(Fecha::parse("2027-01-31").unwrap().para_mostrar(), "31/01/2027");
        assert!(Fecha::parse("2028-02-29").is_ok());
        for mala in ["2027-02-29", "2027-13-01", "2027-1-01", "27-01-01", "2027-01-00", "hoy"] {
            assert!(Fecha::parse(mala).is_err(), "{mala}");
        }
    }

    #[test]
    fn estados_que_no_dejan_entrar_tienen_mensaje_claro() {
        assert!(EstadoAcceso::Activo { vence: None }.como_error().is_none());
        let ErrorDominio::AccesoRestringido { codigo, mensaje } = EstadoAcceso::NoAutorizado.como_error().unwrap() else { panic!() };
        assert_eq!(codigo, "ACCESO_NO_AUTORIZADO");
        assert!(mensaje.contains("registre este correo"));
        let e = EstadoAcceso::Vencida { vence: Some(Fecha::parse("2027-03-05").unwrap()) }.como_error().unwrap();
        assert!(
            matches!(e, ErrorDominio::AccesoRestringido { codigo: "SUSCRIPCION_VENCIDA", ref mensaje } if mensaje.contains("05/03/2027"))
        );
        let e = EstadoAcceso::Revocado { motivo: Some("Falta el pago".into()) }.como_error().unwrap();
        assert!(matches!(e, ErrorDominio::AccesoRestringido { ref mensaje, .. } if mensaje.contains("Falta el pago")));
    }

    #[test]
    fn pagos_y_planes_se_validan() {
        assert!(PagoManual::nuevo(Some(5000), "yape", Some(" op 1 ")).unwrap().referencia.as_deref() == Some("op 1"));
        assert!(PagoManual::nuevo(Some(-1), "yape", None).is_err());
        assert!(PagoManual::nuevo(None, "bitcoin", None).is_err());
        assert!(NuevoPlan::validar("  Mensual  ", 30, 5000).unwrap().nombre == "Mensual");
        assert!(NuevoPlan::validar("M", 30, 0).is_err());
        assert!(NuevoPlan::validar("Anual", 0, 0).is_err());
        assert_eq!(motivo_corto(Some("   ")).unwrap(), None);
    }
}

/// Perfil de un alumno para el dashboard: quién es, sus periodos, sus
/// cursos con avance y cuánto usa los materiales.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PerfilAlumno {
    pub id: AutorizadoId,
    pub codigo: String,
    pub email: String,
    pub nombre: String,
    pub cuenta_creada: bool,
    pub alta: String,
    pub revocado_en: Option<String>,
    pub motivo_revocacion: Option<String>,
    pub periodos: Vec<PeriodoPerfil>,
    pub cursos: Vec<CursoPerfil>,
    pub aperturas_30_dias: u64,
    pub ultima_apertura: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PeriodoPerfil {
    pub plan: String,
    pub inicio: String,
    pub vence: String,
    pub cancelada: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CursoPerfil {
    pub curso_id: String,
    pub titulo: String,
    pub inscrito_en: String,
    pub lecciones: u64,
    pub completadas: u64,
    pub certificado: Option<String>,
}
