//! Evaluaciones: lo que el alumno ve (sin claves) y lo que envía.
//!
//! La CALIFICACIÓN no ocurre aquí: ocurre en la base (enviar_intento),
//! porque el backend habla con la base como el alumno y el alumno no
//! puede leer las respuestas correctas. Aquí validamos la FORMA de lo
//! enviado para dar errores claros y no gastar intentos por errores de
//! la interfaz.

use std::collections::{HashMap, HashSet};

use crate::certificado::CodigoCertificado;
use crate::ids::{EvaluacionId, OpcionId, PreguntaId};
use crate::{ErrorDominio, Resultado};

#[derive(Debug, Clone, PartialEq)]
pub struct OpcionParaRendir {
    pub id: OpcionId,
    pub texto: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PreguntaParaRendir {
    pub id: PreguntaId,
    pub enunciado: String,
    pub puntaje: f64,
    pub opciones: Vec<OpcionParaRendir>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EvaluacionParaRendir {
    pub id: EvaluacionId,
    pub titulo: String,
    pub nota_aprobacion: f64,
    pub max_intentos: u16,
    pub es_final: bool,
    pub preguntas: Vec<PreguntaParaRendir>,
}

/// Respuestas ya validadas contra la evaluación.
#[derive(Debug, Clone, PartialEq)]
pub struct RespuestasEnviadas(Vec<(PreguntaId, Vec<OpcionId>)>);

impl RespuestasEnviadas {
    /// Reglas:
    /// 1. Se responden TODAS las preguntas, una vez cada una.
    /// 2. Cada opción marcada pertenece a su pregunta.
    /// 3. Cada pregunta tiene al menos una opción marcada.
    pub fn validar(evaluacion: &EvaluacionParaRendir, crudas: Vec<(PreguntaId, Vec<OpcionId>)>) -> Resultado<Self> {
        if evaluacion.preguntas.is_empty() {
            return Err(ErrorDominio::Regla(crate::ReglaIncumplida::EvaluacionVacia));
        }
        let opciones_por_pregunta: HashMap<PreguntaId, HashSet<OpcionId>> = evaluacion
            .preguntas
            .iter()
            .map(|p| (p.id, p.opciones.iter().map(|o| o.id).collect()))
            .collect();

        let mut vistas = HashSet::new();
        let mut limpias = Vec::with_capacity(crudas.len());
        for (pregunta, opciones) in crudas {
            let validas = opciones_por_pregunta
                .get(&pregunta)
                .ok_or_else(|| ErrorDominio::validacion("hay una pregunta que no es de esta evaluación"))?;
            if !vistas.insert(pregunta) {
                return Err(ErrorDominio::validacion("una pregunta aparece dos veces"));
            }
            let mut unicas: Vec<OpcionId> = opciones.into_iter().collect::<HashSet<_>>().into_iter().collect();
            unicas.sort();
            if unicas.is_empty() {
                return Err(ErrorDominio::validacion("marca al menos una opción en cada pregunta"));
            }
            if unicas.iter().any(|o| !validas.contains(o)) {
                return Err(ErrorDominio::validacion("hay una opción que no es de su pregunta"));
            }
            limpias.push((pregunta, unicas));
        }
        if vistas.len() != opciones_por_pregunta.len() {
            return Err(ErrorDominio::validacion("responde todas las preguntas antes de enviar"));
        }
        Ok(RespuestasEnviadas(limpias))
    }

    pub fn items(&self) -> &[(PreguntaId, Vec<OpcionId>)] {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct ResultadoIntento {
    pub numero: u16,
    pub nota: f64,
    pub aprobado: bool,
    pub nota_aprobacion: f64,
    pub intentos_restantes: u16,
    pub certificado: Option<CodigoCertificado>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use uuid::Uuid;

    fn eval() -> EvaluacionParaRendir {
        let p = |n: usize| PreguntaParaRendir {
            id: PreguntaId(Uuid::from_u128(n as u128)),
            enunciado: format!("P{n}"),
            puntaje: 1.0,
            opciones: (0..3)
                .map(|o| OpcionParaRendir { id: OpcionId(Uuid::from_u128((n * 10 + o) as u128)), texto: "x".into() })
                .collect(),
        };
        EvaluacionParaRendir {
            id: EvaluacionId(Uuid::from_u128(999)),
            titulo: "Final".into(),
            nota_aprobacion: 60.0,
            max_intentos: 3,
            es_final: true,
            preguntas: vec![p(1), p(2)],
        }
    }
    fn pid(n: u128) -> PreguntaId {
        PreguntaId(Uuid::from_u128(n))
    }
    fn oid(n: u128) -> OpcionId {
        OpcionId(Uuid::from_u128(n))
    }

    #[test]
    fn respuestas_correctas_en_forma() {
        let r = RespuestasEnviadas::validar(&eval(), vec![(pid(1), vec![oid(11), oid(11)]), (pid(2), vec![oid(20)])]).unwrap();
        assert_eq!(r.items()[0].1, vec![oid(11)], "duplicados se eliminan");
    }

    #[test]
    fn falta_una_pregunta() {
        let e = RespuestasEnviadas::validar(&eval(), vec![(pid(1), vec![oid(10)])]).unwrap_err();
        assert!(matches!(e, ErrorDominio::Validacion(m) if m.contains("todas")));
    }

    #[test]
    fn opcion_de_otra_pregunta() {
        let e = RespuestasEnviadas::validar(&eval(), vec![(pid(1), vec![oid(20)]), (pid(2), vec![oid(20)])]).unwrap_err();
        assert!(matches!(e, ErrorDominio::Validacion(_)));
    }

    #[test]
    fn pregunta_repetida_o_ajena() {
        assert!(RespuestasEnviadas::validar(&eval(), vec![(pid(1), vec![oid(10)]), (pid(1), vec![oid(11)])]).is_err());
        assert!(RespuestasEnviadas::validar(&eval(), vec![(pid(7), vec![oid(10)])]).is_err());
    }

    #[test]
    fn pregunta_sin_marcar() {
        assert!(RespuestasEnviadas::validar(&eval(), vec![(pid(1), vec![]), (pid(2), vec![oid(20)])]).is_err());
    }
}
