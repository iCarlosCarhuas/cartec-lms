//! Práctica y Refuerzo: un ejercicio con alternativas A–E, su clave y su
//! solución. Las variantes de un original se escriben a mano o las propone
//! una IA; las dos pasan por la misma validación antes de guardarse.

use crate::{ErrorDominio, Resultado};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Nivel {
    Basico,
    Intermedio,
    Avanzado,
}

impl Nivel {
    pub fn como_texto(self) -> &'static str {
        match self {
            Self::Basico => "basico",
            Self::Intermedio => "intermedio",
            Self::Avanzado => "avanzado",
        }
    }
}

impl std::str::FromStr for Nivel {
    type Err = ErrorDominio;
    fn from_str(s: &str) -> Resultado<Self> {
        match s.trim().to_lowercase().as_str() {
            "basico" | "básico" => Ok(Self::Basico),
            "intermedio" => Ok(Self::Intermedio),
            "avanzado" => Ok(Self::Avanzado),
            _ => Err(ErrorDominio::validacion("el nivel es básico, intermedio o avanzado")),
        }
    }
}

/// Un ejercicio listo para guardar: enunciado, cinco alternativas A–E
/// distintas, una clave y la solución paso a paso.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NuevoEjercicio {
    pub enunciado: String,
    pub nivel: Nivel,
    /// En orden A, B, C, D, E.
    pub opciones: [String; 5],
    pub clave: char,
    pub solucion: String,
}

impl NuevoEjercicio {
    pub fn parse(enunciado: &str, nivel: &str, opciones: &[String], clave: &str, solucion: &str) -> Resultado<Self> {
        let enunciado = enunciado.trim();
        if !(3..=4000).contains(&enunciado.chars().count()) {
            return Err(ErrorDominio::validacion("el enunciado debe tener entre 3 y 4000 caracteres"));
        }
        let opciones: Vec<String> = opciones.iter().map(|o| o.trim().to_owned()).collect();
        let Ok(opciones) = <[String; 5]>::try_from(opciones) else {
            return Err(ErrorDominio::validacion("van cinco alternativas, de la A a la E"));
        };
        if opciones.iter().any(|o| o.is_empty() || o.chars().count() > 1000) {
            return Err(ErrorDominio::validacion("cada alternativa debe tener texto (hasta 1000 caracteres)"));
        }
        let mut distintas: Vec<String> = opciones.iter().map(|o| o.to_lowercase()).collect();
        distintas.sort();
        distintas.dedup();
        if distintas.len() != 5 {
            return Err(ErrorDominio::validacion("las cinco alternativas deben ser distintas"));
        }
        let clave = match clave.trim().to_uppercase().as_str() {
            c @ ("A" | "B" | "C" | "D" | "E") => c.chars().next().unwrap_or('A'),
            _ => return Err(ErrorDominio::validacion("la clave es una letra de la A a la E")),
        };
        let solucion = solucion.trim();
        if !(3..=8000).contains(&solucion.chars().count()) {
            return Err(ErrorDominio::validacion("la solución debe tener entre 3 y 8000 caracteres"));
        }
        Ok(Self { enunciado: enunciado.to_owned(), nivel: nivel.parse()?, opciones, clave, solucion: solucion.to_owned() })
    }
}

/// Lo que el docente llena antes de generar (las preguntas previas del
/// método de la skill "disenador-de-ejercicios").
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PedidoVariantes {
    pub original: NuevoEjercicio,
    /// Grado o nivel del grupo, p. ej. "5to de secundaria".
    pub grado: String,
    pub cantidad: u8,
    /// Nivel de las variantes (None = el mismo del original).
    pub nivel: Option<Nivel>,
    pub con_figura: bool,
}

impl PedidoVariantes {
    pub fn validar(&self) -> Resultado<()> {
        if !(1..=5).contains(&self.cantidad) {
            return Err(ErrorDominio::validacion("se generan de 1 a 5 variantes por vez"));
        }
        if !(2..=80).contains(&self.grado.trim().chars().count()) {
            return Err(ErrorDominio::validacion("escribe el grado o nivel del grupo"));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ops(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn valida_cinco_distintas_y_la_clave() {
        let e = NuevoEjercicio::parse(" ¿Cuánto cae en 3 s? ", "Básico", &ops(&["5 m", "20 m", "45 m", "80 m", "125 m"]), "c", "h = gt²/2")
            .unwrap();
        assert_eq!(e.clave, 'C');
        assert_eq!(e.nivel, Nivel::Basico);
        assert!(NuevoEjercicio::parse("x x x", "basico", &ops(&["1", "2", "3", "4"]), "A", "sol").is_err(), "faltan alternativas");
        assert!(NuevoEjercicio::parse("x x x", "basico", &ops(&["1", "1", "3", "4", "5"]), "A", "sol").is_err(), "repetidas");
        assert!(NuevoEjercicio::parse("x x x", "basico", &ops(&["1", "2", "3", "4", "5"]), "F", "sol").is_err(), "clave fuera de A–E");
        assert!(NuevoEjercicio::parse("x x x", "experto", &ops(&["1", "2", "3", "4", "5"]), "A", "sol").is_err());
    }
}
