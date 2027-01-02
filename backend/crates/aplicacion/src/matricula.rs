//! Matrícula por grupos: periodos, grupos, cursos del grupo, horarios,
//! docentes a cargo, matrícula, traslado, búsqueda y calendario. La base
//! revisa permisos y reglas (cupo, choque de horario, una matrícula activa
//! por periodo); aquí se valida la forma de los datos antes de llamarla.

use dominio::acceso::Fecha;
use dominio::institucion::Slug;
use dominio::{ErrorDominio, Resultado};
use serde_json::{json, Value};
use uuid::Uuid;

use crate::casos_de_uso::Lms;
use crate::puertos::{Contexto, OpMatricula};

fn nombre(texto: &str, max: usize, que: &str) -> Resultado<String> {
    let t = texto.trim();
    if t.is_empty() || t.chars().count() > max {
        return Err(ErrorDominio::validacion(format!("{que}: entre 1 y {max} caracteres")));
    }
    Ok(t.to_owned())
}

/// Fecha válida y su número de día (para restar fechas sin librerías).
fn fecha(texto: &str) -> Resultado<(Fecha, i64)> {
    let f = Fecha::parse(texto)?;
    let s = f.as_str();
    let (y, m, d): (i64, i64, i64) = (s[0..4].parse().unwrap_or(0), s[5..7].parse().unwrap_or(0), s[8..10].parse().unwrap_or(0));
    // Días desde 1970-01-01 (algoritmo de H. Hinnant).
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Ok((f, era * 146_097 + doe - 719_468))
}

/// Hora "HH:MM" en minutos desde medianoche.
fn hora(texto: &str) -> Resultado<(String, u32)> {
    let t = texto.trim();
    let mala = || ErrorDominio::validacion("la hora debe tener la forma HH:MM");
    let (h, m) = t.split_once(':').ok_or_else(mala)?;
    let (h, m): (u32, u32) = (h.parse().map_err(|_| mala())?, m.parse().map_err(|_| mala())?);
    if h > 23 || m > 59 || t.len() != 5 {
        return Err(mala());
    }
    Ok((format!("{h:02}:{m:02}"), h * 60 + m))
}

/// Periodo nuevo o editado.
pub struct DatosPeriodo<'a> {
    pub id: Option<Uuid>,
    pub nombre: &'a str,
    pub inicio: &'a str,
    pub fin: &'a str,
    pub plan: Option<Uuid>,
}

/// Grupo nuevo o editado.
pub struct DatosGrupo<'a> {
    pub id: Option<Uuid>,
    pub nombre: &'a str,
    pub turno: Option<&'a str>,
    pub cupo: Option<u32>,
}

/// Clase semanal de un curso en un grupo.
pub struct DatosHorario<'a> {
    pub id: Option<Uuid>,
    pub curso: Uuid,
    pub dia: u8,
    pub inicio: &'a str,
    pub fin: &'a str,
    pub lugar: Option<&'a str>,
}

/// Filtros del gestor de alumnos.
#[derive(Default)]
pub struct FiltrosAlumnos<'a> {
    pub texto: Option<&'a str>,
    pub periodo: Option<Uuid>,
    pub grupo: Option<Uuid>,
    pub curso: Option<Uuid>,
    pub acceso: Option<&'a str>,
    pub sin_grupo: bool,
}

impl Lms {
    async fn tenant(&self, slug: &str) -> Resultado<Uuid> {
        Ok(self.catalogo.institucion(&Slug::parse(slug)?).await?.id.0)
    }

    async fn op(&self, ctx: &Contexto, op: OpMatricula, args: Value) -> Resultado<Value> {
        ctx.requiere_sesion()?;
        self.matricula.llamar(ctx, op, args).await
    }

    fn id_de(v: Value) -> Resultado<Uuid> {
        serde_json::from_value(v).map_err(|_| ErrorDominio::NoDisponible("la base no devolvió un id".into()))
    }

    pub async fn estructura_matricula(&self, ctx: &Contexto, slug: &str) -> Resultado<Value> {
        let t = self.tenant(slug).await?;
        self.op(ctx, OpMatricula::Estructura, json!({ "p_tenant": t })).await
    }

    pub async fn usar_matricula_por_grupos(&self, ctx: &Contexto, slug: &str, usar: bool) -> Resultado<()> {
        let t = self.tenant(slug).await?;
        self.op(ctx, OpMatricula::Modo, json!({ "p_tenant": t, "p_usar": usar })).await.map(|_| ())
    }

    pub async fn guardar_periodo(&self, ctx: &Contexto, slug: &str, d: DatosPeriodo<'_>) -> Resultado<Uuid> {
        let t = self.tenant(slug).await?;
        let ((i, ni), (f, nf)) = (fecha(d.inicio)?, fecha(d.fin)?);
        if nf < ni {
            return Err(ErrorDominio::validacion("el fin va después del inicio"));
        }
        if nf - ni > 730 {
            return Err(ErrorDominio::validacion("un periodo dura como máximo dos años"));
        }
        let v = self
            .op(
                ctx,
                OpMatricula::GuardarPeriodo,
                json!({ "p_tenant": t, "p_id": d.id, "p_nombre": nombre(d.nombre, 60, "el nombre")?,
                        "p_inicio": i.as_str(), "p_fin": f.as_str(), "p_plan": d.plan }),
            )
            .await?;
        Self::id_de(v)
    }

    pub async fn eliminar_periodo(&self, ctx: &Contexto, periodo: Uuid) -> Resultado<()> {
        self.op(ctx, OpMatricula::EliminarPeriodo, json!({ "p_periodo": periodo })).await.map(|_| ())
    }

    pub async fn guardar_grupo(&self, ctx: &Contexto, periodo: Uuid, d: DatosGrupo<'_>) -> Resultado<Uuid> {
        if let Some(t) = d.turno {
            if !matches!(t, "manana" | "tarde" | "noche" | "otro") {
                return Err(ErrorDominio::validacion("turno: manana, tarde, noche u otro"));
            }
        }
        if let Some(c) = d.cupo {
            if !(1..=1000).contains(&c) {
                return Err(ErrorDominio::validacion("el cupo va de 1 a 1000"));
            }
        }
        let v = self
            .op(
                ctx,
                OpMatricula::GuardarGrupo,
                json!({ "p_periodo": periodo, "p_id": d.id, "p_nombre": nombre(d.nombre, 60, "el nombre")?,
                        "p_turno": d.turno, "p_cupo": d.cupo }),
            )
            .await?;
        Self::id_de(v)
    }

    pub async fn eliminar_grupo(&self, ctx: &Contexto, grupo: Uuid) -> Resultado<()> {
        self.op(ctx, OpMatricula::EliminarGrupo, json!({ "p_grupo": grupo })).await.map(|_| ())
    }

    pub async fn curso_en_grupo(&self, ctx: &Contexto, grupo: Uuid, curso: Uuid, poner: bool) -> Resultado<()> {
        self.op(ctx, OpMatricula::CursoEnGrupo, json!({ "p_grupo": grupo, "p_curso": curso, "p_poner": poner })).await.map(|_| ())
    }

    pub async fn guardar_horario(&self, ctx: &Contexto, grupo: Uuid, d: DatosHorario<'_>) -> Resultado<Uuid> {
        if !(1..=7).contains(&d.dia) {
            return Err(ErrorDominio::validacion("el día va de 1 (lunes) a 7 (domingo)"));
        }
        let ((i, mi), (f, mf)) = (hora(d.inicio)?, hora(d.fin)?);
        if mf <= mi {
            return Err(ErrorDominio::validacion("la clase termina después de empezar"));
        }
        let lugar = match d.lugar.map(str::trim).filter(|l| !l.is_empty()) {
            Some(l) => Some(nombre(l, 80, "el lugar")?),
            None => None,
        };
        let v = self
            .op(
                ctx,
                OpMatricula::GuardarHorario,
                json!({ "p_grupo": grupo, "p_curso": d.curso, "p_id": d.id, "p_dia": d.dia,
                        "p_inicio": i, "p_fin": f, "p_lugar": lugar }),
            )
            .await?;
        Self::id_de(v)
    }

    pub async fn eliminar_horario(&self, ctx: &Contexto, horario: Uuid) -> Resultado<()> {
        self.op(ctx, OpMatricula::EliminarHorario, json!({ "p_horario": horario })).await.map(|_| ())
    }

    pub async fn docente_a_cargo(&self, ctx: &Contexto, curso: Uuid, grupo: Option<Uuid>, usuario: &str, poner: bool) -> Resultado<()> {
        let usuario = nombre(usuario, 200, "el docente")?;
        self.op(ctx, OpMatricula::DocenteACargo, json!({ "p_curso": curso, "p_grupo": grupo, "p_usuario": usuario, "p_poner": poner }))
            .await
            .map(|_| ())
    }

    pub async fn matricular(&self, ctx: &Contexto, grupo: Uuid, autorizado: Uuid) -> Resultado<Uuid> {
        let v = self.op(ctx, OpMatricula::Matricular, json!({ "p_grupo": grupo, "p_autorizado": autorizado })).await?;
        Self::id_de(v)
    }

    pub async fn retirar_matricula(&self, ctx: &Contexto, matricula: Uuid) -> Resultado<()> {
        self.op(ctx, OpMatricula::Retirar, json!({ "p_matricula": matricula })).await.map(|_| ())
    }

    pub async fn trasladar(&self, ctx: &Contexto, matricula: Uuid, grupo: Uuid) -> Resultado<Uuid> {
        let v = self.op(ctx, OpMatricula::Trasladar, json!({ "p_matricula": matricula, "p_grupo_destino": grupo })).await?;
        Self::id_de(v)
    }

    /// tipo: "extra" (un curso más), "retiro" (uno menos) o None (quitar la excepción).
    pub async fn asignar_curso_alumno(
        &self,
        ctx: &Contexto,
        autorizado: Uuid,
        curso: Uuid,
        periodo: Uuid,
        tipo: Option<&str>,
    ) -> Resultado<()> {
        if let Some(t) = tipo {
            if !matches!(t, "extra" | "retiro") {
                return Err(ErrorDominio::validacion("tipo: extra o retiro"));
            }
        }
        self.op(
            ctx,
            OpMatricula::AsignarCurso,
            json!({ "p_autorizado": autorizado, "p_curso": curso, "p_periodo": periodo, "p_tipo": tipo }),
        )
        .await
        .map(|_| ())
    }

    pub async fn buscar_alumnos(&self, ctx: &Contexto, slug: &str, f: FiltrosAlumnos<'_>) -> Resultado<Value> {
        let t = self.tenant(slug).await?;
        let texto = f.texto.map(str::trim).filter(|x| !x.is_empty());
        if texto.is_some_and(|x| x.chars().count() > 80) {
            return Err(ErrorDominio::validacion("la búsqueda admite hasta 80 caracteres"));
        }
        if let Some(a) = f.acceso {
            if !matches!(a, "vigente" | "por_vencer" | "vencido" | "programado" | "revocado" | "sin_periodo") {
                return Err(ErrorDominio::validacion("estado de acceso desconocido"));
            }
        }
        self.op(
            ctx,
            OpMatricula::Buscar,
            json!({ "p_tenant": t, "p_texto": texto, "p_periodo": f.periodo, "p_grupo": f.grupo, "p_curso": f.curso,
                    "p_acceso": f.acceso, "p_sin_grupo": f.sin_grupo }),
        )
        .await
    }

    pub async fn mi_matricula(&self, ctx: &Contexto, slug: &str) -> Resultado<Value> {
        let t = self.tenant(slug).await?;
        self.op(ctx, OpMatricula::MiMatricula, json!({ "p_tenant": t })).await
    }

    pub async fn calendario(&self, ctx: &Contexto, slug: &str, desde: &str, hasta: &str, grupo: Option<Uuid>) -> Resultado<Value> {
        let t = self.tenant(slug).await?;
        let ((d, nd), (h, nh)) = (fecha(desde)?, fecha(hasta)?);
        if nh < nd || nh - nd > 62 {
            return Err(ErrorDominio::validacion("el calendario muestra hasta 62 días"));
        }
        self.op(ctx, OpMatricula::Calendario, json!({ "p_tenant": t, "p_desde": d.as_str(), "p_hasta": h.as_str(), "p_grupo": grupo }))
            .await
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn fechas_y_horas() {
        assert_eq!(fecha("2027-03-01").unwrap().1 - fecha("2027-02-01").unwrap().1, 28);
        assert_eq!(fecha("2028-03-01").unwrap().1 - fecha("2028-02-01").unwrap().1, 29);
        assert_eq!(fecha("2000-01-01").unwrap().1, 10_957);
        assert!(fecha("2027-02-30").is_err());
        assert_eq!(hora("08:05").unwrap(), ("08:05".to_string(), 485));
        assert!(hora("8:05").is_err());
        assert!(hora("24:00").is_err());
    }
}
